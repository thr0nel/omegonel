#!/bin/sh
# Ignore the power-key press that wakes the phone from suspend.
if [ -r /run/omegonel-resume ]; then
    last=$(cat /run/omegonel-resume 2>/dev/null || echo 0)
    now=$(date +%s)
    if [ $((now - last)) -lt 4 ]; then
        exit 0
    fi
fi
sleep 0.5
exec /usr/bin/systemctl suspend
