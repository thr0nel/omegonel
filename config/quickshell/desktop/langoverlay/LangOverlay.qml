// Таблетка раскладки клавиатуры поверх полноэкранных приложений.
//
// Waybar рисуется на слое top, поэтому фуллскрин-окна его перекрывают
// и смену раскладки / Caps Lock не видно. Этот оверлей живёт на слое
// overlay: при смене раскладки или Caps Lock он «вылетает» сверху,
// секунду висит на месте таблетки Waybar и улетает обратно.
// Место — как у таблетки в баре: если раскрыта таблетка нагрузки,
// вылетающая таблетка встаёт справа от неё, а не поверх.
//
// Состояние: ~/.cache/waybar/lang.json — его пишет
// ~/.config/waybar/scripts/lang.py при каждом изменении.
// Цвета: Theme.qml рядом — генерируется waybar/scripts/theme.py.
//
// Показывается только когда активно полноэкранное окно: в остальное
// время таблетку в баре видно и так, а оверлей прозрачен и не мешает.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

PanelWindow {
    id: root

    anchors {
        top: true
        left: true
    }

    // Левый край таблетки раскладки в баре:
    //  - нагрузка свёрнута: 230px (sysinfo 84px + часы 108px + отступы);
    //  - нагрузка раскрыта: место справа от часов, т.е. правый край
    //    раскрытой таблетки + часы и отступы (считает layersCheck).
    // Значения сняты со скриншота бара; при смене ширины модулей — перемерить.
    readonly property int compactLeft: 230
    readonly property int clockAndGaps: 141  // раскрытая нагрузка -> таблетка раскладки

    margins {
        top: 0
        left: root.leftOffset
    }

    property int leftOffset: compactLeft
    property int pendingLeft: compactLeft

    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "lang-overlay"

    implicitWidth: pill.width
    implicitHeight: 40

    // Клики перехватываем только пока таблетка видна.
    mask: Region {
        item: root.showing ? pill : null
    }

    Theme { id: theme }

    property string label: "eng"
    property bool caps: false
    property bool showing: false
    // Первое чтение файла — только запоминаем состояние, без вылета.
    property bool primed: false
    property var pending: null

    function applyState(newLabel, newCaps) {
        root.label = newLabel
        root.caps = newCaps
    }

    function show(newLabel, newCaps) {
        // Позицию меняем, пока таблетка ещё спрятана за верхним краем.
        root.leftOffset = root.pendingLeft
        applyState(newLabel, newCaps)
        root.showing = true
        hideTimer.restart()
    }

    function trigger(newLabel, newCaps) {
        if (!root.primed)
            return

        // Таблетка уже на экране — просто продлеваем показ.
        if (root.showing) {
            applyState(newLabel, newCaps)
            hideTimer.restart()
            return
        }

        root.pending = { label: newLabel, caps: newCaps }
        if (!fullscreenCheck.running)
            fullscreenCheck.running = true
    }

    // ------------------------------------------------------------------
    // Состояние раскладки из lang.py
    // ------------------------------------------------------------------
    FileView {
        id: stateFile

        path: Quickshell.env("HOME") + "/.cache/waybar/lang.json"
        watchChanges: true

        onFileChanged: reload()

        onTextChanged: {
            let data = null
            try {
                data = JSON.parse(stateFile.text())
            } catch (e) {
                return
            }
            if (!data || typeof data.label !== "string")
                return

            if (!root.primed) {
                root.primed = true
                root.applyState(data.label, data.caps === true)
                return
            }

            root.trigger(data.label, data.caps === true)
        }
    }

    // ------------------------------------------------------------------
    // Полноэкранное окно в фокусе?
    // ------------------------------------------------------------------
    Process {
        id: fullscreenCheck

        command: ["hyprctl", "activewindow", "-j"]

        stdout: StdioCollector {
            onStreamFinished: {
                let fullscreen = 0
                try {
                    fullscreen = JSON.parse(this.text).fullscreen || 0
                } catch (e) {
                    fullscreen = 0
                }

                if (fullscreen <= 0 || !root.pending) {
                    root.pending = null
                    return
                }

                // Сначала узнаём, где сейчас раскрытая таблетка нагрузки,
                // чтобы встать справа от неё, как таблетка в баре.
                if (!layersCheck.running)
                    layersCheck.running = true
            }
        }
    }

    // ------------------------------------------------------------------
    // Где раскрытая таблетка нагрузки (Quickshell-оверлей sysinfo)?
    // ------------------------------------------------------------------
    Process {
        id: layersCheck

        command: ["hyprctl", "-j", "layers"]

        stdout: StdioCollector {
            onStreamFinished: {
                let sysinfoX = -1
                let sysinfoW = 0

                try {
                    const monitors = JSON.parse(this.text)
                    for (const monitor of Object.values(monitors)) {
                        const levels = monitor.levels || {}
                        for (const items of Object.values(levels)) {
                            for (const surface of items) {
                                if (surface.namespace === "sysinfo-overlay") {
                                    sysinfoX = surface.x
                                    sysinfoW = surface.w
                                }
                            }
                        }
                    }
                } catch (e) {
                    sysinfoX = -1
                }

                // Раскрытая нагрузка видна — встаём справа от неё, там же,
                // где таблетка раскладки стоит в баре (после часов).
                root.pendingLeft = sysinfoX >= 0
                    ? sysinfoX + sysinfoW + root.clockAndGaps
                    : root.compactLeft

                const next = root.pending
                root.pending = null
                if (next)
                    root.show(next.label, next.caps)
            }
        }
    }

    Timer {
        id: hideTimer

        interval: 1300
        onTriggered: root.showing = false
    }

    // ------------------------------------------------------------------
    // Таблетка — те же размеры и шрифт, что в style.css
    // ------------------------------------------------------------------
    Rectangle {
        id: pill

        width: label.implicitWidth + 28
        height: 28
        radius: 99

        // Покой — 3px от верха экрана, как отступ таблеток в баре.
        // Скрытая — над верхней границей экрана: она «влетает» из-за края.
        y: root.showing ? 3 : -36

        color: root.label === "rus" ? theme.rusBg : theme.engBg
        border.width: 0

        Behavior on y {
            NumberAnimation {
                duration: root.showing ? 300 : 220
                easing.type: root.showing ? Easing.OutBack : Easing.InCubic
                easing.overshoot: 1.3
            }
        }

        Text {
            id: label

            anchors.centerIn: parent
            text: root.caps ? root.label.toUpperCase() : root.label
            color: root.label === "rus" ? theme.rusFg : theme.engFg
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 13
            font.weight: Font.DemiBold
        }
    }
}
