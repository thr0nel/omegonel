# Мобильный профиль (aarch64 / телефоны)

Rice умеет работать на телефоне с mainline-ядром (проверено на OnePlus 6T,
Arch Linux ARM + Hyprland 0.57). Мобильная ветка включается автоматически
при `uname -m` = `aarch64`/`arm64`.

## Что делает установщик на телефоне

* фильтрует пакеты, которых нет/они не нужны на aarch64:
  `linux`, `linux-headers`, `whisper-cpp`, `rfkill`, `sddm`, `uwsm`,
  `alsa-ucm-conf`, `sof-firmware`;
* добавляет `pipewire-jack`, чтобы pacman не спрашивал провайдера jack;
* **не меняет shell на zsh** (иначе не сработает автостарт Hyprland из
  `.bash_profile`); при этом терминалы запускают zsh явно
  (`shell /usr/bin/zsh` в kitty, `shell=` в foot) и Hyprland выставляет
  `SHELL=/usr/bin/zsh`, так что райсовый prompt и автодополнение работают;
* не ставит GPU/CPU-драйверы AMD/Intel/NVIDIA;
* `gen-monitors.sh` по умолчанию пишет `scale = 1.5` и `transform = 3`
  (переопределяется `OMEGONEL_MOBILE_TRANSFORM=0..7`);
* запускает `scripts/mobile-setup.sh` — автологин, `seatd`, `touch2pointer`.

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
* батарея `bq27411-0` (не `BAT*` — Waybar-модуль `battery` её не увидит).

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

## Экранная клавиатура (squeekboard)

По умолчанию на телефоне используется **squeekboard** из `extra` — системная
клавиатура Phosh, которая сама появляется при фокусе поля ввода и прячется,
когда фокус уходит (протокол `input-method-v2`, поддерживается Hyprland).

* пакет ставит сам `install.sh` (мобильная ветка);
* `install.sh` один раз выставляет раскладки:
  `gsettings set org.gnome.desktop.input-sources sources "[('xkb','us'),('xkb','ru')]"`
  (пустой список → клавиатура не рисуется, в логе `No system layout present`);
* `squeekboard` живёт как user-сервис `squeekboard.service` (`Restart=always`)
  и показывается сам, когда приложение запрашивает ввод (input-method-v2);
* **Volume Up** показывает/прячет `squeekboard` принудительно через D-Bus
  (`sm.puri.OSK0.SetVisible`) — не дожидаясь фокуса текстового поля.
  Одна клавиатура везде.

Ограничение: squeekboard вводит текст через input-method, поэтому там, где
приложение не запрашивает ввод (игры, Moonlight), клавиатура появится, но
нажатия никуда не уйдут. Для таких мест есть `wvkbd` (шлёт
`wl_virtual_keyboard`):

```ini
OSK=wvkbd   # в ~/.config/omegonel/mobile.conf
```

### Запасной вариант: wvkbd + Win

`wvkbd` из AUR не имеет Super в основном landscape-слое (только в special).
Соберите пропатченную версию (клавиша `Win` = sticky Super):

```bash
omegonel wvkbd-build
```

Открыть/закрыть клавиатуру: **Volume Up**. `Win` + клавиша = `Super` + клавиша
(например `Win`+`R` → rofi, `Win`+`Q` → терминал).

Скрипт: `scripts/build-wvkbd-mobile.sh` (пинованная v0.21, патч layout,
`make`, установка в `/usr/bin/wvkbd-mobintl`).

> Установка бинарника требует `sudo`: запускайте из терминала телефона или
> через `ssh -t`, чтобы sudo смог спросить пароль.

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
* **bootmac**: udev-правило для `hci0` перекрыто (`system/udev/`), потому что
  `bootmac` в `RUN+=` мог висеть до 3 минут и задерживать загрузку; MAC
  ставит `bootmac-bluetooth.service` с таймаутом 20 с;
* отключены `NetworkManager-wait-online.service` и `haveged.service`
  (загрузка и энтропия ядра).

## Стриминг игр с ПК

Steam-игры без эмуляции проще всего стримить с ПК (Sunshine + Moonlight).
Настройка хоста, пейринг, виртуальный выход под 19.5:9 и запуск через
`stream-pc` — в [STREAMING.md](STREAMING.md).
