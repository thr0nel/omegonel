#!/usr/bin/env bash
# ============================================================================
#  mobile-setup.sh — донастройка телефона (aarch64, mainline-ядро)
# ============================================================================
#  Делает:
#    * маркер ~/.config/omegonel/mobile (включает мобильные бинды в hyprland.lua)
#    * автологин пользователя на tty1 + автостарт Hyprland из login-shell
#    * systemd-сервис touch2pointer (тач = курсор/клик + pinch = Ctrl+Wheel)
#    * seatd (нужен Hyprland при запуске из TTY)
#    * оптимизация системы: sysctl, journald в RAM, Wi-Fi powersave,
#      schedutil/EPP/devfreq (kupfer-perf.service), отключение лишних сервисов
#
#  Требует root (запускается установщиком через sudo).
#  Экранную клавиатуру wvkbd нужно собрать отдельно (AUR), если её нет.
# ============================================================================
set -euo pipefail

USER_NAME="${SUDO_USER:-$(id -un)}"
while (($#)); do
    case "$1" in
        --user) shift; USER_NAME="${1:-$USER_NAME}" ;;
        -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    esac
    shift
done

if [[ $EUID -ne 0 ]]; then
    echo "mobile-setup: запускать через sudo" >&2
    exit 1
fi

PROFILE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_DIR="$(cd "$PROFILE_DIR/../.." && pwd)"
HOME_DIR="$(getent passwd "$USER_NAME" | cut -d: -f6)"
USER_GROUP="$(id -gn "$USER_NAME")"

# 1) мобильный маркер
install -d -o "$USER_NAME" -g "$USER_GROUP" "$HOME_DIR/.config/omegonel"
touch "$HOME_DIR/.config/omegonel/mobile"
chown "$USER_NAME:$USER_GROUP" "$HOME_DIR/.config/omegonel/mobile"

# 1b) профиль монитора: transform/scale (переопределяется mobile.conf)
MOBILE_CONF="$HOME_DIR/.config/omegonel/mobile.conf"
if [[ ! -f "$MOBILE_CONF" ]]; then
    codename=""
    if [[ -r /etc/kupfer/deviceinfo ]]; then
        codename="$(sed -n 's/^deviceinfo_codename="\(.*\)"/\1/p' /etc/kupfer/deviceinfo | head -n1)"
    fi
    transform=1
    case "$codename" in
        *oneplus-fajita*|*oneplus-enchilada*) transform=3 ;;
    esac
    cat > "$MOBILE_CONF" <<EOF
# omegonel mobile profile: monitor transform (0..7) and scale
TRANSFORM=$transform
SCALE=1.5
EOF
    chown "$USER_NAME:$USER_GROUP" "$MOBILE_CONF"
fi

# 2) автологин на tty1
AGETTY="$(command -v agetty || echo /usr/bin/agetty)"
install -d /etc/systemd/system/getty@tty1.service.d
cat > /etc/systemd/system/getty@tty1.service.d/autologin.conf <<EOF
[Service]
ExecStart=
ExecStart=-$AGETTY --autologin $USER_NAME --noreset --noclear - \${TERM}
EOF
systemctl daemon-reload

# 3) автостарт Hyprland из login-shell
BP="$HOME_DIR/.bash_profile"
if ! grep -q OMEGONEL_MOBILE_AUTOSTART "$BP" 2>/dev/null; then
    cat >> "$BP" <<'EOF'

# OMEGONEL_MOBILE_AUTOSTART
if [ "$(tty)" = "/dev/tty1" ] && [ -z "$WAYLAND_DISPLAY" ] && [ -z "$HYPRLAND_INSTANCE_SIGNATURE" ]; then
    if command -v start-hyprland >/dev/null 2>&1; then
        exec start-hyprland >"$HOME/.local/share/hyprland-start.log" 2>&1
    else
        exec Hyprland >"$HOME/.local/share/hyprland-start.log" 2>&1
    fi
fi
EOF
fi
chown "$USER_NAME:$USER_GROUP" "$BP"

# 4) touchscreen -> mouse
pacman -Q python-evdev >/dev/null 2>&1 || pacman -S --needed --noconfirm python-evdev
install -m755 "$PROFILE_DIR/local/bin/touch2pointer.py" /usr/local/bin/touch2pointer.py
install -m644 "$PROFILE_DIR/system/touch2pointer.service" /etc/systemd/system/touch2pointer.service
chmod +x "$HOME_DIR/.local/bin/touch-calibrate.py" 2>/dev/null || true
systemctl daemon-reload
systemctl enable --now touch2pointer

# 5) seatd + группы
pacman -Q seatd >/dev/null 2>&1 || pacman -S --needed --noconfirm seatd
systemctl enable --now seatd
usermod -aG seat,input "$USER_NAME" 2>/dev/null || true

# 5b) Power: KEY_POWER -> suspend, а нажатие, которым телефон разбудили,
# игнорируется. systemd 262 больше не читает /etc/systemd/system-sleep,
# поэтому вместо sleep-хука ставим user-сервис powerkey.service
# (факт сна определяется по расхождению CLOCK_BOOTTIME и CLOCK_MONOTONIC).
install -d -o "$USER_NAME" -g "$USER_GROUP" \
    "$HOME_DIR/.config/systemd/user/default.target.wants"
ln -sf ../powerkey.service \
    "$HOME_DIR/.config/systemd/user/default.target.wants/powerkey.service"
chown -h "$USER_NAME:$USER_GROUP" \
    "$HOME_DIR/.config/systemd/user/default.target.wants/powerkey.service"

