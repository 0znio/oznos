//
// Quickshell status bar — a faithful clone of the old waybar, with interactive
// popups. The clock (system stats) and backlight (brightness) keep their own
// hover popups; Wi-Fi, Bluetooth, Sound and Battery power-modes are unified into
// a single click-toggle Control Center opened from the gear pill.
//
// Run as its own process:  qs -c bar   (separate from `qs -c wallpaper`).
//
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Services.UPower
import Quickshell.Services.SystemTray
import "."

Scope {
    id: root

    SystemClock { id: sysClock; precision: SystemClock.Minutes }

    // ---- battery (bar display) ----
    readonly property var batt: UPower.displayDevice
    readonly property int battPercent: batt ? Math.round(batt.percentage * 100) : 0
    function battIcon() {
        if (!batt) return "\u{f0079}"
        if (batt.state === UPowerDeviceState.Charging) return "\u{f0083}"
        var lvl = Math.round((root.battPercent / 100) * 9)
        var icons = ["\u{f007a}","\u{f007b}","\u{f007c}","\u{f007d}","\u{f007e}",
                     "\u{f007f}","\u{f0080}","\u{f0081}","\u{f0082}","\u{f0079}"]
        return icons[Math.max(0, Math.min(9, lvl))]
    }

    function launch(cmd) { procRunner.command = ["sh", "-c", cmd]; procRunner.running = true }
    Process { id: procRunner }

    // ---- taskbar icon re-resolution ----
    // When an app is installed mid-session and then opened, its .desktop entry and
    // themed icon land on disk a moment after the window appears, so the first lookup
    // misses and the taskbar shows the generic fallback glyph until a bar restart.
    // Bumping `iconEpoch` for a few seconds after the window list changes forces the
    // taskbar delegates to re-run their DesktopEntries + iconPath lookups, so the real
    // icon appears on its own once it's resolvable.
    property int iconEpoch: 0
    readonly property int toplevelCount: ToplevelManager.toplevels ? ToplevelManager.toplevels.values.length : 0
    onToplevelCountChanged: { iconRetry.ticks = 0; iconRetry.restart() }
    Timer {
        id: iconRetry
        interval: 1500; repeat: true
        property int ticks: 0
        onTriggered: { root.iconEpoch++; if (++ticks >= 8) { ticks = 0; stop() } }
    }

    // ---- disk icon resolver (for apps installed after the bar started) ----
    // DesktopEntries.applications is a *constant* property — Quickshell scans it
    // once at launch and never again — and Qt's icon-theme cache is fixed for the
    // process too. So a freshly-installed app's icon can't be found by the normal
    // lookup until a restart. When a delegate's built-in lookup misses, it asks
    // scripts/resolve-icon.sh to read the .desktop + icon theme fresh off disk and
    // returns an absolute file path, which Image can load directly (bypassing both
    // caches). Results are memoised in `iconOverride` (appId -> path; "" = tried,
    // none found) so each app is resolved at most once.
    property var iconOverride: ({})
    property var _iconQueue: []
    function requestIconResolve(appId) {
        if (!appId) return
        if (iconOverride[appId] !== undefined) return   // already resolved (or empty)
        if (_iconQueue.indexOf(appId) >= 0) return       // already queued
        _iconQueue.push(appId)
        _iconPump()
    }
    function _iconPump() {
        if (iconResolver.running || _iconQueue.length === 0) return
        iconResolver.appId = _iconQueue[0]
        iconResolver._out = ""
        iconResolver.running = true
    }
    Process {
        id: iconResolver
        property string appId: ""
        property string _out: ""
        command: ["bash", Quickshell.env("HOME") + "/.config/quickshell/bar/scripts/resolve-icon.sh", appId]
        stdout: SplitParser { splitMarker: "\n"; onRead: function (l) { iconResolver._out = (l || "").trim() } }
        onRunningChanged: {
            if (running) return
            var m = Object.assign({}, root.iconOverride)
            m[appId] = _out
            root.iconOverride = m
            _iconQueue = _iconQueue.filter(function (x) { return x !== appId })
            _iconPump()
        }
    }
    // helper: absolute-path override as a usable Image source ("" if none yet)
    function iconOverrideSource(appId) {
        var p = iconOverride[appId]
        return p ? "file://" + p : ""
    }

    // ============================ MODULE SYSTEM ============================
    // The bar is data-driven: each module (pill) is a reusable Component, and each
    // zone renders an ordered list of module keys from Settings (Theme.barLeft /
    // barCenter / barRight for horizontal, vbarTop / vbarBottom for vertical). The
    // Settings "Arrange" tab edits those arrays live. Module keys:
    //   logo · dashboard · workspaces · clock · taskbar · traybatt · gear · power
    // A key absent from every zone of an orientation is simply not rendered (hidden).

    // The centred island layout is just left+centre+right concatenated in order.
    readonly property var islandModules:
        (Theme.barLeft || []).concat(Theme.barCenter || [], Theme.barRight || [])

    // Live anchor handles for the two popup-owning modules. Set by the module when it
    // loads (cleared on unload); the popups bind to these so they follow the module
    // wherever it's placed — and simply don't show if the module is hidden.
    property Item clockAnchor: null
    property bool clockHovered: false   // driven by the clock pill (reactive popup trigger)
    property Item gearAnchor: null

    // A module is shown unless it exposes `shown: false` (e.g. the taskbar with no
    // open windows). NB: reading a Loader item's built-in `visible` is unreliable —
    // it latches false while the Loader itself is still hidden — so modules that need
    // to collapse expose an explicit `shown` bool instead.
    // ---- which workspaces the bar shows ----
    //
    // `workspaceCount` is the number of pills you always want present, so the
    // bar keeps a stable width. It was also the ONLY thing shown, which meant a
    // window on workspace 6 — or you standing on workspace 6 — was invisible:
    // the bar said nothing and offered no way back.
    //
    // The list is therefore the fixed 1..N, plus any higher workspace that is
    // occupied or focused. Driven from `hyprctl workspaces -j` rather than
    // Quickshell's workspace model, which reports placeholder ids (`id=-1`) for
    // workspaces it has only seen by name and carries no window counts.
    property var extraWs: []
    readonly property var wsList: {
        var ids = []
        for (var i = 1; i <= Theme.workspaceCount; i++) ids.push(i)
        for (var j = 0; j < extraWs.length; j++)
            if (ids.indexOf(extraWs[j]) === -1) ids.push(extraWs[j])
        ids.sort(function (a, b) { return a - b })
        return ids
    }

    Process {
        id: wsProbe
        command: ["hyprctl", "workspaces", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                var list = []
                try { list = JSON.parse(this.text) } catch (e) { return }
                var out = []
                for (var i = 0; i < list.length; i++) {
                    var w = list[i]
                    // Negative ids are special workspaces (scratchpads); they are
                    // not part of the numbered strip.
                    if (!w || w.id <= Theme.workspaceCount) continue
                    if (w.windows > 0) out.push(w.id)
                }
                var f = Hyprland.focusedWorkspace
                // You can be standing on an empty high workspace — show it, or
                // the bar highlights nothing at all.
                if (f && f.id > Theme.workspaceCount && out.indexOf(f.id) === -1)
                    out.push(f.id)
                out.sort(function (a, b) { return a - b })
                if (JSON.stringify(out) !== JSON.stringify(root.extraWs))
                    root.extraWs = out
            }
        }
    }
    Timer {
        interval: 1500; running: true; repeat: true; triggeredOnStart: true
        onTriggered: wsProbe.running = true
    }
    // Switching workspaces should update the strip immediately, not on the next tick.
    Connections {
        target: Hyprland
        function onFocusedWorkspaceChanged() { wsProbe.running = true }
    }

    function shown(it) { return !!it && (it.shown === undefined ? true : it.shown) }

    function moduleComponent(key) {
        switch (key) {
        case "logo":       return logoComp
        case "dashboard":  return dashComp
        case "workspaces": return wsComp
        case "clock":      return clockComp
        case "taskbar":    return taskbarComp
        case "traybatt":   return traybattComp
        case "gear":       return gearComp
        case "power":      return powerComp
        }
        return null
    }
    function vModuleComponent(key) {
        switch (key) {
        case "logo":       return vLogoComp
        case "dashboard":  return vDashComp
        case "workspaces": return vWsComp
        case "clock":      return vClockComp
        case "taskbar":    return vTaskbarComp
        case "traybatt":   return vTraybattComp
        case "gear":       return vGearComp
        case "power":      return vPowerComp
        }
        return null
    }

    // ---- a small square glyph button used by the vertical side bar ----
    component VBtn: Rectangle {
        property string glyph: ""
        property int pixel: 18
        property color fg: Theme.bar.text
        signal trigger()
        width: 42; height: 42; radius: 13
        anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
        color: vbHover.hovered ? Theme.inkB(0.10) : Theme.bar.bg
        Behavior on color { ColorAnimation { duration: 120 } }
        Text {
            anchors.centerIn: parent
            text: parent.glyph
            font.family: Theme.iconFont; font.pixelSize: parent.pixel; color: parent.fg
            Behavior on color { ColorAnimation { duration: 130 } }
        }
        HoverHandler { id: vbHover }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.trigger() }
    }

    // ---------------- horizontal module components (pills) ----------------
    Component {
        id: logoComp
        Pill {
            hpad: 14; minWidth: Theme.iconPillWidth; interactive: true
            onClicked: appLauncher.open = !appLauncher.open
            Text {
                text: "\u{f08c7}"
                font.family: Theme.iconFont; font.pixelSize: 22
                color: Theme.bar.logoFg
            }
        }
    }
    Component {
        id: dashComp
        Pill {
            hpad: 14; minWidth: Theme.iconPillWidth; interactive: true
            onClicked: sidebar.open = !sidebar.open
            Text {
                text: "\u{f0574}"
                font.family: Theme.iconFont; font.pixelSize: 19
                color: sidebar.open ? Theme.bar.clockFg : Theme.inkB(0.85)
                Behavior on color { ColorAnimation { duration: 130 } }
            }
        }
    }
    Component {
        id: wsComp
        Pill {
            hpad: 5; spacing: 5
            Repeater {
                model: root.wsList
                Rectangle {
                    id: wsBtn
                    required property var modelData
                    readonly property int wsId: modelData
                    readonly property bool active:
                        Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.id === wsId
                    width: Theme.wsWidth; height: Theme.wsSize; radius: Theme.wsRadius
                    color: active ? Theme.bar.wsActive
                           : wsHover.hovered ? Theme.bar.wsHoverBg : Theme.bar.wsInactive
                    Behavior on color { ColorAnimation { duration: 130 } }
                    Text {
                        anchors.centerIn: parent
                        text: wsBtn.wsId
                        font.family: Theme.font; font.bold: true
                        font.pixelSize: wsBtn.active ? Theme.wsActiveFontSize : Theme.wsInactiveFontSize
                        color: wsBtn.active ? Theme.bar.wsActiveFg
                               : wsHover.hovered ? Theme.bar.hoverFg : Theme.bar.wsInactiveFg
                    }
                    HoverHandler { id: wsHover }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Hyprland.dispatch("hl.dsp.focus({workspace = " + wsBtn.wsId + "})")
                    }
                }
            }
        }
    }
    Component {
        id: clockComp
        Pill {
            id: clockPillRoot
            transformOrigin: Item.Center
            scale: hovered ? 1.08 : 1.0
            Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
            // QML auto-nulls `clockAnchor` when this item is destroyed; doing it
            // manually in onDestruction re-evaluated the popup's anchor binding against
            // a half-torn-down item during reload → segfault. So only set on complete.
            Component.onCompleted: root.clockAnchor = clockPillRoot
            // Push hover to a plain root bool: the popup's `requested` can't reactively
            // read `clockAnchor.hovered` because clockAnchor is typed Item (no `hovered`).
            onHoveredChanged: root.clockHovered = hovered
            Text {
                text: "\u{f0954}"
                font.family: Theme.iconFont; font.pixelSize: 17
                color: Theme.bar.clockFg
            }
            Text {
                text: Theme.clock24h ? Qt.formatDateTime(sysClock.date, "ddd, dd MMM - HH:mm")
                                     : Qt.formatDateTime(sysClock.date, "ddd, dd MMM - h:mm AP")
                font.family: Theme.font; font.pixelSize: Theme.fontSize; font.bold: true
                color: Theme.bar.clockFg
            }
        }
    }
    Component {
        id: taskbarComp
        Pill {
            id: taskPill
            hpad: 12; spacing: 13
            property bool shown: taskRep.count > 0
            Repeater {
                id: taskRep
                model: ToplevelManager.toplevels
                Item {
                    required property var modelData
                    width: 24; height: 24
                    readonly property var entry: {
                        root.iconEpoch
                        DesktopEntries.applications.values.length
                        return DesktopEntries.heuristicLookup(modelData.appId)
                    }
                    readonly property string iconName: entry && entry.icon ? entry.icon : ""
                    readonly property string builtinSource: {
                        root.iconEpoch
                        return iconName ? Quickshell.iconPath(iconName, true) : ""
                    }
                    readonly property string iconSource: builtinSource ? builtinSource
                                                         : root.iconOverrideSource(modelData.appId)
                    onIconSourceChanged: if (!iconSource) root.requestIconResolve(modelData.appId)
                    Component.onCompleted: if (!iconSource) root.requestIconResolve(modelData.appId)
                    Image {
                        id: appIcon
                        anchors.fill: parent
                        sourceSize.width: 96; sourceSize.height: 96
                        source: parent.iconSource
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        mipmap: true
                        visible: status === Image.Ready
                        opacity: modelData.activated ? 1.0 : 0.65
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: appIcon.status !== Image.Ready
                        text: "\u{f0413}"
                        font.family: Theme.iconFont; font.pixelSize: 18
                        color: Theme.bar.taskFg
                        opacity: modelData.activated ? 1.0 : 0.65
                    }
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: function (e) {
                            if (e.button === Qt.MiddleButton) modelData.close()
                            else modelData.activate()
                        }
                    }
                }
            }
        }
    }
    Component {
        id: traybattComp
        Pill {
            id: trayBattPill
            hpad: 13; spacing: 10
            Repeater {
                id: trayRep
                model: SystemTray.items
                Item {
                    required property var modelData
                    width: 22; height: 22
                    Image {
                        anchors.fill: parent
                        source: modelData.icon
                        sourceSize.width: 22; sourceSize.height: 22
                        fillMode: Image.PreserveAspectFit
                    }
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: function (e) {
                            if (e.button === Qt.MiddleButton) modelData.secondaryActivate()
                            else modelData.activate()
                        }
                    }
                }
            }
            Rectangle {
                visible: trayRep.count > 0 && root.batt && root.batt.isLaptopBattery
                width: 1; height: 20
                radius: 1
                color: Theme.inkB(0.12)
            }
            Text {
                visible: root.batt && root.batt.isLaptopBattery
                text: root.battIcon()
                font.family: Theme.iconFont; font.pixelSize: 18
                color: Theme.bar.battFg
            }
            Text {
                visible: root.batt && root.batt.isLaptopBattery
                text: root.battPercent + "%"
                font.family: Theme.font; font.pixelSize: Theme.fontSize; font.bold: true
                color: Theme.bar.battFg
            }
        }
    }
    Component {
        id: gearComp
        Pill {
            id: gearPillRoot
            hpad: 14; minWidth: Theme.iconPillWidth; interactive: true
            onClicked: controlCenter.open = !controlCenter.open
            Component.onCompleted: root.gearAnchor = gearPillRoot
            Text {
                text: "\u{f0493}"   // 󰒓 cog
                font.family: Theme.iconFont; font.pixelSize: 19
                color: controlCenter.open ? Theme.bar.accent : Theme.inkB(0.85)
                Behavior on color { ColorAnimation { duration: 130 } }
            }
        }
    }
    Component {
        id: powerComp
        Pill {
            hpad: 14; minWidth: Theme.iconPillWidth; interactive: true
            onClicked: powerMenu.open = !powerMenu.open
            Text {
                text: "\u{f0425}"
                font.family: Theme.iconFont; font.pixelSize: 18
                color: Theme.bar.powerFg
            }
        }
    }

    // ---------------- vertical module components (side bar) ----------------
    Component {
        id: vLogoComp
        VBtn { glyph: "\u{f08c7}"; pixel: 21; fg: Theme.bar.logoFg
               onTrigger: appLauncher.open = !appLauncher.open }
    }
    Component {
        id: vDashComp
        VBtn { glyph: "\u{f0574}"; pixel: 19
               fg: sidebar.open ? Theme.bar.clockFg : Theme.inkB(0.85)
               onTrigger: sidebar.open = !sidebar.open }
    }
    Component {
        id: vWsComp
        Rectangle {   // workspaces capsule
            width: 44; height: wsCol.implicitHeight + 10; radius: 16
            color: Theme.bar.bg
            Column {
                id: wsCol
                anchors.centerIn: parent
                spacing: 5
                Repeater {
                    model: root.wsList
                    Rectangle {
                        id: vws
                        required property var modelData
                        readonly property int wsId: modelData
                        readonly property bool active:
                            Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.id === wsId
                        width: 34; height: 30; radius: 10
                        color: active ? Theme.bar.wsActive
                               : vwsHover.hovered ? Theme.bar.wsHoverBg : Theme.bar.wsInactive
                        Behavior on color { ColorAnimation { duration: 130 } }
                        Text {
                            anchors.centerIn: parent
                            text: vws.wsId
                            font.family: Theme.font; font.bold: true
                            font.pixelSize: vws.active ? Theme.wsActiveFontSize : Theme.wsInactiveFontSize
                            color: vws.active ? Theme.bar.wsActiveFg
                                   : vwsHover.hovered ? Theme.bar.hoverFg : Theme.bar.wsInactiveFg
                        }
                        HoverHandler { id: vwsHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Hyprland.dispatch("hl.dsp.focus({workspace = " + vws.wsId + "})")
                        }
                    }
                }
            }
        }
    }
    Component {
        id: vTaskbarComp
        Column {
            id: vTaskCol
            spacing: 8
            property bool shown: vTaskRep.count > 0
            Repeater {
                id: vTaskRep
                model: ToplevelManager.toplevels
                Item {
                    required property var modelData
                    width: 30; height: 30
                    anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
                    readonly property var entry: {
                        root.iconEpoch
                        DesktopEntries.applications.values.length
                        return DesktopEntries.heuristicLookup(modelData.appId)
                    }
                    readonly property string iconName: entry && entry.icon ? entry.icon : ""
                    readonly property string builtinSource: {
                        root.iconEpoch
                        return iconName ? Quickshell.iconPath(iconName, true) : ""
                    }
                    readonly property string iconSource: builtinSource ? builtinSource
                                                         : root.iconOverrideSource(modelData.appId)
                    onIconSourceChanged: if (!iconSource) root.requestIconResolve(modelData.appId)
                    Component.onCompleted: if (!iconSource) root.requestIconResolve(modelData.appId)
                    Image {
                        id: vtaskIcon
                        anchors.centerIn: parent
                        width: 22; height: 22
                        sourceSize.width: 88; sourceSize.height: 88
                        source: parent.iconSource
                        fillMode: Image.PreserveAspectFit
                        smooth: true; mipmap: true
                        visible: status === Image.Ready
                        opacity: modelData.activated ? 1.0 : 0.6
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: vtaskIcon.status !== Image.Ready
                        text: "\u{f0413}"
                        font.family: Theme.iconFont; font.pixelSize: 16
                        color: Theme.bar.taskFg
                        opacity: modelData.activated ? 1.0 : 0.6
                    }
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: (e) => e.button === Qt.MiddleButton
                                   ? modelData.close() : modelData.activate()
                    }
                }
            }
            Rectangle {   // hairline under the open-windows list
                anchors.horizontalCenter: parent.horizontalCenter
                width: 22; height: 1; color: Theme.inkB(0.12)
            }
        }
    }
    Component {
        id: vTraybattComp
        Column {
            id: vTrayCol
            spacing: 8
            property bool shown: vTrayRep.count > 0 || (root.batt && root.batt.isLaptopBattery)
            Repeater {
                id: vTrayRep
                model: SystemTray.items
                Item {
                    required property var modelData
                    width: 30; height: 30
                    anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
                    Image {
                        anchors.centerIn: parent
                        width: 20; height: 20
                        source: modelData.icon
                        sourceSize.width: 20; sourceSize.height: 20
                        fillMode: Image.PreserveAspectFit
                    }
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: (e) => e.button === Qt.MiddleButton
                                   ? modelData.secondaryActivate() : modelData.activate()
                    }
                }
            }
            Column {   // battery
                visible: root.batt && root.batt.isLaptopBattery
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: -1
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.battIcon()
                    font.family: Theme.iconFont; font.pixelSize: 17; color: Theme.bar.battFg
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.battPercent + "%"
                    font.family: Theme.font; font.pixelSize: 10; font.bold: true; color: Theme.bar.battFg
                }
            }
        }
    }
    Component {
        id: vClockComp
        Rectangle {   // clock
            width: 44; height: Theme.clock24h ? 42 : 50; radius: 14
            color: Theme.bar.bg
            Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            Column {
                anchors.centerIn: parent
                spacing: -3
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: { var d = sysClock.date
                            if (Theme.clock24h) return Qt.formatDateTime(d, "HH")
                            var h = d.getHours() % 12; if (h === 0) h = 12
                            return (h < 10 ? "0" : "") + h }
                    font.family: Theme.font; font.pixelSize: 16; font.bold: true; color: Theme.bar.clockFg
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatDateTime(sysClock.date, "mm")
                    font.family: Theme.font; font.pixelSize: 16; font.bold: true
                    color: Qt.rgba(Theme.bar.clockFg.r, Theme.bar.clockFg.g, Theme.bar.clockFg.b, 0.55)
                }
                Text {   // AM/PM — only in 12-hour mode
                    visible: !Theme.clock24h
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: sysClock.date.getHours() < 12 ? "AM" : "PM"
                    font.family: Theme.font; font.pixelSize: 9; font.bold: true
                    topPadding: 2
                    color: Qt.rgba(Theme.bar.clockFg.r, Theme.bar.clockFg.g, Theme.bar.clockFg.b, 0.75)
                }
            }
        }
    }
    Component {
        id: vGearComp
        VBtn { glyph: "\u{f0493}"; pixel: 18
               fg: controlCenter.open ? Theme.bar.accent : Theme.inkB(0.85)
               onTrigger: controlCenter.open = !controlCenter.open }
    }
    Component {
        id: vPowerComp
        VBtn { glyph: "\u{f0425}"; pixel: 17; fg: Theme.bar.powerFg
               onTrigger: powerMenu.open = !powerMenu.open }
    }

    // The horizontal top bar — used by the spread and island layouts. The vertical
    // side-bar layouts use a separate window (vbar) below.
    PanelWindow {
        id: bar
        visible: !Theme.vertical
        // top or bottom edge, full width — driven by the Bar-position setting.
        anchors { top: !Theme.atBottom; bottom: Theme.atBottom; left: true; right: true }
        implicitHeight: Theme.barHeight
        exclusiveZone: Theme.barHeight
        color: "transparent"

        // All module groups live inside barBody. The bar is data-driven: each zone is a
        // Repeater over an ordered list of module keys (Theme.barLeft/Center/Right),
        // rendered through Loaders from the root-level module Components. The Settings
        // "Arrange" tab edits those lists live.
        Item {
        id: barBody
        anchors.fill: parent

        // true when the horizontal bar is docked at the bottom edge — flips every
        // group's vertical anchor from top to bottom.
        readonly property bool atBot: Theme.atBottom

        // A faint unifying backdrop behind the centred cluster (island layout only),
        // so the modules read as a single floating island.
        Rectangle {
            id: islandBg
            visible: Theme.barLayout === "island"
            anchors.top: barBody.atBot ? undefined : parent.top
            anchors.bottom: barBody.atBot ? parent.bottom : undefined
            anchors.topMargin: Theme.topMargin - 4
            anchors.bottomMargin: Theme.topMargin - 4
            anchors.horizontalCenter: parent.horizontalCenter
            width: islandRow.width + 24
            height: Theme.pillHeight + 8
            radius: Theme.pillRadius + 6
            color: Qt.rgba(0, 0, 0, 0.28)
            border.width: 1
            border.color: Theme.inkB(0.07)
        }

        // ===================== ISLAND =====================
        // One centred row = left + centre + right concatenated in order.
        Row {
            id: islandRow
            visible: Theme.barLayout === "island"
            anchors.top: barBody.atBot ? undefined : parent.top
            anchors.bottom: barBody.atBot ? parent.bottom : undefined
            anchors.topMargin: Theme.topMargin
            anchors.bottomMargin: Theme.topMargin
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 7
            Repeater {
                model: Theme.barLayout === "island" ? root.islandModules : []
                Loader {
                    sourceComponent: root.moduleComponent(modelData)
                    visible: status === Loader.Ready && root.shown(item)
                    width:  root.shown(item) ? item.implicitWidth  : 0
                    height: item ? item.implicitHeight : 0
                }
            }
        }

        // ===================== SPREAD =====================
        Row {
            id: leftGroup
            visible: Theme.barLayout !== "island"
            anchors.left: parent.left
            anchors.leftMargin: 15
            anchors.top: barBody.atBot ? undefined : parent.top
            anchors.bottom: barBody.atBot ? parent.bottom : undefined
            anchors.topMargin: Theme.topMargin
            anchors.bottomMargin: Theme.topMargin
            spacing: 5
            Repeater {
                model: Theme.barLayout === "spread" ? Theme.barLeft : []
                Loader {
                    sourceComponent: root.moduleComponent(modelData)
                    visible: status === Loader.Ready && root.shown(item)
                    width:  root.shown(item) ? item.implicitWidth  : 0
                    height: item ? item.implicitHeight : 0
                }
            }
        }
        Row {
            id: centerGroup
            visible: Theme.barLayout !== "island"
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: barBody.atBot ? undefined : parent.top
            anchors.bottom: barBody.atBot ? parent.bottom : undefined
            anchors.topMargin: Theme.topMargin
            anchors.bottomMargin: Theme.topMargin
            spacing: 5
            Repeater {
                model: Theme.barLayout === "spread" ? Theme.barCenter : []
                Loader {
                    sourceComponent: root.moduleComponent(modelData)
                    visible: status === Loader.Ready && root.shown(item)
                    width:  root.shown(item) ? item.implicitWidth  : 0
                    height: item ? item.implicitHeight : 0
                }
            }
        }
        Row {
            id: rightGroup
            visible: Theme.barLayout !== "island"
            anchors.right: parent.right
            anchors.rightMargin: 15
            anchors.top: barBody.atBot ? undefined : parent.top
            anchors.bottom: barBody.atBot ? parent.bottom : undefined
            anchors.topMargin: Theme.topMargin
            anchors.bottomMargin: Theme.topMargin
            spacing: 5
            Repeater {
                model: Theme.barLayout === "spread" ? Theme.barRight : []
                Loader {
                    sourceComponent: root.moduleComponent(modelData)
                    visible: status === Loader.Ready && root.shown(item)
                    width:  root.shown(item) ? item.implicitWidth  : 0
                    height: item ? item.implicitHeight : 0
                }
            }
        }
        }   // barBody

        // ===================== POPUPS (hover) =====================

        // ---- Clock → system monitor ----
        //
        // Two deliberately different treatments, matching two different kinds
        // of data. CPU / memory / disk always exist and are always three, so
        // they get rings. GPUs are a list of unknown length — a hybrid laptop
        // has two, and the interesting one is usually the integrated chip
        // doing the compositing rather than the discrete card idling at 0% —
        // so they get horizontal meters, which absorb any count.
        BarPopup {
            id: statsPopup
            anchorItem: root.clockAnchor
            requested: root.clockAnchor ? root.clockHovered : false
            cardW: 400
            cardH: statsCol.implicitHeight + 36

            // Fixed hues, not Theme accents. Every theme colour derives from the
            // one user accent, so the whole card used to come out in a single
            // green with nothing distinguishable from anything else.
            readonly property var gpuPalette: ["#ff6b5e", "#35d0ce", "#c084fc", "#ffa94d"]

            // Temperature stays quiet until it is worth looking at.
            function tempColor(t) {
                if (t >= 85) return "#ff5f56"
                if (t >= 70) return "#f0b429"
                return Theme.inkB(0.52)
            }
            function tempText(t) { return t < 0 ? "" : Math.round(t) + "\u00b0" }

            function fmtUptime(sec) {
                if (sec <= 0) return ""
                var d = Math.floor(sec / 86400)
                var h = Math.floor((sec % 86400) / 3600)
                var m = Math.floor((sec % 3600) / 60)
                if (d > 0) return "up " + d + "d " + h + "h"
                if (h > 0) return "up " + h + "h " + m + "m"
                return "up " + m + "m"
            }

            Column {
                id: statsCol
                width: parent.width
                spacing: 14

                Item {
                    width: parent.width
                    height: 20
                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: "System Monitor"
                        font.family: Theme.font; font.pixelSize: 14; font.bold: true
                        color: Theme.bar.text
                    }
                    Text {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: statsPopup.fmtUptime(SysStats.uptime)
                        font.family: Theme.font; font.pixelSize: 10
                        color: Theme.inkB(0.38)
                    }
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 14

                    CircularProgress {
                        value: SysStats.cpuPct
                        ringColor: "#5aa7ff"
                        title: "CPU"
                        chip: statsPopup.tempText(SysStats.cpuTemp)
                        chipColor: statsPopup.tempColor(SysStats.cpuTemp)
                        caption: SysStats.cpuModel !== ""
                            ? SysStats.cpuModel
                            : SysStats.cpuCores + " threads"
                    }
                    CircularProgress {
                        value: SysStats.ramPct
                        ringColor: "#b76ff1"
                        title: "Memory"
                        caption: SysStats.ramUsedGB.toFixed(1) + " / "
                               + SysStats.ramTotalGB.toFixed(1) + " GB"
                    }
                    CircularProgress {
                        value: SysStats.diskPct
                        ringColor: "#f0b429"
                        title: "Disk"
                        caption: Math.round(SysStats.diskUsedGB) + " / "
                               + Math.round(SysStats.diskTotalGB) + " GB"
                    }
                }

                // ---- Graphics: one meter per DRM card ----
                Column {
                    width: parent.width
                    spacing: 16
                    visible: SysStats.gpus.length > 0

                    Rectangle {
                        width: parent.width; height: 1
                        color: Theme.bar.popupInset
                    }

                    Repeater {
                        model: SysStats.gpus
                        StatRow {
                            width: statsCol.width
                            icon: "\u{f08ae}"
                            label: modelData.label
                            // Which card actually drives the desktop is the
                            // single most useful fact on a two-GPU machine.
                            chip: modelData.kind === "igpu" ? "iGPU"
                                : modelData.kind === "dgpu" ? "dGPU" : ""
                            badge: statsPopup.tempText(modelData.temp)
                            badgeColor: statsPopup.tempColor(modelData.temp)
                            tint: statsPopup.gpuPalette[index % statsPopup.gpuPalette.length]
                            value: modelData.pct
                            // i915/xe expose no busy counter; a dash is honest,
                            // a confident 0% is not.
                            hasValue: modelData.hasUtil
                            detailLeft: modelData.name
                            // Naming the pool matters: an APU's figure is
                            // borrowed system RAM, not dedicated VRAM.
                            detailRight: modelData.hasMem
                                ? modelData.memUsedGB.toFixed(1) + " / "
                                  + modelData.memTotalGB.toFixed(1) + " GB "
                                  + modelData.memKind
                                : ""
                        }
                    }
                }
            }
        }

    }

    // Notification toasts — their own overlay window so they float above
    // everything without the bar having to reserve space for them.
    NotificationToasts { }

    // ============================ VERTICAL SIDE BAR ============================
    // Used by the sidebar-left / sidebar-right layouts. A separate window so it can
    // set ONLY implicitWidth — the height then comes purely from the top+bottom
    // anchors, which is the clean way to get a full-height side strip (setting both
    // implicit dimensions on one window collapses the vertical layout).
    PanelWindow {
        id: vbar
        visible: Theme.vertical
        readonly property bool onRight: Theme.barLayout === "sidebar-right"
        anchors { top: true; bottom: true; left: !vbar.onRight; right: vbar.onRight }
        implicitWidth: Theme.barWidth
        exclusiveZone: Theme.barWidth
        color: "transparent"

        // cohesive full-height translucent panel (the "control bar")
        Rectangle {
            id: vPanel
            anchors.fill: parent
            anchors.topMargin: Theme.topMargin
            anchors.bottomMargin: Theme.topMargin
            anchors.leftMargin: vbar.onRight ? 0 : 5
            anchors.rightMargin: vbar.onRight ? 5 : 0
            radius: 22
            color: Qt.rgba(0.11, 0.11, 0.13, 0.92)
            border.width: 1
            border.color: Theme.inkB(0.07)
        }

        // ---- top cluster — data-driven from Theme.vbarTop ----
        Column {
            id: vTop
            anchors.top: vPanel.top
            anchors.topMargin: 12
            anchors.horizontalCenter: vPanel.horizontalCenter
            spacing: 8
            Repeater {
                model: Theme.vertical ? Theme.vbarTop : []
                Loader {
                    anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
                    sourceComponent: root.vModuleComponent(modelData)
                    visible: status === Loader.Ready && root.shown(item)
                    width:  item ? item.implicitWidth  : 0
                    height: root.shown(item) ? item.implicitHeight : 0
                }
            }
        }

        // ---- bottom cluster — data-driven from Theme.vbarBottom ----
        Column {
            id: vBot
            anchors.bottom: vPanel.bottom
            anchors.bottomMargin: 12
            anchors.horizontalCenter: vPanel.horizontalCenter
            spacing: 8
            Repeater {
                model: Theme.vertical ? Theme.vbarBottom : []
                Loader {
                    anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
                    sourceComponent: root.vModuleComponent(modelData)
                    visible: status === Loader.Ready && root.shown(item)
                    width:  item ? item.implicitWidth  : 0
                    height: root.shown(item) ? item.implicitHeight : 0
                }
            }
        }
    }

    // ---- Control Center (click-toggle, layer-shell) ----
    ControlCenter {
        id: controlCenter
        anchorItem: root.gearAnchor
        onRequestSettings: { controlCenter.open = false; settingsApp.open = true }
    }

    // ---- Quickshell launchers (replace the rofi appmenu/powermenu/help) ----
    AppLauncher { id: appLauncher }
    PowerMenu   { id: powerMenu }
    Keybindings { id: keybindings }
    ScreenshotTool { id: screenshot }

    // ---- Left-edge dashboard sidebar ----
    Sidebar {
        id: sidebar
        onRequestSettings: { sidebar.open = false; settingsApp.open = true; settingsApp.goSection("ai") }
        onRequestScreenshot: root.aiScreenshot()
    }

    // ---- AI region screenshot ----
    // Order matters: slurp only maps its overlay while the sidebar (an exclusive-
    // keyboard layer surface) is STILL open — mapping it after the sidebar unmaps
    // hits a Hyprland seat-state quirk and silently fails. So we:
    //   1. launch the capture via `hyprctl dispatch exec` (Hyprland spawns it like a
    //      keybind — slurp won't map when spawned from Quickshell's own session),
    //      while the sidebar is open → slurp maps its overlay on top,
    //   2. close the sidebar a beat later → its card slides away, slurp keeps its grab
    //      on a now-clear screen,
    //   3. the script reports back over IPC (done) → reopen the sidebar + attach.
    property string aiShotOut: ""
    property bool aiShotBusy: false
    readonly property string aiShotScript: Quickshell.env("HOME") + "/.config/quickshell/bar/scripts/ai-screenshot.sh"

    Process { id: aiShotProc }
    Timer {
        id: aiHideTimer; interval: 450          // give slurp time to map before the sidebar goes
        onTriggered: sidebar.open = false
    }
    Timer {
        id: aiAttachDelay; interval: 240        // let the sidebar finish re-mapping first
        onTriggered: sidebar.addAiAttachment("image", root.aiShotOut, "screenshot.png")
    }
    // safety: if the script never reports back (crash / ipc failure), don't get stuck
    Timer {
        id: aiShotSafety; interval: 300000
        onTriggered: { root.aiShotBusy = false; sidebar.open = true }
    }
    IpcHandler {
        target: "aishot"
        function done(path: string): void {
            aiShotSafety.stop()
            root.aiShotBusy = false
            sidebar.open = true                 // restore the sidebar (success or cancel)
            if (path && path.length > 0) { root.aiShotOut = path; aiAttachDelay.restart() }
        }
    }
    function aiScreenshot() {
        if (aiShotBusy) return
        aiShotBusy = true
        aiShotProc.command = ["hyprctl", "dispatch", "hl.dsp.exec_cmd(\"bash " + root.aiShotScript + "\")"]
        aiShotProc.running = true               // slurp launches now, sidebar still open
        aiHideTimer.restart()                   // …then close the sidebar
        aiShotSafety.restart()
    }

    // ---- Settings app (opened from the Control Center) ----
    SettingsApp { id: settingsApp }

    // Hyprland global shortcuts. Bound in keybindings.conf via:
    //   bind = SUPER, space,     global, quickshell:toggleControlCenter
    //   bind = SUPER, A,         global, quickshell:appLauncher
    //   bind = SUPER, Backspace, global, quickshell:powerMenu
    //   bind = SUPER, H,         global, quickshell:keybindings
    GlobalShortcut {
        name: "toggleControlCenter"
        description: "Toggle the Control Center"
        onPressed: controlCenter.open = !controlCenter.open
    }
    GlobalShortcut {
        name: "appLauncher"
        description: "Open the application launcher"
        onPressed: appLauncher.open = !appLauncher.open
    }
    GlobalShortcut {
        name: "powerMenu"
        description: "Open the power menu"
        onPressed: powerMenu.open = !powerMenu.open
    }
    GlobalShortcut {
        name: "keybindings"
        description: "Open the keybindings cheat-sheet"
        onPressed: keybindings.open = !keybindings.open
    }
    GlobalShortcut {
        name: "sidebar"
        description: "Toggle the dashboard sidebar"
        onPressed: sidebar.open = !sidebar.open
    }
    GlobalShortcut {
        name: "notifications"
        description: "Open the notification centre"
        // Opens the sidebar straight onto Alerts rather than toggling blind —
        // if it is already showing something else, switch to Alerts instead of
        // closing the panel the user just asked to read.
        onPressed: {
            if (sidebar.open && sidebar.tab === "notif") sidebar.open = false
            else { sidebar.tab = "notif"; sidebar.open = true }
        }
    }
    GlobalShortcut {
        name: "settings"
        description: "Open the bar settings"
        onPressed: settingsApp.open = !settingsApp.open
    }
    GlobalShortcut {
        name: "screenshot"
        description: "Open the screenshot tool"
        onPressed: screenshot.begin()
    }
}
