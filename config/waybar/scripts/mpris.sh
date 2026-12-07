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
# Оптимизация: скрипт больше не опрашивает playerctl по несколько раз
# в секунду. Пока играет трек — статус/метаданные читаются раз в секунду,
# на паузе — метаданные только при смене статуса или раз в 5 секунд,
# без игрока — playerctl вызывается раз в 2 секунды. Кадры пульсации
# (10 Гц) не порождают процессов вообще.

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

TICK=0.10            # период кадра пульсации
PLAYER_RECHECK=5     # как часто заново искать список плееров (играет)
PAUSED_META_REFRESH=5 # обновлять метаданные на паузе (сек)
SEP=$'\x1f'          # разделитель полей в одном вызове playerctl

title=""
artist=""
icon="$ICON_MUSIC"
source="other"
status=""
player=""
has_player=0
compact_part=""
full_part=""
last_out=""
frame=0
last_status_check=0
last_meta=0
last_player_check=-999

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

emit() {
    # Пустые кадры при отсутствии плеера не спамим: waybar получает
    # ровно одно изменение состояния.
    [ "$1" = "$last_out" ] && return
    printf '%s\n' "$1"
    last_out="$1"
}

emit_empty() {
    emit '{"text":"","class":"empty","tooltip":""}'
}

pick_player() {
    local players p st
    players="$(playerctl -l 2>/dev/null)"
    if [ -z "$players" ]; then
        player=""
        has_player=0
        status=""
        return 1
    fi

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

    [ -n "$player" ] || return 1
    has_player=1
    return 0
}

refresh_metadata() {
    local ptitle partist url haystack

    # title / artist / url одним вызовом playerctl.
    IFS="$SEP" read -r ptitle partist url < <(
        playerctl -p "$player" metadata \
            --format "{{title}}${SEP}{{artist}}${SEP}{{xesam:url}}" 2>/dev/null
    )
    [ -n "${ptitle:-}" ] || ptitle=""
    [ -n "${partist:-}" ] || partist=""
    [ -n "${url:-}" ] || url=""

    # Определение сервиса по имени плеера и URL трека (без fork на tr).
    haystack="${player,,} ${url,,}"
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

    # Убираем дату вида «(2026.11.03 16:56)» в конце названия — средствами bash.
    if [[ "$ptitle" =~ [[:space:]]*\([0-9]{4}\.[0-9]{2}\.[0-9]{2}([[:space:]]+[0-9]{2}:[0-9]{2}(:[0-9]{2})?)?\)[[:space:]]*$ ]]; then
        ptitle="${ptitle%"${BASH_REMATCH[0]}"}"
    fi

    compact_part="$(pango_escape "${partist:-$ptitle}")"
    full_part="$(pango_escape "${ptitle:-$partist}")"
}

pick_player || { emit_empty; }

while :; do
    now=$SECONDS

    # ---------------------------------------------------------------- плеер --
    if [ "$has_player" -eq 0 ] || [ $((now - last_player_check)) -ge "$PLAYER_RECHECK" ]; then
        last_player_check=$now
        if ! pick_player; then
            emit_empty
            sleep 2
            frame=$((frame + 1))
            continue
        fi
        refresh_metadata
        last_meta=$now
        last_status_check=$now
    fi

    # --------------------------------------------------------------- статус --
    if [ $((now - last_status_check)) -ge 1 ]; then
        last_status_check=$now
        new_status="$(playerctl -p "$player" status 2>/dev/null)"
        if [ -z "$new_status" ]; then
            # Плеер закрылся между проверками — перечитываем список.
            has_player=0
            player=""
            last_player_check=-999
            emit_empty
            sleep 1
            continue
        fi
        if [ "$new_status" != "$status" ]; then
            status="$new_status"
            refresh_metadata
            last_meta=$now
        fi
    fi

    # ----------------------------------------------------------- метаданные --
    if [ "$status" = "Playing" ]; then
        if [ $((now - last_meta)) -ge 1 ]; then
            refresh_metadata
            last_meta=$now
        fi
    elif [ $((now - last_meta)) -ge "$PAUSED_META_REFRESH" ]; then
        refresh_metadata
        last_meta=$now
    fi

    # --------------------------------------------------------------- вывод ---
    if [ "$has_player" -eq 0 ]; then
        emit_empty
        sleep 2
        frame=$((frame + 1))
        continue
    fi

    # read — встроенная команда, без запуска cat. Важно: `$(<file 2>/dev/null)`
    # в bash не работает (лишний redirect отключает спец-обработку).
    mode=""
    read -r mode 2>/dev/null < "$STATE_FILE" || true
    [ "$mode" = "full" ] || mode="compact"

    if [ "$mode" = "full" ]; then
        text_part="$full_part"
        cls="lavender"
    else
        text_part="$compact_part"
        cls="mint"
    fi

    pulsing=0
    icon_markup="$icon"
    if [ "$status" = "Playing" ] && { [ "$source" = "spotify" ] || [ "$source" = "yandex" ]; }; then
        pulsing=1
        if [ "$mode" = "full" ]; then
            palette=("${PULSE_LAVENDER[@]}")
        else
            palette=("${PULSE_MINT[@]}")
        fi
        idx=$((frame % ${#palette[@]}))
        icon_markup="<span foreground=\"${palette[$idx]}\">$icon</span>"
    fi

    text="$icon_markup  $text_part"
    emit "{\"text\":\"$(json_escape "$text")\",\"class\":\"$cls\",\"tooltip\":\"\"}"

    if [ "$pulsing" -eq 1 ]; then
        sleep "$TICK"
        frame=$((frame + 1))
    else
        sleep 1
    fi
done
