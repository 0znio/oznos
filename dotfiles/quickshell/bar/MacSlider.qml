//
// MacSlider — a macOS "Control Center" style capsule slider.
// A tall rounded track with a light fill that grows from the left and a leading
// glyph sitting on the fill. Drag anywhere along it to set the value.
//
//   MacSlider { value: 0.6; icon: "0"; onMoved: (v) => ... }
//
import QtQuick
import "."

Item {
    id: s

    property real value: 0           // 0..1
    property string icon: ""
    property color fillColor: Theme.panel.text
    signal moved(real v)

    implicitWidth: 240
    implicitHeight: 32

    Rectangle {
        id: track
        anchors.fill: parent
        radius: height / 2
        color: Theme.inkP(0.13)
        clip: true

        Rectangle {
            id: fill
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Math.max(height, s.value * track.width)
            radius: height / 2
            color: s.fillColor
            Behavior on width {
                enabled: !drag.pressed
                NumberAnimation { duration: 90 }
            }
        }

        Text {
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            text: s.icon
            font.family: Theme.iconFont
            font.pixelSize: 15
            color: "#1c1c1c"
        }
    }

    MouseArea {
        id: drag
        anchors.fill: parent
        preventStealing: true
        function apply(mx) {
            var v = Math.max(0, Math.min(1, mx / width))
            s.value = v
            s.moved(v)
        }
        onPressed: (m) => apply(m.x)
        onPositionChanged: (m) => { if (pressed) apply(m.x) }
    }
}
