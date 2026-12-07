# Firefox

Часть настроек Firefox нельзя разложить установщиком rice: они меняют профиль
или саму установку браузера. Ниже — идемпотентные команды для тех твиков,
которые уже проверены на этой машине.

## Превью вкладок и миниатюры

Firefox 128+ показывает превью вкладки при наведении и сохраняет миниатюры
страниц. Чтобы выключить и то, и другое, добавьте в `user.js` активного
профиля:

```js
// Не показывать превью вкладок, групп и боковой панели
user_pref("browser.tabs.hoverPreview.enabled", false);
user_pref("browser.tabs.hoverPreview.showThumbnails", false);
user_pref("browser.tabs.groups.hoverPreview.enabled", false);
user_pref("sidebar.openTabsPanel.hoverPreview.enabled", false);

// Не сохранять скриншоты страниц/вкладок на диск
user_pref("browser.pagethumbnails.capturing_disabled", true);

// Не собирать wireframes страниц в историю/сессию
user_pref("browser.history.collectWireframes", false);
```

Профиль обычно лежит в
`~/.config/mozilla/firefox/<profile>/user.js`. После правки перезапустите
Firefox (`about:support` → **Restart**). Проверка: `about:config` →
`browser.tabs.hoverPreview.enabled` = `false`.

## Ctrl+Shift+C

Инспектор DevTools на `Ctrl+Shift+C` можно убрать, не трогая остальные
шорткаты (`F12`, `Ctrl+Shift+I`, `Ctrl+Shift+K` и правый клик → «Исследовать
элемент» продолжат работать).

```bash
sudo ~/.local/bin/firefox-no-ctrl-shift-c
sudo ~/.local/bin/firefox-restore-ctrl-shift-c
```

Скрипт создаёт `/usr/lib/firefox/firefox.cfg` и
`/usr/lib/firefox/defaults/pref/autoconfig.js`, удаляя только `key_inspector`.
Действует на все профили этой установки Firefox. Если браузер установлен в
другое место, задайте каталог:

```bash
sudo FFDIR=/opt/firefox ~/.local/bin/firefox-no-ctrl-shift-c
```

После установки или отката перезапустите Firefox.

## RuneCast и Firefox Accounts

Launcher RuneCast запускает Firefox с `--marionette`. В этом режиме Firefox
может применить тестовые «recommended» настройки и подменить адрес Firefox
Accounts на `https://{server}/dummy/fxa` — тогда встроенный VPN (IP Protection)
и Sync не могут получить токен.

Это уже учитывается в
[`runecast/firefox/tools/prepare_profile.py`](../runecast/firefox/tools/prepare_profile.py):
перед запуском он добавляет в `user.js` профиля

```js
user_pref("remote.prefs.recommended", false);
```

Если VPN всё равно не включается, проверьте этот параметр в `about:config` и
перезапустите Firefox. Подробности — в
[`runecast/firefox/README.md`](../runecast/firefox/README.md).
