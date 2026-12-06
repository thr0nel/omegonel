# Ωonel

Персональный rice для **Arch Linux + Hyprland (Wayland)**: Waybar, Quickshell,
тема «под обои», восстановление окон после перезагрузки, кастомные команды и
установщик в стиле caelestia/end-4.

Сборка обновлена и подготовлена для **нового железа с AMD GPU**
(`amdgpu` + Mesa/RADV), но установщик сам определяет AMD/NVIDIA/Intel и
подбирает драйверы.

![Пример настройки райса](Rice.png)

---

## Быстрая установка

```bash
# 1. Зависимости установщика
sudo pacman -S --needed git rsync base-devel

# 2. Клонировать репозиторий
git clone https://github.com/thr0nel/omegonel.git ~/storage/omegonel

# 3. Запустить интерактивный установщик
cd ~/storage/omegonel
./install.sh
```

Установщик:

* выводит ASCII-логотип из `thronel/new.txt` и интерактивное меню режимов;
* показывает один общий прогресс-бар, а подробный вывод пишет в
  `/tmp/omegonel_install_<пользователь>.log` — терминал остаётся чистым;
* сам определяет GPU (AMD/NVIDIA/Intel) и ставит официальные пакеты,
  драйверы и AUR-пакеты;
* ставит `zsh`, `starship` и `fastfetch` и делает zsh оболочкой входа —
  промт и приветствие работают сразу, без ручной настройки;
* делает резервную копию старых конфигов в `~/.config-backups/omegonel-ДАТА/`;
* копирует конфиги, `.zshrc` и **все кастомные команды** в `~/.local/bin`;
* подставляет ваш `$HOME` вместо `/home/thronel`;
* выносит секреты в `~/.config/omegonel/secrets.env` (chmod 600);
* генерирует `~/.config/hypr/monitors.lua` под ваши мониторы;
* ставит обои `AS03.png`, пересобирает тему и предлагает перезагрузку.

Меню (запуск без аргументов):

* **Полная установка — Yes for all** — пакеты + конфиги без вопросов;
* **Полная установка — с подтверждениями** — спрашивает перед группами пакетов;
* **Только конфиги** — если пакеты уже стоят;
* **Обновить конфиги** — `git pull` уже сделан, пакеты не трогать;
* **Dry-run**, **восстановление из бэкапа**, **бэкап**, **диагностика**,
  **настройки** (`--with-rgb`, `--with-shutdown`, `--with-plymouth`,
  `--no-chsh`, `--clean`, `--verbose`) и **выход**.

Флаги сохранены для автоматизации:

```bash
./install.sh --no-packages   # только конфиги
./install.sh --yes           # без вопросов
./install.sh --dry-run       # посмотреть план
./install.sh --update        # после git pull, без пакетов
./install.sh --with-rgb      # OpenRGB + калибровка подсветки
./install.sh --with-shutdown # плавное выключение + тихий boot
./install.sh --with-plymouth # чёрный экран загрузки (Plymouth)
./install.sh --no-chsh       # не делать zsh оболочкой входа
./install.sh --uninstall     # восстановить из резервной копии
```

Лог установки: `/tmp/omegonel_install_$USER.log` (у каждого пользователя свой).

---

## Что внутри

| Компонент | Что настроено |
|---|---|
| **Hyprland** | Lua-конфиг, мониторы, правила окон, анимации, автозапуск |
| **Waybar** | «таблетки» по 28 px: нагрузка CPU/GPU, часы, раскладка, уведомления, рабочие столы, плеер, громкость и круглая кнопка центра управления `󰮫` |
| **Quickshell** | Единый `desktop`: уведомления и история, OSD громкости, календарь, центр управления (сеть, яркость, вывод звука, питание), таблетки нагрузки/раскладки + выбор обоев (картинки и видео) |
| **Яркость** | `monbright` — DDC/CI через `i2ctransfer`, ползунок в Waybar и клавиши `XF86MonBrightness*` |
| **Тема** | Единый `theme.jsonc` → Waybar, foot, kitty, starship, cava, fastfetch, dunst, Neovim, подсветка железа |
| **Сессия** | `hypr-session`: watcher, снимок окон и фоновых процессов, вопрос при входе и восстановление после ребута |
| **Выключение** | `omegonel-shutdown`: плавное затемнение экрана, гашение RGB и PWM-кулеров, тихий boot (`--with-shutdown`) |
| **Терминалы** | kitty и foot |
| **GPU** | AMD amdgpu (по умолчанию), NVIDIA/Intel — автоопределение; мониторинг, PCIe-линк, watcher ошибок |
| **Прочее** | rofi, dunst, wlogout, cava, yazi, neovim (LazyVim), zsh + starship |

