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
RESUME_IGNORE_SEC = 3.0


def log(msg: str) -> None:
    print(f"powerkey: {msg}", flush=True)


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
