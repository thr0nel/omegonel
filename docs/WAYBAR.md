# Waybar

Waybar — главный бар rice. Он собран из независимых «таблеток»: каждая
верхнеуровневая плашка имеет высоту **28 px**, вложенный кружок активного
рабочего стола — **24 px**. Это зафиксировано в
[`PILL_HEIGHTS.md`](../config/waybar/PILL_HEIGHTS.md) и на скриншоте
[`pill-heights.png`](../config/waybar/pill-heights.png).

## Файлы

```
~/.config/waybar/
├── config.jsonc            # модули и действия по клику
├── style.css               # раскладка таблеток
├── theme.jsonc             # ЕДИНЫЙ источник цветов
├── theme.css               # генерируется theme.py
├── workspaces-apps.css     # генерируется workspace_apps.py: иконки приложений
├── PILL_HEIGHTS.md         # эталон высот и как перемерить
├── pill-heights.png        # скриншот с разметкой
├── scripts/
│   ├── sysinfo.sh          # CPU/GPU/RAM/температура
│   ├── sysinfo_toggle.sh   # compact ↔ full
│   ├── clock_pill.py       # часы + класс am/pm
│   ├── lang.py             # раскладка eng/rus
│   ├── notifications.sh    # счётчик уведомлений Quickshell
│   ├── network.sh          # Wi-Fi / кабель / нет сети
│   ├── network_menu.sh     # меню NetworkManager через rofi
│   ├── mpris.sh            # плеер с «дыханием» иконки
│   ├── mpris_toggle.sh     # compact ↔ full
│   ├── workspace_apps.py   # иконки приложений на номерах столов
│   ├── theme.py            # генератор тем
│   ├── theme_wallpaper_toggle.sh
│   └── toggle-gammastep
└── toggle_audio.zsh        # колонка ↔ наушники
```

## Модули

| Позиция | Модуль | Что показывает | Клик |
|---|---|---|---|
| left | `custom/sysinfo` | компактно: CPU **или** GPU (что нагружено сильнее); полно: CPU, GPU, RAM, температура | ЛКМ: compact/full; ПКМ: gammastep |
| left | `custom/clock` | `HH:MM:SS`, до полудня мятный, после — лавандовый | ЛКМ: календарь Quickshell (`qs ipc -c desktop`) |
| left | `custom/lang` | `eng` / `rus` | ЛКМ: переключить раскладку |
| center | `custom/notifications` | иконка + число уведомлений | ЛКМ: панель; ПКМ: очистить |
| center | `ext/workspaces` | номера столов; на занятых — иконки приложений | ЛКМ: перейти |
| center | `custom/audio_toggle` | иконка колонки/наушников | ЛКМ: переключить sink |
| right | `custom/mpris` | автор (compact) или трек (full), пульсация иконки | ЛКМ: compact/full; СКМ/ПКМ: play-pause; колесо: next/prev |
| right | `pulseaudio` | громкость | ПКМ: mute |
| right | `custom/network` | иконка Wi-Fi / кабеля / «нет сети» | ЛКМ/ПКМ: меню NetworkManager |
| right | `custom/power` | `⏻` | ЛКМ: wlogout |

## Как работает индикатор нагрузки

`sysinfo.sh` печатает JSON для Waybar (`return-type: "json"`). Режим хранится в
`$XDG_RUNTIME_DIR/waybar-sysinfo/mode`.

* **compact** — одна таблетка: CPU или GPU, в зависимости от загрузки.
* **full** — тёмное «стекло» с рамкой: CPU, GPU, RAM и температура.
* Пороги температуры: `< 55 °C` синий, `55–75 °C` белый, `≥ 75 °C` красный.
* Переключение: ЛКМ или `Super + Home`.

## Как работает индикатор сети

`network.sh` раз в 2 секунды спрашивает NetworkManager через `nmcli` и
печатает JSON для `custom/network`. Иконка выбирается так:

* кабель подключён — иконка Ethernet (приоритет выше Wi-Fi);
* кабель не подключён, но есть Wi-Fi — иконка Wi-Fi;
* подключения нет — приглушённая иконка «Wi-Fi off».

ЛКМ или ПКМ открывает `network_menu.sh`: список активных подключений,
включение/выключение Wi-Fi, видимые сети, скрытая сеть и кнопка
«Настройки сети…» (`nm-connection-editor`). Меню работает через `rofi`, после
действия таблетка обновляется сигналом `RTMIN+7`.

## Как работает индикатор раскладки

`lang.py` — непрерывный процесс: раз в 0.25 с читает активную раскладку и
Caps Lock через IPC-сокет Hyprland. Главная клавиатура (`main`) проверяется
каждый раз заново — если USB-клавиатура появилась позже старта сессии,
индикатор переключится на неё сам, без перезапуска Waybar. Если сокет
Hyprland недоступен, скрипт находит самый свежий `.socket.sock` в
`$XDG_RUNTIME_DIR/hypr` или `/tmp/hypr`.

## Как работает плеер

`mpris.sh` — непрерывный скрипт: раз в секунду обновляет метаданные, а кадры
пульсации иконки выдаёт чаще. Для Spotify и Яндекс Музыки во время
воспроизведения иконка «дышит». Режим compact/full хранится в
`$XDG_RUNTIME_DIR/waybar-mpris/mode`.

## Иконки приложений на рабочих столах

`workspace_apps.py` слушает события Hyprland и пересобирает
`workspaces-apps.css`. Для каждого занятого стола он находит `.desktop`-файл,
достаёт иконку из Papirus/hicolor и кэширует PNG в
`~/.cache/waybar-ws-apps/`. Активный стол иконку не показывает — вместо неё
цветная таблетка с номером.

## Тема

Все цвета — в `theme.jsonc`. `style.css` не содержит хардкода цветов: он
использует `@define-color` из сгенерированного `theme.css`.

```bash
~/.config/waybar/scripts/theme.py --reload          # пересобрать и применить
~/.config/waybar/scripts/theme.py --print           # только показать CSS
~/.config/waybar/scripts/theme_wallpaper_toggle.sh  # тема под обои вкл/выкл
```

Подробнее: [`THEMING.md`](THEMING.md).

## Перезапуск и отладка

```bash
# перезапустить бар
pkill waybar; nohup waybar >/tmp/waybar.log 2>&1 &

# посмотреть геометрию слоя
hyprctl layers -j | jq '.[] | select(.namespace=="waybar")'

# проверить, что Quickshell отвечает
qs ipc -c desktop call notifications count
qs ipc -c desktop call calendar toggle

# логи Waybar
journalctl --user -b | grep -i waybar
```

Частые причины:

| Симптом | Причина / решение |
|---|---|
| бара нет | упал `waybar`; запустите вручную и смотрите `/tmp/waybar.log` |
| нет цветов | не сгенерирован `theme.css` → `scripts/theme.py --reload` |
| нет иконок на столах | `workspace_apps.py` не запущен (автозапуск в `hyprland.lua`) или нет Papirus |
| пустые уведомления | не запущен `qs -d -c desktop` |
| нет иконки сети | не установлен `networkmanager`/`nmcli` или не запущен NetworkManager |
| раскладка «замерла» после ребута | обновлённый `lang.py` сам подхватывает новую main-клавиатуру; перезапустите Waybar |
