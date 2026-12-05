#!/usr/bin/env bash
# ============================================================================
#  Ω omegonel — установщик rice для Arch Linux + Hyprland (Wayland)
# ============================================================================
#  Сделано в духе caelestia/end-4: красивый TUI (gum), проверка окружения,
#  резервные копии, выбор режима, автоматическая подготовка AMD GPU.
#
#  Быстрый старт:
#      git clone https://github.com/mrdemonok486-max/omegonel.git
#      cd omegonel
#      ./install.sh
#
#  Режимы:
#      ./install.sh                  интерактивно: пакеты + конфиги
#      ./install.sh --no-packages    только конфиги
#      ./install.sh --update         git pull уже сделан: обновить конфиги
#      ./install.sh --dry-run        показать план
#      ./install.sh --uninstall      вернуть конфиги из последней резервной копии
#      ./install.sh --backup         сохранить живые конфиги в репозиторий
#
#  Флаги:
#      -y, --yes          без вопросов
#      -n, --dry-run      ничего не менять
#      --config-only      синоним --no-packages
#      --with-rgb         OpenRGB + калибровка подсветки (для своего железа)
#      --no-chsh          не менять оболочку входа (zsh не станет основной)
#      --no-tui           без gum, обычный вывод
#      --clean            удалять файлы, которых больше нет в репозитории
#      --force            синоним --yes (без вопросов)
#      --verbose          подробный вывод команд
# ============================================================================
set -euo pipefail

VERSION="2.0.0"

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
LOCAL_BIN="$HOME/.local/bin"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP_ROOT="$HOME/.config-backups"
BACKUP_DIR="$BACKUP_ROOT/omegonel-$STAMP"
SECRETS_DIR="$CONFIG_HOME/omegonel"
SECRETS_FILE="$SECRETS_DIR/secrets.env"
WALLPAPER_DIR="$DATA_HOME/omegonel/wallpapers"
WALLPAPER_STATE="${XDG_CACHE_HOME:-$HOME/.cache}/quickshell/hyprquickpaper/last_wallpaper"
WALLPAPER_SRC="$REPO_DIR/assets/wallpapers/AS03.png"

MODE=install
DO_PACKAGES=1
ASSUME_YES=0
DRY_RUN=0
WITH_RGB=0
NO_CHSH=0
NO_TUI=0
CLEAN=0
VERBOSE=0
INTERACTIVE=0

# ---------------------------------------------------------------------------
#  Аргументы
# ---------------------------------------------------------------------------
for arg in "$@"; do
    case "$arg" in
        -y|--yes)          ASSUME_YES=1 ;;
        -n|--dry-run)      DRY_RUN=1 ;;
        --no-packages|--config-only) DO_PACKAGES=0 ;;
        --update)          MODE=update; DO_PACKAGES=0 ;;
        --uninstall|--remove) MODE=uninstall ;;
        --backup)          MODE=backup ;;
        --doctor)          MODE=doctor ;;
        --with-rgb)        WITH_RGB=1 ;;
        --no-chsh)         NO_CHSH=1 ;;
        --no-tui)          NO_TUI=1 ;;
        --clean)           CLEAN=1 ;;
        --force)           ASSUME_YES=1 ;;
        --verbose|-v)      VERBOSE=1 ;;
        -h|--help)
            sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            printf 'install.sh: неизвестный аргумент: %s\n' "$arg" >&2
            exit 2
            ;;
    esac
done

# ---------------------------------------------------------------------------
#  TUI
# ---------------------------------------------------------------------------
if [[ -t 0 && -t 1 && $NO_TUI -eq 0 ]]; then
    INTERACTIVE=1
fi
if (( ASSUME_YES )); then
    INTERACTIVE=0
fi

if [[ -t 1 ]]; then
    C_RESET=$'\033[0m'; C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'
    C_CYAN=$'\033[1;36m'; C_GREEN=$'\033[1;32m'; C_YELLOW=$'\033[1;33m'
    C_RED=$'\033[1;31m'; C_MAGENTA=$'\033[1;35m'; C_BLUE=$'\033[1;34m'
else
    C_RESET=""; C_BOLD=""; C_DIM=""; C_CYAN=""; C_GREEN=""
    C_YELLOW=""; C_RED=""; C_MAGENTA=""; C_BLUE=""
fi

