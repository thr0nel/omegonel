#!/usr/bin/env bash
# ============================================================================
#  hw-setup.sh — системная адаптация под железо (root)
# ============================================================================
#  Идемпотентно настраивает то, что нельзя положить в ~/.config:
#
#    * udev-правила: яркость панели и подсветка клавиатуры для группы video;
#    * группу i2c и модуль i2c-dev для DDC/CI (внешние мониторы);
#    * права пользователя: video, input, i2c;
#    * nvidia_drm.modeset=1 для Wayland на NVIDIA;
#    * microcode в initramfs (mkinitcpio), если пакет уже установлен;
#    * systemd-сервисы: power-profiles-daemon, bluetooth, thermald,
#      fstrim/fwupd timers, asusd/supergfxd на ASUS, switcheroo-control
#      на гибридной графике.
#
#  Запуск (установщик вызывает сам):
#      sudo ./scripts/hw-setup.sh --user $USER
#      sudo ./scripts/hw-setup.sh --user $USER --dry-run
#      sudo ./scripts/hw-setup.sh --user $USER --no-initramfs
#
#  Скрипт не меняет загрузчик, разделы и менеджер входа.
# ============================================================================
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_USER="${SUDO_USER:-$(id -un)}"
DRY_RUN=0
DO_INITRAMFS=1
ERRORS=0

while (($#)); do
    case "$1" in
        --user)
            shift
            [[ $# -gt 0 ]] || { echo "hw-setup: --user требует имя" >&2; exit 2; }
            TARGET_USER="$1"
            ;;
        --dry-run)      DRY_RUN=1 ;;
        --no-initramfs) DO_INITRAMFS=0 ;;
        -h|--help)
            sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "hw-setup: неизвестный аргумент: $1" >&2
            exit 2
            ;;
    esac
    shift
done

say()  { printf '\n==> %s\n' "$*"; }
ok()   { printf '  ✓ %s\n' "$*"; }
warn() { printf '  ! %s\n' "$*"; }
fail() { printf '  ✗ %s\n' "$*" >&2; ERRORS=$((ERRORS + 1)); }

have() { command -v "$1" >/dev/null 2>&1; }

run() {
    if (( DRY_RUN )); then
        printf '  [dry-run] %s\n' "$*"
        return 0
    fi
    "$@"
}

is_root() { (( EUID == 0 )); }

if (( ! DRY_RUN )) && ! is_root; then
    echo "hw-setup: нужен root (sudo $0 --user $TARGET_USER)" >&2
    exit 1
fi

# shellcheck source=/dev/null
if [[ -r "$REPO_DIR/scripts/hw-detect.sh" ]]; then
    . "$REPO_DIR/scripts/hw-detect.sh"
fi
have_hw() { declare -F "$1" >/dev/null 2>&1; }

write_file() {
    local path="$1" mode="$2" content="$3"
    if (( DRY_RUN )); then
        printf '  [dry-run] записать %s (%s)\n' "$path" "$mode"
        return 0
    fi
    mkdir -p "$(dirname "$path")" || return 1
    printf '%s' "$content" >"$path" || return 1
    chmod "$mode" "$path" || return 1
}

# ---------------------------------------------------------------------------
#  1. Права и udev
# ---------------------------------------------------------------------------
setup_groups() {
    say "Права пользователя $TARGET_USER"
    if ! id "$TARGET_USER" >/dev/null 2>&1; then
        warn "пользователь $TARGET_USER не найден — группы пропущены"
        return 0
    fi
    local group
    for group in video input i2c audio; do
        getent group "$group" >/dev/null 2>&1 || continue
        if id -nG "$TARGET_USER" 2>/dev/null | tr ' ' '\n' | grep -qx "$group"; then
            ok "уже в группе $group"
        elif run usermod -aG "$group" "$TARGET_USER"; then
            if (( DRY_RUN )); then
                ok "будет добавлен в группу $group"
            else
                ok "добавлен в группу $group (нужен перелогин)"
            fi
        else
            warn "не удалось добавить в группу $group"
        fi
    done
}

