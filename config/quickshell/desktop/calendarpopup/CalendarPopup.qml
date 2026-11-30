// Календарь-попап для waybar.
// Управление (waybar on-click):
//   qs ipc -c desktop call calendar toggle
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
    WlrLayershell.keyboardFocus: root.showing
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None

    // -------------------------
    // Состояние
    // -------------------------

    property bool showing: false
    property int shownYear: new Date().getFullYear()
    property int shownMonth: new Date().getMonth()
    property int shiftDir: 1
    property date todayDate: new Date()

    readonly property var monthNames: [
        "Январь", "Февраль", "Март", "Апрель", "Май", "Июнь",
        "Июль", "Август", "Сентябрь", "Октябрь", "Ноябрь", "Декабрь"
    ]
    readonly property var monthNamesGenitive: [
        "января", "февраля", "марта", "апреля", "мая", "июня",
        "июля", "августа", "сентября", "октября", "ноября", "декабря"
    ]
    readonly property var weekNames: ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]

    // Дни месяца: 0 = пустая ячейка, чтобы неделя начиналась с понедельника
    property var days: {
        let list = []
        let first = new Date(root.shownYear, root.shownMonth, 1)
        let offset = (first.getDay() + 6) % 7
        let count = new Date(root.shownYear, root.shownMonth + 1, 0).getDate()
        for (let i = 0; i < offset; i++)
            list.push(0)
        for (let d = 1; d <= count; d++)
            list.push(d)
        while (list.length % 7 !== 0)
            list.push(0)
        return list
    }

    function isToday(day) {
        return day > 0
            && root.todayDate.getFullYear() === root.shownYear
            && root.todayDate.getMonth() === root.shownMonth
            && root.todayDate.getDate() === day
    }

    function isWeekend(day) {
        if (day <= 0)
            return false
        let wd = new Date(root.shownYear, root.shownMonth, day).getDay()
        return wd === 0 || wd === 6
    }

    function syncToNow() {
        let now = new Date()
        root.todayDate = now
        root.shownYear = now.getFullYear()
        root.shownMonth = now.getMonth()
    }

    function open() {
        syncToNow()
        root.showing = true
    }

    function close() {
        root.showing = false
    }

    function toggle() {
        root.showing ? close() : open()
    }

    function shiftMonth(delta) {
        root.shiftDir = delta
        let d = new Date(root.shownYear, root.shownMonth + delta, 1)
        root.shownYear = d.getFullYear()
        root.shownMonth = d.getMonth()
        monthAnim.restart()
    }

    // -------------------------
    // IPC + клавиатура
    // -------------------------

    IpcHandler {
        target: "calendar"

        function toggle(): void {
            root.toggle()
        }

        function open(): void {
            root.open()
        }

        function close(): void {
            root.close()
        }

        function next(): void {
            root.shiftMonth(1)
        }

        function prev(): void {
            root.shiftMonth(-1)
        }
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.showing
        onActivated: root.close()
    }

    // Когда попап закрыт, окно прозрачно и не перехватывает клики
    mask: Region {
        item: root.showing ? catcher : null
    }

    MouseArea {
        id: catcher

        anchors.fill: parent
        onClicked: root.close()
    }

    // -------------------------
    // Карточка календаря
    // -------------------------

    Rectangle {
        id: card

        x: 96
        y: root.showing ? 38 : 26
        width: 336
        height: 356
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

        // поглощает клики внутри карточки, чтобы не закрывалась
        MouseArea {
            anchors.fill: parent
        }

        // Заголовок: месяц и год
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 16
            text: root.monthNames[root.shownMonth] + " " + root.shownYear
            color: "#ffffff"
            font.pixelSize: 15
            font.bold: true
        }

        // Назад
        Rectangle {
            x: 14
            y: 11
            width: 30
            height: 30
            radius: 15
            color: prevMouse.containsMouse ? "#14ffffff" : "transparent"

            Behavior on color {
                ColorAnimation { duration: 120 }
            }

            Text {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -1
                text: "‹"
                color: "#ffffff"
                font.pixelSize: 22
            }

            MouseArea {
                id: prevMouse
                anchors.fill: parent
                hoverEnabled: true
                onClicked: root.shiftMonth(-1)
            }
        }

        // Вперёд
        Rectangle {
            x: parent.width - 44
            y: 11
            width: 30
            height: 30
            radius: 15
            color: nextMouse.containsMouse ? "#14ffffff" : "transparent"

            Behavior on color {
                ColorAnimation { duration: 120 }
            }

            Text {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -1
                text: "›"
                color: "#ffffff"
                font.pixelSize: 22
            }

            MouseArea {
                id: nextMouse
                anchors.fill: parent
                hoverEnabled: true
                onClicked: root.shiftMonth(1)
            }
        }

        // Разделитель
        Rectangle {
            x: 18
            y: 52
            width: parent.width - 36
            height: 1
            color: "#14ffffff"
        }

        // Дни недели
        Repeater {
            model: 7

            Text {
                x: 28 + index * 40
                y: 62
                width: 40
                horizontalAlignment: Text.AlignHCenter
                text: root.weekNames[index]
                color: index >= 5 ? "#b4befe" : "#80ffffff"
                font.pixelSize: 10
                font.bold: true
            }
        }

        // Сетка чисел
        Item {
            id: gridWrap

            x: 0
            y: 84
            width: parent.width
            height: 6 * 34

            Grid {
                x: (parent.width - width) / 2
                columns: 7

                Repeater {
                    model: root.days

                    delegate: Item {
                        width: 40
                        height: 34

                        Rectangle {
                            anchors.centerIn: parent
                            width: 30
                            height: 30
                            radius: 15
                            color: !root.isToday(modelData)
                                ? "transparent"
                                : (root.isWeekend(modelData) ? "#ffd166" : "#7be9ca")

                            Text {
                                anchors.centerIn: parent
                                text: modelData > 0 ? modelData : ""
                                color: root.isToday(modelData)
                                    ? (root.isWeekend(modelData) ? "#2a2010" : "#14201b")
                                    : (root.isWeekend(modelData) ? "#b4befe" : "#ddffffff")
                                font.pixelSize: 13
                                font.bold: root.isToday(modelData)
                            }
                        }
                    }
                }
            }
        }

        // Переход между месяцами: лёгкое растворение и сдвиг
        SequentialAnimation {
            id: monthAnim

            ParallelAnimation {
                NumberAnimation {
                    target: gridWrap
                    property: "opacity"
                    from: 0.15
                    to: 1
                    duration: 180
                    easing.type: Easing.OutCubic
                }

                NumberAnimation {
                    target: gridWrap
                    property: "x"
                    from: root.shiftDir * 12
                    to: 0
                    duration: 180
                    easing.type: Easing.OutCubic
                }
            }
        }

        // Кнопка «Сегодня»
        Rectangle {
            x: (parent.width - 150) / 2
            y: 300
            width: 150
            height: 28
            radius: 14
            color: todayMouse.containsMouse ? "#16ffffff" : "#0cffffff"

            Behavior on color {
                ColorAnimation { duration: 120 }
            }

            Text {
                anchors.centerIn: parent
                text: "Сегодня · " + root.todayDate.getDate() + " "
                    + root.monthNamesGenitive[root.todayDate.getMonth()]
                color: "#cfe9e4"
                font.pixelSize: 11
                font.bold: true
            }

            MouseArea {
                id: todayMouse
                anchors.fill: parent
                hoverEnabled: true
                onClicked: {
                    root.syncToNow()
                    monthAnim.restart()
                }
            }
        }
    }
}
