//
// StatRow — one device as a horizontal meter. Used for the GPU list, where the
// number of entries is not known ahead of time (a hybrid laptop has two cards)
// and a row absorbs that without reflowing the card the way extra rings would.
//
//   ● NVIDIA  dGPU  42°                                        0%
//     ▓▓▓▓▓▓▓▓░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░
//     GeForce RTX 5050 Laptop                       0.0 / 8.0 GB
//
// Load is always the bar; capacity is always the text on the right. They are
// different quantities and never share a channel.
//
import QtQuick
import "."

Item {
    id: row

    property string icon: ""
    property string label: ""
    property string chip: ""          // "iGPU" / "dGPU", omitted when blank
    property string badge: ""         // e.g. a temperature, "42°"
    property color badgeColor: Theme.inkB(0.52)
    property real value: 0            // 0..1
    property bool hasValue: true      // false → dash, for drivers with no counter
    property string detailLeft: ""
    property string detailRight: ""
    property color tint: Theme.bar.accent

    implicitHeight: 48

    Row {
        id: head
        anchors.left: parent.left
        anchors.top: parent.top
        height: 18
        spacing: 6

        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: row.icon !== ""
            text: row.icon
            font.family: Theme.iconFont
            font.pixelSize: 14
            color: row.tint
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: row.label
            font.family: Theme.font
            font.pixelSize: 12
            font.bold: true
            color: Theme.inkB(0.94)
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            visible: row.chip !== ""
            width: chipText.implicitWidth + 10
            height: 15
            radius: 4
            color: Qt.rgba(row.tint.r, row.tint.g, row.tint.b, 0.16)
            Text {
                id: chipText
                anchors.centerIn: parent
                text: row.chip
                font.family: Theme.font
                font.pixelSize: 9
                font.bold: true
                color: row.tint
            }
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            visible: row.badge !== ""
            width: badgeText.implicitWidth + 9
            height: 15
            radius: 4
            color: Theme.inkB(0.07)
            Text {
                id: badgeText
                anchors.centerIn: parent
                text: row.badge
                font.family: Theme.font
                font.pixelSize: 9
                font.bold: true
                color: row.badgeColor
            }
        }
    }

    Text {
        anchors.right: parent.right
        anchors.verticalCenter: head.verticalCenter
        text: row.hasValue ? Math.round(row.value * 100) + "%" : "—"
        font.family: Theme.font
        font.pixelSize: 15
        font.bold: true
        color: row.hasValue ? row.tint : Theme.inkB(0.3)
    }

    Rectangle {
        id: track
        anchors.top: head.bottom
        anchors.topMargin: 7
        anchors.left: parent.left
        anchors.right: parent.right
        height: 7
        radius: height / 2
        color: Theme.inkB(0.06)
        border.width: 1
        border.color: Theme.inkB(0.04)

        Rectangle {
            id: fill
            width: parent.width * (row.hasValue ? Math.max(0, Math.min(1, row.value)) : 0)
            height: parent.height
            radius: parent.radius
            // A flat block at this height looks like a sticker; the gradient
            // gives the fill a light source and keeps the cap from reading as
            // a hard edge against the track.
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop {
                    position: 0.0
                    color: Qt.rgba(row.tint.r, row.tint.g, row.tint.b, 0.55)
                }
                GradientStop { position: 1.0; color: row.tint }
            }
            Behavior on width {
                NumberAnimation { duration: 480; easing.type: Easing.OutCubic }
            }
        }
    }

    Text {
        id: dRight
        anchors.right: parent.right
        anchors.top: track.bottom
        anchors.topMargin: 6
        text: row.detailRight
        font.family: Theme.font
        font.pixelSize: 10
        color: Theme.inkB(0.5)
    }

    Text {
        anchors.left: parent.left
        anchors.top: track.bottom
        anchors.topMargin: 6
        width: row.width - dRight.width - 12
        text: row.detailLeft
        elide: Text.ElideRight
        font.family: Theme.font
        font.pixelSize: 10
        color: Theme.inkB(0.42)
    }
}