say()  { printf '\n%s==> %s%s\n' "$C_CYAN" "$*" "$C_RESET"; }
ok()   { printf '  %s✓%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn() { printf '  %s!%s %s\n' "$C_YELLOW" "$C_RESET" "$*"; }
err()  { printf '  %s✗%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; }
info() { printf '  %s·%s %s\n' "$C_DIM" "$C_RESET" "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

banner() {
    if have gum && (( INTERACTIVE )); then
        gum style \
            --border rounded --border-foreground 212 \
            --margin "1 2" --padding "1 3" \
            --foreground 212 --bold \
            "Ω  omegonel  $VERSION" \
            "Arch Linux · Hyprland · Wayland · AMD ready"
    else
        printf '\n%s' "$C_MAGENTA"
        cat <<'EOF'
   ___                 _
  / _ \ _ __ ___   ___| | ___ _ __
 | | | | '_ ` _ \ / _ \ |/ _ \ '_ \
 | |_| | | | | | |  __/ |  __/ | | |
  \___/|_| |_| |_|\___|_|\___|_| |_|
EOF
        printf '%s' "$C_RESET"
        printf '  %sArch Linux · Hyprland · Wayland · AMD ready%s\n' "$C_DIM" "$C_RESET"
    fi
}

ui_confirm() {
    local prompt="$1" default="${2:-y}"
    (( ASSUME_YES )) && return 0
    (( INTERACTIVE )) || return 1
    if have gum; then
        local gdefault=no
        [[ "$default" == "y" ]] && gdefault=yes
        gum confirm --default="$gdefault" "$prompt"
        return $?
    fi
    local answer
    if [[ "$default" == "y" ]]; then
        read -r -p "$prompt [Y/n] " answer
        [[ -z "$answer" || "$answer" =~ ^[YyДд]$ ]]
    else
        read -r -p "$prompt [y/N] " answer
        [[ "$answer" =~ ^[YyДд]$ ]]
    fi
}

ui_choose() {
    local prompt="$1"; shift
    (( INTERACTIVE )) || { printf '%s\n' "$1"; return 0; }
    if have gum; then
        gum choose --header "$prompt" "$@"
        return $?
    fi
    printf '\n%s\n' "$prompt" >&2
    local i=1 item
    for item in "$@"; do
        printf '  %d) %s\n' "$i" "$item" >&2
        i=$((i + 1))
    done
    local choice
    read -r -p "Выбор [1]: " choice
    choice="${choice:-1}"
    if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= $# )); then
        eval "printf '%s\n' \"\${$choice}\""
    else
        printf '%s\n' "$1"
    fi
}

ui_spin() {
    local title="$1"; shift
    if have gum && (( INTERACTIVE )); then
        gum spin --spinner dot --title "$title" -- "$@"
    else
        info "$title"
        "$@"
    fi
}

run() {
    if (( VERBOSE )); then
        printf '  %s$%s %s\n' "$C_DIM" "$C_RESET" "$*"
    fi
    if (( DRY_RUN )); then
        printf '  [dry-run] %s\n' "$*"
        return 0
    fi
    "$@"
}

# gum нужен только для интерактивного TUI. Предлагаем поставить, но не
# настаиваем: без него установщик полностью работоспособен.
bootstrap_gum() {
    (( INTERACTIVE )) || return 0
    have gum && return 0
    have pacman || return 0
    (( DO_PACKAGES )) || return 0
    if ui_confirm "Установить gum для красивого TUI? (иначе — обычный вывод)" y; then
        ${SUDO:-} pacman -S --needed --noconfirm gum >/dev/null 2>&1 || \
            warn "gum не установился — продолжаю без TUI"
    fi
}

# ---------------------------------------------------------------------------
#  Окружение
# ---------------------------------------------------------------------------
arch_like() {
    [[ -r /etc/os-release ]] && grep -qiE '^ID=arch|^ID_LIKE=.*arch' /etc/os-release
}

SUDO=""
setup_sudo() {
    if (( EUID == 0 )); then
        SUDO=""
    elif have sudo; then
        SUDO="sudo"
    else
        SUDO=""
    fi
}

gpu_vendor() {
    local common="$REPO_DIR/config/waybar/scripts/gpu-common.sh"
    if [[ -r "$common" ]]; then
        # shellcheck source=/dev/null
        ( . "$common"; gpu_vendor ) 2>/dev/null || true
        return 0
    fi
    if have nvidia-smi && nvidia-smi -L >/dev/null 2>&1; then echo nvidia
    elif lspci 2>/dev/null | grep -qiE 'VGA.*(AMD|ATI)|3D.*(AMD|ATI)'; then echo amd
    elif lspci 2>/dev/null | grep -qiE 'VGA.*Intel|3D.*Intel'; then echo intel
    else echo unknown; fi
}

gpu_name() {
    lspci 2>/dev/null | grep -E 'VGA compatible controller|3D controller' | head -n1 | sed 's/.*: //' || true
}

multilib_enabled() {
    if have pacman-conf; then
        pacman-conf --repo-list 2>/dev/null | grep -qx multilib && return 0
    fi
    grep -qE '^\[multilib\]' /etc/pacman.conf 2>/dev/null
}

aur_helper() {
    if have yay; then echo yay
    elif have paru; then echo paru
    else echo ""; fi
}

show_summary() {
    local distro kernel session shell vendor aur
    distro="$(. /etc/os-release 2>/dev/null && printf '%s %s' "${NAME:-Linux}" "${VERSION_ID:-}")"
    kernel="$(uname -r)"
    session="${XDG_SESSION_TYPE:-tty}"
    shell="$(basename "${SHELL:-bash}")"
    vendor="$(gpu_vendor)"
    aur="$(aur_helper)"
    say "Система"
    printf '  %-10s %s\n' "Дистрибутив" "$distro"
    printf '  %-10s %s\n' "Ядро" "$kernel"
    printf '  %-10s %s\n' "Сессия" "$session"
    printf '  %-10s %s\n' "Оболочка" "$shell"
    printf '  %-10s %s (%s)\n' "GPU" "$(gpu_name)" "$vendor"
    printf '  %-10s %s\n' "AUR" "${aur:-нет (yay/paru не найден)}"
    printf '  %-10s %s\n' "multilib" "$(multilib_enabled && echo да || echo нет)"
    printf '  %-10s %s\n' "Репозиторий" "$REPO_DIR"
}

preflight() {
    say "Проверка зависимостей установщика"
    local missing=()
    for c in rsync jq python3 git tar; do
        have "$c" || missing+=("$c")
    done
    if (( ${#missing[@]} )); then
        warn "Не найдены: ${missing[*]}"
        if arch_like && (( DO_PACKAGES )) && [[ -n "$SUDO" || $EUID -eq 0 ]]; then
            if ui_confirm "Поставить недостающие пакеты (rsync jq python git tar)?" y; then
                run $SUDO pacman -S --needed --noconfirm rsync jq python git tar
            fi
        else
            warn "Установите их вручную: sudo pacman -S rsync jq python git tar"
        fi
    else
        ok "rsync, jq, python3, git, tar"
    fi

    if ! arch_like; then
        warn "Это не Arch Linux. Пакеты не ставятся, конфиги всё равно можно установить."
        DO_PACKAGES=0
    fi
    if (( DO_PACKAGES )) && [[ -n "$SUDO" ]] && (( ! DRY_RUN )); then
        if ! $SUDO -v; then
            warn "Нет прав sudo — установка пакетов отключена"
            DO_PACKAGES=0
        fi
    fi
    if (( DRY_RUN )); then
        warn "Режим dry-run: файлы и пакеты не меняются"
    fi
}

# ---------------------------------------------------------------------------
#  Оболочка входа
# ---------------------------------------------------------------------------
# Конфиги ~/.zshrc, starship.toml и fastfetch имеют смысл только в zsh.
# Без смены оболочки человек после установки открывает bash и не видит ни
# промта starship, ни fastfetch. Поэтому zsh назначается оболочкой входа.
set_default_shell() {
    say "Оболочка по умолчанию"

    if (( NO_CHSH )); then
        info "пропущено (--no-chsh)"
        return 0
    fi

    local zsh_bin="/usr/bin/zsh"
    if [[ ! -x "$zsh_bin" ]]; then
        if (( DO_PACKAGES )); then
            warn "zsh не установлен — смена оболочки пропущена"
        else
            info "zsh не установлен: sudo pacman -S zsh starship fastfetch"
        fi
        return 0
    fi

    local target_user
    target_user="${SUDO_USER:-$(id -un)}"
    local current=""
    current="$(getent passwd "$target_user" 2>/dev/null | cut -d: -f7 || true)"
    if [[ "$current" == "$zsh_bin" ]]; then
        ok "$target_user уже использует zsh"
        return 0
    fi

    if (( DRY_RUN )); then
        info "[dry-run] chsh -s $zsh_bin $target_user"
        return 0
    fi

    # chsh принимает только оболочки из /etc/shells. На Arch zsh там есть,
    # но на всякий случай добавляем строку, если её нет.
    if ! grep -qx "$zsh_bin" /etc/shells 2>/dev/null; then
        run $SUDO sh -c "printf '%s\n' '$zsh_bin' >> /etc/shells" || true
    fi

    if run $SUDO chsh -s "$zsh_bin" "$target_user" >/dev/null 2>&1; then
        ok "zsh назначен оболочкой по умолчанию для $target_user"
        info "новый терминал откроется уже в zsh; starship и fastfetch включатся сами"
    else
        warn "не удалось сменить оболочку автоматически"
        info "вручную: sudo chsh -s $zsh_bin $target_user"
    fi
}

# ---------------------------------------------------------------------------
#  Пакеты
# ---------------------------------------------------------------------------
read_list() {
    local file="$1"
    [[ -f "$file" ]] || return 0
    grep -vE '^[[:space:]]*(#|$)' "$file" | sed 's/[[:space:]]*$//'
}

install_official() {
    local file="$1"
    [[ -f "$file" ]] || return 0
    mapfile -t pkgs < <(read_list "$file")
    (( ${#pkgs[@]} )) || return 0

    say "Официальные пакеты: $(basename "$file") (${#pkgs[@]})"
    printf '  %s\n' "${pkgs[*]}"
    if (( ! ASSUME_YES )) && ! ui_confirm "Установить их?" y; then
        warn "Пропущено"
        return 0
    fi
    if (( DRY_RUN )); then
        printf '  [dry-run] %s pacman -S --needed --noconfirm %s\n' "$SUDO" "${pkgs[*]}"
        return 0
    fi
    if $SUDO pacman -S --needed --noconfirm "${pkgs[@]}"; then
        ok "пакеты установлены"
    else
        warn "Часть пакетов не установилась — проверьте вывод выше"
    fi
}

install_vendor_packages() {
    local vendor pkgs=()
    vendor="$(gpu_vendor)"
    case "$vendor" in
        nvidia)
            pkgs=(nvidia-open-dkms nvidia-utils)
            if multilib_enabled; then pkgs+=(lib32-nvidia-utils); fi
            ;;
        amd)
            pkgs=(mesa mesa-utils vulkan-radeon libva-mesa-driver xf86-video-amdgpu)
            if multilib_enabled; then pkgs+=(lib32-mesa lib32-vulkan-radeon lib32-libva-mesa-driver); fi
            ;;
        intel)
            pkgs=(mesa mesa-utils vulkan-intel intel-media-driver libva-intel-driver)
            if multilib_enabled; then pkgs+=(lib32-mesa lib32-vulkan-intel); fi
            ;;
        *)
            return 0
            ;;
    esac
    say "Драйверы для $vendor"
    printf '  %s\n' "${pkgs[*]}"
    if (( DRY_RUN )); then
        printf '  [dry-run] %s pacman -S --needed --noconfirm %s\n' "$SUDO" "${pkgs[*]}"
        return 0
    fi
    $SUDO pacman -S --needed --noconfirm "${pkgs[@]}" || warn "Драйверы установились не полностью"
}

install_yay() {
    have git || { warn "Для yay нужен git"; return 1; }
    have makepkg || { warn "Для yay нужен base-devel (makepkg)"; return 1; }
    local tmp
    tmp="$(mktemp -d /tmp/omegonel-yay.XXXXXX)"
    say "Установка yay (AUR helper)"
    if (( DRY_RUN )); then
        printf '  [dry-run] git clone https://aur.archlinux.org/yay.git %s && makepkg -si\n' "$tmp"
        rm -rf "$tmp"
        return 0
    fi
    if git clone --depth=1 https://aur.archlinux.org/yay.git "$tmp/yay" && \
       (cd "$tmp/yay" && makepkg -si --noconfirm); then
        ok "yay установлен"
        rm -rf "$tmp"
        return 0
    fi
    rm -rf "$tmp"
    warn "yay не установился"
    return 1
}

install_aur() {
    local file="$1" helper
    [[ -f "$file" ]] || return 0
    mapfile -t pkgs < <(read_list "$file")
    (( ${#pkgs[@]} )) || return 0

    helper="$(aur_helper)"
    if [[ -z "$helper" ]]; then
        warn "AUR-хелпер не найден."
        if (( INTERACTIVE )) && ui_confirm "Установить yay и поставить AUR-пакеты?" y; then
            install_yay || { warn "AUR-пакеты пропущены: ${pkgs[*]}"; return 0; }
            helper="$(aur_helper)"
        else
            warn "AUR-пакеты пропущены: ${pkgs[*]}"
            return 0
        fi
    fi
    [[ -n "$helper" ]] || return 0

    say "AUR-пакеты: ${#pkgs[@]}"
    printf '  %s\n' "${pkgs[*]}"
    if (( ! ASSUME_YES )) && ! ui_confirm "Установить их через $helper?" y; then
        warn "Пропущено"
        return 0
    fi
    if (( DRY_RUN )); then
        printf '  [dry-run] %s -S --needed --noconfirm %s\n' "$helper" "${pkgs[*]}"
        return 0
    fi
    "$helper" -S --needed --noconfirm "${pkgs[@]}" || warn "Часть AUR-пакетов не установилась"
}

install_packages() {
    (( DO_PACKAGES )) || { warn "Пакеты пропущены (--no-packages)"; return 0; }
    install_official "$REPO_DIR/packages/rice-deps.txt"
    if multilib_enabled; then
        install_official "$REPO_DIR/packages/rice-deps-multilib.txt"
    else
        warn "multilib не включён — 32-битные драйверы пропущены"
    fi
    install_vendor_packages
    install_aur "$REPO_DIR/packages/rice-deps-aur.txt"
    if (( WITH_RGB )); then
        say "Подсветка (OpenRGB)"
        if (( DRY_RUN )); then
            printf '  [dry-run] %s pacman -S --needed --noconfirm openrgb i2c-tools\n' "$SUDO"
        else
            $SUDO pacman -S --needed --noconfirm openrgb i2c-tools || warn "OpenRGB не установился"
        fi
    fi
}

# ---------------------------------------------------------------------------
#  Резервные копии и секреты
# ---------------------------------------------------------------------------
backup_path() {
    local src="$1"
    [[ -e "$src" ]] || return 0
    (( DRY_RUN )) && { printf '  [dry-run] backup %s\n' "$src"; return 0; }
    local rel="${src#"$HOME"/}"
    local dst="$BACKUP_DIR/$rel"
    mkdir -p "$(dirname "$dst")"
    cp -a "$src" "$dst"
}

make_backup() {
    say "Резервная копия"
    if (( DRY_RUN )); then
        info "[dry-run] $BACKUP_DIR"
        return 0
    fi
    mkdir -p "$BACKUP_DIR"
    for d in hypr waybar quickshell foot kitty rofi dunst wlogout fastfetch btop cava yazi nvim \
             gtk-3.0 gtk-4.0 nwg-look hypr-session-restore autostart omegonel OpenRGB devicetheming; do
        if [[ -e "$CONFIG_HOME/$d" ]]; then
            cp -a "$CONFIG_HOME/$d" "$BACKUP_DIR/"
        fi
    done
    for f in "$HOME/.zshrc" "$CONFIG_HOME/starship.toml" "$CONFIG_HOME/mimeapps.list"; do
        if [[ -e "$f" ]]; then
            cp -a "$f" "$BACKUP_DIR/$(basename "$f")"
        fi
    done
    if [[ -d "$LOCAL_BIN" ]]; then
        cp -a "$LOCAL_BIN" "$BACKUP_DIR/local-bin"
    fi
    if have pacman; then
        pacman -Qqe > "$BACKUP_DIR/pacman-explicit.txt" 2>/dev/null || true
    fi
    if have hyprctl && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
        hyprctl monitors -j > "$BACKUP_DIR/monitors.json" 2>/dev/null || true
    fi
    ok "$BACKUP_DIR"
}

extract_var() {
    local name="$1" file="$2" value
    value="$(grep -hoE "^export ${name}=.*" "$file" 2>/dev/null | tail -n1 | cut -d= -f2- | sed -E 's/^"(.*)"$/\1/')"
    case "$value" in
        *'${'*) return 0 ;;
    esac
    printf '%s' "$value"
}

existing_secret() {
    sed -nE "s/^$1=(.*)$/\1/p" "$SECRETS_FILE" 2>/dev/null | tail -n1
}

write_secrets() {
    say "Секреты"
    if (( DRY_RUN )); then
        info "[dry-run] $SECRETS_FILE"
        return 0
    fi
    mkdir -p "$SECRETS_DIR"
    chmod 700 "$SECRETS_DIR"
    touch "$SECRETS_FILE"
    chmod 600 "$SECRETS_FILE"

    local base key model claude proxy proxy_port
    base="$(extract_var OPENAI_API_BASE "$HOME/.zshrc" || true)"
    key="$(extract_var OPENAI_API_KEY "$HOME/.zshrc" || true)"
    model="$(extract_var OPENAI_MODEL_NAME "$HOME/.zshrc" || true)"
    claude="$(extract_var CLAUDE_MODEL "$HOME/.zshrc" || true)"
    proxy="$(grep -oE 'tg-ws-proxy-cli .*--secret [0-9a-fA-F]+' "$CONFIG_HOME/hypr/hyprland.lua" 2>/dev/null | grep -oE '[0-9a-fA-F]+$' | head -n1 || true)"

    [[ -n "$base" ]]   || base="$(existing_secret OPENAI_API_BASE)"
    [[ -n "$key" ]]    || key="$(existing_secret OPENAI_API_KEY)"
    [[ -n "$model" ]]  || model="$(existing_secret OPENAI_MODEL_NAME)"
    [[ -n "$claude" ]] || claude="$(existing_secret CLAUDE_MODEL)"
    [[ -n "$proxy" ]]  || proxy="$(existing_secret TG_WS_PROXY_SECRET)"
    proxy_port="$(existing_secret TG_WS_PROXY_PORT)"
    [[ -n "$proxy_port" ]] || proxy_port=8888

    umask 077
    {
        echo "# Секреты omegonel (локально, git игнорирует этот файл)"
        echo "# Сгенерировано: $(date '+%F %T')"
        echo
        echo "OPENAI_API_BASE=${base:-https://tokenharbor.ai}"
        [[ -n "$key" ]] && echo "OPENAI_API_KEY=$key"
        echo "CLAUDE_MODEL=${claude:-${model:-deepseek-v4.1-flash:free}}"
        echo "OPENAI_MODEL_NAME=${model:-${claude:-deepseek-v4.1-flash:free}}"
        [[ -n "$proxy" ]] && echo "TG_WS_PROXY_SECRET=$proxy"
        echo "TG_WS_PROXY_PORT=$proxy_port"
    } > "$SECRETS_FILE"
    chmod 600 "$SECRETS_FILE"
    ok "$SECRETS_FILE (chmod 600)"
}

# ---------------------------------------------------------------------------
#  Конфиги
# ---------------------------------------------------------------------------
copy_dir() {
    local rel="$1"
    local src="$REPO_DIR/config/$rel"
    local dst="$CONFIG_HOME/$rel"
    [[ -d "$src" ]] || return 0
    backup_path "$dst"
    run mkdir -p "$dst"
    if have rsync; then
        if (( CLEAN )); then
            run rsync -a --delete \
                --exclude '__pycache__/' --exclude '*.pyc' --exclude '*.bak*' \
                "$src/" "$dst/"
        else
            run rsync -a \
                --exclude '__pycache__/' --exclude '*.pyc' --exclude '*.bak*' \
                "$src/" "$dst/"
        fi
    else
        run cp -a "$src/." "$dst/"
    fi
    ok "$rel"
}

copy_file() {
    local rel="$1"
    local src="$REPO_DIR/config/$rel"
    local dst="$CONFIG_HOME/$rel"
    [[ -f "$src" ]] || return 0
    backup_path "$dst"
    run mkdir -p "$(dirname "$dst")"
    run cp -a "$src" "$dst"
    ok "$rel"
}

copy_configs() {
    say "Конфиги → $CONFIG_HOME"
    run mkdir -p "$CONFIG_HOME" "$LOCAL_BIN" "$STATE_HOME"
    for d in hypr waybar quickshell foot kitty rofi dunst wlogout fastfetch btop cava yazi nvim \
             gtk-3.0 gtk-4.0 nwg-look hypr-session-restore autostart; do
        copy_dir "$d"
    done
    for f in starship.toml mimeapps.list; do
        copy_file "$f"
    done

    # secret example
    if [[ -f "$REPO_DIR/config/omegonel/secrets.env.example" ]]; then
        run mkdir -p "$SECRETS_DIR"
        run cp -a "$REPO_DIR/config/omegonel/secrets.env.example" "$SECRETS_DIR/secrets.env.example"
        ok "omegonel/secrets.env.example"
    fi

    # ~/.zshrc
    if [[ -f "$REPO_DIR/home/.zshrc" ]]; then
        backup_path "$HOME/.zshrc"
        run cp -a "$REPO_DIR/home/.zshrc" "$HOME/.zshrc"
        ok ".zshrc"
    fi

    # RGB/OpenRGB — только по запросу: профили привязаны к конкретному железу
    if (( WITH_RGB )); then
        copy_dir "OpenRGB"
        copy_dir "devicetheming"
        warn "OpenRGB/калибровка скопированы как шаблон старого железа."
        warn "Проверьте зоны и при необходимости перекалибруйте: devicetheming zones && devicetheming calibrate"
    else
        info "OpenRGB и калибровка пропущены (--with-rgb, если нужно)"
    fi

    # custom commands
    say "Кастомные команды → $LOCAL_BIN"
    run mkdir -p "$LOCAL_BIN"
    local f name
    for f in "$REPO_DIR"/local/bin/*; do
        [[ -f "$f" ]] || continue
        name="$(basename "$f")"
        backup_path "$LOCAL_BIN/$name"
        run cp -a "$f" "$LOCAL_BIN/$name"
        (( DRY_RUN )) || chmod +x "$LOCAL_BIN/$name"
    done
    ok "$(find "$REPO_DIR/local/bin" -maxdepth 1 -type f | wc -l) команд"

    # helper scripts that omegonel calls from the repo
    (( DRY_RUN )) || chmod +x "$REPO_DIR/scripts/"*.sh 2>/dev/null || true
}

wallpaper_dir_rel() {
    local rel
    if [[ -d "$HOME/SSD/DownloadsStorage/Wallpapers" ]]; then
        rel="SSD/DownloadsStorage/Wallpapers"
    elif [[ -d "$HOME/Pictures/Wallpapers" ]]; then
        rel="Pictures/Wallpapers"
    elif [[ -d "$HOME/Downloads/Wallpapers" ]]; then
        rel="Downloads/Wallpapers"
    elif [[ -d "$HOME/Wallpapers" ]]; then
        rel="Wallpapers"
    else
        rel="Pictures/Wallpapers"
    fi
    printf '%s\n' "$rel"
}

install_wallpapers() {
    say "Обои"
    run mkdir -p "$WALLPAPER_DIR"
    if [[ -f "$WALLPAPER_SRC" ]]; then
        run cp -a "$WALLPAPER_SRC" "$WALLPAPER_DIR/"
        ok "AS03.png → $WALLPAPER_DIR"
    else
        warn "assets/wallpapers/AS03.png не найден"
    fi

    local rel abs default conf existing_rel
    rel="$(wallpaper_dir_rel)"
    conf="$CONFIG_HOME/quickshell/hyprquickpaper/config.json"
    if [[ -f "$conf" ]] && have jq; then
        existing_rel="$(jq -r '.wallpaper_path // empty' "$conf" 2>/dev/null || true)"
        if [[ -n "$existing_rel" && -d "$HOME/$existing_rel" ]]; then
            rel="$existing_rel"
        fi
    fi
    abs="$HOME/$rel"
    default="$WALLPAPER_DIR/AS03.png"
    run mkdir -p "$abs"
    if [[ -f "$default" && ! -e "$abs/AS03.png" ]]; then
        run cp -a "$default" "$abs/"
        ok "копия для выбора обоев: $abs/AS03.png"
    fi

    if [[ -f "$conf" ]] && have jq && (( ! DRY_RUN )); then
        local tmp
        tmp="$(mktemp "$conf.XXXXXX")"
        if jq --arg p "$rel" '.wallpaper_path = $p' "$conf" > "$tmp"; then
            mv -f "$tmp" "$conf"
            ok "wallpaper_path = $rel"
        else
            rm -f "$tmp"
            warn "не удалось обновить wallpaper_path"
        fi
    fi

    if (( ! DRY_RUN )); then
        local current=""
        if [[ -s "$WALLPAPER_STATE" ]]; then
            current="$(head -n1 "$WALLPAPER_STATE")"
        fi
        if [[ -z "$current" || ! -f "$current" ]]; then
            if [[ -f "$default" ]]; then
                mkdir -p "$(dirname "$WALLPAPER_STATE")"
                printf '%s\n' "$default" > "$WALLPAPER_STATE"
                ok "обои по умолчанию выбраны для следующего входа"
            fi
        else
            warn "сохранён текущий выбор обоев: $current"
        fi
    fi
}

substitute_paths() {
    (( DRY_RUN )) && { info "[dry-run] замена /home/thronel → $HOME"; return 0; }
    say "Подстановка путей"
    local dirs=("$CONFIG_HOME/hypr" "$CONFIG_HOME/waybar" "$CONFIG_HOME/quickshell"
                "$CONFIG_HOME/fastfetch" "$CONFIG_HOME/wlogout" "$CONFIG_HOME/dunst"
                "$CONFIG_HOME/foot" "$CONFIG_HOME/kitty" "$CONFIG_HOME/rofi"
                "$CONFIG_HOME/nvim" "$HOME/.zshrc" "$LOCAL_BIN")
    mapfile -t files < <(grep -rIl '/home/thronel' "${dirs[@]}" 2>/dev/null || true)
    if (( ${#files[@]} )); then
        sed -i "s#/home/thronel#$HOME#g" "${files[@]}"
        ok "пути обновлены (${#files[@]} файлов)"
    else
        ok "пути уже корректны"
    fi
}

generate_monitors() {
    local script="$REPO_DIR/scripts/gen-monitors.sh"
    [[ -x "$script" ]] || return 0
    say "Мониторы"
    if (( DRY_RUN )); then
        info "[dry-run] $script"
        return 0
    fi
    if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && have hyprctl; then
        "$script" && ok "monitors.lua собран из текущей сессии"
    else
        "$script" --default >/dev/null 2>&1 || true
        ok "monitors.lua: универсальный вариант (пересоберётся после входа)"
    fi
}

run_theme() {
    local theme_py="$CONFIG_HOME/waybar/scripts/theme.py"
    [[ -f "$theme_py" ]] || return 0
    (( DRY_RUN )) && { info "[dry-run] theme.py"; return 0; }
    say "Тема"
    if have python3 && python3 "$theme_py" >/dev/null 2>&1; then
        ok "палитры Waybar/foot/kitty/starship/cava/dunst пересобраны"
    else
        warn "theme.py не смог пересобрать тему (не критично)"
    fi
}

reload_session() {
    (( DRY_RUN )) && return 0
    if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]] && have hyprctl; then
        if hyprctl reload >/dev/null 2>&1; then
            ok "Hyprland перезагружен"
            local errors
            errors="$(hyprctl configerrors 2>/dev/null || true)"
            if [[ -n "$errors" && "$errors" != "no errors" ]]; then
                warn "Hyprland сообщает об ошибках:"
                printf '%s\n' "$errors" | sed 's/^/    /'
            fi
        else
            warn "hyprctl reload не сработал — перезайдите в сессию"
        fi
    else
        info "Hyprland не запущен: конфиг применится при следующем входе"
    fi
}

install_command_stub() {
    # ~/.local/bin/omegonel уже скопирован из local/bin. Дополнительно
    # запоминаем путь к репозиторию, чтобы команда работала из любой папки.
    (( DRY_RUN )) && return 0
    mkdir -p "$SECRETS_DIR"
    printf '%s\n' "$REPO_DIR" > "$SECRETS_DIR/repo.path"
    chmod 644 "$SECRETS_DIR/repo.path"
}

# ---------------------------------------------------------------------------
#  Установка / обновление
# ---------------------------------------------------------------------------
do_install() {
    show_summary
    preflight
    bootstrap_gum

    if (( DO_PACKAGES )); then
        say "Пакеты"
        install_packages
    else
        warn "Установка пакетов отключена"
    fi

    make_backup
    write_secrets
    copy_configs
    set_default_shell
    install_wallpapers
    substitute_paths
    generate_monitors
    run_theme
    install_command_stub
    reload_session

    cat <<EOF

${C_GREEN}${C_BOLD}Ω omegonel установлен.${C_RESET}

  Что дальше:
    1. Заполните секреты:   ${C_BOLD}$SECRETS_FILE${C_RESET}
    2. Откройте новый терминал (zsh уже оболочка по умолчанию)
    3. Перезайдите в Hyprland или выполните: hyprctl reload
    4. Диагностика:         ${C_BOLD}omegonel doctor${C_RESET}
    5. Кейбинды:            ${C_BOLD}omegonel keys${C_RESET}
    6. Команды:             ${C_BOLD}omegonel commands${C_RESET}
    7. Мониторы:            ${C_BOLD}omegonel monitors${C_RESET} (после входа)
    8. GPU:                 ${C_BOLD}omegonel gpu${C_RESET}

  Резервная копия старых конфигов:
    $BACKUP_DIR

  Репозиторий:
    $REPO_DIR

EOF
}

do_update() {
    show_summary
    preflight
    make_backup
    write_secrets
    copy_configs
    set_default_shell
    install_wallpapers
    substitute_paths
    generate_monitors
    run_theme
    install_command_stub
    reload_session
    ok "обновление завершено (пакеты не трогались)"
}

do_uninstall() {
    say "Удаление omegonel"
    local latest
    latest="$(find "$BACKUP_ROOT" -maxdepth 1 -type d -name 'omegonel-*' 2>/dev/null | sort -r | head -n1 || true)"
    if [[ -z "$latest" ]]; then
        warn "Резервных копий не найдено."
        if ! ui_confirm "Убрать только команды omegonel из ~/.local/bin?" n; then
            return 0
        fi
        local f name
        for f in "$REPO_DIR"/local/bin/*; do
            name="$(basename "$f")"
            [[ -f "$LOCAL_BIN/$name" ]] && cmp -s "$f" "$LOCAL_BIN/$name" && rm -f "$LOCAL_BIN/$name" && ok "удалено: $name"
        done
        return 0
    fi
    printf '  Последняя резервная копия: %s\n' "$latest"
    if ! ui_confirm "Восстановить конфиги из неё? Текущие файлы будут сохранены в $BACKUP_DIR" n; then
        return 0
    fi
    make_backup
    if (( ! DRY_RUN )); then
        local item
        for item in hypr waybar quickshell foot kitty rofi dunst wlogout fastfetch btop cava yazi nvim \
                    gtk-3.0 gtk-4.0 nwg-look hypr-session-restore autostart omegonel OpenRGB devicetheming; do
            if [[ -d "$latest/$item" ]]; then
                rm -rf "${CONFIG_HOME:?}/$item"
                mkdir -p "$CONFIG_HOME"
                cp -a "$latest/$item" "$CONFIG_HOME/"
            fi
        done
        for item in .zshrc starship.toml mimeapps.list; do
            if [[ -e "$latest/$item" ]]; then
                if [[ "$item" == ".zshrc" ]]; then
                    cp -a "$latest/$item" "$HOME/$item"
                else
                    cp -a "$latest/$item" "$CONFIG_HOME/$item"
                fi
            fi
        done
        if [[ -d "$latest/local-bin" ]]; then
            mkdir -p "$LOCAL_BIN"
            cp -a "$latest/local-bin/." "$LOCAL_BIN/"
        fi
        ok "конфиги восстановлены из $latest"
    fi
}

# ---------------------------------------------------------------------------
#  main
# ---------------------------------------------------------------------------
case "$MODE" in
    backup)
        exec bash "$REPO_DIR/scripts/backup.sh" "$@"
        ;;
    doctor)
        exec bash "$REPO_DIR/scripts/doctor.sh" "$@"
        ;;
esac

banner
setup_sudo

if (( INTERACTIVE )) && [[ "$MODE" == "install" && $DO_PACKAGES -eq 1 ]]; then
    choice="$(ui_choose "Что сделать?" \
        "Полная установка (пакеты + конфиги)" \
        "Только конфиги (без пакетов)" \
        "Обновить конфиги (пакеты уже стоят)" \
        "Выход")" || exit 0
    case "$choice" in
        "Только конфиги"*) DO_PACKAGES=0 ;;
        "Обновить"*) MODE=update; DO_PACKAGES=0 ;;
        "Выход") exit 0 ;;
    esac
fi

case "$MODE" in
    install) do_install ;;
    update) do_update ;;
    uninstall) do_uninstall ;;
    *)
        printf 'install.sh: неизвестный режим %s\n' "$MODE" >&2
        exit 2
        ;;
esac
