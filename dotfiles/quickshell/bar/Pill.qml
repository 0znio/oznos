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
    // Floor on the pill width. Icon-only modules pad a single glyph, so their
    // width followed the glyph's advance — and the four glyphs are set at four
    // different pixel sizes, which left the launcher, sidebar, gear and power
    // buttons visibly unequal in a row. A shared floor squares them up without
    // forcing every pill (clock, taskbar) to the same size.
    property real minWidth: 0
    property bool interactive: false
    property alias hovered: hover.hovered

    signal clicked(var mouse)
    signal wheel(real dy)

    radius: Theme.pillRadius
    color: Theme.bar.bg
    // Light palettes have almost no luminance gap between the pill and a pale
    // wallpaper, so the module edge has to be drawn rather than implied. Dark
    // palettes already separate themselves and get no border.
    border.width: Theme.bar.dark ? 0 : 1
    border.color: Theme.inkB(0.13)
    implicitWidth: Math.max(minWidth, row.implicitWidth + hpad * 2)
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
