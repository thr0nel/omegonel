#!/usr/bin/env bash
# ============================================================================
#  Ω omegonel — установщик rice для Arch Linux + Hyprland (Wayland)
# ============================================================================
#  Интерфейс: ASCII-логотип из thronel/new.txt, интерактивное меню режимов
#  и один общий прогресс-бар. Подробный вывод установки пишется в
#  /tmp/omegonel_install_<пользователь>.log, чтобы терминал оставался чистым.
#
#  Быстрый старт:
#      git clone https://github.com/thr0nel/omegonel.git
#      cd omegonel
#      ./install.sh
#
#  Если это git-клон, установщик перед запуском сам делает git pull --ff-only
#  (отключается флагом --no-self-update).
#
#  Меню (запуск без аргументов):
#      Полная установка — Yes for all
#      Полная установка — с подтверждениями
#      Только конфиги / Обновить конфиги
#      Dry-run / Восстановление / Бэкап / Диагностика / Настройки
#
#  Флаги (нужны для автоматизации; без флагов открывается меню):
#      -y, --yes          без вопросов
#      -n, --dry-run      ничего не менять, показать план
#      --no-packages      только конфиги
#      --update           обновить конфиги (без пакетов)
#      --uninstall        восстановить из последней резервной копии
#      --backup           сохранить живые конфиги в репозиторий
#      --doctor           диагностика
#      --with-rgb         OpenRGB + калибровка подсветки
#      --with-runecast    RuneCast: руны на рабочем столе + автозапуск
#      --with-runecast-firefox  RuneCast для Firefox: поле рун на новой вкладке
#                         и в новых окнах (включает --with-runecast)
#      --with-shutdown    кинематографичное выключение (root helper, sudoers,
#                         тихая командная строка ядра)
#      --with-plymouth    чёрная тема Plymouth (вместе с --with-shutdown)
#      --with-autologin   автологин SDDM + hyprlock сразу после входа
#      --no-chsh          не менять оболочку входа
#      --profile=ИМЯ      desktop|laptop|phone — переопределить профиль железа
#      --no-tui           без меню/прогресс-бара, обычный вывод
#      --clean            удалять файлы, которых больше нет в репозитории
#      --no-self-update   не делать git pull перед установкой
#      --verbose          писать выполненные команды в лог
#      -h, --help         справка
# ============================================================================
set -euo pipefail

VERSION="3.3.0"

# Аргументы нужны как есть, если установщик перезапустит себя после git pull.
ORIG_ARGS=("$@")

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
# Уникальное имя на пользователя: общий /tmp-файл ломался, если его уже
# создал другой пользователь (Permission denied при открытии на запись).
LOG_FILE="${OMEGONEL_LOG:-/tmp/omegonel_install_${USER:-$(id -un)}.log}"

MODE=install
DO_PACKAGES=1
ASSUME_YES=0
DRY_RUN=0
WITH_RGB=0
WITH_RUNECAST=0
WITH_RUNECAST_FIREFOX=0
WITH_SHUTDOWN=0
WITH_PLYMOUTH=0
WITH_AUTOLOGIN=0
REFRESH_SHUTDOWN=0
NO_CHSH=0
NO_CHSH_SET=0
# Мобильные устройства (aarch64/arm64): телефон на mainline-ядре.
IS_MOBILE=0
case "$(uname -m 2>/dev/null)" in aarch64|arm64) IS_MOBILE=1 ;; esac
# Профиль железа: desktop | laptop | phone. Определяется по железу, но его
# можно переопределить флагом --profile=... (dry-run, отладка на чужой машине).
PROFILE=""
PROFILE_SET=0
PROFILE_DIR=""
PROFILE_WEIGHT=0
NO_HW=0
NO_TUI=0
CLEAN=0
VERBOSE=0
NO_SELF_UPDATE=0
INTERACTIVE=0
TTY=0
UI_TTY=0
SKIP_MENU=0
MENU_MODE=0
APPS_CHOICES_SET=0
# Файловый менеджер и редактор rice. Меняются в меню/флагами установщика.
FILE_MANAGER="yazi"
EDITOR_CHOICE="nvim"
# Live-субтитры: скачивать ли модель whisper (~57 МБ). Меняется в меню/флагами.
LYRICS_ASR=1
LYRICS_ASR_SET=0

SUDO=""
SUDO_KEEPALIVE_PID=""
# Состояние авторизации sudo, чтобы не спрашивать пароль повторно:
# 0 — ещё не проверяли, 1 — успех, 1 в *_FAILED — окончательная неудача,
# SUDO_NO_RIGHTS — у пользователя нет прав sudo в системе.
SUDO_AUTH_OK=0
SUDO_AUTH_FAILED=0
SUDO_NO_RIGHTS=0
MENU_STTY=""

# ---------------------------------------------------------------------------
#  Справка
# ---------------------------------------------------------------------------
usage() {
    cat <<EOF
Ω omegonel $VERSION — установщик rice для Arch Linux + Hyprland

Использование:
  ./install.sh                  интерактивное меню под логотипом
  ./install.sh --yes            полная установка без вопросов
  ./install.sh --no-packages    только конфиги
  ./install.sh --update         обновить конфиги без пакетов
  ./install.sh --dry-run        показать план, ничего не менять
  ./install.sh --with-rgb       добавить OpenRGB и калибровку подсветки
  ./install.sh --with-runecast  установить RuneCast (руны на рабочем столе)
  ./install.sh --with-runecast-firefox  RuneCast + расширение для Firefox
  ./install.sh --with-shutdown  кинематографичное выключение + тихий boot
  ./install.sh --with-plymouth  чёрный Plymouth (включает --with-shutdown)
  ./install.sh --with-autologin автологин SDDM + hyprlock после входа
  ./install.sh --no-self-update не делать git pull перед установкой
  ./install.sh --no-hw          не трогать udev/группы/сервисы оборудования
  ./install.sh --profile=phone  профиль железа: desktop|laptop|phone
  ./install.sh --file-manager=dolphin   yazi|dolphin|nautilus|thunar|pcmanfm|none
  ./install.sh --editor=code            nvim|code|zed|helix|kate|emacs|none
  ./install.sh --with-lyrics-asr        скачать модель live-субтитров (≈57 МБ)
  ./install.sh --no-lyrics-asr          не скачивать модель: без текста писать «текста нет»
  ./install.sh --uninstall      восстановить из последней резервной копии

Подробный лог установки: $LOG_FILE
EOF
}

# ---------------------------------------------------------------------------
#  Аргументы
# ---------------------------------------------------------------------------
for arg in "$@"; do
    case "$arg" in
        -y|--yes|--force)          ASSUME_YES=1; SKIP_MENU=1 ;;
        -n|--dry-run)              DRY_RUN=1; SKIP_MENU=1 ;;
        --no-packages|--config-only) DO_PACKAGES=0; SKIP_MENU=1 ;;
        --update)                  MODE=update; DO_PACKAGES=0; SKIP_MENU=1 ;;
        --uninstall|--remove)      MODE=uninstall; SKIP_MENU=1 ;;
        --backup)                  MODE=backup; SKIP_MENU=1 ;;
        --doctor)                  MODE=doctor; SKIP_MENU=1 ;;
        --with-rgb)                WITH_RGB=1 ;;
        --with-runecast)           WITH_RUNECAST=1 ;;
        --with-runecast-firefox)   WITH_RUNECAST=1; WITH_RUNECAST_FIREFOX=1 ;;
        --with-shutdown)           WITH_SHUTDOWN=1 ;;
        --with-plymouth)           WITH_SHUTDOWN=1; WITH_PLYMOUTH=1 ;;
        --with-autologin)          WITH_AUTOLOGIN=1 ;;
        --no-chsh)                 NO_CHSH=1; NO_CHSH_SET=1 ;;
        --no-hw)                   NO_HW=1 ;;
        --profile=*)
            PROFILE="${arg#*=}"; PROFILE_SET=1; SKIP_MENU=1 ;;
        --file-manager=*|--fm=*)
            FILE_MANAGER="${arg#*=}"; APPS_CHOICES_SET=1; SKIP_MENU=1 ;;
        --editor=*|--ed=*)
            EDITOR_CHOICE="${arg#*=}"; APPS_CHOICES_SET=1; SKIP_MENU=1 ;;
        --with-lyrics-asr)
            LYRICS_ASR=1; LYRICS_ASR_SET=1 ;;
        --no-lyrics-asr)
            LYRICS_ASR=0; LYRICS_ASR_SET=1 ;;
        --no-tui)                  NO_TUI=1; SKIP_MENU=1 ;;
        --no-self-update)          NO_SELF_UPDATE=1 ;;
        --clean)                   CLEAN=1 ;;
        --verbose|-v)              VERBOSE=1 ;;
        -h|--help)                 usage; exit 0 ;;
        *)
            printf 'install.sh: неизвестный аргумент: %s\n\n' "$arg" >&2
            usage >&2
            exit 2
            ;;
    esac
done

# ---------------------------------------------------------------------------
#  Профиль железа (desktop / laptop / phone)
# ---------------------------------------------------------------------------
#  hw-detect.sh только объявляет функции и ничего не печатает — его можно
#  подключать до меню, чтобы профиль был известен сразу.
if [[ -r "$REPO_DIR/scripts/hw-detect.sh" ]]; then
    # shellcheck source=/dev/null
    . "$REPO_DIR/scripts/hw-detect.sh"
fi
have_hw() { declare -F "$1" >/dev/null 2>&1; }

detect_profile() {
    if (( PROFILE_SET )); then
        case "$PROFILE" in
            desktop|laptop|phone) ;;
            *)
                printf 'install.sh: неизвестный профиль «%s» (desktop|laptop|phone)\n' "$PROFILE" >&2
                exit 2
                ;;
        esac
        return 0
    fi
    if (( IS_MOBILE )); then
        PROFILE=phone
        return 0
    fi
    if have_hw hw_is_laptop && hw_is_laptop; then
        PROFILE=laptop
        return 0
    fi
    if compgen -G "/sys/class/power_supply/BAT*" >/dev/null; then
        PROFILE=laptop
        return 0
    fi
    PROFILE=desktop
}

#  Хуки профиля: profiles/<имя>/profile.sh может объявить
#  profile_filter_packages, profile_wants_vendor_packages, profile_post_install.
#  Необъявленные хуки просто пропускаются.
load_profile_hooks() {
    PROFILE_DIR="$REPO_DIR/profiles/$PROFILE"
    if [[ -r "$PROFILE_DIR/profile.sh" ]]; then
        # shellcheck source=/dev/null
        . "$PROFILE_DIR/profile.sh"
    fi
    PROFILE_WEIGHT=0
    if profile_hook profile_post_install; then
        PROFILE_WEIGHT=6
    fi
}

profile_hook() { declare -F "$1" >/dev/null 2>&1; }

# Путь к файлу профиля, если он там есть; иначе пустая строка.
profile_file() {
    local rel="$1"
    [[ -n "$PROFILE_DIR" && -f "$PROFILE_DIR/$rel" ]] && printf '%s\n' "$PROFILE_DIR/$rel"
    return 0
}

detect_profile
load_profile_hooks

# На телефоне смена shell на zsh ломает автологин/старт Hyprland из .bash_profile.
if [[ "$PROFILE" == phone ]] && (( ! NO_CHSH_SET )); then
    NO_CHSH=1
fi

case "$FILE_MANAGER" in
    yazi|dolphin|nautilus|thunar|pcmanfm|none) ;;
    *)
        printf 'install.sh: неизвестный файловый менеджер «%s»\n' "$FILE_MANAGER" >&2
        printf 'Доступно: yazi, dolphin, nautilus, thunar, pcmanfm, none\n' >&2
        exit 2
        ;;
esac
case "$EDITOR_CHOICE" in
    nvim|code|zed|helix|kate|emacs|none) ;;
    *)
        printf 'install.sh: неизвестный редактор «%s»\n' "$EDITOR_CHOICE" >&2
        printf 'Доступно: nvim, code, zed, helix, kate, emacs, none\n' >&2
        exit 2
        ;;
