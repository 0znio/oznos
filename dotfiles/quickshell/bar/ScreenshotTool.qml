//
// Screenshot — a two-stage screenshot tool for the bar (SUPER + Print).
//
// Stage 1: a compact "island" slides up from the bottom edge offering three
//   capture modes — Window, Full screen, Selection. Pick one (click, or ← →
//   / 1 2 3 then ↵). The island hides itself and the actual grab runs through
//   scripts/screenshot.sh (hyprshot under the hood), spawned via
//   `hyprctl dispatch exec` so slurp's overlay maps correctly.
//
// Stage 2: the script reports the captured file back over IPC; a floating card
//   fades in dead-centre showing the shot with three actions — Copy (to the
//   clipboard), Save (to ~/Pictures/Screenshots), or Delete (discard). Esc just
//   closes it and leaves the temp file in the runtime dir (cleared on reboot).
//
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "."

Scope {
    id: shot

    // ---- public entry point (called from the SUPER+Print GlobalShortcut) ----
    function begin() {
        if (busy || resultWin.open) return
        pickerWin.selected = 2          // default highlight: Selection
        pickerWin.open = true
    }

    // ---- state ----
    property bool   busy: false         // a capture is in flight
    property string outPath: ""         // the captured file
    readonly property string script: Quickshell.env("HOME") + "/.config/quickshell/bar/scripts/screenshot.sh"

    readonly property color ink: Qt.rgba(0.07, 0.07, 0.09, 1)   // dark text on bright fills

    // Window / Full screen / Selection
    // NOTE: these codepoints were verified by rendering the actual Nerd Font —
    // the MDI names don't map cleanly (e.g. F0177 is a coffee cup, F018E a
    // contact card). f08c6 = window frame, f0379 = monitor, f0293 = crop brackets.
    readonly property var modes: [
        { key: "window", name: "Window",      sub: "Pick a window",     icon: "\u{f08c6}", color: Theme.panel.taskFg },
        { key: "screen", name: "Full screen", sub: "The whole monitor", icon: "\u{f0379}", color: Theme.panel.accent },
        { key: "region", name: "Selection",   sub: "Drag a region",     icon: "\u{f0293}", color: Theme.panel.clockFg }
    ]

    // whether to bake the mouse cursor into the grab (persisted, toggled on the island)
    function toggleCursor() { Settings.shotCaptureCursor = !Settings.shotCaptureCursor; Settings.save() }

    // ---- capture orchestration ----
    function capture(mode) {
        if (busy) return
        busy = true
        var cur = Settings.shotCaptureCursor ? "1" : "0"
        captureProc.command = ["hyprctl", "dispatch", "hl.dsp.exec_cmd(\"bash " + shot.script + " " + mode + " " + cur + "\")"]
        captureProc.running = true      // spawn now, while the island still holds the seat…
        hideTimer.restart()             // …then close the island a moment later
        safetyTimer.restart()
    }
    Process { id: captureProc }
    Process { id: actionProc }          // reused for copy / save / delete

    // close the picker shortly after the grab is spawned (see ai-screenshot.sh note)
    Timer { id: hideTimer;   interval: 130;    onTriggered: pickerWin.open = false }
    // if the script never reports back, don't get wedged
    Timer { id: safetyTimer; interval: 120000; onTriggered: shot.busy = false }

    IpcHandler {
        target: "screenshot"
        function done(path: string): void {
            safetyTimer.stop()
            shot.busy = false
            if (path && path.length > 0) {
                shot.outPath = path
                resultWin.state = "idle"
                resultWin.open = true
            }
        }
    }

    // ---- result actions ----
    function doCopy() {
        actionProc.command = ["sh", "-c", "wl-copy --type image/png < \"$1\"", "_", shot.outPath]
        actionProc.running = true
        resultWin.state = "copied"
        resultClose.restart()
    }
    function doSave() {
        actionProc.command = ["sh", "-c",
            "d=\"$HOME/Pictures/Screenshots\"; mkdir -p \"$d\"; " +
            "f=\"$d/Screenshot-$(date +%Y%m%d-%H%M%S).png\"; " +
            "cp \"$1\" \"$f\" && notify-send -a Screenshot 'Screenshot saved' \"$f\"",
            "_", shot.outPath]
        actionProc.running = true
        resultWin.state = "saved"
        resultClose.restart()
    }
    function doDelete() {
        actionProc.command = ["sh", "-c", "rm -f \"$1\"", "_", shot.outPath]
        actionProc.running = true
        shot.outPath = ""
        resultWin.open = false
    }
    Timer { id: resultClose; interval: 900; onTriggered: resultWin.open = false }

    // ======================================================================
    //  STAGE 1 — the bottom picker island
    // ======================================================================
    PanelWindow {
        id: pickerWin
        property bool open: false
        property int  selected: 2

        // A small, bottom-centred floating window — no full-screen scrim and no
        // blur. Anchoring to only the bottom edge centres the surface along it,
        // and a dedicated namespace keeps it out of the blurred-popup layer rule.
        anchors { bottom: true }
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        color: "transparent"
        implicitWidth:  island.width + 90     // side room for the drop shadow
        implicitHeight: island.height + 96    // head room for the slide-up + shadow
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell-screenshot"
        WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        visible: false

        onOpenChanged: {
            if (open) { pickClose.stop(); visible = true; pickFocus.restart() }
            else pickClose.restart()
        }
        Timer { id: pickClose; interval: 240; onTriggered: if (!pickerWin.open) pickerWin.visible = false }
        Timer { id: pickFocus; interval: 24;  onTriggered: pickKeys.forceActiveFocus() }

        function activate(i) { pickerWin.open = false; shot.capture(shot.modes[i].key) }

        FocusScope {
            id: pickKeys
            anchors.fill: parent
            focus: true
            Keys.onPressed: (ev) => {
                if (ev.key === Qt.Key_Escape) { pickerWin.open = false; ev.accepted = true }
                else if (ev.key === Qt.Key_Left)  { pickerWin.selected = (pickerWin.selected - 1 + shot.modes.length) % shot.modes.length; ev.accepted = true }
                else if (ev.key === Qt.Key_Right || ev.key === Qt.Key_Tab) { pickerWin.selected = (pickerWin.selected + 1) % shot.modes.length; ev.accepted = true }
                else if (ev.key === Qt.Key_1) { pickerWin.activate(0); ev.accepted = true }
                else if (ev.key === Qt.Key_2) { pickerWin.activate(1); ev.accepted = true }
                else if (ev.key === Qt.Key_3) { pickerWin.activate(2); ev.accepted = true }
                else if (ev.key === Qt.Key_C) { shot.toggleCursor(); ev.accepted = true }
                else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { pickerWin.activate(pickerWin.selected); ev.accepted = true }
            }
        }

        // the island itself — slides up from the bottom edge
        Item {
            id: islandWrap
            width: island.width
            height: island.height
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 44
            opacity: pickerWin.visible && pickerWin.open ? 1 : 0
            transform: Translate {
                y: (pickerWin.visible && pickerWin.open) ? 0 : 44
                Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            }
            Behavior on opacity { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }

            RectangularShadow {
                anchors.fill: island; radius: island.radius
                blur: 34; spread: 0; offset.y: 12; color: Qt.rgba(0, 0, 0, 0.5)
            }

            Rectangle {
                id: island
                width: content.implicitWidth + 28
                height: content.implicitHeight + 24
                radius: 24
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.panel.popupBg }
                    GradientStop { position: 1.0; color: Theme.panel.popupBg2 }
                }
                border.width: 1; border.color: Theme.panel.popupBorder
                MouseArea { anchors.fill: parent }   // swallow clicks (don't dismiss)

                Column {
                    id: content
                    anchors.centerIn: parent
                    spacing: 12

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 8
                        Text {
                            text: "\u{f0100}"   // camera
                            font.family: Theme.iconFont; font.pixelSize: 15
                            color: Theme.inkP(0.6)
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: "Take a screenshot"
                            font.family: Theme.font; font.pixelSize: 13; font.bold: true
                            color: Theme.inkP(0.72)
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    Row {
                        spacing: 10
                        Repeater {
                            model: shot.modes
                            Item {
                                id: cell
                                required property var modelData
                                required property int index
                                width: 132; height: 108
                                readonly property bool active: pickerWin.selected === index
                                readonly property color col: modelData.color

                                Rectangle {
                                    id: cellBg
                                    anchors.fill: parent
                                    radius: 16
                                    color: cell.active ? Qt.rgba(cell.col.r, cell.col.g, cell.col.b, 0.16)
                                                       : Theme.inkP(0.045)
                                    border.width: cell.active ? 1.5 : 1
                                    border.color: cell.active ? cell.col : Theme.inkP(0.08)
                                    scale: cell.active ? 1.0 : 0.97
                                    Behavior on color { ColorAnimation { duration: 130 } }
                                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }

                                    Column {
                                        anchors.centerIn: parent
                                        spacing: 9
                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: cell.modelData.icon
                                            font.family: Theme.iconFont; font.pixelSize: 34
                                            color: cell.active ? cell.col : Theme.inkP(0.82)
                                            Behavior on color { ColorAnimation { duration: 130 } }
                                        }
                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: cell.modelData.name
                                            font.family: Theme.font; font.pixelSize: 13; font.bold: true
                                            color: cell.active ? Theme.panel.text : Theme.inkP(0.82)
                                        }
                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: cell.modelData.sub
                                            font.family: Theme.font; font.pixelSize: 10
                                            color: Theme.inkP(0.4)
                                        }
                                    }

                                    // number badge
                                    Text {
                                        anchors.top: parent.top; anchors.left: parent.left
                                        anchors.topMargin: 7; anchors.leftMargin: 9
                                        text: (cell.index + 1).toString()
                                        font.family: Theme.font; font.pixelSize: 10; font.bold: true
                                        color: Theme.inkP(0.3)
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onPositionChanged: pickerWin.selected = cell.index
                                    onClicked: pickerWin.activate(cell.index)
                                }
                            }
                        }
                    }

                    // capture-cursor toggle (persisted; 'c' toggles it too)
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: cursorRow.implicitWidth + 26
                        height: 32
                        radius: 16
                        color: cursorMa.containsMouse ? Theme.inkP(0.08) : Theme.inkP(0.045)
                        border.width: 1
                        border.color: Settings.shotCaptureCursor
                            ? Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.5)
                            : Theme.inkP(0.08)
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Behavior on border.color { ColorAnimation { duration: 120 } }

                        Row {
                            id: cursorRow
                            anchors.centerIn: parent
                            spacing: 8
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "\u{f037d}"   // mouse
                                font.family: Theme.iconFont; font.pixelSize: 14
                                color: Settings.shotCaptureCursor ? Theme.panel.accent : Theme.inkP(0.5)
                                Behavior on color { ColorAnimation { duration: 120 } }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Capture cursor"
                                font.family: Theme.font; font.pixelSize: 12
                                color: Theme.inkP(0.72)
                            }
                            // switch
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 30; height: 17; radius: 8.5
                                color: Settings.shotCaptureCursor ? Theme.panel.accent : Theme.inkP(0.15)
                                Behavior on color { ColorAnimation { duration: 130 } }
                                Rectangle {
                                    width: 13; height: 13; radius: 6.5; color: Theme.panel.text
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: Settings.shotCaptureCursor ? parent.width - width - 2 : 2
                                    Behavior on x { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                                }
                            }
                        }

                        MouseArea {
                            id: cursorMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: shot.toggleCursor()
                        }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "← → select   ·   ↵ capture   ·   c cursor   ·   esc cancel"
                        font.family: Theme.font; font.pixelSize: 11
                        color: Theme.inkP(0.35)
                    }
                }
            }
        }
    }

    // ======================================================================
    //  STAGE 2 — the centered floating result card
    // ======================================================================
    PanelWindow {
        id: resultWin
        property bool open: false
        property string state: "idle"   // idle | copied | saved

        anchors { top: true; left: true; right: true; bottom: true }
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell-bar-popup"
        WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        visible: false

        onOpenChanged: {
            if (open) { resClose.stop(); visible = true; resFocus.restart() }
            else { resClose.restart(); resultClose.stop() }
        }
        Timer { id: resClose;  interval: 220; onTriggered: if (!resultWin.open) resultWin.visible = false }
        Timer { id: resFocus;  interval: 24;  onTriggered: resKeys.forceActiveFocus() }

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.5)
            opacity: resultWin.visible && resultWin.open ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
            MouseArea { anchors.fill: parent; onClicked: resultWin.open = false }
        }

        FocusScope {
            id: resKeys
            anchors.fill: parent
            focus: true
            Keys.onPressed: (ev) => {
                if (ev.key === Qt.Key_Escape) { resultWin.open = false; ev.accepted = true }
                else if (ev.key === Qt.Key_C) { shot.doCopy(); ev.accepted = true }
                else if (ev.key === Qt.Key_S || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { shot.doSave(); ev.accepted = true }
                else if (ev.key === Qt.Key_D || ev.key === Qt.Key_Delete) { shot.doDelete(); ev.accepted = true }
            }
        }

        Item {
            anchors.fill: parent
            opacity: resultWin.visible && resultWin.open ? 1 : 0
            scale: resultWin.visible && resultWin.open ? 1 : 0.97
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 210; easing.type: Easing.OutBack; easing.overshoot: 1.02 } }

            RectangularShadow {
                anchors.fill: card; radius: card.radius
                blur: 60; spread: 2; offset.y: 22; color: Qt.rgba(0, 0, 0, 0.6)
            }

            Rectangle {
                id: card
                anchors.centerIn: parent
                width: 900
                height: cardCol.implicitHeight + 40
                radius: 24
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.panel.popupBg }
                    GradientStop { position: 1.0; color: Theme.panel.popupBg2 }
                }
                border.width: 1; border.color: Theme.panel.popupBorder
                MouseArea { anchors.fill: parent }

                Column {
                    id: cardCol
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 18
                    spacing: 14

                    // header
                    Item {
                        width: parent.width; height: 24
                        Row {
                            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                            spacing: 8
                            Text {
                                text: "\u{f0100}"; font.family: Theme.iconFont; font.pixelSize: 17
                                color: Theme.panel.accent; anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: resultWin.state === "saved" ? "Saved to ~/Pictures/Screenshots"
                                    : resultWin.state === "copied" ? "Copied to clipboard"
                                    : "Screenshot ready"
                                font.family: Theme.font; font.pixelSize: 15; font.bold: true
                                color: Theme.panel.text
                            }
                        }
                        // close (keeps the temp file)
                        Rectangle {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            width: 26; height: 26; radius: 13
                            color: closeMa.containsMouse ? Theme.inkP(0.12) : Theme.inkP(0.05)
                            Text {
                                anchors.centerIn: parent; text: "\u{f0156}"
                                font.family: Theme.iconFont; font.pixelSize: 14; color: Theme.panel.text
                            }
                            MouseArea { id: closeMa; anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor; onClicked: resultWin.open = false }
                        }
                    }

                    // the shot preview
                    Rectangle {
                        width: parent.width; height: 520
                        radius: 14; color: Qt.rgba(0, 0, 0, 0.28)
                        border.width: 1; border.color: Theme.inkP(0.07)
                        clip: true
                        Image {
                            anchors.fill: parent; anchors.margins: 6
                            source: shot.outPath.length ? "file://" + shot.outPath : ""
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true; cache: false
                            smooth: true
                        }
                    }

                    // actions
                    Row {
                        width: parent.width
                        spacing: 10

                        // Copy
                        ScreenshotAction {
                            width: (parent.width - 20) / 3
                            glyph: "\u{f018f}"; label: "Copy"; sub: "C"
                            tint: Theme.panel.accent
                            onTrigger: shot.doCopy()
                        }
                        // Save
                        ScreenshotAction {
                            width: (parent.width - 20) / 3
                            glyph: "\u{f0193}"; label: "Save"; sub: "S / ↵"
                            tint: Theme.panel.clockFg
                            onTrigger: shot.doSave()
                        }
                        // Delete
                        ScreenshotAction {
                            width: (parent.width - 20) / 3
                            glyph: "\u{f0a7a}"; label: "Delete"; sub: "D"
                            tint: Theme.panel.wsActive
                            onTrigger: shot.doDelete()
                        }
                    }
                }
            }
        }
    }
}
