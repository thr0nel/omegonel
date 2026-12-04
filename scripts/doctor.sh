#!/usr/bin/env bash
# Диагностика rice: зависимости, GPU, скрипты, конфиг Hyprland, сессия.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
FAIL=0

ok()   { printf '  \033[1;32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[1;33m!\033[0m %s\n' "$*"; }
bad()  { printf '  \033[1;31m✗\033[0m %s\n' "$*"; FAIL=$((FAIL + 1)); }
hdr()  { printf '\n\033[1;36m== %s ==\033[0m\n' "$*"; }

hdr "Команды"
for c in hyprctl waybar qs rofi dunst foot kitty yazi starship fastfetch btop cava \
         jq python3 playerctl cliphist wl-paste wl-copy grim slurp hyprlock awww \
         notify-send hypr-session theming accents cliphist-rofi screenshot; do
    if command -v "$c" >/dev/null 2>&1; then ok "$c"; else bad "$c не найден"; fi
done
for c in mpvpaper openrgb nvtop grimblast wlogout; do
    if command -v "$c" >/dev/null 2>&1; then ok "$c"; else warn "$c не найден (опционально)"; fi
done

hdr "Файлы конфигов"
for f in \
    "$CONFIG_HOME/hypr/hyprland.lua" \
    "$CONFIG_HOME/hypr/monitors.lua" \
    "$CONFIG_HOME/waybar/config.jsonc" \
    "$CONFIG_HOME/waybar/style.css" \
    "$CONFIG_HOME/quickshell/desktop/shell.qml" \
    "$CONFIG_HOME/quickshell/hyprquickpaper/config.json" \
    "$CONFIG_HOME/hypr-session-restore/extra-background.txt"; do
    if [[ -e "$f" ]]; then ok "${f#"$HOME"/}"; else bad "нет ${f#"$HOME"/}"; fi
done

hdr "Секреты"
SECRETS="$CONFIG_HOME/omegonel/secrets.env"
if [[ -f "$SECRETS" ]]; then
    ok "secrets.env существует"
    perm="$(stat -c '%a' "$SECRETS" 2>/dev/null || echo '?')"
    [[ "$perm" == "600" ]] && ok "права 600" || warn "права $perm (нужно: chmod 600 $SECRETS)"
    grep -q '^OPENAI_API_KEY=.\+' "$SECRETS" && ok "OPENAI_API_KEY задан" || warn "OPENAI_API_KEY пуст"
    grep -q '^TG_WS_PROXY_SECRET=.\+' "$SECRETS" && ok "TG_WS_PROXY_SECRET задан" || warn "TG_WS_PROXY_SECRET пуст"
else
    warn "secrets.env нет: cp $CONFIG_HOME/omegonel/secrets.env.example $SECRETS"
fi

hdr "GPU"
if [[ -r "$CONFIG_HOME/waybar/scripts/gpu-common.sh" ]]; then
    # shellcheck source=/dev/null
    . "$CONFIG_HOME/waybar/scripts/gpu-common.sh"
    ok "вендор: $(gpu_vendor 2>/dev/null || echo '?')"
    ok "модель: $(gpu_name 2>/dev/null || echo '?')"
    busy="$(gpu_busy 2>/dev/null || true)"
    temp="$(gpu_temp 2>/dev/null || true)"
    [[ -n "$busy" ]] && ok "загрузка: ${busy}%" || warn "загрузка GPU недоступна"
    [[ -n "$temp" ]] && ok "температура: ${temp}°C" || warn "температура GPU недоступна"
    mem="$(gpu_mem 2>/dev/null || true)"
    [[ -n "$mem" ]] && ok "VRAM: ${mem} MiB"
else
    warn "gpu-common.sh не установлен"
fi
if command -v gpu-link >/dev/null 2>&1; then
    gpu-link 2>&1 | sed 's/^/      /' || true
fi
if command -v glxinfo >/dev/null 2>&1; then
    glxinfo -B 2>/dev/null | grep -E 'OpenGL renderer|OpenGL version' | sed 's/^/      /'
fi
if command -v vulkaninfo >/dev/null 2>&1; then
    vulkaninfo --summary 2>/dev/null | grep -E 'GPU|driverName|deviceName' | head -5 | sed 's/^/      /' || true
fi

hdr "Синтаксис скриптов"
while IFS= read -r -d '' f; do
    first="$(head -n1 "$f" 2>/dev/null || true)"
    case "$first" in
        *python*)
            if python3 -m py_compile "$f" 2>/dev/null; then ok "python: ${f#"$REPO"/}"; else bad "python: ${f#"$REPO"/}"; fi
            ;;
        *bash*|*'/bin/sh'*)
            if bash -n "$f" 2>/dev/null; then ok "bash: ${f#"$REPO"/}"; else bad "bash: ${f#"$REPO"/}"; fi
            ;;
    esac
done < <(find "$REPO/local/bin" "$REPO/scripts" "$CONFIG_HOME/waybar/scripts" "$CONFIG_HOME/hypr/scripts" \
         -type f -print0 2>/dev/null)

hdr "Hyprland"
if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && command -v hyprctl >/dev/null; then
    if hyprctl version >/dev/null 2>&1; then
        ok "$(hyprctl version | head -n1)"
        errors="$(hyprctl configerrors 2>/dev/null || true)"
        if [[ -z "$errors" || "$errors" == "no errors"* ]]; then
            ok "configerrors: нет ошибок"
        else
            warn "configerrors:"
            printf '%s\n' "$errors" | sed 's/^/      /'
        fi
    else
        warn "hyprctl не отвечает"
    fi
else
    warn "не запущено внутри Hyprland (проверка hyprctl пропущена)"
fi

hdr "Процессы"
for p in waybar dunst qs; do
    if pgrep -x "$p" >/dev/null 2>&1; then ok "$p запущен"; else warn "$p не запущен"; fi
done
if command -v hypr-session >/dev/null; then
    hypr-session status 2>/dev/null | sed 's/^/      /'
fi

hdr "Итог"
if (( FAIL )); then
    bad "проблем: $FAIL (см. ✗ выше)"
    exit 1
else
    ok "критичных проблем нет"
fi
