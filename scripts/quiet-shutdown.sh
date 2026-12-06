#!/usr/bin/env bash
# ============================================================================
#  quiet-shutdown.sh — тихая загрузка/выключение без текстовых логов
# ============================================================================
#  Добавляет в командную строку ядра:
#      quiet loglevel=0 systemd.show_status=false rd.udev.log_level=0
#      vt.global_cursor_default=0
#  и пересобирает initramfs/UKI или GRUB.
#
#  Поддерживает:
#    * systemd-boot + UKI (/etc/kernel/cmdline, mkinitcpio preset default_uki);
#    * GRUB (/etc/default/grub + grub-mkconfig).
#
#  Опционально (--with-plymouth) ставит минималистичную чёрную тему Plymouth
#  и добавляет hook `plymouth` + параметр `splash`. Тему нужно заранее
#  установить пакетом plymouth (install.sh делает это по флагу).
#
#  Запуск:
#      sudo ./scripts/quiet-shutdown.sh --apply
#      sudo ./scripts/quiet-shutdown.sh --apply --with-plymouth
#      ./scripts/quiet-shutdown.sh --status
#      sudo ./scripts/quiet-shutdown.sh --remove
# ============================================================================
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STAMP="$(date +%Y%m%d-%H%M%S)"

MODE=apply
DRY_RUN=0
WITH_PLYMOUTH=0

PARAM_KEYS=(loglevel systemd.show_status rd.udev.log_level vt.global_cursor_default)
PARAM_VALUES=(0 false 0 0)
EXTRA_FLAGS=(quiet)

usage() {
    cat <<'EOF'
quiet-shutdown.sh — убрать текст systemd/ядра с экрана загрузки и выключения

  --apply            применить параметры и пересобрать загрузчик (по умолчанию)
  --remove           убрать добавленные параметры (quiet остаётся)
  --with-plymouth    поставить чёрную тему Plymouth и hook splash
  --dry-run          показать план, ничего не менять
  --status           показать текущее состояние
  -h, --help         эта справка
EOF
}

die() { printf 'quiet-shutdown: %s\n' "$*" >&2; exit 1; }
warn() { printf 'quiet-shutdown: %s\n' "$*" >&2; }
have() { command -v "$1" >/dev/null 2>&1; }

for arg in "$@"; do
    case "$arg" in
        --apply) MODE=apply ;;
        --remove) MODE=remove ;;
        --with-plymouth) WITH_PLYMOUTH=1 ;;
        --dry-run|-n) DRY_RUN=1 ;;
        --status) MODE=status ;;
        -h|--help) usage; exit 0 ;;
        *) die "неизвестный аргумент: $arg" ;;
    esac
done

if (( WITH_PLYMOUTH )) && (( ! DRY_RUN )) && ! have plymouth-set-default-theme; then
    warn "plymouth не установлен — тема и hook пропущены"
    WITH_PLYMOUTH=0
fi

require_root() {
    (( EUID == 0 )) || die "нужен root: sudo $0 $*"
}

