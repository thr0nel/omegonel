# Восстановление окон после перезагрузки

`hypr-session` — Python-скрипт, который сохраняет снимок сессии Hyprland и
предлагает восстановить его при следующем входе. Это не «магия композитора»,
а обычный watcher: он раз в 10 секунд читает список окон и фоновых процессов и
пишет JSON. При следующем boot открывает **TUI** с чеклистом и запускает
выбранное.

Скрипт: `local/bin/hypr-session` (ставится в `~/.local/bin/hypr-session`).

## Что сохраняется

Для каждого окна:

* класс и `initialClass`;
* заголовок;
* рабочий стол;
* геометрия (`x`, `y`, `width`, `height`);
* `floating`, `fullscreen`;
* команда запуска, найденная по `.desktop`-файлу;
* для игр Steam — `steam://rungameid/<appid>`.

Дополнительно сохраняются фоновые процессы: демоны, треи, proxy и т.п.
Инфраструктура сессии (systemd, pipewire, waybar, dunst, qs, cliphist и т.д.)
исключается, чтобы не запускать её повторно.

## Как это работает

1. При входе `hyprland.lua` выполняет:

   ```lua
   hl.exec_cmd(os.getenv("HOME") .. "/.local/bin/hypr-session start")
   ```

2. `start` запускает watcher и смотрит на `snapshot.json`:

   * если снимка нет — молча выходит;
   * если снимок сделан в текущем boot — не спрашивает (перезапуск Hyprland);
   * если на этот boot уже отвечали — не спрашивает;
   * иначе ждёт 3 секунды и показывает диалог.

3. Открывается TUI-выбор. Если `start` запущен из автозапуска Hyprland,
   отдельный терминал (`kitty`, `foot`, `alacritty`, `wezterm`, `ghostty`
   или `xterm`) открывается автоматически. Таймаут — 300 секунд. Если TUI
   недоступен, используется `zenity --checklist`, затем `rofi -dmenu`.

4. Выбранные окна запускаются, затем `place_windows` расставляет их по
   сохранённым рабочим столам и геометрии (насколько позволяет приложение).

5. Watcher продолжает сохранять снимок при изменениях. При выходе из
   Hyprland (`hyprland.shutdown`) делается финальное сохранение.

## TUI

Выбор приложений — полноэкранный интерфейс на стандартном Python `curses`,
без внешних зависимостей. Верхняя строка показывает дату снимка, количество
окон и фоновых процессов, нижняя — подсказки и счётчик выбранного. Список
разделён на **ОКНА** и **ФОНОВЫЕ ПРОЦЕССЫ**; текущая строка подсвечивается,
у отмеченных приложений зелёная галочка, у фоновых есть бейдж `фон`/`авто`.

```text
╭──────────────────────────────────────────────────────────────────────────╮
│  ◈  ВОССТАНОВЛЕНИЕ СЕССИИ                           снимок 07.12.2026 21:57│
│  3 окна · 2 фона · прошлая загрузка                    авто-отмена 4:58    │
├──────────────────────────────────────────────────────────────────────────┤
│  ОКНА  3 ─────────────────────────────────────────────────────────────── │
│  ▌ [x] Firefox        1    GitHub — Mozilla Firefox                      │
│    [x] Telegram       2    Smolka                                        │
│    [ ] Steam          4 ◱  Steam                                         │
│  ФОНОВЫЕ ПРОЦЕССЫ  2 ─────────────────────────────────────────────────── │
│    [x] OpenRGB        авто /usr/bin/openrgb --server                     │
├──────────────────────────────────────────────────────────────────────────┤
│  ↑↓ двигать  Space выбрать  A всё  N ничего  / поиск  Enter восстановить  │
│  выбрано 4 из 5                       ? — все клавиши · Esc — отмена      │
╰──────────────────────────────────────────────────────────────────────────╯
```

### Клавиши

