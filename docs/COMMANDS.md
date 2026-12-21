# Кастомные команды

Все пользовательские команды лежат в `local/bin/` (общее ядро) и
`profiles/<имя>/local/bin/` (ноутбук, телефон) и устанавливаются в
`~/.local/bin`. Часть служебных скриптов живёт внутри конфигов и вызывается
Hyprland/Waybar/Quickshell автоматически.

> Сборка универсальная: десктоп/ноутбук, AMD/Intel/NVIDIA/гибрид, ASUS.
> `omegonel hardware` показывает профиль, `omegonel doctor` — проблемы.
> Команды ноутбука (`kbdbright`, `touchpad-toggle`) ставятся только на
> ноутбук, телефонные (`dialer*`, `stream-pc`, `wvkbd-*`, `powerkey`) — только
> на телефон; остальные — на любую машину.

## Главная команда

```bash
omegonel install [флаги]   # установка/переустановка
omegonel update            # git pull + конфиги
omegonel backup            # живые конфиги → репозиторий
omegonel diff              # отличия системы от репозитория
omegonel doctor            # диагностика
omegonel monitors          # пересобрать monitors.lua
omegonel session ...       # восстановление окон
omegonel theme ...         # тема под обои / статичная
omegonel accents ...       # один/два акцента
omegonel keys              # кейбинды
omegonel commands          # этот файл
omegonel gpu               # информация о GPU
omegonel hardware [--json] # профиль железа
omegonel hardware --apply  # udev/группы/сервисы/microcode (sudo)
omegonel brightness <cmd>  # яркость панели/внешнего монитора
omegonel kbd <cmd>         # подсветка клавиатуры
omegonel touchpad [on|off] # тачпад
omegonel battery [status]  # батарея и лимит заряда
omegonel power [profile]   # quiet/balanced/performance
omegonel gpu-mode <cmd>    # supergfxctl на ASUS
omegonel restart           # перезапустить Waybar/Quickshell
omegonel shutdown [флаги]  # плавное выключение (--reboot, --test, --dry-run)
omegonel quiet-boot        # тихий загрузчик: убрать текст ядра/systemd
omegonel uninstall         # восстановить конфиги из резервной копии
omegonel path | edit       # репозиторий
```

Подробно о выключении: [`SHUTDOWN.md`](SHUTDOWN.md).
Твики Firefox: [`FIREFOX.md`](FIREFOX.md). Диагностика зависаний:
[`FREEZE.md`](FREEZE.md).

## Рабочий стол и тема

| Команда | Что делает |
|---|---|
| `accents toggle\|single\|dual\|status` | режим акцентов темы (один цвет или два) |
| `theming on\|off\|toggle\|status` | тема «под обои» / статичная |
| `devicetheming on\|off\|status\|restore` | подсветка платы/кулера/GPU через OpenRGB |
| `devicetheming zones` | список устройств и зон OpenRGB |
| `devicetheming calibrate` | калибровка white point для своего железа |
| `screenshot [area\|screen\|full\|window]` | скриншоты без курсора → буфер и `~/Pictures/Screenshots` (`Print`, `Shift+Print`, `Alt+Print`) |
| `cliphist-rofi` | история буфера с превью картинок (`Super+V`) |
| `monbright get\|set N\|up\|down` | яркость панели ноутбука (sysfs) или внешнего монитора (DDC/CI) |
| `monbright list` | показать панели и найденные DDC/CI-шины |
| `monbright internal\|external ...` | выбрать источник яркости явно |
| `kbdbright get\|set N\|up\|down\|toggle\|off\|max` | подсветка клавиатуры (ASUS и другие) |
| `touchpad-toggle [on\|off\|status]` | включить/выключить тачпад в Hyprland |
| `firefox-no-ctrl-shift-c` / `firefox-restore-ctrl-shift-c` | убрать/вернуть `Ctrl+Shift+C` у DevTools (root) |

## Питание и железо

| Команда | Что делает |
|---|---|
| `omegonel hardware` | форм-фактор, CPU, все GPU, панель, батарея, ASUS, PWM |
| `omegonel hardware --apply` | udev, группы, i2c-dev, nvidia modeset, microcode, сервисы |
| `omegonel perf` | применить оптимизацию телефона (schedutil/EPP/devfreq, sudo) |
| `omegonel perf --audit` | аудит нагрузки телефона: топ CPU/RSS, юниты, governor, температуры |
| `omegonel power [quiet\|balanced\|performance]` | `platform_profile` и `power-profiles-daemon` |
| `omegonel battery status` | заряд, состояние, лимит, профиль |
| `omegonel battery limit 80` | ограничить заряд (ASUS/ядро); `off` — снять |
| `omegonel gpu-mode status` | `supergfxctl`: Integrated/Hybrid/AsusMuxDgpu (ASUS) |
| `omegonel-shutdown` | плавно гасит экран/RGB/кулеры и выключает |
| `omegonel-shutdown --reboot` | то же, но перезагрузка |
| `omegonel-shutdown --test` | анимация без выключения (проверка) |
| `omegonel-fade --duration N` | только оверлей затемнения |
| `omegonel-rgb-fade --duration N` | только плавное гашение OpenRGB |

