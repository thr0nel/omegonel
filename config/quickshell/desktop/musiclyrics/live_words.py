#!/usr/bin/env python3
"""Live-распознавание слов, когда для трека нет текста.

Пишет JSON-строки для Quickshell:
    {"status": "loading"}                 — ищем модель/микрофон
    {"status": "listening"}               — запись пошла
    {"status": "text", "text": "..."}     — очередная фраза
    {"status": "error", "message": "..."} — не удалось запустить

Слушает monitor текущего аудиовыхода (parec), держит последние секунды
звука в памяти и распознаёт их whisper.cpp (base-q5_1, 6 потоков), когда
плашка открыта. Процесс живёт, пока играет трек без текста: пока плашка
скрыта, он только записывает и не тратит CPU на распознавание.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import re
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import threading
import time
import wave
from pathlib import Path

BASE = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share")) / "qs-music-lyrics"
DEFAULT_MODEL = BASE / "models/ggml-base-q5_1.bin"


def find_whisper() -> Path | None:
    """whisper-cli из пакета Arch или из локальной сборки."""
    candidates = []
    env_path = os.environ.get("QS_WHISPER_CLI")
    if env_path:
        candidates.append(Path(env_path))
    which = shutil.which("whisper-cli")
    if which:
        candidates.append(Path(which))
    candidates.append(Path("/usr/bin/whisper-cli"))
    src = BASE / "src"
    candidates.extend(sorted(src.glob("whisper.cpp-*/build/bin/whisper-cli"), reverse=True))
    candidates.append(BASE / "bin/whisper-cli")

    for candidate in candidates:
        if candidate.is_file() and os.access(candidate, os.X_OK):
            return candidate
    return None

RATE = 16000
BYTES_PER_SAMPLE = 2
MIN_RMS = 120
MAX_TEXT = 100

PHANTOMS = (
    "продолжение следует",
    "спасибо за просмотр",
    "спасибо за внимание",
    "подписывайтесь на канал",
    "подпишись на канал",
    "редактор субтитров",
    "субтитры сделал",
    "корректор",
    "thank you for watching",
    "thanks for watching",
    "please subscribe",
    "subscribe to my channel",
    "subtitles by",
    "amara.org",
)

_running = True


def emit(payload: dict) -> None:
    sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def log(message: str) -> None:
    print(f"live_words: {message}", file=sys.stderr, flush=True)


def default_monitor() -> str | None:
    """Monitor текущего sink — то, что реально играет в колонках/наушниках."""
    sink = ""
    try:
        sink = subprocess.check_output(
            ["pactl", "get-default-sink"], text=True, stderr=subprocess.DEVNULL
        ).strip()
    except (OSError, subprocess.SubprocessError):
        sink = ""

    if sink:
        return sink + ".monitor"

    try:
        output = subprocess.check_output(
            ["pactl", "list", "short", "sources"],
            text=True,
            stderr=subprocess.DEVNULL,
        )
    except (OSError, subprocess.SubprocessError):
        return None

    for line in output.splitlines():
        parts = line.split("\t")
        if len(parts) >= 2 and parts[1].endswith(".monitor"):
            return parts[1]
    return None


class Recorder(threading.Thread):
    """Читает сырой PCM из parec в кольцевой буфер."""

    def __init__(self, target: str, keep_seconds: float) -> None:
        super().__init__(daemon=True)
        self.target = target
        self.keep_bytes = int(keep_seconds * RATE) * BYTES_PER_SAMPLE
        self.buffer = bytearray()
        self.lock = threading.Lock()
        self.stop_event = threading.Event()
        self.error: str | None = None
        self.process: subprocess.Popen | None = None

    def start(self) -> None:  # type: ignore[override]
        command = [
            "parec",
            "--device",
            self.target,
            "--rate",
            str(RATE),
            "--channels",
            "1",
            "--format",
            "s16le",
            "--raw",
        ]
        self.process = subprocess.Popen(
            command,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        super().start()

    def run(self) -> None:
        assert self.process is not None
        assert self.process.stdout is not None
        assert self.process.stderr is not None

        while not self.stop_event.is_set():
            chunk = self.process.stdout.read(8192)
            if not chunk:
                break
            with self.lock:
                self.buffer += chunk
                overflow = len(self.buffer) - self.keep_bytes * 2
                if overflow > 0:
                    del self.buffer[:overflow]

        if not self.stop_event.is_set():
            error = self.process.stderr.read().decode("utf-8", "replace").strip()
            self.error = error or "parec завершился"

    def snapshot(self, seconds: float) -> bytes:
        size = int(seconds * RATE) * BYTES_PER_SAMPLE
        with self.lock:
            return bytes(self.buffer[-size:])

    def stop(self) -> None:
        self.stop_event.set()
        if self.process is not None:
            try:
                self.process.terminate()
            except OSError:
                pass
            try:
                self.process.wait(timeout=2)
            except (OSError, subprocess.TimeoutExpired):
                try:
                    self.process.kill()
                except OSError:
                    pass


def rms_level(data: bytes) -> float:
    count = len(data) // BYTES_PER_SAMPLE
    if count == 0:
        return 0.0
    samples = struct.unpack(f"<{count}h", data)
    return math.sqrt(sum(value * value for value in samples) / count)


def clean_text(raw: str) -> str:
    text = raw.replace("\x00", " ")
    text = re.sub(r"[\x00-\x1f\x7f]", " ", text)
    text = re.sub(r"\[[^\]]{0,40}\]", " ", text)
    text = re.sub(r"♪+", " ", text)
    text = re.sub(r"\s+", " ", text).strip(" -–—.,:;")
    if not text:
        return ""
    if not re.search(r"[0-9A-Za-zА-Яа-яЁё]", text):
        return ""

    lowered = text.casefold().strip(" .!?…")
    if any(lowered == phantom or (len(lowered) < 70 and phantom in lowered)
           for phantom in PHANTOMS):
        return ""

    # Whisper на музыке любит повторять одну и ту же фразу дважды.
    words = text.split()
    if len(words) >= 8 and len(words) % 2 == 0:
        half = len(words) // 2
        if [w.casefold() for w in words[:half]] == [w.casefold() for w in words[half:]]:
            text = " ".join(words[:half])
            words = text.split()

    if not words:
        return ""
    if len(words) == 1 and len(words[0]) < 3:
        return ""

    if len(text) > MAX_TEXT:
        text = text[-MAX_TEXT:]
        cut = text.find(" ")
        if cut > 0:
            text = text[cut + 1:]
        text = "… " + text.strip()
    return text


def transcribe(wav_path: Path, whisper: Path, model: Path, language: str, threads: int) -> str:
    command = [
        str(whisper),
        "-m", str(model),
        "-f", str(wav_path),
        "-nt",
        "-nf",
        "-bs", "1",
        "-bo", "1",
        "-ac", "768",
        "-t", str(threads),
        "-l", language,
    ]
    result = subprocess.run(
        command,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        timeout=30,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if result.returncode != 0:
        raise RuntimeError(f"whisper-cli завершился с кодом {result.returncode}")
    return result.stdout


def write_wav(path: Path, data: bytes) -> None:
    with wave.open(str(path), "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(BYTES_PER_SAMPLE)
        handle.setframerate(RATE)
        handle.writeframes(data)


def handle_signal(signum, frame) -> None:  # noqa: ARG001
    global _running
    _running = False


def stdin_control(active: threading.Event, reset: threading.Event) -> None:
    """Команды от Quickshell: start/stop/reset/quit (по строке)."""
    global _running
    try:
        for line in sys.stdin:
            command = line.strip().lower()
            if command in ("start", "on", "1"):
                active.set()
            elif command in ("stop", "off", "0"):
                active.clear()
            elif command == "reset":
                reset.set()
            elif command in ("quit", "exit", "q"):
                break
    except (OSError, ValueError):
        pass
    _running = False


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--model",
        default=os.environ.get("QS_LYRICS_ASR_MODEL", str(DEFAULT_MODEL)),
    )
    parser.add_argument("--language", default="auto")
    parser.add_argument("--threads", type=int, default=6)
    parser.add_argument("--window", type=float, default=5.0)
    parser.add_argument("--step", type=float, default=3.0)
    parser.add_argument(
        "--target",
        default=None,
        help="monitor sink для записи (по умолчанию — текущий sink)",
    )
    parser.add_argument(
        "--standby",
        action="store_true",
        help="сразу только записывать; распознавание включается командой start",
    )
    return parser.parse_args()


def main() -> int:
    signal.signal(signal.SIGTERM, handle_signal)
    signal.signal(signal.SIGINT, handle_signal)

    args = parse_args()
    model = Path(args.model)
    emit({"status": "loading"})

    whisper = find_whisper()
    if whisper is None:
        emit({"status": "error", "message": "не найден whisper-cli — установите whisper-cpp"})
        return 1
    if not Path(shutil.which("parec") or "").is_file():
        emit({"status": "error", "message": "не найден parec — установите libpulse/pipewire-pulse"})
        return 1
    if not model.is_file():
        emit({"status": "error", "message": f"не найдена модель {model.name}"})
        return 1

    target = args.target or default_monitor()
    if not target:
        emit({"status": "error", "message": "не найден monitor аудиовыхода"})
        return 1

    recorder = Recorder(target, keep_seconds=args.window + 2.0)
    try:
        recorder.start()
    except OSError as error:
        emit({"status": "error", "message": str(error)})
        return 1

    time.sleep(0.4)
    if recorder.error or (recorder.process is not None and recorder.process.poll() is not None):
        recorder.stop()
        emit({"status": "error", "message": recorder.error or "parec не запустился"})
        return 1

    emit({"status": "listening"})
    temp_dir = Path(tempfile.mkdtemp(prefix="qs-lyrics-asr-"))
    wav_path = temp_dir / "chunk.wav"
    last_key = ""

    active = threading.Event()
    reset_requested = threading.Event()
    if not args.standby:
        active.set()
    else:
        threading.Thread(
            target=stdin_control,
            args=(active, reset_requested),
            daemon=True,
        ).start()

    try:
        next_at = time.monotonic()
        next_target_check = time.monotonic() + 5.0
        was_active = False
        while _running:
            now = time.monotonic()

            # Пользователь мог переключить наушники/колонки — переезжаем на
            # monitor нового default sink, не перезапуская весь процесс.
            if not args.target and now >= next_target_check:
                next_target_check = now + 5.0
                current_target = default_monitor()
                if current_target and current_target != recorder.target:
                    recorder.stop()
                    recorder = Recorder(current_target, keep_seconds=args.window + 2.0)
                    try:
                        recorder.start()
                    except OSError as error:
                        emit({"status": "error", "message": str(error)})
                        return 1
                    time.sleep(0.3)
                    last_key = ""

            if reset_requested.is_set():
                reset_requested.clear()
                with recorder.lock:
                    recorder.buffer.clear()
                last_key = ""

            if not active.is_set():
                was_active = False
                next_at = time.monotonic()
                time.sleep(0.1)
                continue

            if not was_active:
                was_active = True
                next_at = time.monotonic()
                last_key = ""

            if now < next_at:
                time.sleep(min(0.15, next_at - now))
                continue

            if recorder.error:
                emit({"status": "error", "message": recorder.error})
                return 1

            audio = recorder.snapshot(args.window)
            if len(audio) >= int(1.5 * RATE) * BYTES_PER_SAMPLE and rms_level(audio) >= MIN_RMS:
                write_wav(wav_path, audio)
                try:
                    raw = transcribe(wav_path, whisper, model, args.language, args.threads)
                except subprocess.TimeoutExpired:
                    raw = ""
                text = clean_text(raw)
                key = re.sub(r"[^0-9a-zа-яё]+", "", text.casefold())
                if text and key and key != last_key:
                    last_key = key
                    emit({"status": "text", "text": text})

            next_at = time.monotonic() + args.step
    finally:
        recorder.stop()
        shutil.rmtree(temp_dir, ignore_errors=True)

    return 0


if __name__ == "__main__":
    sys.exit(main())
