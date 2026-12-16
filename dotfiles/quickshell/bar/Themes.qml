pragma Singleton
//
// Themes — the palette catalogue, loaded from themes.json.
//
// The palettes live in JSON rather than in this file because two very different
// consumers need the identical numbers: this shell, and theme-export.py, which
// regenerates the hyprlock / Hyprland / kitty / GTK / Qt configs so a theme
// reaches the parts of the desktop Quickshell does not draw. Holding them in
// QML would have meant a second hand-maintained copy in Python, and the two
// would drift the first time anyone added a theme.
//
// The read is synchronous (blockLoading + preload). The catalogue is needed by
// the very first binding the shell evaluates, so an async load would flash an
// unstyled bar — or, worse, resolve every colour to undefined on startup.
//
// Every theme supplies the same 17 semantic slots:
//
//   base     window / bar background, the darkest (or lightest) surface
//   mantle   one step further back — gradients, deep popup backgrounds
//   surface  raised panels, cards, pills
//   overlay  borders, dividers, inset lines
//   text / subtext / muted     the foreground ramp
//   accent   the theme's signature colour
//   red green yellow blue magenta cyan orange   the hue ramp
//   dark     drives contrast decisions the palette cannot express on its own
//
// Module colours are NOT stored per theme — Theme.qml derives them (clock→green,
// wifi→cyan, power→red …), so a new theme is one palette entry and a new module
// picks up all of them for free.
//
// Where an upstream theme has no distinct slot — Decay has no orange, Rosé Pine
// no green — the nearest authentic colour is reused rather than one being
// invented, so the theme still reads as itself.
//
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // Resolved against this file, not $HOME: the catalogue ships beside the QML,
    // so it is found wherever the config directory actually lives.
    readonly property string path:
        Qt.resolvedUrl("themes.json").toString().replace("file://", "")

    FileView {
        id: file
        path: root.path
        blockLoading: true
        preload: true
    }

    // A corrupt or missing catalogue must not take the shell down with it, so a
    // parse failure falls back to one built-in palette rather than throwing.
    readonly property var list: {
        try {
            var d = JSON.parse(file.text())
            if (d && d.length) return d
        } catch (e) {}
        return [{
            id: "dark", name: "OznOS Dark", dark: true,
            base: "#1c1c1c", mantle: "#141414", surface: "#1f1f24", overlay: "#2b2b31",
            text: "#eceef2", subtext: "#b6bac2", muted: "#7c8089",
            accent: "#4db8ff", red: "#e35b5b", green: "#3cd878", yellow: "#e6c547",
            blue: "#4d9fff", magenta: "#b76ff1", cyan: "#21d4c4", orange: "#f0913b"
        }]
    }

    readonly property var ids: list.map(function (t) { return t.id })

    // Unknown ids fall back to the first entry rather than returning undefined:
    // a stale id in settings.json must not take the whole shell down.
    function byId(id) {
        for (var i = 0; i < list.length; i++)
            if (list[i].id === id) return list[i]
        return list[0]
    }

    function nameOf(id) { return byId(id).name }
}
