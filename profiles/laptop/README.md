# Ноутбучный профиль

Включается, когда `hw-detect.sh` видит ноутбук (`hw_is_laptop`) или в системе
есть батарея (`/sys/class/power_supply/BAT*`). На десктопе профиль пустой:
общее ядро уже рассчитано на любую машину.

## Что лежит здесь

| Путь | Что |
|---|---|
| `packages/rice-deps-hw-laptop.txt` | датчики (трансформеры), Bluetooth |
| `packages/rice-deps-hw-asus.txt` | `asusctl`, `rog-control-center` (только ASUS-ноутбуки) |
| `packages/rice-deps-hw-asus-aur.txt` | `supergfxctl` для гибридной графики ASUS (AUR) |
| `local/bin/kbdbright` | подсветка клавиатуры (`XF86KbdBrightness*`) |
| `local/bin/touchpad-toggle` | тачпад вкл/выкл (`XF86TouchpadToggle`) |

Пакеты ставит ядро установщика (`install_hw_packages`), когда определит
ноутбук/Bluetooth/ASUS; списки берутся отсюда через `profile_file`.

## Что остаётся в ядре

Осознанно общее, потому что работает и на десктопе или нужно всем:

* `monbright` — яркость панели (sysfs) и внешних мониторов (DDC/CI);
* `config/waybar/scripts/battery.sh` и `power_profile.sh` — таблетки батареи и
  режима; на десктопе скрываются сами (`class=empty`);
* `omegonel power|battery` и `asusctl`-обвязка в `local/bin/omegonel`;
* `scripts/hw-detect.sh` / `hw-setup.sh` — детект и udev/группы/microcode;
* `local/bin/laptop` — SSH-доступ к ноутбуку (запускается с любой машины).

## ASUS

Ставится только когда DMI сообщает ASUSTeK **и** машина ноутбук: на десктопных
платах ASUS `asusctl` лишний. Управление:

```bash
omegonel power performance     # quiet | balanced | performance
omegonel battery limit 80      # лимит заряда
omegonel gpu-mode status       # Integrated/Hybrid/AsusMuxDgpu
omegonel kbd up                # подсветка клавиатуры
```

Профили, вентиляторы, Aura и гибридную графику смотрите в
[`docs/HARDWARE.md`](../../docs/HARDWARE.md).