| Клавиша | Действие |
|---|---|
| `↑` `↓`, `j` `k` | двигаться по списку |
| `PgUp` / `PgDn`, `Home` / `End`, `g` / `G` | страница / начало / конец |
| `Space` | поставить или снять галочку |
| `A` / `N` | отметить всё / снять всё (с учётом поиска) |
| `I` | инвертировать выделение |
| `/` | поиск по приложению, заголовку окна и команде |
| `?` или `h` | окно со всеми клавишами |
| `Enter` или `R` | восстановить отмеченное |
| `Esc` | сбросить фильтр, затем отменить восстановление |
| `Q` | отмена |

Мышь не используется: интерфейс рассчитан на клавиатуру. При закрытии окна
терминала восстановление отменяется. Если отметить нечего, `Enter` не закроет
TUI, а покажет подсказку.

### Выбор интерфейса

```bash
hypr-session restore --ui tui       # только TUI
hypr-session restore --ui zenity    # классический чеклист GTK
hypr-session restore --ui rofi      # rofi -dmenu
hypr-session restore --ui auto      # TUI → zenity → rofi (по умолчанию)
```

То же можно задать переменными окружения:

```bash
HYPR_SESSION_UI=tui hypr-session restore
HYPR_SESSION_TERMINAL=foot hypr-session start   # чем открывать TUI в автозапуске
```

`HYPR_SESSION_TERMINAL` понимает команду с аргументами, например
`"kitty --single-instance=no"`.

## Что восстанавливается внутри приложений

Кроме окна, `hypr-session` пытается вернуть внутреннее состояние:

### Firefox — вкладки

Скрипт читает `sessionstore.jsonlz4` / `sessionstore-backups/recovery.jsonlz4`
из профиля Firefox (`~/.config/mozilla/firefox` или `~/.mozilla/firefox`) и
достаёт список вкладок каждого окна. При восстановлении Firefox запускается
как:

```text
firefox --new-window <первый URL> --new-tab <второй URL> ...
```

Внутренние страницы (`about:`, `moz-extension:`, `chrome:`) пропускаются.
Если вкладки прочитать не удалось, окно открывается как раньше — обычным
`firefox`.

### kitty — вкладки, окна и программы

Если в `kitty.conf` включён remote control:

```conf
allow_remote_control socket-only
listen_on unix:@kitty
```

то снимок берётся через `kitty @ ls --output-format=session`: сохраняются
вкладки, окна, layout, рабочие каталоги и команды. При восстановлении
запускается `kitty --session <файл>`.

Если remote control ещё не включён (например, kitty был запущен до
переустановки конфига), используется запасной вариант: по `/proc` находится
foreground-процесс терминала и его `cwd`, после чего запускается
`kitty --directory <cwd> -- <команда>`. Для обычной оболочки просто
открывается shell в прежнем каталоге. Чтобы включить полноценные вкладки,
достаточно один раз перезапустить kitty.

### Discord / Vesktop — канал

Из заголовка окна берутся канал и сервер. После запуска окно получает фокус,
открывается quick switcher (`Ctrl+K`), вводится `канал сервер` и нажимается
`Enter`. Сообщения не отправляются.

### Telegram — чат

Из заголовка окна берётся название чата (счётчики непрочитанного
отбрасываются). После запуска отправляется `Tab` (фокус на поиск), вводится
название чата и нажимается `Enter`. Сообщения не отправляются.

Для Discord/Telegram нужен `wtype` (Wayland). Если его нет или открыта
игра/полноэкранное окно, переключение чатов пропускается, чтобы не дёргать
фокус и не мешать игре.

### Флаги

```bash
hypr-session restore --no-state   # только окна, без вкладок/сессий/чатов
hypr-session restore --no-chat    # вкладки и kitty — да, чаты — нет
```

## Файлы

| Путь | Назначение |
|---|---|
| `~/.local/bin/hypr-session` | сам скрипт |
| `~/.local/state/hypr-session-restore/snapshot.json` | снимок |
| `~/.local/state/hypr-session-restore/prompted.json` | на какой boot уже ответили |
| `~/.local/state/hypr-session-restore/hypr-session.log` | лог |
| `~/.local/state/hypr-session-restore/watcher.lock` | flock watcher'а |
| `~/.local/state/hypr-session-restore/window-state/` | временные session-файлы kitty для восстановления |
| `~/.config/hypr-session-restore/extra-background.txt` | дополнительные фоновые процессы |
| `~/.config/hypr-session-restore/unchecked.txt` | что по умолчанию **без** галочки |
| `~/.config/kitty/kitty.conf` | `allow_remote_control socket-only` и `listen_on` для вкладок kitty |

