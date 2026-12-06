# Кейбинды и управление

Основной модификатор — **Super**. Все бинды живут в
`config/hypr/hyprland.lua` (единый Lua-конфиг).

## Окна и запуск приложений

| Комбинация | Действие | Команда |
|---|---|---|
| `Super + Q` | терминал | `kitty` |
| `Super + B` | браузер | `firefox` |
| `Super + E` | файловый менеджер из установщика | Yazi / Dolphin / Nautilus / Thunar / PCManFM |
| `Super + Shift + E` | редактор из установщика | Neovim / VS Code / Zed / Helix / Kate / Emacs |
| `Super + R` | меню приложений | `rofi -show drun` (повторное нажатие закрывает) |
| `Super + C` | закрыть активное окно | `hypr/scripts/smart-close.sh` (SIGTERM → SIGKILL) |
| `Super + F` | полноэкранный режим | `hl.dsp.window.fullscreen({ mode = 0 })` |
| `Super + Space` | плавающее окно 70 % по центру | toggle float + resize + move |
| `Super + O` | выбрать прозрачность окна | `~/.config/hypr/scripts/opacity.sh` |
| `Super + Tab` | заблокировать экран | `hyprlock` |
| `Super + обратный апостроф` | меню выключения/выхода | `wlogout` (пункты «Выкл»/«Рестарт» → `omegonel-shutdown`) |
| `XF86MonBrightnessUp/Down` | яркость панели/монитора | `monbright up/down 5` |
| `XF86KbdBrightnessUp/Down` | подсветка клавиатуры | `kbdbright up/down 10` |
| `XF86KbdLightOnOff` | подсветка клавиатуры вкл/выкл | `kbdbright toggle` |
| `XF86TouchpadToggle` | тачпад вкл/выкл | `touchpad-toggle` |
| `XF86AudioMicMute` | mute микрофона | `wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle` |
| `Super + W` | выбрать обои | `quickshell -n -c hyprquickpaper` |
| `Super + <` | субтитры текущего трека (на ISO-клавишах — `Super + less`) | `qs ipc -c desktop call lyrics toggle` |

## Рабочие столы

| Комбинация | Действие |
|---|---|
| `Super + 1…9` | перейти на стол 1…9 |
| `Super + 0` | перейти на стол 10 |
| `Super + Shift + 1…9` | перенести активное окно на стол 1…9 |
| `Super + Shift + 0` | перенести активное окно на стол 10 |
| `Super + колесо вниз` | следующий существующий стол |
| `Super + колесо вверх` | предыдущий существующий стол |
| `Super + M` | свернуть/развернуть спец. стол `music` (Яндекс Музыка) |

Прокрутка не заворачивается: на первом/последнем столе останавливается.
Список столов берётся с активного монитора.

### Спец. стол музыки

`Super + M` вызывает `hypr/scripts/toggle_music.sh`: если на столе
`special:music` ещё нет окна, скрипт молча открывает Firefox с
`music.yandex.ru` сразу на этом столе, затем переключает видимость стола.
Пока стол развёрнут, фон под ним (обои и окна текущего стола) размывается —
за это отвечает `decoration.blur.special = true` в `hyprland.lua`. Опция
помечена в Hyprland как «expensive»: размывается весь фон под спец. столом.

`Super + <` выдвигает снизу компактную плашку субтитров текущего трека:
текст из LRCLIB, а если его нет — live-распознавание слов через
`whisper.cpp` (подробности в [`QUICKSHELL.md`](QUICKSHELL.md)).

## Тачпад и ноутбук

* Три пальца влево/вправо переключают рабочие столы (`gestures` в
  `hyprland.lua`).
* `input.touchpad`: `tap_to_click`, `disable_while_typing`,
  `scroll_method = "two_finger"`, `middle_button_emulation`.
* `XF86TouchpadToggle` выключает/включает тачпад до конца сессии
  (состояние в `$XDG_RUNTIME_DIR`).
* `XF86KbdBrightnessUp/Down` и `XF86KbdLightOnOff` управляют подсветкой
  клавиатуры; на ASUS используется `asusctl`, если sysfs недоступен.
* Батарея в Waybar скрыта на десктопе; на ноутбуке клик открывает центр
  управления.

## Мышь и скриншоты

| Комбинация | Действие |
|---|---|
| `Super + ЛКМ` | перетащить окно |
| `Super + ПКМ` | изменить размер окна |
| `Print` | скриншот области без курсора → буфер и файл (`screenshot area`) |
| `Shift + Print` | скриншот активного монитора (`screenshot screen`) |
| `Alt + Print` | скриншот активного окна (`screenshot window`) |

`screenshot` использует `grim` + `slurp`. `grim` по умолчанию не рисует
курсор (флаг `-c` включает его), поэтому тема курсора не меняется и не
может «застрять» прозрачной после перезагрузки. PNG копируется в буфер
(`wl-copy`) и сохраняется в `~/Pictures/Screenshots` (каталог меняется
через `SCREENSHOT_DIR` или `--dir`). Режимы: `area`, `screen`, `full`,
`window`; справка — `screenshot --help`.

## Бар и системные действия

| Комбинация | Действие |
|---|---|
| `Super + Shift + W` | включить/выключить Waybar |
| `Super + Home` | компактный ↔ полный индикатор нагрузки |
| `Super + V` | история буфера: `cliphist-rofi` |

## Мультимедиа

| Клавиша | Действие |
|---|---|
| `XF86AudioRaiseVolume` | громкость +5 % (лимит 100 %) |
| `XF86AudioLowerVolume` | громкость −5 % |
| `XF86AudioMute` | mute/unmute |
| `XF86AudioPlay` | play/pause (`playerctl`) |
| `XF86AudioNext` | следующий трек |
| `XF86AudioPrev` | предыдущий трек |

## Раскладка

* Раскладки: `us,ru`.
* Переключение: `Alt + Shift` (`grp:alt_shift_toggle`).
* Индикатор в Waybar: `eng`/`rus`, клик по нему тоже переключает.
* В hyprlock: клик по индикатору раскладки переключает её.

## Клики по Waybar

| Модуль | ЛКМ | ПКМ / другие |
|---|---|---|
| Нагрузка CPU/GPU | компактный ↔ полный режим | ПКМ: gammastep (тёплый экран) вкл/выкл |
| Уведомления | открыть/закрыть панель | ПКМ: очистить историю |
| Рабочие столы | активировать стол | — |
| Часы | календарь | — |
| Раскладка | переключить `eng/rus` | — |
| Переключатель звука | колонка ↔ наушники | — |
| Плеер | свернуть/развернуть название трека | СКМ/ПКМ: play-pause, колесо: next/prev |
| Режим производительности (ноутбук) | меню тихий/баланс/производительный | ПКМ и колесо: переключение |
| Батарея (ноутбук) | центр управления | центр управления; скрыта на десктопе |
| Громкость | — | ПКМ: mute/unmute |
| Центр управления `󰮫` | сеть, яркость, вывод звука и питание | то же |

## Где менять

* `config/hypr/hyprland.lua` — все бинды и автозапуск.
* `config/hypr/monitors.lua` — генерируется (`omegonel monitors`).
* `config/waybar/config.jsonc` — действия по клику на модули.
* После правки: `hyprctl reload` (Waybar подхватывает CSS сам).
