# ============================================================================
#  ~/.zshrc — интерактивный zsh
# ============================================================================

# XDG-каталоги: на чистой системе переменные могут быть не заданы.
: "${XDG_CONFIG_HOME:=$HOME/.config}"
: "${XDG_CACHE_HOME:=$HOME/.cache}"
: "${XDG_STATE_HOME:=$HOME/.local/state}"
export XDG_CONFIG_HOME XDG_CACHE_HOME XDG_STATE_HOME

# Выбор файлового менеджера и редактора из установщика omegonel.
if [[ -r "${XDG_CONFIG_HOME}/omegonel/choices.env" ]]; then
    source "${XDG_CONFIG_HOME}/omegonel/choices.env"
fi
export EDITOR="${EDITOR:-${OMEGONEL_EDITOR_CMD:-nvim}}"
export VISUAL="${VISUAL:-$EDITOR}"

# ----------------------------------------------------------------------------
# 1. ИСТОРИЯ
# ----------------------------------------------------------------------------

HISTFILE="${XDG_STATE_HOME}/zsh/history"
HISTSIZE=100000
SAVEHIST=100000

setopt EXTENDED_HISTORY        # время и длительность команд
setopt SHARE_HISTORY           # общая история между сессиями
setopt INC_APPEND_HISTORY      # писать сразу, а не при выходе
setopt HIST_IGNORE_DUPS        # без подряд идущих дублей
setopt HIST_IGNORE_SPACE       # команды с пробела не сохраняются
setopt HIST_REDUCE_BLANKS
setopt HIST_VERIFY
setopt INTERACTIVE_COMMENTS    # строки с # в интерактиве — комментарии
unsetopt beep

# Каталоги для состояния и кэша
[[ -d "${HISTFILE:h}" ]] || mkdir -p "${HISTFILE:h}"
[[ -d "${XDG_CACHE_HOME}/zsh" ]] || mkdir -p "${XDG_CACHE_HOME}/zsh"

# ----------------------------------------------------------------------------
# 2. АВТОДОПОЛНЕНИЕ И ПОДСКАЗКИ
# ----------------------------------------------------------------------------
# Ghost-подсказки из истории (zsh-autosuggestions) убраны. Вместо угадывания
# прошлых команд — живое меню дополнений с реальным синтаксисом: команды,
# их ключи и описания ключей (как в --help).

# Если zsh-autocomplete не установлен — грузим compinit с кэшем (-C)
if [[ ! -r /usr/share/zsh/plugins/zsh-autocomplete/zsh-autocomplete.plugin.zsh && ! -r "$HOME/.local/share/zsh/plugins/zsh-autocomplete/zsh-autocomplete.plugin.zsh" ]]; then
    autoload -Uz compinit
    zcompdump="${XDG_CACHE_HOME}/zsh/zcompdump-${ZSH_VERSION}"
    compinit -C -d "$zcompdump"
fi

zstyle ':completion:*' menu select
zstyle ':completion:*' verbose yes
zstyle ':completion:*:options' description yes
zstyle ':completion:*:options' auto-description 'значение: %d'
zstyle ':completion:*' group-name ''
zstyle ':completion:*:descriptions' format '%F{6}── %d ──%f'
zstyle ':completion:*:messages' format '%F{3}%d%f'
zstyle ':completion:*:warnings' format '%F{1}нет совпадений%f'
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
# Умный регистр и дополнение после разделителей (--opt=, пути).
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' 'r:|=*' 'l:|=* r:|=*'
# Сначала точное совпадение, потом частичное и исправление опечаток.
zstyle ':completion:*' completer _expand _complete _match _approximate

# AUTO_MENU: первый Tab — дополнить, второй — открыть меню выбора.
setopt AUTO_MENU COMPLETE_IN_WORD ALWAYS_TO_END

# zsh-autocomplete: живое меню реальных дополнений под строкой ввода.
for _autocomplete in \
    /usr/share/zsh/plugins/zsh-autocomplete/zsh-autocomplete.plugin.zsh \
    "$HOME/.local/share/zsh/plugins/zsh-autocomplete/zsh-autocomplete.plugin.zsh"
