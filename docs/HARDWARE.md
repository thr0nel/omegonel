# Любое железо и ноутбуки ASUS

Rice больше не привязан к одной машине. Установщик, Waybar, Hyprland и
команда `omegonel` определяют железо сами и включают только то, что нужно
конкретному компьютеру: десктопу, ноутбуку, гибридной графике, ASUS ROG/TUF.

## Что определяется

Профиль собирает `scripts/hw-detect.sh` (его же вызывает `omegonel hardware`):

| Параметр | Как определяется |
|---|---|
| форм-фактор | SMBIOS `chassis_type`, батарея `BAT*`, название модели |
| производитель | `sys_vendor` / `board_vendor` (ASUS, Lenovo, Dell, HP, ...) |
| CPU | `vendor_id` в `/proc/cpuinfo` → `amd` / `intel` |
| все GPU | `/sys/class/drm/card*/device` + `lspci`; не только первая карта |
| гибридная графика | две и более GPU у разных вендоров |
| панель ноутбука | `/sys/class/backlight` с приоритетом `amdgpu_bl*`, `intel_backlight`, `nvidia_*` |
| подсветка клавиатуры | `/sys/class/leds/*kbd_backlight*` |
| батарея | `/sys/class/power_supply/BAT*` |
| профиль питания | `/sys/firmware/acpi/platform_profile` |
| Bluetooth / Wi-Fi | sysfs, `lspci`, `lsusb` |
| PWM-вентиляторы | `hwmon/pwm*` без дисплейных сенсоров |

Посмотреть:

```bash
omegonel hardware            # человекочитаемо
omegonel hardware --json     # для скриптов
omegonel hardware --shell    # переменные HW_* для eval
```

## Что устанавливается

### CPU и прошивки

* AMD → `amd-ucode`, `linux-firmware-amd`, `linux-firmware-amdgpu`
  (плюс `linux-firmware-radeon` для старых карт на драйвере `radeon`);
* Intel → `intel-ucode`, `linux-firmware-intel`, `thermald`;
* Wi-Fi/Bluetooth → `linux-firmware-intel` / `-realtek` / `-atheros` /
  `-broadcom` / `-mediatek` по вендору адаптера;
* всегда → `linux-firmware-other`, `sof-firmware`, `alsa-ucm-conf`.

`linux-firmware` (метапакет со всеми вендорами) больше не ставится: на
машине оказываются только нужные прошивки.

### GPU

| Сценарий | Пакеты |
|---|---|
| AMD | `mesa`, `vulkan-radeon`, `xf86-video-amdgpu` |
| Intel | `mesa`, `vulkan-intel`, `intel-media-driver`, `libva-intel-driver` |
| NVIDIA Turing+ | `nvidia-open-dkms`, `nvidia-utils` |
| NVIDIA Kepler–Pascal | `nvidia-dkms`, `nvidia-utils` |
| гибрид iGPU + NVIDIA | драйверы обеих карт, `nvidia-prime`, `switcheroo-control` |

Открытый модуль выбирается по PCI ID: `>= 0x1e00` (Turing и новее) →
`nvidia-open-dkms`, иначе `nvidia-dkms`. Это покрывает старые ноутбуки с
GTX 900/10xx и новые RTX 40/50.

Для NVIDIA установщик создаёт `/etc/modprobe.d/omegonel-nvidia.conf`:

```text
options nvidia_drm modeset=1
```

`no_hardware_cursors` в Hyprland включается только при наличии NVIDIA;
на AMD/Intel остаётся аппаратный курсор.

### Ноутбуки

Дополнительно ставятся:

* `brightnessctl`, `upower`, `power-profiles-daemon`, `lm_sensors`;
* `iio-sensor-proxy` (датчики, автоповорот у трансформеров);
* `bluez`, `bluez-utils` (если есть Bluetooth);
* `fwupd` — обновление прошивок через `fwupdmgr`.

Яркость, батарея и тачпад работают без ручной настройки.

### ASUS

На ноутбуках ASUSTeK дополнительно:

* `asusctl` + `rog-control-center` — вентиляторы, профили, Aura, подсветка
  клавиатуры, лимит заряда;
* `supergfxctl` (AUR) — переключение iGPU/dGPU на гибридных моделях;
* включаются `asusd.service` и `supergfxd.service`.

В Waybar на ноутбуке появляется таблетка режима: **тихий / баланс /
производительный**. ЛКМ открывает меню, ПКМ и колесо переключают по кругу.
На десктопе таблетка скрыта.