setup_udev() {
    say "udev: яркость панели и подсветка клавиатуры"
    local src="$REPO_DIR/system/udev/90-omegonel-hardware.rules"
    local dst="/etc/udev/rules.d/90-omegonel-hardware.rules"
    if [[ -r "$src" ]]; then
        if (( DRY_RUN )); then
            printf '  [dry-run] install -Dm644 %s %s\n' "$src" "$dst"
        elif install -Dm644 "$src" "$dst"; then
            ok "$dst"
        else
            fail "не удалось установить $dst"
        fi
    else
        write_file "$dst" 644 '# omegonel: backlight for video group
ACTION=="add|change", SUBSYSTEM=="backlight", RUN+="/bin/chgrp video /sys/class/backlight/%k/brightness", RUN+="/bin/chmod 0664 /sys/class/backlight/%k/brightness"
ACTION=="add|change", SUBSYSTEM=="leds", KERNEL=="*kbd_backlight", RUN+="/bin/chgrp video /sys/class/leds/%k/brightness", RUN+="/bin/chmod 0664 /sys/class/leds/%k/brightness"
' && ok "$dst"
    fi

    # i2c-dev нужен monbright для внешних мониторов по DDC/CI.
    local modconf="/etc/modules-load.d/omegonel-i2c-dev.conf"
    write_file "$modconf" 644 "i2c-dev
" && ok "$modconf"

    if have udevadm; then
        run udevadm control --reload-rules || warn "udevadm control --reload-rules"
        # --action=add: правило должно сработать сразу, без перезагрузки.
        run udevadm trigger --action=add --subsystem-match=backlight || true
        run udevadm trigger --action=add --subsystem-match=leds || true
    fi
    if have modprobe; then
        run modprobe i2c-dev 2>/dev/null || warn "модуль i2c-dev не загрузился"
    fi
}

# ---------------------------------------------------------------------------
#  2. NVIDIA / гибридная графика / платформенные профили
# ---------------------------------------------------------------------------
setup_gpu() {
    say "GPU и питание"
    if have_hw hw_gpu_has && hw_gpu_has nvidia; then
        write_file "/etc/modprobe.d/omegonel-nvidia.conf" 644 "# omegonel: Wayland/KMS на NVIDIA
options nvidia_drm modeset=1
" && ok "nvidia_drm.modeset=1"
    fi

    if have_hw hw_hybrid && hw_hybrid; then
        ok "гибридная графика: $(hw_gpu_vendors_all | tr '\n' ' ' | sed 's/ *$//')"
        warn "для запуска игры на dGPU используйте prime-run (NVIDIA) или switcheroo"
    fi

    if have_hw hw_is_asus && hw_is_asus && hw_is_laptop; then
        ok "ASUS: $(hw_model)"
        if [[ -n "$(hw_platform_profile)" ]]; then
            ok "platform_profile: $(hw_platform_profile) (доступно: $(hw_platform_profile_choices))"
        fi
        local bat
        bat="$(hw_batteries | head -n1)"
        if [[ -n "$bat" && -e "/sys/class/power_supply/$bat/charge_control_end_threshold" ]]; then
            ok "лимит заряда батареи поддерживается: omegonel battery limit 80"
        fi
    fi
}