do
    [[ -r "$_autocomplete" ]] && { source "$_autocomplete"; break }
done
unset _autocomplete

# ----------------------------------------------------------------------------
# 2a. ДОПОЛНЕНИЕ ДЛЯ warpdef
# ----------------------------------------------------------------------------
_warpdef() {
    local curcontext="$curcontext" state line
    typeset -A opt_args

    _arguments -C \
        '1: :->command' \
        '*:: :->args' \
        '(-h --help)'{-h,--help}'[Показать справку]' \
        '(-v --version)'{-v,--version}'[Показать версию]'

    case $state in
        command)
            local -a commands
            commands=(
                'onlyyt:WARP только для YouTube (SOCKS5 + v2ray)'
                'normal:Обычный режим WARP (полный туннель)'
                'status:Показать текущее состояние'
            )
            _describe -t commands 'команда warpdef' commands
            ;;
    esac
}

compdef _warpdef warpdef

# Подсветка синтаксиса — последней, если установлена.
[[ -r /usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ]] &&
    source /usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh

# ----------------------------------------------------------------------------
# 3. ПРИГЛАШЕНИЕ
# ----------------------------------------------------------------------------

_starship_cache="${XDG_CACHE_HOME}/zsh/starship.zsh"
if [[ ! -r "$_starship_cache" || /usr/bin/starship -nt "$_starship_cache" ]]; then
    starship init zsh >| "$_starship_cache"
fi
source "$_starship_cache"
unset _starship_cache

# ----------------------------------------------------------------------------
# 4. АЛИАСЫ
# ----------------------------------------------------------------------------

vi() { command "${EDITOR:-nvim}" "$@"; }
alias off='omegonel-shutdown || systemctl poweroff'
alias ls='ls --color=auto'
alias ll='ls -lah'
alias la='ls -A'
alias grep='grep --color=auto'
alias ..='cd ..'
alias ...='cd ../..'

# ----------------------------------------------------------------------------
# 5. ФУНКЦИИ
# ----------------------------------------------------------------------------

# yazi с переходом в каталог после выхода
function y() {
    local tmp cwd
    tmp="$(mktemp -t "yazi-cwd.XXXXXX")"
    command yazi "$@" --cwd-file="$tmp"
    IFS= read -r -d '' cwd < "$tmp"
    [ "$cwd" != "$PWD" ] && [ -d "$cwd" ] && builtin cd -- "$cwd"
    command rm -f -- "$tmp"
}

