# Обои по умолчанию

`AS03.png` — текущие обои с основной машины (3840×2160, PNG).

Установщик кладёт их в:

```text
~/.local/share/omegonel/wallpapers/AS03.png
```

и, если в `~/.cache/quickshell/hyprquickpaper/last_wallpaper` ещё нет
рабочего выбора, делает их стартовыми обоями. При входе `restore.sh`
применяет их через `awww`.

Дополнительно копия добавляется в папку выбора обоев из
`config/quickshell/hyprquickpaper/config.json` (`wallpaper_path`), чтобы
`Super + W` сразу показывал хотя бы один вариант на чистой машине.
