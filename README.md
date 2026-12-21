# Ωonel

Персональный rice для **Arch Linux + Hyprland (Wayland)**: Waybar, Quickshell,
тема «под обои», восстановление окон после перезагрузки, кастомные команды и
установщик в стиле caelestia/end-4.

Сборка универсальная: работает на **десктопе и ноутбуке**, с **AMD, Intel,
NVIDIA и гибридной графикой**, включая **ASUS ROG / TUF / Zephyrus**.
Установщик сам определяет CPU, все GPU, панель, батарею, Wi-Fi и
подбирает драйверы, прошивки и сервисы.

![Пример настройки райса](Rice.png)

---

## Быстрая установка

```bash
# 1. Зависимости установщика
sudo pacman -S --needed git rsync base-devel

# 2. Клонировать репозиторий или обновить уже существующий клон
if [[ -d ~/storage/omegonel/.git ]]; then
    git -C ~/storage/omegonel pull --ff-only
else
    git clone https://github.com/thr0nel/omegonel.git ~/storage/omegonel
fi

# 3. Запустить интерактивный установщик
cd ~/storage/omegonel
./install.sh
```

Если это git-клон, `install.sh` перед стартом сам делает
`git pull --ff-only` и перезапускается с новой версией. Локальные изменения
и локальные коммиты он не трогает — в этом случае обновитесь вручную.
Отключить автообновление: `--no-self-update`.

Установщик:

* выводит ASCII-логотип из `thronel/new.txt` и интерактивное меню режимов;
* показывает один общий прогресс-бар, а подробный вывод пишет в
  `/tmp/omegonel_install_<пользователь>.log` — терминал остаётся чистым;
* сам определяет CPU, все GPU (AMD/Intel/NVIDIA), ноутбук/десктоп,
  Wi-Fi/Bluetooth и ASUS, ставит официальные пакеты, драйверы и AUR;
* адаптирует систему под железо: udev/группы для яркости и подсветки,
  `i2c-dev`, `nvidia_drm.modeset=1`, microcode в initramfs, сервисы
  питания/Bluetooth/ASUS;
* **выбирает файловый менеджер и редактор**: Yazi/Nvim с конфигом rice,
  Dolphin, Nautilus, Thunar, PCManFM, VS Code, Zed, Helix, Kate, Emacs
  (или «не устанавливать»);
* ставит `zsh`, `starship` и `fastfetch` и делает zsh оболочкой входа —
  промт и приветствие работают сразу, без ручной настройки;
* делает резервную копию старых конфигов в `~/.config-backups/omegonel-ДАТА/`;
* сначала ставит общее ядро, потом оверлей профиля (`profiles/<имя>/`):
  конфиги, команды и юниты ноутбука/телефона появляются только там, где нужны;
* подставляет ваш `$HOME` вместо `/home/thronel`;
* выносит секреты в `~/.config/omegonel/secrets.env` (chmod 600);
* генерирует `~/.config/hypr/monitors.lua` под ваши мониторы;
* ставит обои `AS03.png`, пересобирает тему и предлагает перезагрузку.

Меню (запуск без аргументов):

* **Полная установка — Yes for all** — пакеты + конфиги без вопросов;
* **Полная установка — с подтверждениями** — спрашивает перед группами пакетов;
* **Только конфиги** — если пакеты уже стоят;
* **Обновить конфиги** — сначала сам делает `git pull --ff-only`, пакеты не трогает;
* **Dry-run**, **восстановление из бэкапа**, **бэкап**, **диагностика**,
  **настройки** (файловый менеджер, редактор, `--with-rgb`, `--with-shutdown`,
  `--with-plymouth`, `--with-autologin`, `--no-chsh`, `--clean`, `--verbose`)
  и **выход**.

Флаги сохранены для автоматизации:

```bash
./install.sh --no-packages   # только конфиги
./install.sh --yes           # без вопросов
./install.sh --dry-run       # посмотреть план
./install.sh --update        # git pull + конфиги, без пакетов
./install.sh --with-rgb      # OpenRGB + калибровка подсветки
./install.sh --with-runecast # RuneCast: руны на рабочем столе + автозапуск
./install.sh --with-shutdown # плавное выключение + тихий boot
./install.sh --with-plymouth # чёрный экран загрузки (Plymouth)
./install.sh --with-autologin # автологин SDDM + hyprlock после входа
./install.sh --no-lyrics-asr # без модели live-субтитров (≈57 МБ)
./install.sh --no-hw         # не трогать udev/группы/сервисы оборудования
./install.sh --profile=phone # профиль железа: desktop|laptop|phone
./install.sh --file-manager=dolphin  # yazi|dolphin|nautilus|thunar|pcmanfm|none
./install.sh --editor=code           # nvim|code|zed|helix|kate|emacs|none
./install.sh --no-chsh       # не делать zsh оболочкой входа
./install.sh --uninstall     # восстановить из резервной копии
./install.sh --no-self-update # не делать git pull перед установкой
```

