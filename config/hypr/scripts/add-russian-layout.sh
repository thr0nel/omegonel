#!/usr/bin/env bash
# ============================================================================
#  add-russian-layout.sh — добавляет русскую раскладку клавиатуры
#
#  Скрипт идемпотентен: повторный запуск ничего не дублирует.
#  Поддерживает Lua-конфиг Hyprland (hyprland.lua) и классический
#  hyprland.conf.
#
#  Использование:
#    ./add-russian-layout.sh            # настроить Hyprland текущего юзера
#    ./add-russian-layout.sh --system   # ещё и системная настройка X11 (sudo)
#    ./add-russian-layout.sh --config PATH [--no-reload]
#
#  После правки выполняется hyprctl reload, чтобы раскладка заработала
#  сразу. При ошибке перезагрузки конфиг восстанавливается из резервной
#  копии.
# ============================================================================

set -euo pipefail

LAYOUT="ru"
TOGGLE="grp:alt_shift_toggle"
DO_SYSTEM=0
DO_RELOAD=1
CONFIG=""

usage() {
	sed -n '3,16p' "$0" | sed 's/^# *//'
}

while (($#)); do
	case "$1" in
	--system) DO_SYSTEM=1 ;;
	--no-reload) DO_RELOAD=0 ;;
	--config)
		shift
		CONFIG="${1:?--config требует путь к файлу}"
		;;
	-h | --help)
		usage
		exit 0
		;;
	*)
		echo "Неизвестный аргумент: $1" >&2
		echo "Справка: $0 --help" >&2
		exit 2
		;;
	esac
	shift
done

# --- Поиск конфига ----------------------------------------------------------
if [[ -z "$CONFIG" ]]; then
	for candidate in \
		"${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hyprland.lua" \
		"${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hyprland.conf" \
		"$HOME/.config/hypr/hyprland.conf"; do
		if [[ -f "$candidate" ]]; then
			CONFIG="$candidate"
			break
		fi
	done
fi

if [[ ! -f "$CONFIG" ]]; then
	echo "Ошибка: конфиг Hyprland не найден." >&2
	echo "Укажите его явно: $0 --config /путь/к/hyprland.lua" >&2
	exit 1
fi

mode="lua"
[[ "$CONFIG" == *.lua ]] || mode="conf"

backup="$CONFIG.bak.$(date +%Y%m%d-%H%M%S)"
cp -a "$CONFIG" "$backup"

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

# --- Правка конфига ---------------------------------------------------------
# awk добавляет ru в kb_layout и grp:alt_shift_toggle в kb_options.
# Существующие значения и форматирование сохраняются.
awk -v mode="$mode" -v add_layout="$LAYOUT" -v add_toggle="$TOGGLE" '
function trim(s) {
	gsub(/^[ \t]+/, "", s)
	gsub(/[ \t]+$/, "", s)
	return s
}
function has_item(list, item,    n, a, i) {
	n = split(list, a, ",")
	for (i = 1; i <= n; i++)
		if (tolower(trim(a[i])) == tolower(item))
			return 1
	return 0
}
function add_item(list, item) {
	list = trim(list)
	if (list == "")
		return item
	if (has_item(list, item))
		return list
	return list "," item
}
function ensure_layout(list) {
	list = trim(list)
	# Если раскладка не задана вовсе, оставляем английскую по умолчанию.
	if (list == "")
		return "us," add_layout
	return add_item(list, add_layout)
}
function has_group_toggle(list,    n, a, i) {
	n = split(list, a, ",")
	for (i = 1; i <= n; i++)
		if (trim(a[i]) ~ /^grp:/)
			return 1
	return 0
}
function ensure_toggle(list) {
	if (has_group_toggle(list))
		return list
	return add_item(list, add_toggle)
}
function quote(s) {
	return (mode == "lua") ? "\"" s "\"" : s
}
function tail_comma() {
	return (mode == "lua") ? "," : ""
}

BEGIN {
	in_input = 0
	found_input = 0
	found_layout = 0
	found_options = 0
	base = ""
	child = ""
	child_set = 0
}