```bash
omegonel power status          # platform_profile + power-profiles-daemon
omegonel power performance     # quiet | balanced | performance
omegonel battery status        # заряд, лимит, профиль
omegonel battery limit 80      # ограничить заряд 80% (если поддерживается)
omegonel battery limit off     # снять лимит
omegonel gpu-mode status       # supergfxctl: Integrated/Hybrid/AsusMuxDgpu
omegonel kbd up                # подсветка клавиатуры
```

GUI: `rog-control-center`.

## Яркость: панель и внешний монитор

`monbright` теперь универсальный:

1. встроенная панель — sysfs `/sys/class/backlight/*`;
   если нет прав, пробует `brightnessctl`, затем logind (`busctl`);
2. внешний монитор — DDC/CI через `i2ctransfer`; шина ищется по EDID,
   а не по номеру, поэтому работает на NVIDIA, AMD и Intel.

```bash
monbright                 # текущая яркость
monbright set 80
monbright up 5
monbright list            # панели + найденные DDC/CI-шины
monbright external get    # только внешний монитор
monbright internal get    # только панель ноутбука
```

Переменные:

| Переменная | Значение |
|---|---|
| `MONBRIGHT_BACKEND` | `internal`, `external`, `auto` |
| `MONBRIGHT_DEVICE` | конкретная панель, например `amdgpu_bl0` |
| `MONBRIGHT_BUS` | конкретная шина i2c, например `1` |

Клавиши `XF86MonBrightnessUp/Down` в Hyprland вызывают `monbright`.

## Клавиатура и тачпад

| Клавиша | Действие |
|---|---|
| `XF86KbdBrightnessUp/Down` | `kbdbright up/down` |
| `XF86KbdLightOnOff` | `kbdbright toggle` |
| `XF86TouchpadToggle` | `touchpad-toggle` |
| `XF86AudioMicMute` | mute микрофона |

Три пальца влево/вправо переключают рабочие столы (Hyprland `gestures`).

## Системная адаптация

`scripts/hw-setup.sh` вызывается установщиком (шаг «Адаптация под железо»)
и вручную:

```bash
omegonel hardware --apply
```

Что делает:

* добавляет пользователя в `video`, `input`, `i2c`, `audio`;
* ставит `/etc/udev/rules.d/90-omegonel-hardware.rules` — яркость панели и
  подсветка клавиатуры для группы `video`, `uaccess` для `/dev/i2c-*`;
* включает `i2c-dev` через `/etc/modules-load.d/`;
* создаёт `/etc/modprobe.d/omegonel-nvidia.conf` при NVIDIA;
* добавляет `microcode` в `HOOKS` `mkinitcpio` и пересобирает initramfs,
  если пакет microcode уже установлен;
* включает `power-profiles-daemon` (если нет `tlp`), `bluetooth`,
  `thermald` (Intel), `fstrim.timer`, `fwupd-refresh.timer`,
  `switcheroo-control` (гибрид), `asusd`/`supergfxd` (ASUS).

Пропустить шаг: `./install.sh --no-hw` или
`omegonel hardware --apply --no-initramfs`.

## Диагностика

```bash
omegonel doctor
omegonel hardware
monbright list
kbdbright list
omegonel battery status
omegonel power status
systemctl status asusd supergfxd
lsmod | grep -E 'i2c_dev|nvidia|amdgpu|i915'
```

Типовые проблемы:

* **нет яркости** — пользователь не в группе `video`, не перелогинился,
  или нет `/sys/class/backlight` (редкий драйвер). Проверьте
  `ls /sys/class/backlight` и `monbright list`.
* **внешний монитор не отвечает** — нет `i2c-dev`, пользователь не в
  группе `i2c`, монитор не поддерживает DDC/CI. Задайте `MONBRIGHT_BUS=1`.
* **NVIDIA Wayland чёрный экран** — проверьте
  `cat /sys/module/nvidia_drm/parameters/modeset` (должно быть `Y`);
  при необходимости перезагрузитесь после установки.
* **ASUS: не работают Fn-клавиши** — `systemctl status asusd`, затем
  `asusctl -h`; на гибридных моделях проверьте `supergfxctl -g`.
* **не применяется лимит заряда** — не все модели ASUS отдают
  `charge_control_end_threshold`; смотрите `omegonel battery status`.
