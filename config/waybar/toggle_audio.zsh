#!/bin/zsh

# Переключатель вывода звука: наушники <-> колонка.
# Устройства ищутся по стабильному фрагменту имени (node.name), а не по
# числовым id: в PipeWire id меняются при каждой перезагрузке/переподключении.
#
# Оптимизация: для отрисовки иконки теперь достаточно одного
# `pactl get-default-sink` и сравнения имени с шаблоном. Полный перебор
# sink'ов (pactl list short sinks) выполняется только по клику, когда
# действительно нужно узнать полное имя целевого устройства.

SPEAKERS_PATTERN="OK-534S"                 # Колонка (Jieli OK-534S)
HEADPHONES_PATTERN="USB_Audio_Device"      # Наушники (C-Media USB Audio Device)

# Находит полное имя sink'а по фрагменту node.name.
find_sink() {
    local pattern="$1"
    pactl list short sinks 2>/dev/null \
        | awk -v pat="$pattern" 'index($0, pat) { print $2; exit }'
}

CURRENT="$(pactl get-default-sink 2>/dev/null)"
[[ -z "$CURRENT" ]] && CURRENT="$(wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null \
    | grep 'node.name' | awk -F '"' '{print $2}' | xargs)"

# Переключаем звук, если скрипт вызван с аргументом "toggle".
if [[ "$1" == "toggle" ]]; then
    DEV_SPEAKERS="$(find_sink "$SPEAKERS_PATTERN")"
    DEV_HEADPHONES="$(find_sink "$HEADPHONES_PATTERN")"

    # Если сейчас играет колонка — включаем наушники, и наоборот.
    if [[ "$CURRENT" == *"$SPEAKERS_PATTERN"* ]]; then
        TARGET="$DEV_HEADPHONES"
    else
        TARGET="$DEV_SPEAKERS"
    fi

    if [[ -z "$TARGET" ]]; then
        notify-send -u critical "Переключение звука" \
            "Устройство не найдено. Проверьте, что оно подключено." 2>/dev/null
        echo "\uee58"
        exit 1
    fi

    pactl set-default-sink "$TARGET"

    # Переносим уже играющие потоки на новое устройство, чтобы звук
    # переключился сразу, а не только для новых приложений.
    for input in $(pactl list short sink-inputs 2>/dev/null | awk '{print $1}'); do
        pactl move-sink-input "$input" "$TARGET" 2>/dev/null
    done

    CURRENT="$TARGET"

    # Сигнализируем Waybar о необходимости немедленно обновить модуль.
    pkill -RTMIN+5 waybar 2>/dev/null
fi

# Выводим соответствующую иконку в Waybar.
if [[ "$CURRENT" == *"$SPEAKERS_PATTERN"* ]]; then
    echo "󰓃"
else
    echo "\uee58"
fi
