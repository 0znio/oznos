//
// BarPopup — a clean card that grows downward out of a bar module.
//
//   BarPopup { id: pop; anchorItem: someModule; cardW: 360; cardH: 200
//       /* card contents go inside `card` */ }
//   pop.requested = someModule.hovered
//
// Hover-keepalive keeps it open while the module or the card is hovered; a grace
// timer bridges the travel. Opacity follows `visible` (which stays true through
// the grace window) so moving between pill and card never flickers.
//
import QtQuick
import Quickshell
import "."

PopupWindow {
    id: pop

    property Item anchorItem
    property int cardW: 320
    property int cardH: 200
    property int gap: 7
    property bool requested: false
    // When the bar is docked at the bottom edge, the card must grow upward instead.
    property bool growUp: Theme.atBottom
    default property alias body: card.data

    readonly property bool wantOpen: requested || cardHover.hovered

    anchor.item: anchorItem
    anchor.rect.x: anchorItem ? Math.round((anchorItem.width - pop.implicitWidth) / 2) : 0
    anchor.rect.y: anchorItem ? (growUp ? -pop.implicitHeight - gap : anchorItem.height + gap) : 0

    implicitWidth: cardW
    implicitHeight: cardH
    color: "transparent"
    visible: false

    onWantOpenChanged: {
        if (wantOpen) { closeTimer.stop(); pop.visible = true }
        else closeTimer.restart()
    }
    Timer {
        id: closeTimer
        interval: 200
        onTriggered: if (!pop.wantOpen) pop.visible = false
    }

    Rectangle {
        id: bg
        anchors.fill: parent
        radius: 20
        transformOrigin: pop.growUp ? Item.Bottom : Item.Top
        opacity: pop.visible ? 1 : 0
        scale: pop.visible ? 1 : 0.92
        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }

        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.bar.popupBg }
            GradientStop { position: 1.0; color: Theme.bar.popupBg2 }
        }
        border.width: 1
        border.color: Theme.bar.popupBorder

        HoverHandler { id: cardHover }

        Rectangle {   // subtle top sheen
            anchors { top: parent.top; left: parent.left; right: parent.right }
            anchors.margins: 1
            height: parent.height / 2
            radius: parent.radius
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.inkB(0.05) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        Item { id: card; anchors.fill: parent; anchors.margins: 18 }
    }
}
