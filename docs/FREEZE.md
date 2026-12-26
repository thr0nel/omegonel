# Зависания и hard lockup

Если система замирает до кнопки Reset, а в журнале нет `panic`, `Oops`, `MCE`,
`OOM-kill` или ошибок диска — это похоже на платформенный hard lockup
(CPU/SoC/память/питание), а не на сбой софта.

## Сначала исключи NVIDIA `Flip event timeout`

Если в `dmesg` / `~/gpu-hangs/*.log` есть строки

```
[drm:nv_drm_atomic_commit [nvidia_drm]] *ERROR* ... Flip event timeout on head 0
nv_flip == NULL
WARNING: nvidia-drm/nvidia-drm-crtc.h:371 at __nv_drm_handle_flip_event
```

это не hard lockup и не память, а известный регресс открытого модуля NVIDIA
620.x (NVIDIA/open-gpu-kernel-modules#1553, #1361): блокирующий atomic commit
держит `connection_mutex` и ждёт flip-событие, а event-тред NVKMS и
`content_protection_event_work` сходятся на `mode_config.mutex`. Через 3 с
commit сдаётся и печатает timeout + WARN; картинка замирает на несколько секунд
или не восстанавливается. Ловится на старте сессии (Hyprland/Aquamarine), при
смене режима/DPMS, при закрытии окна или краше mpvpaper/vesktop (их segfault
рядом — следствие, а не причина).

Апстрим-фикс — NVIDIA/open-gpu-kernel-modules#1572 (коммит `98fbf975`), в
`nvidia-open-dkms 620.70.06-1` его нет.

Локальное исправление (2026-12-26): модули `nvidia*` пересобраны из
`/usr/src/nvidia-620.70.06` с патчем #1572 под ядра `7.3.11-arch1-2` и
`6.18.71-2-lts`, подписаны ключом DKMS и установлены в
`/usr/lib/modules/<kver>/updates/dkms/`. Оригинальные модули сохранены в
`/usr/local/share/nvidia-1572-stock/<kver>/`, патч — в
`/usr/local/share/nvidia-1572/pr1572.patch`. Проверка после перезагрузки:

```bash
modinfo -F srcversion nvidia_drm                    # 926097CB8A055EF68204712
journalctl -k -b | grep -c 'Flip event timeout'     # ожидается 0
```

`nvidia_modeset.opportunistic_flip_sync=0` — ненадёжный обход (частично
помогает, на multi-display не работает); полагаться на него не стоит.

Откат: скопировать файлы из `/usr/local/share/nvidia-1572-stock/<kver>/`
обратно в `/usr/lib/modules/<kver>/updates/dkms/` и выполнить `depmod <kver>`.
Обновление `nvidia-open-dkms` или ядра перезапишет модули DKMS-сборкой без
патча — тогда проверь, вошёл ли #1572 в новую версию, и при необходимости
пересобери с патчем.

## Подготовка

Чтобы следующее зависание оставило следы, заранее включите:

- crash-настройки ядра — `/etc/sysctl.d/99-hardlockup-crash.conf`:

  ```ini
  kernel.hardlockup_panic = 1
  kernel.softlockup_panic = 1
  kernel.panic_on_oops = 1
  kernel.panic = 10
  kernel.sysrq = 1
  ```

- pstore в командной строке ядра: `efi_pstore.pstore_disable=0`, затем
  `systemctl enable --now systemd-pstore`;
- при использовании UKI пересоберите образ (`mkinitcpio -P` или аналог);
- временный обход глубоких C-state: `processor.max_cstate=1` в cmdline.

После перезагрузки проверьте:

```bash
cat /proc/cmdline | grep -o 'efi_pstore[^ ]*\|processor[^ ]*'
cat /sys/module/efi_pstore/parameters/pstore_disable   # должно быть N
```

## После зависания

Запустите `freeze-report` — он соберёт reset reason, хвост журнала предыдущей
загрузки, содержимое pstore, cmdline и датчики:

```bash
freeze-report
```

Отчёт сохраняется в `~/freeze-report-YYYYMMDD-HHMMSS.txt`. Ключевые места:

- `Previous system reset reason` — сброс кнопкой или штатный reboot;
- pstore — была ли паника (пустой pstore = лок был глубже NMI);
- последние строки предыдущей загрузки — обрыв на середине строки типичен для
  hard lockup;
- `clocksource: Watchdog remote CPU ... read timed out` при загрузке — частый
  спутник таких зависаний на AMD Ryzen.

## Что проверять дальше

1. BIOS/AGESA: обновить прошивку и выставить рекомендованные настройки
   питания (`Power Supply Idle Control = Typical Current Idle`, при
   необходимости `Global C-State Control = Disabled`).
2. Память: MemTest86+ на 2–4 прохода, проверить XMP/DOCP.
3. Диски: `smartctl -a` по всем накопителям, следить за pending/offline
   sectors.
4. Питание: блок питания, кабели, температура VRM.
5. Ядро: проверить свежее стабильное ядро и LTS как запасной вариант.

Если pstore пуст даже с `hardlockup_panic=1`, значит не сработал NMI watchdog —
дальше только BIOS/железо и memtest.