# Постраничная отправка PDF на печать (растеризация в PNG)
_pprint_pdf() {
    local pdf="$1" printer="$2"
    echo "⏳ Обработка PDF..."
    pdftoppm -png -r 600 "$pdf" /tmp/cups_page_print
    local -a pages=(/tmp/cups_page_print-*.png(N))
    if (( ${#pages} )); then
        echo "🖨️ Отправка страниц на $printer..."
        lp -d "$printer" "${pages[@]}"
        echo "✅ Задание отправлено!"
    else
        echo "❌ Не удалось подготовить страницы PDF."
        rm -f /tmp/cups_page_print-*.png
        return 1
    fi
    echo "🧹 Очистка временных файлов..."
    rm -f /tmp/cups_page_print-*.png
}

# Прочистка печатающей головки Canon G3010.
# Использует родной бэкенд Canon cnijlgmon3 и генератор IVEC-команды
# cmdtocanonij3 из cnijfilter2. Обычный CUPS usb-бэкенд только пишет байты
# и сразу закрывает порт, поэтому принтер такие команды игнорирует.
_pprint_clear() {
    local printer="${1:-Canon_G3010}"
    local tool="$HOME/.local/share/pprint"
    local gen="$tool/cmdtocanonij3"
    local sender="$tool/cnijlgmon3-debug"
    local ppd="$tool/canong3010.ppd"
    local libdir="$tool/lib"
    local tmpdir utl bin log uuid uri rc started elapsed

    if ! command -v lpstat >/dev/null 2>&1; then
        echo "❌ Не найдена утилита lpstat (CUPS)."
        return 1
    fi

    if ! lpstat -p "$printer" >/dev/null 2>&1; then
        echo "❌ Принтер $printer не найден в CUPS."
        return 1
    fi

    if [ -n "$(lpstat -o "$printer" 2>/dev/null)" ]; then
        echo "❌ В очереди $printer есть незавершённые задания."
        echo "   Дождитесь их завершения и повторите."
        return 1
    fi

    if [ ! -x "$gen" ] || [ ! -x "$sender" ] || [ ! -f "$ppd" ] || \
       [ ! -e "$libdir/libcnbpcnclapicom2.so" ]; then
        echo "❌ Не найден локальный набор для прочистки в $tool."
        echo "   Нужны: cmdtocanonij3, cnijlgmon3-debug, canong3010.ppd, lib/"
        return 1
    fi

    # Определяем USB-URI принтера через родной бэкенд Canon.
    uri="$(LD_LIBRARY_PATH="$libdir${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
           PPD="$ppd" "$sender" 2>/dev/null |
           awk '/^direct cnijbe2:/ { print $2; exit }')"

    if [ -z "$uri" ]; then
        echo "❌ Не удалось найти принтер по USB (cnijbe2)."
        echo "   Проверьте, что принтер включён и подключён кабелем."
        return 1
    fi

    tmpdir="$(mktemp -d /tmp/pprint-clear.XXXXXX)" || return 1
    utl="$tmpdir/cleaning.utl"
    bin="$tmpdir/cleaning.bin"
    log="$tmpdir/backend.log"
    uuid="$(cat /proc/sys/kernel/random/uuid 2>/dev/null || date +%s)"

    printf '#CUPS-COMMAND\nClean all\n' > "$utl"

    if ! PPD="$ppd" LD_LIBRARY_PATH="$libdir${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
        "$gen" 1 "${USER:-pprint}" "pprint clear" 1 "job-uuid=urn:uuid:$uuid" "$utl" \
        > "$bin" 2>"$tmpdir/gen.err"; then
        echo "❌ Не удалось сформировать IVEC-команду прочистки."
        cat "$tmpdir/gen.err"
        rm -rf "$tmpdir"
        return 1
    fi

    if [ ! -s "$bin" ] || ! grep -q '<ivec:operation>Cleaning</ivec:operation>' "$bin"; then
        echo "❌ В сформированной команде нет операции Cleaning."
        cat "$tmpdir/gen.err"
        rm -rf "$tmpdir"
        return 1
    fi

    echo "🧼 Прочистка печатающей головки ($printer)."
    echo "   Это занимает около 1–2 минут, не выключайте принтер..."

    started=$SECONDS
    LD_LIBRARY_PATH="$libdir${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
    PPD="$ppd" CONTENT_TYPE=application/vnd.cups-command \
        timeout -k 10 240 "$sender" "$uri" 1 "job-uuid=urn:uuid:$uuid" "$uuid" \
        < "$bin" > /dev/null 2> "$log"
    rc=$?
    elapsed=$(( SECONDS - started ))

    if grep -q '<ivec:maintenance_operation>Cleaning</ivec:maintenance_operation>' "$log" &&
       grep -q '<ivec:status>processing</ivec:status>' "$log"; then
        if tail -n 40 "$log" | grep -q '<ivec:status>idle</ivec:status>'; then
            echo "✅ Прочистка выполнена за ${elapsed} с."
        else
            echo "⚠️  Команда передана, но принтер не подтвердил завершение (код $rc)."
            echo "   Проверьте состояние принтера."
        fi
    else
        echo "❌ Принтер не подтвердил выполнение прочистки (код $rc)."
        echo "   Последние строки диагностики:"
        grep -E 'DEBUG:|INFO:|ERROR:|ivec:status|maintenance_operation' "$log" | tail -15
        rm -rf "$tmpdir"
        return 1
    fi

    rm -rf "$tmpdir"
}

# Универсальная печать файлов (PDF, Office, картинки, текст) на Canon G3010
function pprint() {
    local printer="Canon_G3010"

    case "$1" in
        clear|clean)
            _pprint_clear "$printer"
            return
            ;;
    esac

    if [ -z "$1" ]; then
        echo "Использование:"
        echo "  pprint \"/путь/к/файлу.расширение\"  — печать файла"
        echo "  pprint clear                      — прочистка печатающей головки"
        return 1
    fi

    if [ ! -f "$1" ]; then
        echo "❌ Файл не найден: $1"
        return 1
    fi

    local extension="${1:e:l}"

    case "$extension" in
        pdf)
            _pprint_pdf "$1" "$printer"
            ;;
        doc|docx|odt|rtf|pptx|odp|xlsx|ods)
            # CUPS не умеет печатать эти форматы напрямую — сначала конвертируем в PDF
            echo "⏳ Конвертация $extension → PDF..."
            local tmpdir
            tmpdir="$(mktemp -d /tmp/pprint.XXXXXX)" || return 1
            if ! soffice --headless --convert-to pdf --outdir "$tmpdir" "$1" >/dev/null 2>&1; then
                echo "❌ Не удалось конвертировать файл (установлен ли libreoffice?)."
                rm -rf "$tmpdir"
                return 1
            fi
            local pdf
            pdf="$(find "$tmpdir" -maxdepth 1 -name '*.pdf' | head -n1)"
            if [ -z "$pdf" ] || [ ! -s "$pdf" ]; then
                echo "❌ PDF не создан."
                rm -rf "$tmpdir"
                return 1
            fi
            _pprint_pdf "$pdf" "$printer"
            rm -rf "$tmpdir"
            ;;
        png|jpg|jpeg|bmp|gif|tif|tiff)
            echo "🖼️ Отправка изображения на $printer..."
            lp -d "$printer" "$1"
            echo "✅ Готово!"
            ;;
        *)
            echo "📄 Отправка файла на $printer..."
            lp -d "$printer" "$1"
            echo "✅ Готово!"
            ;;
    esac
}

