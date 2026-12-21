-- ============================================================================
--  Hyprland — единый конфиг
--  ~/.config/hypr/hyprland.lua
--  Документация: https://wiki.hypr.land/Configuring/
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. ПЕРЕМЕННЫЕ И ПРОГРАММЫ
-- ----------------------------------------------------------------------------

local home = os.getenv("HOME")

-- Проверка файла без shell-вызовов: конфиг должен грузиться быстро.
local function file_exists(path)
	local fh = io.open(path, "r")
	if fh then
		fh:close()
		return true
	end
	return false
end

-- NVIDIA требует программный курсор (no_hardware_cursors) на Wayland.
-- На AMD/Intel аппаратный курсор работает лучше и не «дёргается».
local has_nvidia = file_exists("/sys/module/nvidia")
	or file_exists("/sys/module/nvidia_drm")
	or file_exists("/proc/driver/nvidia")

local mainMod = "SUPER"

-- Мобильный профиль (телефон на mainline-ядре). Создаётся mobile-setup.sh.
local is_mobile = file_exists(home .. "/.config/omegonel/mobile")

local terminal = "kitty"
local menu = "rofi -show drun"
local browser = "firefox"

-- Выбор файлового менеджера и редактора из установщика.
-- Файл генерируется install.sh; при его отсутствии работают значения rice.
local fileManager = "kitty zsh -c 'yazi; zsh'"
local editorCommand = "kitty nvim"
local choicesFile = home .. "/.config/hypr/choices.lua"
if file_exists(choicesFile) then
	local ok, choices = pcall(dofile, choicesFile)
	if ok and type(choices) == "table" then
		if type(choices.file_manager) == "string" then
			fileManager = choices.file_manager
		end
		if type(choices.editor) == "string" then
			editorCommand = choices.editor
		end
	end
end

-- ----------------------------------------------------------------------------
-- 2. МОНИТОРЫ
-- ----------------------------------------------------------------------------
-- https://wiki.hypr.land/Configuring/Basics/Monitors/
--
-- Список мониторов генерируется установщиком в ~/.config/hypr/monitors.lua
-- по данным `hyprctl monitors -j` (или берётся универсальный вариант).
-- Пересобрать после подключения/замены монитора:
--     omegonel monitors
--
-- Если файла нет, используется безопасный вариант «все мониторы»: Hyprland
-- сам выберет preferred-режим и расставит их автоматически.

local monitors_file = home .. "/.config/hypr/monitors.lua"
local monitors_fh = io.open(monitors_file, "r")
if monitors_fh then
	monitors_fh:close()
	dofile(monitors_file)
else
	hl.monitor({
		output = "",
		mode = "preferred",
		position = "auto",
		scale = 1,
	})
end

-- ----------------------------------------------------------------------------
-- 3. АВТОЗАПУСК
-- ----------------------------------------------------------------------------

