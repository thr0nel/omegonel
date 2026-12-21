#!/usr/bin/env bash
# Сохраняет живые конфиги из $HOME обратно в репозиторий.
# Секреты вырезаются: они попадают только в config/omegonel/secrets.env,
# который исключён через .gitignore.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_DIR="$REPO"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
SECRETS_OUT="$REPO/config/omegonel/secrets.env"

# Профиль железа: что принадлежит профилю, а что общему ядру.
# shellcheck source=/dev/null
. "$REPO/scripts/lib-profile.sh"
detect_profile
load_profile_hooks

say() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()  { printf '  \033[1;32m✓\033[0m %s\n' "$*"; }

say "Репозиторий: $REPO"
mkdir -p "$REPO/config" "$REPO/local/bin" "$REPO/home" "$REPO/config/omegonel"

# --- секреты из живых конфигов -------------------------------------------
say "Сбор секретов"
extract_var() {
    local name="$1" file="$2" value
    value="$(grep -hoE "^export ${name}=.*" "$file" 2>/dev/null | tail -n1 | cut -d= -f2- | sed -E 's/^"(.*)"$/\1/')"
    case "$value" in
        *'${'*) return 0 ;;
    esac
    printf '%s' "$value"
}
proxy_secret="$(grep -oE 'tg-ws-proxy-cli .*--secret [0-9a-fA-F]+' "$CONFIG_HOME/hypr/hyprland.lua" 2>/dev/null | grep -oE '[0-9a-fA-F]+$' | head -n1 || true)"
existing_var() {
    local name="$1"
    sed -nE "s/^${name}=(.*)$/\1/p" "$SECRETS_OUT" 2>/dev/null | tail -n1
}
base="$(extract_var OPENAI_API_BASE "$HOME/.zshrc" || true)"
key="$(extract_var OPENAI_API_KEY "$HOME/.zshrc" || true)"
model="$(extract_var OPENAI_MODEL_NAME "$HOME/.zshrc" || true)"
claude="$(extract_var CLAUDE_MODEL "$HOME/.zshrc" || true)"
[[ -n "$base"   ]] || base="$(existing_var OPENAI_API_BASE)"
[[ -n "$key"    ]] || key="$(existing_var OPENAI_API_KEY)"
[[ -n "$model"  ]] || model="$(existing_var OPENAI_MODEL_NAME)"
[[ -n "$claude" ]] || claude="$(existing_var CLAUDE_MODEL)"
[[ -n "$proxy_secret" ]] || proxy_secret="$(existing_var TG_WS_PROXY_SECRET)"
port="$(existing_var TG_WS_PROXY_PORT)"; [[ -n "$port" ]] || port=8888
{
    echo "# Секреты omegonel (локально, git игнорирует этот файл)"
    echo "# Обновлено: $(date '+%F %T')"
    echo
    echo "OPENAI_API_BASE=${base:-https://tokenharbor.ai}"
    [[ -n "$key" ]] && echo "OPENAI_API_KEY=$key"
    echo "CLAUDE_MODEL=${claude:-${model:-deepseek-v4.1-flash:free}}"
    echo "OPENAI_MODEL_NAME=${model:-${claude:-deepseek-v4.1-flash:free}}"
    [[ -n "$proxy_secret" ]] && echo "TG_WS_PROXY_SECRET=$proxy_secret"
    echo "TG_WS_PROXY_PORT=$port"
} > "$SECRETS_OUT.tmp"
mv -f "$SECRETS_OUT.tmp" "$SECRETS_OUT"
chmod 600 "$SECRETS_OUT"
ok "секреты → config/omegonel/secrets.env (игнорируется git)"

# --- конфиги --------------------------------------------------------------
say "Копирование конфигов (профиль: $PROFILE)"
# Файлы оверлея профиля не должны попадать в общее ядро config/.
profile_cfg_excludes=()
while IFS= read -r rel; do
    profile_cfg_excludes+=("--exclude=$rel")
done < <(profile_rel_list config)

for d in hypr waybar quickshell foot kitty rofi dunst wlogout fastfetch cava yazi nvim \
         gtk-3.0 gtk-4.0 nwg-look hypr-session-restore autostart OpenRGB devicetheming; do
    [[ -d "$CONFIG_HOME/$d" ]] || continue
    mkdir -p "$REPO/config/$d"
    rsync -a --delete \
        --exclude '*.bak' --exclude '*.bak.*' --exclude '*.bak-*' \
        --exclude '__pycache__' --exclude '*.pyc' --exclude '.git' \
        --exclude 'secrets.env' --exclude 'monitors.lua' \
        --exclude 'logs/' --exclude 'plugins/' --exclude 'profiles/rgb-current.json' \
        "${profile_cfg_excludes[@]}" \
        "$CONFIG_HOME/$d/" "$REPO/config/$d/"
    ok "$d"
done

# Файлы профиля возвращаются в profiles/<имя>/config/.
profile_cfg_count=0
while IFS= read -r rel; do
    src="$CONFIG_HOME/$rel"
    [[ -e "$src" ]] || continue
    dst="$PROFILE_DIR/config/$rel"
    mkdir -p "$(dirname "$dst")"
    rsync -a "$src" "$dst"
    profile_cfg_count=$((profile_cfg_count + 1))
