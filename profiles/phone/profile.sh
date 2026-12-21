#!/usr/bin/env bash
# ============================================================================
#  profiles/phone/profile.sh — хуки телефонного профиля (aarch64/mainline)
# ============================================================================
#  Подключается install.sh, когда профиль определён как phone.
#  Здесь только «что именно»; «когда» решает ядро (hw-detect/install.sh).
# ============================================================================

# Пакеты, которых нет на aarch64 или которые конфликтуют с телефоном.
profile_filter_packages() {
    local mp
    for mp in "$@"; do
        case "$mp" in
            # linux/linux-headers заменяет mainline-ядро устройства; whisper-cpp
            # на aarch64 нет; rfkill/sddm/uwsm/base/base-devel/alsa-ucm-conf/
            # sof-firmware — x86-десктопные или конфликтующие пакеты.
            linux|linux-headers|whisper-cpp|rfkill|sddm|uwsm|base|base-devel|alsa-ucm-conf|sof-firmware)
                continue ;;
            # Телефону не нужны десктопные тяжёлые/неиспользуемые вещи:
            # hyprlock — крашится на Adreno и не используется (hypridle
            # выключен); dunst — дублирует встроенный NotificationServer
            # Quickshell; cava — аудио-визуализатор из nvim; foot — второй
            # терминал (рабочий — kitty).
            hyprlock|dunst|cava|foot)
                continue ;;
        esac
        printf '%s\n' "$mp"
    done
}

# AUR-пакеты, которые телефону не нужны: mpvpaper-git — видео-обои,
# программное декодирование mpv на Adreno — лишний нагрев и батарея.
profile_filter_aur_packages() {
    local mp
    for mp in "$@"; do
        case "$mp" in
            mpvpaper-git) continue ;;
        esac
        printf '%s\n' "$mp"
    done
}

# Значения по умолчанию для телефонного профиля (до меню/выбора приложений).
profile_defaults() {
    # Live-субтитры: whisper.cpp на 6 потоках слишком тяжёл для телефона
    # (нагрев, батарея); включается явно флагом --with-lyrics-asr.
    if (( ! LYRICS_ASR_SET )); then
        LYRICS_ASR=0
        LYRICS_ASR_SET=1
    fi
}

# То, что нужно только телефону:
#  * pipewire-jack — иначе pacman спросит провайдера jack и зависнет без TTY;
#  * squeekboard — экранная клавиатура Phosh (extra), работает через
#    input-method-v2 (Hyprland >= 0.4x). wvkbd остаётся запасным вариантом.
profile_packages() {
    printf '%s\n' pipewire-jack squeekboard
}

# GPU/CPU/Wi-Fi драйверы (AMD/Intel/NVIDIA, vendor-прошивки) на телефоне
# не нужны: SoC обслуживает mainline-ядро и device-пакеты.
profile_wants_vendor_packages() { return 1; }

# squeekboard берёт раскладки из GNOME input-sources. Пустой список = пустая
# клавиатура ("No system layout present"), поэтому задаём us+ru один раз.
configure_osk() {
    have squeekboard || return 0
    (( DRY_RUN )) && { info "[dry-run] gsettings set org.gnome.desktop.input-sources sources"; return 0; }
    local sources
    sources="$(gsettings get org.gnome.desktop.input-sources sources 2>/dev/null || true)"
    case "$sources" in
        ""|"[]"|"@a(ss) []")
            if gsettings set org.gnome.desktop.input-sources sources \
                "[('xkb','us'),('xkb','ru')]" 2>/dev/null; then
                ok "раскладки экранной клавиатуры: us, ru"
            else
                warn "не удалось задать раскладки squeekboard (нет сессии dconf)"
            fi
            ;;
    esac
}

# Донастройка телефона после конфигов: автологин, touch2pointer, seatd, zram,
# питание (scripts/mobile-setup.sh) и раскладки экранной клавиатуры.
profile_post_install() {
    local script="$PROFILE_DIR/scripts/mobile-setup.sh"
    local user="${SUDO_USER:-$(id -un)}"
    if (( DRY_RUN )); then
        info "[dry-run] $SUDO bash $script --user $user"
        configure_osk
        return 0
    fi
    if [[ ! -x "$script" ]]; then
        warn "профиль phone: не найден $script"
        return 0
    fi
    if $SUDO bash "$script" --user "$user"; then
        ok "мобильный профиль настроен"
    else
        warn "mobile-setup завершился с ошибкой"
    fi
    configure_osk
}