hl.on("hyprland.start", function()
	-- Блокировка экрана: hyprlock крашится на Adreno, поэтому телефонный профиль
	-- её не использует (там только гашение экрана, см.
	-- profiles/phone/config/hypr/hypridle.conf). На десктопе и ноутбуке —
	-- обычные hypridle + hyprlock.
	-- Автологин SDDM (файл создаёт `install.sh --with-autologin`) входит в
	-- сессию без пароля, поэтому сразу показываем экран блокировки.
	-- Небольшая задержка — чтобы композитор успел поднять сокеты и столы.
	if not is_mobile then
		if file_exists("/etc/sddm.conf.d/10-autologin.conf") then
			hl.exec_cmd("sleep 1; exec hyprlock --immediate-render")
		end
		hl.exec_cmd("hypridle")
	end
	hl.exec_cmd("waybar")
	-- Входящие звонки: пользовательский watcher call-profile-switch сам
	-- поднимает оверлей ~/.local/bin/dialer open при состоянии ringing-in
	-- OnePlus Alert Slider: позиции 0/1/2 -> рабочие столы 1/2/3
	if is_mobile then
		hl.exec_cmd(home .. "/.local/bin/alert-slider.py")
	end
	-- Экранная клавиатура: squeekboard сама показывается при фокусе поля ввода
	-- (input-method-v2) и прячется, когда оно теряет фокус. wvkbd запускается
	-- вручную по Volume Up как запасной вариант (см. ~/.local/bin/toggle-osk).
	-- Экранная клавиатура: по умолчанию кастомный wvkbd по Volume Up.
	-- squeekboard автоматически не запускаем; включается через OSK=squeekboard.
	-- иконки приложений на индикаторах рабочих столов waybar
	hl.exec_cmd(home .. "/.config/waybar/scripts/workspace_apps.py")
	-- все панели Quickshell одним процессом: уведомления и история,
	-- громкость, календарь, таблетки нагрузки и раскладки, субтитры музыки
	hl.exec_cmd("env QS_NO_RELOAD_POPUP=1 qs -n -d -c desktop")
	if not is_mobile then
		hl.exec_cmd("command -v nm-applet >/dev/null && nm-applet")
	end
	hl.exec_cmd("command -v wl-paste >/dev/null && wl-paste --type text --watch cliphist store")
	hl.exec_cmd("command -v wl-paste >/dev/null && wl-paste --type image --watch cliphist store")
	hl.exec_cmd("sh -c 'for p in /usr/lib/polkit-kde-authentication-agent-1 /usr/lib/polkit-gnome-authentication-agent-1; do [ -x \"$p\" ] && exec \"$p\"; done'")
	hl.exec_cmd("command -v awww-daemon >/dev/null && awww-daemon")
	-- восстановить последние обои (включая MP4 через mpvpaper) после входа
	hl.exec_cmd("sleep 2; bash " .. home .. "/.config/quickshell/hyprquickpaper/restore.sh")
	-- сохранение сессии: watcher + вопрос о восстановлении окон
	hl.exec_cmd(home .. "/.local/bin/hypr-session start")
	-- подсветка комплектующих (OpenRGB); безопасно пропускается, если нет openrgb
	-- Если user-сервис omegonel-openrgb включён, не поднимаем второй сервер:
	-- systemd сделает это сам, а лишний процесс занял бы порт 6742.
	if not is_mobile then
		hl.exec_cmd("command -v openrgb >/dev/null && { systemctl --user is-enabled --quiet omegonel-openrgb.service 2>/dev/null || pgrep -f 'openrgb --server' >/dev/null || openrgb --server; }")
	end
	-- подсветка комплектующих применяется в hyprquickpaper/commands.sh
	-- командой devicetheming restore (после смены/восстановления обоев)
end)

-- ----------------------------------------------------------------------------
-- 4. ПЕРЕМЕННЫЕ ОКРУЖЕНИЯ
-- ----------------------------------------------------------------------------

-- Курсор Inscryption — если тема установлена в ~/.icons. Иначе остаётся
-- системный курсор, и сессия не ломается на чистой машине.
local cursor_theme = home .. "/.icons/Inscryption-Cursor/index.theme"
local cursor_fh = io.open(cursor_theme, "r")
if cursor_fh then
	cursor_fh:close()
	hl.env("XCURSOR_THEME", "Inscryption-Cursor")
else
	hl.env("XCURSOR_THEME", "Adwaita")
end
hl.env("XCURSOR_SIZE", "24")
hl.env("QT_QPA_PLATFORM", "wayland")
hl.env("QT_QPA_PLATFORMTHEME", "qt5ct")
hl.env("MOZ_ENABLE_WAYLAND", "1")
-- Логин-шелл в /etc/passwd всё ещё bash; терминалы и приложения должны видеть zsh
hl.env("SHELL", "/usr/bin/zsh")
-- На телефоне lang.py опрашивает раскладку раз в секунду, а не дважды.
if is_mobile then
	hl.env("OMEGONEL_LANG_POLL", "1")
end

-- ----------------------------------------------------------------------------
-- 5. ВВОД (клавиатура, мышь, тачпад)
-- ----------------------------------------------------------------------------