done < <(profile_rel_list config)
(( profile_cfg_count )) && ok "profiles/$PROFILE/config: $profile_cfg_count файлов"
for f in starship.toml mimeapps.list; do
    [[ -f "$CONFIG_HOME/$f" ]] && cp -a "$CONFIG_HOME/$f" "$REPO/config/$f" && ok "$f"
done

# --- .zshrc без секретов --------------------------------------------------
say ".zshrc"
if [[ -f "$HOME/.zshrc" ]]; then
    sed -E '/^export (OPENAI_API_BASE|OPENAI_API_KEY|CLAUDE_MODEL|OPENAI_MODEL_NAME)=/d' \
        "$HOME/.zshrc" > "$REPO/home/.zshrc"
    if ! grep -q 'omegonel/secrets.env' "$REPO/home/.zshrc"; then
        cat >> "$REPO/home/.zshrc" <<'EOF'

# === СЕКРЕТЫ ===
if [ -f "$HOME/.config/omegonel/secrets.env" ]; then
    set -a
    source "$HOME/.config/omegonel/secrets.env"
    set +a
fi
export OPENAI_API_BASE="${OPENAI_API_BASE:-https://tokenharbor.ai}"
export CLAUDE_MODEL="${CLAUDE_MODEL:-deepseek-v4.1-flash:free}"
export OPENAI_MODEL_NAME="${OPENAI_MODEL_NAME:-deepseek-v4.1-flash:free}"
EOF
    fi
    ok "home/.zshrc очищен от ключей"
fi

# --- hyprland.lua: секрет прокси -> обёртка -------------------------------
if [[ -f "$REPO/config/hypr/hyprland.lua" ]]; then
    sed -i -E 's#^([[:space:]]*)hl\.exec_cmd\("tg-ws-proxy-cli .*"\)#\1hl.exec_cmd(os.getenv("HOME") .. "/.local/bin/tg-ws-proxy")#' \
        "$REPO/config/hypr/hyprland.lua"
    ok "hyprland.lua: секрет прокси заменён обёрткой"
fi

# --- локальные скрипты ----------------------------------------------------
say "Скрипты (профиль: $PROFILE)"
profile_bin_excludes=()
while IFS= read -r rel; do
    profile_bin_excludes+=("--exclude=$rel")
done < <(profile_rel_list local/bin)

rsync -a \
    --exclude '__pycache__' --exclude '*.pyc' --exclude '*.bak-*' \
    --exclude 'agy' --exclude 'fd' --exclude 'vi' \
    --exclude 'hypr-session.bak*' \
    --exclude 'omegonel' \
    "${profile_bin_excludes[@]}" \
    "$HOME/.local/bin/" "$REPO/local/bin/"
# не тащим симлинки, бэкапы и тяжёлые бинарники
find "$REPO/local/bin" -type l -delete
find "$REPO/local/bin" -maxdepth 1 -type f -size +2M -delete
ok "local/bin"

# Команды профиля возвращаются в profiles/<имя>/local/bin/.
profile_bin_count=0
while IFS= read -r rel; do
    src="$HOME/.local/bin/$rel"
    [[ -e "$src" ]] || continue
    dst="$PROFILE_DIR/local/bin/$rel"
    mkdir -p "$(dirname "$dst")"
    rsync -a "$src" "$dst"
    profile_bin_count=$((profile_bin_count + 1))
done < <(profile_rel_list local/bin)
(( profile_bin_count )) && ok "profiles/$PROFILE/local/bin: $profile_bin_count команд"

# --- данные профиля -------------------------------------------------------
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
profile_share_count=0
while IFS= read -r rel; do
    src="$DATA_HOME/$rel"
    [[ -e "$src" ]] || continue
    dst="$PROFILE_DIR/local/share/$rel"
    mkdir -p "$(dirname "$dst")"
    rsync -a "$src" "$dst"
    profile_share_count=$((profile_share_count + 1))
done < <(profile_rel_list local/share)
(( profile_share_count )) && ok "profiles/$PROFILE/local/share: $profile_share_count файлов"

# --- защита от утечек -----------------------------------------------------
say "Проверка на секреты"
if grep -rIl --exclude-dir=.git --exclude='secrets.env' -E 'thk_live_[A-Za-z0-9_-]{20,}' "$REPO" >/dev/null 2>&1; then
    echo "ОШИБКА: в репозитории найден API-ключ. Файлы:" >&2
    grep -rIl --exclude-dir=.git --exclude='secrets.env' -E 'thk_live_[A-Za-z0-9_-]{20,}' "$REPO" >&2
    exit 1
fi
if grep -rIl --exclude-dir=.git --exclude='secrets.env' -E 'tg-ws-proxy-cli .*--secret [0-9a-fA-F]{16,}' "$REPO" >/dev/null 2>&1; then
    echo "ОШИБКА: в репозитории найден секрет tg-ws-proxy." >&2
    exit 1
fi
ok "секретов в отслеживаемых файлах нет"

say "Готово"
cat <<EOF
Проверьте изменения и закоммитьте:
  cd "$REPO"
  git status
  git add -A
  git commit -m "backup: $(date '+%F %T')"
  git push
EOF
