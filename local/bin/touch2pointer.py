#!/usr/bin/env python3
"""Generic mobile touchscreen bridge.

- single tap  -> cursor jumps to the touched point and left-clicks
- two-finger pinch -> Ctrl + mouse wheel (out = zoom in, in = zoom out)

Works on any phone: the touchscreen is auto-detected by capabilities, the
logical screen size/transform is read from Hyprland, and an optional affine
calibration (~/.config/omegonel/touch.conf) handles rotated/flipped digitizers.

The touch device is grabbed so the compositor only sees the virtual mouse.
"""
import glob
import json
import os
import select
import subprocess
import time

from evdev import InputDevice, UInput, ecodes, list_devices

CONFIG = os.path.expanduser("~/.config/omegonel/touch.conf")

# fallbacks if Hyprland/monitor info is unavailable
FALLBACK_W = 1560.0
FALLBACK_H = 720.0

TAP_THRESHOLD = 40.0
JUMP_DELAY = 0.12
PINCH_STEP = 60.0
SCROLL_STEP = 50.0
SCROLL_START = 30.0
HI_SENS = 1.0


def read_config():
    cfg = {}
    try:
        with open(CONFIG) as fh:
            for line in fh:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                cfg[k.strip()] = v.strip()
    except Exception:
        pass
    return cfg


CFG = read_config()

# affine calibration: lx = A*x + B*y + C, ly = D*x + E*y + F
AFFINE = None
try:
    if all(k in CFG for k in ("A", "B", "C", "D", "E", "F")):
        AFFINE = tuple(float(CFG[k]) for k in ("A", "B", "C", "D", "E", "F"))
except Exception:
    AFFINE = None

ROTATE = int(os.environ.get("OMEGONEL_TOUCH_ROTATE", CFG.get("ROTATE", "1")) or 1)
FLIP_X = os.environ.get("OMEGONEL_TOUCH_FLIP_X", CFG.get("FLIP_X", "0")) in ("1", "true", "yes")
FLIP_Y = os.environ.get("OMEGONEL_TOUCH_FLIP_Y", CFG.get("FLIP_Y", "0")) in ("1", "true", "yes")
OUTPUT = os.environ.get("OMEGONEL_TOUCH_OUTPUT", CFG.get("OUTPUT", ""))
DEVICE_NAME = os.environ.get("TOUCH_DEVICE", CFG.get("DEVICE", ""))

XMAX = 1079.0
YMAX = 2339.0
SCREEN_W = FALLBACK_W
SCREEN_H = FALLBACK_H


def find_device():
    """Prefer the configured name, else the first multitouch screen."""
    candidates = []
    for path in list_devices():
        try:
            dev = InputDevice(path)
            caps = dev.capabilities()
            abs_codes = set(
                item[0] if isinstance(item, (tuple, list)) else item
                for item in caps.get(ecodes.EV_ABS, [])
            )
            key_codes = set(
                item[0] if isinstance(item, (tuple, list)) else item
                for item in caps.get(ecodes.EV_KEY, [])
            )
            if (ecodes.ABS_MT_POSITION_X in abs_codes
                    and ecodes.ABS_MT_POSITION_Y in abs_codes
                    and ecodes.BTN_TOUCH in key_codes):
                if DEVICE_NAME and dev.name == DEVICE_NAME:
                    return dev
                candidates.append(dev)
            else:
                dev.close()
        except Exception:
            continue
    if not candidates:
        return None
    # prefer devices whose name looks like a touchscreen
    for dev in candidates:
        if any(s in dev.name.lower() for s in ("touch", "synaptics", "goodix",
                                               "focal", "novatek", "himax", "ilitek")):
            return dev
    return candidates[0]


def get_runtime():
    best = None
    for base in glob.glob("/run/user/*/hypr"):
        try:
            for entry in os.listdir(base):
                path = os.path.join(base, entry)
                if not os.path.isdir(path):
                    continue
                mtime = os.path.getmtime(path)
                if best is None or mtime > best[0]:
                    best = (mtime, os.path.dirname(base), entry)
        except Exception:
            continue
    if best is None:
        return None, None
    return best[1], best[2]


def hyprctl(args, timeout=1):
    runtime, sig = get_runtime()
    if not sig:
        return None
    env = os.environ.copy()
    env["XDG_RUNTIME_DIR"] = runtime
    env["HYPRLAND_INSTANCE_SIGNATURE"] = sig
    try:
        out = subprocess.run(["/usr/bin/hyprctl"] + args, env=env,
                             stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                             timeout=timeout)
        return out.stdout
    except Exception:
        return None


def update_geometry():
    global SCREEN_W, SCREEN_H
    raw = hyprctl(["monitors", "-j"])
    if not raw:
        return
    try:
        monitors = json.loads(raw.decode())
    except Exception:
        return
    mon = None
    for m in monitors:
        if OUTPUT and m.get("name") == OUTPUT:
            mon = m
            break
    if mon is None and monitors:
        mon = monitors[0]
    if not mon:
        return
    w = float(mon.get("width") or 0)
    h = float(mon.get("height") or 0)
    scale = float(mon.get("scale") or 1) or 1.0
    transform = int(mon.get("transform") or 0)
    if w <= 0 or h <= 0:
        return
    if transform in (1, 3, 5, 7):
        w, h = h, w
    SCREEN_W = w / scale
    SCREEN_H = h / scale