hl.config({
	input = {
		kb_layout = "us,ru",
		kb_variant = ",",
		kb_options = "grp:alt_shift_toggle",
		follow_mouse = 1,
		sensitivity = 0.5,
		touchpad = {
			natural_scroll = true,
			tap_to_click = true,
			-- Ноутбучные тачпады: клик двумя пальцами не должен вставлять
			-- буфер, а прокрутка остаётся двухпальцевой.
			disable_while_typing = true,
			middle_button_emulation = true,
		},
	},
	cursor = {
		-- На телефонах (freedreno/Adreno) аппаратный курсор часто не рисуется.
		no_hardware_cursors = has_nvidia or is_mobile,
		-- Не скрывать курсор после касания экрана.
		hide_on_touch = false,
		-- hyprcursor без явной темы подхватывает ЛЮБУЮ найденную тему;
		-- оставшаяся от старого screenshot-хака тема "empty" делала курсор
		-- полностью прозрачным. Всегда используем Xcursor-тему из XCURSOR_THEME.
		enable_hyprcursor = false,
	},
})

-- Жесты тачпада: три пальца влево/вправо переключают рабочие столы.
-- На десктопе без тачпада настройки просто не используются.
hl.config({
	gestures = {
		workspace_swipe_distance = 300,
		workspace_swipe_cancel_ratio = 0.35,
		workspace_swipe_min_speed_to_force = 30,
		workspace_swipe_direction_lock = true,
		workspace_swipe_direction_lock_threshold = 10,
		workspace_swipe_create_new = true,
		workspace_swipe_forever = false,
	},
})

-- Hyprland 0.57: жест тремя пальцами задаётся через hl.gesture.
hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })

-- ----------------------------------------------------------------------------
-- 6. ВНЕШНИЙ ВИД И АНИМАЦИИ
-- ----------------------------------------------------------------------------

hl.config({ render = { expand_undersized_textures = false } })

hl.config({
	general = {
		gaps_in = is_mobile and 3 or 10,
		gaps_out = is_mobile and 6 or 50,
		border_size = 0,
		resize_on_border = true,
		allow_tearing = false,
		layout = "dwindle",
	},
	decoration = {
		rounding = 8,
		-- На телефоне Adreno тянет композитинг программно/с ограничениями:
		-- blur и shadow дают заметный нагрев и расход батареи.
		blur = {
			enabled = not is_mobile,
			size = 5,
			passes = 1,
			vibrancy = 0.2,
			-- размывать фон за специальным столом (special:music, Mod+M).
			-- Фон под ним — это обои и окна обычного стола; без этого они
			-- просвечивают сквозь отступы вокруг окна музыки неразмытыми.
			special = not is_mobile,
		},
		shadow = {
			enabled = not is_mobile,
			range = 6,
			render_power = 3,
		},
	},
	animations = {
		enabled = not is_mobile,
	},
})

hl.curve("easeOut", { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.0 } } })

local animations_on = not is_mobile
hl.animation({ leaf = "windows", enabled = animations_on, speed = 5, bezier = "easeOut" })
hl.animation({ leaf = "windowsOut", enabled = animations_on, speed = 5, bezier = "easeOut" })
hl.animation({ leaf = "border", enabled = animations_on, speed = 5, bezier = "default" })
hl.animation({ leaf = "fade", enabled = animations_on, speed = 4, bezier = "default" })
hl.animation({ leaf = "workspaces", enabled = animations_on, speed = 7, bezier = "default", style = "slidefade" })

-- ----------------------------------------------------------------------------
-- 7. РАСКЛАДКИ
-- ----------------------------------------------------------------------------

hl.config({
	dwindle = { preserve_split = true },
	master = { new_status = "master" },
})

-- ----------------------------------------------------------------------------
-- 8. РАЗНОЕ
-- ----------------------------------------------------------------------------

hl.config({
	misc = {
		disable_hyprland_logo = true,
		disable_splash_rendering = true,
		middle_click_paste = false,
		key_press_enables_dpms = false,
		mouse_move_enables_dpms = false,
		-- VRR на тёплом/батарейном телефоне экономит энергию в простое.
		vfr = is_mobile,
	},
})

