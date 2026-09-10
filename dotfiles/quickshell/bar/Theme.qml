pragma Singleton
//
// Theme — single source of truth for the bar's look.
// Values mirror the old waybar setup (colors.css / style.css) so the Quickshell
// bar is a faithful visual clone.
//
import QtQuick
import Quickshell

Singleton {
    // ---- Surfaces ----
    // User-tweakable values are forwarded from the persisted `Settings` store, so
    // the Settings app can recolour / restyle the bar live. Defaults live in
    // Settings.qml and match the original waybar clone, so first run is unchanged.
    readonly property color bg:        Settings.bg   // @bg — module pill background
    readonly property color bgLight:   "#3b3a3a"
    readonly property color fg:        "#c5c8c6"   // @fg

    // ---- Per-module accents (from style.css) ----
    readonly property color wsInactive:   Settings.wsInactive
    readonly property color wsActive:      Settings.wsActive   // rgb(240,33,50)
    readonly property color wsActiveFg:    Settings.wsActiveFg // rgb(4,39,47)
    readonly property color wsInactiveFg:  Settings.wsInactiveFg
    readonly property color wsHoverBg:     Settings.wsHoverBg
    readonly property color hoverFg:       "#1c1c1c"

    readonly property color clockFg:   Settings.clockFg   // rgb(57,218,124)
    readonly property color netFg:     Settings.netFg     // keybindings accent
    readonly property color wifiFg:    Settings.wifiFg    // Wi-Fi accent (teal)
    readonly property color hotspotFg: Settings.hotspotFg // Wi-Fi hotspot accent
    readonly property color volFg:     Settings.volFg     // @light-yellow
    readonly property color brightFg:  Settings.brightFg  // @light-orange
    readonly property color battFg:    Settings.battFg    // rgb(60,216,120)
    readonly property color btFg:      Settings.btFg      // bluetooth blue
    readonly property color powerFg:   Settings.powerFg
    readonly property color taskFg:    Settings.taskFg    // @light-blue
    readonly property color logoFg:    Settings.logoFg

    // ---- Popups (solid, no see-through) ----
    // Fully opaque so nothing behind shows through — a clean dark panel.
    readonly property color popupBg:      Qt.rgba(0.12, 0.12, 0.14, 1.0)
    readonly property color popupBg2:     Qt.rgba(0.08, 0.08, 0.09, 1.0)
    readonly property color popupBorder:  Qt.rgba(1, 1, 1, 0.12)
    readonly property color popupInset:   Qt.rgba(1, 1, 1, 0.06)
    // Accent is user-tweakable (Settings → Colours → Accent). It's the single most
    // widely used colour — every popup/panel (Control Center, dashboard, AI chat,
    // launchers, Settings itself) tints from it — so it must forward from Settings,
    // not sit hardcoded, or the swatch in the panel does nothing.
    readonly property color accent:       Settings.accent

    // ---- Type ----
    readonly property string font:     Settings.fontFamily
    readonly property string iconFont: "JetBrainsMono Nerd Font"
    readonly property int    fontSize: Settings.fontSize
    readonly property int    wsActiveFontSize:   Settings.wsActiveFontSize
    readonly property int    wsInactiveFontSize: Settings.wsInactiveFontSize

    // ---- Clock ----
    readonly property bool   clock24h: Settings.clock24h

    // ---- Layout mode ("spread" | "island" | "sidebar-left" | "sidebar-right") ----
    readonly property string barLayout: Settings.barLayout
    readonly property bool vertical: barLayout === "sidebar-left" || barLayout === "sidebar-right"
    readonly property int workspaceCount: Settings.workspaceCount

    // ---- Bar edge ("top" | "bottom"; only meaningful for horizontal layouts) ----
    readonly property string barPosition: Settings.barPosition
    readonly property bool atBottom: barPosition === "bottom" && !vertical

    // ---- Module arrangement (ordered module-key arrays per zone) ----
    readonly property var barLeft:     Settings.barLeft
    readonly property var barCenter:   Settings.barCenter
    readonly property var barRight:    Settings.barRight
    readonly property var vbarTop:     Settings.vbarTop
    readonly property var vbarBottom:  Settings.vbarBottom

    // ---- Metrics (measured from the real waybar) ----
    readonly property int  pillRadius: 16
    readonly property int  pillHeight: 47    // waybar's modules are ~47px tall
    readonly property int  wsSize:     37    // workspace button height
    readonly property int  wsWidth:    43    // a touch wider so they read as square
    readonly property int  wsRadius:   12
    readonly property int  topMargin:  7
    readonly property int  barHeight:  pillHeight + topMargin + 2   // ~56, tight bottom
    readonly property int  barWidth:   pillHeight + topMargin + 2   // side-bar thickness
}
