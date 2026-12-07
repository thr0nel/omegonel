#!/usr/bin/env bash
# Restores the wallpaper picked last time. Called from Hyprland autostart.

set -u

DIR="$(dirname "$(readlink -f "$0")")"
CONFIG="$DIR/config.json"
STATE_FILE="$HOME/.cache/quickshell/hyprquickpaper/last_wallpaper"

[[ "$(jq -r '.restore_on_login // false' "$CONFIG")" == "true" ]] || exit 0

default_rel="$(jq -r '.default_wallpaper // ".local/share/omegonel/wallpapers/AS03.png"' "$CONFIG" 2>/dev/null || true)"
[[ -n "$default_rel" ]] || default_rel=".local/share/omegonel/wallpapers/AS03.png"
case "$default_rel" in
    /*) default_wallpaper="$default_rel" ;;
    *)  default_wallpaper="$HOME/$default_rel" ;;
esac

wallpaper=""
[[ -f "$STATE_FILE" ]] && wallpaper="$(head -n 1 "$STATE_FILE")"
[[ -n "$wallpaper" && -f "$wallpaper" ]] || wallpaper="$default_wallpaper"
[[ -f "$wallpaper" ]] || exit 0

exec bash "$DIR/commands.sh" "$wallpaper"