esac

# ---------------------------------------------------------------------------
#  Терминал и лог
# ---------------------------------------------------------------------------
if [[ -t 0 && -t 1 ]]; then
    TTY=1
fi
INTERACTIVE=$TTY
if (( TTY && ! NO_TUI )); then
    UI_TTY=1
fi

# Если запуск неинтерактивный и режим не задан флагом — не зависаем на меню.
if (( ! TTY && ! SKIP_MENU )); then
    ASSUME_YES=1
fi

# fd 3 — «настоящий» терминал для меню, прогресс-бара и вопросов.
if (( UI_TTY )); then
    exec 3>/dev/tty
else
    exec 3>&1
fi

if (( UI_TTY )); then
    C_RESET=$'\033[0m'; C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'
    C_CYAN=$'\033[1;36m'; C_GREEN=$'\033[1;32m'; C_YELLOW=$'\033[1;33m'
    C_RED=$'\033[1;31m'; C_MAGENTA=$'\033[1;35m'; C_BLUE=$'\033[1;34m'
else
    C_RESET=""; C_BOLD=""; C_DIM=""; C_CYAN=""; C_GREEN=""
    C_YELLOW=""; C_RED=""; C_MAGENTA=""; C_BLUE=""
fi

init_log() {
    local dir
    dir="$(dirname "$LOG_FILE")"
    if ! mkdir -p "$dir" 2>/dev/null || ! : >"$LOG_FILE" 2>/dev/null; then
        # /tmp недоступен или файл принадлежит другому пользователю —
        # уходим в личный state-каталог, а не в общий /tmp.
        LOG_FILE="${STATE_HOME:-$HOME/.local/state}/omegonel/install.log"
        mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null || true
        : >"$LOG_FILE" 2>/dev/null || LOG_FILE="/dev/null"
    fi
    chmod 600 "$LOG_FILE" 2>/dev/null || true
    {
        printf 'omegonel %s — %s\n' "$VERSION" "$(date '+%F %T')"
        printf 'repo: %s\n' "$REPO_DIR"
        printf 'args: %s\n' "$*"
        printf 'mode: %s packages=%s dry_run=%s rgb=%s shutdown=%s plymouth=%s chsh=%s clean=%s\n\n' \
            "$MODE" "$DO_PACKAGES" "$DRY_RUN" "$WITH_RGB" "$WITH_SHUTDOWN" "$WITH_PLYMOUTH" "$NO_CHSH" "$CLEAN"
    } >>"$LOG_FILE"
}

log_line() { printf '%s\n' "$*" >>"$LOG_FILE"; }
log_cmd()  { printf '+ %s\n' "$*" >>"$LOG_FILE"; }

init_log "$@"

# ---------------------------------------------------------------------------
#  Прогресс-бар
# ---------------------------------------------------------------------------
PROGRESS_TOTAL=0
PROGRESS_DONE=0
PROGRESS_ACTIVE=0
PROGRESS_WIDTH=32
PROGRESS_LABEL=""
PROGRESS_ERRORS=()

progress_init() {
    PROGRESS_TOTAL="${1:-100}"
    PROGRESS_DONE=0
    PROGRESS_ERRORS=()
    if (( DRY_RUN || ! UI_TTY )); then
        PROGRESS_ACTIVE=0
        return 0
    fi
    PROGRESS_ACTIVE=1
    local cols="${COLUMNS:-}"
    if [[ -z "$cols" ]]; then
        cols="$(tput cols 2>/dev/null || echo 80)"
    fi
    [[ "$cols" =~ ^[0-9]+$ ]] || cols=80
    PROGRESS_WIDTH=$((cols - 46))
    (( PROGRESS_WIDTH > 40 )) && PROGRESS_WIDTH=40
    (( PROGRESS_WIDTH < 12 )) && PROGRESS_WIDTH=12
    progress_render
}

progress_render() {
    (( PROGRESS_ACTIVE && UI_TTY )) || return 0
    local pct=0 filled empty label="$PROGRESS_LABEL"
    local bar_fill="" bar_empty=""
    (( PROGRESS_TOTAL > 0 )) && pct=$((PROGRESS_DONE * 100 / PROGRESS_TOTAL))
    (( pct > 100 )) && pct=100
    filled=$((pct * PROGRESS_WIDTH / 100))
    empty=$((PROGRESS_WIDTH - filled))
    printf -v bar_fill '%*s' "$filled" ''
    printf -v bar_empty '%*s' "$empty" ''
    bar_fill=${bar_fill// /█}
    bar_empty=${bar_empty// /░}
    if (( ${#label} > 24 )); then
        label="${label:0:23}…"
    fi
    printf '\r%s[%s%s%s%s]%s %3d%%  %s%-24s%s\033[K' \
        "$C_DIM" "$C_GREEN" "$bar_fill" "$C_DIM" "$bar_empty" "$C_RESET" \
        "$pct" "$C_DIM" "$label" "$C_RESET" >&3
}

progress_pause() {
    if (( PROGRESS_ACTIVE && UI_TTY )); then
        printf '\r\033[2K' >&3
    fi
    return 0
}

progress_step() {
    local label="$1" weight="$2"
    shift 2
    PROGRESS_LABEL="$label"
    progress_render
    local rc=0
    if (( PROGRESS_ACTIVE )); then
        if "$@" >>"$LOG_FILE" 2>&1; then rc=0; else rc=$?; fi
    else
        if (( TTY )); then
            # dry-run / --no-tui: показываем вывод, но дублируем его в лог.
            if "$@" 2>&1 | tee -a "$LOG_FILE"; then rc=0; else rc=$?; fi
        else
            if "$@" >>"$LOG_FILE" 2>&1; then rc=0; else rc=$?; fi
        fi
    fi
    PROGRESS_DONE=$((PROGRESS_DONE + weight))
    (( PROGRESS_DONE > PROGRESS_TOTAL )) && PROGRESS_DONE=$PROGRESS_TOTAL
    if (( rc != 0 )); then
        PROGRESS_ERRORS+=("$label")
        log_line "!!! шаг «$label» завершился с кодом $rc"
    fi
    progress_render
    return 0
}

progress_finish() {
    if (( PROGRESS_ACTIVE )); then
        PROGRESS_DONE=$PROGRESS_TOTAL
        PROGRESS_LABEL="Готово"
        progress_render
        printf '\n' >&3
        PROGRESS_ACTIVE=0
    fi
    if (( ${#PROGRESS_ERRORS[@]} )); then
        printf '\n%s! Некоторые шаги завершились с ошибкой:%s\n' "$C_YELLOW" "$C_RESET" >&3
        local step
        for step in "${PROGRESS_ERRORS[@]}"; do
            printf '   - %s\n' "$step" >&3
        done
        printf '   Подробности: %s\n' "$LOG_FILE" >&3
    fi
}

# ---------------------------------------------------------------------------
#  Вопросы и sudo
# ---------------------------------------------------------------------------
ui_confirm() {
    local prompt="$1" default="${2:-y}" answer suffix
    (( ASSUME_YES )) && return 0
    (( INTERACTIVE )) || return 1
    if [[ "$default" == y ]]; then suffix="[Y/n]"; else suffix="[y/N]"; fi
    progress_pause
    printf '%s%s%s %s ' "$C_YELLOW" "$prompt" "$C_RESET" "$suffix" >&3
    IFS= read -r answer </dev/tty || answer=""
    # Стираем строку с вопросом и ответом, возвращая чистый интерфейс.
    printf '\033[1A\r\033[2K' >&3
    progress_render
    case "$answer" in
        "")       [[ "$default" == y ]] ;;
        [YyДд]*)  true ;;
        [NnНн]*)  false ;;
        *)        [[ "$default" == y ]] ;;
    esac
}

start_sudo_keepalive() {
    (( EUID == 0 )) && return 0
    [[ -n "$SUDO" ]] || return 0
    [[ -n "$SUDO_KEEPALIVE_PID" ]] && return 0
    (
        while sleep 50; do
            sudo -n true >/dev/null 2>&1 || exit 0
        done
    ) &
    SUDO_KEEPALIVE_PID=$!
}

sudo_auth() {
    (( EUID == 0 )) && { SUDO_AUTH_OK=1; return 0; }
    [[ -n "$SUDO" ]] || { SUDO_NO_RIGHTS=1; return 2; }
    (( SUDO_AUTH_OK )) && return 0

    if sudo -n true >>"$LOG_FILE" 2>&1; then
        SUDO_AUTH_OK=1
        start_sudo_keepalive
        return 0
    fi

    # Пароль уже спрашивали и он не подошёл — не повторяем запрос
    # (иначе preflight, chsh и reboot спрашивают по кругу).
    (( SUDO_AUTH_FAILED )) && return 1
    (( SUDO_NO_RIGHTS )) && return 2

    # Проверяем, есть ли у пользователя право sudo вообще. Если есть, но
    # нужен пароль, sudo пишет "a password is required"; если права нет —
    # "not in the sudoers file" / "not allowed". Это позволяет сразу
    # завершиться, а не крутить три бесполезных запроса пароля.
    local probe
    probe="$(LC_ALL=C sudo -n -l 2>&1 >/dev/null || true)"
    case "$probe" in
        *"not allowed"*|*"may not run sudo"*|*"not in the sudoers file"*)
            SUDO_NO_RIGHTS=1
            printf '\n%sУ пользователя %s нет прав sudo.%s\n' \
                "$C_RED" "$(id -un)" "$C_RESET" >&3
            printf '  Установка пакетов и смена оболочки невозможны.\n' >&3
            printf '  Попросите администратора добавить вас в sudoers или запустите установщик от root.\n' >&3
            return 2
            ;;
    esac

    if (( ! INTERACTIVE )) || [[ ! -r /dev/tty || ! -w /dev/tty ]]; then
        SUDO_AUTH_FAILED=1
        printf '\n%sНет терминала для ввода пароля sudo — установка пакетов невозможна.%s\n' \
            "$C_RED" "$C_RESET" >&3
        return 1
    fi

    local tries=0 pass stty_saved erase=0
    while (( tries < 3 )); do
        # Стираем строку с предыдущей ошибкой, а не копим их в терминале.
        (( erase )) && printf '\033[1A\r\033[2K' >&3
        progress_pause
        printf '%sПароль sudo для %s:%s ' "$C_YELLOW" "$(id -un)" "$C_RESET" >&3
        stty_saved="$(stty -g </dev/tty 2>/dev/null || true)"
        [[ -n "$stty_saved" ]] && stty -echo </dev/tty 2>/dev/null || true
        if ! IFS= read -rs pass </dev/tty; then
            [[ -n "$stty_saved" ]] && stty "$stty_saved" </dev/tty 2>/dev/null || true
            printf '\r\033[2K' >&3
            printf '%sВвод пароля прерван.%s\n' "$C_RED" "$C_RESET" >&3
            SUDO_AUTH_FAILED=1
            progress_render
            return 1
        fi
        [[ -n "$stty_saved" ]] && stty "$stty_saved" </dev/tty 2>/dev/null || true
        # Пароль не эхоится, поэтому курсор остаётся на строке запроса.
        printf '\r\033[2K' >&3
        if printf '%s\n' "$pass" | sudo -S -p '' -v >>"$LOG_FILE" 2>&1; then
            SUDO_AUTH_OK=1
            start_sudo_keepalive
            progress_render
            return 0
        fi
        tries=$((tries + 1))
        if (( tries < 3 )); then
            printf '%sНеверный пароль sudo.%s Осталось попыток: %d\n' \
                "$C_RED" "$C_RESET" "$((3 - tries))" >&3
            erase=1
        fi
    done
    # Все попытки исчерпаны: сообщаем один раз и больше не спрашиваем.
    printf '%sНеверный пароль sudo. Авторизация не выполнена.%s\n' \
        "$C_RED" "$C_RESET" >&3
    SUDO_AUTH_FAILED=1
    progress_render
    return 1
}

# ---------------------------------------------------------------------------
#  Логотип и меню
# ---------------------------------------------------------------------------
logo_source() {
    local f
    for f in "$REPO_DIR/thronel/new.txt" "$REPO_DIR/new.txt" "$HOME/new.txt"; do
        if [[ -f "$f" ]]; then
            cat "$f"
            return 0
        fi
    done
    cat <<'EOF'
   ___                 _
  / _ \ _ __ ___   ___| | ___ _ __
 | | | | '_ ` _ \ / _ \ |/ _ \ '_ \
 | |_| | | | | | |  __/ |  __/ | | |
  \___/|_| |_| |_|\___|_|\___|_| |_|
EOF
}

banner() {
    local logo
    logo="$(logo_source)"
    if (( UI_TTY )); then
        # Каждый экран меню начинается с чистого терминала, поэтому старое
        # меню и подсказки не дублируются, а логотип остаётся наверху.
        printf '\033[H\033[2J' >&3
    fi
    printf '%s%s%s\n' "$C_MAGENTA" "$logo" "$C_RESET" >&3
    printf '  %sΩ omegonel %s · Arch Linux · Hyprland · Wayland%s\n\n' \
        "$C_DIM" "$VERSION" "$C_RESET" >&3
}

restore_tty() {
    if [[ -n "$MENU_STTY" ]]; then
        stty "$MENU_STTY" </dev/tty 2>/dev/null || true
        MENU_STTY=""
    fi
}

menu_select() {
    local prompt="$1"
    shift
    local -a items=("$@")
    local count=${#items[@]}
    local selected=0 i key seq seq2 lines

    if (( count == 0 )); then
        return 1
    fi

    if (( ! UI_TTY )); then
        if [[ -t 0 ]]; then
            local choice
            printf '\n%s\n' "$prompt" >&3
            for ((i = 0; i < count; i++)); do
                printf '  %d) %s\n' "$((i + 1))" "${items[i]}" >&3
            done
            printf 'Выбор [1]: ' >&3
            IFS= read -r choice </dev/tty || choice=""
            printf '\033[1A\r\033[2K' >&3
            choice="${choice:-1}"
            if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= count )); then
                printf '%s\n' "${items[choice - 1]}"
                return 0
            fi
            printf '%s\n' "${items[0]}"
            return 0
        fi
        printf '%s\n' "${items[0]}"
        return 0
    fi

    MENU_STTY="$(stty -g </dev/tty 2>/dev/null || true)"
    [[ -n "$MENU_STTY" ]] && stty -echo -icanon min 1 time 0 </dev/tty 2>/dev/null || true
    lines=$((count + 2))

    while true; do
        printf '\r\033[2K%s%s%s\n' "$C_CYAN" "$prompt" "$C_RESET" >&3
        for ((i = 0; i < count; i++)); do
            if (( i == selected )); then
                printf '\r\033[2K  %s❯ %s%s\n' "$C_MAGENTA" "${items[i]}" "$C_RESET" >&3
            else
                printf '\r\033[2K    %s\n' "${items[i]}" >&3
            fi
        done
        printf '\r\033[2K  %s↑/↓ · Enter — выбрать%s\n' "$C_DIM" "$C_RESET" >&3

        IFS= read -rsn1 key </dev/tty || key=""
        case "$key" in
            "") break ;;
            [jJ]) selected=$(((selected + 1) % count)) ;;
            [kK]) selected=$(((selected - 1 + count) % count)) ;;
            [1-9])
                if (( key >= 1 && key <= count )); then
                    selected=$((key - 1))
                fi
                ;;
            $'\e')
                seq=""
                IFS= read -rsn1 -t 0.01 seq </dev/tty || true
                if [[ "$seq" == "[" ]]; then
                    seq2=""
                    IFS= read -rsn1 -t 0.01 seq2 </dev/tty || true
                    case "$seq2" in
                        A) selected=$(((selected - 1 + count) % count)) ;;
                        B) selected=$(((selected + 1) % count)) ;;
                    esac
                fi
                ;;
        esac
        printf '\033[%dA\r' "$lines" >&3
    done

    # Курсор уже возвращён в начало блока меню — стираем его целиком.
    printf '\033[J' >&3
    restore_tty
    printf '%s\n' "${items[selected]}"
}

