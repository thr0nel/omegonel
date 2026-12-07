# Зависания и hard lockup

Если система замирает до кнопки Reset, а в журнале нет `panic`, `Oops`, `MCE`,
`OOM-kill` или ошибок диска — это похоже на платформенный hard lockup
(CPU/SoC/память/питание), а не на сбой софта.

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
