// Раскрытая левая таблетка Waybar (нагрузка CPU / GPU / RAM / TEMP)
// поверх полноэкранных приложений.
//
// Waybar рисуется на слое top, поэтому фуллскрин-окна его перекрывают.
// Этот оверлей живёт на слое overlay и показывает ту же таблетку, но только
// когда она раскрыта (полный режим, см. waybar/scripts/sysinfo_toggle.sh)
// и на активном столе есть полноэкранное окно. В остальное время таблетку
// рисует сам Waybar — оверлей прозрачен и не перехватывает клики.
//
// Данные: ~/.config/waybar/scripts/sysinfo_overlay.sh (JSON).
// Цвета:  Theme.qml рядом — генерируется waybar/scripts/theme.py.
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

    // Те же отступы, что у таблетки в style.css
    // (top 3px у бара + left 6px у модуля).
    margins {
        top: 3
        left: 6
    }

    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    // Отдельный namespace — чтобы в hyprland.lua включить размытие только для
    // этой таблетки, как у Waybar, не трогая остальные панели Quickshell.
    WlrLayershell.namespace: "sysinfo-overlay"

    implicitWidth: pill.width
    implicitHeight: pill.height
    visible: root.info.visible === true

    property var info: ({})

    // Цвета таблетки (генерятся waybar/scripts/theme.py рядом).
    Theme { id: theme }

    // Иконки Nerd Font: CPU, GPU, RAM, термометр.
    // Глифы вне BMP записаны суррогатными парами (как в sysinfo.sh):
    //   CPU  U+F035B, GPU U+F0FB2, RAM U+EFC5, TEMP U+F050F.
    // В TEMP была опечатка в младшем суррогате (DF0F вместо DD0F) —
    // она давала U+F070F (лупа) вместо термометра.
    readonly property string iconCpu: "\uDB80\uDF5B"
    readonly property string iconGpu: "\uDB83\uDFB2"
    readonly property string iconMem: "\uEFC5"
    readonly property string iconTemp: "\uDB81\uDD0F"

    function infoText() {
        const d = root.info
        if (d.visible !== true)
            return ""

        const sep = "&nbsp;&nbsp;&nbsp;"
        const tempColor = String(d.temp_color || "#ffffff")

        return root.iconCpu + " " + d.cpu + "%" + sep
            + root.iconGpu + " " + d.gpu + "%" + sep
            + root.iconMem + " " + d.mem + "%" + sep
            + '<span style="color:' + tempColor + '">'
            + root.iconTemp + " " + d.temp + "\u00B0C</span>"
    }

    // Режим таблетки хранится в файле, который пишет sysinfo_toggle.sh.
    // Пока режим compact — оверлею нечего показывать, и опрос не нужен:
    // иначе bash + hyprctl/jq запускались каждую секунду вхолостую.
    readonly property string sysinfoStateDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/waybar-sysinfo"
    property bool fullMode: false

    function readMode() {
        root.fullMode = (modeFile.text() || "").trim() === "full"
    }

    FileView {
        id: modeFile

        path: root.sysinfoStateDir + "/mode"
        watchChanges: true
        printErrors: false

        onFileChanged: reload()
        onTextChanged: root.readMode()
    }

    Process {
        id: poll

        command: ["bash", "-c", "exec ~/.config/waybar/scripts/sysinfo_overlay.sh"]

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.info = JSON.parse(this.text)
                } catch (e) {
                    root.info = ({})
                }
            }
        }

        onRunningChanged: if (!running && root.fullMode) retry.restart()
    }

    Timer {
        id: retry

        // Опрос идёт только в раскрытом режиме и только пока оверлею есть
        // что показать; в compact-режиме таймер стоит.
        interval: 1000
        running: root.fullMode
        onTriggered: poll.running = true
    }

    onFullModeChanged: {
        if (root.fullMode)
            poll.running = true
    }

    Component.onCompleted: {
        root.readMode()
        if (root.fullMode)
            poll.running = true
    }

    Rectangle {
        id: pill

        // Как у Waybar: 14 px padding с каждой стороны + 1 px рамки.
        // Ширина = текст + 30, иначе оверлей на 2 px уже таблетки в баре.
        width: label.implicitWidth + 30
        height: 28
        radius: 12
        color: theme.bg
        border.width: 1
        border.color: root.info.source === "gpu" ? theme.gpuBorder : theme.cpuBorder

        Text {
            id: label

            anchors.centerIn: parent
            textFormat: Text.RichText
            color: theme.fg
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 13
            font.weight: Font.DemiBold
            text: root.infoText()
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor

            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) {
                    Quickshell.execDetached(["bash", "-c",
                        "exec ~/.config/waybar/scripts/toggle-gammastep"])
                    return
                }

                // ЛКМ сворачивает таблетку, как и клик по ней в Waybar.
                Quickshell.execDetached(["bash", "-c",
                    "exec ~/.config/waybar/scripts/sysinfo_toggle.sh"])
                root.info = ({})
            }
        }
    }
}
