pragma Singleton
//
// Settings — the bar's live, persisted configuration.
//
// A JSON file (`~/.config/quickshell/bar/settings.json`) is the single source of
// truth for every *user-tweakable* visual value. `Theme.qml` reads from here, so
// changing a property updates the whole bar live; the Settings app writes here.
//
// Defaults below mirror the original hardcoded Theme values, so on first run (no
// settings.json yet) the bar looks exactly as before. Any change auto-persists via
// onAdapterUpdated → writeAdapter().
//
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: settings

    // ---- Colours ----
    property alias bg:                 adapter.bg
    property alias wsActive:           adapter.wsActive
    property alias wsInactive:         adapter.wsInactive
    property alias wsActiveFg:         adapter.wsActiveFg
    property alias wsInactiveFg:       adapter.wsInactiveFg
    property alias wsHoverBg:          adapter.wsHoverBg
    property alias clockFg:            adapter.clockFg
    property alias netFg:              adapter.netFg
    property alias wifiFg:             adapter.wifiFg
    property alias hotspotFg:          adapter.hotspotFg
    property alias volFg:              adapter.volFg
    property alias brightFg:           adapter.brightFg
    property alias battFg:             adapter.battFg
    property alias btFg:               adapter.btFg
    property alias powerFg:            adapter.powerFg
    property alias taskFg:             adapter.taskFg
    property alias logoFg:             adapter.logoFg
    property alias accent:             adapter.accent

    // ---- Typography ----
    property alias fontFamily:         adapter.fontFamily
    property alias fontSize:           adapter.fontSize
    property alias wsActiveFontSize:   adapter.wsActiveFontSize
    property alias wsInactiveFontSize: adapter.wsInactiveFontSize

    // ---- Clock ----
    property alias clock24h:           adapter.clock24h    // true = 24-hour, false = 12-hour AM/PM

    // ---- Layout ----
    property alias barLayout:          adapter.barLayout   // spread | island | sidebar-left | sidebar-right
    property alias barPosition:        adapter.barPosition // "top" | "bottom" — horizontal bar edge
    property alias workspaceCount:     adapter.workspaceCount
    property alias sidebarSide:        adapter.sidebarSide  // "left" | "right" — dashboard drawer edge

    // ---- Screenshot tool ----
    property alias shotCaptureCursor:  adapter.shotCaptureCursor // include the mouse cursor in captures

    // ---- Wi-Fi hotspot (Control Center) ----
    property alias hotspotSsid:        adapter.hotspotSsid      // broadcast network name
    property alias hotspotPassword:    adapter.hotspotPassword  // WPA passphrase (8+ chars)
    property alias hotspotBand:        adapter.hotspotBand      // "bg" = 2.4 GHz, "a" = 5 GHz

    // ---- Module arrangement (drag-to-arrange) ----
    // Ordered arrays of module keys per zone. A module absent from every zone of an
    // orientation is hidden. Keys: logo, dashboard, workspaces, clock, taskbar,
    // traybatt, gear, power. Edited live by the Settings "Arrange" tab.
    property alias barLeft:            adapter.barLeft      // horizontal: left group
    property alias barCenter:          adapter.barCenter    // horizontal: centre group
    property alias barRight:           adapter.barRight     // horizontal: right group
    property alias vbarTop:            adapter.vbarTop      // vertical: top cluster
    property alias vbarBottom:         adapter.vbarBottom   // vertical: bottom cluster

    // ---- Default apps ----
    // The command run by the Hypr $terminal / $fileManager / $browser binds.
    // "" = leave whatever keybindings.conf already has; a value is applied to it
    // (and hyprctl-reloaded) by scripts/default-apps.sh.
    property alias defaultTerminal:    adapter.defaultTerminal
    property alias defaultFileManager: adapter.defaultFileManager
    property alias defaultBrowser:     adapter.defaultBrowser

    // ---- Wallpapers ----
    property alias wallpaperDir:       adapter.wallpaperDir // folder scanned by the picker; "" = ~/Pictures/wallpapers
    // The effective folder: blank falls back to the Pictures default; a leading ~ is expanded.
    readonly property string wallpaperDirResolved: {
        var d = (adapter.wallpaperDir || "").trim()
        if (!d.length) return Quickshell.env("HOME") + "/Pictures/wallpapers"
        if (d === "~") return Quickshell.env("HOME")
        if (d.indexOf("~/") === 0) return Quickshell.env("HOME") + d.substring(1)
        return d
    }

    // ---- AI / LLM ----
    // aiProviders: array of { name, kind ("openai"|"anthropic"), endpoint, apiKey, model }
    property alias aiProviders:        adapter.aiProviders
    property alias aiTavilyKey:        adapter.aiTavilyKey      // legacy single Tavily key (pre multi-provider)
    property alias aiSearchProvider:   adapter.aiSearchProvider // which web-search provider is active
    property alias aiSearchKeys:       adapter.aiSearchKeys     // {provider: key} plaintext fallback (no key store)
    property alias aiAutoMode:         adapter.aiAutoMode       // true = tools run without confirmation
    property alias aiThink:            adapter.aiThink          // true = ask the model to think/reason
    property alias aiWebSearch:        adapter.aiWebSearch      // false = web_search tool withheld
    property alias aiShowHidden:       adapter.aiShowHidden     // file picker: show hidden/dotfiles
    property alias aiActiveProvider:   adapter.aiActiveProvider // last-selected provider name
    property alias aiActiveModel:      adapter.aiActiveModel    // last-selected model id
    // cost meter: optional rough pricing ($ per 1M tokens) for the running estimate
    property alias aiPriceIn:          adapter.aiPriceIn
    property alias aiPriceOut:         adapter.aiPriceOut

    // ---- Memory (memstate) ----
    property alias memEnabled:         adapter.memEnabled        // master switch
    property alias memProvider:        adapter.memProvider       // provider for fact extraction
    property alias memModel:           adapter.memModel          // extraction (utility) model
    property alias memEmbedProvider:   adapter.memEmbedProvider  // provider for embeddings
    property alias memEmbedModel:      adapter.memEmbedModel     // embedding model ("" = lexical only)
    property alias memTopK:            adapter.memTopK           // memories injected per message
    property alias memMaxStore:        adapter.memMaxStore       // cap on stored memories

    // ---- Idle & lock (hypridle / hyprlock) ----
    property alias idleEnabled:         adapter.idleEnabled
    property alias idleLockMin:         adapter.idleLockMin
    property alias idleScreenOff:       adapter.idleScreenOff     // turn the screen off at all?
    property alias idleScreenOffMin:    adapter.idleScreenOffMin
    property alias idleMediaAware:      adapter.idleMediaAware     // don't blank while media is playing
    property alias idleSuspend:         adapter.idleSuspend       // suspend at all?
    property alias idleSuspendMin:      adapter.idleSuspendMin
    property alias idleLockBeforeSleep: adapter.idleLockBeforeSleep
    property alias hyprlockBg:          adapter.hyprlockBg        // image path, or "current"
    property alias hyprlockBlur:        adapter.hyprlockBlur

    // Default values, used to populate the "Reset" action and first-run file.
    readonly property var defaults: ({
        "bg": "#1c1c1c",
        "wsActive": "#f02132", "wsInactive": "#3f3c3c", "wsActiveFg": "#04272f",
        "wsInactiveFg": "#d4d4d4", "wsHoverBg": "#dbdbdb",
        "clockFg": "#39da7c", "netFg": "#b76ff1", "wifiFg": "#21d4c4",
        "hotspotFg": "#4db8ff",
        "volFg": "#e6c547", "brightFg": "#e35b5b", "battFg": "#3cd878",
        "btFg": "#4d9fff", "powerFg": "#e35b5b", "taskFg": "#74b3ed",
        "logoFg": "#ffffff", "accent": "#4db8ff",
        "fontFamily": "SF Pro Text", "fontSize": 16,
        "wsActiveFontSize": 16, "wsInactiveFontSize": 16,
        "clock24h": true,
        "barLayout": "spread", "barPosition": "top",
        "workspaceCount": 5, "sidebarSide": "left",
        "shotCaptureCursor": false,
        "hotspotSsid": "OznOS-Hotspot", "hotspotPassword": "", "hotspotBand": "bg",
        "barLeft":   ["logo", "dashboard", "workspaces"],
        "barCenter": ["clock"],
        "barRight":  ["taskbar", "traybatt", "gear", "power"],
        "vbarTop":    ["logo", "dashboard", "workspaces"],
        "vbarBottom": ["taskbar", "traybatt", "clock", "gear", "power"],
        "defaultTerminal": "", "defaultFileManager": "", "defaultBrowser": "",
        "wallpaperDir": "",
        "aiProviders": [], "aiTavilyKey": "", "aiSearchProvider": "tavily", "aiSearchKeys": ({}),
        "aiAutoMode": false, "aiThink": false,
        "aiWebSearch": true, "aiShowHidden": false,
        "aiActiveProvider": "", "aiActiveModel": "",
        "aiPriceIn": 0, "aiPriceOut": 0,
        "memEnabled": false, "memProvider": "", "memModel": "",
        "memEmbedProvider": "", "memEmbedModel": "", "memTopK": 5, "memMaxStore": 500,
        "idleEnabled": true, "idleLockMin": 5,
        "idleScreenOff": true, "idleScreenOffMin": 7, "idleMediaAware": true,
        "idleSuspend": true, "idleSuspendMin": 15, "idleLockBeforeSleep": true,
        "hyprlockBg": "current", "hyprlockBlur": 3
    })

    function save() { view.writeAdapter() }

    function resetAll() {
        var d = settings.defaults
        for (var k in d) adapter[k] = d[k]
        view.writeAdapter()
    }

    FileView {
        id: view
        path: Quickshell.env("HOME") + "/.config/quickshell/bar/settings.json"
        // The app is the only writer. watchChanges + onAdapterUpdated:writeAdapter()
        // caused a write→reload→rewrite churn: every save re-read the file and could
        // clobber a just-set value (same bug that froze pomodoro presets) and forced a
        // full re-evaluation of every Theme binding → transient bar relayout. In-app
        // property sets are already reactive, so live updates still work without it.
        watchChanges: false
        onLoadFailed: function (error) {
            // No file yet → create it from the adapter defaults.
            if (error === FileViewError.FileNotFound) writeAdapter()
        }

        JsonAdapter {
            id: adapter
            // Colours (hex strings; coerced to `color` by Theme)
            property string bg:           "#1c1c1c"
            property string wsActive:     "#f02132"
            property string wsInactive:   "#3f3c3c"
            property string wsActiveFg:   "#04272f"
            property string wsInactiveFg: "#d4d4d4"
            property string wsHoverBg:    "#dbdbdb"
            property string clockFg:      "#39da7c"
            property string netFg:        "#b76ff1"
            property string wifiFg:       "#21d4c4"
            property string hotspotFg:    "#4db8ff"
            property string volFg:        "#e6c547"
            property string brightFg:     "#e35b5b"
            property string battFg:       "#3cd878"
            property string btFg:         "#4d9fff"
            property string powerFg:      "#e35b5b"
            property string taskFg:       "#74b3ed"
            property string logoFg:       "#ffffff"
            property string accent:       "#4db8ff"
            // Typography
            property string fontFamily:        "SF Pro Text"
            property int    fontSize:          16
            property int    wsActiveFontSize:  16
            property int    wsInactiveFontSize: 16
            // Clock
            property bool   clock24h:          true
            // Layout
            property string barLayout:    "spread"
            property string barPosition:  "top"
            property int    workspaceCount: 5
            property string sidebarSide:  "left"
            // Screenshot
            property bool   shotCaptureCursor: false
            // Wi-Fi hotspot
            property string hotspotSsid:     "OznOS-Hotspot"
            property string hotspotPassword: ""
            property string hotspotBand:     "bg"
            // Module arrangement (module-key arrays per zone)
            property var    barLeft:      ["logo", "dashboard", "workspaces"]
            property var    barCenter:    ["clock"]
            property var    barRight:     ["taskbar", "traybatt", "gear", "power"]
            property var    vbarTop:      ["logo", "dashboard", "workspaces"]
            property var    vbarBottom:   ["taskbar", "traybatt", "clock", "gear", "power"]
            // Default apps
            property string defaultTerminal:    ""
            property string defaultFileManager: ""
            property string defaultBrowser:     ""
            // Wallpapers
            property string wallpaperDir: ""
            // AI / LLM
            property var    aiProviders:      []
            property string aiTavilyKey:      ""
            property string aiSearchProvider: "tavily"
            property var    aiSearchKeys:     ({})
            property bool   aiAutoMode:       false
            property bool   aiThink:          false
            property bool   aiWebSearch:      true
            property bool   aiShowHidden:     false
            property string aiActiveProvider: ""
            property string aiActiveModel:    ""
            property real   aiPriceIn:        0
            property real   aiPriceOut:       0
            // Memory (memstate)
            property bool   memEnabled:       false
            property string memProvider:      ""
            property string memModel:         ""
            property string memEmbedProvider: ""
            property string memEmbedModel:    ""
            property int    memTopK:          5
            property int    memMaxStore:      500
            // Idle & lock
            property bool   idleEnabled:        true
            property int    idleLockMin:        5
            property bool   idleScreenOff:      true
            property int    idleScreenOffMin:   7
            property bool   idleMediaAware:     true
            property bool   idleSuspend:        true
            property int    idleSuspendMin:     15
            property bool   idleLockBeforeSleep: true
            property string hyprlockBg:         "current"
            property int    hyprlockBlur:       3
        }
    }
}