# ---------------------------------------------------------------------------
#  Файловый менеджер и редактор
# ---------------------------------------------------------------------------
fm_label() {
    case "$1" in
        yazi)     echo "Yazi — терминал, конфиг rice" ;;
        dolphin)  echo "Dolphin — KDE" ;;
        nautilus) echo "Nautilus — GNOME" ;;
        thunar)   echo "Thunar — XFCE" ;;
        pcmanfm)  echo "PCManFM — LXDE" ;;
        none)     echo "Не устанавливать" ;;
        *)        echo "$1" ;;
    esac
}

fm_command() {
    case "$1" in
        yazi)     echo "kitty zsh -c 'yazi; zsh'" ;;
        dolphin)  echo "dolphin" ;;
        nautilus) echo "nautilus" ;;
        thunar)   echo "thunar" ;;
        pcmanfm)  echo "pcmanfm" ;;
        *)        echo "" ;;
    esac
}

fm_packages() {
    case "$1" in
        yazi)     echo "yazi" ;;
        dolphin)  echo "dolphin" ;;
        nautilus) echo "nautilus" ;;
        thunar)   echo "thunar thunar-volman gvfs" ;;
        pcmanfm)  echo "pcmanfm gvfs" ;;
        *)        echo "" ;;
    esac
}

fm_desktop() {
    case "$1" in
        dolphin)  echo "org.kde.dolphin.desktop" ;;
        nautilus) echo "org.gnome.Nautilus.desktop" ;;
        thunar)   echo "thunar.desktop" ;;
        pcmanfm)  echo "pcmanfm.desktop" ;;
        *)        echo "" ;;
    esac
}

ed_label() {
    case "$1" in
        nvim)  echo "Neovim — конфиг rice / LazyVim" ;;
        code)  echo "VS Code — Code OSS" ;;
        zed)   echo "Zed" ;;
        helix) echo "Helix — терминал" ;;
        kate)  echo "Kate — KDE" ;;
        emacs) echo "Emacs" ;;
        none)  echo "Не устанавливать" ;;
        *)     echo "$1" ;;
    esac
}

ed_command() {
    case "$1" in
        nvim)  echo "kitty nvim" ;;
        code)  echo "code" ;;
        zed)   echo "zed" ;;
        helix) echo "kitty hx" ;;
        kate)  echo "kate" ;;
        emacs) echo "emacs" ;;
        *)     echo "" ;;
    esac
}

ed_env_command() {
    case "$1" in
        nvim)  echo "nvim" ;;
        code)  echo "code" ;;
        zed)   echo "zed" ;;
        helix) echo "hx" ;;
        kate)  echo "kate" ;;
        emacs) echo "emacs" ;;
        *)     echo "" ;;
    esac
}

ed_packages() {
    case "$1" in
        nvim)  echo "neovim" ;;
        code)  echo "code" ;;
        zed)   echo "zed" ;;
        helix) echo "helix" ;;
        kate)  echo "kate" ;;
        emacs) echo "emacs" ;;
        *)     echo "" ;;
    esac
}

ed_desktop() {
    case "$1" in
        nvim)  echo "nvim.desktop" ;;
        code)  echo "code-oss.desktop" ;;
        zed)   echo "zed.desktop" ;;
        kate)  echo "org.kde.kate.desktop" ;;
        emacs) echo "emacs.desktop" ;;
        *)     echo "" ;;
    esac
}

choose_file_manager() {
    local choice
    choice="$(menu_select "Файловый менеджер (сейчас: $(fm_label "$FILE_MANAGER")):" \
        "$(fm_label yazi)" \
        "$(fm_label dolphin)" \
        "$(fm_label nautilus)" \
        "$(fm_label thunar)" \
        "$(fm_label pcmanfm)" \
        "$(fm_label none)")" || return 0
    case "$choice" in
        Yazi*)     FILE_MANAGER=yazi ;;
        Dolphin*)  FILE_MANAGER=dolphin ;;
        Nautilus*) FILE_MANAGER=nautilus ;;
        Thunar*)   FILE_MANAGER=thunar ;;
        PCManFM*)  FILE_MANAGER=pcmanfm ;;
        "Не устанавливать") FILE_MANAGER=none ;;
    esac
    APPS_CHOICES_SET=1
}

choose_editor() {
    local choice
    choice="$(menu_select "Редактор (сейчас: $(ed_label "$EDITOR_CHOICE")):" \
        "$(ed_label nvim)" \
        "$(ed_label code)" \
        "$(ed_label zed)" \
        "$(ed_label helix)" \
        "$(ed_label kate)" \
        "$(ed_label emacs)" \
        "$(ed_label none)")" || return 0
    case "$choice" in
        Neovim*) EDITOR_CHOICE=nvim ;;
        "VS Code"*) EDITOR_CHOICE=code ;;
        Zed*)    EDITOR_CHOICE=zed ;;
        Helix*)  EDITOR_CHOICE=helix ;;
        Kate*)   EDITOR_CHOICE=kate ;;
        Emacs*)  EDITOR_CHOICE=emacs ;;
        "Не устанавливать") EDITOR_CHOICE=none ;;
    esac
    APPS_CHOICES_SET=1
}

choose_lyrics_asr() {
    if ui_confirm "Скачать модель live-субтитров whisper (≈57 МБ)?" y; then
        LYRICS_ASR=1
    else
        LYRICS_ASR=0
    fi
    LYRICS_ASR_SET=1
}

choose_apps() {
    choose_file_manager
    choose_editor
    choose_lyrics_asr
    APPS_CHOICES_SET=1
}

load_app_choices() {
    (( APPS_CHOICES_SET )) && return 0
    local file="$SECRETS_DIR/choices.env" fm ed asr
    [[ -r "$file" ]] || return 0
    fm="$(sed -n 's/^OMEGONEL_FILE_MANAGER=//p' "$file" | head -n1)"
    ed="$(sed -n 's/^OMEGONEL_EDITOR=//p' "$file" | head -n1)"
    asr="$(sed -n 's/^OMEGONEL_LYRICS_ASR=//p' "$file" | head -n1)"
    case "$fm" in
        yazi|dolphin|nautilus|thunar|pcmanfm|none) FILE_MANAGER="$fm" ;;
    esac
    case "$ed" in
        nvim|code|zed|helix|kate|emacs|none) EDITOR_CHOICE="$ed" ;;
    esac
    if (( ! LYRICS_ASR_SET )); then
        case "$asr" in
            0|1) LYRICS_ASR="$asr" ;;
        esac
    fi
}

menu_settings() {
    local choice rgb shutdown plymouth autologin chsh clean verbose lyrics
    while true; do
        banner
        rgb="выкл";       (( WITH_RGB ))      && rgb="вкл"
        shutdown="выкл";  (( WITH_SHUTDOWN )) && shutdown="вкл"
        plymouth="нет";   (( WITH_PLYMOUTH )) && plymouth="да"
        autologin="выкл"; (( WITH_AUTOLOGIN )) && autologin="вкл"
        chsh="да";        (( NO_CHSH ))       && chsh="нет"
        clean="нет";      (( CLEAN ))         && clean="да"
        verbose="нет";    (( VERBOSE ))       && verbose="да"
        lyrics="вкл";     (( LYRICS_ASR ))    || lyrics="выкл"
        choice="$(menu_select "Настройки установки (Enter — переключить):" \
            "Файловый менеджер: $(fm_label "$FILE_MANAGER")" \
            "Редактор: $(ed_label "$EDITOR_CHOICE")" \
            "Live-субтитры (модель ≈57 МБ): $lyrics" \
            "OpenRGB / подсветка: $rgb" \
            "Кинематографичное выключение: $shutdown" \
            "Чёрный Plymouth (вместе с выключением): $plymouth" \
            "Автологин SDDM + hyprlock после входа: $autologin" \
            "zsh оболочкой входа: $chsh" \
            "Удалять лишние файлы (--clean): $clean" \
            "Подробный лог команд (--verbose): $verbose" \
            "← Назад")" || return 0
        case "$choice" in
            "Файловый менеджер:"*) choose_file_manager ;;
            "Редактор:"*) choose_editor ;;
            "Live-субтитры"*) LYRICS_ASR=$((!LYRICS_ASR)); LYRICS_ASR_SET=1 ;;
            "OpenRGB"*) WITH_RGB=$((!WITH_RGB)) ;;
            "Кинематографичное"*) WITH_SHUTDOWN=$((!WITH_SHUTDOWN)); (( WITH_SHUTDOWN )) || WITH_PLYMOUTH=0 ;;
            "Чёрный Plymouth"*) WITH_PLYMOUTH=$((!WITH_PLYMOUTH)); (( WITH_PLYMOUTH )) && WITH_SHUTDOWN=1 ;;
            "Автологин"*) WITH_AUTOLOGIN=$((!WITH_AUTOLOGIN)) ;;
            "zsh"*)     NO_CHSH=$((!NO_CHSH)) ;;
            "Удалять"*) CLEAN=$((!CLEAN)) ;;
            "Подробный"*) VERBOSE=$((!VERBOSE)) ;;
            "← Назад"|"") return 0 ;;
        esac
    done
}

