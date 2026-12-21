#!/usr/bin/env bash
# ============================================================================
#  scripts/lib-profile.sh — единый определитель профиля железа
# ============================================================================
#  Подключается install.sh, scripts/backup.sh и scripts/diff.sh, чтобы правила
#  «десктоп / ноутбук / телефон» жили в одном месте.
#
#  Ожидает REPO_DIR (корень репозитория). Выставляет IS_MOBILE, PROFILE,
#  PROFILE_DIR и объявляет detect_profile, load_profile_hooks, profile_hook,
#  profile_file, have_hw.
# ============================================================================

REPO_DIR="${REPO_DIR:-${REPO:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}}"
PROFILE="${PROFILE:-}"
PROFILE_SET="${PROFILE_SET:-0}"
PROFILE_DIR="${PROFILE_DIR:-}"
PROFILE_WEIGHT="${PROFILE_WEIGHT:-0}"
IS_MOBILE="${IS_MOBILE:-0}"
case "$(uname -m 2>/dev/null)" in aarch64|arm64) IS_MOBILE=1 ;; esac

# hw-detect.sh только объявляет функции и ничего не печатает.
if [[ -r "$REPO_DIR/scripts/hw-detect.sh" ]]; then
    # shellcheck source=/dev/null
    . "$REPO_DIR/scripts/hw-detect.sh"
fi

have_hw() { declare -F "$1" >/dev/null 2>&1; }
profile_hook() { declare -F "$1" >/dev/null 2>&1; }

detect_profile() {
    if (( PROFILE_SET )); then
        case "$PROFILE" in
            desktop|laptop|phone) ;;
            *)
                printf 'профиль: неизвестное имя «%s» (desktop|laptop|phone)\n' "$PROFILE" >&2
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

# Путь к файлу профиля, если он там есть; иначе пустая строка.
profile_file() {
    local rel="$1"
    [[ -n "$PROFILE_DIR" && -f "$PROFILE_DIR/$rel" ]] && printf '%s\n' "$PROFILE_DIR/$rel"
    return 0
}

# Файлы оверлея профиля относительно config/ или local/bin.
profile_rel_list() {
    local sub="$1"
    [[ -n "$PROFILE_DIR" && -d "$PROFILE_DIR/$sub" ]] || return 0
    ( cd "$PROFILE_DIR/$sub" && find . -type f | sed 's|^\./||' )
}

# profiles/<имя>/profile.sh может объявить profile_filter_packages,
# profile_packages, profile_wants_vendor_packages, profile_post_install.
# Необъявленные хуки просто пропускаются.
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