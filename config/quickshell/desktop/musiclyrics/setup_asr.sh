#!/usr/bin/env bash
# Модель для live-субтитров (когда LRCLIB не нашёл текст).
#
# Ставит ggml-модель whisper.cpp в ~/.local/share/qs-music-lyrics/models.
# Сам whisper-cli берётся из пакета whisper-cpp или из локальной сборки.
# Запуск: setup_asr.sh [--quiet]
set -euo pipefail

quiet=0
[[ "${1:-}" == "--quiet" ]] && quiet=1

log() {
    (( quiet )) || printf '  %s\n' "$*" >&2
}

data_dir="${XDG_DATA_HOME:-$HOME/.local/share}/qs-music-lyrics"
model="$data_dir/models/ggml-base-q5_1.bin"
mkdir -p "$data_dir/models"

# whisper-cli: пакет Arch, локальная сборка или явный путь.
whisper_ok=0
if [[ -n "${QS_WHISPER_CLI:-}" && -x "${QS_WHISPER_CLI}" ]]; then
    whisper_ok=1
elif command -v whisper-cli >/dev/null 2>&1; then
    whisper_ok=1
elif compgen -G "$data_dir/src/whisper.cpp-*/build/bin/whisper-cli" >/dev/null; then
    whisper_ok=1
fi

if (( ! whisper_ok )); then
    log "whisper-cli не найден (sudo pacman -S whisper-cpp) — live-субтитры будут недоступны"
    exit 1
fi

if [[ -n "${QS_LYRICS_ASR_MODEL:-}" && -f "${QS_LYRICS_ASR_MODEL}" ]]; then
    log "live-субтитры: модель из QS_LYRICS_ASR_MODEL"
    exit 0
fi

if [[ -f "$model" ]] && (( $(stat -c%s "$model" 2>/dev/null || echo 0) > 30000000 )); then
    exit 0
fi

urls=(
    "https://github.com/thr0nel/omegonel/releases/download/asr-model-base-q5_1/ggml-base-q5_1.bin"
    "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base-q5_1.bin"
    "https://github.com/LeanBitLab/leantype-whisper-models/releases/download/v1.0.0/leantype-whisper-base-q5_1.bin"
)

tmp="$model.part"
for url in "${urls[@]}"; do
    log "скачиваю модель live-субтитров (~57 МБ)…"
    if curl -fL --retry 2 --connect-timeout 15 --max-time 600 -o "$tmp" "$url" 2>/dev/null \
        && [[ -f "$tmp" ]] && (( $(stat -c%s "$tmp") > 30000000 )); then
        mv -f "$tmp" "$model"
        log "модель установлена: $model"
        exit 0
    fi
    rm -f "$tmp"
done

log "не удалось скачать модель live-субтитров — проверьте сеть"
exit 1
