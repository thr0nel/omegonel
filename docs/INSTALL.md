# Установка

## 1. Требования

* **Arch Linux** (или производный с pacman). На других дистрибутивах
  установщик скопирует конфиги, но пакеты ставить не будет.
* Любая графика: AMD (`amdgpu`), Intel (`i915`/`xe`), NVIDIA или гибрид
  iGPU + dGPU. Установщик сам подберёт драйверы и прошивки.
* Десктоп или ноутбук, включая ASUS ROG/TUF/Zephyrus: батарея, яркость,
  подсветка клавиатуры, тачпад, `asusctl`/`supergfxctl`.
* Пользователь с `sudo`.
* `git`, `rsync`, `base-devel`.
* Для AUR-пакетов — `yay`/`paru` (установщик может поставить `yay` сам).

```bash
sudo pacman -S --needed git rsync base-devel
```

## 2. Клонирование

Репозиторий: <https://github.com/thr0nel/omegonel>

```bash
# первый раз
git clone https://github.com/thr0nel/omegonel.git ~/storage/omegonel

# если клон уже есть — просто обновите его
git -C ~/storage/omegonel pull --ff-only
cd ~/storage/omegonel
```

Можно клонировать в любое место: `omegonel` запоминает путь в
`~/.config/omegonel/repo.path`.

При запуске из git-клона `install.sh` сам делает `git pull --ff-only` и при
наличии обновлений перезапускается. Отключить:
`./install.sh --no-self-update`.

## 3. Установка

```bash
./install.sh
```

Установщик:

1. выводит ASCII-логотип из `thronel/new.txt` и интерактивное меню;
2. показывает **один общий прогресс-бар** на всю установку;
3. весь подробный вывод (pacman, rsync, hyprctl, chsh) пишет в
   `/tmp/omegonel_install_<пользователь>.log`;
4. вопросы и ввод пароля `sudo` показывает поверх прогресс-бара и стирает
   строку ANSI-кодами сразу после ответа;
5. делает резервную копию старых конфигов в
   `~/.config-backups/omegonel-YYYYMMDD-HHMMSS/`;
6. создаёт `~/.config/omegonel/secrets.env` (chmod 600), сохраняя старые
   значения;
7. адаптирует систему под железо: udev и группы `video`/`input`/`i2c`,
   `i2c-dev`, `nvidia_drm.modeset=1`, microcode в initramfs, сервисы
   питания/Bluetooth/ASUS (`--no-hw` пропускает шаг);
8. ставит выбранные файловый менеджер и редактор и записывает
   `~/.config/hypr/choices.lua` + `~/.config/omegonel/choices.env`:
   `Super+E` открывает файловый менеджер, `Super+Shift+E` — редактор;
9. копирует конфиги, `.zshrc`, `starship.toml`, `fastfetch` и кастомные
   команды в `~/.local/bin` (конфиги Yazi/Nvim — если выбраны), затем кладёт
   оверлей профиля `profiles/<имя>/` — телефонные/ноутбучные файлы появляются
   только на соответствующей машине;
10. назначает `zsh` оболочкой входа (`chsh`), если не выбран `--no-chsh`;
11. ставит обои `AS03.png` и настраивает папку выбора обоев;
12. генерирует `~/.config/hypr/monitors.lua` из текущей сессии (или
    универсальный вариант для чистой машины; на ноутбуке `scale = auto`);
13. при `--with-shutdown` ставит root-helper PWM, sudoers, systemd-юнит
    восстановления вентиляторов и настраивает тихую командную строку ядра;
14. при `--with-rgb` включает user-сервис OpenRGB SDK;
15. пересобирает тему, делает `hyprctl reload` и предлагает перезагрузку.

Если оболочку менять не нужно, запустите установщик с `--no-chsh` или
выключите пункт в настройках меню.

### Интерактивное меню

При запуске в терминале под логотипом открывается меню (стрелки или `j`/`k`,
Enter — выбрать; можно также ввести номер пункта):

* **Полная установка — Yes for all** — пакеты + конфиги без вопросов;
* **Полная установка — с подтверждениями** — спрашивает перед группами
  пакетов и AUR;
* **Только конфиги** — если пакеты уже стоят;
* **Обновить конфиги** — без пакетов;
* **Dry-run** — показать план, ничего не менять;
* **Восстановить конфиги из резервной копии**;
* **Сохранить живые конфиги в репозиторий**;
* **Диагностика системы**;
* **Настройки установки** — файловый менеджер, редактор, live-субтитры,
  OpenRGB, кинематографичное выключение, Plymouth, `chsh`, `--clean`,
  `--verbose`;
