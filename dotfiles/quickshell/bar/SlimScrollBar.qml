import QtQuick
import QtQuick.Controls

// A slim, auto-hiding vertical scrollbar used across the popups. It is ~10px
// wide; pair it with a matching right gutter on the flickable's CONTENT (reduce
// the content item's width by `gutter`, default 12) so the bar never draws over
// content — previously the sidebar clock's AM/PM and list badges sat under it.
// The gutter is a constant (not tied to the bar's visibility), so it can't form
// a width⇄height binding loop even when the content wraps.
ScrollBar {
    id: sb
    policy: ScrollBar.AsNeeded
    padding: 2

    // The reserved gutter callers should subtract from their content width.
    readonly property int gutter: 12

    contentItem: Rectangle {
        implicitWidth: 6
        radius: 3
        color: Qt.rgba(1, 1, 1, sb.pressed ? 0.55 : sb.hovered ? 0.40 : 0.24)
        opacity: sb.size < 1.0 ? 1 : 0
        Behavior on color { ColorAnimation { duration: 120 } }
        Behavior on opacity { NumberAnimation { duration: 150 } }
    }
    background: null
}
