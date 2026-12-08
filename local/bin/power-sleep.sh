#!/bin/sh
# OnePlus power button: short press locks + turns the screen off,
# the next press wakes the display (hyprlock stays for unlock).
if pgrep -x hyprlock >/dev/null 2>&1; then
    hyprctl dispatch dpms on
else
    hyprlock &
    sleep 0.25
    hyprctl dispatch dpms off
fi
