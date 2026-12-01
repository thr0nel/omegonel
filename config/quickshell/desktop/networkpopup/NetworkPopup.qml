// Меню управления сетью для Waybar — такая же карточка-попап, как календарь.
// Управление из Waybar:
//   qs ipc -c desktop call network toggle
//
// Данные: ~/.config/waybar/scripts/network_items.py (JSON)
// Действия: ~/.config/waybar/scripts/network_action.sh <action> [пароль]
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
    WlrLayershell.namespace: "network-popup"
    WlrLayershell.keyboardFocus: root.showing
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None

    property bool showing: false
    property var payload: ({ "items": [] })
    property var pending: null
    property string password: ""
    property bool busy: false

    readonly property int cardWidth: 336
    readonly property int rowStep: 42
    readonly property var items: root.payload && root.payload.items ? root.payload.items : []
    readonly property int itemsHeight: Math.min(Math.max(root.items.length, 1) * rowStep, 336)
    readonly property int contentHeight: root.pending ? 118 : root.itemsHeight

    function open() {
        root.showing = true
        root.refresh()
    }

    function close() {
        root.showing = false
        root.pending = null
        root.password = ""
    }

    function toggle() {
        root.showing ? root.close() : root.open()
    }

    function refresh() {
        if (!itemsProc.running)
            itemsProc.running = true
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

    IpcHandler {
        target: "network"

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

    Timer {
        interval: 3000
        repeat: true
        running: root.showing
        onTriggered: root.refresh()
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

    // ------------------------------------------------------------------
    // Карточка
    // ------------------------------------------------------------------
    Rectangle {
        id: card

        x: root.width - width - 52
        y: root.showing ? 38 : 26
        width: root.cardWidth
        height: 70 + root.contentHeight + 12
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
            text: "Сеть"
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
        // Список пунктов
        // ------------------------------------------------------------------
        ListView {
            id: list

            x: 12
            y: 70
            width: card.width - 24
            height: root.itemsHeight
            spacing: 4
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
    }
}
