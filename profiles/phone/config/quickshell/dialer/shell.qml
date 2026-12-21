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

        property string activeTab: "keypad"
        property var contacts: []
        property var filteredContacts: []
        property var history: []
        property string contactQuery: ""
        property string newName: ""
        property string newNumber: ""
        property bool addContactVisible: false
        property bool addBusy: false
        property bool contactsReloadPending: false
        property bool historyReloadPending: false

        readonly property string contactsHelper: "/home/thronel/.local/bin/dialer-contacts"
        readonly property string historyHelper: "/home/thronel/.local/bin/dialer-history"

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

        function setTab(tab) {
            root.activeTab = tab
            if (tab !== "contacts")
                root.addContactVisible = false
            if (tab === "contacts")
                root.refreshContacts()
            else if (tab === "history")
                root.refreshHistory()
        }

        function refreshContacts() {
            if (contactsListProc.running) {
                root.contactsReloadPending = true
                return
            }
            contactsListProc.command = [root.contactsHelper, "list"]
            contactsListProc.running = true
        }

        function applyContacts(text) {
            let arr
            try {
                arr = JSON.parse(text)
            } catch (e) {
                arr = []
            }
            if (!Array.isArray(arr))
                arr = []
            root.contacts = arr
            root.updateContactFilter()
        }

        function updateContactFilter() {
            const q = (root.contactQuery || "").trim().toLowerCase()
            if (!q) {
                root.filteredContacts = root.contacts
                return
            }
            const out = []
            for (let i = 0; i < root.contacts.length; i++) {
                const c = root.contacts[i] || {}
                const name = (c.name || "").toLowerCase()
                const num = (c.number || "").toLowerCase()
                if (name.indexOf(q) >= 0 || num.indexOf(q) >= 0)
                    out.push(c)
            }
            root.filteredContacts = out
        }

        function refreshHistory() {
            if (historyListProc.running) {
                root.historyReloadPending = true
                return
            }
            historyListProc.command = [root.historyHelper, "list", "100"]
            historyListProc.running = true
        }

        function applyHistory(text) {
            let arr
            try {
                arr = JSON.parse(text)
            } catch (e) {
                arr = []
            }
            root.history = Array.isArray(arr) ? arr : []
        }

        function openAddContact() {
            root.newName = ""
            root.newNumber = ""
            root.addContactVisible = true
            newNameInput.forceActiveFocus()
        }

        function saveContact() {
            const name = (root.newName || "").trim()
            const number = (root.newNumber || "").trim()
            if (!name || !number || root.addBusy)
                return
            root.addBusy = true
            contactsAddProc.command = [root.contactsHelper, "add", name, number]
            contactsAddProc.running = true
        }

        function contactNameFor(number) {
            const norm = root.normalizeNumber(number || "")
            for (let i = 0; i < root.contacts.length; i++) {
                const c = root.contacts[i] || {}
                if (c.number === norm || c.number === number)
                    return c.name || ""
            }
            return ""
        }

        function historyTitle(entry) {
            if (entry && entry.name && entry.name.length > 0)
                return entry.name
            const fromBook = root.contactNameFor(entry ? entry.number : "")
            if (fromBook.length > 0)
                return fromBook
            if (entry && entry.number && entry.number.length > 0)
                return entry.number
            return "Неизвестный номер"
        }

        function historySubtitle(entry) {
            const parts = []
            const title = root.historyTitle(entry)
            if (entry && entry.number && entry.number.length > 0 && entry.number !== title)
                parts.push(entry.number)
            if (entry && entry.timestamp)
                parts.push(root.formatTimestamp(entry.timestamp))
            const dur = entry ? Number(entry.duration_sec || 0) : 0
            if (dur > 0)
                parts.push(root.formatDuration(dur))
            return parts.join(" · ")
        }

        function formatTimestamp(ts) {
            const d = new Date(Number(ts) * 1000)
            if (isNaN(d.getTime()))
                return ""
            const pad = function(n) { return (n < 10 ? "0" : "") + n }
            return pad(d.getDate()) + "." + pad(d.getMonth() + 1) + " " + pad(d.getHours()) + ":" + pad(d.getMinutes())
        }

        function formatDuration(sec) {
            const s = Math.max(0, Math.floor(Number(sec) || 0))
            const m = Math.floor(s / 60)
            const r = s % 60
            return (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r
        }

        function directionIcon(dir) {
            if (dir === "missed")
                return "✖"
            if (dir === "out")
                return "↗"
            return "↙"
        }

        function directionColor(dir) {
            if (dir === "missed")
                return "#f87171"
            if (dir === "out")
                return "#7be9ca"
            return "#93c5fd"
        }

        function pickNumber(num) {
            const n = root.normalizeNumber(num || "")
            if (!n)
                return
            root.entered = n
            root.activeTab = "keypad"
            root.addContactVisible = false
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

        // Нормализация номера: убираем пробелы/скобки/дефисы, 10-значный
        // российский номер и 8XXXXXXXXXX приводим к +7XXXXXXXXXX.
        function normalizeNumber(raw) {
            const s = (raw || "").trim().replace(/[\s()\-]/g, "")
            if (/^\d{10}$/.test(s))
                return "+7" + s
            if (/^8\d{10}$/.test(s))
                return "+7" + s.slice(1)
            if (/^7\d{10}$/.test(s))
                return "+" + s
            return s
        }

        function dial() {
            const num = root.normalizeNumber(root.entered)
            if (!num || root.actionBusy)
                return
            root.lastNumber = num
            root.endedVisible = false
            // ModemManager CreateCall только создаёт объект вызова (State=unknown),
            // набор начинается отдельным методом Call.Start().
            root.runAction(["sh", "-c",
                "out=$(mmcli -m 0 --voice-create-call number=\"$1\") || exit 1\n" +
                "path=$(printf '%s\\n' \"$out\" | grep -oE '/org/freedesktop/ModemManager1/Call/[0-9]+' | head -n1)\n" +
                "[ -n \"$path\" ] || exit 1\n" +
                "mmcli --call=\"$path\" --start",
                "dialer", num])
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
                    root.refreshHistory()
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
            id: contactsListProc

            stdout: StdioCollector {
                onStreamFinished: root.applyContacts(this.text)
            }

            onRunningChanged: {
                if (running)
                    return
                if (root.contactsReloadPending) {
                    root.contactsReloadPending = false
                    root.refreshContacts()
                }
            }
        }

        Process {
            id: contactsAddProc

            onExited: function(exitCode) {
                root.addBusy = false
                if (exitCode === 0) {
                    root.addContactVisible = false
                    root.newName = ""
                    root.newNumber = ""
                    root.refreshContacts()
                }
            }
        }

        Process {
            id: historyListProc

            stdout: StdioCollector {
                onStreamFinished: root.applyHistory(this.text)
            }

            onRunningChanged: {
                if (running)
                    return
                if (root.historyReloadPending) {
                    root.historyReloadPending = false
                    root.refreshHistory()
                }
            }
        }

        Timer {
            interval: 3000
            repeat: true
            running: root.activeTab === "history" && !root.hasCall

            onTriggered: root.refreshHistory()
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

        Component.onCompleted: {
            root.refresh()
            root.refreshContacts()
            root.refreshHistory()
        }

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

                // ---------------------- Вкладки ----------------------
                Rectangle {
                    id: tabBar

                    x: 32
                    y: 116
                    width: parent.width - 64
                    height: 68
                    radius: 20
                    color: "#141d26"
                    visible: !root.hasCall

                    Row {
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 8

                        Repeater {
                            model: [
                                { "key": "keypad", "label": "Клавиатура" },
                                { "key": "contacts", "label": "Контакты" },
                                { "key": "history", "label": "Журнал" }
                            ]

                            delegate: Rectangle {
                                id: tabDelegate

                                required property var modelData

                                readonly property bool selected: root.activeTab === tabDelegate.modelData.key

                                width: (tabBar.width - 12 - 16) / 3
                                height: tabBar.height - 12
                                radius: 16
                                color: selected
                                    ? (tabMouse.pressed ? "#27453f" : "#1d3a34")
                                    : (tabMouse.pressed ? "#24303c" : "transparent")

                                Text {
                                    anchors.centerIn: parent
                                    text: tabDelegate.modelData.label
                                    color: tabDelegate.selected ? "#7be9ca" : "#9ca3af"
                                    font.pixelSize: 20
                                    font.bold: tabDelegate.selected
                                }

                                MouseArea {
                                    id: tabMouse

                                    anchors.fill: parent
                                    onClicked: root.setTab(tabDelegate.modelData.key)
                                }
                            }
                        }
                    }
                }

                // ---------------------- Набор номера ----------------------
                Item {
                    id: idleView

                    anchors.fill: parent
                    visible: !root.hasCall && root.activeTab === "keypad"

                    Rectangle {
                        id: numberBox

                        x: 32
                        y: 200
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
                        y: 328
                        visible: root.endedVisible
                        text: "Вызов завершён"
                        color: "#f87171"
                        font.pixelSize: 22
                    }

                    Grid {
                        id: keypadGrid

                        x: (parent.width - width) / 2
                        y: 384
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
                        y: 1040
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
                        y: 1200
                        text: "ModemManager · mmcli"
                        color: "#374151"
                        font.pixelSize: 16
                    }
                }

                // ---------------------- Контакты ----------------------
                Item {
                    id: contactsView

                    anchors.fill: parent
                    visible: !root.hasCall && root.activeTab === "contacts"

                    Rectangle {
                        id: contactSearchBox

                        x: 32
                        y: 200
                        width: parent.width - 64
                        height: 76
                        radius: 20
                        color: "#141d26"

                        Text {
                            anchors.fill: parent
                            anchors.leftMargin: 22
                            anchors.rightMargin: 22
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
                            visible: contactSearchInput.text.length === 0
                            text: "Поиск по имени или номеру"
                            color: "#4b5563"
                            font.pixelSize: 24
                        }

                        TextInput {
                            id: contactSearchInput

                            anchors.fill: parent
                            anchors.leftMargin: 22
                            anchors.rightMargin: 22
                            verticalAlignment: TextInput.AlignVCenter
                            color: "#f8fafc"
                            selectionColor: "#22c55e"
                            font.pixelSize: 24
                            selectByMouse: true
                            clip: true

                            onTextChanged: {
                                root.contactQuery = text
                                root.updateContactFilter()
                            }
                        }
                    }

                    Rectangle {
                        id: addContactBtn

                        x: 32
                        y: 292
                        width: parent.width - 64
                        height: 72
                        radius: 20
                        color: addContactMouse.pressed ? "#27453f" : "#1b2530"

                        Text {
                            anchors.centerIn: parent
                            text: "+  Добавить контакт"
                            color: "#7be9ca"
                            font.pixelSize: 24
                            font.bold: true
                        }

                        MouseArea {
                            id: addContactMouse

                            anchors.fill: parent
                            onClicked: root.openAddContact()
                        }
                    }

                    ListView {
                        id: contactsList

                        x: 32
                        y: 388
                        width: parent.width - 64
                        height: 1080
                        spacing: 12
                        clip: true
                        model: root.filteredContacts

                        delegate: Rectangle {
                            id: contactDelegate

                            required property var modelData

                            width: contactsList.width
                            height: 108
                            radius: 20
                            color: contactMouse.pressed ? "#24303c" : "#141d26"

                            Rectangle {
                                id: contactAvatar

                                x: 16
                                anchors.verticalCenter: parent.verticalCenter
                                width: 76
                                height: 76
                                radius: 38
                                color: "#1b2530"

                                Text {
                                    anchors.centerIn: parent
                                    text: ((contactDelegate.modelData.name || "?").trim().charAt(0) || "?").toUpperCase()
                                    color: "#7be9ca"
                                    font.pixelSize: 32
                                    font.bold: true
                                }
                            }

                            Text {
                                x: 112
                                y: 20
                                width: parent.width - 136
                                elide: Text.ElideRight
                                text: contactDelegate.modelData.name || "Без имени"
                                color: "#f8fafc"
                                font.pixelSize: 28
                                font.bold: true
                            }

                            Text {
                                x: 112
                                y: 60
                                width: parent.width - 136
                                elide: Text.ElideRight
                                text: contactDelegate.modelData.number || ""
                                color: "#9ca3af"
                                font.pixelSize: 22
                            }

                            MouseArea {
                                id: contactMouse

                                anchors.fill: parent
                                onClicked: root.pickNumber(contactDelegate.modelData.number || "")
                            }
                        }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 780
                        visible: root.filteredContacts.length === 0
                        horizontalAlignment: Text.AlignHCenter
                        text: (root.contacts.length === 0 && root.contactQuery.length === 0)
                            ? "Контактов пока нет\nНажмите «Добавить контакт»"
                            : "Ничего не найдено"
                        color: "#6b7280"
                        font.pixelSize: 24
                        lineHeight: 1.4
                    }

                    // Форма добавления контакта
                    Item {
                        id: addContactOverlay

                        anchors.fill: parent
                        visible: root.addContactVisible
                        z: 10

                        Rectangle {
                            anchors.fill: parent
                            color: "#cc0e1318"

                            MouseArea {
                                anchors.fill: parent
                                onClicked: {}
                            }
                        }

                        Rectangle {
                            id: addPanel

                            x: 48
                            y: 500
                            width: parent.width - 96
                            height: 460
                            radius: 28
                            color: "#141d26"
                            border.width: 1
                            border.color: "#1f2d3a"

                            Text {
                                x: 32
                                y: 28
                                text: "Новый контакт"
                                color: "#f8fafc"
                                font.pixelSize: 30
                                font.bold: true
                            }

                            Rectangle {
                                x: 32
                                y: 96
                                width: parent.width - 64
                                height: 84
                                radius: 18
                                color: "#0e1318"

                                Text {
                                    anchors.fill: parent
                                    anchors.leftMargin: 20
                                    anchors.rightMargin: 20
                                    verticalAlignment: Text.AlignVCenter
                                    visible: newNameInput.text.length === 0
                                    text: "Имя"
                                    color: "#4b5563"
                                    font.pixelSize: 24
                                }

                                TextInput {
                                    id: newNameInput

                                    anchors.fill: parent
                                    anchors.leftMargin: 20
                                    anchors.rightMargin: 20
                                    verticalAlignment: TextInput.AlignVCenter
                                    color: "#f8fafc"
                                    selectionColor: "#22c55e"
                                    font.pixelSize: 24
                                    selectByMouse: true
                                    clip: true
                                    onTextChanged: root.newName = text
                                }
                            }

                            Rectangle {
                                x: 32
                                y: 196
                                width: parent.width - 64
                                height: 84
                                radius: 18
                                color: "#0e1318"

                                Text {
                                    anchors.fill: parent
                                    anchors.leftMargin: 20
                                    anchors.rightMargin: 20
                                    verticalAlignment: Text.AlignVCenter
                                    visible: newNumberInput.text.length === 0
                                    text: "Номер телефона"
                                    color: "#4b5563"
                                    font.pixelSize: 24
                                }

                                TextInput {
                                    id: newNumberInput

                                    anchors.fill: parent
                                    anchors.leftMargin: 20
                                    anchors.rightMargin: 20
                                    verticalAlignment: TextInput.AlignVCenter
                                    color: "#f8fafc"
                                    selectionColor: "#22c55e"
                                    font.pixelSize: 24
                                    inputMethodHints: Qt.ImhDialableCharactersOnly
                                    selectByMouse: true
                                    clip: true
                                    onTextChanged: root.newNumber = text
                                }
                            }

                            Rectangle {
                                id: cancelAddBtn

                                x: 32
                                y: 332
                                width: 200
                                height: 84
                                radius: 42
                                color: cancelAddMouse.pressed ? "#334155" : "#1b2530"

                                Text {
                                    anchors.centerIn: parent
                                    text: "Отмена"
                                    color: "#e5e7eb"
                                    font.pixelSize: 24
                                }

                                MouseArea {
                                    id: cancelAddMouse

                                    anchors.fill: parent
                                    onClicked: root.addContactVisible = false
                                }
                            }

                            Rectangle {
                                id: saveAddBtn

                                x: parent.width - width - 32
                                y: 332
                                width: 300
                                height: 84
                                radius: 42
                                color: (root.newName.trim().length > 0 && root.newNumber.trim().length > 0 && !root.addBusy)
                                    ? (saveAddMouse.pressed ? "#16a34a" : "#22c55e")
                                    : "#1f3a2c"

                                Text {
                                    anchors.centerIn: parent
                                    text: root.addBusy ? "Сохранение…" : "Сохранить"
                                    color: (root.newName.trim().length > 0 && root.newNumber.trim().length > 0 && !root.addBusy)
                                        ? "#052e16" : "#5f7f6c"
                                    font.pixelSize: 24
                                    font.bold: true
                                }

                                MouseArea {
                                    id: saveAddMouse

                                    anchors.fill: parent
                                    enabled: root.newName.trim().length > 0 && root.newNumber.trim().length > 0 && !root.addBusy
                                    onClicked: root.saveContact()
                                }
                            }
                        }
                    }
                }

                // ---------------------- Журнал звонков ----------------------
                Item {
                    id: historyView

                    anchors.fill: parent
                    visible: !root.hasCall && root.activeTab === "history"

                    Text {
                        x: 32
                        y: 204
                        text: "Последние звонки"
                        color: "#9ca3af"
                        font.pixelSize: 22
                    }

                    ListView {
                        id: historyList

                        x: 32
                        y: 252
                        width: parent.width - 64
                        height: 1200
                        spacing: 12
                        clip: true
                        model: root.history

                        delegate: Rectangle {
                            id: historyDelegate

                            required property var modelData

                            readonly property string dir: historyDelegate.modelData.direction || "out"
                            readonly property bool hasNumber: (historyDelegate.modelData.number || "").length > 0

                            width: historyList.width
                            height: 108
                            radius: 20
                            color: historyMouse.pressed ? "#24303c" : "#141d26"
                            opacity: hasNumber ? 1.0 : 0.75

                            Rectangle {
                                id: dirBadge

                                x: 16
                                anchors.verticalCenter: parent.verticalCenter
                                width: 76
                                height: 76
                                radius: 38
                                color: "#1b2530"

                                Text {
                                    anchors.centerIn: parent
                                    text: root.directionIcon(historyDelegate.dir)
                                    color: root.directionColor(historyDelegate.dir)
                                    font.pixelSize: 32
                                    font.bold: true
                                }
                            }

                            Text {
                                x: 112
                                y: 20
                                width: parent.width - 136
                                elide: Text.ElideRight
                                text: root.historyTitle(historyDelegate.modelData)
                                color: "#f8fafc"
                                font.pixelSize: 27
                                font.bold: true
                            }

                            Text {
                                x: 112
                                y: 60
                                width: parent.width - 136
                                elide: Text.ElideRight
                                text: root.historySubtitle(historyDelegate.modelData)
                                color: "#9ca3af"
                                font.pixelSize: 21
                            }

                            MouseArea {
                                id: historyMouse

                                anchors.fill: parent
                                enabled: historyDelegate.hasNumber
                                onClicked: root.pickNumber(historyDelegate.modelData.number || "")
                            }
                        }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 780
                        visible: root.history.length === 0
                        horizontalAlignment: Text.AlignHCenter
                        text: "Журнал звонков пуст"
                        color: "#6b7280"
                        font.pixelSize: 24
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
