//
// AppLauncher — a centered "Spotlight" style application launcher.
//
// A full-screen layer-shell overlay. A dimmed, frosted scrim (blurred by the
// Hyprland layerrule on the quickshell-bar-popup namespace) covers the screen
// and closes the launcher on an outside click; a glass card floats near the top
// with a big search field over a grid of frosted app tiles. The selected tile
// lifts with an accent glow. Full keyboard control (type to filter, arrows to
// move, ↵ to launch, esc to close). Replaces the rofi appmenu.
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
    readonly property color accent: Theme.clockFg   // green selection highlight
    readonly property color ink: Qt.rgba(0.07, 0.07, 0.09, 1)   // dark text on the bright selected fill

    // ---- results model ----
    property string query: ""
    property var results: []
    property var hiddenIds: ({})    // ids hidden by OnlyShowIn/NotShowIn (see hidden-apps.py)
    readonly property var current: (grid.currentIndex >= 0 && grid.currentIndex < results.length)
                                   ? results[grid.currentIndex] : null

    // Quickshell ignores OnlyShowIn/NotShowIn, so scan the .desktop files once to
    // drop entries that don't belong on this desktop (e.g. XFCE-only "About Xfce").
    Process {
        id: hiddenProc
        command: ["python3", Qt.resolvedUrl("hidden-apps.py").toString().replace("file://", "")]
        stdout: StdioCollector {
            onStreamFinished: {
                var map = ({})
                var lines = this.text.split("\n")
                for (var i = 0; i < lines.length; i++) {
                    var s = lines[i].trim()
                    if (s) map[s] = true
                }
                w.hiddenIds = map
                w.refresh()
            }
        }
    }
    Component.onCompleted: hiddenProc.running = true

    function refresh() {
        var q = query.trim().toLowerCase()
        var all = DesktopEntries.applications.values
        var out = []
        for (var i = 0; i < all.length; i++) {
            var e = all[i]
            if (!e || e.noDisplay) continue
            if (e.id && w.hiddenIds[e.id]) continue
            var name = e.name || ""
            if (q.length === 0) { out.push({ e: e, rank: 0, name: name }); continue }
            var nl = name.toLowerCase()
            var gen = (e.genericName || "").toLowerCase()
            var kw = ""
            try { kw = (e.keywords || []).join(" ").toLowerCase() } catch (_) {}
            var comment = (e.comment || "").toLowerCase()
            var rank = -1
            if (nl.startsWith(q)) rank = 0
            else if (nl.indexOf(q) >= 0) rank = 1
            else if (gen.indexOf(q) >= 0 || kw.indexOf(q) >= 0 || comment.indexOf(q) >= 0) rank = 2
            if (rank >= 0) out.push({ e: e, rank: rank, name: name })
        }
        out.sort(function (a, b) {
            if (a.rank !== b.rank) return a.rank - b.rank
            return a.name.toLowerCase() < b.name.toLowerCase() ? -1 : 1
        })
        var es = []
        for (var j = 0; j < out.length; j++) es.push(out[j].e)
        results = es
        grid.currentIndex = es.length ? 0 : -1
    }
    onQueryChanged: refresh()

    function activate() {
        if (grid.currentIndex < 0 || grid.currentIndex >= results.length) return
        var e = results[grid.currentIndex]
        w.open = false
        if (e && e.execute) e.execute()
    }

    // ---- disk icon resolver (for apps installed after the bar started) ----
    // Quickshell scans DesktopEntries once at launch and Qt's icon-theme cache is
    // fixed for the process lifetime, so an app installed *after* the bar started
    // often shows up in the list with its icon missing (iconPath can't find the
    // freshly-added icon file). Same fix the taskbar uses: when the built-in lookup
    // misses, ask scripts/resolve-icon.sh to read the .desktop + icon theme fresh
    // off disk and return an absolute path, which Image loads directly. Memoised in
    // `iconOverride` (icon name -> path; "" = tried, none found) so it runs once.
    property var iconOverride: ({})
    property var _iconQueue: []
    function requestIconResolve(name) {
        if (!name) return
        if (iconOverride[name] !== undefined) return   // already resolved (or empty)
        if (_iconQueue.indexOf(name) >= 0) return       // already queued
        _iconQueue.push(name)
        _iconPump()
    }
    function _iconPump() {
        if (iconResolver.running || _iconQueue.length === 0) return
        iconResolver.iconName = _iconQueue[0]
        iconResolver._out = ""
        iconResolver.running = true
    }
    Process {
        id: iconResolver
        property string iconName: ""
        property string _out: ""
        command: ["bash", Quickshell.env("HOME") + "/.config/quickshell/bar/scripts/resolve-icon.sh", iconName]
        stdout: SplitParser { splitMarker: "\n"; onRead: function (l) { iconResolver._out = (l || "").trim() } }
        onRunningChanged: {
            if (running) return
            var m = Object.assign({}, w.iconOverride)
            m[iconName] = _out
            w.iconOverride = m
            _iconQueue = _iconQueue.filter(function (x) { return x !== iconName })
            _iconPump()
        }
    }
    function iconOverrideSource(name) {
        var p = iconOverride[name]
        return p ? "file://" + p : ""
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
            field.text = ""
            refresh()
            focusTimer.restart()
        } else {
            closeTimer.restart()
        }
    }
    Timer { id: closeTimer; interval: 200; onTriggered: if (!w.open) w.visible = false }
    Timer { id: focusTimer; interval: 24; onTriggered: field.forceActiveFocus() }

    // dimmed, frosted scrim — also the outside-click catcher
    Rectangle {
        id: scrim
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.42)
        opacity: w.visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent; onClicked: w.open = false }
    }

    // ---- the card ----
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
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: Math.round(parent.height * 0.09)
            width: 1180
            height: 820
            radius: 28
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
                height: 110
                radius: parent.radius
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.05) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            Column {
                anchors.fill: parent
                anchors.margins: 24
                spacing: 16

                // ---------------- header ----------------
                Item {
                    id: headerRow
                    width: parent.width
                    height: 34
                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 11
                        Text {
                            text: "\u{f003b}"   // 󰀻 apps / view-grid
                            font.family: Theme.iconFont; font.pixelSize: 23
                            color: w.accent
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: "Applications"
                            font.family: Theme.font; font.pixelSize: 21; font.bold: true
                            color: "white"
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                    Rectangle {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: countText.implicitWidth + 22
                        height: 26
                        radius: 13
                        color: Qt.rgba(w.accent.r, w.accent.g, w.accent.b, 0.14)
                        Text {
                            id: countText
                            anchors.centerIn: parent
                            text: w.results.length + (w.results.length === 1 ? " app" : " apps")
                            font.family: Theme.font; font.pixelSize: 12; font.bold: true
                            color: w.accent
                        }
                    }
                }

                // ---------------- search row ----------------
                Rectangle {
                    id: searchRow
                    width: parent.width
                    height: 54
                    radius: 15
                    color: Qt.rgba(1, 1, 1, 0.05)
                    border.width: 1
                    border.color: field.activeFocus ? Qt.rgba(w.accent.r, w.accent.g, w.accent.b, 0.55)
                                                     : Qt.rgba(1, 1, 1, 0.08)
                    Behavior on border.color { ColorAnimation { duration: 130 } }

                    Text {
                        id: searchGlyph
                        anchors.left: parent.left
                        anchors.leftMargin: 18
                        anchors.verticalCenter: parent.verticalCenter
                        text: "\u{f0349}"   // 󰍉 magnify
                        font.family: Theme.iconFont; font.pixelSize: 21
                        color: field.activeFocus ? w.accent : Qt.rgba(1, 1, 1, 0.45)
                        Behavior on color { ColorAnimation { duration: 130 } }
                    }

                    TextField {
                        id: field
                        anchors.left: searchGlyph.right
                        anchors.leftMargin: 12
                        anchors.right: parent.right
                        anchors.rightMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        text: w.query
                        onTextChanged: w.query = text
                        placeholderText: "Search applications…"
                        placeholderTextColor: Qt.rgba(1, 1, 1, 0.35)
                        color: "white"
                        font.family: Theme.font; font.pixelSize: 18
                        selectionColor: Qt.rgba(w.accent.r, w.accent.g, w.accent.b, 0.4)
                        selectByMouse: true
                        background: Item {}
                        focus: true

                        Keys.onPressed: (ev) => {
                            if (ev.key === Qt.Key_Escape) { w.open = false; ev.accepted = true }
                            else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { w.activate(); ev.accepted = true }
                            else if (ev.key === Qt.Key_Down) { grid.moveCurrentIndexDown(); ev.accepted = true }
                            else if (ev.key === Qt.Key_Up) { grid.moveCurrentIndexUp(); ev.accepted = true }
                            else if (ev.key === Qt.Key_Left) { grid.moveCurrentIndexLeft(); ev.accepted = true }
                            else if (ev.key === Qt.Key_Right) { grid.moveCurrentIndexRight(); ev.accepted = true }
                            else if (ev.key === Qt.Key_Tab) { grid.moveCurrentIndexRight(); ev.accepted = true }
                        }
                    }
                }

                // ---------------- results (rich rows, 3 columns) ----------------
                GridView {
                    id: grid
                    width: parent.width
                    height: parent.height - headerRow.height - searchRow.height - footerRow.height - 16 * 3
                    clip: true
                    cellWidth: Math.floor((width - alScroll.gutter) / 3)
                    cellHeight: 76
                    model: w.results
                    currentIndex: 0
                    keyNavigationWraps: true
                    boundsBehavior: Flickable.StopAtBounds
                    cacheBuffer: 800
                    ScrollBar.vertical: SlimScrollBar { id: alScroll }

                    delegate: Item {
                        id: cell
                        required property var modelData
                        required property int index
                        width: grid.cellWidth
                        height: grid.cellHeight
                        readonly property bool sel: index === grid.currentIndex
                        readonly property string iconName: modelData && modelData.icon ? modelData.icon : ""
                        readonly property string builtinSource: iconName ? Quickshell.iconPath(iconName, true) : ""
                        // Fall back to the disk resolver when the built-in lookup misses
                        // (app installed after the bar started → icon not in Qt's cache).
                        readonly property string iconSource: builtinSource ? builtinSource
                                                             : w.iconOverrideSource(iconName)
                        onIconSourceChanged: if (!iconSource && iconName) w.requestIconResolve(iconName)
                        Component.onCompleted: if (!iconSource && iconName) w.requestIconResolve(iconName)
                        readonly property string sub: modelData ? (modelData.genericName || modelData.comment || "") : ""

                        // accent glow when selected
                        RectangularShadow {
                            anchors.fill: rowBg
                            radius: rowBg.radius
                            blur: 26
                            spread: 0
                            color: cell.sel ? Qt.rgba(w.accent.r, w.accent.g, w.accent.b, 0.45) : "transparent"
                            Behavior on color { ColorAnimation { duration: 150 } }
                        }

                        Rectangle {
                            id: rowBg
                            anchors.fill: parent
                            anchors.margins: 5
                            radius: 15
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: cell.sel ? Qt.lighter(w.accent, 1.12) : Qt.rgba(1, 1, 1, 0.045) }
                                GradientStop { position: 1.0; color: cell.sel ? w.accent : Qt.rgba(1, 1, 1, 0.025) }
                            }
                            border.width: cell.sel ? 0 : 1
                            border.color: Qt.rgba(1, 1, 1, 0.07)
                            scale: cell.sel ? 1.0 : 0.985
                            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                            // icon badge
                            Rectangle {
                                id: iconBox
                                anchors.left: parent.left
                                anchors.leftMargin: 9
                                anchors.verticalCenter: parent.verticalCenter
                                width: 46; height: 46; radius: 12
                                color: cell.sel ? Qt.rgba(0, 0, 0, 0.14) : Qt.rgba(1, 1, 1, 0.05)
                                Behavior on color { ColorAnimation { duration: 140 } }
                                Image {
                                    id: appImg
                                    anchors.centerIn: parent
                                    width: 34; height: 34
                                    source: cell.iconSource
                                    sourceSize.width: 68; sourceSize.height: 68
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true; mipmap: true
                                    visible: status === Image.Ready
                                }
                                Text {
                                    anchors.centerIn: parent
                                    visible: appImg.status !== Image.Ready
                                    text: "\u{f0413}"
                                    font.family: Theme.iconFont; font.pixelSize: 26
                                    color: cell.sel ? w.ink : Qt.rgba(1, 1, 1, 0.5)
                                }
                            }

                            // name + subtitle
                            Column {
                                anchors.left: iconBox.right
                                anchors.leftMargin: 12
                                anchors.right: parent.right
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1
                                Text {
                                    width: parent.width
                                    text: cell.modelData ? cell.modelData.name : ""
                                    font.family: Theme.font; font.pixelSize: 15; font.bold: true
                                    color: cell.sel ? w.ink : "white"
                                    elide: Text.ElideRight
                                }
                                Text {
                                    width: parent.width
                                    visible: cell.sub.length > 0
                                    text: cell.sub
                                    font.family: Theme.font; font.pixelSize: 12
                                    color: cell.sel ? Qt.rgba(w.ink.r, w.ink.g, w.ink.b, 0.7) : Qt.rgba(1, 1, 1, 0.42)
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPositionChanged: grid.currentIndex = cell.index
                                onClicked: { grid.currentIndex = cell.index; w.activate() }
                            }
                        }
                    }

                    // empty state
                    Text {
                        anchors.centerIn: parent
                        visible: w.results.length === 0
                        text: "No applications match “" + w.query + "”"
                        color: Qt.rgba(1, 1, 1, 0.4)
                        font.family: Theme.font; font.pixelSize: 15
                    }
                }

                // ---------------- footer ----------------
                Item {
                    id: footerRow
                    width: parent.width
                    height: 30

                    Row {   // selected app context
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        visible: w.current !== null
                        Text {
                            text: w.current ? w.current.name : ""
                            font.family: Theme.font; font.pixelSize: 13; font.bold: true
                            color: Qt.rgba(1, 1, 1, 0.85)
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            visible: w.current && w.current.genericName
                            text: w.current && w.current.genericName ? "· " + w.current.genericName : ""
                            font.family: Theme.font; font.pixelSize: 12
                            color: Qt.rgba(1, 1, 1, 0.42)
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                        }
                    }

                    Text {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "↑↓←→ navigate   ·   ↵ open   ·   esc close"
                        color: Qt.rgba(1, 1, 1, 0.4)
                        font.family: Theme.font; font.pixelSize: 12
                    }
                }
            }
        }
    }
}
