# Восстановление окон после перезагрузки

`hypr-session` — Python-скрипт, который сохраняет снимок сессии Hyprland и
предлагает восстановить его при следующем входе. Это не «магия композитора»,
а обычный watcher: он раз в 3 секунды читает список окон и фоновых процессов и
пишет JSON. При следующем boot показывает диалог и запускает выбранное.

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

3. Диалог: `zenity --checklist` (если есть), иначе `rofi -dmenu -multi-select`.
   Таймаут — 300 секунд. Можно снять галочки с ненужного.

4. Выбранные окна запускаются, затем `place_windows` расставляет их по
   сохранённым рабочим столам и геометрии (насколько позволяет приложение).

5. Watcher продолжает сохранять снимок при изменениях. При выходе из
   Hyprland (`hyprland.shutdown`) делается финальное сохранение.

## Файлы

| Путь | Назначение |
|---|---|
| `~/.local/bin/hypr-session` | сам скрипт |
| `~/.local/state/hypr-session-restore/snapshot.json` | снимок |
| `~/.local/state/hypr-session-restore/prompted.json` | на какой boot уже ответили |
| `~/.local/state/hypr-session-restore/hypr-session.log` | лог |
| `~/.local/state/hypr-session-restore/watcher.lock` | flock watcher'а |
| `~/.config/hypr-session-restore/extra-background.txt` | дополнительные фоновые процессы |
| `~/.config/hypr-session-restore/unchecked.txt` | что по умолчанию **без** галочки |

## Команды

```bash
hypr-session status          # watcher, снимок, boot_id
hypr-session list            # что сейчас попало бы в снимок
hypr-session save            # сохранить сейчас
hypr-session save --force    # перезаписать даже ожидающий снимок
hypr-session restore         # восстановить вручную (с диалогом)
hypr-session restore --all   # восстановить всё без вопросов
hypr-session restore --dry-run
hypr-session start           # watcher + вопрос (используется в автозапуске)
hypr-session watch           # только watcher
hypr-session prompt          # показать только диалог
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

## Ограничения

* Приложение должно уметь открываться повторно. Некоторые игры/лаунчеры
  игнорируют повторный запуск, если уже работают.
* Точная геометрия окон зависит от приложения: часть окон сама выбирает размер.
* Окна, запущенные через `wine`/Proton, восстанавливаются по `.desktop` или
  `steam://rungameid/...`, а не по argv процесса.
* Снимок привязан к `boot_id`: после перезагрузки он считается «прошлым».
* Если диалог не показался, проверьте `hypr-session.log` и наличие `zenity`
  или `rofi`.

## Отладка

```bash
# подробный лог в stderr
HYPR_SESSION_DEBUG=1 hypr-session start --delay 0

# посмотреть снимок
jq . ~/.local/state/hypr-session-restore/snapshot.json

# принудительно показать диалог в текущем boot
rm -f ~/.local/state/hypr-session-restore/prompted.json
hypr-session prompt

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
