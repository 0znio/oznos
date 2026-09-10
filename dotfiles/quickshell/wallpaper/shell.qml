//
// Quickshell wallpaper carousel
// ------------------------------
// A coverflow-style wallpaper picker that occupies the lower half of the
// screen. Triggered over IPC (see SUPER+SHIFT+W in keybindings.conf):
//
//     qs -c wallpaper ipc call picker toggle
//
// It reads wallpapers from ~/Pictures/wallpapers and applies the chosen one
// through the existing ~/.config/hypr/scripts/set-wallpaper.sh (which drives
// `awww` with a fade transition, just like the old rofi flow).
//
// This is a single, heavily-commented file on purpose so it is easy to tweak.
// The handful of "tunables" near the top of the Root object are the things
// you'll most likely want to change.
//

import QtQuick
import QtQuick.Effects
import Qt5Compat.GraphicalEffects
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root

    // ---- Tunables -------------------------------------------------------
    readonly property string home: Quickshell.env("HOME") || ""
    // The folder to scan comes from the bar's settings.json (Settings.wallpaperDir).
    // This is a separate quickshell process, so we read that file directly rather
    // than importing the bar's Settings singleton. Blank → ~/Pictures/wallpapers.
    readonly property string wallpaperDir: {
        var d = (wpCfg.wallpaperDir || "").trim()
        if (!d.length) return home + "/Pictures/wallpapers"
        if (d === "~") return home
        if (d.indexOf("~/") === 0) return home + d.substring(1)
        return d
    }
    readonly property string setScript: home + "/.config/hypr/scripts/set-wallpaper.sh"
    readonly property string currentFile: home + "/.cache/current_wallpaper"

    // Live view of the bar's settings file so picking a new folder in Settings
    // takes effect here without restarting the picker.
    FileView {
        id: wpCfgView
        path: root.home + "/.config/quickshell/bar/settings.json"
        watchChanges: true
        JsonAdapter { id: wpCfg; property string wallpaperDir: "" }
    }

    readonly property color accent:     "#4db8ff"   // matches your rofi accent
    readonly property color panelColor: "#0d0d0f"   // base of the translucent panel
    readonly property real  panelFrac:  0.5         // fraction of the screen height
    readonly property string uiFont:    "JetBrainsMono Nerd Font"

    // ---- State ----------------------------------------------------------
    property bool open: false           // logical "is the picker requested open"
    property real reveal: 0             // 0 = hidden, 1 = fully shown (animated)
    property string search: ""          // type-to-search query
    property string currentPath: ""     // path of the currently-applied wallpaper

    Behavior on reveal {
        NumberAnimation { duration: 360; easing.type: Easing.OutCubic }
    }
    onOpenChanged: {
        reveal = open ? 1 : 0
        if (open) {
            search = ""
            readCurrent.running = true   // figure out which wallpaper is active
        }
    }

    function toggle() { open = !open }
    function showPicker() { open = true }
    function hidePicker() { open = false }

    function applyWallpaper(path) {
        if (!path || path.length === 0) return
        applyProc.command = [setScript, path]
        applyProc.running = true
        currentPath = path
        open = false
    }

    // Move the carousel selection, clamped to the model bounds.
    function step(delta) {
        if (picker.count <= 0) return
        var i = picker.listView.currentIndex + delta
        if (i < 0) i = 0
        if (i > picker.count - 1) i = picker.count - 1
        picker.listView.currentIndex = i
    }

    // ---- IPC: the entry point the keybinding calls ----------------------
    IpcHandler {
        target: "picker"
        function toggle(): void { root.toggle() }
        function show(): void { root.showPicker() }
        function hide(): void { root.hidePicker() }
    }

    // ---- Read the currently-applied wallpaper so we can preselect it ----
    Process {
        id: readCurrent
        command: ["cat", root.currentFile]
        stdout: StdioCollector {
            onStreamFinished: {
                root.currentPath = this.text.trim()
                picker.preselectCurrent()
            }
        }
    }

    // ---- Apply a wallpaper via the existing shell script ----------------
    Process { id: applyProc }

    // =====================================================================
    //  The window
    // =====================================================================
    PanelWindow {
        id: win

        // Span the full width, pinned to the bottom; height = half the screen.
        anchors { left: true; right: true; bottom: true }
        implicitHeight: Math.round((win.screen ? win.screen.height : 1080) * root.panelFrac)

        color: "transparent"
        exclusiveZone: 0
        // Render above everything, including fullscreen windows.
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "wallpaper-picker"
        // Grab the keyboard *exclusively* while open, so input keeps working even
        // when the mouse moves off the panel. Released (None) when closed, so your
        // normal windows keep the keyboard otherwise. (Per-window: no effect on any
        // other Quickshell widget.)
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive
                                               : WlrKeyboardFocus.None
        visible: root.open || root.reveal > 0.01

        onVisibleChanged: if (visible) keyCatcher.forceActiveFocus()
        // Re-grab focus the moment we are asked to open.
        Connections {
            target: root
            function onOpenChanged() { if (root.open) keyCatcher.forceActiveFocus() }
        }

        // ---- Keyboard handling (one place, no focus fights with a field) -
        FocusScope {
            id: keyCatcher
            anchors.fill: parent
            focus: true

            Keys.onPressed: function (e) {
                switch (e.key) {
                case Qt.Key_Escape:
                    root.hidePicker()        // Esc always closes the picker
                    e.accepted = true
                    break
                case Qt.Key_Left:
                case Qt.Key_Up:
                    root.step(-1); e.accepted = true; break
                case Qt.Key_Right:
                case Qt.Key_Down:
                    root.step(1); e.accepted = true; break
                case Qt.Key_Home:
                    picker.listView.currentIndex = 0; e.accepted = true; break
                case Qt.Key_End:
                    picker.listView.currentIndex = Math.max(0, picker.count - 1); e.accepted = true; break
                case Qt.Key_Return:
                case Qt.Key_Enter:
                case Qt.Key_Space:
                    picker.applyCurrent(); e.accepted = true; break
                case Qt.Key_Backspace:
                    if (root.search.length > 0) root.search = root.search.slice(0, -1)
                    e.accepted = true; break
                default:
                    // Any printable character feeds the search box.
                    if (e.text && e.text.length === 1 && e.text >= " ") {
                        root.search += e.text
                        e.accepted = true
                    }
                }
            }

            // ---- The sliding panel --------------------------------------
            Item {
                id: panel
                anchors.fill: parent
                // Slide up from below + fade, driven by `reveal`.
                opacity: root.reveal
                transform: Translate { y: (1 - root.reveal) * panel.height * 0.18 }

                // Dim/translucent backdrop with a rounded top edge and a thin
                // accent line along the top.
                Rectangle {
                    anchors.fill: parent
                    radius: 26
                    // only the top corners should look rounded (bottom is offscreen)
                    // Translucent so the compositor blur behind shows through as
                    // frosted glass (Hyprland blurs the "wallpaper-picker" layer).
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.rgba(0.06, 0.06, 0.08, 0.42) }
                        GradientStop { position: 1.0; color: Qt.rgba(0.03, 0.03, 0.05, 0.58) }
                    }
                    border.width: 1
                    border.color: Qt.rgba(1, 1, 1, 0.08)
                }
                Rectangle {   // accent hairline along the very top
                    anchors { top: parent.top; left: parent.left; right: parent.right }
                    height: 2
                    radius: 2
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 0.5; color: root.accent }
                        GradientStop { position: 1.0; color: "transparent" }
                    }
                }

                // -------- Header: title + live search pill + count --------
                Item {
                    id: header
                    anchors { top: parent.top; left: parent.left; right: parent.right }
                    anchors.topMargin: 24
                    anchors.leftMargin: 36
                    anchors.rightMargin: 36
                    height: 32

                    // Left: title
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        spacing: 11
                        Text {
                            text: ""   // nerd-font image glyph
                            font.family: root.uiFont
                            font.pixelSize: 16
                            color: root.accent
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: "Wallpapers"
                            font.family: root.uiFont
                            font.pixelSize: 16
                            font.weight: Font.Medium
                            color: Qt.rgba(1, 1, 1, 0.92)
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    // Centre: search pill (only visible once you start typing)
                    Rectangle {
                        anchors.centerIn: parent
                        visible: root.search.length > 0
                        width: searchRow.implicitWidth + 30
                        height: 30
                        radius: 15
                        color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.14)
                        border.width: 1
                        border.color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.55)
                        Row {
                            id: searchRow
                            anchors.centerIn: parent
                            spacing: 8
                            Text {
                                text: ""  // magnifier
                                font.family: root.uiFont
                                font.pixelSize: 13
                                color: root.accent
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                text: root.search
                                font.family: root.uiFont
                                font.pixelSize: 14
                                color: "white"
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                    }

                    // Right: muted count
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                        text: picker.count
                        font.family: root.uiFont
                        font.pixelSize: 13
                        color: Qt.rgba(1, 1, 1, 0.4)
                    }
                }

                // -------- The carousel + footer --------
                WallpaperCarousel {
                    id: picker
                    anchors {
                        top: header.bottom
                        left: parent.left
                        right: parent.right
                        bottom: footer.top
                    }
                    anchors.topMargin: 6
                    anchors.bottomMargin: 4

                    accent: root.accent
                    uiFont: root.uiFont
                    wallpaperDir: root.wallpaperDir
                    search: root.search
                    currentPath: root.currentPath
                    onApply: function (path) { root.applyWallpaper(path) }
                }

                // -------- Footer: filename + key hints --------
                Item {
                    id: footer
                    anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
                    anchors.bottomMargin: 20
                    height: 56

                    // Filename in a rounded pill (with horizontal padding).
                    Rectangle {
                        id: nameLabel
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        height: 30
                        width: Math.min(nameText.implicitWidth + 36, footer.width - 80)
                        radius: 15
                        color: Qt.rgba(1, 1, 1, 0.07)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.09)

                        Text {
                            id: nameText
                            anchors.centerIn: parent
                            width: parent.width - 32
                            text: picker.currentName
                            elide: Text.ElideMiddle
                            horizontalAlignment: Text.AlignHCenter
                            font.family: root.uiFont
                            font.pixelSize: 14
                            font.weight: Font.Medium
                            color: "white"
                        }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: nameLabel.bottom
                        anchors.topMargin: 10
                        text: "← → browse   •   type to search   •   ↵ apply   •   esc close"
                        font.family: root.uiFont
                        font.pixelSize: 11
                        color: Qt.rgba(1, 1, 1, 0.42)
                    }
                }
            }
        }
    }
}
