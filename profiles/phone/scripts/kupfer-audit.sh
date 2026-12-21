#!/usr/bin/env bash
# ============================================================================
#  kupfer-audit.sh — аудит нагрузки и энергосбережения телефона
# ============================================================================
#  Только чтение, root не нужен. Запуск: `omegonel perf --audit`.
#  Показывает, что именно ест CPU/RAM/батарею и применились ли тюнинги.
# ============================================================================
set -u

section() { printf '\n=== %s ===\n' "$*"; }

section "Система"
uname -a
cat /etc/hostname 2>/dev/null || true
uptime
printf '\n'
free -h 2>/dev/null || cat /proc/meminfo | head -n 5
if command -v zramctl >/dev/null 2>&1; then
    zramctl 2>/dev/null || true
fi
swapon --show 2>/dev/null || true

section "Топ CPU"
ps -eo pid,pcpu,pmem,rss,comm --sort=-pcpu 2>/dev/null | head -n 13

section "Топ RSS"
ps -eo pid,pcpu,pmem,rss,comm --sort=-rss 2>/dev/null | head -n 13

section "Упавшие юниты"
systemctl --failed --no-pager --no-legend 2>/dev/null || true

section "Включённые системные сервисы"
systemctl list-unit-files --state=enabled --type=service --no-legend 2>/dev/null \
    | awk '{print $1}' | tr '\n' ' '; echo

section "Активные пользовательские сервисы"
systemctl --user list-units --type=service --state=running --no-legend 2>/dev/null \
    | awk '{print $1}' | tr '\n' ' '; echo

section "CPU: governor и EPP"
for f in /sys/devices/system/cpu/cpufreq/policy*/scaling_governor; do
    [[ -r "$f" ]] || continue
    pol="$(basename "$(dirname "$f")")"
    gov="$(cat "$f" 2>/dev/null)"
    epp_file="$(dirname "$f")/energy_performance_preference"
    epp=""
    [[ -r "$epp_file" ]] && epp="$(cat "$epp_file" 2>/dev/null)"
    printf '%s: governor=%s epp=%s\n' "$pol" "$gov" "${epp:-н/д}"
done

section "GPU/devfreq"
for df in /sys/class/devfreq/* /sys/class/kgsl/kgsl-3d0/devfreq; do
    [[ -r "$df/governor" ]] || continue
    printf '%s: %s\n' "$df" "$(cat "$df/governor" 2>/dev/null)"
done

section "Температуры"
for tz in /sys/class/thermal/thermal_zone*; do
    [[ -r "$tz/temp" ]] || continue
    temp="$(cat "$tz/temp" 2>/dev/null)"
    name="$(cat "$tz/type" 2>/dev/null || echo zone)"
    [[ "$temp" =~ ^-?[0-9]+$ ]] || continue
    if (( temp > 1000 )); then
        printf '%s: %d.%d°C\n' "$name" "$((temp / 1000))" "$(((temp % 1000) / 100))"
    else
        printf '%s: %s°C\n' "$name" "$temp"
    fi
done

section "Журнал"
journalctl --disk-usage 2>/dev/null || true
ls -ld /var/log/journal /run/log/journal 2>/dev/null || true

section "Параметры ядра"
sysctl vm.laptop_mode vm.dirty_writeback_centisecs kernel.nmi_watchdog 2>/dev/null || true

section "Wi-Fi power save"
if command -v iw >/dev/null 2>&1; then
    for dev in /sys/class/net/wlan*; do
        [[ -e "$dev" ]] || continue
        printf '%s: ' "$(basename "$dev")"
        iw dev "$(basename "$dev")" get power_save 2>/dev/null | sed 's/^power_save: //' || echo "?"
    done
fi

section "Hyprland"
if command -v hyprctl >/dev/null 2>&1; then
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    if [[ -z "${HYPRLAND_INSTANCE_SIGNATURE:-}" && -d "$XDG_RUNTIME_DIR/hypr" ]]; then
        HYPRLAND_INSTANCE_SIGNATURE="$(ls -1 "$XDG_RUNTIME_DIR/hypr" 2>/dev/null | head -n1)"
        export HYPRLAND_INSTANCE_SIGNATURE
    fi
    for opt in decoration:blur:enabled decoration:shadow:enabled animations:enabled misc:vfr; do
        printf '%s: ' "$opt"
        hyprctl getoption "$opt" 2>/dev/null | head -n1 || echo "?"
    done
fi

section "Загрузка (systemd-analyze)"
systemd-analyze 2>/dev/null | head -n 2 || true
systemd-analyze blame --no-pager 2>/dev/null | head -n 10 || true

exit 0
