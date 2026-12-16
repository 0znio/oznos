//
// NotificationToasts — the on-screen popups, drawn by us rather than by swaync.
//
// Anchored to the same edge the bar is on, so toasts never slide out from
// under it. Non-critical toasts time out; critical ones stay until dismissed,
// which is the one distinction the freedesktop spec actually asks servers to
// honour.
//
import QtQuick
import Quickshell
import Quickshell.Wayland
import "."

PanelWindow {
    id: toasts

    readonly property var pal: Theme.notif

    anchors.top: !Theme.atBottom
    anchors.bottom: Theme.atBottom
    anchors.right: true

    implicitWidth: 392
    // Sized to the stack PLUS the offset that clears the bar — the column is
    // inset by that margin, so leaving it out of the window height clips the
    // bottom of the stack once a second toast arrives.
    readonly property int edgeGap: Theme.barHeight + 6
    implicitHeight: Math.max(1, col.implicitHeight + edgeGap + 18)
    visible: Notifications.active.length > 0

    color: "transparent"
    exclusiveZone: 0
    WlrLayershell.layer: WlrLayer.Overlay
    // Toasts must not steal focus from whatever you are typing into.
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    Column {
        id: col
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.top: Theme.atBottom ? undefined : parent.top
        anchors.bottom: Theme.atBottom ? parent.bottom : undefined
        anchors.topMargin: Theme.atBottom ? 0 : toasts.edgeGap
        anchors.bottomMargin: Theme.atBottom ? toasts.edgeGap : 0
        spacing: 8

        Repeater {
            model: Notifications.active

            Rectangle {
                id: card
                width: 368
                height: inner.implicitHeight + 24
                radius: 16
                color: toasts.pal.popupBg
                border.width: 1
                border.color: modelData.critical
                    ? Theme.alpha(toasts.pal.red, 0.65) : toasts.pal.popupBorder

                // Slide in from the edge it is anchored to.
                opacity: 0
                x: 40
                Component.onCompleted: { opacity = 1; x = 0 }
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

                Column {
                    id: inner
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 14
                    anchors.rightMargin: 12
                    spacing: 5

                    Item {
                        width: parent.width
                        height: 15
                        Text {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 70
                            elide: Text.ElideRight
                            text: modelData.appName
                            font.family: Theme.font; font.pixelSize: 10; font.bold: true
                            color: modelData.critical ? toasts.pal.red : toasts.pal.accent
                        }
                        Text {
                            anchors.right: closeBtn.left
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            text: "now"
                            font.family: Theme.font; font.pixelSize: 10
                            color: Theme.inkN(0.35)
                        }
                        Text {
                            id: closeBtn
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: "\u{f0156}"
                            font.family: Theme.iconFont; font.pixelSize: 12
                            color: closeMa.containsMouse ? toasts.pal.text : Theme.inkN(0.35)
                            MouseArea {
                                id: closeMa
                                anchors.fill: parent
                                anchors.margins: -6
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    // Dismiss the toast only. The entry stays in
                                    // the centre — swiping a popup away is not
                                    // the same as saying you dealt with it.
                                    Notifications.dismissToast(modelData.id)
                                }
                            }
                        }
                    }

                    Row {
                        width: parent.width
                        spacing: 10

                        Image {
                            visible: modelData.image !== ""
                            source: modelData.image
                            width: visible ? 40 : 0
                            height: visible ? 40 : 0
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }

                        Column {
                            width: parent.width - (modelData.image !== "" ? 50 : 0)
                            spacing: 2
                            Text {
                                width: parent.width
                                visible: modelData.summary !== ""
                                text: modelData.summary
                                wrapMode: Text.WordWrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                font.family: Theme.font; font.pixelSize: 13; font.bold: true
                                color: toasts.pal.text
                            }
                            Text {
                                width: parent.width
                                visible: modelData.body !== ""
                                text: modelData.body
                                textFormat: Text.StyledText
                                wrapMode: Text.WordWrap
                                maximumLineCount: 4
                                elide: Text.ElideRight
                                font.family: Theme.font; font.pixelSize: 12
                                color: Theme.inkN(0.62)
                            }
                        }
                    }

                    Row {
                        spacing: 6
                        visible: modelData.actions.length > 0
                        topPadding: 3
                        Repeater {
                            model: modelData.actions
                            Rectangle {
                                height: 26
                                width: aTxt.implicitWidth + 24
                                radius: 8
                                color: aMa.containsMouse ? Theme.inkN(0.16) : Theme.inkN(0.08)
                                Text {
                                    id: aTxt
                                    anchors.centerIn: parent
                                    text: modelData.text
                                    font.family: Theme.font; font.pixelSize: 11; font.bold: true
                                    color: toasts.pal.text
                                }
                                MouseArea {
                                    id: aMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: if (modelData.ref) modelData.ref.invoke()
                                }
                            }
                        }
                    }
                }

                // Auto-dismiss. Critical notifications opt out: the spec treats
                // them as needing acknowledgement, not a timer.
                Timer {
                    running: !modelData.critical
                    interval: modelData.body.length > 120 ? 9000 : 6000
                    onTriggered: Notifications.dismissToast(modelData.id)
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.MiddleButton
                    onClicked: Notifications.remove(modelData.id)
                }
            }
        }
    }
}
