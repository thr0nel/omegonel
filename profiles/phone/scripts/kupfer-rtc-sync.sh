#!/bin/sh
# Write sane NTP-synced system time to RTC. Exits 0 even if RTC is read-only
# (missing allow-set-time in DT => ENODEV); logs the failure once per run.
if [ "$(timedatectl show -p NTPSynchronized --value 2>/dev/null)" != "yes" ]; then
    exit 0
fi
err=$(/usr/bin/hwclock --systohc 2>&1) || logger -t kupfer-rtc-sync "hwclock --systohc failed: $err"
exit 0
