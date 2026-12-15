pragma ComponentBehavior: Bound
// Нативная портретная звонилка Quickshell (конфиг `dialer`).
// Запуск: qs -n -d -c dialer (или ~/.local/bin/dialer).
// Состояние читается из ~/.local/bin/dialer-status (JSON), команды идут
// через mmcli (create-call / accept / hangup / send-dtmf).
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

ShellRoot {
    id: shell

    PanelWindow {
        id: root

        anchors {
            top: true
            left: true
            right: true
            bottom: true
        }

        color: "#0e1318"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "dialer"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        property var status: ({ "ok": false, "active": false, "calls": [] })
        readonly property bool hasCall: status.active === true
        readonly property string callPath: status.path || ""
        readonly property string callState: status.state || ""
        readonly property string callDir: status.direction || ""
        readonly property string callNumber: status.number || ""

        property string entered: ""
        property string lastNumber: ""
        property bool actionBusy: false
        property bool endedVisible: false
        property double activeSince: 0
        property double nowMs: Date.now()
        property string prevPath: ""
        property string prevState: ""

        readonly property var dtmfKeys: [
            "1", "2", "3",
            "4", "5", "6",
            "7", "8", "9",
            "*", "0", "#"
        ]

        function pressDigit(d) {
            if (root.entered.length < 24)
                root.entered += d
        }

        function backspace() {
            root.entered = root.entered.slice(0, -1)
        }

        function refresh() {
            if (statusProc.running)
                return
            statusProc.command = ["/home/thronel/.local/bin/dialer-status"]
            statusProc.running = true
        }

        function runAction(cmd) {
            if (actionProc.running)
                return
            root.actionBusy = true
            actionProc.command = cmd
            actionProc.running = true
        }

        function dial() {
            const num = root.entered.trim()
            if (!num || root.actionBusy)
                return
            root.lastNumber = num
            root.endedVisible = false
            root.runAction(["mmcli", "-m", "0", "--voice-create-call", "number=" + num])
        }

        function acceptCall() {
            if (!root.callPath || root.actionBusy)
                return
            root.runAction(["mmcli", "--call=" + root.callPath, "--accept"])
        }

        function hangupCall() {
            if (!root.callPath || root.actionBusy)
                return
            root.runAction(["mmcli", "--call=" + root.callPath, "--hangup"])
        }

        function sendDtmf(d) {
            if (!root.callPath || root.actionBusy)
                return
            root.runAction(["mmcli", "--call=" + root.callPath, "--send-dtmf=" + d])
        }

        function closeApp() {
            closeProc.running = true
        }

        function applyStatus(text) {
            let data
            try {
                data = JSON.parse(text)
            } catch (e) {
                return
            }
            if (!data || typeof data !== "object")
                return

            const wasActive = root.hasCall
            const oldPath = root.prevPath
            const oldState = root.prevState

            root.status = data

            const active = data.active === true
            const path = data.path || ""
            const st = data.state || ""

            if (active) {
                root.endedVisible = false
                endedTimer.stop()
                if (st === "active") {
                    if (path !== oldPath || oldState !== "active" || root.activeSince <= 0)
                        root.activeSince = Date.now()
                } else {
                    root.activeSince = 0
                }
            } else {
                root.activeSince = 0
                if (wasActive) {
                    root.endedVisible = true
                    endedTimer.restart()
                }
            }

            root.prevPath = path
            root.prevState = st
        }

        function stateLabel() {
            if (root.endedVisible && !root.hasCall)
                return "Вызов завершён"
            switch (root.callState) {
            case "ringing-in": return "Входящий вызов"
            case "ringing-out": return "Исходящий вызов…"
            case "dialing": return "Набор номера…"
            case "active": return "Разговор"
            case "held": return "Вызов удержан"
            case "waiting": return "Ожидание"
            default: return "Соединение…"
            }
        }

        function stateColor() {
            if (root.endedVisible && !root.hasCall)
                return "#f87171"
            if (root.callState === "active")
                return "#7be9ca"
            if (root.callState === "ringing-in")
                return "#facc15"
            return "#9ca3af"
        }

        function displayNumber() {
            if (root.hasCall)
                return root.callNumber || root.lastNumber || "Неизвестный номер"
            return root.entered.length > 0 ? root.entered : "Введите номер"
        }

        function timerText() {
            if (root.activeSince <= 0)
                return "00:00"
            const secs = Math.max(0, Math.floor((root.nowMs - root.activeSince) / 1000))
            const m = Math.floor(secs / 60)
            const s = secs % 60
            return (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s
        }

        Process {
            id: statusProc

            stdout: StdioCollector {
                onStreamFinished: root.applyStatus(this.text)
            }
        }

        Process {
            id: actionProc

            onRunningChanged: {
                if (running)
                    return
                root.actionBusy = false
                refreshTimer.restart()
            }
        }

        Process {
            id: closeProc

            command: ["qs", "kill", "-c", "dialer"]
        }

        Timer {
            interval: 800
            repeat: true
            running: true

            onTriggered: {
                root.nowMs = Date.now()
                root.refresh()
            }
        }

        Timer {
            id: refreshTimer

            interval: 350
            repeat: false

            onTriggered: root.refresh()
        }

        Timer {
            id: endedTimer

            interval: 2200
            repeat: false

            onTriggered: root.endedVisible = false
        }

        Timer {
            interval: 1000
            repeat: true
            running: true

            onTriggered: root.nowMs = Date.now()
        }

        Component.onCompleted: root.refresh()

        // ------------------------------------------------------------------
        // Поворот: портретный контент 720x1560 (stage.height x stage.width)
        // центрируем в окне 1560x720 и поворачиваем на 270° (90° против часовой).
        // Qt сам трансформирует hit-test/MouseArea, смещения ввода нет.
        // ------------------------------------------------------------------
        Item {
            id: stage

            anchors.fill: parent

            Rectangle {
                id: portrait

                width: stage.height
                height: stage.width
                x: (stage.width - width) / 2
                y: (stage.height - height) / 2
                rotation: 270
                transformOrigin: Item.Center
                color: "#0e1318"

                // ---------------------- Шапка ----------------------
                Item {
                    id: header

                    x: 0
                    y: 0
                    width: parent.width
                    height: 104

                    Text {
                        x: 32
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Телефон"
                        color: "#e5e7eb"
                        font.pixelSize: 26
                        font.bold: true
                    }

                    Text {
                        x: 32
                        y: 62
                        text: "Beeline · LTE"
                        color: "#6b7280"
                        font.pixelSize: 16
                    }

                    Rectangle {
                        id: closeBtn

                        x: parent.width - width - 28
                        anchors.verticalCenter: parent.verticalCenter
                        width: 64
                        height: 64
                        radius: 32
                        color: closeMouse.pressed ? "#334155" : "#1b2530"

                        Text {
                            anchors.centerIn: parent
                            text: "✕"
                            color: "#e5e7eb"
                            font.pixelSize: 28
                        }

                        MouseArea {
                            id: closeMouse

                            anchors.fill: parent
                            onClicked: root.closeApp()
                        }
                    }
                }

                // ---------------------- Набор номера ----------------------
                Item {
                    id: idleView

                    anchors.fill: parent
                    visible: !root.hasCall

                    Rectangle {
                        id: numberBox

                        x: 32
                        y: 136
                        width: parent.width - 64
                        height: 116
                        radius: 22
                        color: "#141d26"

                        Text {
                            anchors.fill: parent
                            anchors.leftMargin: 22
                            anchors.rightMargin: 22
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
                            text: root.displayNumber()
                            color: root.entered.length > 0 ? "#f8fafc" : "#4b5563"
                            font.pixelSize: 42
                            font.bold: root.entered.length > 0
                        }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 266
                        visible: root.endedVisible
                        text: "Вызов завершён"
                        color: "#f87171"
                        font.pixelSize: 22
                    }

                    Grid {
                        id: keypadGrid

                        x: (parent.width - width) / 2
                        y: 342
                        columns: 3
                        spacing: 20

                        Repeater {
                            model: root.dtmfKeys

                            delegate: Rectangle {
                                id: keyDelegate

                                required property string modelData

                                width: 172
                                height: 118
                                radius: 20
                                color: keyMouse.pressed ? "#334155" : "#1b2530"

                                Text {
                                    anchors.centerIn: parent
                                    text: keyDelegate.modelData
                                    color: "#f1f5f9"
                                    font.pixelSize: 40
                                }

                                MouseArea {
                                    id: keyMouse

                                    anchors.fill: parent
                                    onClicked: root.pressDigit(keyDelegate.modelData)
                                }
                            }
                        }
                    }

                    Item {
                        id: dialRow

                        x: (parent.width - width) / 2
                        y: 1000
                        width: 432
                        height: 100

                        Rectangle {
                            id: delBtn

                            x: 0
                            anchors.verticalCenter: parent.verticalCenter
                            width: 120
                            height: 100
                            radius: 24
                            color: delMouse.pressed ? "#334155" : "#1b2530"

                            Text {
                                anchors.centerIn: parent
                                text: "⌫"
                                color: "#e5e7eb"
                                font.pixelSize: 36
                            }

                            MouseArea {
                                id: delMouse

                                anchors.fill: parent
                                onClicked: root.backspace()
                            }
                        }

                        Rectangle {
                            id: callBtn

                            x: parent.width - width
                            anchors.verticalCenter: parent.verticalCenter
                            width: 280
                            height: 100
                            radius: 50
                            color: root.entered.length > 0
                                ? (callMouse.pressed ? "#16a34a" : "#22c55e")
                                : "#1f3a2c"

                            Text {
                                anchors.centerIn: parent
                                text: "Вызов"
                                color: root.entered.length > 0 ? "#052e16" : "#5f7f6c"
                                font.pixelSize: 30
                                font.bold: true
                            }

                            MouseArea {
                                id: callMouse

                                anchors.fill: parent
                                enabled: root.entered.length > 0 && !root.actionBusy
                                onClicked: root.dial()
                            }
                        }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 1180
                        text: "ModemManager · mmcli"
                        color: "#374151"
                        font.pixelSize: 16
                    }
                }

                // ---------------------- Экран вызова ----------------------
                Item {
                    id: callView

                    anchors.fill: parent
                    visible: root.hasCall

                    Text {
                        id: callStatusText

                        x: 30
                        y: 156
                        width: parent.width - 60
                        horizontalAlignment: Text.AlignHCenter
                        text: root.stateLabel()
                        color: root.stateColor()
                        font.pixelSize: 28
                        font.bold: true
                    }

                    Text {
                        id: callNumberText

                        x: 30
                        y: 212
                        width: parent.width - 60
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: root.callNumber || root.lastNumber || "Неизвестный номер"
                        color: "#f8fafc"
                        font.pixelSize: 46
                        font.bold: true
                    }

                    Text {
                        id: callTimerText

                        x: 30
                        y: 292
                        width: parent.width - 60
                        horizontalAlignment: Text.AlignHCenter
                        visible: root.callState === "active"
                        text: root.timerText()
                        color: "#7be9ca"
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 28
                    }

                    // DTMF-клавиатура для исходящего/активного вызова
                    Grid {
                        id: dtmfGrid

                        x: (parent.width - width) / 2
                        y: 432
                        columns: 3
                        spacing: 16
                        visible: root.callState !== "ringing-in"

                        Repeater {
                            model: root.dtmfKeys

                            delegate: Rectangle {
                                id: dtmfDelegate

                                required property string modelData

                                width: 164
                                height: 100
                                radius: 20
                                color: dtmfMouse.pressed ? "#334155" : "#1b2530"
                                opacity: root.actionBusy ? 0.6 : 1.0

                                Text {
                                    anchors.centerIn: parent
                                    text: dtmfDelegate.modelData
                                    color: "#f1f5f9"
                                    font.pixelSize: 34
                                }

                                MouseArea {
                                    id: dtmfMouse

                                    anchors.fill: parent
                                    enabled: !root.actionBusy
                                    onClicked: root.sendDtmf(dtmfDelegate.modelData)
                                }
                            }
                        }
                    }

                    // Входящий вызов: Ответить / Отклонить
                    Item {
                        id: incomingRow

                        x: (parent.width - width) / 2
                        y: 960
                        width: 560
                        height: 110
                        visible: root.callState === "ringing-in"

                        Rectangle {
                            id: declineBtn

                            x: 0
                            anchors.verticalCenter: parent.verticalCenter
                            width: 260
                            height: 110
                            radius: 55
                            color: declineMouse.pressed ? "#b91c1c" : "#ef4444"
                            opacity: root.actionBusy ? 0.6 : 1.0

                            Text {
                                anchors.centerIn: parent
                                text: "Отклонить"
                                color: "#ffffff"
                                font.pixelSize: 28
                                font.bold: true
                            }

                            MouseArea {
                                id: declineMouse

                                anchors.fill: parent
                                enabled: !root.actionBusy
                                onClicked: root.hangupCall()
                            }
                        }

                        Rectangle {
                            id: acceptBtn

                            x: parent.width - width
                            anchors.verticalCenter: parent.verticalCenter
                            width: 260
                            height: 110
                            radius: 55
                            color: acceptMouse.pressed ? "#16a34a" : "#22c55e"
                            opacity: root.actionBusy ? 0.6 : 1.0

                            Text {
                                anchors.centerIn: parent
                                text: "Ответить"
                                color: "#052e16"
                                font.pixelSize: 28
                                font.bold: true
                            }

                            MouseArea {
                                id: acceptMouse

                                anchors.fill: parent
                                enabled: !root.actionBusy
                                onClicked: root.acceptCall()
                            }
                        }
                    }

                    // Активный / исходящий вызов: Завершить
                    Rectangle {
                        id: hangupBtn

                        x: (parent.width - width) / 2
                        y: 1010
                        width: 280
                        height: 110
                        radius: 55
                        visible: root.callState !== "ringing-in"
                        color: hangupMouse.pressed ? "#b91c1c" : "#ef4444"
                        opacity: root.actionBusy ? 0.6 : 1.0

                        Text {
                            anchors.centerIn: parent
                            text: "Завершить"
                            color: "#ffffff"
                            font.pixelSize: 28
                            font.bold: true
                        }

                        MouseArea {
                            id: hangupMouse

                            anchors.fill: parent
                            enabled: !root.actionBusy
                            onClicked: root.hangupCall()
                        }
                    }
                }
            }
        }
    }
}