main_menu() {
    local choice
    MENU_MODE=1
    while true; do
        banner
        choice="$(menu_select "Выберите режим установки:" \
            "Полная установка — Yes for all" \
            "Полная установка — с подтверждениями" \
            "Только конфиги (без пакетов)" \
            "Обновить конфиги (пакеты уже стоят)" \
            "Dry-run — показать план, ничего не менять" \
            "Восстановить конфиги из резервной копии" \
            "Сохранить живые конфиги в репозиторий" \
            "Диагностика системы" \
            "Настройки установки…" \
            "Выход")" || exit 0
        case "$choice" in
            "Полная установка — Yes for all")
                MODE=install; DO_PACKAGES=1; ASSUME_YES=1
                return 0
                ;;
            "Полная установка — с подтверждениями")
                MODE=install; DO_PACKAGES=1; ASSUME_YES=0
                return 0
                ;;
            "Только конфиги"*)
                MODE=install; DO_PACKAGES=0; ASSUME_YES=0
                return 0
                ;;
            "Обновить конфиги"*)
                MODE=update; DO_PACKAGES=0
                return 0
                ;;
            "Dry-run"*)
                MODE=install; DRY_RUN=1; ASSUME_YES=1; DO_PACKAGES=1
                return 0
                ;;
            "Восстановить"*)
                MODE=uninstall
                return 0
                ;;
            "Сохранить"*)
                MODE=backup
                return 0
                ;;
            "Диагностика"*)
                MODE=doctor
                return 0
                ;;
            "Настройки"*)
                menu_settings
                ;;
            "Выход")
                exit 0
                ;;
        esac
    done
}

cleanup() {
    restore_tty
    if [[ -n "$SUDO_KEEPALIVE_PID" ]]; then
        kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
    fi
}
trap cleanup EXIT
trap 'cleanup; exit 130' INT TERM

