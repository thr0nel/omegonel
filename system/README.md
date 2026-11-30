# system/

Справочные срезы **старой машины** (NVIDIA RTX 3060, `/dev/sdc`, GRUB,
1920×1080). Установщик их не применяет.

Не копируйте `fstab.txt`, `grub-default.txt`, `kernel-cmdline.txt` на новое
железо без правки: UUID, разделы и параметры ядра там другие.

Для новой AMD-машины:

* мониторы — `omegonel monitors`;
* драйверы — установщик / `packages/rice-deps.txt`;
* подсветка — `--with-rgb` и `devicetheming calibrate`;
* сервисы — `systemctl` вручную (см. `docs/SYSTEM.md`).
