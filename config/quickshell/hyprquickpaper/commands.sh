#!/usr/bin/env bash
# Applies a wallpaper selected in hyprquickpaper.
#   - images / gifs -> awww
#   - videos        -> mpvpaper (one instance per active monitor)

set -u

CONFIG="$(dirname "$(readlink -f "$0")")/config.json"
STATE_DIR="$HOME/.cache/quickshell/hyprquickpaper"
STATE_FILE="$STATE_DIR/last_wallpaper"
LOG_FILE="$STATE_DIR/apply.log"

mkdir -p "$STATE_DIR"
exec >>"$LOG_FILE" 2>&1
echo "--- $(date '+%F %T') apply: ${1:-<empty>}"

file="${1:-}"
if [[ -z "$file" || ! -f "$file" ]]; then
    echo "error: file not found: $file"
    command -v notify-send >/dev/null && notify-send -a hyprquickpaper "Обои" "Файл не найден: $file"
    exit 1
fi

video_exts=",$(jq -r '.video_extensions // "mp4,webm,mkv,mov,m4v"' "$CONFIG" | tr -d ' ' | tr '[:upper:]' '[:lower:]'),"
mpv_options="$(jq -r '.mpv_options // "no-audio loop hwdec=auto panscan=1.0 vf=fps=24"' "$CONFIG")"
mpvpaper_flags="$(jq -r '.mpvpaper_flags // "-p -a full"' "$CONFIG")"

filename="$(basename "$file")"
ext="${filename##*.}"
ext="${ext,,}"

stop_mpvpaper() {
    pkill -x mpvpaper >/dev/null 2>&1 || true
}

stop_awww() {
    awww kill >/dev/null 2>&1 || pkill -x awww-daemon >/dev/null 2>&1 || true
    for _ in {1..40}; do
        pgrep -x awww-daemon >/dev/null || return 0
        sleep 0.05
    done
}

ensure_awww() {
    if ! pgrep -x awww-daemon >/dev/null; then
        nohup awww-daemon >/dev/null 2>&1 &
        for _ in {1..60}; do
            awww query >/dev/null 2>&1 && return 0
            sleep 0.05
        done
        echo "error: awww-daemon did not start"
        command -v notify-send >/dev/null && notify-send -a hyprquickpaper "Обои" "Не удалось запустить awww-daemon"
        return 1
    fi
}

save_state() {
    printf '%s\n' "$file" >"$STATE_FILE.tmp" && mv -f "$STATE_FILE.tmp" "$STATE_FILE"
}

if [[ "$video_exts" == *",$ext,"* ]]; then
    if ! command -v mpvpaper >/dev/null; then
        echo "error: mpvpaper is not installed"
        command -v notify-send >/dev/null && notify-send -a hyprquickpaper "Обои" "Для видео нужен mpvpaper"
        exit 1
    fi

    stop_mpvpaper
    stop_awww

    # One mpvpaper process per active output.
    mapfile -t outputs < <(hyprctl monitors -j | jq -r '.[] | select(.disabled != true) | .name')
    if (( ${#outputs[@]} == 0 )); then
        echo "error: no active outputs"
        exit 1
    fi

    for output in "${outputs[@]}"; do
        echo "mpvpaper: $output <- $file"
        # shellcheck disable=SC2086
        mpvpaper -f $mpvpaper_flags -o "$mpv_options" "$output" "$file"
    done

    if ! pgrep -x mpvpaper >/dev/null; then
        echo "error: mpvpaper failed to start"
        command -v notify-send >/dev/null && notify-send -a hyprquickpaper "Обои" "mpvpaper не смог запустить видео"
        exit 1
    fi
else
    stop_mpvpaper
    ensure_awww || exit 1

    echo "awww: $file"
    if ! awww img "$file" -t random --transition-duration 1; then
        echo "error: awww failed to apply image"
        command -v notify-send >/dev/null && notify-send -a hyprquickpaper "Обои" "Не удалось применить изображение"
        exit 1
    fi
fi

save_state

# Waybar + foot + starship + cava + dunst: если в ~/.config/waybar/theme.jsonc
# включён режим "под обои", пересобрать палитры под новый фон и применить их.
theme_script="$HOME/.config/waybar/scripts/theme.py"
if [[ -x "$theme_script" ]]; then
    "$theme_script" --if-enabled --reload --wallpaper "$file" || true
fi

# Подсветка комплектующих под акцент новых обоев (если не выключена
# командой devicetheming off).
if [[ -x "$HOME/.local/bin/devicetheming" ]]; then
    "$HOME/.local/bin/devicetheming" restore >/dev/null 2>&1 || true
fi

echo "ok"
