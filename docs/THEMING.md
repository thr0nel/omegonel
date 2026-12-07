# Тема: один источник цветов

Все цвета rice живут в одном файле:

```
~/.config/waybar/theme.jsonc
```

`theme.py` читает его и генерирует/обновляет:

| Файл | Что получает |
|---|---|
| `waybar/theme.css` | `@define-color` для Waybar |
| `foot/theme.ini` | палитра `[colors-dark]` для foot |
| `starship.toml` | блок `[palettes.theming]` |
| `cava/config` | блок `theming` в `[color]` |
| `fastfetch/config.jsonc` | цвета из `config.template.jsonc` + тема |
| `dunst/dunstrc.d/99-theming.conf` | рамка и полоса уведомлений |
| `quickshell/desktop/notificationpanel/Theme.qml` | цвета панели уведомлений |
| `quickshell/desktop/sysinfooverlay/Theme.qml` | цвета раскрытой таблетки нагрузки |
| `quickshell/desktop/langoverlay/Theme.qml` | цвета таблетки раскладки |
| `quickshell/desktop/musiclyrics/Theme.qml` | цвета плашки субтитров |

Поэтому менять палитру нужно **только в `theme.jsonc`**, а не в
сгенерированных файлах: при следующем `theme.py --reload` они перезапишутся.

## Режимы

### Статичная тема

В `theme.jsonc`:

```jsonc
"wallpaper": { "enabled": false }
```

Цвета берутся из блока `colors`.

### Тема «под обои»

```jsonc
"wallpaper": { "enabled": true }
```

`theme.py`:

1. берёт текущие обои из `~/.cache/quickshell/hyprquickpaper/last_wallpaper`
   (или из `awww query`, или из аргумента `--wallpaper`);
2. для видео извлекает кадр через `ffmpeg`;
3. строит гистограмму через ImageMagick (`magick` или `convert`);
4. выбирает два контрастных акцента;
5. приводит их к пастельному виду и подставляет во все приложения.

Настройки отбора — в `theme.jsonc` → `wallpaper`:

* `palette_size` — сколько цветов извлекать;
* `min_source_saturation` — отбрасывать серые пиксели;
* `min_accent_saturation` / `max_accent_saturation` — насыщенность акцента;
* `accent_lightness` — светлота (0.78 — пастель);
* `hue_separation` — минимальная разница оттенков между акцентами.

## Команды

```bash
# пересобрать и применить (Waybar + открытый foot + cava + dunst)
~/.config/waybar/scripts/theme.py --reload

# только напечатать CSS, ничего не писать
~/.config/waybar/scripts/theme.py --print

# использовать конкретные обои
~/.config/waybar/scripts/theme.py --wallpaper ~/Pictures/wall.png --reload

# тихо выйти, если режим обоев выключен (для хуков)
~/.config/waybar/scripts/theme.py --if-enabled --reload

# переключить режим
theming on
theming off
theming toggle
theming status
```

`theming` — обёртка над `theme_wallpaper_toggle.sh`: меняет `enabled` в
`theme.jsonc` и сразу вызывает `theme.py --reload`.

## Обои

Выбор обоев — Quickshell-конфиг `hyprquickpaper`:

* `Super + W` открывает панель;
* картинки применяются через `awww`;
* видео (`.mp4`, `.webm`, `.mkv`, `.mov`, `.m4v`) — через `mpvpaper`;
* последние обои восстанавливаются при входе (`restore.sh`), а если выбора
  ещё нет — применяется `default_wallpaper` из комплекта rice;
* после смены обоев вызывается `theme.py --if-enabled --reload`, затем
  `devicetheming restore`.

Путь к папке обоев задаётся в
`~/.config/quickshell/hyprquickpaper/config.json` (`wallpaper_path`) и
отсчитывается от `$HOME`. Установщик подставляет существующую папку;
по умолчанию в репозитории — `Pictures/Wallpapers`.

## Подсветка железа

`devicetheming` берёт акцент из темы и применяет его к LED:

```bash
devicetheming on              # основной акцент
devicetheming on secondary    # второй акцент
devicetheming on '#RRGGBB'    # точный цвет
devicetheming off
devicetheming status
devicetheming restore         # применить сохранённый режим
```

Переменные:

```bash
DEVICETHEMING_SATURATION=0.85
DEVICETHEMING_LIGHTNESS=0.60
```

Для RGB на плате может понадобиться разовая настройка OpenRGB и параметр ядра
`acpi_enforce_resources=lax` (см. `system/grub-default.txt` и команду
`rgb-setup`, которая ставится в `~/.local/bin`).

## Gammastep

ПКМ по индикатору нагрузки включает/выключает тёплый фильтр:

```bash
# вручную
gammastep -O 3000
pkill -x gammastep
```

## Зависимости

* `python3`
* `imagemagick` (`magick`/`convert`) — палитра из обоев
* `ffmpeg` — кадр из видео
* `awww` — статичные обои
* `mpvpaper` — видео-обои
* `jq` — конфиги Quickshell

Если `imagemagick` нет, `theme.py` не сможет извлечь палитру и использует
статичные цвета из `theme.jsonc`.

## Отладка

```bash
# какой файл считается текущими обоями
cat ~/.cache/quickshell/hyprquickpaper/last_wallpaper

# что видит awww
awww query

# проверить, что theme.css обновился
grep workspaces_active_bg ~/.config/waybar/theme.css

# ошибки Quickshell
qs -n -c hyprquickpaper
```
