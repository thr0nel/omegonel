# Система

## Куда ставится эта сборка

Сборка обновлена под **новое железо с AMD GPU**:

* Arch Linux;
* AMD CPU + `amd-ucode`;
* AMD Radeon (`amdgpu`, Mesa/RADV);
* мониторы определяются автоматически (`omegonel monitors`);
* подсветка OpenRGB — опционально (`--with-rgb`).

Установщик не применяет `fstab.txt`, `grub-default.txt` и
`kernel-cmdline.txt`: это справочные срезы старой машины.

## Старая машина (источник rice)

### ОС

    NAME="Arch Linux"
    PRETTY_NAME="Arch Linux"
    ID=arch
    BUILD_ID=rolling

### Железо

```text
CPU: AMD Ryzen 5 4500 6-Core Processor
Ядра: 12
RAM: 15Gi
GPU: NVIDIA GeForce RTX 3060 Lite Hash Rate [10de:2504]
```

### Ядро

```text
Linux Thronel 7.2.14-arch1-1
```

### Версии

```text
Hyprland: 0.57.1
Waybar:   0.15.0
Quickshell: 0.3.2
Python:   3.14.9
```

### Мониторы (на момент снятия)

```text
HDMI-A-1  1920x1080@60.00000  scale=1  pos=0,0
```

### Рабочие столы

```text
ws 1 на HDMI-A-1
ws 2 на HDMI-A-1
ws 3 на HDMI-A-1
ws 4 на HDMI-A-1
```

> На новой машине эти значения не используются: `monitors.lua` генерируется
> заново, драйверы выбираются по вендору GPU.
