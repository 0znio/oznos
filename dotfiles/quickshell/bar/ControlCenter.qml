//
// ControlCenter — a macOS-style "Control Center" that merges Wi-Fi, Bluetooth,
// Battery/power-mode, Brightness and Sound controls into a single click-toggle
// panel.
//
// It is a full-screen layer-shell window: the visible card sits top-right, just
// under the gear pill, while the rest of the surface is a transparent catcher
// that closes the panel on an outside click. Wi-Fi and Bluetooth reveal their
// detail (network / device list) as an accordion — one open at a time — so the
// panel stays compact. Sound is last so a growing list of app streams pushes
// nothing else down. The whole thing scrolls if it ever exceeds the screen.
//
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Bluetooth
import "."

PanelWindow {
    id: cc

    property Item anchorItem
    property bool open: false
    signal requestSettings()

    // accordion / input state
    property bool wifiExpanded: false
    property bool btExpanded: false
    property bool hotspotExpanded: false
    property bool hotspotReveal: false   // show the hotspot password in clear text
    property bool typing: false
    property string pwTarget: ""
    property bool pwReveal: false       // show the password field in clear text
    property bool hiddenForm: false     // the "join a hidden network" SSID form

    readonly property int cardW: (Theme.barLayout === "island") ? 720 : 392
    readonly property int maxCardH: (cc.screen ? cc.screen.height : 1080)
                                    - (Theme.topMargin + Theme.pillHeight + 2) - 24

    // ======================================================================
    //  Audio (default sink + per-app streams) — only polled while open
    // ======================================================================
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property int volPercent: (sink && sink.audio) ? Math.round(sink.audio.volume * 100) : 0
    readonly property bool volMuted: (sink && sink.audio) ? sink.audio.muted : false
    PwObjectTracker { objects: cc.sink ? [cc.sink] : [] }

    // Selectable output devices (hardware sinks, not app streams). Choosing one
    // sets Pipewire.preferredDefaultAudioSink, which WirePlumber persists to
    // default-nodes — so the pick survives reboots. On a single-sink machine this
    // list has one entry and the picker hides itself (nothing to choose).
    readonly property var outputSinks: {
        var out = []
        var ns = Pipewire.nodes ? Pipewire.nodes.values : []
        for (var i = 0; i < ns.length; i++) {
            var n = ns[i]
            if (n && n.isSink && !n.isStream) out.push(n)
        }
        return out
    }
    function outputLabel(n) {
        if (!n) return ""
        return n.description || n.nickname || n.name || "Output"
    }

    // per-application playback streams, grouped by process (one control / app)
    property var appProfiles: []          // [{ pid, ids:[...], name, icon, media }]
    function nodeById(id) {
        var ns = Pipewire.nodes.values
        for (var i = 0; i < ns.length; i++)
            if (ns[i] && ns[i].id === id) return ns[i]
        return null
    }
    readonly property var appStreamNodes: {
        var out = []
        for (var i = 0; i < appProfiles.length; i++) {
            var ids = appProfiles[i].ids
            for (var j = 0; j < ids.length; j++) {
                var n = nodeById(ids[j])
                if (n) out.push(n)
            }
        }
        return out
    }
    PwObjectTracker { objects: cc.appStreamNodes }

    Process {
        id: activeStreamsProc
        command: ["sh", "-c",
            "pw-dump 2>/dev/null | python3 -c \"" +
            "import json,sys,os\n" +
            "d=json.load(sys.stdin)\n" +
            "g={}\n" +
            "for o in d:\n" +
            " if o.get('type')!='PipeWire:Interface:Node': continue\n" +
            " p=o.get('info',{}).get('props',{})\n" +
            " if 'Stream/Output/Audio' not in p.get('media.class',''): continue\n" +
            " pid=p.get('application.process.id')\n" +
            " if pid is not None and not os.path.exists('/proc/'+str(pid)): continue\n" +
            " k=str(pid) if pid is not None else 'n'+str(o['id'])\n" +
            " e=g.get(k) or {'pid':pid,'ids':[],'name':p.get('application.name') or p.get('node.name') or 'App','icon':p.get('application.icon-name') or '','media':''}\n" +
            " e['ids'].append(o['id'])\n" +
            " mn=p.get('media.name')\n" +
            " if mn and (o.get('info',{}).get('state')=='running' or not e['media']): e['media']=mn\n" +
            " g[k]=e\n" +
            "print(json.dumps(list(g.values())))\""]
        stdout: StdioCollector {
            onStreamFinished: {
                try { cc.appProfiles = JSON.parse(this.text.trim() || "[]") }
                catch (e) { cc.appProfiles = [] }
            }
        }
    }
    Timer {
        id: pollTimer
        interval: 1500; running: cc.open; repeat: true; triggeredOnStart: true
        onTriggered: activeStreamsProc.running = true
    }

    // ======================================================================
    //  Brightness
    // ======================================================================
    function brightIcon() {
        if (Backlight.percent < 34) return "\u{f00de}"
        if (Backlight.percent < 67) return "\u{f00df}"
        return "\u{f00e0}"
    }

    // ======================================================================
    //  Battery
    // ======================================================================
    readonly property var batt: UPower.displayDevice
    readonly property bool hasBatt: batt && batt.isLaptopBattery
    readonly property int battPercent: batt ? Math.round(batt.percentage * 100) : 0
    // Battery is the one control whose colour is information rather than
    // decoration — so it keeps a hue of its own, but has to earn it by tracking
    // the level. It used to be a fixed green at 8% and at 98% alike, which is a
    // colour that tells you nothing.
    function battColor() {
        if (!batt) return Theme.inkP(0.5)
        if (batt.state === UPowerDeviceState.Charging) return Theme.panel.green
        if (battPercent <= 10) return Theme.panel.red
        if (battPercent <= 25) return Theme.panel.yellow
        return Theme.panel.green
    }
    function battIcon() {
        if (!batt) return "\u{f0079}"
        if (batt.state === UPowerDeviceState.Charging) return "\u{f0083}"
        var lvl = Math.round((battPercent / 100) * 9)
        var icons = ["\u{f007a}","\u{f007b}","\u{f007c}","\u{f007d}","\u{f007e}",
                     "\u{f007f}","\u{f0080}","\u{f0081}","\u{f0082}","\u{f0079}"]
        return icons[Math.max(0, Math.min(9, lvl))]
    }
    function fmtTime(secs) {
        if (!secs || secs <= 0) return ""
        var h = Math.floor(secs / 3600)
        var m = Math.round((secs % 3600) / 60)
        return h > 0 ? (h + "h " + m + "m") : (m + "m")
    }
    function battStatus() {
        if (!batt) return ""
        var s = batt.state
        if (s === UPowerDeviceState.Charging) {
            var tf = fmtTime(batt.timeToFull)
            return "Charging" + (tf ? "  ·  " + tf + " to full" : "")
        }
        if (s === UPowerDeviceState.FullyCharged) return "Fully charged"
        if (s === UPowerDeviceState.PendingCharge) return "Plugged in"
        if (s === UPowerDeviceState.Discharging) {
            var te = fmtTime(batt.timeToEmpty)
            return "On battery" + (te ? "  ·  " + te + " left" : "")
        }
        return "On AC power"
    }

    // ======================================================================
    //  Bluetooth
    // ======================================================================
    readonly property var btAdapter: Bluetooth.defaultAdapter
    readonly property bool btOn: btAdapter ? btAdapter.enabled : false
    readonly property var btConnected: {
        if (!Bluetooth.devices) return null
        var ds = Bluetooth.devices.values
        for (var i = 0; i < ds.length; i++)
            if (ds[i] && ds[i].connected) return ds[i]
        return null
    }
    readonly property var btDevList: {
        if (!Bluetooth.devices) return []
        var ds = Bluetooth.devices.values.slice()
        ds.sort(function (a, b) {
            var ra = a.connected ? 0 : a.paired ? 1 : 2
            var rb = b.connected ? 0 : b.paired ? 1 : 2
            if (ra !== rb) return ra - rb
            return (a.deviceName || a.name || "").localeCompare(b.deviceName || b.name || "")
        })
        return ds
    }
    function btStatusText() {
        if (!btOn) return "Off"
        if (btConnected) return btConnected.deviceName || btConnected.name || "Connected"
        if (btAdapter && btAdapter.discovering) return "Scanning…"
        return "On"
    }

    // ======================================================================
    //  Network helpers (Net singleton)
    // ======================================================================
    function sigIcon(s) {
        if (s >= 75) return "\u{f0928}"
        if (s >= 50) return "\u{f0925}"
        if (s >= 25) return "\u{f0922}"
        return "\u{f091f}"
    }
    function wifiStatusText() {
        if (Net.ethernet && !Net.connected) return "Wired"
        if (!Net.wifiEnabled) return "Off"
        return Net.connected ? Net.ssid : "Not connected"
    }
    function pickNet(net) {
        Net.lastError = ""
        if (net.active) return
        if (Net.isKnown(net.ssid)) { Net.connectKnown(net.ssid); return }
        if (net.secure) {
            cc.pwTarget = net.ssid
            cc.typing = true
            pwField.text = ""
            Qt.callLater(function () { pwField.forceActiveFocus() })
        } else {
            Net.connectNew(net.ssid, "")
        }
    }
    function submitPassword() {
        if (pwField.text.length === 0) return
        Net.connectNew(cc.pwTarget, pwField.text)
        cc.typing = false; cc.pwTarget = ""; pwField.text = ""; cc.pwReveal = false
    }
    function cancelPassword() { cc.typing = false; cc.pwTarget = ""; pwField.text = ""; cc.pwReveal = false }

    // ---- hidden network (manual SSID) ----
    function openHidden() {
        Net.lastError = ""
        cancelPassword()
        cc.hiddenForm = true
        hiddenSsid.text = ""; hiddenPw.text = ""
        Qt.callLater(function () { hiddenSsid.forceActiveFocus() })
    }
    function submitHidden() {
        if (hiddenSsid.text.length === 0) return
        Net.connectHidden(hiddenSsid.text, hiddenPw.text)
        cc.hiddenForm = false; hiddenSsid.text = ""; hiddenPw.text = ""; cc.pwReveal = false
    }
    function cancelHidden() {
        cc.hiddenForm = false; hiddenSsid.text = ""; hiddenPw.text = ""; cc.pwReveal = false
    }

    // ---- hotspot ----
    // Commit the edited name/password to Settings, then start (or, if it's already
    // broadcasting, restart) the access point with those values.
    function hotspotApply() {
        Settings.hotspotSsid = hsSsidField.text.trim()
        Settings.hotspotPassword = hsPwField.text
        Settings.save()
        Hotspot.enable()
    }

    function launch(c) { runner.command = ["sh", "-c", c]; runner.running = true }
    Process { id: runner }

    // ======================================================================
    //  Window
    // ======================================================================
    anchors { top: true; left: true; right: true; bottom: true }
    exclusionMode: ExclusionMode.Ignore
    exclusiveZone: 0
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-control-center"
    // Only grab the keyboard while actually typing a Wi-Fi password. Otherwise
    // leave keyboard input to the compositor so the SUPER global shortcut (and
    // other Hyprland binds) keep working while the panel is open.
    WlrLayershell.keyboardFocus: (cc.typing || cc.hiddenForm
                                  || hsSsidField.activeFocus || hsPwField.activeFocus)
                                 ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    visible: false

    onOpenChanged: {
        if (open) {
            closeTimer.stop(); cc.visible = true
            Net.rescan()
            Hotspot.refresh()
            if (btAdapter && btOn) btAdapter.discovering = true
        } else {
            closeTimer.restart()
            wifiExpanded = false; btExpanded = false
            hotspotExpanded = false; hotspotReveal = false
            cancelPassword(); cancelHidden()
            if (btAdapter) btAdapter.discovering = false
        }
    }
    Timer { id: closeTimer; interval: 220; onTriggered: if (!cc.open) cc.visible = false }

    // The card docks differently per bar layout:
    //   • spread        → top-right, flush near the right edge
    //   • island        → top-centre, drops in from above (and uses the wide layout)
    //   • sidebar-left  → bottom-left, tucked next to the left bar, rises from below
    //   • sidebar-right → bottom-right, tucked next to the right bar, rises from below
    readonly property int cardRightMargin: 12
    readonly property string mode: Theme.barLayout
    readonly property bool island:   mode === "island"
    readonly property bool sideLeft: mode === "sidebar-left"
    readonly property bool sideRight: mode === "sidebar-right"
    readonly property bool sidebar:  sideLeft || sideRight
    readonly property bool spread:   !island && !sidebar
    // horizontal bar docked at the bottom edge → the card docks bottom and rises up
    readonly property bool atBottom: Theme.atBottom
    // wide (landscape) island layout: sections split into two columns
    readonly property bool wide: island

    // outside-click catcher
    MouseArea {
        anchors.fill: parent
        onClicked: cc.open = false
    }

    // ---- the card ----
    Item {
        id: groupItem
        anchors.fill: parent
        transformOrigin: cc.island ? (cc.atBottom ? Item.Bottom : Item.Top)
                         : cc.sideLeft ? Item.BottomLeft
                         : cc.sideRight ? Item.BottomRight
                         : cc.atBottom ? Item.BottomRight : Item.TopRight
        // drive the animation off `visible` (set inside onOpenChanged) so the
        // card is already mapped when it fades/scales in — binding on `open`
        // animates while the surface is still unmapped and gets stuck at 0.
        opacity: cc.visible ? 1 : 0
        scale: cc.visible ? 1 : 0.92
        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 210; easing.type: Easing.OutBack; easing.overshoot: 1.03 } }
        // island drops from the top; the sidebar docks rise from the bottom
        transform: Translate {
            y: !cc.visible ? (cc.sidebar || cc.atBottom ? 22 : cc.island ? -22 : 0) : 0
            Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        }

        RectangularShadow {
            anchors.fill: bg
            radius: bg.radius
            blur: 44
            spread: 1
            offset.y: 14
            color: Qt.rgba(0, 0, 0, 0.5)
        }

        Rectangle {
            id: bg
            width: cc.cardW
            height: Math.min(col.implicitHeight + 32, cc.maxCardH)
            // Explicit x/y per dock. (Conditional anchors with `undefined` don't clear
            // reliably here, which left the card anchored both sides and full-width.)
            x: cc.island   ? (parent.width - width) / 2
               : cc.sideLeft ? (Theme.barWidth + 8)
               : (parent.width - width - (cc.sideRight ? (Theme.barWidth + 8) : cc.cardRightMargin))
            y: cc.sidebar  ? (parent.height - height - (Theme.topMargin + 6))
               : cc.atBottom ? (parent.height - height - (Theme.barHeight + 6))
               : (Theme.topMargin + Theme.pillHeight + 2)
            radius: 24
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.panel.popupBg }
                GradientStop { position: 1.0; color: Theme.panel.popupBg2 }
            }
            border.width: 1
            border.color: Theme.panel.popupBorder

            // swallow clicks on the card so they don't reach the catcher
            MouseArea { anchors.fill: parent }
            focus: true
            Keys.onEscapePressed: cc.typing ? cc.cancelPassword() : (cc.open = false)

            Rectangle {   // top sheen
                anchors { top: parent.top; left: parent.left; right: parent.right }
                anchors.margins: 1
                height: 70
                radius: parent.radius
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.inkP(0.05) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            Flickable {
                id: flick
                anchors.fill: parent
                anchors.margins: 16
                contentHeight: col.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: SlimScrollBar { id: ccScroll }

                Column {
                    id: col
                    width: flick.width - ccScroll.gutter
                    spacing: 12

                    // ============================ HEADER ============================
                    Text {
                        text: "Control Center"
                        font.family: Theme.font; font.pixelSize: 13; font.bold: true
                        font.letterSpacing: 0.3
                        color: Theme.inkP(0.92)
                    }

                    // Two sub-columns. Narrow modes: Grid is 1 column, so leftCol stacks
                    // above rightCol (a single column). Wide island: Grid is 2 columns,
                    // so they sit side by side — a landscape Control Center.
                    Grid {
                        id: sectionGrid
                        width: parent.width
                        columns: cc.wide ? 2 : 1
                        rowSpacing: 12
                        columnSpacing: 14

                    Column {
                        id: leftCol
                        width: cc.wide ? (sectionGrid.width - sectionGrid.columnSpacing) / 2 : sectionGrid.width
                        spacing: 12

                    // ===================== CONNECTIVITY TILES =====================
                    Row {
                        width: parent.width
                        spacing: 12
                        readonly property real tileW: (width - 12) / 2

                        // ---- Wi-Fi tile ----
                        Rectangle {
                            id: wifiTile
                            width: parent.tileW
                            height: 62
                            radius: 17
                            readonly property bool on: Net.wifiEnabled || Net.ethernet
                            color: on ? Qt.rgba(Theme.panel.wifiFg.r, Theme.panel.wifiFg.g, Theme.panel.wifiFg.b, 0.17)
                                   : wifiTileHover.hovered ? Theme.inkP(0.08) : Theme.inkP(0.05)
                            border.width: 1
                            border.color: on ? Qt.rgba(Theme.panel.wifiFg.r, Theme.panel.wifiFg.g, Theme.panel.wifiFg.b, 0.40)
                                          : Theme.inkP(0.07)
                            Behavior on color { ColorAnimation { duration: 130 } }
                            HoverHandler { id: wifiTileHover }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { cc.wifiExpanded = !cc.wifiExpanded; cc.btExpanded = false; cc.hotspotExpanded = false }
                            }

                            Row {
                                anchors.left: parent.left; anchors.leftMargin: 12
                                anchors.right: parent.right; anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 10
                                Rectangle {
                                    width: 38; height: 38; radius: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: wifiTile.on ? Qt.rgba(Theme.panel.wifiFg.r, Theme.panel.wifiFg.g, Theme.panel.wifiFg.b, 0.30)
                                                       : Theme.inkP(0.10)
                                    Behavior on color { ColorAnimation { duration: 130 } }
                                    Text {
                                        anchors.centerIn: parent
                                        text: Net.ethernet ? "\u{f0200}"
                                              : !Net.wifiEnabled ? "\u{f092d}"
                                              : Net.connected ? "\u{f0928}" : "\u{f092f}"
                                        font.family: Theme.iconFont; font.pixelSize: 18
                                        color: wifiTile.on ? Theme.panel.wifiFg : Theme.inkP(0.6)
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: Net.setWifi(!Net.wifiEnabled)
                                    }
                                }
                                Column {
                                    width: parent.width - 38 - 10 - 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 1
                                    Text {
                                        text: "Wi-Fi"
                                        font.family: Theme.font; font.pixelSize: 13; font.bold: true
                                        color: Theme.panel.text
                                    }
                                    Text {
                                        width: parent.width
                                        text: cc.wifiStatusText()
                                        font.family: Theme.font; font.pixelSize: 10
                                        color: Theme.inkP(0.5)
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                            Text {
                                anchors.right: parent.right; anchors.rightMargin: 9
                                anchors.bottom: parent.bottom; anchors.bottomMargin: 6
                                text: "\u{f0140}"
                                font.family: Theme.iconFont; font.pixelSize: 11
                                color: Theme.inkP(0.35)
                                rotation: cc.wifiExpanded ? 180 : 0
                                Behavior on rotation { NumberAnimation { duration: 150 } }
                            }
                        }

                        // ---- Bluetooth tile ----
                        Rectangle {
                            id: btTile
                            width: parent.tileW
                            height: 62
                            radius: 17
                            color: cc.btOn ? Qt.rgba(Theme.panel.btFg.r, Theme.panel.btFg.g, Theme.panel.btFg.b, 0.17)
                                   : btTileHover.hovered ? Theme.inkP(0.08) : Theme.inkP(0.05)
                            border.width: 1
                            border.color: cc.btOn ? Qt.rgba(Theme.panel.btFg.r, Theme.panel.btFg.g, Theme.panel.btFg.b, 0.40)
                                          : Theme.inkP(0.07)
                            Behavior on color { ColorAnimation { duration: 130 } }
                            HoverHandler { id: btTileHover }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { cc.btExpanded = !cc.btExpanded; cc.wifiExpanded = false; cc.hotspotExpanded = false }
                            }

                            Row {
                                anchors.left: parent.left; anchors.leftMargin: 12
                                anchors.right: parent.right; anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 10
                                Rectangle {
                                    width: 38; height: 38; radius: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: cc.btOn ? Qt.rgba(Theme.panel.btFg.r, Theme.panel.btFg.g, Theme.panel.btFg.b, 0.30)
                                                   : Theme.inkP(0.10)
                                    Behavior on color { ColorAnimation { duration: 130 } }
                                    Text {
                                        anchors.centerIn: parent
                                        text: !cc.btOn ? "\u{f00b2}" : cc.btConnected ? "\u{f00b1}" : "\u{f00af}"
                                        font.family: Theme.iconFont; font.pixelSize: 18
                                        color: cc.btOn ? Theme.panel.btFg : Theme.inkP(0.6)
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: if (cc.btAdapter) cc.btAdapter.enabled = !cc.btAdapter.enabled
                                    }
                                }
                                Column {
                                    width: parent.width - 38 - 10 - 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 1
                                    Text {
                                        text: "Bluetooth"
                                        font.family: Theme.font; font.pixelSize: 13; font.bold: true
                                        color: Theme.panel.text
                                    }
                                    Text {
                                        width: parent.width
                                        text: cc.btStatusText()
                                        font.family: Theme.font; font.pixelSize: 10
                                        color: Theme.inkP(0.5)
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                            Text {
                                anchors.right: parent.right; anchors.rightMargin: 9
                                anchors.bottom: parent.bottom; anchors.bottomMargin: 6
                                text: "\u{f0140}"
                                font.family: Theme.iconFont; font.pixelSize: 11
                                color: Theme.inkP(0.35)
                                rotation: cc.btExpanded ? 180 : 0
                                Behavior on rotation { NumberAnimation { duration: 150 } }
                            }
                        }
                    }

                    // ===================== WI-FI DETAIL (accordion) =====================
                    Column {
                        width: parent.width
                        visible: cc.wifiExpanded
                        spacing: 10

                        // wired card
                        Rectangle {
                            width: parent.width
                            visible: Net.ethernet
                            height: 54
                            radius: 14
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.20) }
                                GradientStop { position: 1.0; color: Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.09) }
                            }
                            border.width: 1
                            border.color: Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.42)
                            Row {
                                anchors.left: parent.left; anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 11
                                Rectangle {
                                    width: 32; height: 32; radius: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.18)
                                    Text { anchors.centerIn: parent; text: "\u{f0200}"; font.family: Theme.iconFont; font.pixelSize: 17; color: Theme.panel.accent }
                                }
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
                                    Text { text: "Ethernet"; font.family: Theme.font; font.pixelSize: 13; font.bold: true; color: Theme.panel.text }
                                    Text {
                                        text: "Connected" + (Net.ethIp ? "  ·  " + Net.ethIp : "")
                                        font.family: Theme.font; font.pixelSize: 10
                                        color: Theme.inkP(0.6)
                                    }
                                }
                            }
                            Rectangle {
                                anchors.right: parent.right; anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                width: wTag.implicitWidth + 16; height: 21; radius: 10
                                color: Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.20)
                                Text { id: wTag; anchors.centerIn: parent; text: "WIRED"; font.family: Theme.font; font.pixelSize: 9; font.bold: true; font.letterSpacing: 1; color: Theme.panel.accent }
                            }
                        }

                        // connected Wi-Fi hero
                        Rectangle {
                            width: parent.width
                            visible: Net.connected
                            height: 54
                            radius: 14
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: Qt.rgba(Theme.panel.wifiFg.r, Theme.panel.wifiFg.g, Theme.panel.wifiFg.b, 0.22) }
                                GradientStop { position: 1.0; color: Qt.rgba(Theme.panel.wifiFg.r, Theme.panel.wifiFg.g, Theme.panel.wifiFg.b, 0.10) }
                            }
                            border.width: 1
                            border.color: Qt.rgba(Theme.panel.wifiFg.r, Theme.panel.wifiFg.g, Theme.panel.wifiFg.b, 0.45)
                            Row {
                                anchors.left: parent.left; anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 11
                                Text {
                                    text: cc.sigIcon(Net.signalStrength)
                                    font.family: Theme.iconFont; font.pixelSize: 21; color: Theme.panel.wifiFg
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
                                    Text { text: Net.ssid; font.family: Theme.font; font.pixelSize: 13; font.bold: true; color: Theme.panel.text }
                                    Text {
                                        text: "Connected" + (Net.ipAddr ? "  ·  " + Net.ipAddr : "")
                                        font.family: Theme.font; font.pixelSize: 10
                                        color: Theme.inkP(0.6)
                                    }
                                }
                            }
                            Row {
                                anchors.right: parent.right; anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 7
                                Rectangle {
                                    width: 30; height: 30; radius: 15; color: Theme.inkP(0.12)
                                    Text { anchors.centerIn: parent; text: "\u{f05aa}"; font.family: Theme.iconFont; font.pixelSize: 14; color: Theme.panel.text }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Net.disconnect() }
                                }
                                Rectangle {
                                    width: 30; height: 30; radius: 15; color: Qt.rgba(0.89, 0.36, 0.36, 0.18)
                                    Text { anchors.centerIn: parent; text: "\u{f01b4}"; font.family: Theme.iconFont; font.pixelSize: 14; color: "#e35b5b" }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Net.forget(Net.ssid) }
                                }
                            }
                        }

                        // password entry
                        Rectangle {
                            width: parent.width
                            visible: cc.typing
                            height: 46
                            radius: 13
                            color: Theme.inkP(0.08)
                            border.width: 1
                            border.color: Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.65)
                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: 13; anchors.rightMargin: 8
                                spacing: 9
                                Text { text: "\u{f033e}"; font.family: Theme.iconFont; font.pixelSize: 15; color: Theme.panel.accent; anchors.verticalCenter: parent.verticalCenter }
                                TextField {
                                    id: pwField
                                    width: parent.width - 95 - 34
                                    anchors.verticalCenter: parent.verticalCenter
                                    placeholderText: "Password for " + cc.pwTarget
                                    placeholderTextColor: Theme.inkP(0.42)
                                    echoMode: cc.pwReveal ? TextInput.Normal : TextInput.Password
                                    color: Theme.panel.text
                                    font.family: Theme.font; font.pixelSize: 13
                                    verticalAlignment: TextInput.AlignVCenter
                                    topPadding: 0; bottomPadding: 0; leftPadding: 0; rightPadding: 0
                                    background: Item {}
                                    onAccepted: cc.submitPassword()
                                    Keys.onEscapePressed: cc.cancelPassword()
                                }
                                Text {   // reveal toggle
                                    text: cc.pwReveal ? "\u{f0209}" : "\u{f0208}"
                                    font.family: Theme.iconFont; font.pixelSize: 15
                                    color: cc.pwReveal ? Theme.panel.accent : Theme.inkP(0.5)
                                    anchors.verticalCenter: parent.verticalCenter
                                    MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: cc.pwReveal = !cc.pwReveal }
                                }
                                Rectangle {
                                    width: 58; height: 32; radius: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: Theme.panel.accent
                                    Text { anchors.centerIn: parent; text: "Join"; font.family: Theme.font; font.pixelSize: 12; font.bold: true; color: "#06121c" }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: cc.submitPassword() }
                                }
                            }
                        }

                        // hidden-network form (manual SSID + optional password)
                        Rectangle {
                            width: parent.width
                            visible: cc.hiddenForm
                            height: 178
                            radius: 14
                            color: Theme.inkP(0.06)
                            border.width: 1
                            border.color: Qt.rgba(Theme.panel.wifiFg.r, Theme.panel.wifiFg.g, Theme.panel.wifiFg.b, 0.45)
                            Column {
                                anchors.fill: parent
                                anchors.margins: 13
                                spacing: 9
                                Text {
                                    text: "Join a hidden network"
                                    font.family: Theme.font; font.pixelSize: 12; font.bold: true
                                    color: Theme.panel.text
                                }
                                // SSID
                                Rectangle {
                                    width: parent.width; height: 38; radius: 11
                                    color: Theme.inkP(0.08)
                                    border.width: 1
                                    border.color: hiddenSsid.activeFocus ? Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.6)
                                                                          : Theme.inkP(0.06)
                                    Text {
                                        anchors.left: parent.left; anchors.leftMargin: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "\u{f092f}"; font.family: Theme.iconFont; font.pixelSize: 15
                                        color: Theme.inkP(0.45)
                                    }
                                    TextField {
                                        id: hiddenSsid
                                        anchors.fill: parent
                                        leftPadding: 38; rightPadding: 12; topPadding: 0; bottomPadding: 0
                                        verticalAlignment: TextInput.AlignVCenter
                                        placeholderText: "Network name (SSID)"
                                        placeholderTextColor: Theme.inkP(0.4)
                                        color: Theme.panel.text; font.family: Theme.font; font.pixelSize: 13
                                        background: Item {}
                                        onAccepted: hiddenPw.forceActiveFocus()
                                        Keys.onEscapePressed: cc.cancelHidden()
                                    }
                                }
                                // password (optional)
                                Rectangle {
                                    width: parent.width; height: 38; radius: 11
                                    color: Theme.inkP(0.08)
                                    border.width: 1
                                    border.color: hiddenPw.activeFocus ? Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.6)
                                                                        : Theme.inkP(0.06)
                                    Text {
                                        anchors.left: parent.left; anchors.leftMargin: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "\u{f033e}"; font.family: Theme.iconFont; font.pixelSize: 14
                                        color: Theme.inkP(0.45)
                                    }
                                    TextField {
                                        id: hiddenPw
                                        anchors.fill: parent
                                        leftPadding: 38; rightPadding: 40; topPadding: 0; bottomPadding: 0
                                        verticalAlignment: TextInput.AlignVCenter
                                        placeholderText: "Password (if any)"
                                        placeholderTextColor: Theme.inkP(0.4)
                                        echoMode: cc.pwReveal ? TextInput.Normal : TextInput.Password
                                        color: Theme.panel.text; font.family: Theme.font; font.pixelSize: 13
                                        background: Item {}
                                        onAccepted: cc.submitHidden()
                                        Keys.onEscapePressed: cc.cancelHidden()
                                    }
                                    Text {
                                        anchors.right: parent.right; anchors.rightMargin: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: cc.pwReveal ? "\u{f0209}" : "\u{f0208}"
                                        font.family: Theme.iconFont; font.pixelSize: 15
                                        color: cc.pwReveal ? Theme.panel.accent : Theme.inkP(0.5)
                                        MouseArea { anchors.fill: parent; anchors.margins: -7; cursorShape: Qt.PointingHandCursor; onClicked: cc.pwReveal = !cc.pwReveal }
                                    }
                                }
                                // actions
                                Row {
                                    anchors.right: parent.right
                                    spacing: 8
                                    Rectangle {
                                        width: 72; height: 30; radius: 10
                                        color: cancelHover.hovered ? Theme.inkP(0.12) : Theme.inkP(0.05)
                                        HoverHandler { id: cancelHover }
                                        Text { anchors.centerIn: parent; text: "Cancel"; font.family: Theme.font; font.pixelSize: 12; color: Theme.inkP(0.8) }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: cc.cancelHidden() }
                                    }
                                    Rectangle {
                                        width: 72; height: 30; radius: 10
                                        color: hiddenSsid.text.length ? Theme.panel.accent : Theme.inkP(0.12)
                                        Behavior on color { ColorAnimation { duration: 120 } }
                                        Text { anchors.centerIn: parent; text: "Join"; font.family: Theme.font; font.pixelSize: 12; font.bold: true
                                               color: hiddenSsid.text.length ? "#06121c" : Theme.inkP(0.4) }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: cc.submitHidden() }
                                    }
                                }
                            }
                        }

                        // network list (shows ~7, scroll for more)
                        Flickable {
                            id: netFlick
                            width: parent.width
                            height: Math.min(netListCol.implicitHeight, 7 * 42)
                            contentHeight: netListCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            interactive: netListCol.implicitHeight > 7 * 42
                            ScrollBar.vertical: SlimScrollBar { id: netScroll }
                            Column {
                                id: netListCol
                                width: netFlick.width - netScroll.gutter
                                spacing: 0
                                Repeater {
                                    model: Net.networks
                                    Rectangle {
                                        required property var modelData
                                        width: parent.width
                                        height: modelData.active ? 0 : 42
                                    visible: !modelData.active
                                    radius: 11
                                    color: rowHover.hovered ? Theme.inkP(0.08) : "transparent"
                                    HoverHandler { id: rowHover }
                                    Row {
                                        anchors.left: parent.left; anchors.leftMargin: 9
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 12
                                        Text {
                                            text: cc.sigIcon(modelData.signal)
                                            font.family: Theme.iconFont; font.pixelSize: 17
                                            color: Theme.inkP(0.85)
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                        Text {
                                            text: modelData.ssid
                                            font.family: Theme.font; font.pixelSize: 13; color: Theme.panel.text
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                    }
                                    Row {
                                        anchors.right: parent.right; anchors.rightMargin: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 8
                                        Text {
                                            visible: Net.isKnown(modelData.ssid)
                                            text: "saved"; font.family: Theme.font; font.pixelSize: 10
                                            color: Theme.inkP(0.4); anchors.verticalCenter: parent.verticalCenter
                                        }
                                        Text {
                                            visible: modelData.secure
                                            text: "\u{f033e}"; font.family: Theme.iconFont; font.pixelSize: 12
                                            color: Theme.inkP(0.4); anchors.verticalCenter: parent.verticalCenter
                                        }
                                    }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: cc.pickNet(modelData) }
                                    }
                                }
                            }
                        }

                        // "join a hidden network" trigger
                        Rectangle {
                            width: parent.width
                            visible: !cc.hiddenForm
                            height: 38
                            radius: 11
                            color: hiddenRowHover.hovered ? Theme.inkP(0.08) : "transparent"
                            HoverHandler { id: hiddenRowHover }
                            Row {
                                anchors.left: parent.left; anchors.leftMargin: 9
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 12
                                Text {
                                    text: "\u{f0419}"; font.family: Theme.iconFont; font.pixelSize: 16
                                    color: Theme.inkP(0.6); anchors.verticalCenter: parent.verticalCenter
                                }
                                Text {
                                    text: "Join a hidden network…"
                                    font.family: Theme.font; font.pixelSize: 13; color: Theme.inkP(0.78)
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: cc.openHidden() }
                        }

                        // wifi footer
                        Item {
                            width: parent.width
                            height: 24
                            Text {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                text: Net.connecting ? "Connecting…"
                                      : Net.lastError.length ? Net.lastError
                                      : Net.scanning ? "Scanning…"
                                      : Net.networks.length + " networks"
                                font.family: Theme.font; font.pixelSize: 11
                                color: Net.lastError.length ? "#e35b5b" : Theme.inkP(0.45)
                            }
                            Rectangle {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                height: 26; width: rescanRow.implicitWidth + 18; radius: 13
                                color: rescanHover.hovered ? Theme.inkP(0.12) : Theme.inkP(0.05)
                                HoverHandler { id: rescanHover }
                                Row {
                                    id: rescanRow
                                    anchors.centerIn: parent
                                    spacing: 6
                                    Text {
                                        text: "\u{f0450}"; font.family: Theme.iconFont; font.pixelSize: 12
                                        color: Theme.inkP(0.8); anchors.verticalCenter: parent.verticalCenter
                                        RotationAnimation on rotation { running: Net.scanning; loops: Animation.Infinite; from: 0; to: 360; duration: 900 }
                                    }
                                    Text { text: "Rescan"; font.family: Theme.font; font.pixelSize: 11; color: Theme.inkP(0.8); anchors.verticalCenter: parent.verticalCenter }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Net.rescan() }
                            }
                        }
                    }

                    // ===================== BLUETOOTH DETAIL (accordion) =====================
                    Column {
                        width: parent.width
                        visible: cc.btExpanded
                        spacing: 8

                        Flickable {
                            id: btFlick
                            width: parent.width
                            height: Math.min(btListCol.implicitHeight, 7 * 48)
                            contentHeight: btListCol.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            interactive: btListCol.implicitHeight > 7 * 48
                            ScrollBar.vertical: SlimScrollBar { id: btScroll }
                            Column {
                                id: btListCol
                                width: btFlick.width - btScroll.gutter
                                spacing: 0
                                Repeater {
                                    model: cc.btDevList
                                    Rectangle {
                                        required property var modelData
                                        readonly property var dev: modelData
                                        width: parent.width
                                        height: 48
                                    radius: 11
                                    color: devHover.hovered ? Theme.inkP(0.08) : "transparent"
                                    HoverHandler { id: devHover }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (dev.connected) dev.disconnect()
                                            else if (dev.paired) dev.connect()
                                            else dev.pair()
                                        }
                                    }
                                    Row {
                                        anchors.left: parent.left; anchors.leftMargin: 9
                                        anchors.right: devActions.left; anchors.rightMargin: 8
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 11
                                        Item {
                                            width: 24; height: 24
                                            anchors.verticalCenter: parent.verticalCenter
                                            Image {
                                                id: devIcon
                                                anchors.fill: parent
                                                sourceSize.width: 48; sourceSize.height: 48
                                                source: dev.icon ? Quickshell.iconPath(dev.icon, true) : ""
                                                fillMode: Image.PreserveAspectFit
                                                smooth: true; mipmap: true
                                                visible: status === Image.Ready
                                            }
                                            Text {
                                                anchors.centerIn: parent
                                                visible: devIcon.status !== Image.Ready
                                                text: "\u{f00af}"; font.family: Theme.iconFont; font.pixelSize: 16
                                                color: Theme.inkP(0.8)
                                            }
                                        }
                                        Column {
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 1
                                            Text {
                                                text: dev.deviceName || dev.name || dev.address
                                                font.family: Theme.font; font.pixelSize: 13
                                                color: dev.connected ? Theme.panel.text : Theme.inkP(0.92)
                                                elide: Text.ElideRight
                                                width: leftCol.width - 150
                                            }
                                            Text {
                                                text: dev.connected
                                                        ? ("Connected" + (dev.batteryAvailable ? "  ·  " + Math.round(dev.battery * 100) + "%" : ""))
                                                      : dev.pairing ? "Pairing…"
                                                      : dev.state === BluetoothDeviceState.Connecting ? "Connecting…"
                                                      : dev.paired ? "Paired" : "Tap to connect"
                                                font.family: Theme.font; font.pixelSize: 10
                                                color: dev.connected ? Theme.panel.btFg : Theme.inkP(0.5)
                                            }
                                        }
                                    }
                                    Row {
                                        id: devActions
                                        anchors.right: parent.right; anchors.rightMargin: 10
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 7
                                        Rectangle {
                                            visible: dev.paired
                                            width: 30; height: 30; radius: 15
                                            color: Qt.rgba(0.89, 0.36, 0.36, 0.16)
                                            Text { anchors.centerIn: parent; text: "\u{f01b4}"; font.family: Theme.iconFont; font.pixelSize: 13; color: "#e35b5b" }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: dev.forget() }
                                        }
                                    }
                                }
                            }
                        }
                        }

                        Text {
                            visible: cc.btOn && cc.btDevList.length === 0
                            text: (cc.btAdapter && cc.btAdapter.discovering) ? "Searching for devices…" : "No devices found"
                            font.family: Theme.font; font.pixelSize: 12
                            color: Theme.inkP(0.45)
                        }
                        Text {
                            visible: !cc.btOn
                            text: "Bluetooth is off"
                            font.family: Theme.font; font.pixelSize: 12
                            color: Theme.inkP(0.45)
                        }

                        Item {
                            width: parent.width
                            height: 26
                            visible: cc.btOn
                            Rectangle {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                height: 26; width: scanRow.implicitWidth + 18; radius: 13
                                color: scanHover.hovered ? Theme.inkP(0.12) : Theme.inkP(0.05)
                                HoverHandler { id: scanHover }
                                Row {
                                    id: scanRow
                                    anchors.centerIn: parent
                                    spacing: 6
                                    Text {
                                        text: "\u{f0210}"; font.family: Theme.iconFont; font.pixelSize: 12
                                        color: Theme.inkP(0.8); anchors.verticalCenter: parent.verticalCenter
                                        RotationAnimation on rotation { running: cc.btAdapter ? cc.btAdapter.discovering : false; loops: Animation.Infinite; from: 0; to: 360; duration: 1100 }
                                    }
                                    Text { text: "Scan"; font.family: Theme.font; font.pixelSize: 11; color: Theme.inkP(0.8); anchors.verticalCenter: parent.verticalCenter }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (cc.btAdapter) cc.btAdapter.discovering = !cc.btAdapter.discovering }
                            }
                            Rectangle {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                height: 26; width: mgrRow.implicitWidth + 18; radius: 13
                                color: mgrHover.hovered ? Theme.inkP(0.12) : Theme.inkP(0.05)
                                HoverHandler { id: mgrHover }
                                Row {
                                    id: mgrRow
                                    anchors.centerIn: parent
                                    spacing: 6
                                    Text { text: "\u{f0493}"; font.family: Theme.iconFont; font.pixelSize: 12; color: Theme.inkP(0.8); anchors.verticalCenter: parent.verticalCenter }
                                    Text { text: "Settings"; font.family: Theme.font; font.pixelSize: 11; color: Theme.inkP(0.8); anchors.verticalCenter: parent.verticalCenter }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { cc.open = false; cc.launch("hyprctl dispatch 'hl.dsp.exec_cmd(\"blueman-manager\", {float = true, center = true})'") } }
                            }
                        }
                    }

                    // ===================== HOTSPOT TILE =====================
                    Rectangle {
                        id: hotspotTile
                        width: parent.width
                        height: 62
                        radius: 17
                        readonly property bool on: Hotspot.active
                        color: on ? Qt.rgba(Theme.panel.hotspotFg.r, Theme.panel.hotspotFg.g, Theme.panel.hotspotFg.b, 0.17)
                               : hsTileHover.hovered ? Theme.inkP(0.08) : Theme.inkP(0.05)
                        border.width: 1
                        border.color: on ? Qt.rgba(Theme.panel.hotspotFg.r, Theme.panel.hotspotFg.g, Theme.panel.hotspotFg.b, 0.40)
                                      : Theme.inkP(0.07)
                        Behavior on color { ColorAnimation { duration: 130 } }
                        HoverHandler { id: hsTileHover }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                cc.hotspotExpanded = !cc.hotspotExpanded
                                cc.wifiExpanded = false; cc.btExpanded = false
                                if (cc.hotspotExpanded) {
                                    hsSsidField.text = Hotspot.ssid
                                    hsPwField.text = Hotspot.password
                                }
                            }
                        }

                        Row {
                            anchors.left: parent.left; anchors.leftMargin: 12
                            anchors.right: parent.right; anchors.rightMargin: 30
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 10
                            Rectangle {   // icon square doubles as a quick on/off toggle
                                width: 38; height: 38; radius: 12
                                anchors.verticalCenter: parent.verticalCenter
                                color: hotspotTile.on ? Qt.rgba(Theme.panel.hotspotFg.r, Theme.panel.hotspotFg.g, Theme.panel.hotspotFg.b, 0.30)
                                                      : Theme.inkP(0.10)
                                Behavior on color { ColorAnimation { duration: 130 } }
                                Text {
                                    anchors.centerIn: parent
                                    text: "\u{f0003}"
                                    font.family: Theme.iconFont; font.pixelSize: 19
                                    color: hotspotTile.on ? Theme.panel.hotspotFg : Theme.inkP(0.6)
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    enabled: !Hotspot.busy
                                    onClicked: {
                                        // needs a name/password first → open the editor
                                        // instead of failing silently behind the pill
                                        if (!Hotspot.active && Hotspot.validate().length) {
                                            cc.hotspotExpanded = true
                                            cc.wifiExpanded = false; cc.btExpanded = false
                                            hsSsidField.text = Hotspot.ssid
                                            hsPwField.text = Hotspot.password
                                        } else {
                                            Hotspot.toggle()
                                        }
                                    }
                                }
                            }
                            Column {
                                width: parent.width - 38 - 10
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1
                                Text {
                                    text: "Hotspot"
                                    font.family: Theme.font; font.pixelSize: 13; font.bold: true
                                    color: Theme.panel.text
                                }
                                Text {
                                    width: parent.width
                                    text: Hotspot.busy ? "Working…"
                                          : Hotspot.active
                                            ? (Hotspot.ssid + (Hotspot.clients > 0
                                                ? "  ·  " + Hotspot.clients + (Hotspot.clients === 1 ? " device" : " devices")
                                                : ""))
                                          : "Off"
                                    font.family: Theme.font; font.pixelSize: 10
                                    color: Hotspot.active ? Qt.rgba(Theme.panel.hotspotFg.r, Theme.panel.hotspotFg.g, Theme.panel.hotspotFg.b, 0.9)
                                                          : Theme.inkP(0.5)
                                    elide: Text.ElideRight
                                }
                            }
                        }
                        Text {   // chevron
                            anchors.right: parent.right; anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            text: "\u{f0140}"
                            font.family: Theme.iconFont; font.pixelSize: 11
                            color: Theme.inkP(0.35)
                            rotation: cc.hotspotExpanded ? 180 : 0
                            Behavior on rotation { NumberAnimation { duration: 150 } }
                        }
                    }

                    // ===================== HOTSPOT DETAIL (accordion) =====================
                    Column {
                        width: parent.width
                        visible: cc.hotspotExpanded
                        spacing: 10

                        // broadcasting hero (shown while the AP is up)
                        Rectangle {
                            width: parent.width
                            visible: Hotspot.active
                            height: 54
                            radius: 14
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: Qt.rgba(Theme.panel.hotspotFg.r, Theme.panel.hotspotFg.g, Theme.panel.hotspotFg.b, 0.22) }
                                GradientStop { position: 1.0; color: Qt.rgba(Theme.panel.hotspotFg.r, Theme.panel.hotspotFg.g, Theme.panel.hotspotFg.b, 0.10) }
                            }
                            border.width: 1
                            border.color: Qt.rgba(Theme.panel.hotspotFg.r, Theme.panel.hotspotFg.g, Theme.panel.hotspotFg.b, 0.45)
                            Row {
                                anchors.left: parent.left; anchors.leftMargin: 12
                                anchors.right: hsStop.left; anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 11
                                Text {
                                    text: "\u{f0003}"
                                    font.family: Theme.iconFont; font.pixelSize: 21; color: Theme.panel.hotspotFg
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
                                    Text {
                                        text: Hotspot.ssid; font.family: Theme.font; font.pixelSize: 13; font.bold: true
                                        color: Theme.panel.text; elide: Text.ElideRight; width: leftCol.width - 130
                                    }
                                    Text {
                                        text: "Broadcasting" + (Hotspot.clients > 0
                                              ? "  ·  " + Hotspot.clients + (Hotspot.clients === 1 ? " device" : " devices") : "")
                                        font.family: Theme.font; font.pixelSize: 10
                                        color: Theme.inkP(0.6)
                                    }
                                }
                            }
                            Rectangle {
                                id: hsStop
                                anchors.right: parent.right; anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                width: hsStopLbl.implicitWidth + 22; height: 30; radius: 15
                                color: hsStopHover.hovered ? Qt.rgba(0.89, 0.36, 0.36, 0.28) : Qt.rgba(0.89, 0.36, 0.36, 0.18)
                                HoverHandler { id: hsStopHover }
                                Text {
                                    id: hsStopLbl
                                    anchors.centerIn: parent; text: "Turn off"
                                    font.family: Theme.font; font.pixelSize: 12; font.bold: true; color: "#e35b5b"
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            enabled: !Hotspot.busy; onClicked: Hotspot.disable() }
                            }
                        }

                        // network name (SSID)
                        Rectangle {
                            width: parent.width; height: 44; radius: 12
                            color: Theme.inkP(0.08)
                            border.width: 1
                            border.color: hsSsidField.activeFocus ? Qt.rgba(Theme.panel.hotspotFg.r, Theme.panel.hotspotFg.g, Theme.panel.hotspotFg.b, 0.6)
                                                                   : Theme.inkP(0.06)
                            Text {
                                anchors.left: parent.left; anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: "\u{f0003}"; font.family: Theme.iconFont; font.pixelSize: 15
                                color: Theme.inkP(0.45)
                            }
                            TextField {
                                id: hsSsidField
                                anchors.fill: parent
                                leftPadding: 40; rightPadding: 12; topPadding: 0; bottomPadding: 0
                                verticalAlignment: TextInput.AlignVCenter
                                placeholderText: "Network name (SSID)"
                                placeholderTextColor: Theme.inkP(0.4)
                                color: Theme.panel.text; font.family: Theme.font; font.pixelSize: 13
                                background: Item {}
                                onAccepted: hsPwField.forceActiveFocus()
                                Keys.onEscapePressed: cc.hotspotExpanded = false
                            }
                        }

                        // password
                        Rectangle {
                            width: parent.width; height: 44; radius: 12
                            color: Theme.inkP(0.08)
                            border.width: 1
                            border.color: hsPwField.activeFocus ? Qt.rgba(Theme.panel.hotspotFg.r, Theme.panel.hotspotFg.g, Theme.panel.hotspotFg.b, 0.6)
                                                                 : Theme.inkP(0.06)
                            Text {
                                anchors.left: parent.left; anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: "\u{f033e}"; font.family: Theme.iconFont; font.pixelSize: 14
                                color: Theme.inkP(0.45)
                            }
                            TextField {
                                id: hsPwField
                                anchors.fill: parent
                                leftPadding: 40; rightPadding: 40; topPadding: 0; bottomPadding: 0
                                verticalAlignment: TextInput.AlignVCenter
                                placeholderText: "Password (8+ characters)"
                                placeholderTextColor: Theme.inkP(0.4)
                                echoMode: cc.hotspotReveal ? TextInput.Normal : TextInput.Password
                                color: Theme.panel.text; font.family: Theme.font; font.pixelSize: 13
                                background: Item {}
                                onAccepted: cc.hotspotApply()
                                Keys.onEscapePressed: cc.hotspotExpanded = false
                            }
                            Text {
                                anchors.right: parent.right; anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: cc.hotspotReveal ? "\u{f0209}" : "\u{f0208}"
                                font.family: Theme.iconFont; font.pixelSize: 15
                                color: cc.hotspotReveal ? Theme.panel.hotspotFg : Theme.inkP(0.5)
                                MouseArea { anchors.fill: parent; anchors.margins: -7; cursorShape: Qt.PointingHandCursor
                                            onClicked: cc.hotspotReveal = !cc.hotspotReveal }
                            }
                        }

                        // frequency band (2.4 GHz ↔ 5 GHz)
                        Row {
                            width: parent.width
                            height: 34
                            spacing: 8
                            Text {
                                text: "Band"
                                width: 96
                                anchors.verticalCenter: parent.verticalCenter
                                font.family: Theme.font; font.pixelSize: 12
                                color: Theme.inkP(0.7)
                            }
                            Rectangle {
                                width: parent.width - 96 - 8
                                height: 32
                                anchors.verticalCenter: parent.verticalCenter
                                radius: 10
                                color: Theme.inkP(0.06)
                                Row {
                                    anchors.fill: parent
                                    anchors.margins: 3
                                    spacing: 3
                                    Repeater {
                                        model: [{ v: "bg", l: "2.4 GHz" }, { v: "a", l: "5 GHz" }]
                                        Rectangle {
                                            id: bandBtn
                                            required property var modelData
                                            readonly property bool sel: Hotspot.band === modelData.v
                                            width: (parent.width - 3) / 2
                                            height: parent.height
                                            radius: 8
                                            color: sel ? Theme.panel.hotspotFg
                                                   : bandHover.hovered ? Theme.inkP(0.06) : "transparent"
                                            Behavior on color { ColorAnimation { duration: 120 } }
                                            HoverHandler { id: bandHover }
                                            Text {
                                                anchors.centerIn: parent
                                                text: bandBtn.modelData.l
                                                font.family: Theme.font; font.pixelSize: 12; font.bold: bandBtn.sel
                                                color: bandBtn.sel ? "#06121c" : Theme.inkP(0.75)
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                enabled: !Hotspot.busy
                                                onClicked: Hotspot.setBand(bandBtn.modelData.v)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // hint: single-radio cards drop their Wi-Fi client link while sharing
                        Text {
                            width: parent.width
                            text: "Sharing turns Wi-Fi into an access point for other devices. On most laptops the current Wi-Fi connection drops while the hotspot is on. 5 GHz needs an adapter and region that allow it."
                            wrapMode: Text.WordWrap
                            font.family: Theme.font; font.pixelSize: 10
                            color: Theme.inkP(0.4)
                        }

                        // status line + apply/start button
                        Item {
                            width: parent.width
                            height: 34
                            readonly property bool valid: hsSsidField.text.trim().length > 0 && hsPwField.text.length >= 8
                            Text {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 130
                                text: Hotspot.lastError.length ? Hotspot.lastError
                                      : Hotspot.busy ? "Working…"
                                      : !parent.valid ? "Name + 8-char password required"
                                      : Hotspot.active ? "Broadcasting" : "Ready"
                                elide: Text.ElideRight
                                font.family: Theme.font; font.pixelSize: 11
                                color: Hotspot.lastError.length ? "#e35b5b" : Theme.inkP(0.45)
                            }
                            Rectangle {
                                id: hsApplyBtn
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: hsApplyLbl.implicitWidth + 28; height: 32; radius: 11
                                readonly property bool ready: parent.valid && !Hotspot.busy
                                color: ready ? Theme.panel.hotspotFg : Theme.inkP(0.12)
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Text {
                                    id: hsApplyLbl
                                    anchors.centerIn: parent
                                    text: Hotspot.active ? "Update" : "Start hotspot"
                                    font.family: Theme.font; font.pixelSize: 12; font.bold: true
                                    color: hsApplyBtn.ready ? "#06121c" : Theme.inkP(0.4)
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    enabled: hsApplyBtn.ready
                                    onClicked: cc.hotspotApply()
                                }
                            }
                        }
                    }

                    }   // leftCol

                    Column {
                        id: rightCol
                        width: cc.wide ? (sectionGrid.width - sectionGrid.columnSpacing) / 2 : sectionGrid.width
                        spacing: 12

                    // ============================ BATTERY ============================
                    Rectangle {
                        id: batterySection
                        width: parent.width
                        visible: cc.hasBatt
                        radius: 18
                        color: Theme.inkP(0.04)
                        border.width: 1
                        border.color: Theme.inkP(0.06)
                        implicitHeight: battCol.implicitHeight + 28

                        Column {
                            id: battCol
                            anchors { left: parent.left; right: parent.right; top: parent.top }
                            anchors.margins: 14
                            spacing: 12

                            Item {
                                width: parent.width
                                height: 42
                                Row {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 12
                                    Rectangle {
                                        width: 40; height: 40; radius: 13
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: Theme.alpha(cc.battColor(), 0.16)
                                        Text { anchors.centerIn: parent; text: cc.battIcon(); font.family: Theme.iconFont; font.pixelSize: 21; color: cc.battColor() }
                                    }
                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 2
                                        Text { text: "Battery"; font.family: Theme.font; font.pixelSize: 14; font.bold: true; color: Theme.panel.text }
                                        Text { text: cc.battStatus(); font.family: Theme.font; font.pixelSize: 11; color: Theme.inkP(0.5) }
                                    }
                                }
                                Text {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: cc.battPercent + "%"
                                    font.family: Theme.font; font.pixelSize: 25; font.bold: true
                                    color: cc.battColor()
                                }
                            }

                            Text {
                                text: "POWER MODE"
                                font.family: Theme.font; font.pixelSize: 10; font.bold: true
                                font.letterSpacing: 1.2
                                color: Theme.inkP(0.35)
                            }

                            Row {
                                width: parent.width
                                spacing: 10
                                Repeater {
                                    model: [
                                        { m: "saving",   g: "\u{f032a}", l: "Saving",   c: "#3cd878" },
                                        { m: "balanced", g: "\u{f05d1}", l: "Balanced", c: "#4db8ff" },
                                        { m: "boost",    g: "\u{f0241}", l: "Boost",    c: "#e3a14b" }
                                    ]
                                    Rectangle {
                                        id: modeBtn
                                        required property var modelData
                                        readonly property bool active: PowerMode.mode === modelData.m
                                        readonly property color accent: modelData.c
                                        width: (parent.width - 20) / 3
                                        height: 64
                                        radius: 15
                                        color: active ? Theme.inkP(0.10)
                                               : modeHover.hovered ? Theme.inkP(0.08) : Theme.inkP(0.04)
                                        border.width: active ? 1.5 : 1
                                        border.color: active ? Theme.inkP(0.24) : Theme.inkP(0.07)
                                        Behavior on color { ColorAnimation { duration: 130 } }
                                        HoverHandler { id: modeHover }
                                        Column {
                                            anchors.centerIn: parent
                                            spacing: 6
                                            Text {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: modeBtn.modelData.g
                                                font.family: Theme.iconFont; font.pixelSize: 20
                                                color: modeBtn.active ? modeBtn.accent : Theme.inkP(0.7)
                                            }
                                            Text {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                text: modeBtn.modelData.l
                                                font.family: Theme.font; font.pixelSize: 11
                                                font.bold: modeBtn.active
                                                color: modeBtn.active ? Theme.panel.text : Theme.inkP(0.6)
                                            }
                                        }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: PowerMode.set(modeBtn.modelData.m) }
                                    }
                                }
                            }
                        }
                    }

                    // ============================ BRIGHTNESS ============================
                    Rectangle {
                        id: brightnessSection
                        width: parent.width
                        radius: 18
                        color: Theme.inkP(0.04)
                        border.width: 1
                        border.color: Theme.inkP(0.06)
                        implicitHeight: brightSecCol.implicitHeight + 28

                        Column {
                            id: brightSecCol
                            anchors { left: parent.left; right: parent.right; top: parent.top }
                            anchors.margins: 14
                            spacing: 11

                            Item {
                                width: parent.width
                                height: 18
                                Row {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8
                                    Text {
                                        text: cc.brightIcon()
                                        font.family: Theme.iconFont; font.pixelSize: 15
                                        color: Theme.panel.brightFg
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    Text { text: "Brightness"; font.family: Theme.font; font.pixelSize: 13; font.bold: true; color: Theme.panel.text; anchors.verticalCenter: parent.verticalCenter }
                                }
                                Text {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Backlight.percent + "%"
                                    font.family: Theme.font; font.pixelSize: 12
                                    color: Theme.inkP(0.6)
                                }
                            }
                            MacSlider {
                                width: parent.width
                                value: Backlight.percent / 100
                                icon: "\u{f00e0}"
                                fillColor: Theme.panel.brightFg
                                onMoved: (v) => Backlight.setPercent(v * 100)
                            }
                        }
                    }

                    // ============================ SOUND ============================
                    Rectangle {
                        id: soundSection
                        width: parent.width
                        radius: 18
                        color: Theme.inkP(0.04)
                        border.width: 1
                        border.color: Theme.inkP(0.06)
                        implicitHeight: soundCol.implicitHeight + 28

                        Column {
                            id: soundCol
                            anchors { left: parent.left; right: parent.right; top: parent.top }
                            anchors.margins: 14
                            spacing: 11

                            Item {
                                width: parent.width
                                height: 18
                                Row {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8
                                    Text {
                                        text: cc.volMuted ? "\u{f075f}" : "\u{f057e}"
                                        font.family: Theme.iconFont; font.pixelSize: 15
                                        color: cc.volMuted ? Theme.inkP(0.5) : Theme.panel.volFg
                                        anchors.verticalCenter: parent.verticalCenter
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: if (cc.sink && cc.sink.audio) cc.sink.audio.muted = !cc.sink.audio.muted
                                        }
                                    }
                                    Text { text: "Sound"; font.family: Theme.font; font.pixelSize: 13; font.bold: true; color: Theme.panel.text; anchors.verticalCenter: parent.verticalCenter }
                                }
                                Text {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: cc.volPercent + "%"
                                    font.family: Theme.font; font.pixelSize: 12
                                    color: Theme.inkP(0.6)
                                }
                            }
                            MacSlider {
                                width: parent.width
                                value: cc.volMuted ? 0 : cc.volPercent / 100
                                icon: "\u{f057e}"
                                fillColor: Theme.panel.volFg
                                onMoved: (v) => {
                                    if (!cc.sink || !cc.sink.audio) return
                                    cc.sink.audio.muted = false
                                    cc.sink.audio.volume = v
                                }
                            }

                            // ---- output device picker (only when there's a choice) ----
                            Rectangle {
                                visible: cc.outputSinks.length > 1
                                width: parent.width; height: 1
                                color: Theme.inkP(0.07)
                            }
                            Column {
                                visible: cc.outputSinks.length > 1
                                width: parent.width
                                spacing: 4
                                Text {
                                    text: "Output"
                                    font.family: Theme.font; font.pixelSize: 11; font.bold: true
                                    color: Theme.inkP(0.5)
                                }
                                Repeater {
                                    model: cc.outputSinks
                                    Rectangle {
                                        id: outRow
                                        required property var modelData
                                        readonly property bool isDefault: cc.sink && modelData && cc.sink.id === modelData.id
                                        width: parent.width
                                        height: 34
                                        radius: 10
                                        color: isDefault ? Qt.rgba(Theme.panel.volFg.r, Theme.panel.volFg.g, Theme.panel.volFg.b, 0.14)
                                                         : (outMA.containsMouse ? Theme.inkP(0.05) : "transparent")
                                        Behavior on color { ColorAnimation { duration: 120 } }
                                        Row {
                                            anchors.left: parent.left; anchors.leftMargin: 10
                                            anchors.right: parent.right; anchors.rightMargin: 12
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 9
                                            Text {
                                                text: "\u{f057e}"   // speaker (name text differentiates devices)
                                                font.family: Theme.iconFont; font.pixelSize: 15
                                                color: outRow.isDefault ? Theme.panel.volFg : Theme.inkP(0.55)
                                                anchors.verticalCenter: parent.verticalCenter
                                            }
                                            Text {
                                                text: cc.outputLabel(outRow.modelData)
                                                font.family: Theme.font; font.pixelSize: 12
                                                font.bold: outRow.isDefault
                                                color: outRow.isDefault ? Theme.panel.text : Theme.inkP(0.75)
                                                elide: Text.ElideRight
                                                width: Math.min(implicitWidth, outRow.width - 60)
                                                anchors.verticalCenter: parent.verticalCenter
                                            }
                                        }
                                        MouseArea {
                                            id: outMA
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: if (outRow.modelData) Pipewire.preferredDefaultAudioSink = outRow.modelData
                                        }
                                    }
                                }
                            }

                            // per-app
                            Rectangle {
                                visible: cc.appProfiles.length > 0
                                width: parent.width; height: 1
                                color: Theme.inkP(0.07)
                            }
                            Column {
                                width: parent.width
                                spacing: 11
                                Repeater {
                                    model: cc.appProfiles
                                    Column {
                                        id: appEntry
                                        required property var modelData
                                        readonly property var group: modelData
                                        readonly property var repNode: cc.nodeById(group.ids[0])
                                        readonly property bool amuted: repNode && repNode.audio ? repNode.audio.muted : false
                                        readonly property string iconName: {
                                            if (group.icon) return group.icon
                                            var e = group.name ? DesktopEntries.heuristicLookup(group.name) : null
                                            return e && e.icon ? e.icon : ""
                                        }
                                        function setVol(v) {
                                            for (var i = 0; i < group.ids.length; i++) {
                                                var n = cc.nodeById(group.ids[i])
                                                if (n && n.audio) { n.audio.muted = false; n.audio.volume = v }
                                            }
                                        }
                                        width: parent.width
                                        spacing: 6

                                        Item {
                                            width: parent.width
                                            height: 26
                                            Row {
                                                anchors.left: parent.left
                                                anchors.right: appPct.left
                                                anchors.rightMargin: 8
                                                anchors.verticalCenter: parent.verticalCenter
                                                spacing: 9
                                                Item {
                                                    width: 20; height: 20
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    Image {
                                                        id: appStreamIcon
                                                        anchors.fill: parent
                                                        sourceSize.width: 64; sourceSize.height: 64
                                                        source: appEntry.iconName ? Quickshell.iconPath(appEntry.iconName, true) : ""
                                                        fillMode: Image.PreserveAspectFit
                                                        smooth: true; mipmap: true
                                                        visible: status === Image.Ready
                                                        opacity: appEntry.amuted ? 0.4 : 1.0
                                                    }
                                                    Text {
                                                        anchors.centerIn: parent
                                                        visible: appStreamIcon.status !== Image.Ready
                                                        text: "\u{f075a}"; font.family: Theme.iconFont; font.pixelSize: 15
                                                        color: Theme.panel.volFg
                                                        opacity: appEntry.amuted ? 0.4 : 1.0
                                                    }
                                                }
                                                Column {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    spacing: 1
                                                    Text {
                                                        text: appEntry.group.name
                                                        font.family: Theme.font; font.pixelSize: 12; font.bold: true
                                                        color: appEntry.amuted ? Theme.inkP(0.45) : Theme.panel.text
                                                        elide: Text.ElideRight
                                                        width: Math.min(implicitWidth, appEntry.width - 90)
                                                    }
                                                    Text {
                                                        visible: !!appEntry.group.media
                                                        text: appEntry.group.media || ""
                                                        font.family: Theme.font; font.pixelSize: 10
                                                        color: Theme.inkP(0.45)
                                                        elide: Text.ElideRight
                                                        width: Math.min(implicitWidth, appEntry.width - 90)
                                                    }
                                                }
                                            }
                                            Text {
                                                id: appPct
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: (appEntry.repNode && appEntry.repNode.audio
                                                       ? Math.round(appEntry.repNode.audio.volume * 100) : 0) + "%"
                                                font.family: Theme.font; font.pixelSize: 12
                                                color: Theme.inkP(0.55)
                                            }
                                        }
                                        MacSlider {
                                            width: parent.width
                                            height: 24
                                            value: appEntry.repNode && appEntry.repNode.audio
                                                   ? (appEntry.amuted ? 0 : appEntry.repNode.audio.volume) : 0
                                            icon: "\u{f057e}"
                                            fillColor: Theme.panel.volFg
                                            onMoved: (v) => appEntry.setVol(v)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    }   // rightCol
                    }   // sectionGrid

                    // ============================ SETTINGS ============================
                    Rectangle {
                        width: parent.width
                        height: 52
                        radius: 18
                        color: setHover.hovered ? Theme.inkP(0.08) : Theme.inkP(0.04)
                        border.width: 1
                        border.color: Theme.inkP(0.06)
                        Behavior on color { ColorAnimation { duration: 120 } }

                        Row {
                            anchors.left: parent.left
                            anchors.leftMargin: 14
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 12
                            Rectangle {
                                width: 30; height: 30; radius: 9
                                anchors.verticalCenter: parent.verticalCenter
                                color: Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.18)
                                Text {
                                    anchors.centerIn: parent
                                    text: "\u{f0493}"
                                    font.family: Theme.iconFont; font.pixelSize: 16
                                    color: Theme.panel.accent
                                }
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1
                                Text {
                                    text: "Settings"
                                    font.family: Theme.font; font.pixelSize: 13; font.bold: true
                                    color: Theme.panel.text
                                }
                                Text {
                                    text: "Customise the bar's look"
                                    font.family: Theme.font; font.pixelSize: 11
                                    color: Theme.inkP(0.45)
                                }
                            }
                        }
                        Text {
                            anchors.right: parent.right
                            anchors.rightMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            text: "\u{f0142}"
                            font.family: Theme.iconFont; font.pixelSize: 18
                            color: Theme.inkP(0.5)
                        }
                        HoverHandler { id: setHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: cc.requestSettings()
                        }
                    }
                }
            }
        }
    }
}