## GPU и диагностика

| Команда | Что делает |
|---|---|
| `gpu-info.sh` (`omegonel gpu`) | вендор, модель, загрузка, температура, VRAM, PCIe |
| `gpu-link` | проверка ширины PCIe-линка (x16/x8/x4) |
| `gpu-watch` | watcher журнала ядра: amdgpu/NVIDIA ошибки + снимок в `~/gpu-hangs/` |
| `gpu-crash-report` | отчёт по предыдущему загружению (AMD GPU reset / NVIDIA Xid) |
| `freeze-report` | отчёт после зависания: reset reason, journal, pstore, датчики |
| `upgrade-kernel` | обновление ядра и GPU-драйверов (AMD/NVIDIA) |
| `rgb-setup` | разовая настройка I2C/SMBus и OpenRGB (root) |
| `setup-swap` | swap-файл + systemd-юнит (root) |
| `write-arch-usb ISO /dev/sdX`, `verify-arch-usb ISO /dev/sdX` | запись/проверка Arch ISO на USB (root) |

## Сессия и Steam

| Команда | Что делает |
|---|---|
| `hypr-session start\|watch\|save\|list\|restore\|status\|prompt` | снимок окон (вкладки Firefox, сессии kitty, чаты Discord/Telegram); `restore` открывает TUI (`--ui tui\|zenity\|rofi`, `--no-state`, `--no-chat`) |
| `steam-games` | запуск Steam/игр в отдельном `games.slice` |
| `steam-games-apply` | обёртка ярлыков Steam (SLSsteam) |

## Терминал и сеть

| Команда | Что делает |
|---|---|
| `fastfetch` | fastfetch с PNG-иконкой (sixel/kitty) |
| `fasticon путь.png` | заменить иконку fastfetch |
| `tg-ws-proxy` | запуск MTProto-прокси: `tg-ws-proxy-cli` (порт/секрет из `secrets.env`) или GUI-сборки `tg-ws-proxy` |
| `warpdef onlyyt\|normal\|status` | режимы Cloudflare WARP |
| `laptop` | SSH к ноутбуку (обязателен `LAPTOP_HOST`, опционально `LAPTOP_USER`/`LAPTOP_KEY`) |
| `accela` | запуск ACCELA AppImage |

## Служебные скрипты в конфигах

* `config/hypr/scripts/` — `smart-close.sh`, `opacity.sh`, `togglefloat.sh`,
  `now-playing.sh`, `password-cursor.sh`, `toggle_music.sh`;
* `config/waybar/scripts/` — `sysinfo.sh`, `sysinfo_toggle.sh`,
  `sysinfo_overlay.sh`, `gpu-common.sh`, `gpu_usage.sh`, `lang.py`,
  `network.sh`, `network_items.py`, `network_action.sh`, `audio_devices.py`,
  `audio_action.sh`, `clock_pill.py`, `notifications.sh`,
  `mpris*.sh`, `power_profile.sh`, `battery.sh`, `theme.py`,
  `theme_wallpaper_toggle.sh`, `toggle-gammastep`, `workspace_apps.py`;
* `config/quickshell/hyprquickpaper/` — `cache.sh`, `commands.sh`,
  `restore.sh`;
* `scripts/` — обслуживание репозитория: `backup.sh`, `diff.sh`, `doctor.sh`,
  `collect-system.sh`, `gen-monitors.sh`, `gpu-info.sh`, `hw-detect.sh`,
  `hw-setup.sh`.

## Переменные окружения

| Переменная | Где используется |
|---|---|
| `OMEGONEL_REPO` | путь к репозиторию для команды `omegonel` |
| `LAPTOP_HOST`, `LAPTOP_USER`, `LAPTOP_KEY` | команда `laptop` |
| `GPU_WATCH_DIR` | каталог отчётов `gpu-watch` (по умолчанию `~/gpu-hangs`) |
| `DEVICETHEMING_CONFIG_DIR` | каталог калибровки подсветки |
| `MONBRIGHT_BACKEND` | `internal`, `external` или `auto` |
| `MONBRIGHT_DEVICE` | конкретная панель `/sys/class/backlight/*` |
| `MONBRIGHT_BUS` | конкретная шина i2c для DDC/CI |
| `KBD_BACKLIGHT_DEVICE` | конкретное LED-устройство подсветки клавиатуры |
| `OMEGONEL_EDITOR_CMD` | редактор из установщика (`~/.config/omegonel/choices.env`) |
| `OMEGONEL_FILE_MANAGER` | файловый менеджер из установщика |
| `SWAPFILE`, `SIZE` | путь/размер swap в `setup-swap` |
| `ARCH_ISO`, `ARCH_DEV` | ISO и устройство для `write-arch-usb` / `verify-arch-usb` |
