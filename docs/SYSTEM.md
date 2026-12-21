# Системная конфигурация

Здесь — не только dotfiles, но и то, что обычно живёт вне `$HOME`: железо,
ядро, загрузчик, монтирование, сервисы. Полные срезы старой машины лежат в
`system/`; установщик их **не применяет** — это справочные файлы.

## Целевое железо

Сборка универсальная: **десктоп или ноутбук**, **AMD / Intel / NVIDIA /
гибрид**, включая **ASUS ROG / TUF / Zephyrus**.

| Компонент | Как выбирается |
|---|---|
| CPU | `vendor_id` → `amd-ucode` или `intel-ucode` (+ `thermald`) |
| GPU | все карты из sysfs/lspci; AMD, Intel, NVIDIA или несколько |
| NVIDIA | `nvidia-open-dkms` для Turing+ (`PCI ID >= 1e00`), иначе `nvidia-dkms` |
| Гибрид | драйверы обеих карт, `nvidia-prime`, `switcheroo-control` |
| Прошивки | `linux-firmware-other` + вендорные `-amdgpu/-nvidia/-intel/...` |
| Ноутбук | батарея, `brightnessctl`, `power-profiles-daemon`, `bluez`, `iio-sensor-proxy` |
| ASUS | `asusctl`, `rog-control-center`, `supergfxctl` (AUR), `asusd`/`supergfxd` |
| Мониторы | генерируются в `~/.config/hypr/monitors.lua`; на ноутбуке `scale=auto` |
| Подсветка | опционально `--with-rgb` (OpenRGB) |
| Выключение | опционально `--with-shutdown` (оверлей, PWM, тихий boot) |

Установщик определяет вендоров сам: `hw-detect.sh` читает `DRIVER=` из
sysfs (`amdgpu`, `radeon`, `nvidia`, `nouveau`, `i915`, `xe`).

### Проверка

```bash
omegonel hardware
lspci -nnk | grep -A3 -E 'VGA|3D'
ls /sys/class/drm/card*/device/driver
omegonel gpu
gpu-link
glxinfo -B | grep -E 'OpenGL renderer|OpenGL version'
vulkaninfo --summary | grep -E 'GPU|driverName'
```

Ожидаемо:

```text
AMD:   OpenGL renderer ... (radeonsi, ..., LLVM ...), driverName = radv
Intel: OpenGL renderer ... (Mesa Intel ...), driverName = intel
NVIDIA: OpenGL renderer ... NVIDIA ..., nvidia-smi показывает карту
```

Подробно про ноутбуки и ASUS: [`HARDWARE.md`](HARDWARE.md).

## Старая машина (источник rice)

| Компонент | Значение |
|---|---|
| CPU | AMD Ryzen 5 4500 (6 ядер / 12 потоков) |
| GPU | NVIDIA GeForce RTX 3060 LHR (`GA106`) |
| Драйвер | `nvidia-open-dkms` |
| Монитор | `HDMI-A-1`, 1920×1080@60, scale 1 |
| Ядро | `linux` 7.2.14 |
| Загрузчик | GRUB, тема `CelesteGRUB` |

На NVIDIA в конфиге был `cursor.no_hardware_cursors = true` — это осталось
безвредным и для AMD. Секреты и машинные пути вынесены.

## Мониторы

`config/hypr/monitors.lua` — единственное место со списком мониторов.

* По умолчанию в репозитории лежит универсальный вариант:
  `output = ""`, `mode = "preferred"`, `position = "auto"`.
* На ноутбуке установщик пишет `scale = "auto"` (Hyprland считает по PPI),
  на десктопе — `scale = 1`.
* После первого входа выполните `omegonel monitors` — файл пересоберётся из
  `hyprctl monitors -j` с реальными именами (`DP-1`, `HDMI-A-1`, …), режимами,
  позициями, поворотом и scale.
* Старые `HDMI-A-1`/`DP-1` из прошлой машины в конфиг больше не зашиты.

## Ядро и загрузчик

Справочные срезы старой машины:

* `system/kernel-cmdline.txt`;
* `system/grub-default.txt`;
* `system/fstab.txt`.

Параметр `acpi_enforce_resources=lax` был нужен для SMBus/I2C и OpenRGB.
На новом железе включайте его только если действительно управляете
подсветкой через OpenRGB и понимаете риск.

С `--with-shutdown` установщик добавляет в командную строку ядра
`quiet loglevel=0 systemd.show_status=false rd.udev.log_level=0` и
пересобирает UKI/GRUB. Это убирает текст systemd и ядра с экрана загрузки и
выключения; параметры вступают в силу после перезагрузки. Повторно:

```bash
omegonel quiet-boot --status
omegonel quiet-boot --apply   # попросит пароль sudo
```

## Сервисы

Установщик ставит пакеты, но **не включает** чужие системные сервисы
автоматически. Свои сервисы и системные файлы omegonel настраивает только по
флагам (`--with-shutdown`, `--with-rgb`, `--with-autologin`). После установки
проверьте:

```bash
systemctl status NetworkManager
systemctl status sddm        # или ваш display manager
systemctl --user status pipewire wireplumber
```

Типовой набор:

* `NetworkManager` + `nm-applet`;
* `sddm` или другой DM;
* `pipewire`, `pipewire-pulse`, `wireplumber`;
* `bluetooth` (если нужен);
* `fstrim.timer`;
* `omegonel-fan-restore.service` — с `--with-shutdown`, выставляет
  `pwm*_enable=2` при каждой загрузке;