# ---------------------------------------------------------------------------
#  Служебный вывод (попадает в лог, а не в терминал)
# ---------------------------------------------------------------------------
say()  { printf '\n%s==> %s%s\n' "$C_CYAN" "$*" "$C_RESET"; }
ok()   { printf '  %s✓%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn() { printf '  %s!%s %s\n' "$C_YELLOW" "$C_RESET" "$*"; }
err()  { printf '  %s✗%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; }
info() { printf '  %s·%s %s\n' "$C_DIM" "$C_RESET" "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

# ---------------------------------------------------------------------------
#  Логирование команд
# ---------------------------------------------------------------------------
run() {
    log_cmd "$*"
    if (( VERBOSE )); then
        printf '  $ %s\n' "$*"
    fi
    if (( DRY_RUN )); then
        printf '  [dry-run] %s\n' "$*"
        return 0
    fi
    "$@"
}


# ---------------------------------------------------------------------------
#  Окружение
# ---------------------------------------------------------------------------
arch_like() {
    [[ -r /etc/os-release ]] && grep -qiE '^ID=arch|^ID_LIKE=.*arch' /etc/os-release
}

# Профиль железа (ноутбук/десктоп, все GPU, панель, батарея, ASUS, PWM)
# подключается выше, до меню: см. блок «Профиль железа».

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
    local distro kernel session shell vendor aur asr_label
    distro="$(. /etc/os-release 2>/dev/null && printf '%s %s' "${NAME:-Linux}" "${VERSION_ID:-}")"
    kernel="$(uname -r)"
    session="${XDG_SESSION_TYPE:-tty}"
    shell="$(basename "${SHELL:-bash}")"
    vendor="$(gpu_vendor)"
    aur="$(aur_helper)"
    say "Система"
    printf '  %-12s %s\n' "Дистрибутив" "$distro"
    printf '  %-12s %s\n' "Ядро" "$kernel"
    printf '  %-12s %s\n' "Сессия" "$session"
    printf '  %-12s %s\n' "Оболочка" "$shell"
    printf '  %-12s %s\n' "Профиль" "$PROFILE${PROFILE_DIR:+ ($PROFILE_DIR)}"
    if have_hw hw_gpu_records; then
        printf '  %-12s %s\n' "Форм-фактор" "$(hw_form_factor)"
        printf '  %-12s %s\n' "Модель" "$(hw_model)"
        printf '  %-12s %s\n' "CPU" "$(hw_cpu_vendor)"
        printf '  %-12s ' "GPU"
        local first=1 gpu_vendor_name gpu_driver gpu_model gpu_pci
        while IFS='|' read -r gpu_vendor_name gpu_driver gpu_model gpu_pci; do
            [[ -n "$gpu_vendor_name" ]] || continue
            if (( first )); then first=0; else printf '\n  %-12s ' ""; fi
            printf '%s [%s/%s]' "$gpu_model" "$gpu_vendor_name" "$gpu_driver"
        done < <(hw_gpu_records 2>/dev/null)
        (( first )) && printf '%s (%s)' "$(gpu_name)" "$vendor"
        printf '\n'
        printf '  %-12s %s\n' "Гибридная" "$(hw_hybrid && echo да || echo нет)"
        printf '  %-12s %s\n' "Подсветка" "$(hw_backlight || echo нет)"
        printf '  %-12s %s\n' "Батареи" "$(hw_batteries | tr '\n' ' ' | sed 's/ *$//' || true)"
        if have_hw hw_is_asus && hw_is_asus; then
            printf '  %-12s %s\n' "ASUS" "да (asusctl/supergfxctl)"
        fi
    else
        printf '  %-12s %s (%s)\n' "GPU" "$(gpu_name)" "$vendor"
    fi
    printf '  %-12s %s\n' "Файловый мен." "$(fm_label "$FILE_MANAGER")"
    printf '  %-12s %s\n' "Редактор" "$(ed_label "$EDITOR_CHOICE")"
    if (( LYRICS_ASR )); then
        asr_label="вкл (модель ≈57 МБ)"
    else
        asr_label="выкл (писать «текста нет»)"
    fi
    printf '  %-12s %s\n' "Live-субтитры" "$asr_label"
    if (( WITH_AUTOLOGIN )); then
        printf '  %-12s %s\n' "Автологин" "SDDM + hyprlock"
    fi
    printf '  %-12s %s\n' "AUR" "${aur:-нет (yay/paru не найден)}"
    printf '  %-12s %s\n' "multilib" "$(multilib_enabled && echo да || echo нет)"
    printf '  %-12s %s\n' "Репозиторий" "$REPO_DIR"
}

preflight() {
    say "Проверка зависимостей установщика"

    if ! arch_like; then
        warn "Это не Arch Linux. Пакеты не ставятся, конфиги всё равно можно установить."
        DO_PACKAGES=0
    fi

    # Пароль спрашиваем один раз, пока виден прогресс-бар, и сразу стираем
    # строку. Дальше sudo продлевается в фоне, чтобы pacman не перебил TUI.
    if (( DO_PACKAGES )) && (( ! DRY_RUN )); then
        if (( EUID != 0 )) && [[ -z "$SUDO" ]]; then
            printf '\n%s✗%s sudo не найден, а без него нельзя установить пакеты.\n' \
                "$C_RED" "$C_RESET" >&3
            printf '  %s·%s Установите sudo или запустите: ./install.sh --no-packages\n' \
                "$C_DIM" "$C_RESET" >&3
            exit 1
        fi
        if (( EUID != 0 )); then
            local sudo_rc=0
            sudo_auth || sudo_rc=$?
            if (( sudo_rc == 2 )); then
                progress_pause
                printf '\n%s✗%s У пользователя %s нет прав sudo — полная установка невозможна.\n' \
                    "$C_RED" "$C_RESET" "$(id -un)" >&3
                printf '  %s·%s Для установки только конфигов запустите: ./install.sh --no-packages\n' \
                    "$C_DIM" "$C_RESET" >&3
                exit 1
            elif (( sudo_rc != 0 )); then
                # Пакеты без sudo поставить нельзя: не притворяемся, что
                # установка прошла, и не доходим до 100% и предложения ребута.
                progress_pause
                printf '\n%s✗%s Авторизация sudo не выполнена — установка пакетов невозможна.\n' \
                    "$C_RED" "$C_RESET" >&3
                printf '  %s·%s Проверьте пароль и запустите снова или используйте: ./install.sh --no-packages\n' \
                    "$C_DIM" "$C_RESET" >&3
                exit 1
            fi
        fi
    fi

    local missing=()
    for c in rsync jq python3 git tar; do
        have "$c" || missing+=("$c")
    done
    if (( ${#missing[@]} )); then
        warn "Не найдены: ${missing[*]}"
        if arch_like && (( DO_PACKAGES )) && [[ -n "$SUDO" || $EUID -eq 0 ]]; then
            if ui_confirm "Поставить недостающие пакеты (rsync jq python git tar)?" y; then
                run $SUDO pacman -S --needed --noconfirm rsync jq python git tar || \
                    warn "Не удалось поставить недостающие пакеты"
            fi
        else
            warn "Установите их вручную: sudo pacman -S rsync jq python git tar"
        fi
    else
        ok "rsync, jq, python3, git, tar"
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

    # В режиме «только конфиги» пакеты не ставились, поэтому sudo мог ещё
    # не спрашиваться. Запрашиваем пароль через общий TUI и стираем строку.
    if (( EUID != 0 )); then
        if [[ -z "$SUDO" ]]; then
            warn "sudo не найден — оболочку не меняю"
            return 0
        fi
        if ! sudo_auth; then
            warn "Не удалось получить sudo — смена оболочки пропущена"
            return 0
        fi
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

install_pkg_list() {
    local label="$1"
    shift
    local -a pkgs=("$@")
    mapfile -t pkgs < <(dedupe_words "${pkgs[@]}")
    (( ${#pkgs[@]} )) || return 0
    say "$label (${#pkgs[@]})"
    printf '  %s\n' "${pkgs[*]}"
    if (( ! ASSUME_YES )) && ! ui_confirm "Установить $label (${#pkgs[@]} пакетов)?" y; then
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

install_official() {
    local file="$1"
    [[ -f "$file" ]] || return 0
    mapfile -t pkgs < <(read_list "$file")
    (( ${#pkgs[@]} )) || return 0

    # Профиль может отфильтровать пакеты, которых нет/они не нужны на железе.
    if profile_hook profile_filter_packages; then
        mapfile -t pkgs < <(profile_filter_packages "${pkgs[@]}")
    fi

    install_pkg_list "Официальные пакеты: $(basename "$file")" "${pkgs[@]}"
}

dedupe_words() {
    # Убирает повторы, сохраняя порядок. Пустые строки игнорируются.
    local word
    local -A seen=()
    for word in "$@"; do
        [[ -n "$word" ]] || continue
        [[ -n "${seen[$word]:-}" ]] && continue
        seen[$word]=1
        printf '%s\n' "$word"
    done
}

install_vendor_packages() {
    if profile_hook profile_wants_vendor_packages && ! profile_wants_vendor_packages; then
        info "профиль $PROFILE: драйверы GPU/CPU не ставятся"
        return 0
    fi
    local cpu v vendor
    local -a vendors=() pkgs=()
    local -A vendor_seen=()

    if have_hw hw_gpu_vendors_all; then
        while IFS= read -r v; do
            [[ -n "$v" ]] || continue
            [[ -n "${vendor_seen[$v]:-}" ]] && continue
            vendor_seen[$v]=1
            vendors+=("$v")
        done < <(hw_gpu_vendors_all 2>/dev/null || true)
    else
        vendors=("$(gpu_vendor)")
    fi
    (( ${#vendors[@]} )) || vendors=(unknown)

    cpu="$(have_hw hw_cpu_vendor && hw_cpu_vendor || echo other)"
    case "$cpu" in
        amd)   pkgs+=(amd-ucode linux-firmware-amd) ;;
        intel) pkgs+=(intel-ucode thermald linux-firmware-intel) ;;
    esac
    pkgs+=(linux-firmware-other)

    for v in "${vendors[@]}"; do
        case "$v" in
            amd)
                pkgs+=(mesa mesa-utils vulkan-radeon xf86-video-amdgpu linux-firmware-amdgpu)
                # Старые карты на драйвере radeon требуют отдельную прошивку.
                if hw_gpu_records 2>/dev/null | grep -q '|radeon|'; then
                    pkgs+=(linux-firmware-radeon)
                fi
                ;;
            intel)
                pkgs+=(mesa mesa-utils vulkan-intel intel-media-driver libva-intel-driver linux-firmware-intel)
                ;;
            nvidia)
                pkgs+=(nvidia-utils linux-firmware-nvidia "$(hw_nvidia_package 2>/dev/null || echo nvidia-open-dkms)")
                ;;
        esac
    done

    # Гибридная графика: iGPU рисует рабочий стол, dGPU — по требованию.
    if have_hw hw_hybrid && hw_hybrid; then
        if printf '%s\n' "${vendors[@]}" | grep -qx nvidia; then
            pkgs+=(nvidia-prime switcheroo-control)
        fi
    fi

    # Прошивки Wi-Fi/Bluetooth по вендору адаптера.
    if have_hw hw_network_firmware_pkgs; then
        while IFS= read -r v; do
            [[ -n "$v" ]] && pkgs+=("$v")
        done < <(hw_network_firmware_pkgs 2>/dev/null || true)
    fi

    # 32-битные драйверы — только для Steam/Proton и только по вендору.
    if multilib_enabled; then
        for v in "${vendors[@]}"; do
            case "$v" in
                amd)   pkgs+=(lib32-mesa lib32-vulkan-radeon) ;;
                intel) pkgs+=(lib32-mesa lib32-vulkan-intel) ;;
                nvidia) pkgs+=(lib32-nvidia-utils) ;;
            esac
        done
    fi

    mapfile -t pkgs < <(dedupe_words "${pkgs[@]}")
    (( ${#pkgs[@]} )) || return 0
    say "Драйверы и прошивки: ${vendors[*]} (CPU: $cpu)"
    printf '  %s\n' "${pkgs[*]}"
    if (( DRY_RUN )); then
        printf '  [dry-run] %s pacman -S --needed --noconfirm %s\n' "$SUDO" "${pkgs[*]}"
        return 0
    fi
    $SUDO pacman -S --needed --noconfirm "${pkgs[@]}" || warn "Драйверы установились не полностью"
}

install_hw_packages() {
    say "Пакеты оборудования"
    install_official "$REPO_DIR/packages/rice-deps-hw.txt"
    if have pacman && pacman -Q tlp >/dev/null 2>&1; then
        warn "tlp установлен — power-profiles-daemon пропущен (конфликт)"
    else
        install_official "$REPO_DIR/packages/rice-deps-power.txt"
    fi

    local laptop=0 bluetooth=0
    if have_hw hw_is_laptop && hw_is_laptop; then
        laptop=1
    elif compgen -G "/sys/class/power_supply/BAT*" >/dev/null; then
        laptop=1
    fi
    if have_hw hw_has_bluetooth && hw_has_bluetooth; then
        bluetooth=1
    fi
    if (( laptop || bluetooth )); then
        install_official "$(profile_file packages/rice-deps-hw-laptop.txt)"
    fi

    # asusctl нужен именно ноутбукам ASUS; на десктопных платах ASUS он лишний.
    if have_hw hw_is_asus && hw_is_asus && have_hw hw_is_laptop && hw_is_laptop; then
        say "ASUS: $(hw_model)"
        install_official "$(profile_file packages/rice-deps-hw-asus.txt)"
        if have_hw hw_hybrid && hw_hybrid; then
            install_aur "$(profile_file packages/rice-deps-hw-asus-aur.txt)"
        fi
    fi
}

install_app_choices() {
    (( DO_PACKAGES )) || return 0
    local -a pkgs=()
    local fm_pkgs ed_pkgs
    fm_pkgs="$(fm_packages "$FILE_MANAGER")"
    ed_pkgs="$(ed_packages "$EDITOR_CHOICE")"
    # shellcheck disable=SC2206
    [[ -n "$fm_pkgs" ]] && pkgs+=($fm_pkgs)
    # shellcheck disable=SC2206
    [[ -n "$ed_pkgs" ]] && pkgs+=($ed_pkgs)
    mapfile -t pkgs < <(dedupe_words "${pkgs[@]}")
    (( ${#pkgs[@]} )) || { info "файловый менеджер и редактор: не выбраны"; return 0; }

    say "Файловый менеджер: $(fm_label "$FILE_MANAGER")"
    say "Редактор: $(ed_label "$EDITOR_CHOICE")"
    printf '  %s\n' "${pkgs[*]}"
    if (( DRY_RUN )); then
        printf '  [dry-run] %s pacman -S --needed --noconfirm %s\n' "$SUDO" "${pkgs[*]}"
        return 0
    fi
    $SUDO pacman -S --needed --noconfirm "${pkgs[@]}" || \
        warn "не все приложения установились — проверьте лог"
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
        if (( INTERACTIVE )) && ui_confirm "Поставить yay и AUR-пакеты (${#pkgs[@]})?" y; then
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
    if (( ! ASSUME_YES )) && ! ui_confirm "Установить AUR-пакеты (${#pkgs[@]}) через $helper?" y; then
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
    install_hw_packages
    if profile_hook profile_packages; then
        local -a profile_pkgs=()
        mapfile -t profile_pkgs < <(profile_packages)
        install_pkg_list "Пакеты профиля $PROFILE" "${profile_pkgs[@]}"
    fi
    if multilib_enabled; then
        info "multilib включён — 32-битные драйверы добавятся по вендору GPU"
    else
        warn "multilib не включён — 32-битные драйверы пропущены"
    fi
    install_vendor_packages
    install_app_choices
    install_aur "$REPO_DIR/packages/rice-deps-aur.txt"
    if (( WITH_RGB )); then
        say "Подсветка (OpenRGB)"
        if (( DRY_RUN )); then
            printf '  [dry-run] %s pacman -S --needed --noconfirm openrgb i2c-tools\n' "$SUDO"
        else
            $SUDO pacman -S --needed --noconfirm openrgb i2c-tools || warn "OpenRGB не установился"
        fi
    fi
    if (( WITH_PLYMOUTH )); then
        say "Plymouth (чёрный экран загрузки)"
        if (( DRY_RUN )); then
            printf '  [dry-run] %s pacman -S --needed --noconfirm plymouth\n' "$SUDO"
        else
            $SUDO pacman -S --needed --noconfirm plymouth || warn "Plymouth не установился"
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
    for d in hypr waybar quickshell foot kitty rofi dunst wlogout fastfetch cava yazi nvim \
             gtk-3.0 gtk-4.0 nwg-look hypr-session-restore autostart omegonel OpenRGB devicetheming systemd; do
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
            if ! run rsync -a --delete \
                --exclude '__pycache__/' --exclude '*.pyc' --exclude '*.bak*' \
                "$src/" "$dst/"; then
                warn "rsync не смог скопировать $rel"
                return 1
            fi
        else
            if ! run rsync -a \
                --exclude '__pycache__/' --exclude '*.pyc' --exclude '*.bak*' \
                "$src/" "$dst/"; then
                warn "rsync не смог скопировать $rel"
                return 1
            fi
        fi
    else
        if ! run cp -a "$src/." "$dst/"; then
            warn "cp не смог скопировать $rel"
            return 1
        fi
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
    if ! run cp -a "$src" "$dst"; then
        warn "cp не смог скопировать $rel"
        return 1
    fi
    ok "$rel"
}

# Оверлей профиля: кладётся поверх ядра, файл профиля побеждает.
# Ядро уже скопировано, поэтому здесь нет --delete.
copy_profile_overlay() {
    local p="$PROFILE_DIR" rc=0 f name
    [[ -d "$p" ]] || return 0
    if [[ -d "$p/config" ]]; then
        say "Оверлей профиля $PROFILE → $CONFIG_HOME"
        if have rsync; then
            run rsync -a --exclude '__pycache__/' --exclude '*.pyc' --exclude '*.bak*' \
                "$p/config/" "$CONFIG_HOME/" || rc=1
        else
            run cp -a "$p/config/." "$CONFIG_HOME/" || rc=1
        fi
        ok "config ($PROFILE)"
    fi
    if [[ -d "$p/local/bin" ]]; then
        for f in "$p/local/bin"/*; do
            [[ -f "$f" ]] || continue
            name="$(basename "$f")"
            backup_path "$LOCAL_BIN/$name"
            run cp -a "$f" "$LOCAL_BIN/$name" || rc=1
            (( DRY_RUN )) || chmod +x "$LOCAL_BIN/$name" || rc=1
        done
        ok "local/bin ($PROFILE)"
    fi
    if [[ -d "$p/local/share" ]]; then
        run mkdir -p "$DATA_HOME" || rc=1
        if have rsync; then
            run rsync -a "$p/local/share/" "$DATA_HOME/" || rc=1
        else
            run cp -a "$p/local/share/." "$DATA_HOME/" || rc=1
        fi
        ok "local/share ($PROFILE)"
    fi
    return "$rc"
}

copy_configs() {
    say "Конфиги → $CONFIG_HOME"
    local rc=0
    run mkdir -p "$CONFIG_HOME" "$LOCAL_BIN" "$STATE_HOME" || rc=1
    for d in hypr waybar quickshell foot kitty rofi dunst wlogout fastfetch cava \
             gtk-3.0 gtk-4.0 nwg-look hypr-session-restore autostart; do
        copy_dir "$d" || rc=1
    done
    # Конфиги rice для Yazi и Neovim — только если выбраны эти приложения.
    if [[ "$FILE_MANAGER" == yazi ]]; then
        copy_dir "yazi" || rc=1
    else
        info "конфиг yazi пропущен (выбран $(fm_label "$FILE_MANAGER"))"
    fi
    if [[ "$EDITOR_CHOICE" == nvim ]]; then
        copy_dir "nvim" || rc=1
    else
        info "конфиг nvim пропущен (выбран $(ed_label "$EDITOR_CHOICE"))"
    fi
    for f in starship.toml mimeapps.list; do
        copy_file "$f" || rc=1
    done
    # Только свои user-юниты: --clean не должен удалять чужие файлы в
    # ~/.config/systemd/user.
    copy_file "systemd/user/omegonel-openrgb.service" || rc=1
    # Drop-in к юниту сессии: OOM-killer внутри сессии не должен её убивать.
    copy_file "systemd/user/wayland-wm@.service.d/oom.conf" || rc=1

    # secret example
    if [[ -f "$REPO_DIR/config/omegonel/secrets.env.example" ]]; then
        run mkdir -p "$SECRETS_DIR" || rc=1
        run cp -a "$REPO_DIR/config/omegonel/secrets.env.example" "$SECRETS_DIR/secrets.env.example" || rc=1
        ok "omegonel/secrets.env.example"
    fi

    # Настройки выключения: пользовательский файл не перезаписываем.
    if [[ -f "$REPO_DIR/config/omegonel/shutdown.conf" ]]; then
        if [[ ! -f "$SECRETS_DIR/shutdown.conf" ]]; then
            copy_file "omegonel/shutdown.conf" || rc=1
        else
            info "сохранён существующий omegonel/shutdown.conf"
        fi
    fi

    # ~/.zshrc
    if [[ -f "$REPO_DIR/home/.zshrc" ]]; then
        backup_path "$HOME/.zshrc"
        run cp -a "$REPO_DIR/home/.zshrc" "$HOME/.zshrc" || rc=1
        ok ".zshrc"
    fi

    # RGB/OpenRGB — только по запросу: профили привязаны к конкретному железу
    if (( WITH_RGB )); then
        copy_dir "OpenRGB" || rc=1
        copy_dir "devicetheming" || rc=1
        warn "OpenRGB/калибровка скопированы как шаблон старого железа."
        warn "Проверьте зоны и при необходимости перекалибруйте: devicetheming zones && devicetheming calibrate"
    else
        info "OpenRGB и калибровка пропущены (--with-rgb, если нужно)"
    fi

    # custom commands
    say "Кастомные команды → $LOCAL_BIN"
    run mkdir -p "$LOCAL_BIN" || rc=1
    local f name
    for f in "$REPO_DIR"/local/bin/*; do
        [[ -f "$f" ]] || continue
        name="$(basename "$f")"
        backup_path "$LOCAL_BIN/$name"
        run cp -a "$f" "$LOCAL_BIN/$name" || rc=1
        (( DRY_RUN )) || chmod +x "$LOCAL_BIN/$name" || rc=1
    done
    ok "$(find "$REPO_DIR/local/bin" -maxdepth 1 -type f | wc -l) команд"

    # helper scripts that omegonel calls from the repo
    (( DRY_RUN )) || chmod +x "$REPO_DIR/scripts/"*.sh 2>/dev/null || true

    # Профиль: оверлей поверх ядра (телефонные юниты, hypridle и т.п.).
    copy_profile_overlay || rc=1
    return "$rc"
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

lua_escape() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    printf '%s' "$s"
}

desktop_exists() {
    local desktop="$1" dir
    [[ -n "$desktop" ]] || return 1
    for dir in /usr/share/applications "$HOME/.local/share/applications" \
               /var/lib/flatpak/exports/share/applications; do
        [[ -f "$dir/$desktop" ]] && return 0
    done
    return 1
}

apply_mime_defaults() {
    have xdg-mime || return 0
    local desktop
    desktop="$(fm_desktop "$FILE_MANAGER")"
    if desktop_exists "$desktop"; then
        xdg-mime default "$desktop" inode/directory >/dev/null 2>&1 || true
    fi
    desktop="$(ed_desktop "$EDITOR_CHOICE")"
    if desktop_exists "$desktop"; then
        xdg-mime default "$desktop" text/plain >/dev/null 2>&1 || true
        xdg-mime default "$desktop" application/x-zerosize >/dev/null 2>&1 || true
    fi
}

# Записывает выбор в:
#   ~/.config/omegonel/choices.env     — для zsh и `omegonel edit`
#   ~/.config/hypr/choices.lua         — команды Super+E / Super+Shift+E
#   ~/.config/mimeapps.list            — файловый менеджер/редактор по умолчанию
write_app_choices() {
    say "Файловый менеджер и редактор"
    local fm_cmd ed_cmd ed_env
    fm_cmd="$(fm_command "$FILE_MANAGER")"
    ed_cmd="$(ed_command "$EDITOR_CHOICE")"
    ed_env="$(ed_env_command "$EDITOR_CHOICE")"

    if (( DRY_RUN )); then
        info "[dry-run] FILE_MANAGER=$FILE_MANAGER EDITOR=$EDITOR_CHOICE LYRICS_ASR=$LYRICS_ASR"
        return 0
    fi

    mkdir -p "$SECRETS_DIR" "$CONFIG_HOME/hypr" || return 1
    cat >"$SECRETS_DIR/choices.env" <<EOF
# Выбор установщика omegonel. Файл перезаписывается при установке.
OMEGONEL_FILE_MANAGER=$FILE_MANAGER
OMEGONEL_EDITOR=$EDITOR_CHOICE
OMEGONEL_EDITOR_CMD=$ed_env
OMEGONEL_LYRICS_ASR=$LYRICS_ASR
EOF
    chmod 644 "$SECRETS_DIR/choices.env"

    cat >"$CONFIG_HOME/hypr/choices.lua" <<EOF
-- Сгенерировано install.sh. Меняется в настройках установщика.
return {
	file_manager = "$(lua_escape "$fm_cmd")",
	editor = "$(lua_escape "$ed_cmd")",
	file_manager_name = "$(lua_escape "$(fm_label "$FILE_MANAGER")")",
	editor_name = "$(lua_escape "$(ed_label "$EDITOR_CHOICE")")",
}
EOF

    apply_mime_defaults
    ok "файловый менеджер: $(fm_label "$FILE_MANAGER")"
    ok "редактор: $(ed_label "$EDITOR_CHOICE")"
    if (( LYRICS_ASR )); then
        ok "live-субтитры: включены (модель ≈57 МБ)"
    else
        ok "live-субтитры: выключены (без текста — «текста нет»)"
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

configure_hardware() {
    if (( NO_HW )); then
        info "системная адаптация пропущена (--no-hw)"
        return 0
    fi
    local script="$REPO_DIR/scripts/hw-setup.sh"
    [[ -x "$script" ]] || return 0
    say "Адаптация под железо (udev, группы, сервисы)"
    local user="${SUDO_USER:-$(id -un)}"
    if (( DRY_RUN )); then
        info "[dry-run] $SUDO bash $script --user $user"
        return 0
    fi
    if (( EUID != 0 )); then
        if [[ -z "$SUDO" ]]; then
            warn "sudo не найден — системная адаптация пропущена"
            return 0
        fi
        if ! sudo_auth; then
            warn "нет sudo — системная адаптация пропущена (omegonel hardware --apply)"
            return 0
        fi
    fi
    if run $SUDO bash "$script" --user "$user"; then
        ok "udev, права и сервисы оборудования настроены"
        info "новые группы (video/input/i2c) применятся после перелогина"
    else
        warn "часть настроек железа не применилась — см. лог"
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

run_lyrics_asr() {
    local setup="$CONFIG_HOME/quickshell/desktop/musiclyrics/setup_asr.sh"
    [[ -f "$setup" ]] || return 0
    say "Live-субтитры"
    if (( ! LYRICS_ASR )); then
        info "выключены: без текста плашка напишет «текста для этой песни нет»"
        return 0
    fi
    (( DRY_RUN )) && { info "[dry-run] setup_asr.sh"; return 0; }
    if bash "$setup" --quiet; then
        ok "модель live-распознавания готова"
    else
        warn "live-субтитры недоступны: нет whisper-cli или модели (не критично)"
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
        # XDPH читает ~/.config/hypr/xdph.conf только при старте. Перезапуск
        # нужен, чтобы новый custom_picker_binary заработал без перелогина.
        if have systemctl && systemctl --user restart xdg-desktop-portal-hyprland.service >/dev/null 2>&1; then
            ok "xdg-desktop-portal-hyprland перезапущен"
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
#  Кинематографичное выключение: root helper, sudoers, тихий загрузчик
# ---------------------------------------------------------------------------
target_user() {
    if [[ -n "${SUDO_USER:-}" ]]; then
        printf '%s\n' "$SUDO_USER"
    elif (( EUID == 0 )); then
        stat -c %U "$REPO_DIR" 2>/dev/null || printf 'root\n'
    else
        id -un
    fi
}

quiet_cmdline_applied() {
    local line=""
    if [[ -r /etc/kernel/cmdline ]]; then
        line="$(cat /etc/kernel/cmdline 2>/dev/null || true)"
    elif [[ -r /etc/default/grub ]]; then
        line="$(sed -nE 's/^GRUB_CMDLINE_LINUX_DEFAULT="(.*)"$/\1/p' /etc/default/grub 2>/dev/null | tail -n1)"
    else
        return 1
    fi
    local p
    for p in quiet loglevel=0 systemd.show_status=false rd.udev.log_level=0 vt.global_cursor_default=0; do
        [[ " $line " == *" $p "* ]] || return 1
    done
    return 0
}

detect_existing_shutdown() {
    (( WITH_SHUTDOWN )) && return 0
    if [[ -e /usr/local/lib/omegonel/omegonel-fanctl || \
          -e /etc/systemd/system/omegonel-fan-restore.service ]]; then
        REFRESH_SHUTDOWN=1
    fi
}

install_shutdown_root() {
    if (( ! WITH_SHUTDOWN && ! REFRESH_SHUTDOWN )); then
        info "кинематографичное выключение пропущено (--with-shutdown)"
        return 0
    fi

    say "Кинематографичное выключение"
    local helper="$REPO_DIR/system/omegonel/omegonel-fanctl"
    local unit="$REPO_DIR/system/omegonel/omegonel-fan-restore.service"
    local sudoers_src="$REPO_DIR/system/omegonel/omegonel-shutdown.sudoers"
    local quiet="$REPO_DIR/scripts/quiet-shutdown.sh"
    local target="/usr/local/lib/omegonel/omegonel-fanctl"
    local unit_target="/etc/systemd/system/omegonel-fan-restore.service"
    local sudoers_target="/etc/sudoers.d/omegonel-shutdown"
    local user
    user="$(target_user)"

    if [[ ! -f "$helper" || ! -f "$unit" || ! -f "$sudoers_src" ]]; then
        warn "файлы выключения не найдены в репозитории"
        return 1
    fi

    local quiet_args=(--apply)
    if (( WITH_PLYMOUTH )); then
        if (( DRY_RUN )) || have plymouth-set-default-theme; then
            quiet_args+=(--with-plymouth)
        else
            warn "plymouth не установлен — тема пропущена, параметры тишины применятся"
        fi
    fi

    if (( DRY_RUN )); then
        printf '  [dry-run] install -Dm755 %s %s\n' "$helper" "$target"
        printf '  [dry-run] install -Dm644 %s %s\n' "$unit" "$unit_target"
        printf '  [dry-run] systemctl daemon-reload && systemctl enable --now omegonel-fan-restore.service\n'
        printf '  [dry-run] sed @USER@ → %s > %s && visudo -cf && install -m440\n' \
            "$user" "$sudoers_target"
        if (( ! REFRESH_SHUTDOWN )) && [[ -f "$quiet" ]]; then
            printf '  [dry-run] bash %s %s\n' "$quiet" "${quiet_args[*]}"
        fi
        return 0
    fi

    if ! sudo_auth; then
        warn "без sudo root-часть выключения пропущена"
        warn "позже: ./install.sh --update --with-shutdown (установщик сам попросит sudo)"
        return 0
    fi

    if ! run $SUDO install -Dm755 "$helper" "$target"; then
        warn "не удалось установить $target"
        return 1
    fi
    ok "helper: $target"

    if run $SUDO install -Dm644 "$unit" "$unit_target" && \
       run $SUDO systemctl daemon-reload && \
       run $SUDO systemctl enable --now omegonel-fan-restore.service; then
        ok "systemd: omegonel-fan-restore.service"
    else
        warn "systemd-юнит восстановления вентиляторов не включён"
    fi

    # sudoers ставим только после проверки синтаксиса: ошибка здесь может
    # сломать sudo целиком.
    local tmp
    tmp="$(mktemp /tmp/omegonel-sudoers.XXXXXX)"
    sed "s/@USER@/$user/g" "$sudoers_src" >"$tmp"
    if ! have visudo; then
        warn "visudo не найден — sudoers не установлен"
    elif $SUDO visudo -cf "$tmp" >>"$LOG_FILE" 2>&1; then
        if run $SUDO install -Dm440 "$tmp" "$sudoers_target"; then
            ok "sudoers: $sudoers_target ($user)"
        else
            warn "не удалось установить $sudoers_target"
        fi
    else
        warn "visudo отклонил $sudoers_src — правило не установлено"
    fi
    rm -f "$tmp"

    # Тихая командная строка ядра (без текста systemd/ядра на экране).
    if (( REFRESH_SHUTDOWN )); then
        info "тихий загрузчик не менялся (обновление helper)"
    elif [[ "${OMEGONEL_SKIP_QUIET:-0}" == "1" ]]; then
        info "тихий загрузчик пропущен (OMEGONEL_SKIP_QUIET=1)"
    elif (( ! WITH_PLYMOUTH )) && quiet_cmdline_applied; then
        ok "тихий загрузчик уже настроен"
    elif [[ -f "$quiet" && ( -f /etc/kernel/cmdline || -f /etc/default/grub ) ]]; then
        if run $SUDO bash "$quiet" "${quiet_args[@]}"; then
            ok "тихий загрузчик: параметры применены (нужна перезагрузка)"
        else
            warn "не удалось обновить командную строку ядра"
        fi
    else
        warn "загрузчик не распознан — тихий boot пропущен"
        warn "вручную: sudo bash $quiet --apply"
    fi

    return 0
}

install_sddm_autologin() {
    if (( ! WITH_AUTOLOGIN )); then
        info "автологин SDDM пропущен (--with-autologin, если нужно)"
        return 0
    fi

    say "Автологин SDDM"
    if ! have sddm; then
        warn "SDDM не установлен — автологин пропущен"
        return 0
    fi

    local user session="" dir
    user="$(target_user)"
    # uwsm-сессия предпочтительнее: systemd сам поднимает окружение.
    if have uwsm; then
        for dir in /usr/share/wayland-sessions /usr/local/share/wayland-sessions; do
            if [[ -f "$dir/hyprland-uwsm.desktop" ]]; then
                session="hyprland-uwsm.desktop"
                break
            fi
        done
    fi
    if [[ -z "$session" ]]; then
        for dir in /usr/share/wayland-sessions /usr/local/share/wayland-sessions; do
            if [[ -f "$dir/hyprland.desktop" ]]; then
                session="hyprland.desktop"
                break
            fi
        done
    fi
    if [[ -z "$session" ]]; then
        warn "сессия Hyprland не найдена — автологин пропущен"
        return 0
    fi

    # Имя файла важно: hyprland.lua включает hyprlock только при его наличии.
    local target="/etc/sddm.conf.d/10-autologin.conf"
    if (( DRY_RUN )); then
        printf '  [dry-run] %s: User=%s, Session=%s, Relogin=false\n' \
            "$target" "$user" "$session"
        return 0
    fi

    local tmp
    tmp="$(mktemp /tmp/omegonel-autologin.XXXXXX)"
    {
        echo "[Autologin]"
        echo "User=$user"
        echo "Session=$session"
        echo "Relogin=false"
    } >"$tmp"
    chmod 644 "$tmp"

    if ! sudo_auth; then
        warn "без sudo автологин не включён"
        warn "позже: ./install.sh --update --with-autologin"
        rm -f "$tmp"
        return 0
    fi
    if run $SUDO install -Dm644 "$tmp" "$target"; then
        ok "автологин: $user → $session (применится после перезагрузки)"
        info "вход без пароля; сессию сразу блокирует hyprlock"
    else
        warn "не удалось установить $target"
    fi
    rm -f "$tmp"
    return 0
}

install_openrgb_service() {
    if (( ! WITH_RGB )); then
        return 0
    fi
    local unit="$CONFIG_HOME/systemd/user/omegonel-openrgb.service"
    local src="$REPO_DIR/config/systemd/user/omegonel-openrgb.service"
    if [[ ! -f "$unit" && ! -f "$src" ]]; then
        info "user-юнит OpenRGB не найден"
        return 0
    fi
    if ! have openrgb; then
        warn "openrgb не установлен — сервис подсветки пропущен"
        return 0
    fi
    if (( DRY_RUN )); then
        printf '  [dry-run] systemctl --user daemon-reload && systemctl --user enable --now omegonel-openrgb.service\n'
        return 0
    fi
    if ! have systemctl; then
        warn "systemctl не найден — сервис OpenRGB пропущен"
        return 0
    fi
    if systemctl --user daemon-reload >>"$LOG_FILE" 2>&1 && \
       systemctl --user enable --now omegonel-openrgb.service >>"$LOG_FILE" 2>&1; then
        ok "OpenRGB SDK-сервер: omegonel-openrgb.service"
    else
        warn "user-сервис OpenRGB не запустился (включится при следующем входе)"
        systemctl --user enable omegonel-openrgb.service >>"$LOG_FILE" 2>&1 || true
    fi
    return 0
}

remove_openrgb_service() {
    local unit="$CONFIG_HOME/systemd/user/omegonel-openrgb.service"
    [[ -e "$unit" ]] || return 0
    if (( DRY_RUN )); then
        printf '  [dry-run] systemctl --user disable --now omegonel-openrgb.service && rm -f %s\n' "$unit"
        return 0
    fi
    systemctl --user disable --now omegonel-openrgb.service >>"$LOG_FILE" 2>&1 || true
    rm -f "$unit"
    systemctl --user daemon-reload >>"$LOG_FILE" 2>&1 || true
    ok "OpenRGB SDK-сервер удалён"
    return 0
}

remove_shutdown_root() {
    local target="/usr/local/lib/omegonel/omegonel-fanctl"
    local unit_target="/etc/systemd/system/omegonel-fan-restore.service"
    local sudoers_target="/etc/sudoers.d/omegonel-shutdown"
    # /etc/sudoers.d недоступен на чтение обычному пользователю, поэтому
    # ориентируемся на helper и юнит; sudoers удаляется вместе с ними.
    [[ -e "$target" || -e "$unit_target" ]] || return 0

    if (( DRY_RUN )); then
        printf '  [dry-run] systemctl disable --now omegonel-fan-restore.service\n'
        printf '  [dry-run] rm -f %s %s %s\n' "$target" "$unit_target" "$sudoers_target"
        return 0
    fi
    if ! sudo_auth; then
        warn "root-часть выключения не удалена (нет sudo)"
        return 0
    fi
    run $SUDO systemctl disable --now omegonel-fan-restore.service >>"$LOG_FILE" 2>&1 || true
    run $SUDO rm -f "$target" "$unit_target" "$sudoers_target" || true
    run $SUDO systemctl daemon-reload >>"$LOG_FILE" 2>&1 || true
    ok "root-часть выключения удалена"
    return 0
}

remove_sddm_autologin() {
    local target="/etc/sddm.conf.d/10-autologin.conf"
    [[ -e "$target" ]] || return 0

    if (( DRY_RUN )); then
        printf '  [dry-run] rm -f %s\n' "$target"
        return 0
    fi
    if ! sudo_auth; then
        warn "автологин SDDM не удалён (нет sudo)"
        return 0
    fi
    run $SUDO rm -f "$target" || true
    ok "автологин SDDM удалён"
}

# ---------------------------------------------------------------------------
#  Установка / обновление
# ---------------------------------------------------------------------------
show_completion() {
    local verb="${1:-установлен}"
    if (( DRY_RUN )); then
        printf '\n%sDry-run завершён — ничего не изменено.%s\n' "$C_GREEN" "$C_RESET" >&3
        printf '  Полный план: %s\n' "$LOG_FILE" >&3
        return 0
    fi
    printf '\n%s%s✓ omegonel %s.%s\n' "$C_GREEN" "$C_BOLD" "$verb" "$C_RESET" >&3
    printf '  Лог:     %s\n' "$LOG_FILE" >&3
    printf '  Бэкап:   %s\n' "$BACKUP_DIR" >&3
    printf '  Секреты: %s\n' "$SECRETS_FILE" >&3
    printf '  Файлы:   %s · редактор: %s\n' \
        "$(fm_label "$FILE_MANAGER")" "$(ed_label "$EDITOR_CHOICE")" >&3
    if (( WITH_SHUTDOWN || REFRESH_SHUTDOWN )); then
        printf '  Выключение: omegonel shutdown (перезагрузка: omegonel shutdown --reboot)\n' >&3
    fi
    if (( WITH_RUNECAST )); then
        printf '  RuneCast: %s (Win+D, автозапуск)\n' "$DATA_HOME/runecast" >&3
    fi
    if (( WITH_RUNECAST_FIREFOX )); then
        printf '  RuneCast Firefox: новая вкладка и новые окна\n' >&3
    fi
    printf '  Дальше:  omegonel doctor · omegonel keys\n' >&3
}

ask_reboot() {
    (( DRY_RUN )) && return 0
    (( INTERACTIVE )) || return 0
    # --yes означает «без вопросов», но не «перезагрузись сам».
    (( ASSUME_YES )) && return 0
    local answer
    printf '\n%sПерезагрузить сейчас?%s [Y/n] ' "$C_YELLOW" "$C_RESET" >&3
    IFS= read -r answer </dev/tty || answer=""
    # Стираем вопрос и ответ — в терминале остаётся только результат.
    printf '\033[1A\r\033[2K' >&3
    case "$answer" in
        ""|[YyДд]*) ;;
        *)
            printf '%sПерезагрузка отменена.%s\n' "$C_DIM" "$C_RESET" >&3
            return 0
            ;;
    esac

    printf '%sПерезагрузка…%s\n' "$C_YELLOW" "$C_RESET" >&3
    if (( EUID != 0 )) && [[ -n "$SUDO" ]] && ! sudo_auth; then
        printf '%sНе удалось получить sudo. Перезагрузитесь вручную.%s\n' \
            "$C_RED" "$C_RESET" >&3
        return 0
    fi
    if (( EUID == 0 )); then
        if ! systemctl reboot; then
            printf '%sНе удалось перезагрузиться. Выполните: systemctl reboot%s\n' \
                "$C_RED" "$C_RESET" >&3
        fi
    elif [[ -n "$SUDO" ]]; then
        if ! $SUDO systemctl reboot; then
            printf '%sНе удалось перезагрузиться. Выполните: sudo systemctl reboot%s\n' \
                "$C_RED" "$C_RESET" >&3
        fi
    else
        if ! systemctl reboot; then
            printf '%sНе удалось перезагрузиться. Выполните: systemctl reboot%s\n' \
                "$C_RED" "$C_RESET" >&3
        fi
    fi
}

ask_runecast_firefox() {
    (( WITH_RUNECAST_FIREFOX )) && return 0
    # Unattended installs only get the Firefox bridge when the explicit flag is
    # passed: it changes the user's browser profile and launcher.
    (( ASSUME_YES )) && return 0
    (( INTERACTIVE )) || return 0
    if ui_confirm "Установить RuneCast для Firefox — поле рун на новой вкладке и в новых окнах?" y; then
        WITH_RUNECAST_FIREFOX=1
    fi
}

maybe_choose_runecast() {
    if (( WITH_RUNECAST )); then
        ask_runecast_firefox
        return 0
    fi
    # In unattended mode (--yes) do not add this optional component unless the
    # caller explicitly asked for it with --with-runecast.
    (( ASSUME_YES )) && return 0
    (( INTERACTIVE )) || return 0
    local default=n
    [[ -x "$DATA_HOME/runecast/run.sh" ]] && default=y
    if ui_confirm "Включить RuneCast — сетка рун по Win+D (PySide6 + автозапуск)?" "$default"; then
        WITH_RUNECAST=1
        ask_runecast_firefox
    fi
}

install_runecast() {
    local src="$REPO_DIR/runecast" dest="$DATA_HOME/runecast"
    if (( DRY_RUN )); then
        printf '  RuneCast: %s → %s (venv, меню, автозапуск, Win+D)\n' "$src" "$dest"
        if (( WITH_RUNECAST_FIREFOX )); then
            printf '  RuneCast Firefox: %s/firefox/install.sh\n' "$dest"
        fi
        return 0
    fi
    if [[ ! -d "$src" ]]; then
        warn "RuneCast: каталог $src не найден"
        return 0
    fi
    mkdir -p "$dest"
    if ! rsync -a --delete \
        --exclude '.venv/' --exclude '__pycache__/' --exclude '.ruff_cache/' \
        "$src/" "$dest/"; then
        warn "RuneCast: не удалось скопировать файлы"
        return 0
    fi
    chmod +x "$dest/install.sh" "$dest/run.sh" "$dest/uninstall.sh" \
        "$dest/tools/autostart_linux.py" 2>/dev/null || true
    if ! "$dest/install.sh" --yes --no-run; then
        warn "RuneCast: не удалось установить зависимости (см. лог)"
        return 0
    fi
    ok "RuneCast установлен в $dest, автозапуск и Win+D включены"

    if (( WITH_RUNECAST_FIREFOX )); then
        if [[ -x "$dest/firefox/install.sh" ]]; then
            if ( cd "$dest/firefox" && ./install.sh >>"$LOG_FILE" 2>&1 ); then
                ok "RuneCast для Firefox установлен (новая вкладка и новые окна)"
            else
                warn "RuneCast для Firefox: установка не удалась (см. $LOG_FILE)"
            fi
        else
            warn "RuneCast для Firefox: не найден $dest/firefox/install.sh"
        fi
    fi
}

# Донастройка профиля после конфигов: profiles/<имя>/profile.sh объявляет
# profile_post_install (root-часть телефона, раскладки OSK и т.п.).
install_profile_post() {
    profile_hook profile_post_install || return 0
    say "Профиль $PROFILE: донастройка"
    profile_post_install
}

do_install() {
    load_app_choices
    if (( MENU_MODE && ! APPS_CHOICES_SET )); then
        choose_apps
    fi
    maybe_choose_runecast
    local total=2 planned_packages=0
    detect_existing_shutdown
    if (( DO_PACKAGES )); then
        total=$((total + 40))
        planned_packages=1
    fi
    total=$((total + 4 + 4 + 6 + 2 + 22 + 4 + 4 + 6 + 3 + 3 + 2 + 2 + 2 + 2))
    (( WITH_SHUTDOWN || REFRESH_SHUTDOWN )) && total=$((total + 30))
    (( WITH_RGB )) && total=$((total + 2))
    (( WITH_AUTOLOGIN )) && total=$((total + 2))
    (( WITH_RUNECAST )) && total=$((total + 20))
    (( PROFILE_WEIGHT )) && total=$((total + PROFILE_WEIGHT))

    progress_init "$total"
    progress_step "Сводка системы" 2 show_summary
    progress_step "Проверка зависимостей" 4 preflight

    if (( planned_packages && ! DO_PACKAGES )); then
        # preflight мог отключить пакеты (не Arch / нет sudo).
        PROGRESS_TOTAL=$((PROGRESS_TOTAL - 40))
        log_line "Шаг пакетов исключён из прогресса"
    fi
    if (( DO_PACKAGES )); then
        progress_step "Пакеты и драйверы" 40 install_packages
    else
        log_line "Установка пакетов отключена"
    fi

    progress_step "Адаптация под железо" 4 configure_hardware
    progress_step "Резервная копия" 6 make_backup
    progress_step "Секреты" 2 write_secrets
    progress_step "Конфиги" 22 copy_configs
    progress_step "Файловый менеджер и редактор" 2 write_app_choices
    progress_step "Оболочка входа" 4 set_default_shell
    progress_step "Обои" 4 install_wallpapers
    progress_step "Подстановка путей" 6 substitute_paths
    progress_step "Мониторы" 3 generate_monitors
    progress_step "Тема" 3 run_theme
    progress_step "Live-субтитры" 2 run_lyrics_asr
    progress_step "Команды" 2 install_command_stub
    if (( PROFILE_WEIGHT )); then
        progress_step "Профиль $PROFILE" "$PROFILE_WEIGHT" install_profile_post
    fi
    if (( WITH_SHUTDOWN || REFRESH_SHUTDOWN )); then
        progress_step "Выключение (root)" 30 install_shutdown_root
    fi
    if (( WITH_AUTOLOGIN )); then
        progress_step "Автологин SDDM" 2 install_sddm_autologin
    fi
    if (( WITH_RGB )); then
        progress_step "OpenRGB-сервис" 2 install_openrgb_service
    fi
    if (( WITH_RUNECAST )); then
        progress_step "RuneCast" 20 install_runecast
    fi
    progress_step "Перезагрузка конфигов" 2 reload_session

    progress_finish
    ask_reboot
    show_completion "установлен"
}

do_update() {
    load_app_choices
    maybe_choose_runecast
    local total=$((3 + 5 + 8 + 2 + 4 + 35 + 2 + 5 + 6 + 12 + 6 + 10 + 3 + 5 + 2))
    detect_existing_shutdown
    (( WITH_SHUTDOWN || REFRESH_SHUTDOWN )) && total=$((total + 30))
    (( WITH_RGB )) && total=$((total + 2))
    (( WITH_AUTOLOGIN )) && total=$((total + 2))
    (( WITH_RUNECAST )) && total=$((total + 20))
    (( PROFILE_WEIGHT )) && total=$((total + PROFILE_WEIGHT))
    progress_init "$total"
    progress_step "Сводка системы" 3 show_summary
    progress_step "Проверка зависимостей" 5 preflight
    progress_step "Резервная копия" 8 make_backup
    progress_step "Адаптация под железо" 4 configure_hardware
    progress_step "Секреты" 2 write_secrets
    progress_step "Конфиги" 35 copy_configs
    progress_step "Файловый менеджер и редактор" 2 write_app_choices
    progress_step "Оболочка входа" 5 set_default_shell
    progress_step "Обои" 6 install_wallpapers
    progress_step "Подстановка путей" 12 substitute_paths
    progress_step "Мониторы" 6 generate_monitors
    progress_step "Тема" 10 run_theme
    progress_step "Live-субтитры" 2 run_lyrics_asr
    progress_step "Команды" 3 install_command_stub
    if (( PROFILE_WEIGHT )); then
        progress_step "Профиль $PROFILE" "$PROFILE_WEIGHT" install_profile_post
    fi
    if (( WITH_SHUTDOWN || REFRESH_SHUTDOWN )); then
        progress_step "Выключение (root)" 30 install_shutdown_root
    fi
    if (( WITH_AUTOLOGIN )); then
        progress_step "Автологин SDDM" 2 install_sddm_autologin
    fi
    if (( WITH_RGB )); then
        progress_step "OpenRGB-сервис" 2 install_openrgb_service
    fi
    if (( WITH_RUNECAST )); then
        progress_step "RuneCast" 20 install_runecast
    fi
    progress_step "Перезагрузка конфигов" 5 reload_session

    progress_finish
    ask_reboot
    show_completion "обновлён (пакеты не трогались)"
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
        remove_openrgb_service
        remove_shutdown_root
        remove_sddm_autologin
        return 0
    fi
    printf '  Последняя резервная копия: %s\n' "$latest"
    if ! ui_confirm "Восстановить конфиги из неё? Текущие файлы будут сохранены в $BACKUP_DIR" n; then
        return 0
    fi
    make_backup
    if (( ! DRY_RUN )); then
        local item
        for item in hypr waybar quickshell foot kitty rofi dunst wlogout fastfetch cava yazi nvim \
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
    remove_openrgb_service
    remove_shutdown_root
    remove_sddm_autologin
}

# ---------------------------------------------------------------------------
#  Автообновление репозитория
# ---------------------------------------------------------------------------
#  Частая причина «у меня старый rice»: установщик запускают из клона, который
#  давно не обновляли (git clone в занятую папку падает, а ./install.sh всё
#  равно стартует). Поэтому перед меню подтягиваем origin, но только
#  fast-forward и только если рабочее дерево чистое — чужие правки не трогаем.
maybe_self_update() {
    (( NO_SELF_UPDATE )) && return 0
    (( DRY_RUN )) && return 0
    [[ -d "$REPO_DIR/.git" ]] || return 0

    if ! command -v git >/dev/null 2>&1; then
        info "git не найден — автообновление пропущено"
        return 0
    fi

    local upstream
    upstream="$(git -C "$REPO_DIR" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)"
    if [[ -z "$upstream" ]]; then
        info "у репозитория нет upstream — автообновление пропущено"
        return 0
    fi

    if [[ -n "$(git -C "$REPO_DIR" status --porcelain --untracked-files=no 2>/dev/null)" ]]; then
        warn "в репозитории есть локальные изменения — автообновление пропущено"
        return 0
    fi

    if ! git -C "$REPO_DIR" fetch --quiet --prune origin 2>/dev/null; then
        warn "не удалось проверить обновления (нет сети?) — продолжаю с текущей версией"
        return 0
    fi

    local local_sha remote_sha
    local_sha="$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null || true)"
    remote_sha="$(git -C "$REPO_DIR" rev-parse '@{u}' 2>/dev/null || true)"
    [[ -n "$local_sha" && -n "$remote_sha" ]] || return 0
    [[ "$local_sha" == "$remote_sha" ]] && return 0

    if git -C "$REPO_DIR" merge-base --is-ancestor "$remote_sha" "$local_sha" 2>/dev/null; then
        info "есть локальные коммиты — автообновление пропущено (сделайте git push)"
        return 0
    fi
    if ! git -C "$REPO_DIR" merge-base --is-ancestor "$local_sha" "$remote_sha" 2>/dev/null; then
        warn "локальная и удалённая ветки разошлись — обновите вручную: git -C $REPO_DIR pull"
        return 0
    fi

    say "Обновление репозитория"
    if ! git -C "$REPO_DIR" pull --ff-only --quiet; then
        warn "git pull не удался — продолжаю с текущей версией"
        return 0
    fi
    ok "репозиторий обновлён: ${local_sha:0:7} → $(git -C "$REPO_DIR" rev-parse --short HEAD)"

    # install.sh и скрипты в памяти уже старые — перезапускаемся с новыми.
    if [[ "${OMEGONEL_SELF_UPDATED:-0}" != 1 ]]; then
        info "перезапуск установщика с обновлённой версией"
        exec env OMEGONEL_SELF_UPDATED=1 bash "$REPO_DIR/install.sh" ${ORIG_ARGS[@]+"${ORIG_ARGS[@]}"}
    fi
}

maybe_self_update

# ---------------------------------------------------------------------------
#  main
# ---------------------------------------------------------------------------
if (( ! SKIP_MENU )); then
    if (( UI_TTY )); then
        main_menu
    else
        # Не-интерактивный запуск без флагов: не задаём вопросы.
        ASSUME_YES=1
    fi
elif (( UI_TTY )); then
    # При запуске с флагами меню нет — показываем логотип один раз.
    banner
fi

log_line "selected: mode=$MODE profile=$PROFILE packages=$DO_PACKAGES assume_yes=$ASSUME_YES dry_run=$DRY_RUN rgb=$WITH_RGB runecast=$WITH_RUNECAST runecast_firefox=$WITH_RUNECAST_FIREFOX shutdown=$WITH_SHUTDOWN plymouth=$WITH_PLYMOUTH no_chsh=$NO_CHSH no_hw=$NO_HW fm=$FILE_MANAGER editor=$EDITOR_CHOICE clean=$CLEAN verbose=$VERBOSE"

setup_sudo

case "$MODE" in
    backup)
        exec bash "$REPO_DIR/scripts/backup.sh" "$@"
        ;;
    doctor)
        exec bash "$REPO_DIR/scripts/doctor.sh" "$@"
        ;;
esac

case "$MODE" in
    install) do_install ;;
    update) do_update ;;
    uninstall) do_uninstall ;;
    *)
        printf 'install.sh: неизвестный режим %s\n' "$MODE" >&2
        exit 2
        ;;
esac