# 5b2) squeekboard: юнит установлен (config/systemd/user), но не включается —
# по умолчанию клавиатура райса это wvkbd. Включается через OSK=squeekboard.

# 5c) feedbackd would also handle the alert slider (volume/profile); mask it
install -d -o "$USER_NAME" -g "$USER_GROUP" "$HOME_DIR/.config/systemd/user"
ln -sf /dev/null "$HOME_DIR/.config/systemd/user/fbd-alert-slider.service"
chown -h "$USER_NAME:$USER_GROUP" "$HOME_DIR/.config/systemd/user/fbd-alert-slider.service"

# 6) Экранная клавиатура: squeekboard — основная, wvkbd — запасная
if ! command -v squeekboard >/dev/null 2>&1 &&
   ! command -v wvkbd-mobintl >/dev/null 2>&1; then
    cat >&2 <<'EOF'
mobile-setup: нет ни squeekboard, ни wvkbd-mobintl — Volume Up не покажет клавиатуру.
  Поставьте основную:   pacman -S squeekboard
  Или соберите запасную: omegonel wvkbd-build
EOF
fi

if [[ ! -f "$HOME_DIR/.config/omegonel/touch.conf" ]]; then
    cat >&2 <<'EOF'
mobile-setup: тач использует дефолтный маппинг (rotate=1).
  Если курсор попадает не в точку касания — откалибруйте (3 касания углов):
    ~/.local/bin/touch-calibrate.py
EOF
fi

# 7) Питание и память: zram, быстрый сон, bootmac не блокирует загрузку
pacman -Q zram-generator >/dev/null 2>&1 || pacman -S --needed --noconfirm zram-generator
install -Dm644 "$REPO_DIR/system/zram-generator.conf" /etc/systemd/zram-generator.conf
install -Dm644 "$REPO_DIR/system/sysctl.d/99-zram.conf" /etc/sysctl.d/99-zram.conf
install -Dm644 "$PROFILE_DIR/system/udev/90-bootmac-bluetooth.rules" \
    /etc/udev/rules.d/90-bootmac-bluetooth.rules
install -Dm644 "$PROFILE_DIR/system/systemd/bootmac-bluetooth.service.d/timeout.conf" \
    /etc/systemd/system/bootmac-bluetooth.service.d/timeout.conf
install -Dm644 "$PROFILE_DIR/system/logind.d/20-omegonel-mobile.conf" \
    /etc/systemd/logind.conf.d/20-omegonel-mobile.conf

# Ждать online-сеть при загрузке телефону незачем, а энтропию даёт ядро.
systemctl disable --now NetworkManager-wait-online.service haveged.service 2>/dev/null || true

# 8) Системная оптимизация под телефон (применяется сама при установке):
#    * sysctl: реже сброс грязных страниц на UFS;
#    * journald: журнал только в RAM (не изнашиваем UFS);
#    * NetworkManager: Wi-Fi power save;
#    * kupfer-perf.service: schedutil, EPP balance_power, GPU simple_ondemand;
#    * выключение ненужных на телефоне сервисов (только если установлены).
install -Dm644 "$PROFILE_DIR/system/sysctl.d/99-kupfer-perf.conf" \
    /etc/sysctl.d/99-kupfer-perf.conf
install -Dm644 "$PROFILE_DIR/system/systemd/journald.conf.d/10-kupfer.conf" \
    /etc/systemd/journald.conf.d/10-kupfer.conf
install -Dm644 "$PROFILE_DIR/system/NetworkManager/conf.d/99-kupfer-powersave.conf" \
    /etc/NetworkManager/conf.d/99-kupfer-powersave.conf
install -Dm755 "$PROFILE_DIR/scripts/kupfer-perf.sh" /usr/local/bin/kupfer-perf.sh
install -Dm644 "$PROFILE_DIR/system/systemd/kupfer-perf.service" \
    /etc/systemd/system/kupfer-perf.service
systemctl daemon-reload
systemctl enable --now kupfer-perf.service 2>/dev/null || true
# Журнал переключаем на RAM сразу, без перезагрузки; старые логи на UFS
# подрезаем, чтобы не занимали место.
systemctl restart systemd-journald 2>/dev/null || true
journalctl --vacuum-size=32M >/dev/null 2>&1 || true
# NetworkManager перечитывает конф (reload не рвёт активные соединения).
systemctl reload NetworkManager 2>/dev/null || true
# wifi.powersave применяется при следующем подключении; для активного
# интерфейса включаем power save сразу.
for dev in /sys/class/net/wlan*; do
    [[ -e "$dev" ]] || continue
    iw dev "$(basename "$dev")" set power_save on 2>/dev/null || true
done

# Лишние сервисы: печать, обнаружение в сети, обновления прошивок/пакетов.
for unit in cups.service cups.socket cups.path \
            avahi-daemon.service avahi-daemon.socket \
            packagekit.service fwupd.service fwupd-refresh.timer; do
    if systemctl list-unit-files "$unit" --no-legend 2>/dev/null | grep -q "^$unit[[:space:]]"; then
        systemctl disable --now "$unit" >/dev/null 2>&1 || true
    fi
done

udevadm control --reload 2>/dev/null || true
systemctl daemon-reload
sysctl --system >/dev/null 2>&1 || true
# logind перечитывает InhibitDelayMaxSec только при перезапуске
systemctl restart systemd-logind 2>/dev/null || true
systemctl start systemd-zram-setup@zram0.service 2>/dev/null || true
systemctl start dev-zram0.swap 2>/dev/null || true

echo "mobile-setup: готово (autologin, touch2pointer, seatd, zram, сон, оптимизация)"
