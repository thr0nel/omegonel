# system/

Справочные срезы **старой машины** (NVIDIA RTX 3060, `/dev/sdc`, GRUB,
1920×1080). Установщик их не применяет.

Не копируйте `fstab.txt`, `grub-default.txt`, `kernel-cmdline.txt` на новое
железо без правки: UUID, разделы и параметры ядра там другие.

Телефонные срезы (`81voltd`, ModemManager, logind, udev, RTC, polkit) лежат
в `profiles/phone/system/` — они относятся к профилю, а не к этой машине.

Для любой новой машины (десктоп, ноутбук, ASUS):

* профиль железа — `omegonel hardware`;
* мониторы — `omegonel monitors`;
* драйверы и прошивки — установщик (`scripts/hw-detect.sh`);
* udev/группы/сервисы/microcode — `omegonel hardware --apply`;
* подсветка — `--with-rgb` и `devicetheming calibrate`;
* ноутбуки ASUS — `asusctl`, `rog-control-center`, `supergfxctl`,
  `omegonel battery`, `omegonel power` (см. `docs/HARDWARE.md`).
