//
// SettingsApp — a full settings surface for the bar.
//
// Same launcher family as AppLauncher/PowerMenu (dim+blur scrim, centred glass
// card, scale/fade in, Esc / outside-click closes). A left nav rail switches
// between Layout / Colours / Typography; every control writes straight to the
// persisted `Settings` singleton, so the bar restyles live behind the scrim.
//
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import "."

PanelWindow {
    id: w

    property bool open: false
    property string query: ""

    // Search index. Hand-maintained rather than scraped from the pages: the
    // controls are plain QML with no shared metadata to walk, and the useful
    // search terms are the ones nobody put in a label — "dpms" for screen-off,
    // "wallpaper" for the lock background, "font" for typography.
    readonly property var searchIndex: [
        { s: 0, name: "Bar layout",          hint: "Spread, island or vertical sidebar", k: "position edge top bottom island spread vertical" },
        { s: 0, name: "Workspaces",          hint: "How many the bar shows",             k: "count number" },
        { s: 0, name: "Arrange modules",     hint: "Drag modules between zones",         k: "move hide reorder clock taskbar tray battery logo gear power" },
        { s: 1, name: "Theme",               hint: "14 palettes, applied everywhere",    k: "dark light catppuccin gruvbox nord dracula tokyo everforest rose pine decay monochrome" },
        { s: 1, name: "Per-surface themes",  hint: "Different theme per surface",        k: "bar panel settings lock notification terminal kitty" },
        { s: 1, name: "Window borders",      hint: "Focused and unfocused colour, size", k: "border frame focus thickness hyprland" },
        { s: 2, name: "Palette",             hint: "Override any colour by hand",        k: "colour color accent hue surface text module workspace terminal selection cursor" },
        { s: 3, name: "Font",                hint: "Family and size",                    k: "typography typeface text size" },
        { s: 4, name: "Lock timeout",        hint: "Idle time before locking",           k: "idle hypridle minutes away" },
        { s: 4, name: "Screen off",          hint: "Blank the display when idle",        k: "dpms display sleep blank monitor" },
        { s: 4, name: "Suspend",             hint: "Sleep the machine when idle",        k: "idle suspend sleep power" },
        { s: 4, name: "Media aware",         hint: "Stay awake while media plays",       k: "video playing inhibit" },
        { s: 5, name: "Lock wallpaper",      hint: "Background and blur on hyprlock",    k: "lockscreen image blur background" },
        { s: 6, name: "AI providers",        hint: "Ollama, OpenAI, Anthropic keys",     k: "llm model api key chat assistant" },
        { s: 6, name: "Web search",          hint: "Search provider for the assistant",  k: "tavily serper brave firecrawl" },
        { s: 6, name: "Tool permissions",    hint: "Manual or automatic tool runs",      k: "auto approve shell commands" },
        { s: 7, name: "Memory",              hint: "What the assistant remembers",       k: "recall embeddings facts store" },
        { s: 8, name: "Default apps",        hint: "Terminal, browser, file manager",    k: "keybind launch editor" }
    ]

    function searchResults() {
        var q = query.trim().toLowerCase()
        if (!q.length) return []
        var out = []
        for (var i = 0; i < searchIndex.length; i++) {
            var e = searchIndex[i]
            var hay = (e.name + " " + e.hint + " " + e.k + " "
                       + sections[e.s].name + " " + sections[e.s].group).toLowerCase()
            if (hay.indexOf(q) !== -1) out.push(e)
        }
        return out
    }
    property int section: 0   // index into `sections` below

    // The seventeen semantic slots, in the order they compose: surfaces first
    // (back to front), then the foreground ramp, then the hues. `head` entries
    // are group labels, not colours.
    readonly property var paletteSlots: [
        { head: "Surfaces" },
        { slot: "base",    label: "Background" },
        { slot: "mantle",  label: "Deep background" },
        { slot: "surface", label: "Panels & pills" },
        { slot: "overlay", label: "Borders & dividers" },
        { head: "Text" },
        { slot: "text",    label: "Primary" },
        { slot: "subtext", label: "Secondary" },
        { slot: "muted",   label: "Muted" },
        // Both are derived rather than taken from a slot — active text is a
        // computed contrast against whatever the active-workspace background
        // ended up being, inactive text follows `subtext` — so neither could be
        // reached by editing a palette slot.
        { slot: "wsActiveFg",   label: "Workspace \u00b7 active text" },
        { slot: "wsInactiveFg", label: "Workspace \u00b7 inactive text" },
        { head: "Accent" },
        { slot: "accent",  label: "Accent" },
        { head: "Hues" },
        { slot: "red",     label: "Red \u00b7 power, errors" },
        { slot: "green",   label: "Green \u00b7 clock, battery" },
        { slot: "yellow",  label: "Yellow \u00b7 volume" },
        { slot: "blue",    label: "Blue \u00b7 bluetooth, taskbar" },
        { slot: "magenta", label: "Magenta \u00b7 keybinds" },
        { slot: "cyan",    label: "Cyan \u00b7 wi-fi" },
        { slot: "orange",  label: "Orange \u00b7 brightness" },
        // Each module defaults to one of the hues above, but eleven modules
        // share seven hues — so pinning a module here is the only way to move
        // it on its own. Set one and it stops following its hue entirely.
        { head: "Modules" },
        { slot: "clockFg",   label: "Clock" },
        { slot: "battFg",    label: "Battery" },
        { slot: "wifiFg",    label: "Wi-Fi" },
        { slot: "btFg",      label: "Bluetooth" },
        { slot: "hotspotFg", label: "Hotspot" },
        { slot: "volFg",     label: "Volume" },
        { slot: "brightFg",  label: "Brightness" },
        { slot: "powerFg",   label: "Power" },
        { slot: "taskFg",    label: "Taskbar" },
        { slot: "netFg",     label: "Keybind accent" },
        { slot: "logoFg",    label: "Logo" },
        { slot: "wsActive",   label: "Workspace \u00b7 active" },
        { slot: "wsInactive", label: "Workspace \u00b7 inactive" },
        // kitty only. Deliberately neutral by default — tying the terminal's
        // highlight to the bar accent recoloured it without anyone asking.
        { head: "Terminal" },
        { slot: "termSelectionBg", label: "Selection background" },
        { slot: "termSelectionFg", label: "Selection text" },
        { slot: "termCursor",      label: "Cursor" }
    ]

    // What a slot falls back to when it is not pinned. Palette slots come
    // straight from the theme; module slots have to be derived, or the picker
    // would open on black for every one of them.
    function slotDefault(slot) {
        var t = Themes.byId(Settings.theme)
        if (t[slot] !== undefined) return t[slot]
        var d = Theme.derive(t)
        return d[slot] !== undefined ? String(d[slot]) : "#000000"
    }

    // How many slots the user has pinned by hand, for the "N overridden" hint.
    readonly property int overrideCount: {
        var o = Settings.paletteOverrides || ({})
        var n = 0
        for (var k in o) if (o[k]) n++
        return n
    }
    readonly property color ink: Qt.rgba(0.07, 0.07, 0.09, 1)

    // Grouped so the sidebar reads as four concerns rather than eight loose tabs.
    // "Arrange" and "Layout" used to be separate and were the main source of
    // "which tab is that in?" — they are one decision (what the bar looks like
    // and what is on it) and are now one section.
    readonly property var sections: [
        { group: "The bar",   name: "Bar",          glyph: "\u{f0578}" },
        { group: "The bar",   name: "Themes",       glyph: "\u{f03d8}" },
        { group: "The bar",   name: "Palette",      glyph: "\u{f0e70}" },
        { group: "The bar",   name: "Typography",   glyph: "\u{f0278}" },
        { group: "Desktop",   name: "Idle & Sleep", glyph: "\u{f04b2}" },
        { group: "Desktop",   name: "Lock Screen",  glyph: "\u{f033e}" },
        { group: "Assistant", name: "AI",           glyph: "\u{f06a9}" },
        { group: "Assistant", name: "Memory",       glyph: "\u{f035b}" },
        { group: "System",    name: "Default Apps", glyph: "\u{f003b}" }
    ]

    // jump straight to a section by key (used by the sidebar's AI tab "Open Settings")
    function goSection(key) {
        var map = { "bar": 0, "arrange": 0, "layout": 0,
                    "themes": 1, "theme": 1,
                    "palette": 2, "colours": 2, "colors": 2,
                    "typography": 3,
                    "idle": 4, "sleep": 4, "lock": 5, "lockscreen": 5,
                    "ai": 6, "memory": 7, "apps": 8, "defaultapps": 8 }
        if (map[key] !== undefined) w.section = map[key]
    }

    // ---- Default apps: what's installed is detected LIVE (never hardcoded) by
    //      scanning .desktop files each time the tab is shown, so newly-installed
    //      apps always appear. `appInfo` holds the parsed detect output.
    property var appInfo: ({ current: {}, terminal: [], browser: [], fileManager: [] })
    function detectApps() { appDetectProc.running = true }
    function applyApps()  { appsApplyTimer.restart() }
    // effective command for a role — the value live in keybindings.conf (kept in
    // sync with the saved choice by apply). Reads w.appInfo so it stays reactive.
    function appCurrent(role) {
        return (w.appInfo.current && w.appInfo.current[role]) || ""
    }
    // optimistic local update so the highlight moves instantly on click; apply +
    // re-detect then confirm it against keybindings.conf.
    function appPick(role, settingKey, cmd) {
        w.setVal(settingKey, cmd)
        var info = {}
        for (var k in w.appInfo) info[k] = w.appInfo[k]
        info.current = Object.assign({}, w.appInfo.current || {})
        info.current[role] = cmd
        w.appInfo = info
        w.applyApps()
    }
    Process {
        id: appDetectProc
        command: ["bash", Quickshell.env("HOME") + "/.config/hypr/scripts/default-apps.sh", "detect"]
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function (line) {
                var s = (line || "").trim()
                if (!s.length) return
                try { w.appInfo = JSON.parse(s) }
                catch (e) { console.log("[settings] default-apps detect parse failed:", e) }
            }
        }
    }
    Timer { id: appsApplyTimer; interval: 250; onTriggered: appsApplyProc.running = true }
    Process {
        id: appsApplyProc
        command: ["bash", Quickshell.env("HOME") + "/.config/hypr/scripts/default-apps.sh", "apply"]
        // re-read keybindings.conf once applied so the tab reflects the real state
        onRunningChanged: if (!running) w.detectApps()
    }

    // ---- AI provider editing — backed by a ListModel so editing one field doesn't
    //      reassign Settings.aiProviders and rebuild every delegate (which would steal
    //      focus mid-edit / interrupt the Test click). We persist to the var array on
    //      each change, guarding the Settings change-signal against our own writes.
    ListModel { id: aiModel }
    property bool _aiSync: false

    function aiLoad() {
        w._aiSync = true
        aiModel.clear()
        var a = Settings.aiProviders || []
        for (var i = 0; i < a.length; i++) {
            var p = a[i]
            aiModel.append({ name: p.name || "", kind: p.kind || "openai",
                             endpoint: p.endpoint || "", apiKey: p.apiKey || "",
                             modelId: p.model || "" })
        }
        w._aiSync = false
    }
    function aiPersist() {
        var a = []
        for (var i = 0; i < aiModel.count; i++) {
            var m = aiModel.get(i)
            a.push({ name: m.name, kind: m.kind, endpoint: m.endpoint,
                     apiKey: m.apiKey, model: m.modelId })
        }
        w._aiSync = true
        Settings.aiProviders = a
        Settings.save()
        w._aiSync = false
    }
    function aiSet(index, role, value) {
        if (index < 0 || index >= aiModel.count) return
        aiModel.setProperty(index, role, value)
        aiPersist()
    }
    function aiAdd() {
        aiModel.append({ name: "New provider", kind: "openai",
                         endpoint: "https://api.openai.com/v1", apiKey: "", modelId: "" })
        aiPersist()
    }
    function aiRemove(index) {
        if (index < 0 || index >= aiModel.count) return
        var nm = aiModel.get(index).name
        aiModel.remove(index)
        aiPersist()
        if (AiService.secretsExists) AiService.removeSecret("provider", nm)
    }
    Component.onCompleted: aiLoad()
    // refresh per-tab data whenever a tab is shown
    onSectionChanged: {
        if (w.section === 7) AiService.listMemories()
        else if (w.section === 8) w.detectApps()
    }
    Connections {
        target: Settings
        function onAiProvidersChanged() { if (!w._aiSync) w.aiLoad() }
    }
    // when the store is first created, the agent migrates plaintext keys into it —
    // clear them from settings.json so they no longer live there in plain text
    Connections {
        target: AiService
        function onSecretsMigrated(names) {
            for (var i = 0; i < aiModel.count; i++) aiModel.setProperty(i, "apiKey", "")
            w.aiPersist()
            Settings.aiTavilyKey = ""
            Settings.aiSearchKeys = ({})
            Settings.save()
        }
        function onSecretsUnlockedChanged() { if (AiService.secretsUnlocked) secPass.text = "" }
    }
    // action for the Security card's passphrase field/button (create store or unlock)
    function aiSecretGo() {
        if (AiService.secretsUnlocked || secPass.text.length === 0) return
        if (AiService.secretsExists) AiService.unlockSecrets(secPass.text)
        else AiService.createStore(secPass.text)
    }
    readonly property var fontChoices: [
        "SF Pro Text", "JetBrainsMono Nerd Font", "Inter", "Cantarell",
        "Noto Sans", "Ubuntu", "DejaVu Sans", "Fira Sans"
    ]

    function setColor(key, hex) { Settings[key] = hex; Settings.save() }

    // Quickshell repaints itself from Theme bindings, but hyprlock, Hyprland's
    // window borders, kitty and the GTK/Qt toolkits each read their own files.
    // theme-export.py regenerates all of them from settings.json, so one theme
    // choice reaches the whole desktop instead of stopping at the shell.
    // Debounced on purpose. Settings.save() writes settings.json asynchronously,
    // so firing the exporter in the same tick had it read the PREVIOUS file and
    // regenerate the old colours — the border pickers appeared to do nothing.
    // The delay also coalesces the stream of changes a colour picker emits while
    // you drag, instead of spawning an exporter per frame.
    function applyTheme() { themeApplyTimer.restart() }

    Timer {
        id: themeApplyTimer
        interval: 260
        onTriggered: themeExport.running = true
    }

    Process {
        id: themeExport
        command: ["python3", Quickshell.env("HOME")
                        + "/.config/hypr/scripts/theme-export.py"]
    }

    function setInt(key, v)     { Settings[key] = v;   Settings.save() }
    function setVal(key, v)     { Settings[key] = v;   Settings.save() }

    // Web-search providers — keep in sync with ai/search.py PROVIDERS.
    readonly property var searchProviders: [
        { id: "tavily",    label: "Tavily",    prefix: "tvly-…",              url: "tavily.com" },
        { id: "serper",    label: "Serper",    prefix: "API key",             url: "serper.dev" },
        { id: "serpapi",   label: "SerpAPI",   prefix: "API key",             url: "serpapi.com" },
        { id: "firecrawl", label: "Firecrawl", prefix: "fc-…",                url: "firecrawl.dev" },
        { id: "brave",     label: "Brave",     prefix: "subscription token",  url: "api.search.brave.com" }
    ]
    function searchMeta(id) {
        for (var i = 0; i < searchProviders.length; i++)
            if (searchProviders[i].id === id) return searchProviders[i]
        return searchProviders[0]
    }
    readonly property var curSearch: searchMeta(Settings.aiSearchProvider)
    // resolved plaintext value shown in the key field (empty when an encrypted store exists)
    function searchFieldValue() {
        if (AiService.secretsExists) return ""
        var k = (Settings.aiSearchKeys && Settings.aiSearchKeys[Settings.aiSearchProvider]) || ""
        if (!k && Settings.aiSearchProvider === "tavily") k = Settings.aiTavilyKey || ""
        return k
    }
    function setSearchKey(pid, v) {
        var m = Object.assign({}, Settings.aiSearchKeys || ({}))
        if (v && v.length) m[pid] = v; else delete m[pid]
        Settings.aiSearchKeys = m
        Settings.save()
    }

    // ======================================================================
    //  Arrange tab — drag-to-reorder the bar's modules across zones
    // ======================================================================
    readonly property var allModules: ["logo", "dashboard", "workspaces", "clock",
                                        "taskbar", "traybatt", "gear", "power"]
    readonly property var moduleMeta: ({
        "logo":       { name: "Logo",           glyph: "\u{f08c7}" },
        "dashboard":  { name: "Dashboard",      glyph: "\u{f0574}" },
        "workspaces": { name: "Workspaces",     glyph: "\u{f0570}" },
        "clock":      { name: "Clock",          glyph: "\u{f0954}" },
        "taskbar":    { name: "Taskbar",        glyph: "\u{f0413}" },
        "traybatt":   { name: "Tray + Battery", glyph: "\u{f0079}" },
        "gear":       { name: "Control Center", glyph: "\u{f0493}" },
        "power":      { name: "Power",          glyph: "\u{f0425}" }
    })
    property string arrangeOrient: "h"   // "h" horizontal bar · "v" vertical sidebar
    property int    arrangeTick: 0       // bumped after each move to refresh the lanes
    // ---- drag state (all in scene coords; driven from chips, consumed by the ghost) ----
    property string dragKey: ""          // module currently being dragged ("" = none)
    property real   dragX: 0             // cursor scene X
    property real   dragY: 0             // cursor scene Y
    property real   dragHotX: 0          // grab offset within the chip
    property real   dragHotY: 0
    property string hoverZone: ""        // zone the cursor is currently over ("" = none)
    // lane geometry registry: zone -> { lane: Item, flow: Item }
    property var    laneReg: ({})
    function registerLane(zone, laneItem, flowItem) {
        var r = w.laneReg; r[zone] = { lane: laneItem, flow: flowItem }; w.laneReg = r
    }
    // which registered lane contains the given scene point (or "")
    function zoneAt(sx, sy) {
        var zs = w.zonesFor(w.arrangeOrient).concat(["hidden"])
        for (var i = 0; i < zs.length; i++) {
            var e = w.laneReg[zs[i]]
            if (!e || !e.lane) continue
            var tl = e.lane.mapToItem(null, 0, 0)
            if (sx >= tl.x && sx <= tl.x + e.lane.width && sy >= tl.y && sy <= tl.y + e.lane.height)
                return zs[i]
        }
        return ""
    }
    function dragBegin(key, sceneX, sceneY, hotX, hotY) {
        w.dragHotX = hotX; w.dragHotY = hotY
        w.dragX = sceneX; w.dragY = sceneY
        w.hoverZone = w.zoneAt(sceneX, sceneY)
        w.dragKey = key
    }
    function dragMove(sceneX, sceneY) {
        w.dragX = sceneX; w.dragY = sceneY
        w.hoverZone = w.zoneAt(sceneX, sceneY)
    }
    function dragEnd() {
        if (!w.dragKey) return
        var zone = w.zoneAt(w.dragX, w.dragY)
        if (zone) {
            var idx = -1
            if (zone !== "hidden") {
                var e = w.laneReg[zone]
                if (e && e.flow) {
                    var fp = e.flow.mapFromItem(null, w.dragX, w.dragY)
                    idx = w.dropIndexIn(e.flow, fp.x, fp.y)
                }
            }
            w.moveModule(w.arrangeOrient, w.dragKey, zone, idx)
        }
        w.dragKey = ""; w.hoverZone = ""
    }

    function zoneSettingKey(orient, zone) {
        if (orient === "h") return zone === "left" ? "barLeft" : zone === "center" ? "barCenter" : "barRight"
        return zone === "top" ? "vbarTop" : "vbarBottom"
    }
    function zonesFor(orient) { return orient === "h" ? ["left", "center", "right"] : ["top", "bottom"] }
    function zoneLabel(zone) {
        return ({ left: "Left", center: "Centre", right: "Right", top: "Top", bottom: "Bottom", hidden: "Hidden" })[zone] || zone
    }
    function zoneArr(orient, zone) {
        if (zone === "hidden") return w.hiddenArr(orient)
        var a = Settings[w.zoneSettingKey(orient, zone)]
        return a ? a.slice() : []
    }
    function hiddenArr(orient) {
        var used = {}, zs = w.zonesFor(orient)
        for (var i = 0; i < zs.length; i++) {
            var a = Settings[w.zoneSettingKey(orient, zs[i])] || []
            for (var j = 0; j < a.length; j++) used[a[j]] = true
        }
        return w.allModules.filter(function (k) { return !used[k] })
    }
    // remove `key` from every zone of `orient`, then (unless target is "hidden") insert
    // it into `toZone` at `idx` (idx < 0 → append). Persists + triggers a live relayout.
    function moveModule(orient, key, toZone, idx) {
        var zs = w.zonesFor(orient), fresh = {}
        for (var i = 0; i < zs.length; i++)
            fresh[zs[i]] = w.zoneArr(orient, zs[i]).filter(function (k) { return k !== key })
        if (toZone !== "hidden") {
            var t = fresh[toZone]
            if (idx === undefined || idx < 0 || idx > t.length) t.push(key)
            else t.splice(idx, 0, key)
        }
        for (var j = 0; j < zs.length; j++)
            Settings[w.zoneSettingKey(orient, zs[j])] = fresh[zs[j]]
        Settings.save()
        w.arrangeTick++
    }
    // insertion index for a drop at (x,y) in a lane's Flow — skips the chip being
    // dragged (it's filtered out before re-insert) and is row-aware for wrapped flows.
    function dropIndexIn(flow, x, y) {
        var idx = 0, kids = flow.visibleChildren
        for (var i = 0; i < kids.length; i++) {
            var c = kids[i]
            if (!c || c.objectName === w.dragKey) continue
            if (y > c.y + c.height) { idx++; continue }
            if (y >= c.y && x > c.x + c.width / 2) idx++
        }
        return idx
    }

    // ---- a draggable module chip ----
    component ArrChip: Rectangle {
        id: chip
        property string mkey: ""
        readonly property var meta: w.moduleMeta[mkey] || ({ name: mkey, glyph: "" })
        objectName: mkey
        width: chipRow.implicitWidth + 24
        height: 38
        radius: 11
        readonly property bool dragging: w.dragKey === mkey
        color: dragging ? Theme.inkS(0.05)
               : chipMa.containsMouse ? Theme.inkS(0.15) : Theme.inkS(0.08)
        border.width: 1
        border.color: chipMa.containsMouse ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.55)
                                           : Theme.inkS(0.12)
        opacity: dragging ? 0.35 : 1
        scale: chipMa.containsMouse && !dragging ? 1.04 : 1.0
        Behavior on color { ColorAnimation { duration: 110 } }
        Behavior on opacity { NumberAnimation { duration: 100 } }
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 9
            Grid {   // grip dots
                anchors.verticalCenter: parent.verticalCenter
                columns: 2; rowSpacing: 3; columnSpacing: 3
                Repeater { model: 6; Rectangle { width: 3; height: 3; radius: 1.5; color: Theme.inkS(0.32) } }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: chip.meta.glyph
                font.family: Theme.iconFont; font.pixelSize: 16; color: Theme.set.accent
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: chip.meta.name
                font.family: Theme.font; font.pixelSize: 13; color: Theme.set.text
            }
        }
        MouseArea {
            id: chipMa
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: chip.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            onPressed: function (m) {
                var p = mapToItem(null, m.x, m.y)
                w.dragBegin(chip.mkey, p.x, p.y, m.x, m.y)
            }
            onPositionChanged: function (m) {
                if (w.dragKey !== chip.mkey) return
                var p = mapToItem(null, m.x, m.y)
                w.dragMove(p.x, p.y)
            }
            onReleased: { if (w.dragKey === chip.mkey) w.dragEnd() }
            onCanceled: { if (w.dragKey === chip.mkey) { w.dragKey = ""; w.hoverZone = "" } }
        }
    }

    // ---- a drop-zone lane holding chips ----
    component ArrLane: Rectangle {
        id: lane
        property string zone: ""
        readonly property var keys: { w.arrangeTick; w.arrangeOrient; return w.zoneArr(w.arrangeOrient, zone) }
        readonly property bool isHidden: zone === "hidden"
        readonly property bool targeted: w.dragKey !== "" && w.hoverZone === zone
        implicitHeight: Math.max(68, laneFlow.implicitHeight + 42)
        radius: 15
        color: targeted ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.13)
               : (isHidden ? Theme.inkS(0.02) : Theme.inkS(0.05))
        border.width: targeted ? 2 : 1
        border.color: targeted ? Theme.set.accent : Theme.inkS(0.08)
        Behavior on color { ColorAnimation { duration: 110 } }

        Component.onCompleted: w.registerLane(lane.zone, lane, laneFlow)

        Row {   // header
            id: laneHdr
            anchors { left: parent.left; top: parent.top; leftMargin: 13; topMargin: 11 }
            spacing: 7
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: lane.isHidden ? "\u{f0209}" : "\u{f0176}"   // eye-off / drag-grid
                font.family: Theme.iconFont; font.pixelSize: 12
                color: lane.targeted ? Theme.set.accent : Theme.inkS(0.35)
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: w.zoneLabel(lane.zone).toUpperCase()
                font.family: Theme.font; font.pixelSize: 10; font.bold: true; font.letterSpacing: 1.5
                color: lane.targeted ? Theme.set.accent : Theme.inkS(0.4)
            }
        }
        Text {
            anchors.centerIn: parent
            visible: lane.keys.length === 0
            text: lane.isHidden ? "Nothing hidden" : (lane.targeted ? "Release to drop" : "Drop modules here")
            font.family: Theme.font; font.pixelSize: 12
            color: lane.targeted ? Theme.set.accent : Theme.inkS(0.28)
        }
        Flow {
            id: laneFlow
            anchors { left: parent.left; right: parent.right; top: laneHdr.bottom }
            anchors.leftMargin: 13; anchors.rightMargin: 13; anchors.topMargin: 8
            spacing: 8
            Repeater {
                model: lane.keys
                ArrChip { mkey: modelData }
            }
        }
    }

    // ---- folder browser (pick the wallpapers directory without typing a path) ----
    property bool   browseOpen: false
    property string browsePath: ""
    function openFolderBrowser() {
        browsePath = Settings.wallpaperDirResolved
        browseOpen = true
    }
    function browseParent() {
        var p = w.browsePath.replace(/\/+$/, "")
        var i = p.lastIndexOf("/")
        w.browsePath = i > 0 ? p.substring(0, i) : "/"
    }
    function browseCommit() {
        w.setVal("wallpaperDir", w.browsePath)
        w.browseOpen = false
    }

    // ---- apply idle / lock changes to hypridle + hyprlock (debounced) ----
    function applyIdle()   { idleApplyTimer.restart() }
    function applyLockBg() { lockBgTimer.restart() }
    Timer { id: idleApplyTimer; interval: 300; onTriggered: idleProc.running = true }
    Timer { id: lockBgTimer;    interval: 220; onTriggered: lockBgProc.running = true }
    Process { id: idleProc;   command: ["bash", Quickshell.env("HOME") + "/.config/hypr/scripts/idle-apply.sh"] }
    Process { id: lockBgProc; command: ["bash", Quickshell.env("HOME") + "/.config/hypr/scripts/hyprlock-bg.sh"] }
    Process { id: lockNowProc; command: ["hyprlock"] }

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
            closeTimer.stop(); w.visible = true; focusTimer.restart()
            w.arrangeOrient = Theme.vertical ? "v" : "h"
            if (w.section === 7) AiService.listMemories()
            else if (w.section === 8) w.detectApps()
        }
        else closeTimer.restart()
    }
    Timer { id: closeTimer; interval: 220; onTriggered: if (!w.open) w.visible = false }
    Timer { id: focusTimer; interval: 24; onTriggered: keyCatcher.forceActiveFocus() }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.46)
        opacity: w.visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent; onClicked: w.open = false }
    }

    FocusScope {
        id: keyCatcher
        anchors.fill: parent
        Keys.onEscapePressed: w.open = false

        Item {
            id: cardItem
            anchors.centerIn: parent
            width: 940
            height: 680
            transformOrigin: Item.Center
            opacity: w.visible ? 1 : 0
            scale: w.visible ? 1 : 0.97
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 210; easing.type: Easing.OutBack; easing.overshoot: 1.02 } }

            RectangularShadow {
                anchors.fill: bg; radius: bg.radius; blur: 50; spread: 1
                offset.y: 16; color: Qt.rgba(0, 0, 0, 0.5)
            }

            Rectangle {
                id: bg
                anchors.fill: parent
                radius: 26
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.set.popupBg }
                    GradientStop { position: 1.0; color: Theme.set.popupBg2 }
                }
                border.width: 1; border.color: Theme.set.popupBorder
                MouseArea { anchors.fill: parent }

                // ---------------- nav rail ----------------
                Rectangle {
                    id: rail
                    anchors { top: parent.top; left: parent.left; bottom: parent.bottom }
                    width: 210
                    radius: 26
                    color: Qt.rgba(0, 0, 0, 0.18)

                    Column {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 6

                        Item {
                            width: parent.width; height: 46
                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 10
                                Rectangle {
                                    width: 34; height: 34; radius: 10
                                    color: Theme.set.accent
                                    anchors.verticalCenter: parent.verticalCenter
                                    Text {
                                        anchors.centerIn: parent
                                        text: "\u{f0493}"
                                        font.family: Theme.iconFont; font.pixelSize: 19
                                        color: w.ink
                                    }
                                }
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 0
                                    Text {
                                        text: "Settings"
                                        font.family: Theme.font; font.pixelSize: 16; font.bold: true
                                        color: Theme.set.text
                                    }
                                    Text {
                                        text: "Bar & system"
                                        font.family: Theme.font; font.pixelSize: 11
                                        color: Theme.inkS(0.45)
                                    }
                                }
                            }
                        }

                        Item { width: 1; height: 8 }

                        // ---- search ----
                        Rectangle {
                            width: parent.width
                            height: 34
                            radius: 9
                            color: Theme.inkS(0.06)
                            border.width: 1
                            border.color: searchInput.activeFocus
                                        ? Theme.alpha(Theme.set.accent, 0.5) : Theme.inkS(0.07)

                            Text {
                                id: searchGlyph
                                anchors.left: parent.left; anchors.leftMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                text: "\u{f0349}"
                                font.family: Theme.iconFont; font.pixelSize: 13
                                color: Theme.inkS(0.4)
                            }
                            TextInput {
                                id: searchInput
                                anchors.left: searchGlyph.right; anchors.leftMargin: 8
                                anchors.right: clearGlyph.left; anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                text: w.query
                                onTextChanged: w.query = text
                                font.family: Theme.font; font.pixelSize: 12
                                color: Theme.set.text
                                selectionColor: Theme.alpha(Theme.set.accent, 0.35)
                                selectedTextColor: Theme.set.text
                                clip: true
                                // Escape gets you out without reaching for the mouse.
                                Keys.onEscapePressed: { w.query = ""; focus = false }
                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    visible: searchInput.text.length === 0
                                    text: "Search settings"
                                    font: searchInput.font
                                    color: Theme.inkS(0.32)
                                }
                            }
                            Text {
                                id: clearGlyph
                                anchors.right: parent.right; anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                visible: w.query.length > 0
                                text: "\u{f0156}"
                                font.family: Theme.iconFont; font.pixelSize: 12
                                color: clrQ.containsMouse ? Theme.set.text : Theme.inkS(0.4)
                                MouseArea {
                                    id: clrQ
                                    anchors.fill: parent; anchors.margins: -5
                                    hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: w.query = ""
                                }
                            }
                        }

                        Item { width: 1; height: 6 }

                        // ---- search results (replace the nav while searching) ----
                        Column {
                            width: parent.width
                            visible: w.query.length > 0
                            spacing: 2

                            Text {
                                visible: w.searchResults().length === 0
                                text: "  No matches"
                                font.family: Theme.font; font.pixelSize: 12
                                color: Theme.inkS(0.35)
                                topPadding: 8
                            }

                            Repeater {
                                model: w.searchResults()
                                Rectangle {
                                    width: parent.width
                                    height: 44
                                    radius: 9
                                    color: resMa.containsMouse ? Theme.inkS(0.10) : "transparent"

                                    Column {
                                        anchors.left: parent.left; anchors.leftMargin: 12
                                        anchors.right: parent.right; anchors.rightMargin: 10
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 1
                                        Text {
                                            width: parent.width
                                            text: modelData.name
                                            elide: Text.ElideRight
                                            font.family: Theme.font; font.pixelSize: 12
                                            font.bold: true
                                            color: Theme.set.text
                                        }
                                        Text {
                                            width: parent.width
                                            // The page it lives on, so the jump is not a surprise.
                                            text: w.sections[modelData.s].name + " \u00b7 " + modelData.hint
                                            elide: Text.ElideRight
                                            font.family: Theme.font; font.pixelSize: 10
                                            color: Theme.inkS(0.42)
                                        }
                                    }

                                    MouseArea {
                                        id: resMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: { w.section = modelData.s; w.query = "" }
                                    }
                                }
                            }
                        }

                        Repeater {
                            model: w.query.length > 0 ? [] : w.sections
                            Column {
                                required property var modelData
                                required property int index
                                // `sel` lives on the delegate ROOT: QML scope only reaches the
                                // component root, so declaring it on the inner Rectangle would
                                // put it out of reach of that Rectangle's own children.
                                readonly property bool sel: w.section === index
                                width: parent.width
                                spacing: 2

                                // Group heading — only on the first row of each group.
                                Item {
                                    width: parent.width
                                    height: visible ? 28 : 0
                                    visible: index === 0
                                            || w.sections[index - 1].group !== modelData.group
                                    Text {
                                        anchors.left: parent.left; anchors.leftMargin: 12
                                        anchors.bottom: parent.bottom; anchors.bottomMargin: 5
                                        text: modelData.group.toUpperCase()
                                        font.family: Theme.font; font.pixelSize: 10
                                        font.bold: true; font.letterSpacing: 0.9
                                        color: Theme.inkS(0.30)
                                    }
                                }

                            Rectangle {
                                width: parent.width; height: 42; radius: 12
                                color: sel ? Theme.inkS(0.1)
                                       : navHover.hovered ? Theme.inkS(0.05) : "transparent"
                                Behavior on color { ColorAnimation { duration: 110 } }
                                Row {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    spacing: 11
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData.glyph
                                        font.family: Theme.iconFont; font.pixelSize: 16
                                        color: sel ? Theme.set.accent : Theme.inkS(0.7)
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData.name
                                        font.family: Theme.font; font.pixelSize: 14
                                        font.bold: sel
                                        color: sel ? Theme.set.text : Theme.inkS(0.7)
                                    }
                                }
                                HoverHandler { id: navHover }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: w.section = index
                                }
                            }
                            }
                        }

                    }

                    // reset (pinned bottom)
                    Rectangle {
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        anchors.margins: 18
                        height: 36; radius: 11
                        color: resetHover.hovered ? Qt.rgba(1, 0.42, 0.36, 0.16) : Theme.inkS(0.05)
                        border.width: 1; border.color: Qt.rgba(1, 0.42, 0.36, 0.3)
                        Row {
                            anchors.centerIn: parent
                            spacing: 7
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "\u{f0450}"
                                font.family: Theme.iconFont; font.pixelSize: 14
                                color: "#ff6b5e"
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Reset to defaults"
                                font.family: Theme.font; font.pixelSize: 13; font.bold: true
                                color: "#ff8a80"
                            }
                        }
                        HoverHandler { id: resetHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Settings.resetAll()
                        }
                    }
                }

                // ---------------- content ----------------
                Item {
                    anchors { top: parent.top; left: rail.right; right: parent.right; bottom: parent.bottom }
                    anchors.margins: 22

                    // header
                    Item {
                        id: head
                        anchors { top: parent.top; left: parent.left; right: parent.right }
                        height: 40
                        Text {
                            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                            text: w.sections[w.section].name
                            font.family: Theme.font; font.pixelSize: 22; font.bold: true
                            color: Theme.set.text
                        }
                        Rectangle {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            width: 32; height: 32; radius: 16
                            color: closeHover.hovered ? Theme.inkS(0.12) : Theme.inkS(0.05)
                            Text {
                                anchors.centerIn: parent
                                text: "\u{f0156}"
                                font.family: Theme.iconFont; font.pixelSize: 16
                                color: Theme.set.text
                            }
                            HoverHandler { id: closeHover }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.open = false }
                        }
                    }

                    Flickable {
                        id: pane
                        anchors { top: head.bottom; topMargin: 14; left: parent.left; right: parent.right; bottom: parent.bottom }
                        clip: true
                        contentHeight: activeCol ? activeCol.implicitHeight : 0
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: SlimScrollBar { id: paneScroll }
                        readonly property var activeCol: w.section === 0 ? arrangeCol
                                                       : w.section === 1 ? colorsCol
                                                       : w.section === 3 ? typoCol
                                                       : w.section === 4 ? idleCol
                                                       : w.section === 5 ? lockCol
                                                       : w.section === 2 ? paletteCol
                                                       : w.section === 6 ? aiCol
                                                       : w.section === 7 ? memCol : appsCol

                        // ===================== ARRANGE =====================
                        Column {
                            id: arrangeCol
                            width: pane.width - paneScroll.gutter
                            visible: w.section === 0
                            spacing: 12

                            Text {
                                width: parent.width; wrapMode: Text.WordWrap
                                text: "Everything about the bar itself — its shape and position, how many workspaces it shows, and which modules sit where. Drag a module by its handle to move it between zones; drop it on Hidden to remove it. All of it applies live."
                                font.family: Theme.font; font.pixelSize: 13; lineHeight: 1.25
                                color: Theme.inkS(0.5)
                            }

                            // ---- which bar + position, on one line ----
                            Item {
                                width: parent.width; height: 38
                                Row {
                                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8
                                    OrientBtn { label: "Horizontal";       orient: "h" }
                                    OrientBtn { label: "Vertical sidebar"; orient: "v" }
                                }
                                Row {
                                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8
                                    visible: w.arrangeOrient === "h"
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Edge"
                                        font.family: Theme.font; font.pixelSize: 12; color: Theme.inkS(0.45)
                                    }
                                    PosBtn { label: "Top";    pos: "top" }
                                    PosBtn { label: "Bottom"; pos: "bottom" }
                                }
                            }

                            SubHead { text: "Layout" }
                            Grid {
                                width: parent.width
                                columns: 2
                                rowSpacing: 16
                                columnSpacing: 16
                                LayoutCard {
                                    mode: "spread"; title: "Spread"
                                    subtitle: "Modules across the full width"
                                    diagram: "edges"
                                }
                                LayoutCard {
                                    mode: "island"; title: "Island"
                                    subtitle: "One floating group at the centre"
                                    diagram: "center"
                                }
                                LayoutCard {
                                    mode: "sidebar-left"; title: "Sidebar · Left"
                                    subtitle: "Vertical bar on the left edge"
                                    diagram: "sideLeft"
                                }
                                LayoutCard {
                                    mode: "sidebar-right"; title: "Sidebar · Right"
                                    subtitle: "Vertical bar on the right edge"
                                    diagram: "sideRight"
                                }
                            }
                            SubHead { text: "Workspaces" }
                            NumRow {
                                label: "Count"; suffix: ""
                                value: Settings.workspaceCount; min: 1; max: 10
                                onChanged: w.setInt("workspaceCount", v)
                            }
                            SubHead { text: "Dashboard drawer" }
                            Item {
                                width: parent.width; height: 44
                                Text {
                                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                    width: 150; text: "Opens on"
                                    font.family: Theme.font; font.pixelSize: 13
                                    color: Theme.inkS(0.82)
                                }
                                Row {
                                    anchors.left: parent.left; anchors.leftMargin: 158
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8
                                    SideBtn { label: "Left";  side: "left" }
                                    SideBtn { label: "Right"; side: "right" }
                                }
                            }

                            SubHead { text: "Modules" }
                            // ---- zone lanes (+ Hidden bin) ----
                            Column {
                                width: parent.width
                                spacing: 9
                                Repeater {
                                    model: { w.arrangeTick; return w.zonesFor(w.arrangeOrient).concat(["hidden"]) }
                                    ArrLane { width: parent.width; zone: modelData }
                                }
                            }

                            // ---- live preview ----
                            SubHead { text: "LIVE PREVIEW" }
                            BarPreview { width: parent.width }
                        }

                        // ===================== THEMES =====================
                        // Replaces the old eighteen-swatch Colours page. Those
                        // swatches were the only way to recolour anything, which
                        // meant every module had to be set by hand and nothing
                        // outside the bar changed at all. A theme now supplies
                        // all of it, and one pinned accent covers the single
                        // colour people actually want to choose themselves.
                        Column {
                            id: colorsCol
                            width: pane.width - paneScroll.gutter
                            visible: w.section === 1
                            spacing: 4

                            SubHead { text: "System theme" }
                            Text {
                                width: parent.width
                                text: "Applies everywhere — bar, panels, settings, lock screen and notifications."
                                wrapMode: Text.WordWrap
                                font.family: Theme.font; font.pixelSize: 11
                                color: Theme.inkS(0.42)
                                bottomPadding: 8
                            }

                            Grid {
                                width: parent.width
                                columns: 2
                                spacing: 8
                                Repeater {
                                    model: Themes.list
                                    ThemeCard {
                                        width: (colorsCol.width - 8) / 2
                                        pal: modelData
                                        selected: Settings.theme === modelData.id
                                        onClicked: {
                                            Settings.theme = modelData.id
                                            // Picking a system theme is a reset:
                                            // per-surface pins left over from an
                                            // earlier choice would silently
                                            // survive and look like a bug.
                                            Settings.themeBar = ""
                                            Settings.themePanel = ""
                                            Settings.themeSettings = ""
                                            Settings.themeLock = ""
                                            Settings.themeNotif = ""
                                            Settings.themeTerminal = ""
                                            Settings.clearPalette()
                                            Settings.save()
                                            w.applyTheme()
                                        }
                                    }
                                }
                            }

                            SubHead { text: "Per-surface" }
                            Text {
                                width: parent.width
                                text: "Pin one surface to a different theme. \u201cFollow system\u201d tracks the choice above."
                                wrapMode: Text.WordWrap
                                font.family: Theme.font; font.pixelSize: 11
                                color: Theme.inkS(0.42)
                                bottomPadding: 6
                            }

                            SurfaceThemeRow {
                                width: parent.width; label: "Bar"; value: Settings.themeBar
                                onPick: function (id) { Settings.themeBar = id; Settings.save() }
                            }
                            SurfaceThemeRow {
                                width: parent.width; label: "Panels"; value: Settings.themePanel
                                hint: "Control centre, sidebar, launchers"
                                onPick: function (id) { Settings.themePanel = id; Settings.save() }
                            }
                            SurfaceThemeRow {
                                width: parent.width; label: "Settings"; value: Settings.themeSettings
                                onPick: function (id) { Settings.themeSettings = id; Settings.save() }
                            }
                            SurfaceThemeRow {
                                width: parent.width; label: "Lock screen"; value: Settings.themeLock
                                hint: "Applied to hyprlock on save"
                                onPick: function (id) {
                                    Settings.themeLock = id; Settings.save(); w.applyTheme()
                                }
                            }
                            SurfaceThemeRow {
                                width: parent.width; label: "Notifications"; value: Settings.themeNotif
                                onPick: function (id) { Settings.themeNotif = id; Settings.save() }
                            }
                            SurfaceThemeRow {
                                width: parent.width; label: "Terminal"; value: Settings.themeTerminal
                                hint: "kitty \u2014 applied on save"
                                onPick: function (id) {
                                    Settings.themeTerminal = id; Settings.save(); w.applyTheme()
                                }
                            }

                            SubHead { text: "Window borders" }
                            Text {
                                width: parent.width
                                text: "Their own setting, not part of the theme \u2014 borders sit next to your work all day, so they get their own taste."
                                wrapMode: Text.WordWrap
                                font.family: Theme.font; font.pixelSize: 11
                                color: Theme.inkS(0.42)
                                bottomPadding: 6
                            }
                            ColorField {
                                label: "Focused"
                                value: Settings.borderActive !== ""
                                     ? Settings.borderActive : Theme.set.accent
                                onEdited: { Settings.borderActive = hex; Settings.save(); w.applyTheme() }
                            }
                            ColorField {
                                label: "Unfocused"
                                value: Settings.borderInactive !== ""
                                     ? Settings.borderInactive : Theme.set.overlay
                                onEdited: { Settings.borderInactive = hex; Settings.save(); w.applyTheme() }
                            }
                            NumRow {
                                label: "Thickness"
                                value: Settings.borderSize
                                min: 0; max: 12
                                onChanged: function (v) {
                                    Settings.borderSize = v; Settings.save(); w.applyTheme()
                                }
                            }
                            Item {
                                width: parent.width; height: 34
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: bClrTxt.implicitWidth + 22; height: 26; radius: 8
                                    color: bClrMa.containsMouse ? Theme.inkS(0.12) : Theme.inkS(0.06)
                                    opacity: (Settings.borderActive !== ""
                                              || Settings.borderInactive !== "") ? 1 : 0.4
                                    Text {
                                        id: bClrTxt
                                        anchors.centerIn: parent
                                        text: "Follow theme"
                                        font.family: Theme.font; font.pixelSize: 11; font.bold: true
                                        color: Theme.set.text
                                    }
                                    MouseArea {
                                        id: bClrMa
                                        anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        enabled: Settings.borderActive !== ""
                                              || Settings.borderInactive !== ""
                                        onClicked: {
                                            Settings.borderActive = ""
                                            Settings.borderInactive = ""
                                            Settings.save(); w.applyTheme()
                                        }
                                    }
                                }
                            }

                        }

                        // ===================== PALETTE =====================
                        // Its own tab rather than a fold inside Themes: a theme
                        // is one click, this is seventeen colour pickers, and
                        // burying them under a disclosure made the Themes page
                        // scroll for a screen and a half before reaching them.
                        Column {
                            id: paletteCol
                            width: pane.width - paneScroll.gutter
                            visible: w.section === 2
                            spacing: 2

                            Text {
                                width: parent.width
                                text: "Every colour in the desktop comes from these seventeen slots. Override any of them on top of the active theme \u2014 the change reaches the bar, panels, lock screen, window borders, kitty, GTK and Qt."
                                wrapMode: Text.WordWrap
                                font.family: Theme.font; font.pixelSize: 11
                                color: Theme.inkS(0.42)
                                bottomPadding: 4
                            }

                            Item {
                                width: parent.width
                                height: 40
                                Row {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Based on"
                                        font.family: Theme.font; font.pixelSize: 11
                                        color: Theme.inkS(0.4)
                                    }
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: baseT.implicitWidth + 20; height: 24; radius: 7
                                        color: Theme.alpha(Theme.set.accent, 0.16)
                                        Text {
                                            id: baseT
                                            anchors.centerIn: parent
                                            text: Themes.nameOf(Settings.theme)
                                            font.family: Theme.font; font.pixelSize: 11; font.bold: true
                                            color: Theme.set.accent
                                        }
                                    }
                                }
                                Text {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: w.overrideCount > 0
                                    text: w.overrideCount + (w.overrideCount === 1
                                          ? " slot overridden" : " slots overridden")
                                    font.family: Theme.font; font.pixelSize: 10
                                    color: Theme.set.accent
                                }
                            }

                            Repeater {
                                model: w.paletteSlots
                                Column {
                                    width: parent.width
                                    spacing: 2
                                    SubHead {
                                        visible: modelData.head !== undefined
                                        text: modelData.head || ""
                                    }
                                    PaletteRow {
                                        width: parent.width
                                        visible: modelData.slot !== undefined
                                        label: modelData.label || ""
                                        slot: modelData.slot || ""
                                    }
                                }
                            }

                            Item {
                                width: parent.width; height: 48
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: palRstTxt.implicitWidth + 22; height: 28; radius: 8
                                    color: palRstMa.containsMouse ? Theme.inkS(0.12) : Theme.inkS(0.06)
                                    opacity: w.overrideCount > 0 ? 1 : 0.4
                                    Text {
                                        id: palRstTxt
                                        anchors.centerIn: parent
                                        text: "Reset to theme colours"
                                        font.family: Theme.font; font.pixelSize: 11; font.bold: true
                                        color: Theme.set.text
                                    }
                                    MouseArea {
                                        id: palRstMa
                                        anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        enabled: w.overrideCount > 0
                                        onClicked: { Settings.clearPalette(); w.applyTheme() }
                                    }
                                }
                            }
                        }

                        // ===================== TYPOGRAPHY =====================
                        Column {
                            id: typoCol
                            width: pane.width - paneScroll.gutter
                            visible: w.section === 3
                            spacing: 8

                            SubHead { text: "Font" }
                            // family cycle
                            Item {
                                width: parent.width; height: 44
                                Text {
                                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                    width: 150; text: "Family"
                                    font.family: Theme.font; font.pixelSize: 13
                                    color: Theme.inkS(0.82)
                                }
                                Row {
                                    anchors.left: parent.left; anchors.leftMargin: 158
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8
                                    Stepper { glyph: "\u{f0141}"; onTrigger: w.cycleFont(-1) }
                                    Rectangle {
                                        width: 240; height: 32; radius: 9
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: Theme.inkS(0.06)
                                        border.width: 1; border.color: Theme.inkS(0.1)
                                        Text {
                                            anchors.centerIn: parent
                                            text: Settings.fontFamily
                                            font.family: Settings.fontFamily; font.pixelSize: 14
                                            color: Theme.set.text
                                        }
                                    }
                                    Stepper { glyph: "\u{f0142}"; onTrigger: w.cycleFont(1) }
                                }
                            }

                            SubHead { text: "Sizes" }
                            NumRow { label: "Bar font size";        value: Settings.fontSize;           min: 10; max: 24; onChanged: w.setInt("fontSize", v) }
                            NumRow { label: "Workspace active";     value: Settings.wsActiveFontSize;   min: 10; max: 24; onChanged: w.setInt("wsActiveFontSize", v) }
                            NumRow { label: "Workspace inactive";   value: Settings.wsInactiveFontSize; min: 10; max: 24; onChanged: w.setInt("wsInactiveFontSize", v) }

                            SubHead { text: "Clock" }
                            Item {
                                width: parent.width; height: 44
                                Text {
                                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                    width: 150; text: "Time format"
                                    font.family: Theme.font; font.pixelSize: 13
                                    color: Theme.inkS(0.82)
                                }
                                Row {
                                    anchors.left: parent.left; anchors.leftMargin: 158
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8
                                    ClockBtn { label: "24-hour"; is24: true }
                                    ClockBtn { label: "12-hour"; is24: false }
                                }
                            }
                            Text {
                                text: "Applies everywhere — the bar, dashboard, power menu and lock screen."
                                width: parent.width; wrapMode: Text.WordWrap
                                font.family: Theme.font; font.pixelSize: 12
                                color: Theme.inkS(0.4)
                            }

                            Item { width: 1; height: 8 }
                            Text {
                                text: "The bar uses '" + Settings.fontFamily + "' at " + Settings.fontSize + "px. Icons keep their nerd-font glyphs."
                                width: parent.width; wrapMode: Text.WordWrap
                                font.family: Theme.font; font.pixelSize: 12
                                color: Theme.inkS(0.4)
                            }
                        }

                        // ===================== LOCK & IDLE =====================
                        Column {
                            id: idleCol
                            width: pane.width - paneScroll.gutter
                            visible: w.section === 4
                            spacing: 8

                            Text {
                                text: "When the session locks, when the screen switches off, and when the machine sleeps. How the lock screen itself looks lives under Lock Screen."
                                font.family: Theme.font; font.pixelSize: 13
                                color: Theme.inkS(0.55)
                            }

                            SubHead { text: "Idle behaviour" }
                            ToggleRow {
                                label: "Enable idle"
                                on: Settings.idleEnabled
                                onToggle: { w.setVal("idleEnabled", !Settings.idleEnabled); w.applyIdle() }
                            }

                            Column {
                                width: parent.width; spacing: 8
                                opacity: Settings.idleEnabled ? 1 : 0.4
                                Behavior on opacity { NumberAnimation { duration: 140 } }

                                NumRow {
                                    label: "Lock after"; suffix: " min"
                                    value: Settings.idleLockMin; min: 1; max: 120
                                    onChanged: { w.setInt("idleLockMin", v); w.applyIdle() }
                                }

                                // screen-off is optional — turn it off to keep the screen on while idle
                                ToggleRow {
                                    label: "Turn off screen"
                                    on: Settings.idleScreenOff
                                    onToggle: { w.setVal("idleScreenOff", !Settings.idleScreenOff); w.applyIdle() }
                                }
                                NumRow {
                                    visible: Settings.idleScreenOff
                                    label: "Screen off after"; suffix: " min"
                                    value: Settings.idleScreenOffMin; min: 1; max: 120
                                    onChanged: { w.setInt("idleScreenOffMin", v); w.applyIdle() }
                                }
                                ToggleRow {
                                    visible: Settings.idleScreenOff
                                    label: "Keep on for media"
                                    on: Settings.idleMediaAware
                                    onToggle: { w.setVal("idleMediaAware", !Settings.idleMediaAware); w.applyIdle() }
                                }
                                Text {
                                    visible: Settings.idleScreenOff && Settings.idleMediaAware
                                    leftPadding: 158
                                    text: "Won't blank the screen while audio or video is playing."
                                    font.family: Theme.font; font.pixelSize: 11
                                    color: Theme.inkS(0.35)
                                }
                                Text {
                                    visible: !Settings.idleScreenOff
                                    leftPadding: 158
                                    text: "Screen stays on while idle — it only locks."
                                    font.family: Theme.font; font.pixelSize: 11
                                    color: Theme.inkS(0.35)
                                }

                                // suspend is optional too
                                ToggleRow {
                                    label: "Suspend"
                                    on: Settings.idleSuspend
                                    onToggle: { w.setVal("idleSuspend", !Settings.idleSuspend); w.applyIdle() }
                                }
                                NumRow {
                                    visible: Settings.idleSuspend
                                    label: "Suspend after"; suffix: " min"
                                    value: Settings.idleSuspendMin; min: 1; max: 240
                                    onChanged: { w.setInt("idleSuspendMin", v); w.applyIdle() }
                                }

                                ToggleRow {
                                    label: "Lock before sleep"
                                    on: Settings.idleLockBeforeSleep
                                    onToggle: { w.setVal("idleLockBeforeSleep", !Settings.idleLockBeforeSleep); w.applyIdle() }
                                }
                            }

                        }

                        // ===================== LOCK SCREEN =====================
                        Column {
                            id: lockCol
                            width: pane.width - paneScroll.gutter
                            visible: w.section === 5
                            spacing: 12

                            Text {
                                width: parent.width; wrapMode: Text.WordWrap
                                text: "The wallpaper folder both the picker and the lock screen scan, and what hyprlock shows behind the clock."
                                font.family: Theme.font; font.pixelSize: 13; lineHeight: 1.25
                                color: Theme.inkS(0.5)
                            }

                            SubHead { text: "Wallpapers folder" }
                            // where both the wallpaper picker and the grid below scan
                            Rectangle {
                                width: parent.width; height: 52; radius: 12
                                color: Theme.inkS(0.03)
                                border.width: 1; border.color: Theme.inkS(0.08)
                                Row {
                                    anchors.left: parent.left; anchors.leftMargin: 14
                                    anchors.right: browseBtn.left; anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 12
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "\u{f024b}"
                                        font.family: Theme.iconFont; font.pixelSize: 20
                                        color: Theme.inkS(0.6)
                                    }
                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter; spacing: 1
                                        width: parent.width - 32
                                        Text { text: "Wallpapers folder"; font.family: Theme.font; font.pixelSize: 13; font.bold: true; color: Theme.set.text }
                                        Text {
                                            width: parent.width; elide: Text.ElideMiddle
                                            text: Settings.wallpaperDirResolved
                                            font.family: Theme.font; font.pixelSize: 11; color: Theme.inkS(0.45)
                                        }
                                    }
                                }
                                Rectangle {
                                    id: browseBtn
                                    anchors.right: parent.right; anchors.rightMargin: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 96; height: 32; radius: 9
                                    color: brHover.hovered ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.28)
                                                            : Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.16)
                                    border.width: 1; border.color: Theme.set.accent
                                    Row {
                                        anchors.centerIn: parent; spacing: 6
                                        Text { anchors.verticalCenter: parent.verticalCenter; text: "\u{f0dcf}"; font.family: Theme.iconFont; font.pixelSize: 14; color: Theme.set.text }
                                        Text { anchors.verticalCenter: parent.verticalCenter; text: "Browse"; font.family: Theme.font; font.pixelSize: 12; font.bold: true; color: Theme.set.text }
                                    }
                                    HoverHandler { id: brHover }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.openFolderBrowser() }
                                }
                            }

                            SubHead { text: "Lock screen background" }

                            // match the live desktop wallpaper
                            Rectangle {
                                id: curTile
                                width: parent.width; height: 54; radius: 12
                                readonly property bool sel: Settings.hyprlockBg === "current"
                                color: sel ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.14)
                                       : curHover.hovered ? Theme.inkS(0.06) : Theme.inkS(0.03)
                                border.width: sel ? 2 : 1
                                border.color: sel ? Theme.set.accent : Theme.inkS(0.1)
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Row {
                                    anchors.left: parent.left; anchors.leftMargin: 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 12
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "\u{f1bff}"
                                        font.family: Theme.iconFont; font.pixelSize: 22
                                        color: curTile.sel ? Theme.set.accent : Theme.inkS(0.6)
                                    }
                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter; spacing: 1
                                        Text { text: "Match desktop wallpaper"; font.family: Theme.font; font.pixelSize: 14; font.bold: true; color: Theme.set.text }
                                        Text { text: "Lock screen follows your current wallpaper"; font.family: Theme.font; font.pixelSize: 11; color: Theme.inkS(0.45) }
                                    }
                                }
                                Text {
                                    visible: curTile.sel
                                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; anchors.rightMargin: 14
                                    text: "\u{f0e1e}"
                                    font.family: Theme.iconFont; font.pixelSize: 18
                                    color: Theme.set.accent
                                }
                                HoverHandler { id: curHover }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: { w.setVal("hyprlockBg", "current"); w.applyLockBg() }
                                }
                            }

                            // pick a specific wallpaper
                            Rectangle {
                                width: parent.width; height: 300; radius: 14
                                color: Theme.inkS(0.03)
                                border.width: 1; border.color: Theme.inkS(0.08)
                                clip: true
                                GridView {
                                    id: wpGrid
                                    anchors.fill: parent; anchors.margins: 10
                                    clip: true
                                    cellWidth: Math.floor((width - wpScroll.gutter) / 4)
                                    cellHeight: Math.floor(cellWidth * 0.62)
                                    boundsBehavior: Flickable.StopAtBounds
                                    ScrollBar.vertical: SlimScrollBar { id: wpScroll }
                                    model: FolderListModel {
                                        id: wpModel
                                        folder: "file://" + Settings.wallpaperDirResolved
                                        nameFilters: ["*.jpg", "*.jpeg", "*.png", "*.webp"]
                                        showDirs: false
                                        sortField: FolderListModel.Name
                                    }
                                    delegate: Item {
                                        id: wpDelegate
                                        required property string filePath
                                        required property url fileUrl
                                        width: wpGrid.cellWidth; height: wpGrid.cellHeight
                                        readonly property bool sel: Settings.hyprlockBg === filePath
                                        Rectangle {
                                            anchors.fill: parent; anchors.margins: 5
                                            radius: 10; clip: true
                                            color: Theme.inkS(0.05)
                                            border.width: wpDelegate.sel ? 2 : 1
                                            border.color: wpDelegate.sel ? Theme.set.accent : Theme.inkS(0.1)
                                            Image {
                                                anchors.fill: parent; anchors.margins: 2
                                                source: wpDelegate.fileUrl
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true; cache: true
                                                sourceSize.width: 240
                                            }
                                            Rectangle {
                                                visible: wpDelegate.sel
                                                anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 6
                                                width: 22; height: 22; radius: 11; color: Theme.set.accent
                                                Text { anchors.centerIn: parent; text: "\u{f012c}"; font.family: Theme.iconFont; font.pixelSize: 13; color: w.ink }
                                            }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: { w.setVal("hyprlockBg", wpDelegate.filePath); w.applyLockBg() }
                                            }
                                        }
                                    }
                                }
                            }

                            SubHead { text: "Lock screen blur" }
                            NumRow {
                                label: "Blur passes"; suffix: ""
                                value: Settings.hyprlockBlur; min: 0; max: 8
                                onChanged: { w.setInt("hyprlockBlur", v); w.applyLockBg() }
                            }

                            Item { width: 1; height: 6 }
                            Rectangle {
                                width: 172; height: 40; radius: 11
                                color: testHover.hovered ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.18) : Theme.inkS(0.05)
                                border.width: 1; border.color: Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.4)
                                Behavior on color { ColorAnimation { duration: 120 } }
                                Row {
                                    anchors.centerIn: parent; spacing: 8
                                    Text { anchors.verticalCenter: parent.verticalCenter; text: "\u{f033e}"; font.family: Theme.iconFont; font.pixelSize: 16; color: Theme.set.accent }
                                    Text { anchors.verticalCenter: parent.verticalCenter; text: "Test lock screen"; font.family: Theme.font; font.pixelSize: 13; font.bold: true; color: Theme.set.text }
                                }
                                HoverHandler { id: testHover }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: { w.open = false; lockNowProc.running = true }
                                }
                            }
                            Item { width: 1; height: 12 }
                        }

                        // ===================== AI =====================
                        Column {
                            id: aiCol
                            width: pane.width - paneScroll.gutter
                            visible: w.section === 6
                            spacing: 8

                            Text {
                                width: parent.width; wrapMode: Text.WordWrap
                                text: "Add LLM providers, set the web-search key, and choose how tools run. Chat lives in the dashboard sidebar's AI tab."
                                font.family: Theme.font; font.pixelSize: 13
                                color: Theme.inkS(0.55)
                            }

                            // ---------------- Security (encrypted key store) ----------------
                            SubHead { text: "Security" }
                            Rectangle {
                                id: secCard
                                property bool reveal: false
                                property bool resetArmed: false
                                width: parent.width; radius: 12
                                color: AiService.secretsUnlocked ? Qt.rgba(Theme.set.clockFg.r, Theme.set.clockFg.g, Theme.set.clockFg.b, 0.07)
                                     : AiService.secretsExists ? Qt.rgba(Theme.set.volFg.r, Theme.set.volFg.g, Theme.set.volFg.b, 0.08)
                                     : Theme.inkS(0.04)
                                border.width: 1
                                border.color: AiService.secretsUnlocked ? Qt.rgba(Theme.set.clockFg.r, Theme.set.clockFg.g, Theme.set.clockFg.b, 0.3)
                                            : AiService.secretsExists ? Qt.rgba(Theme.set.volFg.r, Theme.set.volFg.g, Theme.set.volFg.b, 0.3)
                                            : Theme.inkS(0.09)
                                implicitHeight: secCol.implicitHeight + 26
                                Column {
                                    id: secCol
                                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                    anchors.margins: 14
                                    spacing: 10
                                    Row {
                                        spacing: 9
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: AiService.secretsUnlocked ? "\u{f0fc7}" : "\u{f033e}"
                                            font.family: Theme.iconFont; font.pixelSize: 17
                                            color: AiService.secretsUnlocked ? Theme.set.clockFg
                                                 : AiService.secretsExists ? Theme.set.volFg : Theme.inkS(0.6)
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: AiService.secretsUnlocked ? "Keys encrypted · unlocked this session"
                                                : AiService.secretsExists ? "Keys encrypted · locked"
                                                : "API keys are stored in plain text"
                                            font.family: Theme.font; font.pixelSize: 13; font.bold: true
                                            color: Theme.set.text
                                        }
                                    }
                                    Text {
                                        visible: !AiService.secretsUnlocked
                                        width: parent.width; wrapMode: Text.WordWrap
                                        text: AiService.secretsExists
                                            ? "Enter your passphrase to manage and use your keys this session."
                                            : "Set a passphrase to encrypt your API keys (AES-256). Existing keys move into the encrypted store; you enter this once per session. Migrate by copying secrets.gpg and remembering the passphrase."
                                        font.family: Theme.font; font.pixelSize: 12
                                        color: Theme.inkS(0.45)
                                    }
                                    Rectangle {
                                        visible: !AiService.secretsUnlocked
                                        width: parent.width; height: 38; radius: 10
                                        color: Theme.inkS(0.06)
                                        border.width: 1; border.color: secPass.activeFocus ? Theme.set.accent : Theme.inkS(0.1)
                                        TextField {
                                            id: secPass
                                            anchors.left: parent.left; anchors.right: secEye.left
                                            anchors.top: parent.top; anchors.bottom: parent.bottom
                                            anchors.leftMargin: 12; anchors.rightMargin: 4
                                            verticalAlignment: TextInput.AlignVCenter
                                            echoMode: secCard.reveal ? TextInput.Normal : TextInput.Password
                                            placeholderText: AiService.secretsExists ? "Passphrase" : "Choose a passphrase"
                                            placeholderTextColor: Theme.inkS(0.3)
                                            color: Theme.set.text; font.family: Theme.font; font.pixelSize: 13
                                            background: null
                                            onAccepted: w.aiSecretGo()
                                        }
                                        Text {
                                            id: secEye
                                            anchors.right: parent.right; anchors.rightMargin: 11; anchors.verticalCenter: parent.verticalCenter
                                            text: secCard.reveal ? "\u{f0209}" : "\u{f0208}"
                                            font.family: Theme.iconFont; font.pixelSize: 16
                                            color: Theme.inkS(0.5)
                                            MouseArea { anchors.fill: parent; anchors.margins: -7; cursorShape: Qt.PointingHandCursor
                                                onClicked: secCard.reveal = !secCard.reveal }
                                        }
                                    }
                                    Text {
                                        visible: AiService.secretsError.length > 0
                                        text: AiService.secretsError
                                        font.family: Theme.font; font.pixelSize: 11; color: "#ff8a8a"
                                    }
                                    Row {
                                        spacing: 8
                                        Rectangle {
                                            visible: !AiService.secretsUnlocked
                                            width: 150; height: 34; radius: 10
                                            color: secPass.text.length > 0 ? (saHover.hovered ? Qt.lighter(Theme.set.accent, 1.1) : Theme.set.accent) : Theme.inkS(0.1)
                                            Text { anchors.centerIn: parent; text: AiService.secretsExists ? "Unlock" : "Encrypt keys"; font.family: Theme.font; font.pixelSize: 13; font.bold: true; color: secPass.text.length > 0 ? Qt.rgba(0.05, 0.05, 0.07, 1) : Theme.inkS(0.4) }
                                            HoverHandler { id: saHover }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.aiSecretGo() }
                                        }
                                        Rectangle {
                                            visible: AiService.secretsUnlocked
                                            width: 110; height: 34; radius: 10
                                            color: lockHover.hovered ? Theme.inkS(0.12) : Theme.inkS(0.06)
                                            border.width: 1; border.color: Theme.inkS(0.12)
                                            Text { anchors.centerIn: parent; text: "Lock now"; font.family: Theme.font; font.pixelSize: 13; font.bold: true; color: Theme.set.text }
                                            HoverHandler { id: lockHover }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: AiService.lockSecrets() }
                                        }
                                    }
                                    // reset — delete the store + re-enter keys (recovery for a forgotten
                                    // passphrase, or to remove old keys). Two-click confirm.
                                    Text {
                                        visible: AiService.secretsExists
                                        width: parent.width; wrapMode: Text.WordWrap
                                        text: secCard.resetArmed
                                            ? "This permanently deletes the encrypted store and all stored keys — you'll re-enter them. Tap again to confirm."
                                            : "Reset / remove encrypted keys"
                                        font.family: Theme.font; font.pixelSize: 11
                                        color: secCard.resetArmed ? "#ff8a8a" : Qt.rgba(1, 0.55, 0.55, 0.85)
                                        MouseArea {
                                            anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (secCard.resetArmed) { AiService.resetStore(); secCard.resetArmed = false; secPass.text = "" }
                                                else secCard.resetArmed = true
                                            }
                                        }
                                    }
                                }
                            }

                            SubHead { text: "Providers" }

                            Text {
                                visible: (Settings.aiProviders || []).length === 0
                                width: parent.width; wrapMode: Text.WordWrap
                                text: "No providers yet. Add one below — an OpenAI-compatible or Anthropic endpoint with an API key."
                                font.family: Theme.font; font.pixelSize: 12
                                color: Theme.inkS(0.4)
                            }

                            Repeater {
                                model: aiModel
                                ProviderCard {}
                            }

                            Rectangle {
                                width: parent.width; height: 42; radius: 12
                                color: addPHover.hovered ? Theme.inkS(0.09) : Theme.inkS(0.05)
                                border.width: 1; border.color: Theme.inkS(0.12)
                                Row {
                                    anchors.centerIn: parent; spacing: 8
                                    Text { anchors.verticalCenter: parent.verticalCenter; text: "\u{f0415}"; font.family: Theme.iconFont; font.pixelSize: 15; color: Theme.set.accent }
                                    Text { anchors.verticalCenter: parent.verticalCenter; text: "Add provider"; font.family: Theme.font; font.pixelSize: 13; font.bold: true; color: Theme.set.text }
                                }
                                HoverHandler { id: addPHover }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.aiAdd() }
                            }

                            SubHead { text: "Web search" }
                            ToggleRow {
                                label: "Allow web search"
                                on: Settings.aiWebSearch
                                onToggle: w.setVal("aiWebSearch", !Settings.aiWebSearch)
                            }
                            Text {
                                width: parent.width; wrapMode: Text.WordWrap
                                text: "When off, the assistant can't search the web and answers from its own "
                                      + "knowledge. Also toggleable from the \u{f070f} button in the chat input."
                                font.family: Theme.font; font.pixelSize: 11
                                color: Theme.inkS(0.35)
                            }

                            // provider picker
                            Text {
                                text: "Provider"
                                font.family: Theme.font; font.pixelSize: 11; font.bold: true
                                color: Theme.inkS(0.5)
                            }
                            Flow {
                                width: parent.width
                                spacing: 8
                                Repeater {
                                    model: w.searchProviders
                                    Rectangle {
                                        id: spChip
                                        required property var modelData
                                        readonly property bool sel: Settings.aiSearchProvider === modelData.id
                                        readonly property bool keyed: AiService.secretsExists
                                            ? AiService.isSearchKeyed(modelData.id)
                                            : (!!(Settings.aiSearchKeys && Settings.aiSearchKeys[modelData.id])
                                               || (modelData.id === "tavily" && !!Settings.aiTavilyKey))
                                        width: spRow.implicitWidth + 22; height: 30; radius: 9
                                        color: sel ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.18) : Theme.inkS(0.06)
                                        border.width: 1; border.color: sel ? Theme.set.accent : Theme.inkS(0.1)
                                        Behavior on color { ColorAnimation { duration: 110 } }
                                        Row {
                                            id: spRow
                                            anchors.centerIn: parent
                                            spacing: 6
                                            Text {
                                                text: spChip.modelData.label
                                                font.family: Theme.font; font.pixelSize: 12; font.bold: spChip.sel
                                                color: spChip.sel ? Theme.set.text : Theme.inkS(0.7)
                                                anchors.verticalCenter: parent.verticalCenter
                                            }
                                            Rectangle {   // "keyed" dot
                                                visible: spChip.keyed
                                                width: 6; height: 6; radius: 3
                                                color: spChip.sel ? Theme.set.text : Theme.set.accent
                                                anchors.verticalCenter: parent.verticalCenter
                                            }
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: w.setVal("aiSearchProvider", spChip.modelData.id)
                                        }
                                    }
                                }
                            }

                            // key for the selected provider
                            Field {
                                id: searchKeyFld
                                label: w.curSearch.label + " API key"
                                secret: true
                                enabled: !AiService.secretsLocked()
                                value: w.searchFieldValue()
                                placeholder: AiService.secretsExists
                                    ? (AiService.isSearchKeyed(Settings.aiSearchProvider) ? "•••••••  saved (type to replace)" : w.curSearch.prefix)
                                    : w.curSearch.prefix
                                // eye button reveals the real key: for an unlocked store fetch it from
                                // the vault; plaintext (no store) is already in `value`.
                                onRevealChanged: {
                                    if (reveal && AiService.secretsExists && !AiService.secretsLocked())
                                        AiService.getSecret("search", Settings.aiSearchProvider)
                                }
                                onCommitted: {
                                    if (AiService.secretsExists) { if (v.length) AiService.setSecret("search", Settings.aiSearchProvider, v) }
                                    else w.setSearchKey(Settings.aiSearchProvider, v)
                                }
                            }
                            // vault reply → drop the revealed key into the field (if it's still the one shown)
                            Connections {
                                target: AiService
                                function onSecretRevealed(scope, name, value) {
                                    if (scope === "search" && name === Settings.aiSearchProvider && searchKeyFld.reveal)
                                        searchKeyFld.currentText = value
                                }
                            }
                            // provider changed: re-reveal the new one if the eye is open, else reset to masked
                            Connections {
                                target: Settings
                                function onAiSearchProviderChanged() {
                                    if (searchKeyFld.reveal && AiService.secretsExists && !AiService.secretsLocked())
                                        AiService.getSecret("search", Settings.aiSearchProvider)
                                    else
                                        searchKeyFld.currentText = w.searchFieldValue()
                                }
                            }
                            Text {
                                width: parent.width; wrapMode: Text.WordWrap
                                text: "Used by the web_search tool. Create a key at " + w.curSearch.url + "."
                                font.family: Theme.font; font.pixelSize: 11
                                color: Theme.inkS(0.35)
                            }

                            SubHead { text: "Attachments" }
                            ToggleRow {
                                label: "Show hidden files"
                                on: Settings.aiShowHidden
                                onToggle: w.setVal("aiShowHidden", !Settings.aiShowHidden)
                            }
                            Text {
                                width: parent.width; wrapMode: Text.WordWrap
                                text: "When on, the file attach picker lists dotfiles (.bashrc, .config…) and all "
                                      + "file types. Also toggleable from the picker's \"Hidden\" button."
                                font.family: Theme.font; font.pixelSize: 11
                                color: Theme.inkS(0.35)
                            }

                            SubHead { text: "Tool behaviour" }
                            ToggleRow {
                                label: "Auto-run tools"
                                on: Settings.aiAutoMode
                                onToggle: w.setVal("aiAutoMode", !Settings.aiAutoMode)
                            }
                            Text {
                                width: parent.width; wrapMode: Text.WordWrap
                                text: Settings.aiAutoMode
                                      ? "Auto mode — the assistant runs shell commands and writes files without asking."
                                      : "Manual mode — shell commands and file writes need your approval each time."
                                font.family: Theme.font; font.pixelSize: 11
                                color: Theme.inkS(0.35)
                            }

                            SubHead { text: "Cost meter" }
                            Text {
                                width: parent.width; wrapMode: Text.WordWrap
                                text: "Token usage is always shown under the chat. Set prices ($ per 1M tokens) "
                                      + "for an optional running cost estimate. Leave at 0 to show tokens only."
                                font.family: Theme.font; font.pixelSize: 11
                                color: Theme.inkS(0.35)
                            }
                            Row {
                                width: parent.width; spacing: 12
                                Field {
                                    width: (parent.width - 12) / 2
                                    label: "Input  $ / 1M"
                                    value: "" + Settings.aiPriceIn
                                    placeholder: "0"
                                    onCommitted: w.setVal("aiPriceIn", parseFloat(v) || 0)
                                }
                                Field {
                                    width: (parent.width - 12) / 2
                                    label: "Output  $ / 1M"
                                    value: "" + Settings.aiPriceOut
                                    placeholder: "0"
                                    onCommitted: w.setVal("aiPriceOut", parseFloat(v) || 0)
                                }
                            }
                            Item { width: 1; height: 12 }
                        }

                        // ===================== MEMORY =====================
                        Column {
                            id: memCol
                            width: pane.width - paneScroll.gutter
                            visible: w.section === 7
                            spacing: 10

                            Text {
                                width: parent.width; wrapMode: Text.Wrap
                                text: "Long-term memory lets the assistant remember durable facts about you across "
                                      + "conversations. After each exchange a small model extracts facts, stores them "
                                      + "(optionally as embeddings), and the most relevant few are injected into future "
                                      + "chats — improving answers and reducing tokens versus replaying history."
                                font.family: Theme.font; font.pixelSize: 12
                                color: Theme.inkS(0.5)
                            }

                            ToggleRow {
                                label: "Enable memory"
                                on: Settings.memEnabled
                                onToggle: w.setVal("memEnabled", !Settings.memEnabled)
                            }

                            SubHead { text: "Fact extraction" }
                            Text {
                                width: parent.width; wrapMode: Text.Wrap
                                text: "A small/cheap model that reads each exchange and pulls out durable facts. "
                                      + "Use a local Ollama model to keep this free."
                                font.family: Theme.font; font.pixelSize: 11; color: Theme.inkS(0.4)
                            }
                            MemProviderRow {
                                label: "Provider"
                                value: Settings.memProvider
                                onPicked: w.setVal("memProvider", name)
                            }
                            Field {
                                label: "Extraction model"
                                value: Settings.memModel
                                placeholder: "e.g. llama3.2  ·  gpt-4o-mini  ·  claude-haiku-4-5"
                                onCommitted: w.setVal("memModel", (v || "").trim())
                            }

                            SubHead { text: "Embeddings (semantic retrieval)" }
                            Text {
                                width: parent.width; wrapMode: Text.Wrap
                                text: "An embedding model enables semantic recall (finds relevant memories even when "
                                      + "worded differently). Leave the model blank to use keyword matching only — works "
                                      + "with any provider, including Anthropic."
                                font.family: Theme.font; font.pixelSize: 11; color: Theme.inkS(0.4)
                            }
                            MemProviderRow {
                                label: "Provider"
                                value: Settings.memEmbedProvider
                                onPicked: w.setVal("memEmbedProvider", name)
                            }
                            Field {
                                label: "Embedding model"
                                value: Settings.memEmbedModel
                                placeholder: "e.g. nomic-embed-text  ·  text-embedding-3-small  (blank = lexical)"
                                onCommitted: w.setVal("memEmbedModel", (v || "").trim())
                            }

                            SubHead { text: "Retrieval & storage" }
                            NumRow {
                                label: "Inject top"; suffix: " memories"
                                value: Settings.memTopK; min: 1; max: 20
                                onChanged: w.setInt("memTopK", v)
                            }
                            NumRow {
                                label: "Store at most"; suffix: ""
                                value: Settings.memMaxStore; min: 20; max: 5000
                                onChanged: w.setInt("memMaxStore", v)
                            }

                            // connectivity test
                            Row {
                                width: parent.width; spacing: 10
                                Rectangle {
                                    width: 132; height: 34; radius: 10
                                    color: memTestHover.hovered ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.3)
                                                                : Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.16)
                                    border.width: 1; border.color: Theme.set.accent
                                    Row {
                                        anchors.centerIn: parent; spacing: 7
                                        Text { anchors.verticalCenter: parent.verticalCenter; text: "\u{f0e1e}"; font.family: Theme.iconFont; font.pixelSize: 14; color: Theme.set.text }
                                        Text { anchors.verticalCenter: parent.verticalCenter; text: "Test models"; font.family: Theme.font; font.pixelSize: 12; font.bold: true; color: Theme.set.text }
                                    }
                                    HoverHandler { id: memTestHover }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: AiService.testMemory() }
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: AiService.memTestState.length > 0
                                    text: AiService.memTestState === "testing" ? "testing…"
                                        : ("extract: " + (AiService.memTestResult.extractOk === true ? "✓" : AiService.memTestResult.extractOk === false ? "✗" : "–")
                                           + "    embed: " + (AiService.memTestResult.embedOk === true ? ("✓ " + (AiService.memTestResult.embedDim || "") + "d") : AiService.memTestResult.embedOk === false ? "✗" : "–"))
                                    font.family: Theme.font; font.pixelSize: 12
                                    color: Theme.inkS(0.7)
                                }
                            }
                            Text {
                                width: parent.width; wrapMode: Text.Wrap
                                visible: AiService.memTestState === "done" && (AiService.memTestResult.error || "").length > 0
                                text: AiService.memTestResult.error || ""
                                font.family: Theme.font; font.pixelSize: 11; color: "#ff8a80"
                            }

                            // stored memories
                            Item {
                                width: parent.width; height: 28
                                Text {
                                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                    text: "Stored memories (" + (AiService.memories || []).length + ")"
                                    font.family: Theme.font; font.pixelSize: 13; font.bold: true; color: Theme.inkS(0.82)
                                }
                                Rectangle {
                                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                    visible: (AiService.memories || []).length > 0
                                    width: 78; height: 26; radius: 8
                                    color: clrHover.hovered ? Qt.rgba(1, 0.42, 0.36, 0.2) : Theme.inkS(0.05)
                                    border.width: 1; border.color: Qt.rgba(1, 0.42, 0.36, 0.3)
                                    Text { anchors.centerIn: parent; text: "Clear all"; font.family: Theme.font; font.pixelSize: 11; font.bold: true; color: "#ff8a80" }
                                    HoverHandler { id: clrHover }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: AiService.clearMemories() }
                                }
                            }
                            Text {
                                width: parent.width
                                visible: (AiService.memories || []).length === 0
                                text: "No memories yet. They appear automatically as you chat (with memory enabled), or add one below."
                                wrapMode: Text.Wrap
                                font.family: Theme.font; font.pixelSize: 11; color: Theme.inkS(0.35)
                            }
                            Repeater {
                                model: AiService.memories || []
                                Rectangle {
                                    required property var modelData
                                    width: parent.width
                                    radius: 10
                                    color: Theme.inkS(0.04)
                                    border.width: 1; border.color: Theme.inkS(0.08)
                                    implicitHeight: Math.max(40, memText.implicitHeight + 18)
                                    Text {
                                        id: memText
                                        anchors.left: parent.left; anchors.leftMargin: 12
                                        anchors.right: memDel.left; anchors.rightMargin: 8
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData.text; wrapMode: Text.Wrap
                                        font.family: Theme.font; font.pixelSize: 12; color: Theme.set.text
                                    }
                                    Rectangle {
                                        id: memDel
                                        anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                                        width: 26; height: 26; radius: 13
                                        color: memDelHover.hovered ? Qt.rgba(1, 0.42, 0.36, 0.2) : "transparent"
                                        Text { anchors.centerIn: parent; text: "\u{f0a7a}"; font.family: Theme.iconFont; font.pixelSize: 14; color: Qt.rgba(1, 0.5, 0.5, 0.85) }
                                        HoverHandler { id: memDelHover }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: AiService.deleteMemory(modelData.id) }
                                    }
                                }
                            }
                            // add a memory manually
                            Field {
                                id: addMemFld
                                label: "Add a memory"
                                placeholder: "e.g. The user prefers dark mode and tabs over spaces"
                                onCommitted: { if ((v || "").trim().length) { AiService.addMemory(v.trim()); addMemFld.currentText = "" } }
                            }
                            Item { width: 1; height: 12 }
                        }

                        // ===================== DEFAULT APPS =====================
                        Column {
                            id: appsCol
                            width: pane.width - paneScroll.gutter
                            visible: w.section === 8
                            spacing: 8

                            Item {
                                width: parent.width; height: introApps.implicitHeight
                                Text {
                                    id: introApps
                                    anchors.left: parent.left
                                    anchors.right: refreshApps.left; anchors.rightMargin: 12
                                    wrapMode: Text.WordWrap
                                    text: "Choose the terminal, file manager and browser opened by the keyboard "
                                          + "shortcuts (SUPER+Return, SUPER+F, SUPER+B). Every list is detected live "
                                          + "from your installed apps — install a new one and it shows up here."
                                    font.family: Theme.font; font.pixelSize: 13
                                    color: Theme.inkS(0.55)
                                }
                                Rectangle {
                                    id: refreshApps
                                    anchors.right: parent.right; anchors.top: parent.top
                                    width: 34; height: 34; radius: 9
                                    color: rfAppsHover.hovered ? Theme.inkS(0.12) : Theme.inkS(0.06)
                                    border.width: 1; border.color: Theme.inkS(0.1)
                                    Text {
                                        anchors.centerIn: parent; text: "\u{f0450}"
                                        font.family: Theme.iconFont; font.pixelSize: 15; color: Theme.set.text
                                    }
                                    HoverHandler { id: rfAppsHover }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.detectApps() }
                                }
                            }

                            AppPickerRow { title: "Terminal";     glyph: "\u{f018d}"; role: "terminal";    settingKey: "defaultTerminal";    apps: w.appInfo.terminal    || [] }
                            AppPickerRow { title: "File manager"; glyph: "\u{f024b}"; role: "fileManager"; settingKey: "defaultFileManager"; apps: w.appInfo.fileManager || [] }
                            AppPickerRow { title: "Browser";      glyph: "\u{f059f}"; role: "browser";     settingKey: "defaultBrowser";     apps: w.appInfo.browser     || [] }

                            Item { width: 1; height: 6 }
                            Text {
                                width: parent.width; wrapMode: Text.WordWrap
                                text: "Selecting an app rewrites the matching variable in keybindings.conf and "
                                      + "reloads Hyprland, so the shortcut uses it right away."
                                font.family: Theme.font; font.pixelSize: 11; color: Theme.inkS(0.35)
                            }
                            Item { width: 1; height: 12 }
                        }
                    }
                }
            }
        }

        // ============== folder browser overlay (pick a directory) ==============
        Item {
            id: folderBrowser
            anchors.fill: parent
            visible: w.browseOpen
            opacity: w.browseOpen ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 130 } }
            z: 50

            Rectangle {
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.5)
                MouseArea { anchors.fill: parent; onClicked: w.browseOpen = false }
            }

            // counts images in the candidate folder so the user can confirm at a glance
            FolderListModel {
                id: browseImgModel
                folder: "file://" + w.browsePath
                nameFilters: ["*.jpg", "*.jpeg", "*.png", "*.webp"]
                showDirs: false
                sortField: FolderListModel.Name
            }

            Rectangle {
                anchors.centerIn: parent
                width: 560; height: 520; radius: 20
                color: Theme.set.popupBg
                border.width: 1; border.color: Theme.set.popupBorder
                scale: w.browseOpen ? 1 : 0.96
                Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                MouseArea { anchors.fill: parent }   // swallow clicks (keep overlay open)

                Column {
                    anchors.fill: parent; anchors.margins: 18
                    spacing: 12

                    // header
                    Item {
                        width: parent.width; height: 30
                        Text {
                            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                            text: "Choose wallpapers folder"
                            font.family: Theme.font; font.pixelSize: 17; font.bold: true; color: Theme.set.text
                        }
                        Rectangle {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            width: 28; height: 28; radius: 14
                            color: fbCloseHover.hovered ? Theme.inkS(0.12) : Theme.inkS(0.05)
                            Text { anchors.centerIn: parent; text: "\u{f0156}"; font.family: Theme.iconFont; font.pixelSize: 14; color: Theme.set.text }
                            HoverHandler { id: fbCloseHover }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.browseOpen = false }
                        }
                    }

                    // path bar: up button + current location
                    Rectangle {
                        width: parent.width; height: 40; radius: 10
                        color: Theme.inkS(0.05); border.width: 1; border.color: Theme.inkS(0.08)
                        Row {
                            anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 12; spacing: 8
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 30; height: 30; radius: 8
                                color: fbUpHover.hovered ? Theme.inkS(0.12) : Theme.inkS(0.06)
                                Text { anchors.centerIn: parent; text: "\u{f005d}"; font.family: Theme.iconFont; font.pixelSize: 16; color: Theme.set.text }
                                HoverHandler { id: fbUpHover }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.browseParent() }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 46; elide: Text.ElideMiddle
                                text: w.browsePath
                                font.family: Theme.font; font.pixelSize: 12; color: Theme.inkS(0.7)
                            }
                        }
                    }

                    // subdirectory list
                    Rectangle {
                        width: parent.width
                        height: parent.height - 30 - 40 - 44 - 36
                        radius: 12; clip: true
                        color: Theme.inkS(0.03); border.width: 1; border.color: Theme.inkS(0.07)
                        ListView {
                            id: dirList
                            anchors.fill: parent; anchors.margins: 6
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: SlimScrollBar {}
                            model: FolderListModel {
                                id: dirModel
                                folder: "file://" + w.browsePath
                                showDirs: true; showFiles: false
                                showDotAndDotDot: false; showHidden: false
                                sortField: FolderListModel.Name
                            }
                            delegate: Rectangle {
                                id: dirRow
                                required property string filePath
                                required property string fileName
                                width: dirList.width; height: 38; radius: 9
                                color: dirHover.hovered ? Theme.inkS(0.07) : "transparent"
                                Row {
                                    anchors.fill: parent; anchors.leftMargin: 10; spacing: 10
                                    Text { anchors.verticalCenter: parent.verticalCenter; text: "\u{f024b}"; font.family: Theme.iconFont; font.pixelSize: 17; color: Theme.set.accent }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: dirRow.fileName
                                        font.family: Theme.font; font.pixelSize: 13; color: Theme.set.text
                                    }
                                }
                                Text {
                                    anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                                    text: "\u{f0142}"; font.family: Theme.iconFont; font.pixelSize: 15; color: Theme.inkS(0.3)
                                }
                                HoverHandler { id: dirHover }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.browsePath = dirRow.filePath }
                            }
                        }
                        Text {
                            anchors.centerIn: parent
                            visible: dirModel.count === 0
                            text: "No subfolders here"
                            font.family: Theme.font; font.pixelSize: 12; color: Theme.inkS(0.35)
                        }
                    }

                    // footer: image count + use-this-folder
                    Item {
                        width: parent.width; height: 36
                        Text {
                            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                            text: browseImgModel.count + (browseImgModel.count === 1 ? " wallpaper" : " wallpapers") + " here"
                            font.family: Theme.font; font.pixelSize: 12
                            color: browseImgModel.count > 0 ? Theme.set.clockFg : Theme.inkS(0.4)
                        }
                        Rectangle {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            width: 150; height: 34; radius: 10
                            color: fbUseHover.hovered ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.35)
                                                       : Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.2)
                            border.width: 1; border.color: Theme.set.accent
                            Row {
                                anchors.centerIn: parent; spacing: 7
                                Text { anchors.verticalCenter: parent.verticalCenter; text: "\u{f012c}"; font.family: Theme.iconFont; font.pixelSize: 15; color: Theme.set.text }
                                Text { anchors.verticalCenter: parent.verticalCenter; text: "Use this folder"; font.family: Theme.font; font.pixelSize: 12; font.bold: true; color: Theme.set.text }
                            }
                            HoverHandler { id: fbUseHover }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.browseCommit() }
                        }
                    }
                }
            }

        }

        // floating drag ghost — lives in the window-filling FocusScope so its x/y are in
        // scene coords (matching w.dragX/dragY), overlaying the whole card while dragging.
        Item {
            id: dragLayer
            anchors.fill: parent
            z: 5000
            visible: w.dragKey !== ""
            Rectangle {
                id: dragGhost
                x: w.dragX - w.dragHotX
                y: w.dragY - w.dragHotY
                width: gRow.implicitWidth + 24; height: 38; radius: 11
                color: Qt.rgba(0.16, 0.16, 0.2, 0.98)
                border.width: 1; border.color: Theme.set.accent
                Row {
                    id: gRow
                    anchors.centerIn: parent
                    spacing: 9
                    Grid {
                        anchors.verticalCenter: parent.verticalCenter
                        columns: 2; rowSpacing: 3; columnSpacing: 3
                        Repeater { model: 6; Rectangle { width: 3; height: 3; radius: 1.5; color: Theme.inkS(0.45) } }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: (w.moduleMeta[w.dragKey] || ({ glyph: "" })).glyph
                        font.family: Theme.iconFont; font.pixelSize: 16; color: Theme.set.accent
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: (w.moduleMeta[w.dragKey] || ({ name: "" })).name
                        font.family: Theme.font; font.pixelSize: 13; color: Theme.set.text
                    }
                }
            }
        }
    }

    function cycleFont(delta) {
        var i = w.fontChoices.indexOf(Settings.fontFamily)
        if (i < 0) i = 0
        i = (i + delta + w.fontChoices.length) % w.fontChoices.length
        Settings.fontFamily = w.fontChoices[i]
        Settings.save()
    }

    // ---- inline helpers ----
    // A theme as a clickable card: the name, and the palette itself as a swatch
    // strip. Names alone ("Everforest", "Decay") tell you nothing about what you
    // are about to apply to the whole desktop.
    // One palette slot: the live colour, editable, with a reset that appears
    // only once the slot actually differs from the theme.
    component PaletteRow: Item {
        id: pr
        property string label: ""
        property string slot: ""
        readonly property string override: Settings.paletteSlot(pr.slot)
        readonly property string effective:
            pr.override !== "" ? pr.override : w.slotDefault(pr.slot)
        height: 44

        ColorField {
            id: pf
            anchors.left: parent.left
            anchors.right: resetBtn.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            label: pr.label
            value: pr.effective
            onEdited: { Settings.setPaletteSlot(pr.slot, hex); w.applyTheme() }
        }

        Text {
            id: resetBtn
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 20
            horizontalAlignment: Text.AlignHCenter
            visible: pr.override !== ""
            text: "\u{f0450}"
            font.family: Theme.iconFont; font.pixelSize: 13
            color: rstMa.containsMouse ? Theme.set.accent : Theme.inkS(0.4)
            MouseArea {
                id: rstMa
                anchors.fill: parent
                anchors.margins: -5
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { Settings.setPaletteSlot(pr.slot, ""); w.applyTheme() }
            }
        }
    }

    component ThemeCard: Rectangle {
        id: tc
        property var pal
        property bool selected: false
        signal clicked

        height: 62
        radius: 12
        color: tc.pal.base
        border.width: tc.selected ? 2 : 1
        border.color: tc.selected ? Theme.set.accent : Theme.inkS(0.10)

        Column {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            spacing: 7

            Text {
                text: tc.pal.name
                font.family: Theme.font; font.pixelSize: 12; font.bold: true
                // Read off the card's OWN palette, not the settings window's:
                // the card is a preview, so a light theme must look light even
                // while the settings window is dark.
                color: tc.pal.text
                elide: Text.ElideRight
                width: parent.width - 18
            }

            Row {
                spacing: 4
                Repeater {
                    model: [tc.pal.accent, tc.pal.red, tc.pal.green, tc.pal.yellow,
                            tc.pal.blue, tc.pal.magenta, tc.pal.cyan, tc.pal.surface]
                    Rectangle {
                        width: 16; height: 8; radius: 3
                        color: modelData
                    }
                }
            }
        }

        Text {
            anchors.right: parent.right; anchors.top: parent.top
            anchors.rightMargin: 9; anchors.topMargin: 7
            visible: tc.selected
            text: "\u{f012c}"
            font.family: Theme.iconFont; font.pixelSize: 13
            color: Theme.set.accent
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: tc.clicked()
        }
    }

    // One surface's theme pin. Collapsed it shows the current choice; tapping
    // expands the full catalogue inline. An inline accordion rather than a popup
    // menu because fifteen entries in a cycle button is unusable and a dropdown
    // would be the only popup-over-popup in the app.
    component SurfaceThemeRow: Column {
        id: sr
        property string label: ""
        property string hint: ""
        property string value: ""          // "" = follow the system theme
        property bool expanded: false
        signal pick(string id)

        spacing: 6

        Rectangle {
            width: sr.width; height: sr.hint !== "" ? 46 : 38
            radius: 9
            color: srMa.containsMouse ? Theme.inkS(0.07) : Theme.inkS(0.035)

            Column {
                anchors.left: parent.left; anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1
                Text {
                    text: sr.label
                    font.family: Theme.font; font.pixelSize: 13
                    color: Theme.set.text
                }
                Text {
                    visible: sr.hint !== ""
                    text: sr.hint
                    font.family: Theme.font; font.pixelSize: 10
                    color: Theme.inkS(0.38)
                }
            }

            Row {
                anchors.right: parent.right; anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 7
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: sr.value === "" ? "Follow system" : Themes.nameOf(sr.value)
                    font.family: Theme.font; font.pixelSize: 12
                    font.bold: sr.value !== ""
                    color: sr.value === "" ? Theme.inkS(0.45) : Theme.set.accent
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: sr.expanded ? "\u{f0143}" : "\u{f0140}"
                    font.family: Theme.iconFont; font.pixelSize: 12
                    color: Theme.inkS(0.4)
                }
            }

            MouseArea {
                id: srMa
                anchors.fill: parent; hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: sr.expanded = !sr.expanded
            }
        }

        Flow {
            width: sr.width
            visible: sr.expanded
            spacing: 6
            bottomPadding: 6

            Repeater {
                // "Follow system" is first and is an entry like any other, so
                // un-pinning a surface is the same gesture as pinning it.
                model: [{ id: "", name: "Follow system" }].concat(Themes.list)
                Rectangle {
                    height: 26
                    width: chipT.implicitWidth + 28
                    radius: 8
                    color: sr.value === modelData.id ? Theme.set.accent
                         : chipMa.containsMouse ? Theme.inkS(0.12) : Theme.inkS(0.06)

                    Row {
                        anchors.centerIn: parent
                        spacing: 6
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: modelData.id !== ""
                            width: 8; height: 8; radius: 4
                            color: modelData.id !== "" ? modelData.accent : "transparent"
                        }
                        Text {
                            id: chipT
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.name
                            font.family: Theme.font; font.pixelSize: 11
                            font.bold: sr.value === modelData.id
                            color: sr.value === modelData.id
                                 ? Theme.on(Theme.set, Theme.set.accent) : Theme.set.text
                        }
                    }

                    MouseArea {
                        id: chipMa
                        anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { sr.pick(modelData.id); sr.expanded = false }
                    }
                }
            }
        }
    }

    component SubHead: Text {
        topPadding: 14
        font.family: Theme.font; font.pixelSize: 11; font.bold: true
        color: Theme.inkS(0.4)
        // letter-spaced section label
    }

    // provider chooser for the memory tab — a label + chips of configured providers
    // ("Active chat" = empty value, meaning reuse whatever the chat is using)
    component MemProviderRow: Column {
        id: mpr
        property string label: ""
        property string value: ""
        signal picked(string name)
        width: parent ? parent.width : 360
        spacing: 6
        Text {
            text: mpr.label
            font.family: Theme.font; font.pixelSize: 11; font.bold: true
            color: Theme.inkS(0.5)
        }
        Flow {
            width: parent.width; spacing: 7
            Repeater {
                model: [""].concat((Settings.aiProviders || []).map(function (p) { return p.name }))
                Rectangle {
                    required property var modelData
                    readonly property bool sel: mpr.value === modelData
                    height: 30; radius: 9
                    width: mprT.implicitWidth + 22
                    color: sel ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.18) : Theme.inkS(0.06)
                    border.width: 1; border.color: sel ? Theme.set.accent : Theme.inkS(0.1)
                    Text {
                        id: mprT
                        anchors.centerIn: parent
                        text: modelData === "" ? "Active chat" : modelData
                        font.family: Theme.font; font.pixelSize: 12; font.bold: parent.sel
                        color: parent.sel ? Theme.set.text : Theme.inkS(0.7)
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: mpr.picked(modelData) }
                }
            }
        }
    }

    // one default-app role — a header (icon + title + current command) and a wrap of
    // chips for each installed app of that role. The selected chip is the one whose
    // command is currently effective. Data (`apps`) comes from live .desktop detection.
    component AppPickerRow: Column {
        id: apr
        property string title: ""
        property string glyph: ""
        property string role: ""
        property string settingKey: ""
        property var apps: []
        readonly property string cur: w.appCurrent(apr.role)
        width: parent ? parent.width : 360
        spacing: 8
        topPadding: 8

        Row {
            width: parent.width; spacing: 9
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: apr.glyph; font.family: Theme.iconFont; font.pixelSize: 16; color: Theme.set.accent
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: apr.title; font.family: Theme.font; font.pixelSize: 14; font.bold: true; color: Theme.set.text
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: apr.cur.length ? ("· " + apr.cur) : "· not set"
                font.family: Theme.font; font.pixelSize: 11; color: Theme.inkS(0.4)
            }
        }

        Text {
            visible: apr.apps.length === 0
            text: "No " + apr.title.toLowerCase() + " found on this system."
            font.family: Theme.font; font.pixelSize: 12; color: Theme.inkS(0.4)
        }

        Flow {
            width: parent.width; spacing: 8
            visible: apr.apps.length > 0
            Repeater {
                model: apr.apps
                Rectangle {
                    id: chip
                    required property var modelData
                    readonly property bool sel: apr.cur === (modelData.cmd || "")
                    height: 34; radius: 10
                    width: chipRow.implicitWidth + 24
                    color: sel ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.18) : Theme.inkS(0.06)
                    border.width: 1; border.color: sel ? Theme.set.accent : Theme.inkS(0.1)
                    Behavior on color { ColorAnimation { duration: 110 } }
                    Row {
                        id: chipRow
                        anchors.centerIn: parent; spacing: 7
                        Text {
                            visible: chip.sel
                            anchors.verticalCenter: parent.verticalCenter
                            text: "\u{f012c}"; font.family: Theme.iconFont; font.pixelSize: 13; color: Theme.set.accent
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: chip.modelData.name || chip.modelData.cmd || "?"
                            font.family: Theme.font; font.pixelSize: 13; font.bold: chip.sel
                            color: chip.sel ? Theme.set.text : Theme.inkS(0.8)
                        }
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: w.appPick(apr.role, apr.settingKey, chip.modelData.cmd || "")
                    }
                }
            }
        }
    }

    component Stepper: Rectangle {
        property string glyph: ""
        signal trigger()
        width: 32; height: 32; radius: 9
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        color: stHover.hovered ? Theme.inkS(0.12) : Theme.inkS(0.06)
        border.width: 1; border.color: Theme.inkS(0.1)
        Behavior on color { ColorAnimation { duration: 100 } }
        Text {
            anchors.centerIn: parent
            text: parent.glyph
            font.family: Theme.iconFont; font.pixelSize: 14
            color: Theme.set.text
        }
        HoverHandler { id: stHover }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.trigger() }
    }

    component NumRow: Item {
        id: nr
        property string label: ""
        property string suffix: " px"
        property int value: 0
        property int min: 0
        property int max: 100
        signal changed(int v)
        width: parent ? parent.width : 360
        height: 44
        Text {
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            width: 150; text: nr.label
            font.family: Theme.font; font.pixelSize: 13
            color: Theme.inkS(0.82)
        }
        Row {
            anchors.left: parent.left; anchors.leftMargin: 158
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Stepper { glyph: "\u{f0374}"; onTrigger: if (nr.value > nr.min) nr.changed(nr.value - 1) }
            Rectangle {
                width: 56; height: 32; radius: 9
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.inkS(0.06)
                border.width: 1; border.color: Theme.inkS(0.1)
                Text {
                    anchors.centerIn: parent
                    text: nr.value + nr.suffix
                    font.family: Theme.font; font.pixelSize: 13; font.bold: true
                    color: Theme.set.text
                }
            }
            Stepper { glyph: "\u{f0415}"; onTrigger: if (nr.value < nr.max) nr.changed(nr.value + 1) }
        }
    }

    component ToggleRow: Item {
        id: tr
        property string label: ""
        property bool on: false
        signal toggle()
        width: parent ? parent.width : 360
        height: 44
        Text {
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            width: 150; text: tr.label
            font.family: Theme.font; font.pixelSize: 13
            color: Theme.inkS(0.82)
        }
        Rectangle {
            anchors.left: parent.left; anchors.leftMargin: 158
            anchors.verticalCenter: parent.verticalCenter
            width: 46; height: 26; radius: 13
            color: tr.on ? Theme.set.accent : Theme.inkS(0.14)
            Behavior on color { ColorAnimation { duration: 140 } }
            Rectangle {
                width: 20; height: 20; radius: 10; color: Theme.set.text
                anchors.verticalCenter: parent.verticalCenter
                x: tr.on ? parent.width - width - 3 : 3
                Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            }
            MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: tr.toggle() }
        }
    }

    component SideBtn: Rectangle {
        id: sbtn
        property string label: ""
        property string side: "left"
        readonly property bool sel: Settings.sidebarSide === side
        width: 72; height: 32; radius: 9
        color: sel ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.18) : Theme.inkS(0.06)
        border.width: 1; border.color: sel ? Theme.set.accent : Theme.inkS(0.1)
        Behavior on color { ColorAnimation { duration: 110 } }
        Text {
            anchors.centerIn: parent
            text: sbtn.label
            font.family: Theme.font; font.pixelSize: 13; font.bold: sbtn.sel
            color: sbtn.sel ? Theme.set.text : Theme.inkS(0.7)
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: { Settings.sidebarSide = sbtn.side; Settings.save() }
        }
    }

    // labelled text field (used by the AI section); commits on focus-out
    component Field: Column {
        id: fld
        property string label: ""
        property string value: ""
        property string placeholder: ""
        property bool secret: false
        property bool reveal: false
        property alias currentText: fldInput.text   // live text (before focus-out commit)
        signal committed(string v)
        width: parent ? parent.width : 360
        spacing: 5
        opacity: fld.enabled ? 1 : 0.45   // dim when disabled (e.g. locked key store)
        Text {
            text: fld.label
            font.family: Theme.font; font.pixelSize: 11; font.bold: true
            color: Theme.inkS(0.5)
        }
        Rectangle {
            width: parent.width; height: 38; radius: 10
            color: Theme.inkS(0.06)
            border.width: 1
            border.color: fldInput.activeFocus ? Theme.set.accent : Theme.inkS(0.1)
            Row {
                anchors.fill: parent
                anchors.leftMargin: 12; anchors.rightMargin: 8
                TextField {
                    id: fldInput
                    width: parent.width - (fld.secret ? 32 : 0)
                    anchors.verticalCenter: parent.verticalCenter
                    text: fld.value
                    placeholderText: fld.placeholder
                    placeholderTextColor: Theme.inkS(0.3)
                    color: Theme.set.text
                    font.family: Theme.font; font.pixelSize: 13
                    echoMode: fld.secret && !fld.reveal ? TextInput.Password : TextInput.Normal
                    background: null
                    verticalAlignment: TextInput.AlignVCenter
                    onEditingFinished: fld.committed(text)
                }
                Text {
                    visible: fld.secret
                    anchors.verticalCenter: parent.verticalCenter
                    width: 24; horizontalAlignment: Text.AlignHCenter
                    text: fld.reveal ? "\u{f0209}" : "\u{f0208}"
                    font.family: Theme.iconFont; font.pixelSize: 15
                    color: Theme.inkS(0.5)
                    MouseArea { anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: fld.reveal = !fld.reveal }
                }
            }
        }
    }

    // openai / anthropic selector segment
    component KindBtn: Rectangle {
        id: kb
        property string label: ""
        property string kind: "openai"
        property int idx: -1
        property string cur: ""
        readonly property bool sel: cur === kind
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        width: kbT.implicitWidth + 22; height: 30; radius: 9
        color: sel ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.18) : Theme.inkS(0.06)
        border.width: 1; border.color: sel ? Theme.set.accent : Theme.inkS(0.1)
        Behavior on color { ColorAnimation { duration: 110 } }
        Text {
            id: kbT
            anchors.centerIn: parent
            text: kb.label
            font.family: Theme.font; font.pixelSize: 12; font.bold: kb.sel
            color: kb.sel ? Theme.set.text : Theme.inkS(0.7)
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.aiSet(kb.idx, "kind", kb.kind) }
    }

    // one editable AI provider — collapsible (click the header to expand/collapse)
    component ProviderCard: Rectangle {
        id: pc
        required property int index
        required property string name
        required property string kind
        required property string endpoint
        required property string apiKey
        required property string modelId
        width: parent ? parent.width : 360
        radius: 14
        color: Theme.inkS(0.04)
        border.width: 1; border.color: Theme.inkS(0.09)
        clip: true
        implicitHeight: pcCol.implicitHeight + 24
        Behavior on implicitHeight { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

        property bool expanded: true
        property bool modelsExpanded: false
        // start collapsed once a provider looks configured; expanded while incomplete
        Component.onCompleted: pc.expanded = (pc.name.length === 0 || pc.modelId.length === 0)

        // this card's view of the shared test result
        readonly property bool tested:     AiService.testName === pc.name && pc.name.length > 0
        readonly property bool testingNow: tested && AiService.testState === "testing"
        readonly property bool testedOk:   tested && AiService.testState === "ok"
        readonly property bool testedFail: tested && AiService.testState === "fail"

        // Test/refresh: commit the API-key field's LIVE text first (clicking a button
        // doesn't blur the field, so its focus-out commit never fires), then test with it.
        function commitAndTest() {
            var k = keyFld.currentText
            if (k.length > 0) {
                if (AiService.secretsExists) AiService.setSecret("provider", pc.name, k)
                else w.aiSet(pc.index, "apiKey", k)
            }
            var inlineKey = k.length > 0 ? k : (AiService.secretsExists ? "" : pc.apiKey)
            AiService.testProvider({ name: pc.name, kind: pc.kind, endpoint: pc.endpoint, apiKey: inlineKey })
        }

        Column {
            id: pcCol
            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
            anchors.margins: 14
            spacing: 10

            // ---- header (always visible; click toggles expand) ----
            Item {
                width: parent.width; height: 32
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: pc.expanded = !pc.expanded }
                Row {
                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                    spacing: 9
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: pc.expanded ? "\u{f0143}" : "\u{f0140}"   // chevron up / down
                        font.family: Theme.iconFont; font.pixelSize: 16
                        color: Theme.inkS(0.55)
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: pc.name.length ? pc.name : "Unnamed provider"
                        font.family: Theme.font; font.pixelSize: 14; font.bold: true
                        color: Theme.set.text
                    }
                }
                Row {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    spacing: 10
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !pc.expanded
                        text: (pc.kind === "anthropic" ? "Anthropic" : "OpenAI")
                              + (pc.modelId.length ? " · " + pc.modelId : " · no model")
                        font.family: Theme.font; font.pixelSize: 11
                        color: Theme.inkS(0.4)
                    }
                    Rectangle {
                        width: 30; height: 30; radius: 8
                        anchors.verticalCenter: parent.verticalCenter
                        color: delPHover.hovered ? Qt.rgba(1, 0.42, 0.36, 0.18) : Theme.inkS(0.05)
                        border.width: 1; border.color: Qt.rgba(1, 0.42, 0.36, 0.3)
                        Text { anchors.centerIn: parent; text: "\u{f0a7a}"; font.family: Theme.iconFont; font.pixelSize: 14; color: "#ff8a80" }
                        HoverHandler { id: delPHover }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.aiRemove(pc.index) }
                    }
                }
            }

            // ---- body (shown when expanded) ----
            Column {
                width: parent.width
                spacing: 10
                visible: pc.expanded

                Field { label: "Name"; value: pc.name; placeholder: "My provider"; onCommitted: w.aiSet(pc.index, "name", v) }
                Row {
                    spacing: 8
                    Text { anchors.verticalCenter: parent.verticalCenter; width: 48; text: "Type"; font.family: Theme.font; font.pixelSize: 11; font.bold: true; color: Theme.inkS(0.5) }
                    KindBtn { label: "OpenAI"; kind: "openai"; idx: pc.index; cur: pc.kind }
                    KindBtn { label: "Anthropic"; kind: "anthropic"; idx: pc.index; cur: pc.kind }
                    KindBtn { label: "Ollama"; kind: "ollama"; idx: pc.index; cur: pc.kind }
                }
                Field { label: "Endpoint"; value: pc.endpoint; placeholder: "https://api.openai.com/v1   ·   http://127.0.0.1:11434 (Ollama)"; onCommitted: w.aiSet(pc.index, "endpoint", v) }
                Field {
                    id: keyFld
                    label: AiService.secretsExists ? "API key  ·  encrypted" : "API key  ·  blank for local (Ollama)"
                    secret: true
                    enabled: !AiService.secretsLocked()
                    value: AiService.secretsExists ? "" : pc.apiKey
                    placeholder: AiService.secretsExists
                        ? (AiService.isKeyed(pc.name) ? "•••••••  saved (type to replace)" : "Enter API key")
                        : "sk-…"
                    onCommitted: {
                        if (AiService.secretsExists) { if (v.length) AiService.setSecret("provider", pc.name, v) }
                        else w.aiSet(pc.index, "apiKey", v)
                    }
                }

                // ---- test connection + result ----
                Row {
                    width: parent.width
                    spacing: 10
                    Rectangle {
                        width: 132; height: 34; radius: 10
                        anchors.verticalCenter: parent.verticalCenter
                        color: testHover.hovered && !pc.testingNow ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.24)
                                                                   : Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.14)
                        border.width: 1; border.color: Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.45)
                        Row {
                            anchors.centerIn: parent; spacing: 7
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !pc.testingNow
                                text: "\u{f0241}"
                                font.family: Theme.iconFont; font.pixelSize: 14; color: Theme.set.accent
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: pc.testingNow
                                text: "\u{f0450}"
                                font.family: Theme.iconFont; font.pixelSize: 14; color: Theme.set.accent
                                RotationAnimation on rotation { running: pc.testingNow; loops: Animation.Infinite; from: 0; to: 360; duration: 800 }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: pc.testingNow ? "Testing…" : "Test provider"
                                font.family: Theme.font; font.pixelSize: 12; font.bold: true; color: Theme.set.text
                            }
                        }
                        HoverHandler { id: testHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            enabled: !pc.testingNow
                            onClicked: pc.commitAndTest()
                        }
                    }
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        visible: pc.testedOk || pc.testedFail
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: pc.testedOk ? "\u{f012c}" : "\u{f0156}"
                            font.family: Theme.iconFont; font.pixelSize: 15
                            color: pc.testedOk ? Theme.set.clockFg : "#ff7a7a"
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 210; elide: Text.ElideRight
                            text: pc.testedOk ? ("Connected — " + (AiService.testModels || []).length + " models")
                                              : ("Failed: " + AiService.testError)
                            font.family: Theme.font; font.pixelSize: 12
                            color: pc.testedOk ? Theme.set.clockFg : "#ff9a9a"
                        }
                    }
                }

                // ---- collapsible model picker (from the tested provider's models) ----
                Rectangle {
                    visible: pc.testedOk && (AiService.testModels || []).length > 0
                    width: parent.width; height: 36; radius: 10
                    color: mpHover.hovered ? Theme.inkS(0.09) : Theme.inkS(0.05)
                    border.width: 1; border.color: Theme.inkS(0.1)
                    Text {
                        anchors.left: parent.left; anchors.leftMargin: 12; anchors.verticalCenter: parent.verticalCenter
                        text: "Choose a default model  (" + (AiService.testModels || []).length + ")"
                        font.family: Theme.font; font.pixelSize: 12; font.bold: true; color: Theme.set.text
                    }
                    Text {
                        anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                        text: pc.modelsExpanded ? "\u{f0143}" : "\u{f0140}"
                        font.family: Theme.iconFont; font.pixelSize: 15; color: Theme.inkS(0.6)
                    }
                    HoverHandler { id: mpHover }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: pc.modelsExpanded = !pc.modelsExpanded }
                    // refresh — re-fetch the model list (catches added/removed/deprecated models)
                    Rectangle {
                        anchors.right: parent.right; anchors.rightMargin: 38; anchors.verticalCenter: parent.verticalCenter
                        width: 26; height: 26; radius: 7
                        color: refrHover.hovered ? Theme.inkS(0.14) : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: "\u{f0450}"
                            font.family: Theme.iconFont; font.pixelSize: 14
                            color: pc.testingNow ? Theme.set.accent : Theme.inkS(0.7)
                            RotationAnimation on rotation { running: pc.testingNow; loops: Animation.Infinite; from: 0; to: 360; duration: 800 }
                        }
                        HoverHandler { id: refrHover }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            enabled: !pc.testingNow
                            onClicked: pc.commitAndTest()
                        }
                    }
                }
                Rectangle {
                    visible: pc.modelsExpanded && pc.testedOk && (AiService.testModels || []).length > 0
                    width: parent.width
                    height: Math.min((AiService.testModels || []).length * 34 + 8, 184)
                    radius: 10
                    color: Qt.rgba(0, 0, 0, 0.22)
                    border.width: 1; border.color: Theme.inkS(0.07)
                    ListView {
                        id: modelsList
                        anchors.fill: parent; anchors.margins: 4
                        clip: true; spacing: 2
                        model: AiService.testModels
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: SlimScrollBar { id: mlScroll }
                        delegate: Rectangle {
                            required property var modelData
                            width: modelsList.width - (modelsList.contentHeight > modelsList.height ? mlScroll.gutter : 0)
                            height: 32; radius: 7
                            readonly property bool sel: modelData === pc.modelId
                            color: sel ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.22)
                                 : mHover.hovered ? Theme.inkS(0.07) : "transparent"
                            Text {
                                anchors.left: parent.left; anchors.leftMargin: 10
                                anchors.right: tick.left; anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData; elide: Text.ElideRight
                                font.family: Theme.font; font.pixelSize: 12
                                color: Theme.set.text
                            }
                            Text {
                                id: tick
                                anchors.right: parent.right; anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                visible: parent.sel
                                text: "\u{f012c}"
                                font.family: Theme.iconFont; font.pixelSize: 13; color: Theme.set.accent
                            }
                            HoverHandler { id: mHover }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: { w.aiSet(pc.index, "modelId", modelData); pc.modelsExpanded = false } }
                        }
                    }
                }

                Field { label: "Default model"; value: pc.modelId; placeholder: "gpt-4o-mini"; onCommitted: w.aiSet(pc.index, "modelId", v) }
            }
        }
    }

    // ---- a tiny module glyph in the live preview ----
    component PrevPill: Rectangle {
        property string mkey: ""
        readonly property var meta: w.moduleMeta[mkey] || ({ glyph: "" })
        width: 21; height: 21; radius: 6
        color: Qt.rgba(0.19, 0.19, 0.23, 1)
        Text {
            anchors.centerIn: parent
            text: parent.meta.glyph
            font.family: Theme.iconFont; font.pixelSize: 11
            color: parent.mkey === "clock" ? Theme.set.clockFg : Theme.inkS(0.85)
        }
    }

    // ---- live miniature of the bar reflecting the current arrangement ----
    component BarPreview: Rectangle {
        id: prev
        readonly property bool horiz: w.arrangeOrient === "h"
        readonly property bool atBottom: Settings.barPosition === "bottom"
        readonly property string side: Settings.barLayout === "sidebar-right" ? "right" : "left"
        height: 188
        radius: 16
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#2c3b60" }
            GradientStop { position: 1.0; color: "#3a4d73" }
        }
        border.width: 1; border.color: Theme.inkS(0.08)
        clip: true

        // faint "windows" so it reads as a desktop
        Rectangle {
            anchors.centerIn: parent; anchors.verticalCenterOffset: prev.horiz ? (prev.atBottom ? -8 : 8) : 0
            width: parent.width * 0.44; height: parent.height * 0.42; radius: 8
            color: Theme.inkS(0.05); border.width: 1; border.color: Theme.inkS(0.06)
        }

        // ---- horizontal bar strip ----
        Rectangle {
            visible: prev.horiz
            anchors.left: parent.left; anchors.right: parent.right
            anchors.leftMargin: 12; anchors.rightMargin: 12
            anchors.top: prev.atBottom ? undefined : parent.top
            anchors.bottom: prev.atBottom ? parent.bottom : undefined
            anchors.topMargin: 12; anchors.bottomMargin: 12
            height: 32; radius: 10
            color: Qt.rgba(0.09, 0.09, 0.11, 0.94)
            border.width: 1; border.color: Theme.inkS(0.06)
            Row {
                anchors.left: parent.left; anchors.leftMargin: 7; anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Repeater { model: { w.arrangeTick; return w.zoneArr("h", "left") }
                    PrevPill { mkey: modelData }
                }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Repeater { model: { w.arrangeTick; return w.zoneArr("h", "center") }
                    PrevPill { mkey: modelData }
                }
            }
            Row {
                anchors.right: parent.right; anchors.rightMargin: 7; anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Repeater { model: { w.arrangeTick; return w.zoneArr("h", "right") }
                    PrevPill { mkey: modelData }
                }
            }
        }

        // ---- vertical bar strip ----
        Rectangle {
            visible: !prev.horiz
            anchors.top: parent.top; anchors.bottom: parent.bottom
            anchors.topMargin: 12; anchors.bottomMargin: 12
            anchors.left: prev.side === "left" ? parent.left : undefined
            anchors.right: prev.side === "right" ? parent.right : undefined
            anchors.leftMargin: 12; anchors.rightMargin: 12
            width: 32; radius: 10
            color: Qt.rgba(0.09, 0.09, 0.11, 0.94)
            border.width: 1; border.color: Theme.inkS(0.06)
            Column {
                anchors.top: parent.top; anchors.topMargin: 7; anchors.horizontalCenter: parent.horizontalCenter
                spacing: 4
                Repeater { model: { w.arrangeTick; return w.zoneArr("v", "top") }
                    PrevPill { mkey: modelData }
                }
            }
            Column {
                anchors.bottom: parent.bottom; anchors.bottomMargin: 7; anchors.horizontalCenter: parent.horizontalCenter
                spacing: 4
                Repeater { model: { w.arrangeTick; return w.zoneArr("v", "bottom") }
                    PrevPill { mkey: modelData }
                }
            }
        }
    }

    component OrientBtn: Rectangle {
        id: obtn
        property string label: ""
        property string orient: "h"
        readonly property bool sel: w.arrangeOrient === orient
        width: obLbl.implicitWidth + 26; height: 34; radius: 9
        color: sel ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.18) : Theme.inkS(0.06)
        border.width: 1; border.color: sel ? Theme.set.accent : Theme.inkS(0.1)
        Behavior on color { ColorAnimation { duration: 110 } }
        Text {
            id: obLbl
            anchors.centerIn: parent
            text: obtn.label
            font.family: Theme.font; font.pixelSize: 13; font.bold: obtn.sel
            color: obtn.sel ? Theme.set.text : Theme.inkS(0.7)
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: w.arrangeOrient = obtn.orient }
    }

    component PosBtn: Rectangle {
        id: pbtn
        property string label: ""
        property string pos: "top"
        readonly property bool sel: Settings.barPosition === pos
        width: 84; height: 32; radius: 9
        color: sel ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.18) : Theme.inkS(0.06)
        border.width: 1; border.color: sel ? Theme.set.accent : Theme.inkS(0.1)
        Behavior on color { ColorAnimation { duration: 110 } }
        Text {
            anchors.centerIn: parent
            text: pbtn.label
            font.family: Theme.font; font.pixelSize: 13; font.bold: pbtn.sel
            color: pbtn.sel ? Theme.set.text : Theme.inkS(0.7)
        }
        MouseArea {
            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
            onClicked: { Settings.barPosition = pbtn.pos; Settings.save() }
        }
    }

    component ClockBtn: Rectangle {
        id: cbtn
        property string label: ""
        property bool is24: true
        readonly property bool sel: Settings.clock24h === is24
        width: 88; height: 32; radius: 9
        color: sel ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.18) : Theme.inkS(0.06)
        border.width: 1; border.color: sel ? Theme.set.accent : Theme.inkS(0.1)
        Behavior on color { ColorAnimation { duration: 110 } }
        Text {
            anchors.centerIn: parent
            text: cbtn.label
            font.family: Theme.font; font.pixelSize: 13; font.bold: cbtn.sel
            color: cbtn.sel ? Theme.set.text : Theme.inkS(0.7)
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: { Settings.clock24h = cbtn.is24; Settings.save() }
        }
    }

    component LayoutCard: Rectangle {
        id: lc
        property string mode: "spread"
        property string title: ""
        property string subtitle: ""
        property string diagram: "edges"
        readonly property bool sel: Settings.barLayout === mode
        width: (pane.width - 16) / 2
        height: 150
        radius: 16
        color: sel ? Qt.rgba(Theme.set.accent.r, Theme.set.accent.g, Theme.set.accent.b, 0.12)
               : lcHover.hovered ? Theme.inkS(0.06) : Theme.inkS(0.03)
        border.width: sel ? 2 : 1
        border.color: sel ? Theme.set.accent : Theme.inkS(0.1)
        Behavior on color { ColorAnimation { duration: 120 } }

        Column {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12
            // mini diagram
            Rectangle {
                width: parent.width; height: 40; radius: 8
                color: Qt.rgba(0, 0, 0, 0.25)
                // edges: a group pinned left, one centred, one right
                Item {
                    visible: lc.diagram === "edges"
                    anchors.fill: parent; anchors.margins: 8
                    Row {
                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        Rectangle { width: 14; height: 8; radius: 3; color: Theme.set.accent }
                        Rectangle { width: 22; height: 8; radius: 3; color: Theme.inkS(0.3) }
                    }
                    Rectangle {
                        anchors.centerIn: parent
                        width: 26; height: 8; radius: 3; color: Theme.set.clockFg
                    }
                    Row {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        Rectangle { width: 16; height: 8; radius: 3; color: Theme.inkS(0.3) }
                        Rectangle { width: 10; height: 8; radius: 3; color: Theme.set.brightFg }
                    }
                }
                // center: one tight group in the middle
                Row {
                    visible: lc.diagram === "center"
                    anchors.centerIn: parent
                    spacing: 4
                    Rectangle { width: 14; height: 8; radius: 3; color: Theme.set.accent }
                    Rectangle { width: 20; height: 8; radius: 3; color: Theme.inkS(0.3) }
                    Rectangle { width: 24; height: 8; radius: 3; color: Theme.set.clockFg }
                    Rectangle { width: 14; height: 8; radius: 3; color: Theme.set.brightFg }
                }
                // sidebar: a docked vertical strip on one edge of the mini-screen
                Rectangle {
                    visible: lc.diagram === "sideLeft" || lc.diagram === "sideRight"
                    anchors.top: parent.top; anchors.bottom: parent.bottom
                    anchors.topMargin: 5; anchors.bottomMargin: 5
                    anchors.left: lc.diagram === "sideLeft" ? parent.left : undefined
                    anchors.right: lc.diagram === "sideRight" ? parent.right : undefined
                    anchors.leftMargin: 6; anchors.rightMargin: 6
                    width: 11
                    radius: 4
                    color: Theme.inkS(0.10)
                    Column {
                        anchors.centerIn: parent
                        spacing: 3
                        Rectangle { width: 5; height: 5; radius: 2.5; color: Theme.set.accent;   anchors.horizontalCenter: parent.horizontalCenter }
                        Rectangle { width: 5; height: 5; radius: 2.5; color: Theme.set.wsActive; anchors.horizontalCenter: parent.horizontalCenter }
                        Rectangle { width: 5; height: 5; radius: 2.5; color: Theme.set.clockFg;  anchors.horizontalCenter: parent.horizontalCenter }
                    }
                }
            }
            Column {
                spacing: 2
                Text {
                    text: lc.title
                    font.family: Theme.font; font.pixelSize: 16; font.bold: true
                    color: Theme.set.text
                }
                Text {
                    text: lc.subtitle
                    font.family: Theme.font; font.pixelSize: 12
                    color: Theme.inkS(0.5)
                }
            }
        }
        Text {
            visible: lc.sel
            anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 12
            text: "\u{f0e1e}"
            font.family: Theme.iconFont; font.pixelSize: 18
            color: Theme.set.accent
        }
        HoverHandler { id: lcHover }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: { Settings.barLayout = lc.mode; Settings.save() }
        }
    }
}
