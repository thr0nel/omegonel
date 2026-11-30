#!/usr/bin/env bash
# Показывает различия между репозиторием и живой системой.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"

echo "Репозиторий: $REPO"
echo "Система:     $CONFIG_HOME"
echo

echo "=== git status ==="
git -C "$REPO" status --short --branch
echo

echo "=== отличия конфигов (только имена файлов) ==="
for d in hypr waybar quickshell foot kitty rofi dunst wlogout fastfetch btop cava yazi nvim \
         gtk-3.0 gtk-4.0 nwg-look hypr-session-restore autostart OpenRGB devicetheming; do
    [[ -d "$CONFIG_HOME/$d" && -d "$REPO/config/$d" ]] || continue
    diff -rq \
        --exclude '*.bak*' --exclude '__pycache__' --exclude '*.pyc' --exclude '.git' \
        --exclude 'monitors.lua' --exclude 'logs' --exclude 'plugins' --exclude 'rgb-current.json' \
        "$REPO/config/$d" "$CONFIG_HOME/$d" 2>/dev/null \
        | sed "s#$REPO/config/$d#$d (repo)#; s#$CONFIG_HOME/$d#$d (live)#"
done

echo
echo "=== .zshrc / scripts ==="
diff -q "$REPO/home/.zshrc" "$HOME/.zshrc" 2>/dev/null || echo ".zshrc отличается"
for f in "$REPO"/local/bin/*; do
    [[ -f "$f" ]] || continue
    diff -q "$f" "$HOME/.local/bin/$(basename "$f")" 2>/dev/null || echo "local/bin/$(basename "$f") отличается"
done
