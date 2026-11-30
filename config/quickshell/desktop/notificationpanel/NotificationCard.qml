import QtQuick
import Quickshell
import Quickshell.Services.Notifications

Item {
    id: root

    property var notification: null
    property bool popup: false
    property bool showClose: false
    property real progressValue: 1
    property bool imageError: false

    signal activated()
    signal closed()

    onNotificationChanged: imageError = false

    Theme { id: theme }

    readonly property bool critical: notification !== null
        && notification.urgency === NotificationUrgency.Critical
    readonly property bool low: notification !== null
        && notification.urgency === NotificationUrgency.Low

    implicitWidth: 280
    implicitHeight: card.height

    function iconSource() {
        if (!notification)
            return ""

        // notify-send и многие приложения присылают app_icon в поле image
        const image = notification.image
        if (image && !imageError) {
            if (image.indexOf("/") === 0)
                return "file://" + image
            if (image.indexOf("file://") === 0 || image.indexOf("image://") === 0)
                return image
            return Quickshell.iconPath(image, "dialog-information")
        }

        const icon = notification.appIcon
        if (icon && icon.indexOf("/") === 0)
            return "file://" + icon

        return Quickshell.iconPath(icon || "dialog-information",
                                   "dialog-information")
    }

    Rectangle {
        id: card

        width: parent.width
        height: content.implicitHeight + (root.popup ? 18 : 20) + (root.popup ? 10 : 0)
        radius: root.popup ? 10 : 12
        color: theme.bg
        border.width: 1
        border.color: root.critical
            ? theme.critical
            : (root.low ? theme.border : theme.accentBorder)
        clip: true

        Row {
            id: content

            anchors.left: parent.left
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.leftMargin: root.popup ? 9 : 10
            anchors.topMargin: root.popup ? 9 : 10
            anchors.rightMargin: root.showClose ? 28 : (root.popup ? 9 : 10)
            spacing: root.popup ? 9 : 10

            Image {
                id: appIcon

                width: root.popup ? 26 : 30
                height: root.popup ? 26 : 30
                source: root.iconSource()
                sourceSize.width: root.popup ? 26 : 30
                sourceSize.height: root.popup ? 26 : 30
                fillMode: Image.PreserveAspectFit
                smooth: true
                onStatusChanged: {
                    if (status === Image.Error && !root.imageError)
                        root.imageError = true
                }
            }

            Column {
                width: content.width - appIcon.width - content.spacing
                spacing: 2

                Text {
                    width: parent.width
                    text: root.notification ? root.notification.appName : ""
                    visible: text.length > 0
                    color: theme.muted
                    font.pixelSize: root.popup ? 7 : 8
                    font.letterSpacing: 0.6
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                }

                Text {
                    width: parent.width
                    text: root.notification ? root.notification.summary : ""
                    color: theme.fg
                    font.pixelSize: root.popup ? 11 : 13
                    font.bold: true
                    wrapMode: Text.Wrap
                    maximumLineCount: root.popup ? 2 : 3
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                }

                Text {
                    width: parent.width
                    text: root.notification ? root.notification.body : ""
                    visible: text.length > 0
                    color: theme.muted
                    font.pixelSize: root.popup ? 9 : 11
                    lineHeight: 1.15
                    wrapMode: Text.Wrap
                    maximumLineCount: root.popup ? 2 : 8
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.activated()
        }

        Rectangle {
            id: closeButton

            visible: root.showClose
            width: 18
            height: 18
            radius: 9
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 7
            anchors.rightMargin: 7
            color: closeMouse.containsMouse ? theme.surfaceHover : "transparent"

            Text {
                anchors.centerIn: parent
                text: "×"
                color: theme.muted
                font.pixelSize: 15
            }

            MouseArea {
                id: closeMouse

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.closed()
            }
        }

        Item {
            id: progress

            visible: root.popup
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 10

            Rectangle {
                id: track

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                anchors.bottomMargin: 6
                height: 3
                radius: 2
                color: theme.track

                Rectangle {
                    width: parent.width * root.progressValue
                    height: parent.height
                    radius: 2

                    gradient: Gradient {
                        GradientStop { position: 0.0; color: theme.accent }
                        GradientStop { position: 1.0; color: theme.accent2 }
                    }
                }
            }
        }
    }
}