* `systemctl --user status omegonel-openrgb` — с `--with-rgb`, держит
  OpenRGB SDK-сервер готовым для плавного гашения подсветки;
* сервисы оборудования (включает `omegonel hardware --apply`):
  `power-profiles-daemon` (если нет `tlp`), `bluetooth`, `thermald` (Intel),
  `fstrim.timer`, `fwupd-refresh.timer`, `switcheroo-control` (гибрид),
  `asusd`/`supergfxd` (ASUS).

## Вход в систему

* Сессия: **Hyprland (Wayland)**.
* Автозапуск приложений — в `config/hypr/hyprland.lua`:
  Waybar, Quickshell (`desktop`), nm-applet, cliphist, polkit, awww,
  восстановление обоев, `tg-ws-proxy`, `hypr-session`, OpenRGB (если есть).
* `uwsm` и `sddm` можно использовать, но конфиг от них не зависит.

### Автологин SDDM + hyprlock

С `./install.sh --update --with-autologin` установщик создаёт
`/etc/sddm.conf.d/10-autologin.conf`:

```ini
[Autologin]
User=ваш-пользователь
Session=hyprland-uwsm.desktop   # или hyprland.desktop без uwsm
Relogin=false
```

SDDM входит в сессию без greeter, а `hyprland.lua`, увидев этот файл, запускает
`hyprlock` и держит сессию заблокированной до ввода пароля (проверка через
`/etc/pam.d/hyprlock`). Настройка вступает в силу после перезагрузки.

* `Relogin=false` — после выхода из сессии показывается обычный SDDM;
* файл системный, `--uninstall` удаляет его;
* без этого файла hyprlock при входе не запускается, чтобы не блокировать
  сессию после ручного входа через greeter;
* вход без пароля означает, что физический доступ защищён только hyprlock.

## Ввод

* Клавиатура: `us,ru`, переключение `Alt+Shift` (`grp:alt_shift_toggle`).
* Тачпад: `natural_scroll = false`, `tap_to_click = true`,
  `disable_while_typing = true`, прокрутка двумя пальцами.
* Жесты: три пальца влево/вправо — рабочие столы.
* Мышь: `sensitivity = 0.5`.
* Ноутбук: `XF86KbdBrightness*`, `XF86TouchpadToggle`, `XF86AudioMicMute`.
* Курсор: `Inscryption-Cursor`, если установлен; иначе `Adwaita`
  (проверяется в `hyprland.lua`). `cursor:enable_hyprcursor = false`:
  hyprcursor без явной темы может подхватить любую найденную тему, включая
  пустую, и сделать курсор прозрачным.

## Сеть и прокси

* `NetworkManager` + `nm-applet`.
* `tg-ws-proxy` (телефонный профиль) запускается через обёртку
  `~/.local/bin/tg-ws-proxy`. Обёртка использует `tg-ws-proxy-cli`
  (секрет/порт из `secrets.env`) или GUI/tray-сборку `tg-ws-proxy`
  (свой `~/.config/TgWsProxy/config.json`).
* `v2ray`, `warp-svc`, `zapret` — отдельные системные сервисы, в этот rice
  не входят.

## Печать

Функция `pprint` в `.zshrc` рассчитана на принтер `Canon_G3010`. На новом
железе замените имя принтера (`lpstat -p`) или удалите функцию — на работу
райса она не влияет.

* `pprint файл` — PDF растеризуется в PNG (600 dpi), офисные форматы
  (`docx`, `odt`, `xlsx`, `pptx`, …) сначала конвертируются в PDF через
  `soffice` (LibreOffice);
* `pprint clear` — прочистка печатающей головки через родной бэкенд Canon
  из `~/.local/share/pprint` (`cmdtocanonij3`, `cnijlgmon3-debug`, PPD,
  `lib/`). Без этого набора команда просто сообщает, чего не хватает.

## RGB и подсветка

* `OpenRGB` — опционально (`--with-rgb`).
* `i2c-tools` ставится всегда: он нужен `monbright` для яркости внешних
  мониторов по DDC/CI (`i2ctransfer`). Яркость встроенной панели ноутбука
  идёт через sysfs и работает без i2c.
* `devicetheming` синхронизирует цвет LED с акцентом темы.
* Калибровка из старой машины (`config/devicetheming/calibration.json`)
  **не копируется по умолчанию**: она привязана к конкретной плате/кулеру.
* На новой машине:

  ```bash
  devicetheming zones
  devicetheming calibrate
  ```

## Пакеты

* `packages/rice-deps.txt` — сам rice и общие зависимости (Wayland);
* `packages/rice-deps-hw*.txt` — железо, ноутбуки и ASUS (по детекту);
* `packages/rice-deps-power.txt` — `power-profiles-daemon`, если нет `tlp`;
* `packages/rice-deps-multilib.txt` — 32-битные драйверы;
* `packages/rice-deps-aur.txt` — AUR-пакеты, которые использует rice.

Личные приложения (игры, офис, мессенджеры, тяжёлые системные
мониторы и т.п.) в манифесты не входят — ставьте их отдельно.

Снимок текущей системы (железо, ядро, версии) пересобирается командой:

```bash
./scripts/collect-system.sh
```

## Что не в git

* обои и медиа (кроме `assets/wallpapers/AS03.png`);
* Steam-библиотека, игры, Proton-префиксы;
* `~/.ssh`, `~/.gnupg`, `.git-credentials`;
* `secrets.env`;
* кэши, логи, `__pycache__`.
