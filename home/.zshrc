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

# Универсальная печать файлов (PDF, картинки, текст) на Canon G3010
function pprint() {
    if [ -z "$1" ]; then
        echo "Использование: pprint \"/путь/к/файлу.расширение\""
        return 1
    fi

    if [ ! -f "$1" ]; then
        echo "❌ Файл не найден: $1"
        return 1
    fi

    local extension="${1:e:l}"
    local printer="Canon_G3010"

    case "$extension" in
        pdf)
            echo "⏳ Обработка PDF..."
            pdftoppm -png -r 600 "$1" /tmp/cups_page_print
            local -a pages=(/tmp/cups_page_print-*.png(N))
            if (( ${#pages} )); then
                echo "🖨️ Отправка страниц на $printer..."
                lp -d "$printer" "${pages[@]}"
                echo "✅ Задание отправлено!"
            else
                echo "❌ Не удалось подготовить страницы PDF."
            fi
            echo "🧹 Очистка временных файлов..."
            rm -f /tmp/cups_page_print-*.png
            ;;
        png|jpg|jpeg|bmp|gif)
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
