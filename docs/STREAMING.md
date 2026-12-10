# Стриминг игр с ПК (Sunshine + Moonlight)

Windows/Steam-игры не запускаются на ARM нативно: x86_64 требует трансляции
(`box64`/FEX) и теряет в скорости. Быстрый и «безэмуляторный» путь — стриминг:
игра считается на ПК, телефон только декодирует видео (аппаратно, Venus).

Проверено на OnePlus 6T: 1560×720 (логическое разрешение экрана), 60 fps, HEVC, декодер `hevc_v4l2m2m`.

2340×1080@60 телефон декодирует с переполнением очереди (`Video decode unit
queue overflow`), а 1560×720 — это то же соотношение 19.5:9, но в 2.25 раза
меньше пикселей: картинка заполняет экран без полос, потерь нет.

## Хост на ПК (Arch, Hyprland, NVIDIA)

```bash
yay -S sunshine-bin
sunshine --creds <логин> <пароль>          # креды веб-менеджера
systemctl --user enable --now app-dev.lizardbyte.app.Sunshine.service
```

Веб-менеджер: <https://localhost:47990>. Sunshine захватывает экран через
`screencopy` Hyprland и кодирует NVENC (`hevc_nvenc`).

### Пейринг

На телефоне:

```bash
moonlight pair <ip-пк>
```

На экране телефона появится 4-значный PIN. Ввести его:
* в веб-менеджере Sunshine, страница **PIN** (самый простой путь), или
* через API:

```bash
curl -sk -u <логин>:<пароль> https://localhost:47990/api/pin   # взять pairing_id
curl -sk -u <логин>:<пароль> -X POST https://localhost:47990/api/pin \
  -H 'Content-Type: application/json' \
  -d '{"pairing_id":"<id>","pin":"<PIN>","name":"kupfer"}'
```

Хосту соответствует один uniqueid, поэтому второй раз парить Wi-Fi/USB-адреса
не нужно — Moonlight сам запоминает оба.

### Полный экран без чёрных полос

Экран телефона 19.5:9, монитор ПК обычно 16:9 — Moonlight вписывает картинку с
полосами. Решение: виртуальный выход ПК с разрешением телефона, Sunshine
стримит именно его:

```bash
hyprctl output create headless
hyprctl eval 'hl.monitor({output="HEADLESS-1", mode="2340x1080@60", position="auto", scale=1})'
printf 'output_name = HEADLESS-1\n' >> ~/.config/sunshine/sunshine.conf
systemctl --user restart app-dev.lizardbyte.app.Sunshine.service
```

Игры/окна, запущенные на `HEADLESS-1`, видны в стриме 1:1 без полос.
Убрать выход: `hyprctl output remove HEADLESS-1` (и удалить `output_name`).

## Клиент на телефоне

```bash
pacman -S moonlight-qt
stream-pc                 # USB (если кабель подключён), приложение Desktop
stream-pc --wifi          # по Wi-Fi (адрес из STREAM_HOST)
stream-pc --usb "Steam Big Picture"
```

`stream-pc` (в `~/.local/bin`) запускает Moonlight на весь экран
(2340×1080, 60 fps, 15 Мбит/с) и для USB на время сессии выключает Wi-Fi:
иначе Moonlight цепляется за Wi-Fi-адрес того же хоста и лагает.

Настройки в `~/.config/omegonel/mobile.conf`:

```ini
STREAM_HOST=192.168.1.69     # ПК по Wi-Fi
STREAM_APP=Desktop           # приложение по умолчанию
STREAM_RES=1560x720
STREAM_BITRATE=15000
```

## Почему USB лучше Wi-Fi

На расстоянии 2.4 ГГц Wi-Fi давал −70 dBm и ~50 % потерь пакетов (ping 166 мс,
«slow PC connection» в Moonlight). USB-канал (`172.16.42.2`) — 0 % потерь,
0.3 мс. Если Wi-Fi слабый — стримьте по кабелю, он же и заряжает телефон.
