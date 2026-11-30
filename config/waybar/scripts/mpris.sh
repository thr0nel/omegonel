#!/usr/bin/env bash
# ~/.config/waybar/scripts/mpris.sh
#
# Плеер для Waybar.
#
# Компактный режим (по умолчанию): иконка сервиса + только автор,
# таблетка мятная.
# Полный режим: иконка сервиса + только название трека,
# таблетка лавандовая.
# Режим переключается ЛКМ (scripts/mpris_toggle.sh).
#
# Для Spotify и Яндекс Музыки во время воспроизведения иконка «дышит»
# (пульсирует только сам символ, текст не трогаем). Для остальных
# источников и на паузе иконка статичная.
#
# Скрипт работает непрерывно: метаданные обновляются раз в секунду,
# а кадры пульсации выдаются чаще, чтобы анимация была плавной.

set -u

STATE_DIR="${XDG_RUNTIME_DIR:-/tmp}/waybar-mpris"
STATE_FILE="$STATE_DIR/mode"
mkdir -p "$STATE_DIR"

ICON_SPOTIFY=$'\uf1bc'
ICON_YOUTUBE=$'\uf16a'
ICON_YANDEX=$'\uf001'
ICON_UMSCHOOL=$'\U000f18fb'
ICON_MUSIC=$'\uf001'

# Кадры «дыхания» иконки: от цвета текста к цвету фона и обратно.
PULSE_MINT=(
    "#14201b" "#1d3028" "#284537" "#356049" "#437d5f" "#529a75"
    "#63b78c" "#71cfa0" "#63b78c" "#529a75" "#437d5f" "#356049"
)
PULSE_LAVENDER=(
    "#1b1b2b" "#26263a" "#32324b" "#40405e" "#505074" "#64648c"
    "#7b7ba5" "#9494bd" "#7b7ba5" "#64648c" "#505074" "#40405e"
)

TICK=0.08           # период кадра пульсации
REFRESH_TICKS=12    # раз в ~1 секунду обновляем метаданные

title=""
artist=""
icon="$ICON_MUSIC"
source="other"
status=""
has_player=0
compact_part=""
full_part=""

pango_escape() {
    local s="$1"
    s="${s//&/&amp;}"
    s="${s//</&lt;}"
    s="${s//>/&gt;}"
    printf '%s' "$s"
}

json_escape() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//$'\n'/ }"
    s="${s//$'\r'/ }"
    s="${s//$'\t'/ }"
    printf '%s' "$s"
}

refresh_metadata() {
    local players player st haystack ptitle partist esc_title esc_artist

    players="$(playerctl -l 2>/dev/null)"
    if [ -z "$players" ]; then
        has_player=0
        return
    fi
    has_player=1

    # Активный плеер: первый играющий, иначе первый из списка.
    player=""
    status=""
    while IFS= read -r p; do
        [ -n "$p" ] || continue
        st="$(playerctl -p "$p" status 2>/dev/null)"
        if [ -z "$player" ]; then
            player="$p"
            status="$st"
        fi
        if [ "$st" = "Playing" ]; then
            player="$p"
            status="$st"
            break
        fi
    done <<< "$players"

    ptitle="$(playerctl -p "$player" metadata --format '{{title}}' 2>/dev/null)"
    partist="$(playerctl -p "$player" metadata --format '{{artist}}' 2>/dev/null)"
    local url
    url="$(playerctl -p "$player" metadata --format '{{xesam:url}}' 2>/dev/null)"

    # Определение сервиса по имени плеера и URL трека.
    haystack="$(printf '%s %s' "$player" "$url" | tr '[:upper:]' '[:lower:]')"
    icon="$ICON_MUSIC"
    source="other"

    case "$haystack" in
        *umschool*)
            source="umschool"
            icon="$ICON_UMSCHOOL"
            # У Умскул в метаданных нет нормального автора — подставляем свой.
            partist="Умскул"
            ;;
        *spotify*)
            source="spotify"
            icon="$ICON_SPOTIFY"
            ;;
        *yandex*)
            source="yandex"
            icon="$ICON_YANDEX"
            ;;
        *youtube*|*youtu.be*)
            source="youtube"
            icon="$ICON_YOUTUBE"
            ;;
    esac

    # Убираем дату вида «(2026.11.03 16:56)» в конце названия.
    ptitle="$(printf '%s' "$ptitle" | sed -E 's/[[:space:]]*\([0-9]{4}\.[0-9]{2}\.[0-9]{2}([[:space:]]+[0-9]{2}:[0-9]{2}(:[0-9]{2})?)?\)[[:space:]]*$//')"

    esc_title="$(pango_escape "$ptitle")"
    esc_artist="$(pango_escape "$partist")"
    compact_part="${esc_artist:-$esc_title}"
    full_part="${esc_title:-$esc_artist}"
}

frame=0
refresh_metadata

while :; do
    if [ "$frame" -ne 0 ] && [ $((frame % REFRESH_TICKS)) -eq 0 ]; then
        refresh_metadata
    fi

    mode="$(cat "$STATE_FILE" 2>/dev/null || printf 'compact')"
    [ "$mode" = "full" ] || mode="compact"

    if [ "$has_player" -eq 0 ]; then
        printf '{"text":"","class":"empty","tooltip":""}\n'
        sleep 0.5
        frame=$((frame + 1))
        continue
    fi

    if [ "$mode" = "full" ]; then
        text_part="$full_part"
        cls="lavender"
    else
        text_part="$compact_part"
        cls="mint"
    fi

    icon_markup="$icon"
    if [ "$status" = "Playing" ] && { [ "$source" = "spotify" ] || [ "$source" = "yandex" ]; }; then
        if [ "$mode" = "full" ]; then
            palette=("${PULSE_LAVENDER[@]}")
        else
            palette=("${PULSE_MINT[@]}")
        fi
        idx=$((frame % ${#palette[@]}))
        icon_markup="<span foreground=\"${palette[$idx]}\">$icon</span>"
    fi

    text="$icon_markup  $text_part"
    printf '{"text":"%s","class":"%s","tooltip":""}\n' \
        "$(json_escape "$text")" "$cls"

    sleep "$TICK"
    frame=$((frame + 1))
done
