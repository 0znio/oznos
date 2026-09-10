//
// BluetoothPopup — a Bluetooth manager that grows out of the bluetooth pill.
//
// Built on BarPopup (anchors right under its pill). Uses Quickshell.Bluetooth
// (BlueZ) directly: toggle the adapter, scan, connect / disconnect / pair /
// forget devices, and show battery for connected devices.
//
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Bluetooth
import "."

BarPopup {
    id: btPop
    cardW: 324
    cardH: col.implicitHeight + 36

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool on: adapter ? adapter.enabled : false

    // devices sorted: connected → paired → discovered, then by name
    readonly property var devList: {
        if (!Bluetooth.devices) return []
        var ds = Bluetooth.devices.values.slice()
        ds.sort(function (a, b) {
            var ra = a.connected ? 0 : a.paired ? 1 : 2
            var rb = b.connected ? 0 : b.paired ? 1 : 2
            if (ra !== rb) return ra - rb
            return (a.deviceName || a.name || "").localeCompare(b.deviceName || b.name || "")
        })
        return ds
    }

    // scan while open, stop when closed
    onVisibleChanged: if (adapter) adapter.discovering = visible && on

    Column {
        id: col
        anchors { left: parent.left; right: parent.right; top: parent.top }
        spacing: 12

        // ---------- header ----------
        Item {
            width: parent.width
            height: 28
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 9
                Rectangle {
                    width: 28; height: 28; radius: 9
                    color: Qt.rgba(Theme.btFg.r, Theme.btFg.g, Theme.btFg.b, 0.16)
                    anchors.verticalCenter: parent.verticalCenter
                    Text {
                        anchors.centerIn: parent
                        text: "\u{f00af}"
                        font.family: Theme.iconFont; font.pixelSize: 15
                        color: Theme.btFg
                    }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    Text {
                        text: "Bluetooth"
                        font.family: Theme.font; font.pixelSize: 15; font.bold: true
                        color: "white"
                    }
                    Text {
                        text: !btPop.on ? "Off"
                              : (btPop.adapter && btPop.adapter.discovering) ? "Scanning…"
                              : "On"
                        font.family: Theme.font; font.pixelSize: 10
                        color: Qt.rgba(1, 1, 1, 0.45)
                    }
                }
            }
            // toggle
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                width: 44; height: 25; radius: 13
                color: btPop.on ? Theme.btFg : Qt.rgba(1, 1, 1, 0.18)
                Behavior on color { ColorAnimation { duration: 150 } }
                Rectangle {
                    width: 19; height: 19; radius: 10; color: "white"
                    anchors.verticalCenter: parent.verticalCenter
                    x: btPop.on ? parent.width - width - 3 : 3
                    Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (btPop.adapter) btPop.adapter.enabled = !btPop.adapter.enabled
                }
            }
        }

        // ---------- section label ----------
        Text {
            visible: btPop.on
            text: "DEVICES"
            font.family: Theme.font; font.pixelSize: 10; font.bold: true
            font.letterSpacing: 1.2
            color: Qt.rgba(1, 1, 1, 0.35)
        }

        // ---------- list ----------
        ListView {
            id: list
            visible: btPop.on && btPop.devList.length > 0
            width: parent.width
            height: Math.min(contentHeight, 264)
            clip: true
            model: btPop.devList
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: SlimScrollBar { id: btpScroll }

            delegate: Rectangle {
                required property var modelData
                readonly property var dev: modelData
                width: list.width - btpScroll.gutter
                height: 50
                radius: 11
                color: rowHover.hovered ? Qt.rgba(1, 1, 1, 0.08) : "transparent"
                HoverHandler { id: rowHover }

                // whole-row click (declared first so the action buttons sit on top)
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (dev.connected) dev.disconnect()
                        else if (dev.paired) dev.connect()
                        else dev.pair()
                    }
                }

                Row {
                    anchors.left: parent.left; anchors.leftMargin: 9
                    anchors.right: actions.left; anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 11
                    Item {
                        width: 24; height: 24
                        anchors.verticalCenter: parent.verticalCenter
                        Image {
                            id: di
                            anchors.fill: parent
                            sourceSize.width: 48; sourceSize.height: 48
                            source: dev.icon ? Quickshell.iconPath(dev.icon, true) : ""
                            fillMode: Image.PreserveAspectFit
                            smooth: true; mipmap: true
                            visible: status === Image.Ready
                        }
                        Text {
                            anchors.centerIn: parent
                            visible: di.status !== Image.Ready
                            text: "\u{f00af}"
                            font.family: Theme.iconFont; font.pixelSize: 16
                            color: Qt.rgba(1, 1, 1, 0.8)
                        }
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1
                        Text {
                            text: dev.deviceName || dev.name || dev.address
                            font.family: Theme.font; font.pixelSize: 13
                            color: dev.connected ? "white" : Qt.rgba(1, 1, 1, 0.92)
                            elide: Text.ElideRight
                            width: list.width - 150
                        }
                        Text {
                            text: dev.connected
                                    ? ("Connected" + (dev.batteryAvailable ? "  ·  " + Math.round(dev.battery * 100) + "%" : ""))
                                  : dev.pairing ? "Pairing…"
                                  : dev.state === BluetoothDeviceState.Connecting ? "Connecting…"
                                  : dev.paired ? "Paired" : "Tap to connect"
                            font.family: Theme.font; font.pixelSize: 10
                            color: dev.connected ? Theme.btFg : Qt.rgba(1, 1, 1, 0.5)
                        }
                    }
                }

                // ---- per-device actions ----
                Row {
                    id: actions
                    anchors.right: parent.right; anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 7
                    // forget (paired devices only)
                    Rectangle {
                        visible: dev.paired
                        width: 30; height: 30; radius: 15
                        color: Qt.rgba(0.89, 0.36, 0.36, 0.16)
                        Text { anchors.centerIn: parent; text: "\u{f01b4}"; font.family: Theme.iconFont; font.pixelSize: 13; color: "#e35b5b" }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: dev.forget() }
                    }
                }
            }
        }

        // empty state
        Text {
            visible: btPop.on && btPop.devList.length === 0
            text: (btPop.adapter && btPop.adapter.discovering) ? "Searching for devices…" : "No devices found"
            font.family: Theme.font; font.pixelSize: 12
            color: Qt.rgba(1, 1, 1, 0.45)
        }

        // ---------- footer ----------
        Item {
            visible: btPop.on
            width: parent.width
            height: 26
            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: btPop.devList.length + (btPop.devList.length === 1 ? " device" : " devices")
                font.family: Theme.font; font.pixelSize: 11
                color: Qt.rgba(1, 1, 1, 0.45)
            }
            Rectangle {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                height: 26
                width: scanRow.implicitWidth + 18
                radius: 13
                color: scanHover.hovered ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.05)
                HoverHandler { id: scanHover }
                Row {
                    id: scanRow
                    anchors.centerIn: parent
                    spacing: 6
                    Text {
                        text: "\u{f0210}"   // 󰈐 radar/scan
                        font.family: Theme.iconFont; font.pixelSize: 12
                        color: Qt.rgba(1, 1, 1, 0.8)
                        anchors.verticalCenter: parent.verticalCenter
                        RotationAnimation on rotation {
                            running: btPop.adapter ? btPop.adapter.discovering : false
                            loops: Animation.Infinite; from: 0; to: 360; duration: 1100
                        }
                    }
                    Text {
                        text: "Scan"
                        font.family: Theme.font; font.pixelSize: 11
                        color: Qt.rgba(1, 1, 1, 0.8)
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (btPop.adapter) btPop.adapter.discovering = !btPop.adapter.discovering
                }
            }
        }
    }
}