-- ----------------------------------------------------------------------------
-- 9. ГОРЯЧИЕ КЛАВИШИ
-- ----------------------------------------------------------------------------

-- Запуск приложений и управление окнами
hl.bind(mainMod .. " + Q", hl.dsp.exec_cmd(terminal))
-- Закрыть окно: штатно, а если приложение зависло — принудительно (SIGTERM → SIGKILL)
hl.bind(mainMod .. " + C", hl.dsp.exec_cmd(home .. "/.config/hypr/scripts/smart-close.sh"))
if fileManager ~= "" then
	hl.bind(mainMod .. " + E", hl.dsp.exec_cmd(fileManager))
end
if editorCommand ~= "" then
	hl.bind(mainMod .. " + SHIFT + E", hl.dsp.exec_cmd(editorCommand))
end
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd(browser))
hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen({ mode = 0 }))
hl.bind(mainMod .. " + R", hl.dsp.exec_cmd("pgrep -x rofi >/dev/null && pkill -x rofi || " .. menu))
hl.bind("SUPER + Tab", hl.dsp.exec_cmd(home .. "/.local/bin/power-sleep.sh"))
-- Короткое нажатие Power обрабатывает сервис powerkey.service (см. ~/.local/bin/powerkey-daemon.py):
-- suspend по Power + игнор будительного нажатия. Привязка XF86PowerOff тут не срабатывает.

-- Меню выхода
hl.bind(
	mainMod .. " + GRAVE",
	hl.dsp.exec_cmd("pgrep -x wlogout >/dev/null || wlogout -b 1 -c 20 -r 20 -L 1700 -R 1700 -T 325 -B 325")
)

-- Обои (quickshell)
hl.bind(mainMod .. " + W", hl.dsp.exec_cmd("quickshell -n -c hyprquickpaper"))

-- Прозрачность активного окна
hl.bind(mainMod .. " + O", hl.dsp.exec_cmd(home .. "/.config/hypr/scripts/opacity.sh"))

-- Буфер обмена
hl.bind(
	mainMod .. " + V",
	hl.dsp.exec_cmd("pgrep -x rofi >/dev/null && pkill -x rofi || " .. home .. "/.local/bin/cliphist-rofi")
)

-- Скриншоты (grim не рисует курсор, тема курсора не меняется)
hl.bind("Print", hl.dsp.exec_cmd(home .. "/.local/bin/screenshot area"))
hl.bind("SHIFT + Print", hl.dsp.exec_cmd(home .. "/.local/bin/screenshot screen"))
hl.bind("ALT + Print", hl.dsp.exec_cmd(home .. "/.local/bin/screenshot window"))

-- Плавающее окно: переключить, отцентрировать на 70% и изменить размер
hl.bind(mainMod .. " + Space", function()
	hl.dispatch(hl.dsp.window.float({ action = "toggle" }))

	local w = hl.get_active_window()
	if w ~= nil and w.floating then
		local mon = hl.get_active_monitor()
		if mon ~= nil then
			local target_w = math.floor(mon.width * 0.7)
			local target_h = math.floor(mon.height * 0.7)

			hl.dispatch(hl.dsp.window.resize({ x = target_w, y = target_h, relative = false }))

			local mon_x = mon.x or 0
			local mon_y = mon.y or 0
			local target_x = mon_x + math.floor((mon.width - target_w) / 2)
			local target_y = mon_y + math.floor((mon.height - target_h) / 2)

			hl.dispatch(hl.dsp.window.move({ x = target_x, y = target_y, relative = false }))
		end
	end
end)

-- Перемещение и ресайз окна мышью
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Переключение рабочих столов: Mod + [0-9]
-- Окно с фокусом остаётся на месте
for i = 1, 10 do
	local key = i % 10 -- 10 -> клавиша 0
	hl.bind(mainMod .. " + " .. key, hl.dsp.focus({ workspace = i }))
	hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i, silent = false }))
end

-- Прокрутка рабочих столов колесом: без зацикливания, по одному тику
hl.config({ binds = { scroll_event_delay = 0 } })