# ---------------------------------------------------------------------------
#  3. Microcode в initramfs (только mkinitcpio)
# ---------------------------------------------------------------------------
setup_microcode() {
    (( DO_INITRAMFS )) || { warn "microcode/initramfs пропущен (--no-initramfs)"; return 0; }
    local cpu pkg
    if have_hw hw_cpu_vendor; then cpu="$(hw_cpu_vendor)"; else cpu="other"; fi
    case "$cpu" in
        amd) pkg=amd-ucode ;;
        intel) pkg=intel-ucode ;;
        *) return 0 ;;
    esac

    if ! have pacman || ! pacman -Q "$pkg" >/dev/null 2>&1; then
        warn "$pkg не установлен — microcode пропущен"
        return 0
    fi
    if [[ ! -f /etc/mkinitcpio.conf ]] || ! have mkinitcpio; then
        warn "mkinitcpio не используется — добавьте microcode вручную для $pkg"
        return 0
    fi

    if grep -qE '^HOOKS=.*\bmicrocode\b' /etc/mkinitcpio.conf; then
        ok "microcode уже в HOOKS"
        return 0
    fi

    say "microcode: $pkg в initramfs"
    if (( DRY_RUN )); then
        printf '  [dry-run] добавить microcode в HOOKS и выполнить mkinitcpio -P\n'
        return 0
    fi
    cp -a /etc/mkinitcpio.conf "/etc/mkinitcpio.conf.omegonel.$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
    if grep -qE '^HOOKS=.*\bautodetect\b' /etc/mkinitcpio.conf; then
        sed -i -E '/^HOOKS=/ s/\bautodetect\b/autodetect microcode/' /etc/mkinitcpio.conf
    else
        sed -i -E '/^HOOKS=/ s/\(/\(microcode /' /etc/mkinitcpio.conf
    fi
    if grep -qE '^HOOKS=.*\bmicrocode\b' /etc/mkinitcpio.conf; then
        ok "HOOKS обновлён"
    else
        fail "не удалось добавить microcode в HOOKS"
        return 0
    fi
    if mkinitcpio -P; then
        ok "initramfs пересобран"
    else
        fail "mkinitcpio -P завершился с ошибкой (проверьте /etc/mkinitcpio.conf)"
    fi
}

# ---------------------------------------------------------------------------
#  4. Сервисы
# ---------------------------------------------------------------------------
unit_exists() {
    systemctl list-unit-files "$1" 2>/dev/null | grep -q "^$1"
}

enable_unit() {
    local unit="$1" start="${2:-yes}"
    unit_exists "$unit" || { warn "$unit не установлен — пропущено"; return 0; }
    if systemctl is-enabled --quiet "$unit" 2>/dev/null; then
        ok "$unit уже включён"
    elif (( DRY_RUN )); then
        printf '  [dry-run] systemctl enable %s\n' "$unit"
        return 0
    elif systemctl enable "$unit" >/dev/null 2>&1; then
        ok "$unit включён"
    else
        warn "не удалось включить $unit"
        return 0
    fi
    if [[ "$start" == yes ]] && (( ! DRY_RUN )); then
        systemctl start "$unit" >/dev/null 2>&1 || warn "не удалось запустить $unit"
    fi
}

setup_services() {
    say "Сервисы оборудования"

    if have pacman && pacman -Q tlp >/dev/null 2>&1; then
        warn "tlp установлен — power-profiles-daemon не включаю (конфликт)"
    else
        enable_unit power-profiles-daemon.service
    fi

    if have_hw hw_has_bluetooth && hw_has_bluetooth && have pacman && pacman -Q bluez >/dev/null 2>&1; then
        enable_unit bluetooth.service
    fi

    if have_hw hw_cpu_vendor && [[ "$(hw_cpu_vendor)" == intel ]]; then
        enable_unit thermald.service
    fi

    enable_unit fstrim.timer
    enable_unit fwupd-refresh.timer no

    if have_hw hw_hybrid && hw_hybrid; then
        if have supergfxctl; then
            ok "гибридной графикой управляет supergfxctl"
        else
            enable_unit switcheroo-control.service
        fi
    fi

    if have_hw hw_is_asus && hw_is_asus && hw_is_laptop; then
        enable_unit asusd.service
        enable_unit supergfxd.service
    fi
}

# ---------------------------------------------------------------------------
#  5. Итог
# ---------------------------------------------------------------------------
main() {
    printf '\n  omegonel: адаптация под железо\n'
    if (( DRY_RUN )); then
        printf '  режим: dry-run, ничего не меняется\n'
    fi
    setup_groups
    setup_udev
    setup_gpu
    setup_microcode
    setup_services

    printf '\n'
    if (( ERRORS )); then
        warn "завершено с предупреждениями: $ERRORS"
        exit 1
    fi
    ok "системная адаптация завершена"
    if (( ! DRY_RUN )); then
        printf '  Группы применяются после перелогина. Проверка: omegonel hardware && omegonel doctor\n'
    fi
}

main
