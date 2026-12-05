# Установка

## 1. Требования

* **Arch Linux** (или производный с pacman). На других дистрибутивах
  установщик скопирует конфиги, но пакеты ставить не будет.
* **AMD GPU** рекомендуется: сборка проверена на `amdgpu` + Mesa/RADV.
  NVIDIA и Intel тоже поддерживаются — установщик сам подберёт драйверы.
* Пользователь с `sudo`.
* `git`, `rsync`, `base-devel`.
* Для AUR-пакетов — `yay`/`paru` (установщик может поставить `yay` сам).

```bash
sudo pacman -S --needed git rsync base-devel
```

## 2. Клонирование

Репозиторий: <https://github.com/mrdemonok486-max/omegonel>

```bash
git clone https://github.com/mrdemonok486-max/omegonel.git ~/storage/omegonel
cd ~/storage/omegonel
```

Можно клонировать в любое место: `omegonel` запоминает путь в
`~/.config/omegonel/repo.path`.

## 3. Установка

```bash
./install.sh
```

Установщик в стиле caelestia/end-4:

1. показывает сводку системы (дистрибутив, ядро, GPU, AUR, multilib);
2. предлагает поставить `gum` для красивого TUI (можно отказаться);
3. проверяет `rsync`, `jq`, `python`, `git`, `sudo`;
4. ставит официальные пакеты, драйверы **под ваш GPU** и AUR-пакеты;
5. делает резервную копию старых конфигов в
   `~/.config-backups/omegonel-YYYYMMDD-HHMMSS/`;
6. создаёт `~/.config/omegonel/secrets.env` (chmod 600), сохраняя старые
   значения;
7. копирует конфиги, `.zshrc`, `starship.toml`, `fastfetch`, все кастомные
   команды в `~/.local/bin`;
8. назначает `zsh` оболочкой входа (`chsh`), чтобы промт starship и fastfetch
   запускались при открытии любого терминала;
9. ставит обои `AS03.png` и настраивает папку выбора обоев;
10. генерирует `~/.config/hypr/monitors.lua` из текущей сессии (или
    универсальный вариант для чистой машины);
11. пересобирает тему и делает `hyprctl reload`, если Hyprland запущен.

Если оболочку менять не нужно, запустите установщик с `--no-chsh`.

### Интерактивное меню

При запуске в терминале можно выбрать:

* **Полная установка** — пакеты + конфиги;
* **Только конфиги** — если пакеты уже стоят;
* **Обновить конфиги** — без пакетов;
* **Выход**.

### Флаги

| Флаг | Значение |
|---|---|
| `-y`, `--yes` | без вопросов (пакеты + конфиги) |
| `-n`, `--dry-run` | показать план, ничего не менять |
| `--no-packages`, `--config-only` | только конфиги |
| `--update` | обновить конфиги, пакеты не трогать |
| `--with-rgb` | скопировать OpenRGB и калибровку подсветки |
| `--no-chsh` | не менять оболочку входа (zsh не станет основной) |
| `--clean` | удалять файлы, которых больше нет в репозитории |
| `--no-tui` | без gum, обычный вывод |
| `--verbose` | показывать команды |
| `--uninstall` | восстановить конфиги из последней резервной копии |
| `--backup` | сохранить живые конфиги в репозиторий |
| `--help` | справка |

Примеры:

```bash
./install.sh --dry-run                 # посмотреть план
./install.sh --yes                     # полная установка без вопросов
./install.sh --no-packages             # только конфиги
./install.sh --update                  # после git pull
./install.sh --with-rgb --yes          # с подсветкой OpenRGB
```

## 4. AMD GPU

Установщик определяет вендора и ставит:

* `mesa`, `mesa-utils`, `vulkan-radeon`, `libva-mesa-driver`,
  `xf86-video-amdgpu`;
* `lib32-*`-версии, если включён `[multilib]`;
* `linux-firmware-amdgpu`, `amd-ucode` — для AMD CPU/GPU;
* `nvtop` — для мониторинга.

Проверка после входа:

```bash
omegonel gpu
gpu-link
glxinfo -B | grep -E 'OpenGL renderer|OpenGL version'
vulkaninfo --summary | grep -E 'GPU|driverName'
```

Ожидаемо: `AMD Radeon ... (radeonsi, ...)` и `RADV`.

Если GPU не определился, проверьте:

```bash
lspci -nnk | grep -A3 -E 'VGA|3D'
ls /sys/class/drm/card*/device/driver
```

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
читает свой `~/.config/TgWsProxy/config.json`).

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