Лог установки: `/tmp/omegonel_install_$USER.log` (у каждого пользователя свой).

---

## Что внутри

| Компонент | Что настроено |
|---|---|
| **Hyprland** | Lua-конфиг, мониторы, правила окон, анимации, автозапуск |
| **Waybar** | «таблетки» по 28 px: нагрузка CPU/GPU, часы, раскладка, уведомления, рабочие столы, плеер, громкость и круглая кнопка центра управления `󰮫` |
| **Quickshell** | Единый `desktop`: уведомления и история, OSD громкости, календарь, центр управления (сеть, яркость, вывод звука, питание), таблетки нагрузки/раскладки, субтитры музыки + выбор обоев (картинки и видео) |
| **Яркость** | `monbright` — панель ноутбука через sysfs и внешние мониторы по DDC/CI; ползунок в Waybar и клавиши `XF86MonBrightness*` |
| **Ноутбук** | батарея и режим **тихий/баланс/производительный** в Waybar, `power-profiles-daemon`, подсветка клавиатуры, тачпад, жесты, `XF86*`-клавиши |
| **Профили** | `desktop` / `laptop` / `phone`: установщик сам определяет класс машины и кладёт оверлей `profiles/<имя>/` поверх общего ядра |
| **ASUS** | `asusctl`/`rog-control-center`, `supergfxctl`, `asusd`, лимит заряда, профили, Aura |
| **Тема** | Единый `theme.jsonc` → Waybar, foot, kitty, starship, cava, fastfetch, dunst, Neovim, подсветка железа |
| **Сессия** | `hypr-session`: watcher, снимок окон и фоновых процессов, вопрос при входе и восстановление после ребута |
| **Выключение** | `omegonel-shutdown`: плавное затемнение экрана, гашение RGB и PWM-кулеров, тихий boot (`--with-shutdown`) |
| **Автологин** | SDDM входит в Hyprland без экрана логина, сессию сразу блокирует hyprlock (`--with-autologin`) |
| **Терминалы** | kitty и foot |
| **Файлы и редактор** | выбор в установщике: Yazi, Dolphin, Nautilus, Thunar, PCManFM и Neovim, VS Code, Zed, Helix, Kate, Emacs |
| **GPU** | все карты сразу, гибридная графика, NVIDIA open/dkms по поколению; мониторинг, PCIe-линк, watcher ошибок |
| **Прочее** | rofi, dunst, wlogout, cava, yazi, neovim (LazyVim), zsh + starship |
| **RuneCast** | опционально: сетка рун поверх любых окон (PySide6, Win+D) + поле рун на новой вкладке/окнах Firefox |

---

## RuneCast (опционально)

Установщик спрашивает, **включать ли RuneCast** — сетку рун поверх любых окон
и запуск программ по нарисованному рисунку. При согласии он копирует приложение
в `~/.local/share/runecast`, создаёт venv, ставит PySide6, добавляет меню,
автозапуск и биндинги **Win+D** (сетка) / **Win+Shift+D** (настройки)
в `~/.config/hypr/hyprland.lua` (с резервной копией).

```bash
./install.sh                          # спросит про RuneCast
./install.sh --with-runecast          # только настольный RuneCast
./install.sh --with-runecast-firefox  # RuneCast + расширение Firefox
./install.sh --yes                    # без RuneCast, если флаг не указан
```

Фон сетки прозрачный — сквозь неё видны окна; затемнение регулируется в настройках.
Поле **«Спец. workspace»** (например `runecast`) выносит сетку на
`special:runecast` поверх всех окон; окна под ней видны (в этом rice их размывает
`blur.special`). Если поле пустое — сетка на обычном текущем столе.

Подробности, скриншоты и отдельный установщик — в
[runecast/README.md](runecast/README.md).
Убрать автозапуск, меню, биндинги и расширение Firefox:
`~/.local/share/runecast/uninstall.sh`.

