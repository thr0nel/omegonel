#!/usr/bin/env bash
# Показывает различия между репозиторием и живой системой.
# Учитывает профиль железа: ядро сравнивается с config/, оверлей профиля —
# с profiles/<имя>/, команды профиля — с profiles/<имя>/local/bin/.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_DIR="$REPO"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"

# shellcheck source=/dev/null
. "$REPO/scripts/lib-profile.sh"
detect_profile
load_profile_hooks

echo "Репозиторий: $REPO"
echo "Система:     $CONFIG_HOME"
echo "Профиль:     $PROFILE ($PROFILE_DIR)"
echo

echo "=== git status ==="
git -C "$REPO" status --short --branch
echo

# Файлы профиля не должны сравниваться как часть ядра.
profile_cfg_excludes=()
while IFS= read -r rel; do
    profile_cfg_excludes+=("--exclude=$rel")
done < <(profile_rel_list config)

echo "=== отличия конфигов ядра (только имена файлов) ==="
for d in hypr waybar quickshell foot kitty rofi dunst wlogout fastfetch cava yazi nvim \
         gtk-3.0 gtk-4.0 nwg-look hypr-session-restore autostart OpenRGB devicetheming; do
    [[ -d "$CONFIG_HOME/$d" && -d "$REPO/config/$d" ]] || continue
    diff -rq \
        --exclude '*.bak*' --exclude '__pycache__' --exclude '*.pyc' --exclude '.git' \
        --exclude 'monitors.lua' --exclude 'logs' --exclude 'plugins' --exclude 'rgb-current.json' \
        "${profile_cfg_excludes[@]}" \
        "$REPO/config/$d" "$CONFIG_HOME/$d" 2>/dev/null \
        | sed "s#$REPO/config/$d#$d (repo)#; s#$CONFIG_HOME/$d#$d (live)#"
done

echo
echo "=== оверлей профиля $PROFILE ==="
while IFS= read -r rel; do
    if [[ ! -e "$CONFIG_HOME/$rel" ]]; then
        echo "profiles/$PROFILE/config/$rel: нет в системе"
    elif ! diff -q "$PROFILE_DIR/config/$rel" "$CONFIG_HOME/$rel" >/dev/null 2>&1; then
        echo "profiles/$PROFILE/config/$rel отличается"
    fi
done < <(profile_rel_list config)
while IFS= read -r rel; do
    if [[ ! -e "$HOME/.local/bin/$rel" ]]; then
        echo "profiles/$PROFILE/local/bin/$rel: нет в системе"
    elif ! diff -q "$PROFILE_DIR/local/bin/$rel" "$HOME/.local/bin/$rel" >/dev/null 2>&1; then
        echo "profiles/$PROFILE/local/bin/$rel отличается"
    fi
done < <(profile_rel_list local/bin)
while IFS= read -r rel; do
    if [[ ! -e "$DATA_HOME/$rel" ]]; then
        echo "profiles/$PROFILE/local/share/$rel: нет в системе"
    elif ! diff -q "$PROFILE_DIR/local/share/$rel" "$DATA_HOME/$rel" >/dev/null 2>&1; then
        echo "profiles/$PROFILE/local/share/$rel отличается"
    fi
done < <(profile_rel_list local/share)

echo
echo "=== .zshrc / команды ядра ==="
diff -q "$REPO/home/.zshrc" "$HOME/.zshrc" 2>/dev/null || echo ".zshrc отличается"
for f in "$REPO"/local/bin/*; do
    [[ -f "$f" ]] || continue
    diff -q "$f" "$HOME/.local/bin/$(basename "$f")" 2>/dev/null || echo "local/bin/$(basename "$f") отличается"
done