# Мобильный профиль (aarch64 / телефоны)

Rice умеет работать на телефоне с mainline-ядром (проверено на OnePlus 6T,
Arch Linux ARM + Hyprland 0.57). Профиль включается автоматически при
`uname -m` = `aarch64`/`arm64`; ядро rice (тема, Waybar, Quickshell, команды)
остаётся общим.

Всё телефонное лежит в `profiles/phone/`:

| Путь | Что |
|---|---|
| `profile.sh` | хуки установщика: фильтр пакетов, отказ от GPU-драйверов, донастройка |
| `config/` | оверлей на `~/.config`: `quickshell/dialer`, `weston`, лёгкий `waybar/config.jsonc`, user-юниты, `hypridle.conf` |
| `local/bin/` | звонилка, модем, OSK, Power, стрим (`stream-pc`) |
| `system/` | root-часть: `81voltd`, ModemManager, logind, udev, polkit, RTC, sysctl/journald/NetworkManager, `kupfer-perf.service` |
| `scripts/` | `mobile-setup.sh`, `kupfer-perf.sh`, `kupfer-audit.sh`, `build-wvkbd-mobile.sh`, `kupfer-rtc-sync.sh` |

## Что делает установщик на телефоне

* фильтрует пакеты, которых нет/они не нужны на aarch64:
  `linux`, `linux-headers`, `whisper-cpp`, `rfkill`, `sddm`, `uwsm`,
  `alsa-ucm-conf`, `sof-firmware`, а также десктопные `hyprlock`, `dunst`,
  `cava`, `foot` и AUR `mpvpaper-git`;
* выключает по умолчанию live-субтитры (`OMEGONEL_LYRICS_ASR=0`): whisper.cpp
  на 6 потоках сильно греет телефон; включает обратно `--with-lyrics-asr`;
* добавляет `pipewire-jack`, чтобы pacman не спрашивал провайдера jack;
* **не меняет shell на zsh** (иначе не сработает автостарт Hyprland из
  `.bash_profile`); при этом терминалы запускают zsh явно
  (`shell /usr/bin/zsh` в kitty, `shell=` в foot) и Hyprland выставляет
  `SHELL=/usr/bin/zsh`, так что райсовый prompt и автодополнение работают;
* не ставит GPU/CPU-драйверы AMD/Intel/NVIDIA;
* `gen-monitors.sh` по умолчанию пишет `scale = 1.5` и `transform = 3`
  (переопределяется `OMEGONEL_MOBILE_TRANSFORM=0..7`);
* запускает `profiles/phone/scripts/mobile-setup.sh` — автологин, `seatd`, `touch2pointer`.

## Ручные шаги

1. Экранная клавиатура — `squeekboard`, ставится установщиком (`extra`).
   Запасной вариант: собрать `wvkbd` (нет в официальных репозиториях):
   ```bash
   git clone https://aur.archlinux.org/wvkbd.git
   cd wvkbd && makepkg -si
   ```
2. Проверить `touch2pointer`:
   ```bash
   systemctl status touch2pointer
   journalctl -u touch2pointer -n 30
   ```
3. Если палец/курсор ходит не в ту сторону — поправить `INVERT_X`/`INVERT_Y`
   или `SCREEN_W`/`SCREEN_H` в `/usr/local/bin/touch2pointer.py` и
   `systemctl restart touch2pointer`.

## OnePlus 6T (sdm845-fajita)

* панель `DSI-1`, 1080×2340, `transform = 3`, `scale = 1.5`;
* тач `Synaptics S3706B` (`rmi4`), устройство `/dev/input/event5`;
* Wi-Fi `ath10k_snoc` (QCA6174), Bluetooth `btqca`/`hci_uart`;
* батарея: узел называется `bq27411-0` (не `BAT*`), но чип отчитывается
  DeviceType `0x0541` (BQ27541), а штатный модуль `bq27xxx_battery` в
  `linux-sdm845 7.1.0-1` читает его как BQ27411 и отдаёт мусор
  (`capacity=65535`, 65.5 В, −273°C). На kupfer установлен пересобранный
  модуль с автоопределением типа (`check_device_type` из mainline):
  исходники, готовые модули и бэкап оригиналов — в `~/storage/bq27fix/`
  (`README.txt`). После обновления пакета ядра модуль нужно пересобрать.

## Универсальность (любой телефон)

- `touch2pointer` сам находит touchscreen по возможностям
  (`ABS_MT_POSITION_X/Y` + `BTN_TOUCH`), а логический размер и `transform`
  берёт из `hyprctl monitors -j` — имя модели не важно.
- Маппинг по умолчанию: `ROTATE=1` (частый landscape). Если курсор попадает
  не в точку касания — откалибруйте:
  ```bash
  omegonel touch-calibrate
  ```
  Скрипт попросит коснуться трёх углов (левый верх, правый верх, левый низ)
  и запишет affine-маппинг в `~/.config/omegonel/touch.conf`.
- `transform`/`scale` монитора переопределяются в
  `~/.config/omegonel/mobile.conf` (`TRANSFORM=0..7`, `SCALE=1.5`);
  пересобрать: `omegonel monitors`.
- Батарея: Waybar ищет любой `/sys/class/power_supply/*` с `capacity`
  и нормализует 0..100 / 1000 / 10000 / 100000.

## Экранная клавиатура (wvkbd + Win)