local function scroll_workspace(step)
	local mon = hl.get_active_monitor()
	local active = mon and mon.active_workspace
	if mon == nil or active == nil then
		return
	end

	local ids = {}
	for _, ws in ipairs(hl.get_workspaces()) do
		if not ws.special and ws.monitor ~= nil and ws.monitor.id == mon.id then
			ids[#ids + 1] = ws.id
		end
	end
	table.sort(ids)

	local current = nil
	for i, id in ipairs(ids) do
		if id == active.id then
			current = i
			break
		end
	end

	if current == nil then
		return
	end

	local target = current + step
	if target < 1 or target > #ids then
		return -- уже на краю: останавливаемся вместо перехода по кругу
	end

	hl.dispatch(hl.dsp.focus({ workspace = ids[target] }))
end

hl.bind(mainMod .. " + mouse_down", function()
	scroll_workspace(1)
end)
hl.bind(mainMod .. " + mouse_up", function()
	scroll_workspace(-1)
end)

-- Музыка: Mod + M — свернуть/развернуть специальный стол music
hl.bind(mainMod .. " + M", hl.dsp.exec_cmd(os.getenv("HOME") .. "/.config/hypr/scripts/toggle_music.sh"))
-- Звонилка: нативный портретный QML-оверлей Quickshell (qs -c dialer), toggle
hl.bind(mainMod .. " + D", hl.dsp.exec_cmd(home .. "/.local/bin/dialer"))

-- Музыка: Mod + S — субтитры текущего трека (LRCLIB; если текста нет —
-- live-распознавание слов).
hl.bind(mainMod .. " + S", hl.dsp.exec_cmd("qs ipc -c desktop call lyrics toggle"))

-- Waybar: вкл/выкл, таблетка нагрузки, домашняя кнопка
hl.bind(
	mainMod .. " + SHIFT + W",
	hl.dsp.exec_cmd("sh -c 'pgrep -x waybar >/dev/null && pkill waybar || nohup waybar >/dev/null 2>&1 &'")
)
hl.bind(mainMod .. " + Home", hl.dsp.exec_cmd(home .. "/.config/waybar/scripts/sysinfo_toggle.sh"))

-- Мультимедиа
if is_mobile then
	-- На телефоне Volume Up — экранная клавиатура (squeekboard, запасная — wvkbd)
	hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd(home .. "/.local/bin/toggle-osk"), { locked = true })
else
	hl.bind(
		"XF86AudioRaiseVolume",
		hl.dsp.exec_cmd("wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"),
		{ locked = true, repeating = true }
	)
end
hl.bind(
	"XF86AudioLowerVolume",
	hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),
	{ locked = true, repeating = true }
)
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true })

-- Яркость: встроенная панель ноутбука (sysfs) или внешний монитор (DDC/CI).
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd(home .. "/.local/bin/monbright up 5"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd(home .. "/.local/bin/monbright down 5"), { locked = true, repeating = true })

-- Подсветка клавиатуры (ASUS ROG/TUF/Zephyrus и другие ноутбуки)
hl.bind("XF86KbdBrightnessUp", hl.dsp.exec_cmd(home .. "/.local/bin/kbdbright up 10"), { locked = true, repeating = true })
hl.bind("XF86KbdBrightnessDown", hl.dsp.exec_cmd(home .. "/.local/bin/kbdbright down 10"), { locked = true, repeating = true })
hl.bind("XF86KbdLightOnOff", hl.dsp.exec_cmd(home .. "/.local/bin/kbdbright toggle"), { locked = true })

-- Тачпад: XF86TouchpadToggle (Fn+F10/Fn+F7 на разных ноутбуках)
hl.bind("XF86TouchpadToggle", hl.dsp.exec_cmd(home .. "/.local/bin/touchpad-toggle"), { locked = true })
hl.bind("XF86TouchpadOn", hl.dsp.exec_cmd(home .. "/.local/bin/touchpad-toggle on"), { locked = true })
hl.bind("XF86TouchpadOff", hl.dsp.exec_cmd(home .. "/.local/bin/touchpad-toggle off"), { locked = true })