def move_cursor(lx, ly):
    x = max(0, min(int(SCREEN_W) - 1, int(lx)))
    y = max(0, min(int(SCREEN_H) - 1, int(ly)))
    hyprctl(["dispatch", f"hl.dsp.cursor.move({{x={x}, y={y}}})"])


def to_logical(x, y):
    if AFFINE:
        a, b, c, d, e, f = AFFINE
        return a * x + b * y + c, d * x + e * y + f
    u = min(max(x / XMAX, 0.0), 1.0)
    v = min(max(y / YMAX, 0.0), 1.0)
    if ROTATE == 1:
        u, v = v, 1.0 - u
    elif ROTATE == 2:
        u, v = 1.0 - u, 1.0 - v
    elif ROTATE == 3:
        u, v = 1.0 - v, u
    if FLIP_X:
        u = 1.0 - u
    if FLIP_Y:
        v = 1.0 - v
    return u * SCREEN_W, v * SCREEN_H


def main():
    global XMAX, YMAX
    dev = None
    while dev is None:
        dev = find_device()
        if dev is None:
            time.sleep(1)
    try:
        XMAX = float(dev.absinfo(ecodes.ABS_MT_POSITION_X).max or 1079)
        YMAX = float(dev.absinfo(ecodes.ABS_MT_POSITION_Y).max or 2339)
    except Exception:
        pass
    update_geometry()
    dev.grab()

    caps = {
        ecodes.EV_REL: [ecodes.REL_X, ecodes.REL_Y,
                        ecodes.REL_WHEEL, ecodes.REL_HWHEEL,
                        ecodes.REL_WHEEL_HI_RES, ecodes.REL_HWHEEL_HI_RES],
        ecodes.EV_KEY: [ecodes.BTN_LEFT, ecodes.KEY_LEFTCTRL],
    }
    ui = UInput(caps, name="touch2pointer", version=1)

    slots = {}
    cur_slot = 0
    active_count = 0
    single = False
    single_moved = 0.0
    single_scroll = False
    single_acc_x = 0.0
    single_acc_y = 0.0
    single_start = None
    last_x = last_y = None
    pending = None
    click_blocked = False
    pinch = False
    pinch_last = None
    pinch_acc = 0.0
    two_mode = None
    scroll_last = None
    scroll_acc_x = 0.0
    scroll_acc_y = 0.0
    last_geom = 0.0

    def click():
        ui.write(ecodes.EV_KEY, ecodes.BTN_LEFT, 1)
        ui.syn()
        # Дать wvkbd время отрисовать нажатую клавишу (подсветка/popup).
        time.sleep(0.09)
        ui.write(ecodes.EV_KEY, ecodes.BTN_LEFT, 0)
        ui.syn()

    def ctrl_wheel(steps):
        steps = max(-5, min(5, steps))
        if steps == 0:
            return
        ui.write(ecodes.EV_KEY, ecodes.KEY_LEFTCTRL, 1)
        ui.write(ecodes.EV_REL, ecodes.REL_WHEEL_HI_RES, steps * 120)
        ui.syn()
        ui.write(ecodes.EV_KEY, ecodes.KEY_LEFTCTRL, 0)
        ui.syn()

    def wheel(steps):
        steps = max(-5, min(5, steps))
        if steps == 0:
            return
        ui.write(ecodes.EV_REL, ecodes.REL_WHEEL, steps)
        ui.syn()

    def hwheel(steps):
        steps = max(-5, min(5, steps))
        if steps == 0:
            return
        ui.write(ecodes.EV_REL, ecodes.REL_HWHEEL, steps)
        ui.syn()

    while True:
        if time.monotonic() - last_geom > 10:
            update_geometry()
            last_geom = time.monotonic()
        r, _, _ = select.select([dev.fd], [], [], 0.03)
        if r:
            for ev in dev.read():
                if ev.type == ecodes.EV_ABS:
                    if ev.code == ecodes.ABS_MT_SLOT:
                        cur_slot = ev.value
                        slots.setdefault(cur_slot, [False, 0, 0])
                    elif ev.code == ecodes.ABS_MT_TRACKING_ID:
                        slots.setdefault(cur_slot, [False, 0, 0])
                        slots[cur_slot][0] = ev.value != -1
                    elif ev.code == ecodes.ABS_MT_POSITION_X:
                        slots.setdefault(cur_slot, [False, 0, 0])[1] = ev.value
                    elif ev.code == ecodes.ABS_MT_POSITION_Y:
                        slots.setdefault(cur_slot, [False, 0, 0])[2] = ev.value
                elif ev.type == ecodes.EV_SYN and ev.code == ecodes.SYN_REPORT:
                    act = [(s, v[1], v[2]) for s, v in slots.items() if v[0]]
                    n = len(act)
                    active_count = n
                    if n == 0:
                        if (single and not single_scroll
                                and single_moved < TAP_THRESHOLD
                                and not click_blocked):
                            if pending:
                                move_cursor(*to_logical(pending[0], pending[1]))
                            click()
                        single = False
                        single_scroll = False
                        single_acc_x = single_acc_y = 0.0
                        single_start = None
                        pending = None
                        click_blocked = False
                        pinch = False
                        pinch_last = None
                        pinch_acc = 0.0
                        two_mode = None
                        scroll_last = None
                        scroll_acc_x = scroll_acc_y = 0.0
                        last_x = last_y = None
                    elif n == 1:
                        pinch = False
                        pinch_last = None
                        pinch_acc = 0.0
                        two_mode = None
                        scroll_last = None
                        scroll_acc_x = scroll_acc_y = 0.0
                        s, x, y = act[0]
                        if not single:
                            single = True
                            single_scroll = False
                            single_moved = 0.0
                            single_acc_x = single_acc_y = 0.0
                            single_start = (x, y)
                            last_x, last_y = x, y
                            pending = (x, y, time.monotonic() + JUMP_DELAY)
                        else:
                            dx = x - last_x if last_x is not None else 0.0
                            dy = y - last_y if last_y is not None else 0.0
                            single_moved += abs(dx) + abs(dy)
                            last_x, last_y = x, y
                            if not single_scroll and single_moved > SCROLL_START:
                                single_scroll = True
                                pending = None
                                single_acc_x = single_acc_y = 0.0
                                # колесо должно уйти в окно под пальцем
                                if single_start is not None:
                                    move_cursor(*to_logical(single_start[0], single_start[1]))
                                # не скроллить накопленным до порога движением
                                dx = 0.0
                                dy = 0.0
                            if single_scroll:
                                single_acc_x = 0.5 * single_acc_x + 0.5 * dx
                                single_acc_y = 0.5 * single_acc_y + 0.5 * dy
                                hi = max(-24, min(24, int(single_acc_y * HI_SENS)))
                                if hi:
                                    ui.write(ecodes.EV_REL, ecodes.REL_WHEEL_HI_RES, hi)
                                    ui.syn()
                                hix = max(-24, min(24, int(single_acc_x * HI_SENS)))
                                if hix:
                                    ui.write(ecodes.EV_REL, ecodes.REL_HWHEEL_HI_RES, hix)
                                    ui.syn()
                    else:
                        pending = None
                        click_blocked = True
                        single = False
                        single_scroll = False
                        single_acc_x = single_acc_y = 0.0
                        single_start = None
                        last_x = last_y = None
                        (_, x1, y1), (_, x2, y2) = act[0], act[1]
                        dist = ((x1 - x2) ** 2 + (y1 - y2) ** 2) ** 0.5
                        cx = (x1 + x2) / 2.0
                        cy = (y1 + y2) / 2.0
                        if not pinch:
                            pinch = True
                            pinch_last = dist
                            pinch_acc = 0.0
                            two_mode = None
                            scroll_last = (cx, cy)
                            scroll_acc_x = scroll_acc_y = 0.0
                        else:
                            d_dist = dist - pinch_last
                            pinch_last = dist
                            dcx = cx - scroll_last[0]
                            dcy = cy - scroll_last[1]
                            scroll_last = (cx, cy)
                            # зафиксировать режим жеста по первому движению
                            if two_mode is None:
                                if abs(d_dist) > 3.0:
                                    two_mode = "pinch"
                                    scroll_acc_x = scroll_acc_y = 0.0
                                elif abs(dcx) + abs(dcy) > 3.0:
                                    two_mode = "scroll"
                                    pinch_acc = 0.0
                            if two_mode == "pinch":
                                pinch_acc += d_dist
                                steps = int(pinch_acc / PINCH_STEP)
                                if steps:
                                    ctrl_wheel(steps)
                                    pinch_acc -= steps * PINCH_STEP
                            elif two_mode == "scroll":
                                scroll_acc_x = 0.5 * scroll_acc_x + 0.5 * dcx
                                scroll_acc_y = 0.5 * scroll_acc_y + 0.5 * dcy
                                hi = max(-24, min(24, int(scroll_acc_y * HI_SENS)))
                                if hi:
                                    ui.write(ecodes.EV_REL, ecodes.REL_WHEEL_HI_RES, hi)
                                    ui.syn()
                                hix = max(-24, min(24, int(scroll_acc_x * HI_SENS)))
                                if hix:
                                    ui.write(ecodes.EV_REL, ecodes.REL_HWHEEL_HI_RES, hix)
                                    ui.syn()

        if pending and active_count == 1 and not pinch and not single_scroll:
            if time.monotonic() >= pending[2]:
                move_cursor(*to_logical(pending[0], pending[1]))
                pending = None


if __name__ == "__main__":
    main()
