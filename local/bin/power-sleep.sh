#!/bin/sh
# Sleep on a short Power press.
#
# The OnePlus pwrkey can deliver several key events for one press and the
# press that wakes the phone is delivered again after resume. Guard against
# both: never queue a second suspend within 10 s and ignore the waking press
# for 5 s after a resume (timestamp written by the systemd-sleep hook).
stamp=/run/omegonel-suspend
now=$(date +%s)
last=$(cat "$stamp" 2>/dev/null || echo 0)
if [ $((now - last)) -lt 10 ]; then
    exit 0
fi
if [ -r /run/omegonel-resume ]; then
    rlast=$(cat /run/omegonel-resume 2>/dev/null || echo 0)
    if [ $((now - rlast)) -lt 5 ]; then
        exit 0
    fi
fi
echo "$now" > "$stamp"
sleep 0.5
exec /usr/bin/systemctl suspend
