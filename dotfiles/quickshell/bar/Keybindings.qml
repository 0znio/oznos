//
// Keybindings — a searchable Hyprland keybinding cheat-sheet, replacing the rofi
// help menu. A full-screen layer-shell overlay with a centred glass card: a
// search field up top, then the binds grouped by the comment sections of
// keybindings.conf, each row showing real "keycap" chips and a description.
//
// The conf is parsed by parse-keybinds.py (same directory) into JSON.
//
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "."

PanelWindow {
    id: w

    property bool open: false
    readonly property color accent: Theme.netFg

    property var allBinds: []
    property string query: ""
    property var groups: []

    readonly property string scriptPath: Qt.resolvedUrl("parse-keybinds.py").toString().replace("file://", "")

    function rebuild() {
        var q = query.trim().toLowerCase()
        var order = []
        var map = ({})
        for (var i = 0; i < allBinds.length; i++) {
            var b = allBinds[i]
            if (!b.action && !b.key) continue
            if (q.length) {
                var hay = (b.cat + " " + b.mods + " " + b.key + " " + b.action).toLowerCase()
                if (hay.indexOf(q) < 0) continue
            }
            if (map[b.cat] === undefined) {
                map[b.cat] = { name: b.cat, items: [] }
                order.push(map[b.cat])
            }
            map[b.cat].items.push(b)
        }
        groups = order
    }
    onQueryChanged: rebuild()
    onAllBindsChanged: rebuild()

    // ---- key label helpers ----
    function keyLabel(t) {
        var m = {
            "SUPER": "Super", "Super": "Super", "Super_L": "Super",
            "SHIFT": "Shift", "Shift": "Shift",
            "CTRL": "Ctrl", "Ctrl": "Ctrl", "CONTROL": "Ctrl", "Control": "Ctrl",
            "ALT": "Alt", "Alt": "Alt",
            "Return": "Enter", "return": "Enter", "KP_Enter": "Enter",
            "space": "Space", "Space": "Space",
            "Escape": "Esc", "Tab": "Tab", "tab": "Tab",
            "Backspace": "⌫", "Delete": "Del",
            "left": "←", "right": "→", "up": "↑", "down": "↓",
            "Left": "←", "Right": "→", "Up": "↑", "Down": "↓",
            "Print": "Print", "grave": "`", "comma": ",", "period": "."
        }
        if (m[t] !== undefined) return m[t]
        if (t.indexOf("mouse:") === 0) return "Mouse " + t.split(":")[1]
        if (t === "mouse_down") return "Scroll ↓"
        if (t === "mouse_up") return "Scroll ↑"
        return t.length === 1 ? t.toUpperCase() : t
    }
    function tokensFor(b) {
        var out = []
        var mods = (b.mods || "").trim()
        if (mods.length) {
            var parts = mods.split(/[+\s]+/)
            for (var i = 0; i < parts.length; i++) if (parts[i]) out.push(parts[i])
        }
        if (b.key && b.key.length) out.push(b.key)
        return out
    }
    function typeBadge(t) {
        if (t === "bindm") return "Mouse"
        if (t === "bindr") return "Release"
        if (t === "binde" || t === "bindel") return "Repeat"
        if (t === "bindl") return "Locked"
        return ""
    }

    Process {
        id: parseProc
        command: ["python3", w.scriptPath]
        stdout: StdioCollector {
            onStreamFinished: {
                try { w.allBinds = JSON.parse(this.text.trim() || "[]") }
                catch (e) { w.allBinds = [] }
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
    // Own namespace with NO blur rule — this popup has no dim scrim, so the shared
    // blur layerrule would only blur the card's drop-shadow into an ugly halo.
    WlrLayershell.namespace: "quickshell-keybindings"
    WlrLayershell.keyboardFocus: w.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    visible: false

    onOpenChanged: {
        if (open) {
            closeTimer.stop()
            w.visible = true
            field.text = ""
            parseProc.running = true
            focusTimer.restart()
        } else {
            closeTimer.restart()
        }
    }
    Timer { id: closeTimer; interval: 200; onTriggered: if (!w.open) w.visible = false }
    Timer { id: focusTimer; interval: 24; onTriggered: field.forceActiveFocus() }

    MouseArea { anchors.fill: parent; onClicked: w.open = false }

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
            blur: 56
            spread: 2
            offset.y: 20
            color: Qt.rgba(0, 0, 0, 0.55)
        }

        Rectangle {
            id: card
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: Math.round(parent.height * 0.08)
            width: 840
            height: Math.min(Math.round(parent.height * 0.82), 820)
            radius: 26
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.popupBg }
                GradientStop { position: 1.0; color: Theme.popupBg2 }
            }
            border.width: 1
            border.color: Theme.popupBorder

            MouseArea { anchors.fill: parent }

            Rectangle {   // top sheen
                anchors { top: parent.top; left: parent.left; right: parent.right }
                anchors.margins: 1
                height: 96
                radius: parent.radius
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.05) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            Column {
                anchors.fill: parent
                anchors.margins: 22
                spacing: 16

                // ---------------- header / search ----------------
                Row {
                    width: parent.width
                    spacing: 14

                    Column {
                        width: parent.width - searchBox.width - parent.spacing
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Row {
                            spacing: 9
                            Text {
                                text: "\u{f030c}"   // 󰌌 keyboard
                                font.family: Theme.iconFont; font.pixelSize: 22
                                color: w.accent
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                text: "Keybindings"
                                font.family: Theme.font; font.pixelSize: 20; font.bold: true
                                color: "white"
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                        Text {
                            text: w.allBinds.length + " shortcuts · Hyprland"
                            font.family: Theme.font; font.pixelSize: 12
                            color: Qt.rgba(1, 1, 1, 0.4)
                        }
                    }

                    Rectangle {
                        id: searchBox
                        width: 300
                        height: 46
                        radius: 13
                        anchors.verticalCenter: parent.verticalCenter
                        color: Qt.rgba(1, 1, 1, 0.05)
                        border.width: 1
                        border.color: field.activeFocus ? Qt.rgba(w.accent.r, w.accent.g, w.accent.b, 0.55)
                                                         : Qt.rgba(1, 1, 1, 0.08)
                        Behavior on border.color { ColorAnimation { duration: 130 } }

                        Text {
                            id: sg
                            anchors.left: parent.left; anchors.leftMargin: 15
                            anchors.verticalCenter: parent.verticalCenter
                            text: "\u{f0349}"
                            font.family: Theme.iconFont; font.pixelSize: 18
                            color: field.activeFocus ? w.accent : Qt.rgba(1, 1, 1, 0.45)
                            Behavior on color { ColorAnimation { duration: 130 } }
                        }
                        TextField {
                            id: field
                            anchors.left: sg.right; anchors.leftMargin: 10
                            anchors.right: parent.right; anchors.rightMargin: 14
                            anchors.verticalCenter: parent.verticalCenter
                            text: w.query
                            onTextChanged: w.query = text
                            placeholderText: "Search…"
                            placeholderTextColor: Qt.rgba(1, 1, 1, 0.35)
                            color: "white"
                            font.family: Theme.font; font.pixelSize: 15
                            selectionColor: Qt.rgba(w.accent.r, w.accent.g, w.accent.b, 0.4)
                            selectByMouse: true
                            background: Item {}
                            focus: true
                            Keys.onEscapePressed: w.open = false
                        }
                    }
                }

                // ---------------- grouped list ----------------
                Flickable {
                    id: flick
                    width: parent.width
                    height: parent.height - searchBox.height - 16 - 24 - 16
                    contentHeight: listCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: SlimScrollBar { id: kbScroll }

                    Column {
                        id: listCol
                        width: flick.width - kbScroll.gutter
                        spacing: 18

                        Repeater {
                            model: w.groups
                            Column {
                                required property var modelData
                                width: listCol.width
                                spacing: 7

                                Text {
                                    text: modelData.name.toUpperCase()
                                    font.family: Theme.font; font.pixelSize: 11; font.bold: true
                                    font.letterSpacing: 1.2
                                    color: w.accent
                                    bottomPadding: 2
                                }

                                Repeater {
                                    model: modelData.items
                                    Rectangle {
                                        id: bindRow
                                        required property var modelData
                                        width: listCol.width
                                        height: 40
                                        radius: 11
                                        color: rowHover.hovered ? Qt.rgba(1, 1, 1, 0.05) : Qt.rgba(1, 1, 1, 0.022)
                                        Behavior on color { ColorAnimation { duration: 110 } }

                                        HoverHandler { id: rowHover }

                                        // keycaps
                                        Row {
                                            id: caps
                                            anchors.left: parent.left
                                            anchors.leftMargin: 12
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 5
                                            Repeater {
                                                model: w.tokensFor(bindRow.modelData)
                                                Rectangle {
                                                    required property var modelData
                                                    id: cap
                                                    readonly property string label: w.keyLabel(modelData)
                                                    height: 26
                                                    width: Math.max(28, capText.implicitWidth + 16)
                                                    radius: 7
                                                    gradient: Gradient {
                                                        GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.12) }
                                                        GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.05) }
                                                    }
                                                    border.width: 1
                                                    border.color: Qt.rgba(1, 1, 1, 0.14)
                                                    Text {
                                                        id: capText
                                                        anchors.centerIn: parent
                                                        text: cap.label
                                                        font.family: Theme.font; font.pixelSize: 13; font.bold: true
                                                        color: Qt.rgba(1, 1, 1, 0.9)
                                                    }
                                                }
                                            }
                                        }

                                        // type badge (Mouse / Repeat / Locked / Release)
                                        Rectangle {
                                            id: badge
                                            anchors.right: parent.right
                                            anchors.rightMargin: 12
                                            anchors.verticalCenter: parent.verticalCenter
                                            readonly property string txt: w.typeBadge(bindRow.modelData.type)
                                            visible: txt.length > 0
                                            width: badgeText.implicitWidth + 14
                                            height: 20
                                            radius: 6
                                            color: Qt.rgba(w.accent.r, w.accent.g, w.accent.b, 0.14)
                                            Text {
                                                id: badgeText
                                                anchors.centerIn: parent
                                                text: badge.txt
                                                font.family: Theme.font; font.pixelSize: 10; font.bold: true
                                                color: w.accent
                                            }
                                        }

                                        // action text
                                        Text {
                                            anchors.left: caps.right
                                            anchors.leftMargin: 16
                                            anchors.right: badge.visible ? badge.left : parent.right
                                            anchors.rightMargin: 12
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: bindRow.modelData.action
                                            font.family: Theme.font; font.pixelSize: 14
                                            color: Qt.rgba(1, 1, 1, 0.82)
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                            }
                        }

                        // empty state
                        Text {
                            visible: w.groups.length === 0
                            text: "No bindings match “" + w.query + "”"
                            color: Qt.rgba(1, 1, 1, 0.4)
                            font.family: Theme.font; font.pixelSize: 15
                            topPadding: 30
                        }
                    }
                }

                // ---------------- footer ----------------
                Item {
                    width: parent.width
                    height: 24
                    Text {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "type to filter   ·   esc close"
                        color: Qt.rgba(1, 1, 1, 0.4)
                        font.family: Theme.font; font.pixelSize: 12
                    }
                }
            }
        }
    }
}