# ---------------------------------------------------------------------------
#  Определение загрузчика
# ---------------------------------------------------------------------------
uki_enabled() {
    [[ -f /etc/kernel/cmdline ]] || return 1
    grep -qE '^[[:space:]]*default_uki=' /etc/mkinitcpio.d/*.preset 2>/dev/null && return 0
    # Если preset-файлов нет, но UKI уже лежит на ESP — тоже считаем UKI.
    compgen -G "/boot/EFI/Linux/*.efi" >/dev/null 2>&1 && return 0
    compgen -G "/boot/EFI/LINUX/*.EFI" >/dev/null 2>&1 && return 0
    return 1
}

detect_bootloader() {
    if uki_enabled; then
        printf 'uki\n'
    elif [[ -f /etc/default/grub ]] && have grub-mkconfig; then
        printf 'grub\n'
    else
        printf 'unknown\n'
    fi
}

# ---------------------------------------------------------------------------
#  Редактирование строки параметров
# ---------------------------------------------------------------------------
build_cmdline() {
    local line="$1" splash="$2" mode="$3"
    python3 - "$line" "$splash" "$mode" <<'PY'
import sys

line = sys.argv[1]
splash = sys.argv[2] == "1"
mode = sys.argv[3]

remove_keys = {
    "loglevel",
    "systemd.show_status",
    "rd.udev.log_level",
    "vt.global_cursor_default",
    "systemd.log_level",
}

tokens = []
for token in line.split():
    key = token.split("=", 1)[0]
    if key in remove_keys:
        continue
    if mode == "apply" and token in ("quiet", "splash"):
        continue
    if mode == "remove" and token in ("quiet", "splash"):
        # quiet мог быть в системе изначально; при remove его не трогаем.
        if token == "splash":
            continue
    tokens.append(token)

if mode == "apply":
    tokens.append("quiet")
    tokens.append("loglevel=0")
    tokens.append("systemd.show_status=false")
    tokens.append("rd.udev.log_level=0")
    tokens.append("vt.global_cursor_default=0")
    if splash:
        tokens.append("splash")

# Убираем возможные дубли, сохраняя порядок.
seen = set()
result = []
for token in tokens:
    if token in seen:
        continue
    seen.add(token)
    result.append(token)

print(" ".join(result))
PY
}

# ---------------------------------------------------------------------------
#  Plymouth
# ---------------------------------------------------------------------------
plymouth_hook_present() {
    grep -qE '^[[:space:]]*HOOKS=\(.*[[:space:](]plymouth([[:space:])]|$)' /etc/mkinitcpio.conf 2>/dev/null
}

install_plymouth_hook() {
    [[ -f /etc/mkinitcpio.conf ]] || { warn "нет /etc/mkinitcpio.conf"; return 0; }
    plymouth_hook_present && return 0

    if (( DRY_RUN )); then
        printf '  [dry-run] добавить hook plymouth в /etc/mkinitcpio.conf\n'
        return 0
    fi

    cp -a /etc/mkinitcpio.conf "/etc/mkinitcpio.conf.bak-omegonel-$STAMP"
    python3 - <<'PY'
import re
from pathlib import Path

path = Path("/etc/mkinitcpio.conf")
text = path.read_text()
match = re.search(r"^HOOKS=\((.*)\)\s*$", text, re.MULTILINE)
if not match:
    raise SystemExit("quiet-shutdown: не найдена строка HOOKS=")
hooks = match.group(1).split()
if "plymouth" not in hooks:
    if "udev" in hooks:
        hooks.insert(hooks.index("udev") + 1, "plymouth")
    elif "base" in hooks:
        hooks.insert(hooks.index("base") + 1, "plymouth")
    else:
        hooks.insert(0, "plymouth")
new_line = "HOOKS=(" + " ".join(hooks) + ")"
text = text[: match.start()] + new_line + text[match.end() :]
path.write_text(text)
PY
    printf '  hook plymouth добавлен в /etc/mkinitcpio.conf\n'
}

remove_plymouth_hook() {
    plymouth_hook_present || return 0
    if (( DRY_RUN )); then
        printf '  [dry-run] убрать hook plymouth из /etc/mkinitcpio.conf\n'
        return 0
    fi
    cp -a /etc/mkinitcpio.conf "/etc/mkinitcpio.conf.bak-omegonel-$STAMP"
    python3 - <<'PY'
import re
from pathlib import Path

path = Path("/etc/mkinitcpio.conf")
text = path.read_text()
match = re.search(r"^HOOKS=\((.*)\)\s*$", text, re.MULTILINE)
if not match:
    raise SystemExit(0)
hooks = [h for h in match.group(1).split() if h != "plymouth"]
new_line = "HOOKS=(" + " ".join(hooks) + ")"
path.write_text(text[: match.start()] + new_line + text[match.end() :])
PY
    printf '  hook plymouth убран из /etc/mkinitcpio.conf\n'
}

install_plymouth_theme() {
    local src="$REPO_DIR/system/plymouth/omegonel-black"
    [[ -d "$src" ]] || { warn "тема Plymouth не найдена: $src"; return 0; }
    if ! have plymouth-set-default-theme; then
        warn "plymouth не установлен — тема пропущена (sudo pacman -S plymouth)"
        return 0
    fi

    if (( DRY_RUN )); then
        printf '  [dry-run] установить тему Plymouth omegonel-black\n'
        return 0
    fi

    install -d -m 755 /usr/share/plymouth/themes/omegonel-black
    install -m 644 "$src/omegonel-black.plymouth" "$src/omegonel-black.script" \
        /usr/share/plymouth/themes/omegonel-black/
    plymouth-set-default-theme omegonel-black
    printf '  тема Plymouth omegonel-black выбрана\n'
}

# ---------------------------------------------------------------------------
#  Применение / удаление
# ---------------------------------------------------------------------------
show_status() {
    local kind current
    kind="$(detect_bootloader)"
    printf 'Загрузчик: %s\n' "$kind"
    case "$kind" in
        uki)
            current="$(cat /etc/kernel/cmdline 2>/dev/null || true)"
            printf 'Командная строка (/etc/kernel/cmdline):\n  %s\n' "$current"
            ;;
        grub)
            current="$(sed -nE 's/^GRUB_CMDLINE_LINUX_DEFAULT="(.*)"$/\1/p' /etc/default/grub | tail -n1)"
            printf 'GRUB_CMDLINE_LINUX_DEFAULT:\n  %s\n' "$current"
            ;;
        *)
            printf 'Не удалось определить загрузчик.\n'
            ;;
    esac
    printf 'Plymouth hook: %s\n' "$(plymouth_hook_present && echo да || echo нет)"
    if have plymouth-set-default-theme; then
        printf 'Plymouth тема: %s\n' "$(plymouth-set-default-theme 2>/dev/null || echo '?')"
    else
        printf 'Plymouth тема: plymouth не установлен\n'
    fi
    printf 'Параметры тишины: '
    case "$kind" in
        uki) current="$(cat /etc/kernel/cmdline 2>/dev/null || true)" ;;
        grub) current="$(sed -nE 's/^GRUB_CMDLINE_LINUX_DEFAULT="(.*)"$/\1/p' /etc/default/grub | tail -n1)" ;;
        *) current="" ;;
    esac
    local ok=1 p
    for p in quiet loglevel=0 systemd.show_status=false rd.udev.log_level=0 vt.global_cursor_default=0; do
        [[ " $current " == *" $p "* ]] || ok=0
    done
    (( ok )) && echo 'все на месте' || echo 'не все параметры заданы'
}

apply_uki() {
    local current new
    current="$(cat /etc/kernel/cmdline 2>/dev/null || true)"
    new="$(build_cmdline "$current" "$WITH_PLYMOUTH" apply)"

    printf 'Было:  %s\n' "$current"
    printf 'Станет: %s\n' "$new"

    if (( DRY_RUN )); then
        printf '  [dry-run] записать /etc/kernel/cmdline и выполнить mkinitcpio -P\n'
        return 0
    fi

    cp -a /etc/kernel/cmdline "/etc/kernel/cmdline.bak-omegonel-$STAMP"
    printf '%s\n' "$new" >/etc/kernel/cmdline
    printf '  /etc/kernel/cmdline обновлён (бэкап: .bak-omegonel-%s)\n' "$STAMP"

    if (( WITH_PLYMOUTH )); then
        install_plymouth_theme
        install_plymouth_hook
    fi

    printf '  пересборка UKI: mkinitcpio -P\n'
    mkinitcpio -P
}

apply_grub() {
    local current new
    current="$(sed -nE 's/^GRUB_CMDLINE_LINUX_DEFAULT="(.*)"$/\1/p' /etc/default/grub | tail -n1)"
    new="$(build_cmdline "$current" "$WITH_PLYMOUTH" apply)"

    printf 'Было:  %s\n' "$current"
    printf 'Станет: %s\n' "$new"

    if (( DRY_RUN )); then
        printf '  [dry-run] записать /etc/default/grub и выполнить grub-mkconfig\n'
        return 0
    fi

    cp -a /etc/default/grub "/etc/default/grub.bak-omegonel-$STAMP"
    sed -i -E "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT=\"$new\"|" /etc/default/grub
    printf '  /etc/default/grub обновлён (бэкап: .bak-omegonel-%s)\n' "$STAMP"

    if (( WITH_PLYMOUTH )); then
        install_plymouth_theme
        install_plymouth_hook
    fi

    printf '  пересборка GRUB: grub-mkconfig\n'
    grub-mkconfig -o /boot/grub/grub.cfg
}

remove_params() {
    local kind current new
    kind="$(detect_bootloader)"
    case "$kind" in
        uki)
            current="$(cat /etc/kernel/cmdline 2>/dev/null || true)"
            new="$(build_cmdline "$current" 0 remove)"
            printf 'Было:  %s\nСтанет: %s\n' "$current" "$new"
            if (( DRY_RUN )); then
                printf '  [dry-run] записать /etc/kernel/cmdline и выполнить mkinitcpio -P\n'
                return 0
            fi
            cp -a /etc/kernel/cmdline "/etc/kernel/cmdline.bak-omegonel-$STAMP"
            printf '%s\n' "$new" >/etc/kernel/cmdline
            remove_plymouth_hook
            mkinitcpio -P
            ;;
        grub)
            current="$(sed -nE 's/^GRUB_CMDLINE_LINUX_DEFAULT="(.*)"$/\1/p' /etc/default/grub | tail -n1)"
            new="$(build_cmdline "$current" 0 remove)"
            printf 'Было:  %s\nСтанет: %s\n' "$current" "$new"
            if (( DRY_RUN )); then
                printf '  [dry-run] записать /etc/default/grub и выполнить grub-mkconfig\n'
                return 0
            fi
            cp -a /etc/default/grub "/etc/default/grub.bak-omegonel-$STAMP"
            sed -i -E "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT=\"$new\"|" /etc/default/grub
            remove_plymouth_hook
            grub-mkconfig -o /boot/grub/grub.cfg
            ;;
        *)
            die "загрузчик не определён; правьте параметры ядра вручную"
            ;;
    esac
}

main() {
    if [[ "$MODE" == status ]]; then
        show_status
        return 0
    fi

    if (( ! DRY_RUN )); then
        require_root "$@"
    fi

    local kind
    kind="$(detect_bootloader)"
    printf 'quiet-shutdown: загрузчик %s\n' "$kind"

    case "$MODE" in
        apply)
            case "$kind" in
                uki) apply_uki ;;
                grub) apply_grub ;;
                *) die "загрузчик не определён. Добавьте вручную: quiet loglevel=0 systemd.show_status=false rd.udev.log_level=0" ;;
            esac
            ;;
        remove)
            remove_params
            ;;
        *)
            usage
            exit 2
            ;;
    esac
}

main "$@"
