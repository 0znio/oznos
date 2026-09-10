//
// Pill — the rounded module background used across the bar (waybar's pill look).
// Visual children land in a centered Row. Interaction is handled internally so
// it never pollutes the layout:
//
//   Pill {
//       interactive: true
//       onClicked: (m) => ...
//       onWheel:   (dy) => ...
//       Text { ... }   // <- goes into the Row
//   }
//
// `hovered` (from a HoverHandler) is exposed for hover-driven popups.
//
import QtQuick
import "."

Rectangle {
    id: pill

    default property alias content: row.data
    property alias spacing: row.spacing
    property real hpad: 15
    property bool interactive: false
    property alias hovered: hover.hovered

    signal clicked(var mouse)
    signal wheel(real dy)

    radius: Theme.pillRadius
    color: Theme.bg
    implicitWidth: row.implicitWidth + hpad * 2
    implicitHeight: Theme.pillHeight

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 7
    }

    HoverHandler { id: hover }

    MouseArea {
        anchors.fill: parent
        enabled: pill.interactive
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        cursorShape: pill.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: (m) => pill.clicked(m)
        onWheel: (w) => pill.wheel(w.angleDelta.y)
    }
}
