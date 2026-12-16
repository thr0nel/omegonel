#!/usr/bin/env python3
# Обработчик кнопки Power для телефона (OnePlus 6T, Arch Linux ARM + Hyprland).
#
# Зачем: systemd-logind игнорирует Power (HandlePowerKey=ignore), а привязка
# Hyprland на XF86PowerOff не срабатывает. Поэтому слушаем evdev напрямую.
#
# Логика:
#   * короткое нажатие Power на бодрствующем телефоне -> systemctl suspend
#   * нажатие, которым телефон разбудили, игнорируется.
#
# ВАЖНО: systemctl suspend / метод logind Suspend() возвращаются сразу, ещё до
# фактического сна (сусенд откладывается delay-инхибиторами). Поэтому факт сна
# определяем по расхождению часов: CLOCK_BOOTTIME (/proc/uptime) идёт и во сне,
# а CLOCK_MONOTONIC стоит -> разница растёт только пока система спит.

import os
import select
import struct
import subprocess
import sys
import time

DEV = os.environ.get("POWERKEY_DEV", "/dev/input/event0")
KEY_POWER = 116
KEY_VOLUMEUP = 115
KEY_VOLUMEDOWN = 114
RESUME_IGNORE_SEC = 5.0
SUSPEND_COOLDOWN_SEC = 10.0
LOCK_FILE = os.environ.get(
    "POWERKEY_SUSPEND_LOCK",
    "/run/user/1000/omegonel-suspend",
)


def log(msg: str) -> None:
    print(f"powerkey: {msg}", flush=True)


def read_suspend_lock() -> float:
    try:
        with open(LOCK_FILE) as f:
            return float(f.read().strip())
    except (OSError, ValueError):
        return 0.0


def write_suspend_lock() -> None:
    try:
        d = os.path.dirname(LOCK_FILE)
        if d:
            os.makedirs(d, exist_ok=True)
        with open(LOCK_FILE, "w") as f:
            f.write(str(time.time()))
    except OSError as e:
        log(f"warning: cannot write suspend lock {LOCK_FILE}: {e}")


def boot_minus_mono() -> float:
    """Сколько секунд система провела в сне за всё время (boottime - monotonic)."""
    with open("/proc/uptime") as f:
        boottime = float(f.read().split()[0])
    return boottime - time.monotonic()


def drain(fd, max_events: int = 128) -> None:
    for _ in range(max_events):
        r, _, _ = select.select([fd], [], [], 0)
        if not r:
            return
        if len(os.read(fd, 24)) < 24:
            return


def has_active_call() -> bool:
    """True, если есть активный вызов (чтобы не суспендить во время разговора)."""
    try:
        out = subprocess.run(
            ["mmcli", "-m", "0", "--voice-list-calls"],
            capture_output=True, text=True, timeout=3,
        )
        return "/org/freedesktop/ModemManager1/Call/" in out.stdout
    except (OSError, subprocess.TimeoutExpired):
        return False


def main() -> int:
    try:
        fd = os.open(DEV, os.O_RDONLY)
    except OSError as e:
        log(f"cannot open {DEV}: {e}")
        return 1

    log(f"listening on {DEV}")

    delta = boot_minus_mono()
    resumed_at = time.monotonic() - RESUME_IGNORE_SEC
    drain(fd)

    while True:
        r, _, _ = select.select([fd], [], [], 0.5)

        # Проверяем, не проснулись ли мы (в т.ч. от idle-suspend не по нашей команде)
        d = boot_minus_mono()
        if d > delta + 0.15:
            resumed_at = time.monotonic()
            delta = d
            drain(fd)
            write_suspend_lock()
            log(f"resume detected (slept total {d:.1f}s)")
            continue
        delta = d

        if not r:
            continue

        data = os.read(fd, 24)
        if len(data) < 24:
            continue
        _sec, _usec, etype, code, value = struct.unpack("llHHi", data)
        if etype != 1 or code != KEY_POWER:
            continue

        now = time.monotonic()
        if now - resumed_at < RESUME_IGNORE_SEC:
            if value == 0:
                log("ignoring wake press")
            continue

        if value != 0:  # действуем на отпускание кнопки, чтобы не дублировать
            continue

        # Лок от повторного suspend: кнопка Power даёт несколько событий на
        # одно нажатие, из-за чего один и тот же пресс уходил в suspend дважды.
        elapsed = time.time() - read_suspend_lock()
        if elapsed < SUSPEND_COOLDOWN_SEC:
            log(
                f"ignoring repeated power press (suspend cooldown, "
                f"{elapsed:.1f}s < {SUSPEND_COOLDOWN_SEC:.0f}s)"
            )
            continue

        if has_active_call():
            log("ignoring power press (active call)")
            continue

        write_suspend_lock()
        log("power press -> suspend")
        try:
            # Не ждём завершения: suspend() logind асинхронный.
            subprocess.Popen(
                ["systemctl", "suspend"],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        except OSError as e:
            log(f"failed to request suspend: {e}")
        # Небольшая пауза, чтобы отпускание не создало второй запрос
        time.sleep(0.3)
        # Если сон ещё не начался, delta не изменится — это нормально.
        delta = boot_minus_mono()


if __name__ == "__main__":
    sys.exit(main())