Проект также живёт отдельным репозиторием:
<https://github.com/thr0nel/runecast> — его можно поставить независимо от rice.

### RuneCast для Firefox

В `runecast/firefox/` лежит расширение, которое открывает то же поле рун
на **новой вкладке и в новых окнах Firefox**. Руны и команды берутся из общего
`~/.config/RuneCast/config.json`, а запуск идёт через native messaging host.

```bash
./install.sh --with-runecast-firefox
# или отдельно:
runecast/firefox/install.sh
```

Расширение ставится как временный add-on при каждом старте Firefox через
launcher `firefox` (ярлык, `Super+B`, `firefox` в PATH). Прямой запуск
`/usr/bin/firefox` обходит launcher. Подробности, ограничения и скриншоты —
в [runecast/firefox/README.md](runecast/firefox/README.md).

---

## GPU, ноутбуки и ASUS

Установщик определяет **все** видеокарты, а не только первую:

* AMD → `mesa`, `vulkan-radeon`, `xf86-video-amdgpu`, `linux-firmware-amdgpu`;
* Intel → `mesa`, `vulkan-intel`, `intel-media-driver`;
* NVIDIA → `nvidia-utils` + `nvidia-open-dkms` (Turing+) или `nvidia-dkms`
  (старые карты);
* гибрид iGPU + NVIDIA → драйверы обеих карт, `nvidia-prime`,
  `switcheroo-control`.

CPU и Wi-Fi прошивки тоже по вендору: `amd-ucode`/`intel-ucode`,
`linux-firmware-intel`/`-realtek`/`-atheros`/`-broadcom`/`-mediatek`.
Метапакет `linux-firmware` со всеми вендорами не ставится.

Ноутбуки получают батарею и переключатель режима
**тихий / баланс / производительный** в Waybar, `power-profiles-daemon`,
подсветку клавиатуры, тачпад, жесты, `iio-sensor-proxy` и `bluez`.
ЛКМ по таблетке режима открывает меню, ПКМ и колесо переключают по кругу.

На ASUS дополнительно ставятся `asusctl`, `rog-control-center`,
`supergfxctl` (AUR), включаются `asusd`/`supergfxd`:

```bash
omegonel hardware            # профиль железа
omegonel hardware --apply    # udev/группы/сервисы (нужен sudo)
omegonel power performance   # quiet | balanced | performance
omegonel battery limit 80    # лимит заряда (если поддерживается)
omegonel gpu-mode status     # Integrated/Hybrid/AsusMuxDgpu
omegonel kbd up              # подсветка клавиатуры
```

Яркость работает и на панели ноутбука, и на внешнем мониторе:

```bash
monbright list
monbright external set 70
monbright internal set 80
```

Проверка GPU и мониторов:

```bash
omegonel gpu
gpu-link
glxinfo -B | grep -E 'OpenGL renderer|OpenGL version'
vulkaninfo --summary | grep -E 'GPU|driverName'
omegonel monitors
```

Подробно: [`docs/HARDWARE.md`](docs/HARDWARE.md).

---

## После установки

1. Заполните секреты:

   ```bash
   $EDITOR ~/.config/omegonel/secrets.env
   ```

2. Перезайдите в Hyprland (или `hyprctl reload`).
3. Проверьте систему:

   ```bash
   omegonel doctor
   ```

4. Посмотрите кейбинды и команды:

   ```bash
   omegonel keys
   omegonel commands
   ```

---

## Кинематографичное выключение

С `--with-shutdown` меню `wlogout` и центр управления Quickshell выключают
машину через `omegonel-shutdown`: экран плавно уходит в чёрный, RGB гаснет,
PWM-вентиляторы снижают обороты, и только потом вызывается `poweroff`.
Текстовые логи systemd/ядра на экране убираются параметрами ядра.

```bash
omegonel shutdown            # плавно выключить
omegonel shutdown --reboot   # плавно перезагрузить
omegonel shutdown --test     # проверить анимацию без выключения
```

Настройки — `~/.config/omegonel/shutdown.conf`. Подробности и ограничения
(PWM, холодный старт OpenRGB): [`docs/SHUTDOWN.md`](docs/SHUTDOWN.md).

---

## Автологин SDDM

С `--with-autologin` установщик создаёт
`/etc/sddm.conf.d/10-autologin.conf`: SDDM входит в Hyprland без экрана
логина, а `hyprland.lua` при наличии этого файла сразу запускает **hyprlock** —
поэтому ПК загружается в рабочий стол, но остаётся заблокированным до ввода
пароля. Пароль проверяет PAM (`/etc/pam.d/hyprlock`), как при `Super+Tab`.

