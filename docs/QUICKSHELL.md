# Quickshell

Quickshell отвечает за панели и оверлеи, которые не рисует Waybar. В райсе
два конфига:

| Конфиг | Запуск | Что делает |
|---|---|---|
| `desktop` | `qs -n -d -c desktop` | уведомления и история, OSD громкости, календарь, центр управления, таблетки нагрузки и раскладки, субтитры музыки |
| `hyprquickpaper` | `quickshell -n -c hyprquickpaper` | выбор обоев (картинки и видео) |

`desktop` — единый процесс: все компоненты лежат в подкаталогах и
подключаются через `shell.qml`. `hyprquickpaper` запускается только по
`Super + W` и закрывается после выбора.

## Структура `desktop`

```
~/.config/quickshell/desktop/
├── shell.qml
├── notificationpanel/   # панель уведомлений, история, всплывающие тосты
├── volumeosd/           # OSD громкости (PipeWire)
├── calendarpopup/       # календарь по клику на часы
├── controlcenter/       # сеть, яркость, вывод звука и питание
├── sysinfooverlay/      # раскрытая таблетка нагрузки поверх фуллскрина
├── langoverlay/         # таблетка eng/rus поверх фуллскрина
└── musiclyrics/         # компактные субтитры трека + live-распознавание
```

Автозапуск — в `config/hypr/hyprland.lua`:

```lua
hl.exec_cmd("env QS_NO_RELOAD_POPUP=1 qs -n -d -c desktop")
```

## Уведомления

`notificationpanel/NotificationPanel.qml` содержит собственный
`NotificationServer`:

* история до 100 уведомлений;
* пауза и очистка;
* всплывающие тосты сверху справа;
* управление из Waybar через IPC.

```bash
qs ipc -c desktop call notifications toggle
qs ipc -c desktop call notifications open
qs ipc -c desktop call notifications close
qs ipc -c desktop call notifications togglePause
qs ipc -c desktop call notifications clear
qs ipc -c desktop call notifications count
qs ipc -c desktop call notifications paused
```

Цвета панели генерируются в `notificationpanel/Theme.qml` скриптом
`waybar/scripts/theme.py`.

## OSD громкости

`volumeosd/VolumeOsd.qml` слушает `Pipewire.defaultAudioSink` и показывает
полосу при изменении громкости или mute. Слой `Overlay`, фокус не забирает.

## Календарь

`calendarpopup/CalendarPopup.qml` — всплывающий календарь с навигацией по
месяцам. Открывается кликом по часам в Waybar:

```bash
qs ipc -c desktop call calendar toggle
qs ipc -c desktop call calendar next
qs ipc -c desktop call calendar prev
```

## Таблетки поверх полноэкранных окон

* `sysinfooverlay` читает JSON из `waybar/scripts/sysinfo_overlay.sh` и
  показывает раскрытую таблетку нагрузки (namespace `sysinfo-overlay`);
* `langoverlay` читает `~/.cache/waybar/lang.json`, который пишет
  `waybar/scripts/lang.py`, и показывает `eng`/`rus` (namespace
  `lang-overlay`).

Обе таблетки получают размытие/порядок через `layer_rule` в
`hyprland.lua`.

## Обои

`hyprquickpaper`:

* читает `config.json` (`wallpaper_path`, расширения, `mpv_options`);
* кэширует миниатюры видео в `~/.cache/quickshell/thumbs/`;
* картинки ставит через `awww`, видео — через `mpvpaper`;
* сохраняет последние обои в
  `~/.cache/quickshell/hyprquickpaper/last_wallpaper`;
* при входе `restore.sh` восстанавливает последние обои, а если выбора ещё
  нет — берёт `default_wallpaper` (обои `AS03.png` из комплекта rice);
* после применения вызывает `theme.py --if-enabled --reload` и
  `devicetheming restore`.

Путь по умолчанию:

```json
"wallpaper_path": "Pictures/Wallpapers",
"default_wallpaper": ".local/share/omegonel/wallpapers/AS03.png"
```

Путь относительный: Quickshell разворачивает его от `$HOME`. Установщик
подставляет существующую папку (`~/Pictures/Wallpapers`,
`~/SSD/DownloadsStorage/Wallpapers` и т.п.), если она есть.

## Субтитры музыки

`musiclyrics/` — компактная плашка снизу, по размерам и стилю как таблетки
Waybar (28 px, радиус 99, JetBrainsMono 12 px). Вызов:

```bash
# Super + S
qs ipc -c desktop call lyrics toggle
qs ipc -c desktop call lyrics open
qs ipc -c desktop call lyrics hide
qs ipc -c desktop call lyrics refresh
```

* трек и позиция — из MPRIS (Яндекс Музыка в Firefox или любой плеер);
* текст — `fetch_lyrics.py` → LRCLIB, кэш в `~/.cache/qs-music-lyrics`;
* плашка показывает текущую строку и тонкий прогресс трека;
* цвета — `musiclyrics/Theme.qml`, генерируется `theme.py` из той же пары
  акцентов `colors.mpris`, что у таблетки плеера Waybar, и меняется вместе
  с обоями;
* если синхронизированного текста нет (или LRCLIB недоступен), запускается
  `live_words.py`: `parec` слушает monitor текущего sink и держит последние
  ~5 секунд в памяти; пока плашка скрыта, распознавания нет. При открытии
  `whisper-cli` разбирает буфер (`base-q5_1`, 6 потоков), первые слова
  появляются через ~1–2 секунды. Если 20 секунд слов нет — «не слышно слов».

Модель ставится установщиком в
`~/.local/share/qs-music-lyrics/models/ggml-base-q5_1.bin`; сам бинарник —
из пакета `whisper-cpp`. Если модель удалить, плашка продолжит показывать
тексты LRCLIB, а для треков без текста напишет «текста для этой песни нет».

Установщик спрашивает, скачивать ли модель (или принимает флаг
`--no-lyrics-asr`). Отказ записывается как `OMEGONEL_LYRICS_ASR=0` в
`~/.config/omegonel/choices.env`: live-распознавание не запускается, и при
отсутствии текста плашка пишет «текста для этой песни нет».

## Отладка

```bash
# запустить конфиг вручную и смотреть вывод
qs -n -c desktop
qs -n -c hyprquickpaper

# список IPC-объектов
qs list

# проверить, что desktop отвечает
qs ipc -c desktop call notifications count
qs ipc -c desktop call calendar toggle
qs ipc -c desktop call control toggle
qs ipc -c desktop call lyrics toggle
```

## Центр управления (`controlcenter`)

Всплывающая карточка под правой круглой кнопкой `󰮫`, оформленная в стиле
календаря. Вызывается из Waybar командой:

```bash
qs ipc -c desktop call control toggle
```

* сеть: читает подключения и Wi-Fi сети из `waybar/scripts/network_items.py`,
  выполняет действия через `network_action.sh`; для защищённых сетей без
  сохранённого профиля пароль вводится прямо в карточке;
* яркость: ползунок 0–100 %, читает `monbright get` и пишет
  `monbright set <значение>`; на ноутбуке — панель (sysfs), на десктопе —
  внешний монитор (DDC/CI);
* вывод звука: список sink'ов из `waybar/scripts/audio_devices.py`,
  переключение через `audio_action.sh` (default sink + перенос потоков);
* питание: блокировка, выход, перезагрузка и выключение.

IPC также доступны `control open`, `control close`, `control refresh` и
`control brightness <0–100>`.
