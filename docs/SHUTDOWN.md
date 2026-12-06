# Кинематографичное выключение

Плавное выключение без текстовых логов: экран уходит в чёрный, RGB гаснет,
PWM-вентиляторы снижают обороты, и только после этого вызывается
`systemctl poweroff`.

```
экран  ─────────╮
RGB    ─────────┼──► чёрный экран ──► poweroff
кулеры ─────────╯
```

## Что происходит

1. **Оверлей экрана** — GTK3 + `gtk-layer-shell` рисует поверх всех окон и
   панелей чёрный прямоугольник и плавно повышает непрозрачность
   (`SCREEN_FADE`, по умолчанию 1.2 с). Оверлей остаётся на экране до
   фактического выключения.
2. **RGB** — `omegonel-rgb-fade` через OpenRGB SDK-сервер (127.0.0.1:6742)
   снимает текущий цвет устройств, плавно гасит его (`RGB_FADE_DURATION`,
   2.6 с) и умеет восстановить состояние при отмене.
3. **Вентиляторы** — root-helper `omegonel-fanctl` плавно снижает
   `pwm*` в `/sys/class/hwmon` (`FAN_FADE_DURATION`, 2.6 с). Если PWM-каналов
   нет, шаг просто пропускается.
4. **Пауза** `HOLD` (0.4 с), `hyprctl dispatch dpms off` (убирает курсор) и
   `systemctl poweroff`.

Суммарное время: `max(screen, rgb, fan) + hold` — около 3 секунд.

## Установка

```bash
./install.sh --with-shutdown            # оверлей + root helper + тихий boot
./install.sh --with-shutdown --with-rgb # ещё и плавное гашение подсветки
./install.sh --with-plymouth            # + чёрная тема Plymouth
```

`--with-plymouth` включает `--with-shutdown`. Флаги также доступны в меню
установщика → **Настройки установки**.

Что устанавливается:

| Путь | Назначение |
|---|---|
| `~/.local/bin/omegonel-shutdown` | оркестратор |
| `~/.local/bin/omegonel-fade` | GTK3 layer-shell оверлей |
| `~/.local/bin/omegonel-rgb-fade` | плавное гашение OpenRGB |
| `~/.config/omegonel/shutdown.conf` | тайминги (не перезаписывается) |
| `/usr/local/lib/omegonel/omegonel-fanctl` | root-helper PWM |
| `/etc/sudoers.d/omegonel-shutdown` | `NOPASSWD` только для `fade/stop/restore` |
| `/etc/systemd/system/omegonel-fan-restore.service` | `pwm*_enable=2` при загрузке |
| `~/.config/systemd/user/omegonel-openrgb.service` | SDK-сервер OpenRGB (с `--with-rgb`) |
| `/etc/kernel/cmdline` или GRUB | `quiet loglevel=0 systemd.show_status=false` |

Для оверлея нужны `gtk3`, `python-gobject`, `gtk-layer-shell` — они входят в
`packages/rice-deps.txt`.

## Команды

```bash
omegonel shutdown              # плавно выключить
omegonel shutdown --reboot     # плавно перезагрузить
omegonel shutdown --test       # прогнать анимацию и восстановить всё
omegonel shutdown --dry-run    # показать план
omegonel quiet-boot --status   # состояние тихого загрузчика
omegonel quiet-boot --apply    # применить параметры ядра (sudo)
```

`omegonel-shutdown` понимает также `--no-rgb`, `--no-fans`, `--screen-fade N`,
`--rgb-fade N`, `--fan-fade N`, `--hold N`, `--debug`.

Меню `wlogout` (`Super + обратный апостроф`) и центр управления Quickshell
вызывают `omegonel-shutdown`; если команда почему-то недоступна, они
откатываются к обычному `systemctl poweroff`/`reboot`.

## Настройки

`~/.config/omegonel/shutdown.conf`:

```bash
SCREEN_FADE=1.2
RGB_FADE_DURATION=2.6
FAN_FADE_DURATION=2.6
HOLD=0.4
RGB_ENABLED=1
FAN_ENABLED=1
OPENRGB_START_SERVER=1
OPENRGB_SERVER_TIMEOUT=2.5
POWEROFF_CMD="systemctl poweroff"
```

Установщик создаёт файл один раз и не перезаписывает его при обновлении.

## Безопасность

* Отмена (`Ctrl+C` в терминале или сигнал до `poweroff`) возвращает RGB и
  PWM в исходное состояние.
* `omegonel-fanctl` сохраняет `pwm*_enable`/`pwm` в `/run` и при прерывании
  восстанавливает их.
* `omegonel-fan-restore.service` при каждой загрузке выставляет
  `pwm*_enable=2` (автоматический режим контроллера), даже если предыдущее
  выключение было прервано.
* Sudoers-правило разрешает только `fade`, `stop`, `restore`; произвольный
  root-доступ оно не даёт.

## Тихий загрузчик

`scripts/quiet-shutdown.sh` добавляет в командную строку ядра:

```
quiet loglevel=0 systemd.show_status=false rd.udev.log_level=0
vt.global_cursor_default=0
```

и пересобирает UKI (`mkinitcpio -P`) или GRUB. Поддерживаются systemd-boot +
UKI (`/etc/kernel/cmdline`) и GRUB. Изменения вступают в силу после
перезагрузки; старый файл сохраняется как `.bak-omegonel-<дата>`.

`--with-plymouth` дополнительно ставит тему `omegonel-black`, добавляет hook
`plymouth` и параметр `splash`.

## Ограничения

* **PWM-вентиляторы** управляются только если железо отдаёт каналы в
  `/sys/class/hwmon`. На машине, где снимался rice, есть только `acpitz` и
  `k10temp`, поэтому шаг вентиляторов пропускается — это нормально.
* **На ноутбуках** PWM-шаг по умолчанию пропускается: каналы часто
  принадлежат EC/ASUS WMI, и запись может остановить вентилятор. Явно:
  `OMEGONEL_FAN_ALLOW_LAPTOP=1 omegonel-fanctl fade`.
* **OpenRGB SDK-сервер** при холодном старте ищет GPU около 4 секунд. Чтобы
  выключение не ждало, сервис `omegonel-openrgb.service` держит сервер
  готовым с момента входа. Если сервера нет, `OPENRGB_SERVER_TIMEOUT`
  ограничивает ожидание, а при неудаче RGB просто не трогается.
* Оверлей работает только в Hyprland-сессии. В TTY команда сразу вызывает
  штатный `poweroff`.
