//
// ScreenshotAction — one action button in the screenshot result card
// (Copy / Save / Delete). A tinted icon, a label and a shortcut hint; the whole
// tile lifts and fills toward its tint on hover.
//
import QtQuick
import "."

Item {
    id: a
    property string glyph: ""
    property string label: ""
    property string sub: ""
    property color  tint: Theme.accent
    signal trigger()

    height: 58

    Rectangle {
        id: bg
        anchors.fill: parent
        radius: 15
        color: ma.containsMouse ? Qt.rgba(a.tint.r, a.tint.g, a.tint.b, 0.18)
                                : Qt.rgba(1, 1, 1, 0.05)
        border.width: 1
        border.color: ma.containsMouse ? Qt.rgba(a.tint.r, a.tint.g, a.tint.b, 0.6)
                                       : Qt.rgba(1, 1, 1, 0.08)
        scale: ma.pressed ? 0.97 : 1.0
        Behavior on color { ColorAnimation { duration: 120 } }
        Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

        Row {
            anchors.centerIn: parent
            spacing: 9
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: a.glyph
                font.family: Theme.iconFont; font.pixelSize: 21
                color: ma.containsMouse ? a.tint : Qt.rgba(1, 1, 1, 0.85)
                Behavior on color { ColorAnimation { duration: 120 } }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1
                Text {
                    text: a.label
                    font.family: Theme.font; font.pixelSize: 14; font.bold: true
                    color: "white"
                }
                Text {
                    text: a.sub
                    font.family: Theme.font; font.pixelSize: 10
                    color: Qt.rgba(1, 1, 1, 0.4)
                }
            }
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: a.trigger()
    }
}