{
	line = $0

	# Вход в блок input { ... } / input = { ... }
	if (!in_input) {
		if (mode == "lua") {
			if (match(line, /^[ \t]*input[ \t]*=[ \t]*\{/)) {
				in_input = 1
				found_input = 1
				base = line
				sub(/[^ \t].*$/, "", base)
				child = base "\t"
				child_set = 0
			}
		} else {
			if (match(line, /^[ \t]*input[ \t]*\{/)) {
				in_input = 1
				found_input = 1
				base = line
				sub(/[^ \t].*$/, "", base)
				child = base "\t"
				child_set = 0
			}
		}
		print line
		next
	}

	# Отступ вложенных строк (табы или пробелы) — как в самом файле.
	if (!child_set && line ~ /[^ \t]/) {
		lead = line
		sub(/[^ \t].*$/, "", lead)
		if (length(lead) > length(base)) {
			child = lead
			child_set = 1
		}
	}

	# Закрывающая скобка блока input (на том же отступе)
	if (line ~ ("^" base "\\}[ \t]*,?[ \t]*$")) {
		if (!found_layout)
			print child "kb_layout = " quote(ensure_layout("")) tail_comma()
		if (!found_options)
			print child "kb_options = " quote(ensure_toggle("")) tail_comma()
		in_input = 0
		print line
		next
	}

	# kb_layout = ...
	if (match(line, /^[ \t]*kb_layout[ \t]*=[ \t]*/)) {
		found_layout = 1
		prefix = substr(line, 1, RLENGTH)
		rhs = substr(line, RLENGTH + 1)
		if (mode == "lua" && match(rhs, /"[^"]*"/)) {
			pre = substr(rhs, 1, RSTART - 1)
			value = substr(rhs, RSTART + 1, RLENGTH - 2)
			post = substr(rhs, RSTART + RLENGTH)
			line = prefix pre "\"" ensure_layout(value) "\"" post
		} else if (mode == "conf" && match(rhs, /^[^ \t#]+/)) {
			pre = substr(rhs, 1, RSTART - 1)
			value = substr(rhs, RSTART, RLENGTH)
			post = substr(rhs, RSTART + RLENGTH)
			line = prefix pre ensure_layout(value) post
		}
		print line
		next
	}

	# kb_options = ...
	if (match(line, /^[ \t]*kb_options[ \t]*=[ \t]*/)) {
		found_options = 1
		prefix = substr(line, 1, RLENGTH)
		rhs = substr(line, RLENGTH + 1)
		if (mode == "lua" && match(rhs, /"[^"]*"/)) {
			pre = substr(rhs, 1, RSTART - 1)
			value = substr(rhs, RSTART + 1, RLENGTH - 2)
			post = substr(rhs, RSTART + RLENGTH)
			line = prefix pre "\"" ensure_toggle(value) "\"" post
		} else if (mode == "conf" && match(rhs, /^[^ \t#]+/)) {
			pre = substr(rhs, 1, RSTART - 1)
			value = substr(rhs, RSTART, RLENGTH)
			post = substr(rhs, RSTART + RLENGTH)
			line = prefix pre ensure_toggle(value) post
		}
		print line
		next
	}

	print line
}

END {
	if (found_input)
		exit

	print ""
	if (mode == "lua") {
		print "hl.config({"
		print "\tinput = {"
		print "\t\tkb_layout = \"" ensure_layout("") "\","
		print "\t\tkb_options = \"" ensure_toggle("") "\","
		print "\t},"
		print "})"
	} else {
		print "input {"
		print "    kb_layout = " ensure_layout("")
		print "    kb_options = " ensure_toggle("")
		print "}"
	}
}
' "$CONFIG" >"$tmp"

# --- Применение -------------------------------------------------------------
if cmp -s "$CONFIG" "$tmp"; then
	rm -f "$backup"
	echo "Раскладка уже настроена: $CONFIG"
	changed=0
else
	cat "$tmp" >"$CONFIG"
	echo "Обновлён конфиг: $CONFIG"
	echo "Резервная копия: $backup"
	changed=1
fi

if ((DO_RELOAD)) && command -v hyprctl >/dev/null 2>&1; then
	if output="$(hyprctl reload 2>&1)"; then
		echo "Hyprland перезагружен."
		active="$(hyprctl devices 2>/dev/null |
			sed -n 's/.*l "\([^"]*\)".*/\1/p' | head -n1)"
		[[ -n "$active" ]] && echo "Активные раскладки: $active"
	else
		echo "Ошибка перезагрузки Hyprland:" >&2
		echo "$output" >&2
		if ((changed)); then
			cat "$backup" >"$CONFIG"
			echo "Конфиг восстановлен из резервной копии." >&2
			hyprctl reload >/dev/null 2>&1 || true
		fi
		exit 1
	fi
elif ((DO_RELOAD)); then
	echo "hyprctl не найден — перезапустите Hyprland вручную."
fi

# --- Системная настройка (необязательно) ------------------------------------
if ((DO_SYSTEM)); then
	sys_layout="$(localectl status 2>/dev/null |
		sed -n 's/^ *X11 Layout: *//p' | head -n1)"
	sys_layout="${sys_layout:-us}"
	sys_layout="$(printf '%s' "$sys_layout" | tr ',' '\n' |
		awk -v ru="$LAYOUT" 'BEGIN{found=0}
			{ gsub(/^[ \t]+|[ \t]+$/, ""); if (tolower($0)==tolower(ru)) found=1; if ($0!="") print }
			END{ if (!found) print ru }' | paste -sd, -)"
	sys_options="$(localectl status 2>/dev/null |
		sed -n 's/^ *X11 Options: *//p' | head -n1)"
	if [[ -z "$sys_options" ]]; then
		sys_options="$TOGGLE"
	elif [[ "$sys_options" != *grp:* ]]; then
		sys_options="$sys_options,$TOGGLE"
	fi

	cmd=(localectl set-x11-keymap "$sys_layout" pc105 "" "$sys_options")
	if [[ $EUID -eq 0 ]]; then
		"${cmd[@]}"
		echo "Системная раскладка X11: $sys_layout ($sys_options)"
	elif sudo -n true 2>/dev/null; then
		sudo "${cmd[@]}"
		echo "Системная раскладка X11: $sys_layout ($sys_options)"
	else
		echo "Для системной настройки нужны права root. Выполните:" >&2
		printf '  sudo'; printf ' %q' "${cmd[@]}"; printf '\n' >&2
	fi
fi
