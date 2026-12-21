# Структура проекта

Карта репозитория: где что лежит и куда добавлять новое. Профили железа
описаны отдельно — [`profiles/README.md`](../profiles/README.md).

```
omegonel/
├── install.sh              # единая точка входа: меню, детект профиля, установка
├── config/                 # ядро ~/.config (общее для всех машин)
├── local/                  # ядро ~/.local: bin/ (команды), share/ (данные)
├── home/.zshrc             # zsh без секретов
├── packages/               # ядро: общие списки пакетов
├── scripts/                # ядро: hw-detect, hw-setup, doctor, backup, diff,
│                           #        collect-system, gen-monitors, gpu-info
├── profiles/               # всё, что зависит от класса железа
│   ├── desktop/            # десктоп = ядро + ничего лишнего
│   ├── laptop/             # батарея, тачпад, подсветка, ASUS
│   └── phone/              # телефоны aarch64: dialer, модем, OSK, питание
├── system/                 # справочные срезы старой машины (установщик не применяет)
├── docs/                   # общая документация
├── assets/wallpapers/      # обои
├── thronel/new.txt         # ASCII-лого установщика
└── runecast/               # отдельный проект (руны на рабочем столе)
```

## Ядро

| Путь | Ответственность |
|---|---|
| `install.sh` | интерфейс, детект профиля, пакеты, копирование конфигов, сервисы |
| `config/hypr` | Hyprland (`hyprland.lua`), `hypridle`, `hyprlock`, `monitors.lua` |
| `config/waybar` | таблетки, тема, скрипты таблеток |
| `config/quickshell` | `desktop` (уведомления, OSD, центр управления), `hyprquickpaper` |
| `config/foot`, `kitty`, `rofi`, `dunst`, `wlogout`, `cava`, `yazi`, `nvim` | приложения rice |
| `config/gtk-3.0`, `gtk-4.0`, `nwg-look`, `starship.toml`, `mimeapps.list` | внешний вид и умолчания |
| `config/systemd/user` | общие user-юниты (`omegonel-openrgb`, OOM-drop-in) |
| `local/bin` | все общие команды (`omegonel`, `monbright`, `theming`, …) |
| `scripts/hw-detect.sh` | профиль железа: форм-фактор, CPU, GPU, панель, батарея, Wi-Fi |
| `scripts/lib-profile.sh` | общий детектор профиля для install/backup/diff |
| `scripts/hw-setup.sh` | udev, группы, `i2c-dev`, microcode, сервисы оборудования |
| `scripts/gen-monitors.sh` | генерация `monitors.lua` |

## Профили

| Профиль | Содержимое | Документация |
|---|---|---|
| `desktop` | пустой профиль: ядро уже десктопное | — |
| `laptop` | пакеты ноутбука/ASUS, `kbdbright`, `touchpad-toggle` | [`profiles/laptop/README.md`](../profiles/laptop/README.md) |
| `phone` | звонилка, модем, экранная клавиатура, питание, стрим на телефон | [`profiles/phone/README.md`](../profiles/phone/README.md) |

Правило: «когда ставить» решает ядро (`hw-detect.sh`, `install.sh`), «что
именно ставить» — профиль (`profiles/<имя>/`). Общий файл с классовым
вариантом остаётся в ядре, а перекрытие кладётся в `profiles/<имя>/config/`.

## Справочные срезы

`system/` — снимки старой машины (fstab, GRUB, cmdline, udev, plymouth, zram).
Установщик их не применяет: только читает отдельные файлы (`omegonel-fanctl`,
`zram-generator.conf` и т.п.). Не копируйте их на новое железо целиком.
Телефонные срезы (`81voltd`, ModemManager, logind, udev, RTC, polkit,
`touch2pointer.service`) — в `profiles/phone/system/`.

## Документация

* [`INSTALL.md`](INSTALL.md) — установка и флаги;
* [`HARDWARE.md`](HARDWARE.md) — любое железо, ноутбуки, ASUS;
* [`SYSTEM.md`](SYSTEM.md) — ядро, сервисы, питание;
* [`THEMING.md`](THEMING.md) — тема из одного источника;
* [`WAYBAR.md`](WAYBAR.md), [`QUICKSHELL.md`](QUICKSHELL.md) — панели и оверлеи;
* [`SESSION-RESTORE.md`](SESSION-RESTORE.md), [`SHUTDOWN.md`](SHUTDOWN.md),
  [`STREAMING.md`](STREAMING.md), [`FIREFOX.md`](FIREFOX.md),
  [`FREEZE.md`](FREEZE.md), [`KEYBINDS.md`](KEYBINDS.md),
  [`COMMANDS.md`](COMMANDS.md);
* телефон — [`profiles/phone/README.md`](../profiles/phone/README.md).

## Ветки

`main` — ядро + все профили, установщик самодостаточен. `laptop` и `kupfer` —
рабочие ветки профилей; изменения оттуда сливаются в `main`.