По умолчанию — кастомная сборка `wvkbd` (`~/.local/bin/wvkbd-mobintl`),
которую собирает `profiles/phone/scripts/build-wvkbd-mobile.sh`: верхний ряд
`CTRL ESC ⇥ ↑ ↓ ← → Home`, цифровой ряд, высота 340 px в landscape,
кнопка 🌐 переключает English ↔ Русский (отдельные слои символов для обоих
языков), `Win` в верхнем ряду — залипающий `Super`: `Win`+`Q` → терминал
и т.п. Volume Up показывает и прячет её.

```bash
omegonel wvkbd-build   # пересобрать (sudo нужен только если не хватает зависимостей)
```

### Альтернатива: squeekboard

```bash
pacman -S squeekboard
```

и в `~/.config/omegonel/mobile.conf`:

```ini
OSK=squeekboard
```

Volume Up будет переключать видимость squeekboard через D-Bus
(`sm.puri.OSK0.SetVisible`), юнит `squeekboard.service` поднимается по
требованию. Ограничение: squeekboard вводит текст через input-method, поэтому
в играх и в стриме Moonlight нажатия не дойдут — там нужен wvkbd.

## Сон и кнопка Power

* короткое нажатие **Power** → `s2idle`-сон; нажатие, которым телефон
  разбудили, не отправляет его в сон повторно;
* обработчик — user-сервис `powerkey.service`
  (`~/.local/bin/powerkey-daemon.py`): читает `/dev/input/event0` (пользователь
  в группе `input`) и отличает пробуждение по расхождению `CLOCK_BOOTTIME`
  и `CLOCK_MONOTONIC` — поэтому не зависит от `systemctl suspend`, который
  возвращается ещё до реального сна;
* `systemd 262` не читает хуки из `/etc/systemd/system-sleep/`, поэтому
  старый sleep-хук больше не используется;
* **SUPER + Tab** — явный сон (`~/.local/bin/power-sleep.sh`).

## Питание и память

`mobile-setup.sh` настраивает телефон «на батарейку»:

* **zram** (`zram-generator`, zstd, `min(ram/2, 4G)`) — сжатый swap в RAM:
  спасает от OOM при тяжёлом Firefox, не изнашивая UFS. Плюс
  `vm.swappiness=100`, `vm.page-cluster=0` (`system/sysctl.d/99-zram.conf`);
* **быстрый сон**: `InhibitDelayMaxSec=1` в logind — Power отправляет в сон
  за ~1 с, а не 3–4 с, пока NetworkManager/ModemManager/UPower отпускают
  delay-инхибиторы;
* **bootmac**: udev-правило для `hci0` перекрыто (`profiles/phone/system/udev/`),
  потому что `bootmac` в `RUN+=` мог висеть до 3 минут и задерживать загрузку;
  MAC ставит `bootmac-bluetooth.service` с таймаутом 20 с;
* отключены `NetworkManager-wait-online.service` и `haveged.service`
  (загрузка и энтропия ядра).

## Оптимизация применяется автоматически

Всё, что можно сделать без ручных действий, `mobile-setup.sh` ставит и
включает сам при установке профиля `phone`:

* **CPU**: `schedutil` + `energy_performance_preference=balance_power`;
  **GPU/шины**: devfreq `simple_ondemand`. Применяет `kupfer-perf.service`
  (`/usr/local/bin/kupfer-perf.sh`) при загрузке; повторно —
  `omegonel perf` (через `sudo`, идемпотентно);
* **ядро** (`/etc/sysctl.d/99-kupfer-perf.conf`): реже сброс грязных страниц
  на UFS (`dirty_writeback_centisecs=3000`, `laptop_mode=5`), включена
  автогруппировка планировщика;
* **журнал** (`/etc/systemd/journald.conf.d/10-kupfer.conf`): только в RAM
  (`Storage=volatile`, лимит 24M) — меньше записи на флеш;
* **Wi-Fi**: `wifi.powersave = 3` через
  `/etc/NetworkManager/conf.d/99-kupfer-powersave.conf`;
* **лишние сервисы** отключаются, только если установлены: `cups.*`,
  `avahi-daemon.*`, `packagekit`, `fwupd`, `fwupd-refresh.timer`;
  `sshd`, `NetworkManager`, `wpa_supplicant`, `seatd`, `upower`, `dbus`,
  `ModemManager` не трогаются;
* **rice**: на телефоне Hyprland без blur/shadow/анимаций с `vfr`
  (`is_mobile` в `hyprland.lua`), не запускаются `nm-applet` и `openrgb`;
  оверлей `config/waybar/config.jsonc` — без `mpris`/`power-profiles-daemon`,
  `sysinfo` и `battery` опрашиваются реже (5 и 60 с); `lang.py` опрашивает
  раскладку раз в секунду;
  `SysinfoOverlay` (Quickshell) не запускает bash, пока таблетка свёрнута.

Проверить, что реально потребляет ресурсы, можно без root:

```bash
omegonel perf --audit
```

Скрипт покажет топ CPU/RSS, упавшие юниты, включённые сервисы, governor/EPP,
devfreq, температуры, размер журнала, sysctl, Wi-Fi power save, живые опции
Hyprland (`blur`, `shadow`, `animations`, `vfr`) и время загрузки.

## Стриминг игр с ПК

Steam-игры без эмуляции проще всего стримить с ПК (Sunshine + Moonlight).
Настройка хоста, пейринг, виртуальный выход под 19.5:9 и запуск через
`stream-pc` — в [STREAMING.md](../docs/STREAMING.md).