# ----------------------------------------------------------------------------
# 6. ПРИВЕТСТВИЕ
# ----------------------------------------------------------------------------

if (( $+commands[fastfetch] )) && [[ -t 1 ]] && [[ -z "$FASTFETCH_SKIP" ]]; then
    _ff_cache="${XDG_CACHE_HOME}/zsh/fastfetch.out"
    _ff_cfg="${XDG_CONFIG_HOME}/fastfetch/config.jsonc"
    if [[ -r "$_ff_cache" && ( ! -e "$_ff_cfg" || "$_ff_cache" -nt "$_ff_cfg" ) ]]; then
        print -rn -- "$(<"$_ff_cache")"$'\n'
        (zsh -c 'fastfetch --pipe false --logo-type kitty >| "$1"' _ "$_ff_cache" 2>/dev/null &!)
    else
        fastfetch --pipe false --logo-type kitty | tee "$_ff_cache"
    fi
    unset _ff_cache _ff_cfg
fi



# Пользовательские команды omegonel
export PATH="$HOME/.local/bin:$PATH"

# Ноутбук archlap для команды laptop (адрес из ~/.ssh/config)
export LAPTOP_HOST=192.168.1.73

# ----------------------------------------------------------------------------
# 7. СЕКРЕТЫ
# ----------------------------------------------------------------------------
# Ключи не хранятся в git: только в ~/.config/omegonel/secrets.env (chmod 600).
if [ -f "$HOME/.config/omegonel/secrets.env" ]; then
    set -a
    source "$HOME/.config/omegonel/secrets.env"
    set +a
fi
export OPENAI_API_BASE="${OPENAI_API_BASE:-https://tokenharbor.ai}"
export CLAUDE_MODEL="${CLAUDE_MODEL:-deepseek-v4.1-flash:free}"
export OPENAI_MODEL_NAME="${OPENAI_MODEL_NAME:-deepseek-v4.1-flash:free}"