---

## AMD GPU

Сборка рассчитана на `amdgpu` + Mesa/RADV и ставит:

* `mesa` (включает VA-API), `mesa-utils`, `vulkan-radeon`,
  `xf86-video-amdgpu`;
* `lib32-mesa`, `lib32-vulkan-radeon` — если
  включён `[multilib]` (Steam/Proton);
* `linux-firmware-amdgpu`, `amd-ucode`.

Загрузка и температура GPU читаются напрямую из `sysfs` (`amdgpu`), без
отдельных тяжёлых мониторов.

Проверка:

```bash
omegonel gpu
gpu-link
glxinfo -B | grep -E 'OpenGL renderer|OpenGL version'
vulkaninfo --summary | grep -E 'GPU|driverName'
```

Ожидаемо: `AMD Radeon ... (radeonsi, ...)` и драйвер `RADV`.

Мониторы на новом железе пересобираются одной командой:

```bash
omegonel monitors
```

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
| `Super + E` | файловый менеджер yazi в kitty |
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
* GPU: `config/waybar/scripts/gpu-common.sh` (AMD sysfs, NVIDIA `nvidia-smi`)
* Эталон размеров: [`config/waybar/PILL_HEIGHTS.md`](config/waybar/PILL_HEIGHTS.md)

Подробно: [`docs/WAYBAR.md`](docs/WAYBAR.md).

---

## Quickshell

Один процесс `qs -c desktop` объединяет панель уведомлений с историей, OSD
громкости, календарь по клику на часы, раскрытую таблетку нагрузки и
переключатель раскладки. Выбор обоев — отдельный конфиг `hyprquickpaper`
(`Super + W`): картинки ставит `awww`, видео — `mpvpaper`; последние обои
восстанавливаются при входе.

Подробно: [`docs/QUICKSHELL.md`](docs/QUICKSHELL.md).

---

## Восстановление окон после ребута

`hypr-session` каждые 3 секунды сохраняет снимок окон (класс, заголовок, стол,
геометрия, команда запуска) и фоновых процессов. При следующем входе
показывает список «что открыть» (zenity или rofi) и расставляет окна по рабочим
столам.

```bash
hypr-session status     # состояние watcher и снимка
hypr-session save       # сохранить сейчас
hypr-session list       # что попадёт в снимок
hypr-session restore    # восстановить вручную
```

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
├── bin/omegonel            # удобная команда
├── config/                 # копия ~/.config (только нужные каталоги)
├── home/.zshrc             # zsh без секретов
├── local/bin/              # ВСЕ кастомные команды
├── packages/               # пакеты: основные, multilib, AUR
├── system/                 # железо, ядро, fstab, systemd, версии
├── docs/                   # INSTALL, KEYBINDS, COMMANDS, SYSTEM, ...
└── scripts/                # backup / diff / doctor / gen-monitors / gpu-info
```

---

## Система

Rice снят на старом железе:

* Arch Linux, AMD Ryzen 5 4500
* NVIDIA GeForce RTX 3060 (`nvidia-open-dkms`)
* монитор 1920×1080

Новая сборка подготовлена для **другого железа с AMD GPU**. Все
машинно-зависимые вещи вынесены:

* `hypr/monitors.lua` генерируется установщиком/`omegonel monitors`;
* драйверы выбираются по вендору GPU;
* `OpenRGB` и калибровка подсветки — по флагу `--with-rgb` или в настройках меню;
* `system/fstab.txt`, `grub-default.txt`, `kernel-cmdline.txt` — справочные
  срезы старой машины, установщик их не применяет.

Подробности: [`docs/SYSTEM.md`](docs/SYSTEM.md),
[`system/system-info.md`](system/system-info.md).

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

---

## Лицензия

Конфиги и скрипты — личное использование. Сторонние темы и иконки принадлежат
их авторам.
