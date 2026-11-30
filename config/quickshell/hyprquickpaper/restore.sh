#!/usr/bin/env bash
# Restores the wallpaper picked last time. Called from Hyprland autostart.

set -u

DIR="$(dirname "$(readlink -f "$0")")"
CONFIG="$DIR/config.json"
STATE_FILE="$HOME/.cache/quickshell/hyprquickpaper/last_wallpaper"

[[ "$(jq -r '.restore_on_login // false' "$CONFIG")" == "true" ]] || exit 0
[[ -f "$STATE_FILE" ]] || exit 0

wallpaper="$(head -n 1 "$STATE_FILE")"
[[ -f "$wallpaper" ]] || exit 0

exec bash "$DIR/commands.sh" "$wallpaper"
