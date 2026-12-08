#!/usr/bin/env python3
"""Touch calibration for the generic mobile touch bridge.

Prompts (via desktop notifications) to tap three corners of the visible
screen, then writes an affine mapping to ~/.config/omegonel/touch.conf:

    lx = A*x + B*y + C
    ly = D*x + E*y + F

Run as the desktop user (sudo for the systemd service will be requested).
"""
import glob
import json
import os
import subprocess
import sys
import time

from evdev import InputDevice, ecodes, list_devices

CONFIG = os.path.expanduser("~/.config/omegonel/touch.conf")
UID = os.getuid()
BUS = f"unix:path=/run/user/{UID}/bus"


def notify(msg):
    env = os.environ.copy()
    env.setdefault("DBUS_SESSION_BUS_ADDRESS", BUS)
    try:
        subprocess.run(
            ["notify-send", "-u", "critical", "-t", "8000", "omegonel touch", msg],
            env=env, check=False,
        )
    except Exception:
        pass
    print(msg, flush=True)


def find_device():
    candidates = []
    for path in list_devices():
        try:
            dev = InputDevice(path)
            caps = dev.capabilities()
            ab = set(
                item[0] if isinstance(item, (tuple, list)) else item
                for item in caps.get(ecodes.EV_ABS, [])
            )
            kk = set(
                item[0] if isinstance(item, (tuple, list)) else item
                for item in caps.get(ecodes.EV_KEY, [])
            )
            if (ecodes.ABS_MT_POSITION_X in ab
                    and ecodes.ABS_MT_POSITION_Y in ab
                    and ecodes.BTN_TOUCH in kk):
                candidates.append(dev)
            else:
                dev.close()
        except Exception:
            continue
    if not candidates:
        return None
    for dev in candidates:
        if any(s in dev.name.lower() for s in ("touch", "synaptics", "goodix",
                                               "focal", "novatek", "himax", "ilitek")):
            return dev
    return candidates[0]


def hyprctl(args):
    best = None
    for base in glob.glob("/run/user/*/hypr"):
        try:
            for entry in os.listdir(base):
                path = os.path.join(base, entry)
                if os.path.isdir(path):
                    mtime = os.path.getmtime(path)
                    if best is None or mtime > best[0]:
                        best = (mtime, os.path.dirname(base), entry)
        except Exception:
            continue
    if best is None:
        return None
    env = os.environ.copy()
    env["XDG_RUNTIME_DIR"] = best[1]
    env["HYPRLAND_INSTANCE_SIGNATURE"] = best[2]
    try:
        return subprocess.run(["/usr/bin/hyprctl"] + args, env=env,
                              stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                              timeout=2).stdout
    except Exception:
        return None


def geometry():
    raw = hyprctl(["monitors", "-j"])
    if not raw:
        return 1560.0, 720.0, ""
    try:
        monitors = json.loads(raw.decode())
    except Exception:
        return 1560.0, 720.0, ""
    mon = monitors[0]
    w = float(mon.get("width") or 0)
    h = float(mon.get("height") or 0)
    scale = float(mon.get("scale") or 1) or 1.0
    transform = int(mon.get("transform") or 0)
    if transform in (1, 3, 5, 7):
        w, h = h, w
    return w / scale, h / scale, mon.get("name", "")


def wait_tap(dev):
    x = y = None
    for ev in dev.read_loop():
        if ev.type == ecodes.EV_ABS:
            if ev.code == ecodes.ABS_MT_POSITION_X:
                x = ev.value
            elif ev.code == ecodes.ABS_MT_POSITION_Y:
                y = ev.value
        elif ev.type == ecodes.EV_KEY and ev.code == ecodes.BTN_TOUCH and ev.value == 1:
            if x is not None and y is not None:
                return float(x), float(y)


def solve(p1, p2, p3, w, h):
    x1, y1 = p1
    x2, y2 = p2
    x3, y3 = p3
    dx2, dy2 = x2 - x1, y2 - y1
    dx3, dy3 = x3 - x1, y3 - y1
    det = dx2 * dy3 - dy2 * dx3
    if abs(det) < 1e-6:
        raise ValueError("точки калибровки вырождены")
    a = w * dy3 / det
    b = -w * dx3 / det
    c = -(a * x1 + b * y1)
    d = -h * dy2 / det
    e = h * dx2 / det
    f = -(d * x1 + e * y1)
    return a, b, c, d, e, f


def main():
    dev = find_device()
    if not dev:
        print("Touchscreen не найден", file=sys.stderr)
        return 1
    w, h, output = geometry()
    print(f"Экран: {w:.0f}x{h:.0f} logical, output={output or '?'}, device={dev.name}")

    subprocess.run(["sudo", "systemctl", "stop", "touch2pointer"], check=False)
    time.sleep(0.5)
    dev.grab()
    try:
        notify("Калибровка: коснитесь ЛЕВОГО ВЕРХНЕГО угла")
        p1 = wait_tap(dev)
        time.sleep(0.4)
        notify("Калибровка: коснитесь ПРАВОГО ВЕРХНЕГО угла")
        p2 = wait_tap(dev)
        time.sleep(0.4)
        notify("Калибровка: коснитесь ЛЕВОГО НИЖНЕГО угла")
        p3 = wait_tap(dev)
        time.sleep(0.4)
    finally:
        try:
            dev.ungrab()
        except Exception:
            pass

    try:
        a, b, c, d, e, f = solve(p1, p2, p3, w, h)
    except Exception as exc:
        print(f"Ошибка калибровки: {exc}", file=sys.stderr)
        subprocess.run(["sudo", "systemctl", "start", "touch2pointer"], check=False)
        return 1

    os.makedirs(os.path.dirname(CONFIG), exist_ok=True)
    with open(CONFIG, "w") as fh:
        fh.write("# omegonel touch calibration (affine)\n")
        fh.write(f"DEVICE={dev.name}\n")
        if output:
            fh.write(f"OUTPUT={output}\n")
        fh.write(f"A={a:.8f}\nB={b:.8f}\nC={c:.8f}\n")
        fh.write(f"D={d:.8f}\nE={e:.8f}\nF={f:.8f}\n")

    notify("Калибровка сохранена — тач перенастроен")
    subprocess.run(["sudo", "systemctl", "start", "touch2pointer"], check=False)
    print(f"Записано: {CONFIG}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
