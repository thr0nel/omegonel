// Иконки уведомлений берутся из темы Papirus. Прагма //@ pragma IconTheme
// действует только в корневом shell.qml, поэтому она задана там.
// Уведомления и левая панель истории.
// Запуск: qs -d -c desktop (единый процесс Quickshell)
// Управление из Waybar:
//   qs ipc -c desktop call notifications toggle
//   qs ipc -c desktop call notifications clear
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Quickshell.Wayland
import QtQuick

Scope {
    id: root

    Theme { id: theme }

    property bool paused: false
    property bool showing: false
    property var popups: []
    property var history: []
    property real now: Date.now()

    readonly property int popupLifetime: 3500
    readonly property int historyLimit: 100

    // Собственная история уведомлений, независимая от NotificationServer.
    // Сервер убирает уведомление, когда его закрывает приложение (например,
    // после прочтения сообщения), а мы храним снимок и оставляем его в списке.
    // Строка JSON переживает перезагрузку конфига (смену обоев).
    PersistentProperties {
        id: persist

        reloadableId: "notificationHistory"
        property string historyJson: ""

        onLoaded: root.restoreHistory()
    }

    function snapshot(notification) {
        return {
            id: notification.id,
            appName: notification.appName || "",
            // Снимок пиксмапа (image://qsimage/...) не переживает уничтожение
            // уведомления, поэтому такие картинки не запоминаем.
            image: notification.image
                && notification.image.indexOf("image://qsimage/") !== 0
                ? notification.image
                : "",
            appIcon: notification.appIcon || "",
            summary: notification.summary || "",
            body: notification.body || "",
            urgency: notification.urgency,
            receivedAt: Date.now()
        }
    }

    function saveHistory() {
        persist.historyJson = JSON.stringify(history)
    }

    function restoreHistory() {
        if (!persist.historyJson)
            return
        try {
            const data = JSON.parse(persist.historyJson)
            if (Array.isArray(data))
                history = data
        } catch (e) {
            history = []
        }
    }

    function dismissServer(id) {
        const list = server.trackedNotifications.values.slice()
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === id) {
                list[i].tracked = false
                break
            }
        }
    }

    function addHistory(item) {
        let list = history.slice()
        list.unshift(item)
        while (list.length > historyLimit)
            dismissServer(list.pop().id)
        history = list
        saveHistory()
    }

    function removeHistory(entry) {
        history = history.filter(item => item !== entry)
        saveHistory()
        dismissServer(entry.id)
    }

    function addPopup(item) {
        now = Date.now()
        let list = popups.slice()
        list.unshift({ item: item, createdAt: now })
        while (list.length > 3)
            list.pop()
        popups = list
    }

    function removePopup(entry) {
        popups = popups.filter(item => item !== entry)
    }

    function tickPopups() {
        now = Date.now()
        const alive = popups.filter(entry => now - entry.createdAt < popupLifetime)
        if (alive.length !== popups.length)
            popups = alive
    }

    function popupProgress(entry) {
        return Math.max(0, Math.min(1, 1 - (now - entry.createdAt) / popupLifetime))
    }

    function openPanel() {
        showing = true
        popups = []
    }

    function closePanel() {
        showing = false
    }

    function togglePanel() {
        showing = !showing
        if (showing)
            popups = []
    }

    function togglePause() {
        paused = !paused
        if (paused)
            popups = []
    }

    function clearAll() {
        const list = server.trackedNotifications.values.slice()
        for (let i = 0; i < list.length; i++)
            list[i].tracked = false
        popups = []
        history = []
        saveHistory()
    }

    NotificationServer {
        id: server

        keepOnReload: true
        bodySupported: true
        bodyMarkupSupported: false
        bodyHyperlinksSupported: true
        imageSupported: true
        actionsSupported: true
        persistenceSupported: true

        onNotification: function(notification) {
            notification.tracked = true

            // При перезагрузке конфига сервер заново отдаёт уже известные
            // уведомления — историю в этот момент не дублируем.
            if (notification.lastGeneration)
                return

            const item = root.snapshot(notification)
            root.addHistory(item)
            if (!root.paused)
                root.addPopup(item)
        }
    }

    // Кэш состояния для индикатора Waybar.
    // Раньше notifications.sh каждую секунду запускал `qs ipc` (это ~45 мс
    // CPU), теперь он просто читает этот файл, а обновление приходит
    // по сигналу RTMIN+9 сразу после изменения.
    Process {
        id: stateWriter

        property string statePath: (Quickshell.env("XDG_CACHE_HOME")
            || (Quickshell.env("HOME") + "/.cache")) + "/waybar/notifications.state"
    }

    function writeState() {
        // Команду собираем в момент изменения: binding на command
        // успевал запустить процесс со старым значением paused.
        stateWriter.running = false
        stateWriter.command = ["bash", "-c",
            "printf '%s\\n%s\\n' \"$1\" \"$2\" > \"$3\"; pkill -RTMIN+9 -x waybar 2>/dev/null || true",
            "notifications-state", String(root.history.length),
            root.paused ? "1" : "0", stateWriter.statePath]
        stateWriter.running = true
    }

    onHistoryChanged: writeState()
    onPausedChanged: writeState()
    Component.onCompleted: writeState()

    Timer {
        interval: 50
        repeat: true
        running: root.popups.length > 0
        onTriggered: root.tickPopups()
    }

    IpcHandler {
        target: "notifications"

        function toggle(): void { root.togglePanel() }
        function open(): void { root.openPanel() }
        function close(): void { root.closePanel() }
        function togglePause(): void { root.togglePause() }
        function clear(): void { root.clearAll() }
        function count(): int { return root.history.length }
        function paused(): bool { return root.paused }
        // Один запрос для Waybar: "количество признак_паузы" (0/1).
        // Экономит второй запуск `qs ipc` каждые пару секунд.
        function status(): string {
            return root.history.length + " " + (root.paused ? "1" : "0")
        }
    }

    // ------------------------------------------------------------------
    // Всплывающие уведомления сверху справа
    // ------------------------------------------------------------------
    PanelWindow {
        id: popupWindow

        anchors {
            top: true
            left: true
            right: true
            bottom: true
        }

        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        mask: Region {
            item: root.popups.length > 0 ? popupColumn : null
        }

        Item {
            id: popupColumn

            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 42
            anchors.rightMargin: 10
            width: 280
            height: popupList.contentHeight

            ListView {
                id: popupList

                width: parent.width
                height: contentHeight
                model: root.popups
                spacing: 8
                interactive: false
                clip: false

                add: Transition {
                    NumberAnimation {
                        property: "opacity"
                        from: 0
                        to: 1
                        duration: 160
                    }
                }

                remove: Transition {
                    NumberAnimation {
                        property: "opacity"
                        to: 0
                        duration: 160
                    }
                }

                displaced: Transition {
                    NumberAnimation {
                        properties: "y"
                        duration: 160
                        easing.type: Easing.OutCubic
                    }
                }

                delegate: Item {
                    id: popupDelegate

                    required property var modelData

                    width: popupList.width
                    height: popupCard.implicitHeight

                    NotificationCard {
                        id: popupCard

                        width: parent.width
                        popup: true
                        notification: popupDelegate.modelData.item
                        progressValue: root.popupProgress(popupDelegate.modelData)

                        onActivated: {
                            root.removePopup(popupDelegate.modelData)
                            root.openPanel()
                        }
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------
    // Левая панель истории уведомлений
    // ------------------------------------------------------------------
    PanelWindow {
        id: panelWindow

        anchors {
            top: true
            left: true
            right: true
            bottom: true
        }

        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.showing
            ? WlrKeyboardFocus.Exclusive
            : WlrKeyboardFocus.None

        mask: Region {
            item: root.showing ? clickAway : null
        }

        MouseArea {
            id: clickAway

            anchors.fill: parent
            enabled: root.showing
            onClicked: root.closePanel()
        }

        Rectangle {
            id: panel

            width: 360
            height: parent.height - 54
            x: root.showing ? 12 : -width - 28
            y: 42
            radius: 16
            color: theme.bg
            border.width: 1
            border.color: theme.border

            Behavior on x {
                NumberAnimation {
                    duration: 260
                    easing.type: Easing.OutCubic
                }
            }

            // Не даём клику по самой панели закрыть её
            MouseArea {
                anchors.fill: parent
            }

            // Заголовок
            Row {
                id: header

                x: 18
                y: 16
                spacing: 9

                Text {
                    text: "Уведомления"
                    color: theme.fg
                    font.pixelSize: 18
                    font.bold: true
                }

                Rectangle {
                    width: Math.max(22, countText.width + 12)
                    height: 20
                    radius: 10
                    color: theme.accentSoft
                    anchors.verticalCenter: parent.verticalCenter

                    Text {
                        id: countText

                        anchors.centerIn: parent
                        text: root.history.length
                        color: theme.accent
                        font.pixelSize: 10
                        font.bold: true
                    }
                }
            }

            Rectangle {
                id: closeButton

                width: 26
                height: 26
                radius: 13
                x: panel.width - 40
                y: 14
                color: closeMouse.containsMouse ? theme.surfaceHover : "transparent"

                Behavior on color {
                    ColorAnimation { duration: 120 }
                }

                Text {
                    anchors.centerIn: parent
                    text: "×"
                    color: theme.muted
                    font.pixelSize: 18
                }

                MouseArea {
                    id: closeMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.closePanel()
                }
            }

            // Пауза уведомлений
            Rectangle {
                id: pauseButton

                x: 16
                y: 58
                width: panel.width - 32
                height: 38
                radius: 10
                color: root.paused ? theme.accent : theme.surface
                border.width: 1
                border.color: root.paused ? theme.accent : theme.border

                Behavior on color {
                    ColorAnimation { duration: 150 }
                }

                Row {
                    anchors.centerIn: parent
                    spacing: 8

                    Text {
                        text: root.paused ? "󰐊" : "󰏤"
                        color: root.paused ? theme.bg : theme.fg
                        font.family: "Symbols Nerd Font"
                        font.pixelSize: 14
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: root.paused
                            ? "Возобновить уведомления"
                            : "Приостановить уведомления"
                        color: root.paused ? theme.bg : theme.fg
                        font.pixelSize: 11
                        font.bold: true
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.togglePause()
                }
            }

            ListView {
                id: historyList

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: pauseButton.bottom
                anchors.bottom: parent.bottom
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                anchors.topMargin: 12
                anchors.bottomMargin: 16
                spacing: 8
                clip: true
                model: root.history

                delegate: Item {
                    id: historyDelegate

                    required property var modelData

                    width: historyList.width
                    height: historyCard.implicitHeight

                    NotificationCard {
                        id: historyCard

                        width: parent.width
                        notification: historyDelegate.modelData
                        showClose: true

                        onClosed: root.removeHistory(historyDelegate.modelData)
                    }
                }
            }

            Text {
                anchors.centerIn: historyList
                visible: root.history.length === 0
                text: "Нет уведомлений"
                color: theme.muted
                font.pixelSize: 12
            }
        }

        Shortcut {
            sequence: "Escape"
            enabled: root.showing
            onActivated: root.closePanel()
        }
    }
}
