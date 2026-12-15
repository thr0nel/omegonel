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
// Яркость: ~/.local/bin/monbright get / ~/.local/bin/monbright set <0–100>
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Bluetooth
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
    property var modem: ({
        "present": false,
        "enabled": false,
        "connected": false,
        "signal": null,
        "operator": "",
        "tech": "",
        "status": "Модем не найден"
    })
    property bool modemBusy: false

    // Карточка центра управления — 75% экрана по ширине и высоте, по центру.
    readonly property int cardPad: 24
    readonly property int cardWidth: Math.round(root.width * 0.75)
    readonly property int cardHeight: Math.round(root.height * 0.75)
    readonly property int rowStep: 44
    readonly property int netMaxRows: 4
    readonly property int colGap: 24
    readonly property int colWidth: Math.floor((root.cardWidth - root.cardPad * 2 - root.colGap) / 2)
    readonly property int contentTop: 104
    readonly property int audioTop: root.contentTop + root.rowStep * root.netMaxRows + 14
    readonly property int audioListTop: root.audioTop + 50
    readonly property int rightX: root.cardPad + root.colWidth + root.colGap
    readonly property int powerTop: root.cardHeight - root.cardPad - 124
    readonly property int bluetoothTop: root.contentTop + 110
    // Правая колонка ниже яркости поделена на две половины:
    // слева Bluetooth, справа Мобильные данные (второй тумблер в той же строке).
    readonly property int halfWidth: Math.floor((root.colWidth - 20) / 2)
    readonly property int modemX: root.rightX + root.halfWidth + 20
    readonly property int modemTop: root.bluetoothTop
    readonly property var btAdapter: Bluetooth.defaultAdapter
    readonly property var btConnectedNames: {
        if (!root.btAdapter || !root.btAdapter.enabled)
            return []
        const vals = root.btAdapter.devices ? root.btAdapter.devices.values : []
        const out = []
        for (let i = 0; i < vals.length; i++) {
            if (vals[i].connected)
                out.push(vals[i].name || vals[i].deviceName || vals[i].address)
        }
        return out
    }
    readonly property var btDevices: {
        if (!root.btAdapter)
            return []
        const vals = root.btAdapter.devices ? root.btAdapter.devices.values : []
        const out = []
        for (let i = 0; i < vals.length; i++) {
            if (vals[i].bonded || vals[i].paired || vals[i].connected)
                out.push(vals[i])
        }
        out.sort(function(a, b) {
            return (b.connected ? 1 : 0) - (a.connected ? 1 : 0)
        })
        return out.slice(0, 2)
    }
    readonly property var items: root.payload && root.payload.items ? root.payload.items : []
    readonly property var audioItems: root.audioPayload && root.audioPayload.items ? root.audioPayload.items : []
    readonly property int netHeight: Math.min(Math.max(root.items.length, 1), root.netMaxRows) * root.rowStep
    readonly property int netBlockHeight: root.rowStep * root.netMaxRows
    readonly property int audioListHeight: root.devicesOpen
        ? Math.min(Math.max(root.audioItems.length, 1), 4) * 38 - 2
        : 0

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
        root.refreshModem()
    }

    function refreshModem() {
        if (!modemStatusProc.running)
            modemStatusProc.running = true
    }

    function toggleModem() {
        if (root.modemBusy || !root.modem || root.modem.present !== true)
            return
        const wantOn = root.modem.enabled !== true
        root.modemBusy = true
        modemActionProc.command = [
            "/home/thronel/.config/waybar/scripts/modem.sh",
            wantOn ? "on" : "off"
        ]
        modemActionProc.running = true
    }

    function modemIcon() {
        if (!root.modem || root.modem.present !== true || root.modem.enabled !== true)
            return "󰞃"
        const t = (root.modem.tech || "").toUpperCase()
        if (t === "LTE")
            return "󰜔"
        if (t === "3G")
            return "󰜓"
        if (t === "2G")
            return "󰜒"
        return "󰢾"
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
        brightSet.command = ["bash", "-lc", "exec /home/thronel/.local/bin/monbright set " + level]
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

        function toggleBluetooth(): void {
            if (root.btAdapter)
                root.btAdapter.enabled = !root.btAdapter.enabled
        }

        function toggleModem(): void {
            root.toggleModem()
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
        id: modemStatusProc

        command: ["/home/thronel/.config/waybar/scripts/modem.sh", "status"]

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.modem = JSON.parse(this.text)
                } catch (e) {
                }
            }
        }
    }

    Process {
        id: modemActionProc

        onRunningChanged: {
            if (running)
                return
            root.modemBusy = false
            if (root.showing)
                root.refreshModem()
        }
    }

    Component.onCompleted: root.refreshModem()

    Process {
        id: brightGet

        command: ["bash", "-lc", "exec /home/thronel/.local/bin/monbright get"]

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

        x: (root.width - width) / 2
        y: (root.height - height) / 2
        width: root.cardWidth
        height: root.cardHeight
        radius: 24
        color: "#121820"
        border.width: 1
        border.color: "#1fffffff"

        opacity: root.showing ? 1 : 0
        scale: root.showing ? 1 : 0.94
        transformOrigin: Item.Center
        enabled: root.showing

        Behavior on opacity {
            NumberAnimation {
                duration: 150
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
            x: root.cardPad + 4
            y: 18
            text: "Управление"
            color: "#ffffff"
            font.pixelSize: 24
            font.bold: true
        }

        Text {
            x: root.cardPad + 4
            y: 52
            width: card.width - root.cardPad * 2 - 100
            text: root.payload && root.payload.status ? root.payload.status : ""
            elide: Text.ElideRight
            color: "#80ffffff"
            font.pixelSize: 13
        }

        // Обновить
        Rectangle {
            x: card.width - 100
            y: 18
            width: 38
            height: 38
            radius: 19
            color: refreshMouse.containsMouse ? "#14ffffff" : "transparent"

            Behavior on color {
                ColorAnimation { duration: 120 }
            }

            Text {
                anchors.centerIn: parent
                text: "\uF021"
                color: "#80ffffff"
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 20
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
            x: card.width - 54
            y: 18
            width: 38
            height: 38
            radius: 19
            color: closeMouse.containsMouse ? "#14ffffff" : "transparent"

            Behavior on color {
                ColorAnimation { duration: 120 }
            }

            Text {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -1
                text: "×"
                color: "#80ffffff"
                font.pixelSize: 26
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
            x: root.cardPad
            y: 88
            width: card.width - root.cardPad * 2
            height: 1
            color: "#14ffffff"
        }

        // ------------------------------------------------------------------
        // Сеть (левая колонка)
        // ------------------------------------------------------------------
        ListView {
            id: list

            x: root.cardPad
            y: root.contentTop
            width: root.colWidth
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
                height: root.rowStep - 2
                radius: 12
                color: rowMouse.containsMouse ? "#14ffffff" : "transparent"

                Behavior on color {
                    ColorAnimation { duration: 120 }
                }

                Text {
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.icon || ""
                    color: root.iconColor(row.modelData)
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 20
                }

                Text {
                    x: 48
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 48 - rowSub.width - 30
                    text: row.modelData.label || ""
                    elide: Text.ElideRight
                    color: row.modelData.kind === "wifi" && row.modelData.in_use
                        ? "#7be9ca"
                        : "#ffffff"
                    font.pixelSize: 16
                    font.bold: row.modelData.kind === "connection"
                }

                Text {
                    id: rowSub

                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.sub || ""
                    color: "#80ffffff"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 13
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
            x: root.cardPad
            y: root.contentTop
            width: root.colWidth
            height: root.netBlockHeight
            visible: root.pending !== null

            Text {
                x: 0
                y: 0
                width: root.colWidth
                elide: Text.ElideRight
                text: "Пароль для «" + (root.pending ? root.pending.label : "") + "»"
                color: "#ffffff"
                font.pixelSize: 16
                font.bold: true
            }

            Rectangle {
                x: 0
                y: 32
                width: root.colWidth
                height: 52
                radius: 12
                color: "#0cffffff"
                border.width: 1
                border.color: passwordInput.activeFocus ? "#7be9ca" : "#1affffff"

                TextInput {
                    id: passwordInput

                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    verticalAlignment: TextInput.AlignVCenter
                    echoMode: TextInput.Password
                    passwordCharacter: "•"
                    color: "#ffffff"
                    selectionColor: "#7be9ca"
                    selectedTextColor: "#14201b"
                    font.pixelSize: 17
                    onTextChanged: root.password = text
                    onAccepted: root.submitPassword()
                }
            }

            Rectangle {
                x: 0
                y: 98
                width: (root.colWidth - 10) / 2
                height: 44
                radius: 12
                color: cancelMouse.containsMouse ? "#14ffffff" : "#0cffffff"

                Behavior on color {
                    ColorAnimation { duration: 120 }
                }

                Text {
                    anchors.centerIn: parent
                    text: "Отмена"
                    color: "#80ffffff"
                    font.pixelSize: 14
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
                x: (root.colWidth - 10) / 2 + 10
                y: 98
                width: (root.colWidth - 10) / 2
                height: 44
                radius: 12
                color: connectMouse.containsMouse ? "#8ff0d2" : "#7be9ca"

                Behavior on color {
                    ColorAnimation { duration: 120 }
                }

                Text {
                    anchors.centerIn: parent
                    text: root.busy ? "Подключение…" : "Подключить"
                    color: "#14201b"
                    font.pixelSize: 14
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
        // Устройства воспроизведения (левая колонка)
        // ------------------------------------------------------------------
        Rectangle {
            x: root.cardPad
            y: root.audioTop
            width: root.colWidth
            height: 50
            radius: 12
            color: audioMouse.containsMouse ? "#14ffffff" : "transparent"

            Behavior on color {
                ColorAnimation { duration: 120 }
            }

            Text {
                x: 14
                y: 15
                text: "󰓃"
                color: "#b4befe"
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 20
            }

            Text {
                x: 46
                y: 7
                text: "Вывод звука"
                color: "#80ffffff"
                font.pixelSize: 12
            }

            Text {
                x: 46
                y: 23
                width: parent.width - 46 - 32
                text: root.currentSink ? root.currentSink.label : "Устройства не найдены"
                elide: Text.ElideRight
                color: "#ffffff"
                font.pixelSize: 15
                font.bold: true
            }

            Text {
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                text: root.devicesOpen ? "󰅀" : "󰅁"
                color: "#80ffffff"
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 16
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
            x: root.cardPad
            y: root.audioListTop
            width: root.colWidth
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

                        width: root.colWidth
                        height: 36
                        radius: 10
                        color: modelData.active
                            ? "#1a7be9ca"
                            : (deviceMouse.containsMouse ? "#14ffffff" : "transparent")

                        Behavior on color {
                            ColorAnimation { duration: 120 }
                        }

                        Text {
                            x: 14
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.active ? "󰄬" : " "
                            color: "#7be9ca"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 17
                        }

                        Text {
                            x: 42
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 42 - 14
                            text: modelData.label || modelData.name || ""
                            elide: Text.ElideRight
                            color: "#ffffff"
                            font.pixelSize: 14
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
        // Яркость (правая колонка)
        // ------------------------------------------------------------------
        Text {
            x: root.rightX
            y: root.contentTop + 4
            text: "󰃠"
            color: "#7be9ca"
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 22
        }

        Text {
            x: root.rightX + 34
            y: root.contentTop + 5
            text: "Яркость"
            color: "#ffffff"
            font.pixelSize: 16
            font.bold: true
        }

        Text {
            anchors.right: parent.right
            anchors.rightMargin: root.cardPad
            y: root.contentTop + 5
            text: root.brightness + "%"
            color: root.brightnessBusy ? "#80ffffff" : "#7be9ca"
            font.pixelSize: 16
            font.bold: true
        }

        Item {
            id: brightnessSlider

            x: root.rightX
            y: root.contentTop + 50
            width: root.colWidth
            height: 32

            Rectangle {
                id: brightnessTrack

                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: 8
                radius: 4
                color: "#26ffffff"

                Rectangle {
                    width: parent.width * root.brightness / 100
                    height: parent.height
                    radius: 4
                    color: root.brightnessBusy ? "#80ffffff" : "#7be9ca"

                    Behavior on width {
                        NumberAnimation { duration: 80 }
                    }
                }
            }

            Rectangle {
                width: 22
                height: 22
                radius: 11
                anchors.verticalCenter: parent.verticalCenter
                x: (parent.width - width) * root.brightness / 100
                color: root.brightnessBusy ? "#80ffffff" : "#7be9ca"
                border.width: 3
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
        // Bluetooth (правая колонка, левая половина)
        // ------------------------------------------------------------------
        Text {
            x: root.rightX
            y: root.bluetoothTop
            text: "󰂯"
            color: root.btAdapter && root.btAdapter.enabled ? "#b4befe" : "#80ffffff"
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 22
        }

        Text {
            x: root.rightX + 34
            y: root.bluetoothTop + 1
            text: "Bluetooth"
            color: "#ffffff"
            font.pixelSize: 16
            font.bold: true
        }

        Text {
            x: root.rightX + root.halfWidth - 56 - 8 - width
            y: root.bluetoothTop + 4
            text: root.btAdapter
                ? (root.btAdapter.enabled ? "Вкл" : "Выкл")
                : "Нет адаптера"
            color: root.btAdapter && root.btAdapter.enabled ? "#7be9ca" : "#80ffffff"
            font.pixelSize: 13
            font.bold: true
        }

        // Переключатель питания адаптера
        Rectangle {
            id: btSwitch

            x: root.rightX + root.halfWidth - 56
            y: root.bluetoothTop
            width: 56
            height: 30
            radius: 15
            opacity: root.btAdapter ? 1 : 0.4
            color: root.btAdapter && root.btAdapter.enabled ? "#7be9ca" : "#26ffffff"

            Behavior on color {
                ColorAnimation { duration: 150 }
            }

            Rectangle {
                width: 24
                height: 24
                radius: 12
                y: 3
                x: root.btAdapter && root.btAdapter.enabled ? parent.width - width - 3 : 3
                color: root.btAdapter && root.btAdapter.enabled ? "#14201b" : "#80ffffff"

                Behavior on x {
                    NumberAnimation {
                        duration: 150
                        easing.type: Easing.OutCubic
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                enabled: root.btAdapter !== null
                onClicked: {
                    if (root.btAdapter)
                        root.btAdapter.enabled = !root.btAdapter.enabled
                }
            }
        }

        Text {
            x: root.rightX
            y: root.bluetoothTop + 36
            width: root.halfWidth
            elide: Text.ElideRight
            text: !root.btAdapter
                ? "Адаптер не найден"
                : (!root.btAdapter.enabled
                    ? "Bluetooth выключен"
                    : (root.btConnectedNames.length > 0
                        ? "Подключено: " + root.btConnectedNames.join(", ")
                        : "Нет подключённых устройств"))
            color: root.btConnectedNames.length > 0 ? "#7be9ca" : "#80ffffff"
            font.pixelSize: 13
        }

        Repeater {
            model: root.btAdapter && root.btAdapter.enabled ? root.btDevices : []

            delegate: Rectangle {
                id: btRow

                required property var modelData

                x: root.rightX
                y: root.bluetoothTop + 66 + index * 40
                width: root.halfWidth
                height: 36
                radius: 10
                color: modelData.connected
                    ? "#1a7be9ca"
                    : (btMouse.containsMouse ? "#14ffffff" : "transparent")

                Behavior on color {
                    ColorAnimation { duration: 120 }
                }

                Text {
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰂱"
                    color: modelData.connected ? "#7be9ca" : "#80ffffff"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 16
                }

                Text {
                    x: 38
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 38 - btSub.width - 24
                    elide: Text.ElideRight
                    text: modelData.name || modelData.deviceName || modelData.address || ""
                    color: "#ffffff"
                    font.pixelSize: 14
                }

                Text {
                    id: btSub

                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.connected ? "Подключено" : ""
                    color: "#7be9ca"
                    font.pixelSize: 12
                }

                MouseArea {
                    id: btMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (modelData.connected)
                            modelData.disconnect()
                        else
                            modelData.connect()
                    }
                }
            }
        }

        // ------------------------------------------------------------------
        // Мобильные данные (правая колонка, правая половина)
        // ------------------------------------------------------------------
        Text {
            x: root.modemX
            y: root.modemTop
            text: root.modemIcon()
            color: root.modem && root.modem.enabled ? "#b4befe" : "#80ffffff"
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 22
        }

        Text {
            x: root.modemX + 34
            y: root.modemTop + 1
            width: root.halfWidth - 34 - 56 - 8
            elide: Text.ElideRight
            text: "Мобильные данные"
            color: "#ffffff"
            font.pixelSize: 15
            font.bold: true
        }

        // Переключатель мобильных данных (WWAN-радио)
        Rectangle {
            id: modemSwitch

            x: root.modemX + root.halfWidth - 56
            y: root.modemTop
            width: 56
            height: 30
            radius: 15
            opacity: root.modem && root.modem.present === true ? 1 : 0.4
            color: root.modem && root.modem.enabled === true ? "#7be9ca" : "#26ffffff"

            Behavior on color {
                ColorAnimation { duration: 150 }
            }

            Rectangle {
                width: 24
                height: 24
                radius: 12
                y: 3
                x: root.modem && root.modem.enabled === true ? parent.width - width - 3 : 3
                color: root.modem && root.modem.enabled === true ? "#14201b" : "#80ffffff"

                Behavior on x {
                    NumberAnimation {
                        duration: 150
                        easing.type: Easing.OutCubic
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                enabled: root.modem && root.modem.present === true && !root.modemBusy
                onClicked: root.toggleModem()
            }
        }

        Text {
            x: root.modemX
            y: root.modemTop + 36
            width: root.halfWidth
            elide: Text.ElideRight
            text: root.modemBusy
                ? "Переключение…"
                : (root.modem && root.modem.status ? root.modem.status : "Модем не найден")
            color: root.modem && root.modem.enabled && root.modem.connected
                ? "#7be9ca"
                : "#80ffffff"
            font.pixelSize: 13
        }

        // ------------------------------------------------------------------
        // Питание (правая колонка)
        // ------------------------------------------------------------------
        Text {
            x: root.rightX
            y: root.powerTop
            text: "Питание"
            color: "#80ffffff"
            font.pixelSize: 12
        }

        Row {
            x: root.rightX
            y: root.powerTop + 18
            width: root.colWidth
            spacing: 10

            Repeater {
                model: root.powerActions

                delegate: Rectangle {
                    required property var modelData

                    width: (root.colWidth - 30) / 4
                    height: 84
                    radius: 14
                    color: powerMouse.containsMouse ? "#14ffffff" : "#0cffffff"

                    Behavior on color {
                        ColorAnimation { duration: 120 }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 12
                        text: modelData.icon
                        color: "#ffffff"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 24
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 48
                        text: modelData.label
                        color: "#80ffffff"
                        font.pixelSize: 12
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
