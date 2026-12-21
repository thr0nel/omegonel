#!/usr/bin/env python3
"""OnePlus Alert Slider -> Hyprland workspaces.

The mainline "Alert slider" device exposes EV_ABS / ABS_MISC with values
0, 1, 2 (three physical positions). Hyprland cannot bind ABS events, so this
small daemon watches the device and focuses workspace 1/2/3 on changes.
"""
import glob
import os
import select
import subprocess
import time

from evdev import InputDevice, ecodes, list_devices

DEV_NAME = os.environ.get("ALERT_SLIDER_DEVICE", "Alert slider")
# 0 -> workspace 1, 1 -> 2, 2 -> 3. Swap the values here if the physical
# order is inverted (top/middle/bottom).
WS = {0: 1, 1: 2, 2: 3}


def find_device():
    for path in list_devices():
        try:
            dev = InputDevice(path)
            if dev.name == DEV_NAME:
                return dev
            dev.close()
        except Exception:
            continue
    return None


def runtime():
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
        return None, None
    return best[1], best[2]


def focus(ws):
    rt, sig = runtime()
    if not sig:
        return
    env = os.environ.copy()
    env["XDG_RUNTIME_DIR"] = rt
    env["HYPRLAND_INSTANCE_SIGNATURE"] = sig
    try:
        subprocess.run(
            ["/usr/bin/hyprctl", "dispatch",
             f"hl.dsp.focus({{workspace={ws}}})"],
            env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            timeout=1,
        )
    except Exception:
        pass


def main():
    dev = None
    while dev is None:
        dev = find_device()
        if dev is None:
            time.sleep(1)
    try:
        last = dev.absinfo(ecodes.ABS_MISC).value
    except Exception:
        last = None
    print(f"alert-slider: ready on {dev.path} ({dev.name}), last={last}",
          flush=True)

    def apply(value):
        nonlocal last
        if value == last:
            return
        last = value
        ws = WS.get(value)
        print(f"alert-slider: value={value} -> workspace {ws}", flush=True)
        if ws:
            focus(ws)

    while True:
        try:
            ready, _, _ = select.select([dev.fd], [], [], 0.2)
        except Exception:
            time.sleep(0.2)
            ready = []
        if ready:
            try:
                for ev in dev.read():
                    if (ev.type == ecodes.EV_ABS
                            and ev.code == ecodes.ABS_MISC):
                        apply(ev.value)
            except Exception:
                pass
        # запасной путь: некоторые gpio-keys не доставляют события второму
        # читателю, но обновляют состояние ABS — опрашиваем его.
        try:
            apply(dev.absinfo(ecodes.ABS_MISC).value)
        except Exception:
            pass


if __name__ == "__main__":
    main()