* **Выход**.

При установке также спрашивается, скачивать ли модель live-субтитров
(≈57 МБ). Если отказаться, `OMEGONEL_LYRICS_ASR=0` пишется в
`~/.config/omegonel/choices.env`, модель не скачивается, а плашка при
отсутствии текста показывает «текста для этой песни нет».

После прогресс-бара на 100% установщик спрашивает
`Перезагрузить сейчас? [Y/n]`; ввод тоже стирается из терминала.

### Логи

Полный вывод установки: `/tmp/omegonel_install_$USER.log` — у каждого
пользователя свой файл, поэтому чужие права доступа не мешают. Если `/tmp`
недоступен, лог пишется в `~/.local/state/omegonel/install.log`. Если шаг
завершился ошибкой, установщик покажет его название и подскажет путь к логу.
Переменная `OMEGONEL_LOG` позволяет задать другой путь.

### Флаги

| Флаг | Значение |
|---|---|
| `-y`, `--yes`, `--force` | без вопросов (пакеты + конфиги) |
| `-n`, `--dry-run` | показать план, ничего не менять |
| `--no-packages`, `--config-only` | только конфиги |
| `--update` | обновить конфиги, пакеты не трогать |
| `--with-rgb` | скопировать OpenRGB и калибровку подсветки |
| `--with-shutdown` | плавное выключение: оверлей, PWM-helper, тихий boot |
| `--with-plymouth` | чёрная тема Plymouth (включает `--with-shutdown`) |
| `--no-chsh` | не менять оболочку входа (zsh не станет основной) |
| `--no-hw` | не трогать udev, группы и сервисы оборудования |
| `--profile=NAME` | `desktop`, `laptop`, `phone` — переопределить профиль железа |
| `--file-manager=NAME` | `yazi`, `dolphin`, `nautilus`, `thunar`, `pcmanfm`, `none` |
| `--editor=NAME` | `nvim`, `code`, `zed`, `helix`, `kate`, `emacs`, `none` |
| `--with-lyrics-asr` | скачать модель live-субтитров (≈57 МБ) |
| `--no-lyrics-asr` | не скачивать модель: без текста писать «текста нет» |
| `--clean` | удалять файлы, которых больше нет в репозитории |
| `--no-tui` | без меню и прогресс-бара, обычный поток вывода |
| `--verbose` | писать выполненные команды в лог |
| `--uninstall` | восстановить конфиги из последней резервной копии |
| `--backup` | сохранить живые конфиги в репозиторий |
| `--doctor` | диагностика системы |
| `--help` | справка |

Профиль железа (`desktop` / `laptop` / `phone`) установщик определяет сам:
`aarch64`/`arm64` → `phone`, ноутбук или батарея `BAT*` → `laptop`, иначе
`desktop`. Сначала ставится общее ядро, затем оверлей
`profiles/<профиль>/`. Флаг `--profile=...` переопределяет детект — удобно
для `--dry-run` на чужом железе. Подробности и правила —
[`profiles/README.md`](../profiles/README.md), карта проекта —
[`STRUCTURE.md`](STRUCTURE.md).

Флаги нужны для автоматизации: без них открывается меню. Примеры:

```bash
./install.sh --dry-run                 # посмотреть план
./install.sh --yes                     # полная установка без вопросов
./install.sh --no-packages             # только конфиги
./install.sh --update                  # git pull + конфиги, без пакетов
./install.sh --with-rgb --yes          # с подсветкой OpenRGB
./install.sh --with-shutdown --yes     # плавное выключение + тихий boot
./install.sh --with-plymouth --yes     # ещё и чёрный экран загрузки
./install.sh --no-lyrics-asr --yes     # без модели live-субтитров
./install.sh --file-manager=dolphin --editor=code --yes
```

После установки профиль железа и новые команды:

```bash
omegonel hardware
omegonel doctor
omegonel power status
omegonel battery status
```

Ноутбуки ASUS: `asusctl`, `rog-control-center` и `supergfxctl` ставятся
автоматически; подробности — [`HARDWARE.md`](HARDWARE.md).

## 4. GPU, CPU и прошивки

Установщик находит **все** видеокарты и ставит:

* AMD → `mesa`, `mesa-utils`, `vulkan-radeon`, `xf86-video-amdgpu`,
  `linux-firmware-amdgpu`;
* Intel → `mesa`, `vulkan-intel`, `intel-media-driver`, `linux-firmware-intel`;
* NVIDIA → `nvidia-utils` + `nvidia-open-dkms` (Turing+) или `nvidia-dkms`;
* microcode и Wi-Fi прошивки — по CPU и адаптеру;
* `lib32-*`-версии, если включён `[multilib]`;
* гибрид → `nvidia-prime`, `switcheroo-control`.

Мониторинг загрузки и температуры идёт через `sysfs`/`nvidia-smi`, без
отдельных тяжёлых мониторов.

Проверка после входа:

```bash
omegonel hardware
omegonel gpu
gpu-link
glxinfo -B | grep -E 'OpenGL renderer|OpenGL version'
vulkaninfo --summary | grep -E 'GPU|driverName'
```

Если GPU не определился:

```bash
lspci -nnk | grep -A3 -E 'VGA|3D'
ls /sys/class/drm/card*/device/driver
```

Ноутбуки и ASUS: [`HARDWARE.md`](HARDWARE.md).

## 5. Мониторы

После первого входа (когда Hyprland уже знает мониторы):

```bash
omegonel monitors
```

Команда пересоберёт `~/.config/hypr/monitors.lua` из `hyprctl monitors -j`
и перезагрузит Hyprland. Если монитор один, можно ничего не делать —
установщик уже записал универсальный вариант «preferred / auto».

## 6. Секреты

```bash
$EDITOR ~/.config/omegonel/secrets.env
```

```bash
OPENAI_API_BASE=https://tokenharbor.ai
OPENAI_API_KEY=...
CLAUDE_MODEL=deepseek-v4.1-flash:free
OPENAI_MODEL_NAME=deepseek-v4.1-flash:free
TG_WS_PROXY_SECRET=...
TG_WS_PROXY_PORT=8888
```

`secrets.env` не попадает в git, читается `.zshrc` и обёрткой
`~/.local/bin/tg-ws-proxy`, должен иметь права `600`.

Обёртка поддерживает два варианта: `tg-ws-proxy-cli` (берёт порт и секрет
из `secrets.env`) и GUI/tray-сборку `tg-ws-proxy` (AUR `tg-ws-proxy-bin`,
читает свой `~/.config/TgWsProxy/config.json`). Сама команда и юнит
`tg-ws-proxy.service` ставятся телефонным профилем (`profiles/phone/`).

## 7. Первый вход

1. Перезайдите в Hyprland (или `hyprctl reload`).
2. Проверьте:

   ```bash
   omegonel doctor
   ```

3. Если Waybar не появился:

   ```bash
   pkill waybar; nohup waybar >/tmp/waybar.log 2>&1 &
   cat /tmp/waybar.log
   ```

4. Кейбинды: `omegonel keys`.
5. Команды: `omegonel commands`.

## 8. Обновление

```bash
omegonel update
```

Делает `git pull --ff-only`, резервную копию и переустановку конфигов без
пакетов. Секреты сохраняются.

## 9. Сохранить свои изменения в репозиторий

```bash
omegonel backup
cd ~/storage/omegonel
git status
git add -A
git commit -m "backup: $(date '+%F %T')"
git push
```

`backup`:

* копирует конфиги в `config/`;
* копирует все кастомные команды из `~/.local/bin` (без тяжёлых бинарников);
* вырезает API-ключи из `.zshrc`;
* заменяет секрет `tg-ws-proxy` на обёртку;
* складывает секреты в `config/omegonel/secrets.env` (игнорируется git);
* проверяет репозиторий на утечки.

## 10. Откат

```bash
omegonel uninstall
```

Или вручную:

```bash
ls ~/.config-backups/
cp -a ~/.config-backups/omegonel-ДАТА/. ~/
```

Если что-то пошло не так:

```bash
hyprctl configerrors
omegonel doctor
journalctl -b -p err --no-pager | tail -n 100
```

## 11. Что не лежит в git

* обои и медиа (кроме `assets/wallpapers/AS03.png`);
* Steam-библиотека, игры, Proton-префиксы;
* `~/.ssh`, `~/.gnupg`, `.git-credentials`;
* `secrets.env`;
* кэши, логи, `__pycache__`.

Эти вещи нужно перенести отдельно.
