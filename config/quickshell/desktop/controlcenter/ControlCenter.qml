// Центр управления Waybar: сеть, яркость, устройства вывода звука и питание.
// Управление из Waybar:
//   qs ipc -c desktop call control toggle
//
// Данные:
//   ~/.config/waybar/scripts/network_items.py  (JSON)
//   ~/.config/waybar/scripts/audio_devices.py  (JSON)
// Действия:
//   ~/.config/waybar/scripts/network_action.sh <action> [пароль]
//   ~/.config/waybar/scripts/audio_action.sh <sink>
// Яркость: monbright get / monbright set <0–100>
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

PanelWindow {
    id: root

    anchors {
        top: true
        left: true
        right: true
        bottom: true
    }

    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "control-center"
    WlrLayershell.keyboardFocus: root.showing
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None

    property bool showing: false
    property var payload: ({ "items": [] })
    property var audioPayload: ({ "items": [] })
    property bool devicesOpen: false
    property int brightness: 50
    property bool brightnessBusy: false
    property bool brightnessDragging: false
    property var pending: null
    property string password: ""
    property bool busy: false

    readonly property int cardWidth: 350
    readonly property int rowStep: 40
    readonly property int netMaxRows: 4
    readonly property var items: root.payload && root.payload.items ? root.payload.items : []
    readonly property var audioItems: root.audioPayload && root.audioPayload.items ? root.audioPayload.items : []
    readonly property int netHeight: Math.min(Math.max(root.items.length, 1), root.netMaxRows) * root.rowStep
    readonly property int netBlockHeight: root.pending ? 118 : root.netHeight
    readonly property int brightnessTop: 70 + root.netBlockHeight + 10
    readonly property int audioTop: root.brightnessTop + 62
    readonly property int audioListTop: root.audioTop + 40
    readonly property int audioListHeight: root.devicesOpen
        ? Math.min(Math.max(root.audioItems.length, 1), 4) * 34
        : 0
    readonly property int powerTop: root.audioListTop + root.audioListHeight + 8
    readonly property int cardHeight: root.powerTop + 58

    readonly property var currentSink: {
        for (let i = 0; i < root.audioItems.length; i++) {
            if (root.audioItems[i].active)
                return root.audioItems[i]
        }
        return root.audioItems.length > 0 ? root.audioItems[0] : null
    }

    readonly property var powerActions: [
        { icon: "󰌾", label: "Блок", command: "hyprlock" },
        { icon: "󰍃", label: "Выход", command: "hyprctl dispatch 'hl.dsp.exit()'" },
        { icon: "󰜉", label: "Рестарт", command: "omegonel-shutdown --reboot || systemctl reboot" },
        { icon: "󰐥", label: "Выкл", command: "omegonel-shutdown || systemctl poweroff" }
    ]

    function open() {
        root.showing = true
        root.devicesOpen = false
        root.refresh()
    }

    function close() {
        root.showing = false
        root.pending = null
        root.password = ""
        root.devicesOpen = false
    }

    function toggle() {
        root.showing ? root.close() : root.open()
    }

    function refresh() {
        root.refreshData()
        root.refreshBrightness()
    }

    function refreshData() {
        if (!itemsProc.running)
            itemsProc.running = true
        if (!audioProc.running)
            audioProc.running = true
    }

    function refreshBrightness() {
        if (!brightGet.running && !brightSet.running)
            brightGet.running = true
    }

    function runAction(action, extra) {
        if (!action || root.busy)
            return
        let argv = [
            "/home/thronel/.config/waybar/scripts/network_action.sh",
            action
        ]
        if (extra !== undefined && extra !== null)
            argv.push(extra)
        root.busy = true
        actionProc.command = argv
        actionProc.running = true
    }

    function activate(item) {
        if (!item)
            return

        // Защищённая сеть без сохранённого профиля — спрашиваем пароль
        // прямо в карточке, без rofi.
        if (item.kind === "wifi" && item.secured && !item.saved) {
            root.pending = item
            root.password = ""
            Qt.callLater(function() {
                passwordInput.forceActiveFocus()
            })
            return
        }

        root.runAction(item.action)
    }

    function submitPassword() {
        if (!root.pending)
            return
        root.runAction("connectpw:" + root.pending.label, root.password)
    }

    function iconColor(item) {
        if (!item)
            return "#80ffffff"
        if (item.kind === "wifi")
            return "#b4befe"
        if (item.kind === "connection")
            return "#7be9ca"
        return "#80ffffff"
    }

    function selectSink(name) {
        if (!name || root.busy)
            return
        root.busy = true
        root.devicesOpen = false
        audioActionProc.command = [
            "/home/thronel/.config/waybar/scripts/audio_action.sh",
            name
        ]
        audioActionProc.running = true
    }

    function previewBrightness(x) {
        let width = Math.max(1, brightnessSlider.width)
        let value = Math.round(Math.max(0, Math.min(1, x / width)) * 100)
        root.brightness = value
    }

    function commitBrightness(x) {
        root.previewBrightness(x)
        root.applyBrightness(root.brightness)
    }

    function applyBrightness(value) {
        if (root.brightnessBusy)
            return
        let level = Math.max(0, Math.min(100, Math.round(value)))
        root.brightness = level
        root.brightnessBusy = true
        brightSet.command = ["bash", "-lc", "exec monbright set " + level]
        brightSet.running = true
    }

    function runPower(command) {
        if (!command || root.busy)
            return
        root.busy = true
        root.close()
        powerProc.command = ["bash", "-lc", command]
        powerProc.running = true
    }

    IpcHandler {
        target: "control"

        function toggle(): void {
            root.toggle()
        }

        function open(): void {
            root.open()
        }

        function close(): void {
            root.close()
        }

        function refresh(): void {
            root.refresh()
        }

        function brightness(value: int): void {
            root.applyBrightness(value)
        }
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.showing
        onActivated: root.close()
    }

    mask: Region {
        item: root.showing ? catcher : null
    }

    MouseArea {
        id: catcher

        anchors.fill: parent
        onClicked: root.close()
    }

    // ------------------------------------------------------------------
    // Данные
    // ------------------------------------------------------------------
    Process {
        id: itemsProc

        command: ["bash", "-c", "exec ~/.config/waybar/scripts/network_items.py"]

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.payload = JSON.parse(this.text)
                } catch (e) {
                    root.payload = ({ "items": [] })
                }
            }
        }
    }

    Process {
        id: audioProc

        command: ["bash", "-c", "exec ~/.config/waybar/scripts/audio_devices.py"]

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.audioPayload = JSON.parse(this.text)
                } catch (e) {
                    root.audioPayload = ({ "items": [] })
                }
            }
        }
    }

    Process {
        id: brightGet

        command: ["bash", "-lc", "exec monbright get"]

        stdout: StdioCollector {
            onStreamFinished: {
                let value = parseInt(this.text.trim(), 10)
                if (!isNaN(value) && !root.brightnessBusy && !root.brightnessDragging)
                    root.brightness = Math.max(0, Math.min(100, value))
            }
        }
    }

    Process {
        id: brightSet

        onRunningChanged: {
            if (running)
                return
            root.brightnessBusy = false
            if (root.showing)
                root.refreshBrightness()
        }
    }

    Timer {
        interval: 3000
        repeat: true
        running: root.showing
        onTriggered: root.refreshData()
    }

    Process {
        id: actionProc

        onRunningChanged: {
            if (running)
                return
            root.busy = false
            root.pending = null
            root.password = ""
            root.refresh()
        }
    }

    Process {
        id: audioActionProc

        onRunningChanged: {
            if (running)
                return
            root.busy = false
            root.refresh()
        }
    }

    Process {
        id: powerProc

        onRunningChanged: {
            if (!running)
                root.busy = false
        }
    }

    // ------------------------------------------------------------------
    // Карточка
    // ------------------------------------------------------------------
    Rectangle {
        id: card

        x: root.width - width - 52
        y: root.showing ? 38 : 26
        width: root.cardWidth
        height: root.cardHeight
        radius: 18
        color: "#121820"
        border.width: 1
        border.color: "#1fffffff"

        opacity: root.showing ? 1 : 0
        scale: root.showing ? 1 : 0.94
        transformOrigin: Item.TopLeft
        enabled: root.showing

        Behavior on opacity {
            NumberAnimation {
                duration: 150
                easing.type: Easing.OutCubic
            }
        }

        Behavior on y {
            NumberAnimation {
                duration: 220
                easing.type: Easing.OutCubic
            }
        }

        Behavior on scale {
            NumberAnimation {
                duration: 240
                easing.type: Easing.OutBack
                easing.overshoot: 1.05
            }
        }

        // Поглощает клики по самой карточке
        MouseArea {
            anchors.fill: parent
        }

        Text {
            x: 18
            y: 14
            text: "Управление"
            color: "#ffffff"
            font.pixelSize: 15
            font.bold: true
        }

        Text {
            x: 18
            y: 37
            width: card.width - 92
            text: root.payload && root.payload.status ? root.payload.status : ""
            elide: Text.ElideRight
            color: "#80ffffff"
            font.pixelSize: 10
        }

        // Обновить
        Rectangle {
            x: card.width - 72
            y: 10
            width: 28
            height: 28
            radius: 14
            color: refreshMouse.containsMouse ? "#14ffffff" : "transparent"

            Behavior on color {
                ColorAnimation { duration: 120 }
            }

            Text {
                anchors.centerIn: parent
                text: "\uF021"
                color: "#80ffffff"
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 15
            }

            MouseArea {
                id: refreshMouse

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.refresh()
            }
        }

        // Закрыть
        Rectangle {
            x: card.width - 40
            y: 10
            width: 28
            height: 28
            radius: 14
            color: closeMouse.containsMouse ? "#14ffffff" : "transparent"

            Behavior on color {
                ColorAnimation { duration: 120 }
            }

            Text {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -1
                text: "×"
                color: "#80ffffff"
                font.pixelSize: 19
            }

            MouseArea {
                id: closeMouse

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.close()
            }
        }

        Rectangle {
            x: 18
            y: 58
            width: card.width - 36
            height: 1
            color: "#14ffffff"
        }

        // ------------------------------------------------------------------
        // Сеть
        // ------------------------------------------------------------------
        ListView {
            id: list

            x: 12
            y: 70
            width: card.width - 24
            height: root.netHeight
            spacing: 2
            clip: true
            visible: root.pending === null
            model: root.items
            boundsBehavior: Flickable.StopAtBounds

            delegate: Rectangle {
                id: row

                required property var modelData

                width: ListView.view.width
                height: 38
                radius: 10
                color: rowMouse.containsMouse ? "#14ffffff" : "transparent"

                Behavior on color {
                    ColorAnimation { duration: 120 }
                }

                Text {
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.icon || ""
                    color: root.iconColor(row.modelData)
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 15
                }

                Text {
                    x: 38
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 38 - rowSub.width - 26
                    text: row.modelData.label || ""
                    elide: Text.ElideRight
                    color: row.modelData.kind === "wifi" && row.modelData.in_use
                        ? "#7be9ca"
                        : "#ffffff"
                    font.pixelSize: 12
                    font.bold: row.modelData.kind === "connection"
                }

                Text {
                    id: rowSub

                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.sub || ""
                    color: "#80ffffff"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 10
                }

                MouseArea {
                    id: rowMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    enabled: !root.busy
                    onClicked: root.activate(row.modelData)
                }
            }
        }

        // ------------------------------------------------------------------
        // Ввод пароля для защищённой сети
        // ------------------------------------------------------------------
        Item {
            x: 0
            y: 70
            width: card.width
            height: 118
            visible: root.pending !== null

            Text {
                x: 18
                y: 0
                width: card.width - 36
                elide: Text.ElideRight
                text: "Пароль для «" + (root.pending ? root.pending.label : "") + "»"
                color: "#ffffff"
                font.pixelSize: 12
                font.bold: true
            }

            Rectangle {
                x: 18
                y: 26
                width: card.width - 36
                height: 36
                radius: 10
                color: "#0cffffff"
                border.width: 1
                border.color: passwordInput.activeFocus ? "#7be9ca" : "#1affffff"

                TextInput {
                    id: passwordInput

                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    echoMode: TextInput.Password
                    passwordCharacter: "•"
                    color: "#ffffff"
                    selectionColor: "#7be9ca"
                    selectedTextColor: "#14201b"
                    font.pixelSize: 13
                    onTextChanged: root.password = text
                    onAccepted: root.submitPassword()
                }
            }

            Rectangle {
                x: 18
                y: 74
                width: (card.width - 44) / 2
                height: 32
                radius: 10
                color: cancelMouse.containsMouse ? "#14ffffff" : "#0cffffff"

                Behavior on color {
                    ColorAnimation { duration: 120 }
                }

                Text {
                    anchors.centerIn: parent
                    text: "Отмена"
                    color: "#80ffffff"
                    font.pixelSize: 11
                    font.bold: true
                }

                MouseArea {
                    id: cancelMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.pending = null
                        root.password = ""
                    }
                }
            }

            Rectangle {
                x: 18 + (card.width - 44) / 2 + 8
                y: 74
                width: (card.width - 44) / 2
                height: 32
                radius: 10
                color: connectMouse.containsMouse ? "#8ff0d2" : "#7be9ca"

                Behavior on color {
                    ColorAnimation { duration: 120 }
                }

                Text {
                    anchors.centerIn: parent
                    text: root.busy ? "Подключение…" : "Подключить"
                    color: "#14201b"
                    font.pixelSize: 11
                    font.bold: true
                }

                MouseArea {
                    id: connectMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    enabled: !root.busy
                    onClicked: root.submitPassword()
                }
            }
        }

        // ------------------------------------------------------------------
        // Яркость
        // ------------------------------------------------------------------
        Text {
            x: 18
            y: root.brightnessTop
            text: "󰃠"
            color: "#7be9ca"
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 15
        }

        Text {
            x: 42
            y: root.brightnessTop + 1
            text: "Яркость"
            color: "#ffffff"
            font.pixelSize: 11
            font.bold: true
        }

        Text {
            anchors.right: parent.right
            anchors.rightMargin: 18
            y: root.brightnessTop + 1
            text: root.brightness + "%"
            color: root.brightnessBusy ? "#80ffffff" : "#7be9ca"
            font.pixelSize: 11
            font.bold: true
        }

        Item {
            id: brightnessSlider

            x: 18
            y: root.brightnessTop + 26
            width: card.width - 36
            height: 20

            Rectangle {
                id: brightnessTrack

                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: 6
                radius: 3
                color: "#26ffffff"

                Rectangle {
                    width: parent.width * root.brightness / 100
                    height: parent.height
                    radius: 3
                    color: root.brightnessBusy ? "#80ffffff" : "#7be9ca"

                    Behavior on width {
                        NumberAnimation { duration: 80 }
                    }
                }
            }

            Rectangle {
                width: 14
                height: 14
                radius: 7
                anchors.verticalCenter: parent.verticalCenter
                x: (parent.width - width) * root.brightness / 100
                color: root.brightnessBusy ? "#80ffffff" : "#7be9ca"
                border.width: 2
                border.color: "#121820"
            }

            MouseArea {
                anchors.fill: parent
                enabled: !root.brightnessBusy
                cursorShape: Qt.PointingHandCursor
                onPressed: function(mouse) {
                    root.brightnessDragging = true
                    root.previewBrightness(mouse.x)
                }
                onPositionChanged: function(mouse) {
                    if (pressed)
                        root.previewBrightness(mouse.x)
                }
                onReleased: function(mouse) {
                    root.brightnessDragging = false
                    root.commitBrightness(mouse.x)
                }
            }
        }

        // ------------------------------------------------------------------
        // Устройства воспроизведения
        // ------------------------------------------------------------------
        Rectangle {
            x: 12
            y: root.audioTop
            width: card.width - 24
            height: 40
            radius: 10
            color: audioMouse.containsMouse ? "#14ffffff" : "transparent"

            Behavior on color {
                ColorAnimation { duration: 120 }
            }

            Text {
                x: 12
                y: 11
                text: "󰓃"
                color: "#b4befe"
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 15
            }

            Text {
                x: 38
                y: 5
                text: "Вывод звука"
                color: "#80ffffff"
                font.pixelSize: 9
            }

            Text {
                x: 38
                y: 18
                width: parent.width - 38 - 30
                text: root.currentSink ? root.currentSink.label : "Устройства не найдены"
                elide: Text.ElideRight
                color: "#ffffff"
                font.pixelSize: 12
                font.bold: true
            }

            Text {
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                text: root.devicesOpen ? "󰅀" : "󰅁"
                color: "#80ffffff"
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 13
            }

            MouseArea {
                id: audioMouse

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    root.devicesOpen = !root.devicesOpen
                    if (root.devicesOpen)
                        root.refresh()
                }
            }
        }

        Item {
            x: 12
            y: root.audioListTop
            width: card.width - 24
            height: root.audioListHeight
            visible: root.devicesOpen
            clip: true

            Column {
                width: parent.width
                spacing: 2

                Repeater {
                    model: root.audioItems.slice(0, 4)

                    delegate: Rectangle {
                        required property var modelData

                        width: root.cardWidth - 24
                        height: 32
                        radius: 8
                        color: modelData.active
                            ? "#1a7be9ca"
                            : (deviceMouse.containsMouse ? "#14ffffff" : "transparent")

                        Behavior on color {
                            ColorAnimation { duration: 120 }
                        }

                        Text {
                            x: 12
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.active ? "󰄬" : " "
                            color: "#7be9ca"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 13
                        }

                        Text {
                            x: 34
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 34 - 12
                            text: modelData.label || modelData.name || ""
                            elide: Text.ElideRight
                            color: "#ffffff"
                            font.pixelSize: 11
                        }

                        MouseArea {
                            id: deviceMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            enabled: !root.busy
                            onClicked: root.selectSink(modelData.name)
                        }
                    }
                }
            }
        }

        // ------------------------------------------------------------------
        // Питание
        // ------------------------------------------------------------------
        Text {
            x: 18
            y: root.powerTop
            text: "Питание"
            color: "#80ffffff"
            font.pixelSize: 9
        }

        Row {
            x: 18
            y: root.powerTop + 16
            width: card.width - 36
            spacing: 8

            Repeater {
                model: root.powerActions

                delegate: Rectangle {
                    required property var modelData

                    width: (root.cardWidth - 36 - 24) / 4
                    height: 38
                    radius: 10
                    color: powerMouse.containsMouse ? "#14ffffff" : "#0cffffff"

                    Behavior on color {
                        ColorAnimation { duration: 120 }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 4
                        text: modelData.icon
                        color: "#ffffff"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 15
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 23
                        text: modelData.label
                        color: "#80ffffff"
                        font.pixelSize: 9
                    }

                    MouseArea {
                        id: powerMouse

                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        enabled: !root.busy
                        onClicked: root.runPower(modelData.command)
                    }
                }
            }
        }
    }
}
