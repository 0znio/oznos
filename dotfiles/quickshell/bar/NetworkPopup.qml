//
// NetworkPopup — a polished Wi-Fi manager that grows straight out of the
// network pill.
//
// Layer-shell window (so it can grab the keyboard for the password field). The
// window is anchored to the top-right and its exclusive zone is ignored, so it
// is NOT pushed down by the bar — it sits flush against the bar pill and scales
// up from the top-right corner, visually emerging from the Wi-Fi area.
//
// Only the card itself is an input region (see `mask`), so the transparent
// shadow padding neither blocks clicks nor extends the hover-keepalive area.
//
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import "."

PanelWindow {
    id: netPop

    property Item anchorItem
    property bool requested: false
    property bool typing: false
    property string pwTarget: ""

    // padding around the card, only for the drop shadow to breathe
    readonly property int sidePad: 22
    readonly property int botPad: 26
    readonly property int cardW: 330
    readonly property int cardH: col.implicitHeight + 36
    readonly property bool wantOpen: requested || cardHover.hovered || typing

    anchors { top: true; right: true }
    exclusionMode: ExclusionMode.Ignore            // don't get pushed by the bar
    margins.top: Theme.topMargin + Theme.pillHeight + 2   // flush under the pill
    margins.right: {
        if (!anchorItem) return 14
        var rightX = anchorItem.mapToItem(null, anchorItem.width, 0).x
        var _ = anchorItem.x + anchorItem.width        // keep reactive on layout
        var sw = netPop.screen ? netPop.screen.width : 1920
        return Math.round(Math.max(8, sw - rightX - sidePad))
    }

    implicitWidth: cardW + sidePad * 2
    implicitHeight: cardH + botPad

    color: "transparent"
    exclusiveZone: 0
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-bar-popup"
    WlrLayershell.keyboardFocus: typing ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    visible: false

    // Restrict input to the card only — transparent padding stays click-through
    // and doesn't keep the hover-keepalive alive.
    mask: Region { item: bg }

    function sigIcon(s) {
        if (s >= 75) return "\u{f0928}"
        if (s >= 50) return "\u{f0925}"
        if (s >= 25) return "\u{f0922}"
        return "\u{f091f}"
    }
    function pick(net) {
        Net.lastError = ""
        if (net.active) return
        if (Net.isKnown(net.ssid)) { Net.connectKnown(net.ssid); return }
        if (net.secure) {
            netPop.pwTarget = net.ssid
            netPop.typing = true
            pwField.text = ""
            Qt.callLater(function () { pwField.forceActiveFocus() })
        } else {
            Net.connectNew(net.ssid, "")
        }
    }
    function submitPassword() {
        if (pwField.text.length === 0) return
        Net.connectNew(netPop.pwTarget, pwField.text)
        netPop.typing = false; netPop.pwTarget = ""; pwField.text = ""
    }
    function cancelPassword() {
        netPop.typing = false; netPop.pwTarget = ""; pwField.text = ""
    }

    onWantOpenChanged: {
        if (wantOpen) { closeTimer.stop(); netPop.visible = true; Net.rescan() }
        else closeTimer.restart()
    }
    Timer {
        id: closeTimer
        interval: 220
        onTriggered: if (!netPop.wantOpen) { netPop.visible = false; netPop.cancelPassword() }
    }

    Item {
        id: group
        anchors.fill: parent
        transformOrigin: Item.TopRight
        opacity: netPop.visible ? 1 : 0
        scale: netPop.visible ? 1 : 0.90
        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 210; easing.type: Easing.OutBack; easing.overshoot: 1.04 } }

        RectangularShadow {
            anchors.fill: bg
            radius: bg.radius
            blur: 40
            spread: 1
            offset.y: 12
            color: Qt.rgba(0, 0, 0, 0.5)
        }

        Rectangle {
            id: bg
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.rightMargin: netPop.sidePad
            width: netPop.cardW
            height: netPop.cardH
            radius: 22
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.panel.popupBg }
                GradientStop { position: 1.0; color: Theme.panel.popupBg2 }
            }
            border.width: 1
            border.color: Theme.panel.popupBorder

            HoverHandler { id: cardHover }
            Keys.onEscapePressed: netPop.typing ? netPop.cancelPassword() : (netPop.requested = false)

            Rectangle {   // top sheen
                anchors { top: parent.top; left: parent.left; right: parent.right }
                anchors.margins: 1
                height: 60
                radius: parent.radius
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.inkP(0.05) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            Column {
                id: col
                anchors { left: parent.left; right: parent.right; top: parent.top }
                anchors.margins: 18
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
                            color: Qt.rgba(Theme.panel.netFg.r, Theme.panel.netFg.g, Theme.panel.netFg.b, 0.16)
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                anchors.centerIn: parent
                                text: "\u{f0928}"
                                font.family: Theme.iconFont; font.pixelSize: 15
                                color: Theme.panel.netFg
                            }
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                text: "Wi-Fi"
                                font.family: Theme.font; font.pixelSize: 15; font.bold: true
                                color: Theme.panel.text
                            }
                            Text {
                                text: Net.wifiEnabled ? (Net.connected ? Net.ssid : "Not connected") : "Off"
                                font.family: Theme.font; font.pixelSize: 10
                                color: Theme.inkP(0.45)
                            }
                        }
                    }
                    // toggle
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                        width: 44; height: 25; radius: 13
                        color: Net.wifiEnabled ? Theme.panel.netFg : Theme.inkP(0.18)
                        Behavior on color { ColorAnimation { duration: 150 } }
                        Rectangle {
                            width: 19; height: 19; radius: 10; color: Theme.panel.text
                            anchors.verticalCenter: parent.verticalCenter
                            x: Net.wifiEnabled ? parent.width - width - 3 : 3
                            Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Net.setWifi(!Net.wifiEnabled) }
                    }
                }

                // ---------- wired (ethernet) ----------
                Rectangle {
                    width: parent.width
                    visible: Net.ethernet
                    height: 56
                    radius: 14
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.20) }
                        GradientStop { position: 1.0; color: Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.09) }
                    }
                    border.width: 1
                    border.color: Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.42)

                    Row {
                        anchors.left: parent.left; anchors.leftMargin: 13
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 11
                        Rectangle {
                            width: 34; height: 34; radius: 11
                            anchors.verticalCenter: parent.verticalCenter
                            color: Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.18)
                            Text {
                                anchors.centerIn: parent
                                text: "\u{f0200}"          // ethernet
                                font.family: Theme.iconFont; font.pixelSize: 18
                                color: Theme.panel.accent
                            }
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Text {
                                text: "Ethernet"
                                font.family: Theme.font; font.pixelSize: 14; font.bold: true
                                color: Theme.panel.text
                            }
                            Text {
                                text: "Connected" + (Net.ethIp ? "  ·  " + Net.ethIp : "")
                                font.family: Theme.font; font.pixelSize: 10
                                color: Theme.inkP(0.6)
                                elide: Text.ElideRight
                                width: 180
                            }
                        }
                    }
                    // wired badge
                    Rectangle {
                        anchors.right: parent.right; anchors.rightMargin: 13
                        anchors.verticalCenter: parent.verticalCenter
                        width: wiredTag.implicitWidth + 16; height: 22; radius: 11
                        color: Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.20)
                        Text {
                            id: wiredTag
                            anchors.centerIn: parent
                            text: "WIRED"
                            font.family: Theme.font; font.pixelSize: 9; font.bold: true
                            font.letterSpacing: 1
                            color: Theme.panel.accent
                        }
                    }
                }

                // ---------- connected hero ----------
                Rectangle {
                    width: parent.width
                    visible: Net.connected
                    height: visible ? 56 : 0
                    radius: 14
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.rgba(Theme.panel.netFg.r, Theme.panel.netFg.g, Theme.panel.netFg.b, 0.22) }
                        GradientStop { position: 1.0; color: Qt.rgba(Theme.panel.netFg.r, Theme.panel.netFg.g, Theme.panel.netFg.b, 0.10) }
                    }
                    border.width: 1
                    border.color: Qt.rgba(Theme.panel.netFg.r, Theme.panel.netFg.g, Theme.panel.netFg.b, 0.45)

                    Row {
                        anchors.left: parent.left; anchors.leftMargin: 13
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 11
                        Text {
                            text: netPop.sigIcon(Net.signalStrength)
                            font.family: Theme.iconFont; font.pixelSize: 22
                            color: Theme.panel.netFg
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Text {
                                text: Net.ssid
                                font.family: Theme.font; font.pixelSize: 14; font.bold: true
                                color: Theme.panel.text
                            }
                            Text {
                                text: "Connected" + (Net.ipAddr ? "  ·  " + Net.ipAddr : "")
                                font.family: Theme.font; font.pixelSize: 10
                                color: Theme.inkP(0.6)
                            }
                        }
                    }
                    Row {
                        anchors.right: parent.right; anchors.rightMargin: 11
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 7
                        Rectangle {
                            width: 30; height: 30; radius: 15; color: Theme.inkP(0.12)
                            Text { anchors.centerIn: parent; text: "\u{f05aa}"; font.family: Theme.iconFont; font.pixelSize: 14; color: Theme.panel.text }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Net.disconnect() }
                        }
                        Rectangle {
                            width: 30; height: 30; radius: 15; color: Qt.rgba(0.89,0.36,0.36,0.18)
                            Text { anchors.centerIn: parent; text: "\u{f01b4}"; font.family: Theme.iconFont; font.pixelSize: 14; color: "#e35b5b" }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Net.forget(Net.ssid) }
                        }
                    }
                }

                // ---------- password entry ----------
                Rectangle {
                    width: parent.width
                    visible: netPop.typing
                    height: visible ? 46 : 0
                    radius: 13
                    color: Theme.inkP(0.08)
                    border.width: 1
                    border.color: Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.65)
                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 13; anchors.rightMargin: 8
                        spacing: 9
                        Text {
                            text: "\u{f033e}"
                            font.family: Theme.iconFont; font.pixelSize: 15; color: Theme.panel.accent
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        TextField {
                            id: pwField
                            width: parent.width - 95
                            anchors.verticalCenter: parent.verticalCenter
                            placeholderText: "Password for " + netPop.pwTarget
                            echoMode: TextInput.Password
                            color: Theme.panel.text
                            font.family: Theme.font; font.pixelSize: 13
                            background: Item {}
                            onAccepted: netPop.submitPassword()
                            Keys.onEscapePressed: netPop.cancelPassword()
                        }
                        Rectangle {
                            width: 58; height: 32; radius: 10
                            anchors.verticalCenter: parent.verticalCenter
                            color: Theme.panel.accent
                            Text { anchors.centerIn: parent; text: "Join"; font.family: Theme.font; font.pixelSize: 12; font.bold: true; color: "#06121c" }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: netPop.submitPassword() }
                        }
                    }
                }

                // ---------- section label ----------
                Text {
                    text: "NETWORKS"
                    font.family: Theme.font; font.pixelSize: 10; font.bold: true
                    font.letterSpacing: 1.2
                    color: Theme.inkP(0.35)
                }

                // ---------- list ----------
                ListView {
                    id: list
                    width: parent.width
                    height: Math.min(contentHeight, 222)
                    clip: true
                    model: Net.networks
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: SlimScrollBar { id: npScroll }

                    delegate: Rectangle {
                        required property var modelData
                        width: list.width - npScroll.gutter
                        // active network lives in the hero card above — collapse its row
                        height: modelData.active ? 0 : 44
                        visible: !modelData.active
                        radius: 11
                        color: rowHover.hovered ? Theme.inkP(0.08) : "transparent"
                        HoverHandler { id: rowHover }

                        Row {
                            anchors.left: parent.left; anchors.leftMargin: 9
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 12
                            Text {
                                text: netPop.sigIcon(modelData.signal)
                                font.family: Theme.iconFont; font.pixelSize: 18
                                color: Theme.inkP(0.85)
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                text: modelData.ssid
                                font.family: Theme.font; font.pixelSize: 13
                                color: Theme.panel.text
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                        Row {
                            anchors.right: parent.right; anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8
                            Text {
                                visible: Net.isKnown(modelData.ssid)
                                text: "saved"
                                font.family: Theme.font; font.pixelSize: 10
                                color: Theme.inkP(0.4)
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                visible: modelData.secure
                                text: "\u{f033e}"
                                font.family: Theme.iconFont; font.pixelSize: 12
                                color: Theme.inkP(0.4)
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: netPop.pick(modelData)
                        }
                    }
                }

                // ---------- footer ----------
                Item {
                    width: parent.width
                    height: 18
                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: Net.connecting ? "Connecting…"
                              : Net.lastError.length ? Net.lastError
                              : Net.scanning ? "Scanning…"
                              : Net.networks.length + " networks found"
                        font.family: Theme.font; font.pixelSize: 11
                        color: Net.lastError.length ? "#e35b5b" : Theme.inkP(0.45)
                    }
                    // Rescan — a real tappable chip, padded off the right edge
                    Rectangle {
                        id: rescanBtn
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: 26
                        width: rescanRow.implicitWidth + 18
                        radius: 13
                        color: rescanHover.hovered ? Theme.inkP(0.12) : Theme.inkP(0.05)
                        HoverHandler { id: rescanHover }
                        Row {
                            id: rescanRow
                            anchors.centerIn: parent
                            spacing: 6
                            Text {
                                text: "\u{f0450}"
                                font.family: Theme.iconFont; font.pixelSize: 12
                                color: Theme.inkP(0.8)
                                anchors.verticalCenter: parent.verticalCenter
                                RotationAnimation on rotation {
                                    running: Net.scanning; loops: Animation.Infinite
                                    from: 0; to: 360; duration: 900
                                }
                            }
                            Text {
                                text: "Rescan"
                                font.family: Theme.font; font.pixelSize: 11
                                color: Theme.inkP(0.8)
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Net.rescan() }
                    }
                }
            }
        }
    }
}
