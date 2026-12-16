pragma Singleton
//
// Theme — resolves the palette catalogue into every colour the shell draws.
//
// Two layers:
//
//   Themes.qml   14 palettes, 17 semantic slots each. Pure data.
//   Theme.qml    derives module colours from a palette, and resolves WHICH
//                palette each surface gets.
//
// Module colours are derived, never stored per theme (clock→green, wifi→cyan,
// power→red …). A new theme is therefore one palette entry, and a new module
// picks up all 14 themes for free.
//
// ── Per-surface theming ──
// Five surfaces can each run a different theme: Bar, Panel (control centre,
// sidebar, launchers), Settings, Lock and Notifications. Each reads its own
// setting, and an empty value inherits the global theme — so the common case
// (one theme everywhere) stays a single setting, while "dark bar, light
// settings window" is possible without a second config system.
//
// ── Light themes and `ink()` ──
// The shell was written light-on-dark, with ~700 literal `"white"` and
// `Qt.rgba(1,1,1,α)` values for text, hover tints and dividers. Both uses want
// the same thing: the colour that contrasts with the surface. `ink()` supplies
// it — white on a dark palette, black on a light one — so one substitution
// covers text and tint alike and light themes are legible.
//
import QtQuick
import Quickshell

Singleton {
    id: theme

    // ── palette resolution ───────────────────────────────────────────────
    // A surface with no explicit theme follows the global one.
    function paletteFor(surfaceTheme) {
        return Themes.byId((surfaceTheme && surfaceTheme.length)
                           ? surfaceTheme : Settings.theme)
    }

    readonly property var barPal:      derive(paletteFor(Settings.themeBar))
    readonly property var panelPal:    derive(paletteFor(Settings.themePanel))
    readonly property var settingsPal: derive(paletteFor(Settings.themeSettings))
    readonly property var lockPal:     derive(paletteFor(Settings.themeLock))
    readonly property var notifPal:    derive(paletteFor(Settings.themeNotif))
    // Not drawn by this shell — exported to kitty by theme-export.py — but
    // resolved here so the Settings preview and the terminal cannot disagree.
    readonly property var terminalPal: derive(paletteFor(Settings.themeTerminal))

    // Short aliases — these are what components reference.
    readonly property var bar:   barPal
    readonly property var panel: panelPal
    readonly property var set:   settingsPal
    readonly property var lock:  lockPal
    readonly property var notif: notifPal
    readonly property var term:  terminalPal

    // ── contrast helpers ─────────────────────────────────────────────────
    // Relative luminance, sRGB weights. Used to decide what to write ON a
    // colour — accent text, chips, the active workspace label.
    function lum(c) {
        var q = Qt.color(c)
        return 0.2126 * q.r + 0.7152 * q.g + 0.0722 * q.b
    }

    // The readable ink for text sitting on `c`, taken from this palette so it
    // stays in-family rather than dropping to pure black/white.
    function on(p, c) { return lum(c) > 0.55 ? p.mantle : p.text }

    // The contrasting ink for a surface, at alpha `a`. White on dark palettes,
    // black on light ones. Covers both foreground text and background tints:
    // a 0.08 hover wash and a 0.45 caption both want to move away from the
    // background, just by different amounts.
    function ink(p, a) {
        return p.dark ? Qt.rgba(1, 1, 1, a) : Qt.rgba(0, 0, 0, a)
    }

    // Per-surface shorthands, so a component reads `Theme.inkP(0.45)` rather
    // than repeating which palette it belongs to on every line.
    function inkB(a) { return ink(barPal, a) }
    function inkP(a) { return ink(panelPal, a) }
    function inkS(a) { return ink(settingsPal, a) }
    function inkL(a) { return ink(lockPal, a) }
    function inkN(a) { return ink(notifPal, a) }

    // Move `c` toward the contrasting ink by `amt`. Lighter on a dark palette,
    // darker on a light one.
    //
    // Used wherever one surface has to sit visibly on top of another. Pinning
    // those to palette slots did not work: `surface` is only 0.013 luminance
    // away from `base` in OznOS Dark (and 0.036 in Everforest), so inactive
    // workspace buttons vanished into the bar in exactly the themes where the
    // designer happened to pick two close neighbours. A computed lift is the
    // same visible step in all fourteen.
    function lift(p, c, amt) {
        var q = Qt.color(c)
        var t = p.dark ? 1 : 0
        return Qt.rgba(q.r + (t - q.r) * amt,
                       q.g + (t - q.g) * amt,
                       q.b + (t - q.b) * amt, 1)
    }

    // Linear blend between two colours, as a hex string. Mirrors the `mix()`
    // in theme-export.py so the shell's preview and the exported terminal
    // config cannot disagree.
    function mixc(c1, c2, t) {
        var a = Qt.color(c1), b = Qt.color(c2)
        return Qt.rgba(a.r + (b.r - a.r) * t,
                       a.g + (b.g - a.g) * t,
                       a.b + (b.b - a.b) * t, 1)
    }

    function alpha(c, a) {
        var q = Qt.color(c)
        return Qt.rgba(q.r, q.g, q.b, a)
    }

    // ── palette → module colours ─────────────────────────────────────────
    function derive(p0) {
        // Every colour leaving this function MUST be a real QML color, not the
        // hex string it arrives as from themes.json.
        //
        // Components legitimately reach for channels — `Qt.rgba(c.r, c.g, c.b,
        // 0.17)` is how a tint is built, and there are ~276 such sites. On a
        // string, `.r` is `undefined`, and Qt.rgba(undefined, …) silently
        // yields BLACK rather than raising. The result is not a crash or a
        // warning; it is a panel full of black boxes that still lays out
        // perfectly. C() is the single conversion point that prevents it.
        function C(x) { return Qt.color(x) }
        // Manual per-slot overrides ride on top of whatever theme resolved.
        // Copied rather than mutated: p0 is the shared catalogue entry, and
        // writing through it would leak one surface's overrides into the others.
        var p = p0
        var ov = Settings.paletteOverrides
        if (ov) {
            for (var slot in ov) {
                if (!ov[slot]) continue
                if (p === p0) { p = {}; for (var k in p0) p[k] = p0[k] }
                p[slot] = ov[slot]
            }
        }
        var inkFull = p.dark ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(0, 0, 0, 1)
        var d = {
            // raw slots, passed through
            "id": p.id, "name": p.name, "dark": p.dark,
            "base": C(p.base), "mantle": C(p.mantle), "surface": C(p.surface),
            "overlay": C(p.overlay), "text": C(p.text), "subtext": C(p.subtext),
            "muted": C(p.muted), "accent": C(p.accent),
            "red": C(p.red), "green": C(p.green), "yellow": C(p.yellow), "blue": C(p.blue),
            "magenta": C(p.magenta), "cyan": C(p.cyan), "orange": C(p.orange),

            // surfaces
            // On a dark palette the pill sits on the wallpaper as a dark slab.
            // On a light one `base` is within a few percent of white, so the
            // pill dissolved into any pale wallpaper — light themes get the
            // crisper `surface` plus the hairline border Pill draws.
            "bg": C(p.dark ? p.base : p.surface),
            "bgLight": lift(p, p.base, 0.07),
            "fg": C(p.subtext),
            "popupBg": C(p.surface),
            "popupBg2": C(p.mantle),
            "popupBorder": ink(p, 0.12),
            "popupInset": ink(p, 0.06),

            // workspaces
            "wsActive": C(p.accent),
            // Lifted off the pill background rather than taken from `surface`,
            // which is too close to `base` in several palettes to read as a
            // button at all.
            "wsInactive": lift(p, p.base, 0.10),
            "wsActiveFg": on(p, p.accent),
            "wsInactiveFg": C(p.subtext),
            "wsHoverBg": lift(p, p.base, 0.20),
            "hoverFg": on(p, lift(p, p.base, 0.20)),

            // modules — each pinned to a hue so every theme recolours them all
            "clockFg": C(p.green),
            "netFg": C(p.magenta),
            "wifiFg": C(p.cyan),
            "hotspotFg": C(p.blue),
            "volFg": C(p.yellow),
            "brightFg": C(p.orange),
            "battFg": C(p.green),
            "btFg": C(p.blue),
            "powerFg": C(p.red),
            "taskFg": C(p.blue),
            "logoFg": C(p.text),


            // Terminal-only slots. Not drawn by this shell — they exist so the
            // Palette tab can show and edit kitty's selection and cursor, which
            // are otherwise unreachable. theme-export.py mirrors these formulas;
            // change one and change the other.
            "termSelectionBg": C(mixc(p.base, p.text, 0.22)),
            "termSelectionFg": C(p.text),
            "termCursor": C(p.text),

            // full-strength contrasting ink — what `"white"` used to mean
            "ink": C(inkFull)
        }

        // Second override pass, for the DERIVED module colours.
        //
        // The first pass (above the return) rewrites palette slots before
        // derivation, so a new `green` flows through everything built from it.
        // But eleven modules share seven hues — clock and battery are both
        // green, hotspot, bluetooth and taskbar are all blue — so moving a hue
        // moves every module riding on it. That is fine as a default and
        // useless as a limit. Anything the user pins by name wins outright,
        // which is what makes the clock and the battery separable at all.
        for (var mk in ov) {
            if (ov[mk] && d.hasOwnProperty(mk)) d[mk] = C(ov[mk])
        }
        return d
    }

    // ── flat legacy properties ───────────────────────────────────────────
    // Anything not yet scoped to a surface follows the global theme, which is
    // the right default: it tracks whatever the user picked system-wide.
    readonly property var g: derive(Themes.byId(Settings.theme))

    readonly property color bg:        g.bg
    readonly property color bgLight:   g.bgLight
    readonly property color fg:        g.fg
    readonly property color wsInactive:   g.wsInactive
    readonly property color wsActive:     g.wsActive
    readonly property color wsActiveFg:   g.wsActiveFg
    readonly property color wsInactiveFg: g.wsInactiveFg
    readonly property color wsHoverBg:    g.wsHoverBg
    readonly property color hoverFg:      g.hoverFg
    readonly property color clockFg:   g.clockFg
    readonly property color netFg:     g.netFg
    readonly property color wifiFg:    g.wifiFg
    readonly property color hotspotFg: g.hotspotFg
    readonly property color volFg:     g.volFg
    readonly property color brightFg:  g.brightFg
    readonly property color battFg:    g.battFg
    readonly property color btFg:      g.btFg
    readonly property color powerFg:   g.powerFg
    readonly property color taskFg:    g.taskFg
    readonly property color logoFg:    g.logoFg
    readonly property color popupBg:     g.popupBg
    readonly property color popupBg2:    g.popupBg2
    readonly property color popupBorder: g.popupBorder
    readonly property color popupInset:  g.popupInset
    readonly property color accent:      g.accent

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
    readonly property int  iconPillWidth: 48   // icon-only modules, so they match
    readonly property int  pillRadius: 16
    readonly property int  pillHeight: 47    // waybar's modules are ~47px tall
    readonly property int  wsSize:     37    // workspace button height
    readonly property int  wsWidth:    43    // a touch wider so they read as square
    readonly property int  wsRadius:   12
    readonly property int  topMargin:  7
    readonly property int  barHeight:  pillHeight + topMargin + 2   // ~56, tight bottom
    readonly property int  barWidth:   pillHeight + topMargin + 2   // side-bar thickness
}
