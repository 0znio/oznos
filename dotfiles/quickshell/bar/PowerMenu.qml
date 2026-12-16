//
// PowerMenu — a "session console" replacing the rofi powermenu.
//
// Full-screen layer-shell overlay over a dimmed, frosted scrim (blurred by the
// Hyprland layerrule on the quickshell-bar-popup namespace). A glass card sits
// dead-centre: a session header (greeting + host + uptime) on top, then a
// vertical stack of wide action rows (Lock / Suspend / Log Out / Reboot /
// Shutdown), each with a tinted icon, a title and a subtitle. The selected row
// fills with its accent colour and glows; ↑/↓ move, ↵ activates. The
// destructive actions (log out / reboot / shutdown) ask for a second press to
// confirm — the row shows a pulsing ring — so nothing fires by accident.
//
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "."

PanelWindow {
    id: w

    property bool open: false

    // host / uptime (refreshed each time the menu opens)
    property string host: ""
    property string uptime: ""

    // live clock → drives both the greeting and the header time/date
    SystemClock { id: clock; precision: SystemClock.Minutes }
    readonly property string greet: {
        var h = clock.date.getHours()
        if (h < 5)  return "Good night"
        if (h < 12) return "Good morning"
        if (h < 17) return "Good afternoon"
        if (h < 21) return "Good evening"
        return "Good night"
    }

    property int selected: 0
    property int pending: -1     // index awaiting a confirm press

    readonly property color ink: Qt.rgba(0.07, 0.07, 0.09, 1)   // dark text on bright fills

    readonly property var actions: [
        { name: "Lock",     sub: "Lock the screen",          icon: "\u{f033e}", color: Theme.panel.accent,    cmd: "hyprlock",              confirm: false },
        { name: "Suspend",  sub: "Sleep to RAM",             icon: "\u{f04b2}", color: Theme.panel.volFg,     cmd: "systemctl suspend",     confirm: false },
        { name: "Log Out",  sub: "End the Hyprland session", icon: "\u{f0343}", color: Theme.panel.netFg,     cmd: "hyprctl dispatch 'hl.dsp.exit()'", confirm: true  },
        { name: "Reboot",   sub: "Restart the system",       icon: "\u{f0709}", color: Theme.panel.brightFg,  cmd: "systemctl reboot",      confirm: true  },
        { name: "Shutdown", sub: "Power off the system",     icon: "\u{f0425}", color: Theme.panel.wsActive,  cmd: "systemctl poweroff",    confirm: true  }
    ]

    onSelectedChanged: pending = -1

    function activate(i) {
        var a = actions[i]
        if (a.confirm && pending !== i) { pending = i; return }
        w.open = false
        pending = -1
        runner.command = ["sh", "-c", a.cmd]
        runner.running = true
    }
    Process { id: runner }

    Process {
        id: infoProc
        command: ["sh", "-c", "printf '%s\\n%s' \"$(hostname)\" \"$(uptime -p | sed 's/^up //')\""]
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = this.text.split("\n")
                w.host = (lines[0] || "").trim()
                w.uptime = (lines[1] || "").trim()
            }
        }
    }

    // ======================================================================
    //  Window
    // ======================================================================
    anchors { top: true; left: true; right: true; bottom: true }
    exclusionMode: ExclusionMode.Ignore
    exclusiveZone: 0
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-bar-popup"
    WlrLayershell.keyboardFocus: w.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    visible: false

    onOpenChanged: {
        if (open) {
            closeTimer.stop()
            w.visible = true
            selected = 0; pending = -1
            infoProc.running = true
            focusTimer.restart()
        } else {
            closeTimer.restart()
        }
    }
    Timer { id: closeTimer; interval: 200; onTriggered: if (!w.open) w.visible = false }
    Timer { id: focusTimer; interval: 24; onTriggered: keyCatcher.forceActiveFocus() }

    // dimmed, frosted scrim — also the outside-click catcher
    Rectangle {
        id: scrim
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.46)
        opacity: w.visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent; onClicked: w.open = false }
    }

    Item {
        id: g
        anchors.fill: parent
        transformOrigin: Item.Center
        opacity: w.visible ? 1 : 0
        scale: w.visible ? 1 : 0.97
        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 210; easing.type: Easing.OutBack; easing.overshoot: 1.02 } }

        RectangularShadow {
            anchors.fill: card
            radius: card.radius
            blur: 60
            spread: 2
            offset.y: 22
            color: Qt.rgba(0, 0, 0, 0.6)
        }

        Rectangle {
            id: card
            anchors.centerIn: parent
            width: 460
            height: content.implicitHeight + 44
            radius: 28
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.panel.popupBg }
                GradientStop { position: 1.0; color: Theme.panel.popupBg2 }
            }
            border.width: 1
            border.color: Theme.panel.popupBorder

            MouseArea { anchors.fill: parent }

            Rectangle {   // top sheen
                anchors { top: parent.top; left: parent.left; right: parent.right }
                anchors.margins: 1
                height: 104
                radius: parent.radius
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.inkP(0.05) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            // keyboard handling lives on this focusable catcher
            FocusScope {
                id: keyCatcher
                anchors.fill: parent
                focus: true
                Keys.onPressed: (ev) => {
                    if (ev.key === Qt.Key_Escape) { w.open = false; ev.accepted = true }
                    else if (ev.key === Qt.Key_Up)   { w.selected = (w.selected - 1 + w.actions.length) % w.actions.length; ev.accepted = true }
                    else if (ev.key === Qt.Key_Down || ev.key === Qt.Key_Tab) { w.selected = (w.selected + 1) % w.actions.length; ev.accepted = true }
                    else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { w.activate(w.selected); ev.accepted = true }
                }
            }

            Column {
                id: content
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 22
                spacing: 18

                // ---------- session header ----------
                Item {
                    width: parent.width
                    height: 50

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 14

                        Rectangle {
                            width: 50; height: 50; radius: 25
                            anchors.verticalCenter: parent.verticalCenter
                            color: Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.14)
                            border.width: 1.5
                            border.color: Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.5)
                            Text {
                                anchors.centerIn: parent
                                text: "\u{f0426}"   // 󰐦 power-standby
                                font.family: Theme.iconFont; font.pixelSize: 24
                                color: Theme.panel.accent
                            }
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 3
                            Text {
                                text: w.greet
                                font.family: Theme.font; font.pixelSize: 19; font.bold: true
                                color: Theme.panel.text
                            }
                            Text {
                                text: w.host + (w.uptime.length ? "  ·  up " + w.uptime : "")
                                font.family: Theme.font; font.pixelSize: 12
                                color: Theme.inkP(0.45)
                            }
                        }
                    }

                    Column {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Text {
                            anchors.right: parent.right
                            text: Theme.clock24h ? Qt.formatDateTime(clock.date, "HH:mm")
                                                 : Qt.formatDateTime(clock.date, "h:mm AP")
                            font.family: Theme.font; font.pixelSize: 22; font.bold: true
                            color: Theme.panel.text
                        }
                        Text {
                            anchors.right: parent.right
                            text: Qt.formatDateTime(clock.date, "ddd, dd MMM")
                            font.family: Theme.font; font.pixelSize: 11
                            color: Theme.inkP(0.45)
                        }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: Theme.inkP(0.07) }

                // ---------- action rows ----------
                Column {
                    width: parent.width
                    spacing: 9

                    Repeater {
                        model: w.actions
                        Item {
                            id: row
                            required property var modelData
                            required property int index
                            width: parent.width
                            height: 64
                            readonly property bool active: w.selected === index
                            readonly property bool confirming: w.pending === index
                            readonly property color col: modelData.color

                            // glow when selected
                            RectangularShadow {
                                anchors.fill: bg
                                radius: bg.radius
                                blur: 30
                                spread: 0
                                color: row.active ? Qt.rgba(row.col.r, row.col.g, row.col.b, 0.5) : "transparent"
                                Behavior on color { ColorAnimation { duration: 150 } }
                            }

                            // pulsing ring while awaiting confirmation
                            Rectangle {
                                anchors.fill: bg
                                anchors.margins: -3
                                radius: bg.radius + 3
                                color: "transparent"
                                border.width: 2
                                border.color: row.col
                                visible: row.confirming
                                SequentialAnimation on opacity {
                                    running: row.confirming
                                    loops: Animation.Infinite
                                    NumberAnimation { from: 0.15; to: 1.0; duration: 620; easing.type: Easing.InOutSine }
                                    NumberAnimation { from: 1.0; to: 0.15; duration: 620; easing.type: Easing.InOutSine }
                                }
                            }

                            Rectangle {
                                id: bg
                                anchors.fill: parent
                                radius: 17
                                gradient: Gradient {
                                    GradientStop {
                                        position: 0.0
                                        color: row.active ? Qt.lighter(row.col, 1.12) : Theme.inkP(0.045)
                                    }
                                    GradientStop {
                                        position: 1.0
                                        color: row.active ? row.col : Theme.inkP(0.025)
                                    }
                                }
                                border.width: row.active ? 0 : 1
                                border.color: Theme.inkP(0.08)
                                scale: row.active ? 1.0 : 0.985
                                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                                // icon badge
                                Rectangle {
                                    id: iconBox
                                    anchors.left: parent.left
                                    anchors.leftMargin: 11
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 42; height: 42; radius: 12
                                    color: row.active ? Qt.rgba(0, 0, 0, 0.16)
                                                      : Qt.rgba(row.col.r, row.col.g, row.col.b, 0.16)
                                    Behavior on color { ColorAnimation { duration: 140 } }
                                    Text {
                                        anchors.centerIn: parent
                                        text: row.modelData.icon
                                        font.family: Theme.iconFont; font.pixelSize: 24
                                        color: row.active ? w.ink : row.col
                                        Behavior on color { ColorAnimation { duration: 140 } }
                                    }
                                }

                                // title + subtitle
                                Column {
                                    anchors.left: iconBox.right
                                    anchors.leftMargin: 14
                                    anchors.right: hint.left
                                    anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
                                    Text {
                                        text: row.modelData.name
                                        font.family: Theme.font; font.pixelSize: 16; font.bold: true
                                        color: row.active ? w.ink : Theme.panel.text
                                        Behavior on color { ColorAnimation { duration: 140 } }
                                    }
                                    Text {
                                        width: parent.width
                                        text: row.confirming ? "Press ↵ again to confirm" : row.modelData.sub
                                        font.family: Theme.font; font.pixelSize: 12
                                        font.bold: row.confirming
                                        color: row.active ? Qt.rgba(w.ink.r, w.ink.g, w.ink.b, 0.72)
                                                          : Theme.inkP(0.42)
                                        elide: Text.ElideRight
                                    }
                                }

                                // enter hint on the selected row
                                Text {
                                    id: hint
                                    anchors.right: parent.right
                                    anchors.rightMargin: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "\u{f0311}"   // 󰌑 keyboard-return
                                    font.family: Theme.iconFont; font.pixelSize: 19
                                    color: w.ink
                                    opacity: row.active ? 0.8 : 0
                                    Behavior on opacity { NumberAnimation { duration: 140 } }
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPositionChanged: w.selected = row.index
                                onClicked: { w.selected = row.index; w.activate(row.index) }
                            }
                        }
                    }
                }

                // ---------- footer hint ----------
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: w.pending >= 0
                          ? "press ↵ again to " + w.actions[w.pending].name.toLowerCase()
                          : "↑ ↓ select   ·   ↵ confirm   ·   esc cancel"
                    font.family: Theme.font; font.pixelSize: 12
                    color: w.pending >= 0 ? w.actions[w.pending].color : Theme.inkP(0.4)
                    Behavior on color { ColorAnimation { duration: 140 } }
                }
            }
        }
    }
}
