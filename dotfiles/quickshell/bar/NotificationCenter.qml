//
// NotificationCenter — the history list behind the sidebar's Alerts tab.
//
// Toasts are transient by design; this is where anything you missed is still
// readable. Do Not Disturb lives here too, because suppressing popups and
// reading what was suppressed are the same concern.
//
import QtQuick
import QtQuick.Controls
import "."

Item {
    id: nc

    readonly property var pal: Theme.panel

    // ---- header: DND toggle + clear ----
    Item {
        id: head
        anchors { top: parent.top; left: parent.left; right: parent.right }
        anchors.rightMargin: 10
        height: 30

        Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: Notifications.count === 0 ? "No notifications"
                : Notifications.count + (Notifications.count === 1 ? " notification" : " notifications")
            font.family: Theme.font; font.pixelSize: 12; font.bold: true
            color: Theme.inkP(0.55)
        }

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: dndRow.implicitWidth + 18; height: 26; radius: 8
                color: Notifications.doNotDisturb ? nc.pal.accent
                     : dndMa.containsMouse ? Theme.inkP(0.14) : Theme.inkP(0.07)
                Row {
                    id: dndRow
                    anchors.centerIn: parent
                    spacing: 5
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Notifications.doNotDisturb ? "\u{f009b}" : "\u{f009a}"
                        font.family: Theme.iconFont; font.pixelSize: 12
                        color: Notifications.doNotDisturb
                             ? Theme.on(nc.pal, nc.pal.accent) : Theme.inkP(0.7)
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "DND"
                        font.family: Theme.font; font.pixelSize: 11; font.bold: true
                        color: Notifications.doNotDisturb
                             ? Theme.on(nc.pal, nc.pal.accent) : Theme.inkP(0.7)
                    }
                }
                MouseArea {
                    id: dndMa
                    anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Notifications.doNotDisturb = !Notifications.doNotDisturb
                }
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: Notifications.count > 0
                width: 26; height: 26; radius: 8
                color: clrMa.containsMouse ? Theme.alpha(nc.pal.red, 0.22) : Theme.inkP(0.07)
                Text {
                    anchors.centerIn: parent
                    text: "\u{f0a79}"
                    font.family: Theme.iconFont; font.pixelSize: 13
                    color: clrMa.containsMouse ? nc.pal.red : Theme.inkP(0.7)
                }
                MouseArea {
                    id: clrMa
                    anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Notifications.clearAll()
                }
            }
        }
    }

    // ---- empty state ----
    Column {
        anchors.centerIn: parent
        visible: Notifications.count === 0
        spacing: 10
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "\u{f009a}"
            font.family: Theme.iconFont; font.pixelSize: 40
            color: Theme.inkP(0.13)
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Notifications.doNotDisturb ? "Do Not Disturb is on" : "You’re all caught up"
            font.family: Theme.font; font.pixelSize: 12
            color: Theme.inkP(0.3)
        }
    }

    // ---- history ----
    Flickable {
        anchors { top: head.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
        anchors.topMargin: 8
        visible: Notifications.count > 0
        contentHeight: list.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: SlimScrollBar { id: nsb }

        Column {
            id: list
            width: parent.width - nsb.gutter
            spacing: 8

            Repeater {
                model: Notifications.history

                Rectangle {
                    width: list.width
                    height: body.implicitHeight + 22
                    radius: 12
                    color: rowMa.containsMouse ? Theme.inkP(0.08) : Theme.inkP(0.045)
                    border.width: 1
                    border.color: modelData.critical
                        ? Theme.alpha(nc.pal.red, 0.5) : Theme.inkP(0.06)

                    MouseArea {
                        id: rowMa
                        anchors.fill: parent
                        hoverEnabled: true
                    }

                    Column {
                        id: body
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 13
                        anchors.rightMargin: 11
                        spacing: 4

                        Item {
                            width: parent.width
                            height: 14
                            Text {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 66
                                elide: Text.ElideRight
                                text: modelData.appName
                                font.family: Theme.font; font.pixelSize: 10; font.bold: true
                                color: modelData.critical ? nc.pal.red : nc.pal.accent
                            }
                            Text {
                                anchors.right: xBtn.left
                                anchors.rightMargin: 7
                                anchors.verticalCenter: parent.verticalCenter
                                // Re-evaluated by the ticker below; a bound
                                // Date.now() would otherwise never update.
                                text: nc.tick, Notifications.ago(modelData.time)
                                font.family: Theme.font; font.pixelSize: 10
                                color: Theme.inkP(0.32)
                            }
                            Text {
                                id: xBtn
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                visible: rowMa.containsMouse || xMa.containsMouse
                                text: "\u{f0156}"
                                font.family: Theme.iconFont; font.pixelSize: 11
                                color: xMa.containsMouse ? nc.pal.text : Theme.inkP(0.4)
                                MouseArea {
                                    id: xMa
                                    anchors.fill: parent
                                    anchors.margins: -6
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Notifications.remove(modelData.id)
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            visible: modelData.summary !== ""
                            text: modelData.summary
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            font.family: Theme.font; font.pixelSize: 12; font.bold: true
                            color: nc.pal.text
                        }
                        Text {
                            width: parent.width
                            visible: modelData.body !== ""
                            text: modelData.body
                            textFormat: Text.StyledText
                            wrapMode: Text.WordWrap
                            maximumLineCount: rowMa.containsMouse ? 12 : 3
                            elide: Text.ElideRight
                            font.family: Theme.font; font.pixelSize: 11
                            color: Theme.inkP(0.58)
                        }

                        Row {
                            spacing: 6
                            topPadding: 2
                            visible: modelData.actions.length > 0
                            Repeater {
                                model: modelData.actions
                                Rectangle {
                                    height: 24
                                    width: actT.implicitWidth + 22
                                    radius: 7
                                    color: actMa.containsMouse ? Theme.inkP(0.18) : Theme.inkP(0.09)
                                    Text {
                                        id: actT
                                        anchors.centerIn: parent
                                        text: modelData.text
                                        font.family: Theme.font; font.pixelSize: 10; font.bold: true
                                        color: nc.pal.text
                                    }
                                    MouseArea {
                                        id: actMa
                                        anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: if (modelData.ref) modelData.ref.invoke()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Drives the relative timestamps. One timer for the whole list, and only
    // while the panel is actually on screen.
    property int tick: 0
    Timer {
        interval: 30000
        running: nc.visible
        repeat: true
        onTriggered: nc.tick++
    }
}