-- Микрофон (клавиша mute на ноутбуках)
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), { locked = true })

-- ----------------------------------------------------------------------------
-- 10. ПРАВИЛА ОКОН И СЛОЁВ
-- ----------------------------------------------------------------------------

-- Размытие waybar/rofi/sysinfo-оверлея: только не на телефоне (см. decoration).
if not is_mobile then
	hl.layer_rule({
		match = { namespace = "waybar" },
		blur = true,
		ignore_alpha = 0,
	})

	hl.layer_rule({
		match = { namespace = "rofi" },
		blur = true,
		ignore_alpha = 0.15,
	})

	hl.layer_rule({
		match = { namespace = "sysinfo-overlay" },
		blur = true,
	})
end

-- Субтитры музыки: компактная таблетка снизу, как у Waybar
hl.layer_rule({
	match = { namespace = "music-lyrics" },
	order = -50,
})

-- Таблетка раскладки живёт на том же слое overlay, что и нагрузка.
-- Меньший order кладёт поверхность выше в стеке, поэтому -100.
hl.layer_rule({
	match = { namespace = "lang-overlay" },
	order = -100,
})

-- Кинематографичное выключение: чёрный оверлей должен быть выше ВСЕХ
-- остальных overlay-поверхностей (Quickshell, lang-overlay и т.п.).
hl.layer_rule({
	match = { namespace = "omegonel-shutdown" },
	order = -1000,
})

-- Не давать приложениям таскать/ресайзить окно за собственный заголовок (CSD)
hl.window_rule({
	name = "no-csd-drag",
	match = { class = ".*" },
	no_xdg_drags = true,
})

-- Плавающие служебные окна
hl.window_rule({
	name = "float-pavucontrol",
	match = { class = "^(pavucontrol)$" },
	float = true,
})
hl.window_rule({
	name = "float-nm-connection-editor",
	match = { class = "^(nm-connection-editor)$" },
	float = true,
})
hl.window_rule({
	name = "float-blueman-manager",
	match = { class = "^(blueman-manager)$" },
	float = true,
})
hl.window_rule({
	name = "float-open-file",
	match = { title = "^(Open File)$" },
	float = true,
})
hl.window_rule({
	name = "float-save-file",
	match = { title = "^(Save File)$" },
	float = true,
})
-- TUI восстановления сессии: аккуратное окно по центру.
hl.window_rule({
	name = "float-hypr-session",
	match = { class = "^(hypr-session)$" },
	float = true,
	center = true,
})

--Полупразрачная главная страница firefox
hl.window_rule({
	name = "firefox-newtab-semitransparent",
	match = { class = "^(firefox)$", title = "^(Mozilla Firefox)$" },
	opacity = 0.65,
})

-- Звонилка — это layer-shell оверлей Quickshell (namespace "dialer"),
-- поэтому window_rule/fullscreen для неё не нужен.
-- ----------------------------------------------------------------------------
-- 11. СЕССИЯ
-- ----------------------------------------------------------------------------

-- Финальный снимок сессии перед выходом/перезагрузкой (основное делает watcher)
hl.on("hyprland.shutdown", function()
	os.execute("timeout 8 " .. home .. "/.local/bin/hypr-session save --final >/dev/null 2>&1")
end)

-- ----------------------------------------------------------------------------
-- 12. ВНЕШНИЕ МОДУЛИ (необязательно)
-- ----------------------------------------------------------------------------

-- HyprMod / hyprland-gui, если установлен
local ok = pcall(require, "hyprland-gui")
if not ok then
	print("hyprland-gui not found, skipping (install HyprMod to enable it)")
end

hl.animation({ leaf = "specialWorkspace", enabled = animations_on, speed = 4, bezier = "default", style = "slidevert" })

-- Moonlight: полноэкранный стрим с ПК
hl.window_rule({
	name = "moonlight-fullscreen",
	match = { class = "^com\\.moonlight_stream\\.Moonlight$" },
	fullscreen = true,
})