```bash
./install.sh --update --with-autologin
```

* `Session` выбирается автоматически: `hyprland-uwsm.desktop`, если есть
  `uwsm`, иначе `hyprland.desktop`;
* `Relogin=false` — после выхода из сессии показывается обычный экран SDDM,
  без бесконечного автологина;
* настройка применяется после перезагрузки, текущую сессию не перезапускает;
* удалить: `--uninstall` (или `sudo rm /etc/sddm.conf.d/10-autologin.conf`).

Вход без пароля означает, что физический доступ защищён только hyprlock.
Если блокировка при загрузке не нужна, не включайте этот флаг.

---

## Команда `omegonel`

```bash
omegonel install [флаги]        # установить/переустановить
omegonel update                 # git pull + конфиги
omegonel backup                 # сохранить живые конфиги в репозиторий
omegonel diff                   # отличия репозитория от системы
omegonel doctor                 # диагностика (GPU, пакеты, конфиги)
omegonel monitors               # пересобрать monitors.lua
omegonel session status         # состояние восстановления сессии
omegonel theme on|off|toggle    # тема под обои / статичная
omegonel accents toggle         # один/два акцента
omegonel gpu                    # информация о GPU
omegonel hardware [--apply]     # профиль железа / системная адаптация
omegonel brightness <cmd>       # яркость панели/внешнего монитора
omegonel kbd <cmd>              # подсветка клавиатуры
omegonel touchpad [on|off]      # тачпад
omegonel battery [status|limit] # батарея и лимит заряда
omegonel power [profile]        # quiet/balanced/performance
omegonel gpu-mode <cmd>         # supergfxctl на ASUS
omegonel restart                # перезапустить Waybar/Quickshell
omegonel shutdown [--reboot]    # плавное выключение/перезагрузка
omegonel quiet-boot             # тихий загрузчик (без текста ядра/systemd)
omegonel keys                   # таблица кейбиндов
omegonel commands               # все кастомные команды
omegonel uninstall              # восстановить конфиги из backup
omegonel path | edit            # репозиторий
```

Полный список: [`docs/COMMANDS.md`](docs/COMMANDS.md).

---

## Кейбинды (кратко)

`Super` — основной модификатор.

| Комбинация | Действие |
|---|---|
| `Super + Q` | терминал kitty |
| `Super + B` | браузер Firefox |
| `Super + E` | файловый менеджер, выбранный в установщике |
| `Super + Shift + E` | редактор, выбранный в установщике |
| `Super + R` | rofi (drun/run/window) |
| `Super + C` | закрыть окно (умно: SIGTERM → SIGKILL) |
| `Super + F` | полноэкранный режим |
| `Super + Space` | плавающее окно 70 % по центру |
| `Super + V` | история буфера (cliphist + rofi) |
| `Super + W` | выбор обоев (Quickshell) |
| `Super + O` | прозрачность активного окна |
| `Super + Tab` | hyprlock |
| `Super + grave` | wlogout |
| `Super + Shift + W` | вкл/выкл Waybar |
| `Super + Home` | компактный/полный индикатор нагрузки |
| `Super + 1…0` | рабочий стол 1…10 |
| `Super + Shift + 1…0` | перенести окно на стол 1…10 |
| `Super + M` | спец. стол музыки (Яндекс Музыка), фон размывается |
| `Super + колесо` | предыдущий/следующий существующий стол |
| `Super + ЛКМ / ПКМ` | перетащить / изменить размер окна |
| `Print` | скриншот области без курсора → буфер и `~/Pictures/Screenshots` |
| `Shift + Print` | скриншот активного монитора |
| `Alt + Print` | скриншот активного окна |
| `XF86Audio*` | громкость, mute, play/next/prev |
| `XF86KbdBrightnessUp/Down` | подсветка клавиатуры (ноутбуки) |
| `XF86TouchpadToggle` | включить/выключить тачпад |
| `XF86AudioMicMute` | mute микрофона |

Полная таблица: [`docs/KEYBINDS.md`](docs/KEYBINDS.md).

---

## Waybar

Бар собран из отдельных «таблеток» высотой **28 px** (кружок активного стола —
24 px). Слева: нагрузка CPU/GPU, часы, раскладка. В центре: уведомления,
рабочие столы, переключатель звука. Справа: плеер, громкость, сеть и питание.
Правая группа имеет симметричный отступ 6 px от края экрана (как слева); таблетка сети показывает Wi-Fi/кабель и
по клику открывает попап управления сетью.