## Команды

```bash
hypr-session status          # watcher, снимок, boot_id
hypr-session list            # что сейчас попало бы в снимок
hypr-session save            # сохранить сейчас
hypr-session save --force    # перезаписать даже ожидающий снимок
hypr-session restore         # открыть TUI и восстановить вручную
hypr-session restore --all   # восстановить всё без вопросов
hypr-session restore --dry-run
hypr-session restore --ui zenity   # принудительно GTK-чеклист
hypr-session restore --no-state    # без вкладок Firefox, сессий kitty и чатов
hypr-session restore --no-chat     # без переключения Telegram/Discord
hypr-session start           # watcher + TUI (используется в автозапуске)
hypr-session watch           # только watcher
hypr-session prompt          # показать только выбор
```

Через `omegonel`:

```bash
omegonel session status
omegonel session list
omegonel session save
omegonel session restore
```

## Настройка

### Добавить свой фоновый процесс

`~/.config/hypr-session-restore/extra-background.txt`:

```text
# по одному шаблону на строку, совпадение по cmdline
syncthing
/usr/bin/my-daemon --flag
```

Приложения с `.desktop`-файлом (включая `tg-ws-proxy`) определяются
автоматически.

### Исключить приложение из галочек по умолчанию

`~/.config/hypr-session-restore/unchecked.txt`:

```text
foot
telegram
```

Совпадение — по подстроке в классе, имени приложения или имени фонового
процесса. В диалоге галочка будет снята, но приложение можно отметить вручную.

### Изменить интервал

В `hyprland.lua`:

```lua
hl.exec_cmd(os.getenv("HOME") .. "/.local/bin/hypr-session start")
```

Можно добавить аргументы: `start --interval 5 --timeout 600`.

### Интерфейс и терминал

* `HYPR_SESSION_UI` — `auto`, `tui`, `zenity` или `rofi`.
* `HYPR_SESSION_TERMINAL` — команда терминала для TUI при автозапуске.
* `NO_COLOR=1` — отключить цвета в `list` и `status`.

## Ограничения

* Приложение должно уметь открываться повторно. Некоторые игры/лаунчеры
  игнорируют повторный запуск, если уже работают.
* Точная геометрия окон зависит от приложения: часть окон сама выбирает размер.
* Окна, запущенные через `wine`/Proton, восстанавливаются по `.desktop` или
  `steam://rungameid/...`, а не по argv процесса.
* Снимок привязан к `boot_id`: после перезагрузки он считается «прошлым».
* TUI требует `TERM` и терминал. Если открыть его негде, включаются
  `zenity`/`rofi`; если нет и их — вопрос пропускается.
* Firefox возвращает URL вкладок, но не позицию скролла и не историю внутри
  вкладки.
* Discord/Telegram переключаются по названию из заголовка окна. Если названия
  неоднозначны, может открыться не тот канал/чат; это best-effort.
* Полные вкладки kitty появляются после одного перезапуска kitty с новым
  `kitty.conf` (для уже запущенного процесса remote control не включается).
* Если вопрос не показался, проверьте `hypr-session.log`, переменные
  `HYPR_SESSION_UI`/`HYPR_SESSION_TERMINAL` и наличие `zenity` или `rofi`.

## Отладка

```bash
# подробный лог в stderr
HYPR_SESSION_DEBUG=1 hypr-session start --delay 0

# посмотреть снимок
jq . ~/.local/state/hypr-session-restore/snapshot.json

# принудительно показать выбор в текущем boot
rm -f ~/.local/state/hypr-session-restore/prompted.json
hypr-session prompt --ui tui

# проверить старый интерфейс при проблемах с терминалом
HYPR_SESSION_UI=zenity hypr-session prompt

# watcher запущен?
hypr-session status
pgrep -af 'hypr-session watch'
```

Если watcher «завис»:

```bash
pkill -f 'hypr-session watch'
rm -f ~/.local/state/hypr-session-restore/watcher.lock
hypr-session start
```