* Конфиг: `config/waybar/config.jsonc`
* Стили: `config/waybar/style.css`
* Цвета: `config/waybar/theme.jsonc` → генерируется `theme.css`
* GPU: `config/waybar/scripts/gpu-common.sh` (AMD/Intel sysfs, NVIDIA `nvidia-smi`, гибрид)
* Эталон размеров: [`config/waybar/PILL_HEIGHTS.md`](config/waybar/PILL_HEIGHTS.md)

Подробно: [`docs/WAYBAR.md`](docs/WAYBAR.md).

---

## Quickshell

Один процесс `qs -c desktop` объединяет панель уведомлений с историей, OSD
громкости, календарь по клику на часы, раскрытую таблетку нагрузки и
переключатель раскладки. Выбор обоев — отдельный конфиг `hyprquickpaper`
(`Super + W`): картинки ставит `awww`, видео — `mpvpaper`; последние обои
восстанавливаются при входе, а если выбора ещё нет — ставятся обои по
умолчанию `AS03.png` из комплекта.

Подробно: [`docs/QUICKSHELL.md`](docs/QUICKSHELL.md).

---

## Субтитры музыки

`Super + S` выдвигает снизу компактную таблетку **28 px** в стиле Waybar. Трек и позиция берутся из MPRIS (Яндекс
Музыка в Firefox), синхронизированный текст — из бесплатного
[LRCLIB](https://lrclib.net); кэш — `~/.cache/qs-music-lyrics`. Цвета — та же
пара акцентов, что у таблетки плеера Waybar, поэтому плашка перекрашивается
вместе с обоями.

Если текста нет (или LRCLIB недоступен), включается **live-распознавание**:
`live_words.py` слушает monitor текущего аудиовыхода через `parec` и держит
последние ~5 секунд звука в памяти. Пока плашка скрыта, процесс только
записывает (без распознавания и почти без CPU); когда плашка открывается,
`whisper.cpp` (`base-q5_1`, 6 потоков) распознаёт буфер — первые слова
появляются примерно через **1–2 секунды**. Распознавание идёт только пока
плашка открыта; если за 20 секунд слов нет, плашка пишет «не слышно слов».
Качество на музыке приблизительное, это именно fallback. Модель (~57 МБ)
установщик скачивает в `~/.local/share/qs-music-lyrics/models`,
`whisper-cli` ставится пакетом `whisper-cpp`.

При установке можно отказаться от модели (флаг `--no-lyrics-asr` или пункт
в настройках). Тогда live-распознавание выключается
(`OMEGONEL_LYRICS_ASR=0` в `~/.config/omegonel/choices.env`), а при
отсутствии текста плашка пишет «текста для этой песни нет».

Управление:

```bash
qs ipc -c desktop call lyrics toggle
qs ipc -c desktop call lyrics open
qs ipc -c desktop call lyrics hide
qs ipc -c desktop call lyrics refresh
```

---

## Восстановление окон после ребута

`hypr-session` каждые 10 секунд сохраняет снимок окон (класс, заголовок, стол,
геометрия, команда запуска) и фоновых процессов. При следующем входе
открывает **TUI** со списком «что вернуть» и расставляет окна по рабочим
столам. Если терминал недоступен, автоматически используется zenity или rofi.

Дополнительно сохраняется внутреннее состояние: **вкладки Firefox**,
**вкладки/окна/команды kitty**, **канал Discord/Vesktop** и **чат Telegram**
(best-effort, без отправки сообщений).

```bash
hypr-session status     # состояние watcher и снимка
hypr-session save       # сохранить сейчас
hypr-session list       # что попадёт в снимок
hypr-session restore    # открыть TUI и восстановить вручную
```

В TUI: `↑/↓` или `j/k` — двигаться, `Space` — галочка, `A`/`N` — отметить
всё/ничего, `/` — поиск, `Enter` — восстановить, `Esc`/`Q` — отмена.
Интерфейс можно выбрать флагом `--ui tui|zenity|rofi|auto`, а внутреннее
состояние отключить через `--no-state` или только чаты — через `--no-chat`.

Снимок: `~/.local/state/hypr-session-restore/snapshot.json`.
Настройки: `~/.config/hypr-session-restore/`.

Подробно: [`docs/SESSION-RESTORE.md`](docs/SESSION-RESTORE.md).

---

## Тема

Один источник цветов — `config/waybar/theme.jsonc`. Скрипт
`config/waybar/scripts/theme.py` собирает из него:

* `waybar/theme.css`
* `foot/theme.ini` и `kitty/theme.conf`
* палитру `starship.toml`
* градиент `cava`
* `fastfetch/config.jsonc`
* акценты `dunst`
* цвета Quickshell и Neovim

Режим «под обои» (`"wallpaper": { "enabled": true }`) берёт акценты из текущих
обоев. Переключение:

```bash
theming on|off|toggle|status
accents toggle|single|dual|status
devicetheming on|off|status|restore   # подсветка платы/кулера/GPU
```

Подробно: [`docs/THEMING.md`](docs/THEMING.md).

---

## Структура репозитория

```
omegonel/
├── install.sh              # меню + общий прогресс-бар, лог в /tmp
├── thronel/new.txt         # ASCII-логотип установщика
├── config/                 # ядро ~/.config (копия нужных каталогов)
├── home/.zshrc             # zsh без секретов
├── local/bin/              # общие кастомные команды
├── packages/               # общие пакеты: база, железо, AUR
├── scripts/                # backup/diff/doctor/gen-monitors/gpu-info/
                            # hw-detect (профиль) / hw-setup (udev, сервисы)
├── profiles/               # всё, что зависит от класса железа
│   ├── desktop/            # десктоп (ядро без добавок)
│   ├── laptop/             # батарея, тачпад, подсветка, ASUS
│   └── phone/              # телефоны aarch64: звонилка, модем, OSK
├── system/                 # железо, ядро, fstab, systemd, udev, версии
└── docs/                   # INSTALL, HARDWARE, KEYBINDS, COMMANDS, STRUCTURE, ...
```

Профиль (`desktop` / `laptop` / `phone`) установщик определяет сам по железу:
сначала ставится общее ядро, потом оверлей профиля. Карта проекта и правила,
куда что класть, — [`docs/STRUCTURE.md`](docs/STRUCTURE.md) и
[`profiles/README.md`](profiles/README.md).

---

## Система

Rice снят на старом железе (Arch Linux, Ryzen 5 4500, RTX 3060, 1080p), но
все машинно-зависимые вещи вынесены и определяются заново:

* `scripts/hw-detect.sh` — профиль: форм-фактор, CPU, все GPU, панель,
  батарея, подсветка клавиатуры, Wi-Fi, ASUS;
* `hypr/monitors.lua` генерируется установщиком/`omegonel monitors`;
  на ноутбуке универсальный вариант использует `scale = auto`;
* драйверы, прошивки и microcode выбираются по вендору;
* `scripts/hw-setup.sh` настраивает udev, группы, `i2c-dev`,
  `nvidia_drm.modeset`, microcode в initramfs и сервисы оборудования;
* `OpenRGB` и калибровка подсветки — по флагу `--with-rgb` или в настройках меню;
* `system/fstab.txt`, `grub-default.txt`, `kernel-cmdline.txt` — справочные
  срезы старой машины, установщик их не применяет.

Подробности: [`docs/HARDWARE.md`](docs/HARDWARE.md),
[`docs/SYSTEM.md`](docs/SYSTEM.md), [`system/system-info.md`](system/system-info.md).

---

## Полезные мелочи

* `Super + Home` переключает компактную и полную таблетку нагрузки.
* `Super + колесо` не заворачивает рабочие столы: на краю останавливается.
* Waybar перезагружает CSS сам (`reload_style_on_change`).
* Иконки приложений на номерах рабочих столов генерирует
  `waybar/scripts/workspace_apps.py` из `.desktop`-файлов.
* `omegonel backup` вырезает API-ключи и секрет прокси; перед коммитом
  дополнительно проверяет репозиторий на утечки.
* `gpu-watch` снимает отчёт при ошибках `amdgpu`/NVIDIA в журнале ядра.
* Батарея и режим производительности в Waybar появляются только на
  ноутбуке; на десктопе таблетки скрыты через `class=empty`.
* Режим меняется и командой `omegonel power quiet|balanced|performance`.
* `omegonel hardware --apply` идемпотентен: его можно повторять после смены
  железа, обновления ядра или установки ASUS-ноутбука.

---

## Лицензия

Конфиги и скрипты — личное использование. Сторонние темы и иконки принадлежат
их авторам.
