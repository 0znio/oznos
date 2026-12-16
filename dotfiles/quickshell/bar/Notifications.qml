pragma Singleton
//
// Notifications — the desktop's notification server, and its history.
//
// This shell used to hand notifications to swaync, which meant the one surface
// on the desktop nobody had themed: every other pixel is drawn here, then a
// notification arrived in stock GTK and broke the illusion. Worse, the three
// keybinds that dismissed them called `dunstctl`, a third daemon that was never
// installed, so they silently did nothing.
//
// Owning org.freedesktop.Notifications directly fixes both at once — the toasts
// are ours to draw and theme, the sidebar gets a real notification centre, and
// there is no second daemon to keep in sync. Only one process may own that bus
// name, so swaync must not be started alongside this.
//
import QtQuick
import Quickshell
import Quickshell.Services.Notifications

Singleton {
    id: root

    // Newest first. Capped so a chatty app cannot grow the list without bound
    // across a long uptime.
    property var history: []
    readonly property int maxHistory: 100

    property bool doNotDisturb: false

    // Live toasts, newest last. Separate from `history` because dismissing a
    // toast must not erase the record of it.
    property var active: []

    readonly property int count: history.length
    readonly property bool hasAny: history.length > 0

    signal posted(var entry)

    function _trim(list, n) { return list.length > n ? list.slice(0, n) : list }

    function dismissToast(id) {
        var out = []
        for (var i = 0; i < active.length; i++)
            if (active[i].id !== id) out.push(active[i])
        active = out
    }

    function remove(id) {
        var out = []
        for (var i = 0; i < history.length; i++)
            if (history[i].id !== id) out.push(history[i])
        history = out
        dismissToast(id)
    }

    function clearAll() { history = []; active = [] }

    NotificationServer {
        id: server

        // Advertised capabilities must match what the UI can actually do, or
        // clients format for features that silently never render.
        keepOnReload: true
        bodySupported: true
        bodyMarkupSupported: true
        imageSupported: true
        actionsSupported: true
        actionIconsSupported: false
        persistenceSupported: true

        onNotification: function (n) {
            // Without tracking, the object is freed as soon as this returns and
            // the history holds dangling references.
            n.tracked = true

            var acts = []
            for (var i = 0; i < n.actions.length; i++)
                acts.push({ text: n.actions[i].text, ref: n.actions[i] })

            var entry = {
                id: n.id,
                appName: n.appName || "Notification",
                summary: n.summary || "",
                body: n.body || "",
                image: n.image || "",
                appIcon: n.appIcon || "",
                urgency: n.urgency,
                critical: n.urgency === NotificationUrgency.Critical,
                time: Date.now(),
                actions: acts,
                notif: n
            }

            root.history = root._trim([entry].concat(root.history), root.maxHistory)

            // Do Not Disturb suppresses the toast, never the record — the whole
            // point is that you can read what you missed afterwards. Critical
            // notifications ignore it, as the spec intends.
            if (!root.doNotDisturb || entry.critical)
                root.active = root.active.concat([entry])

            root.posted(entry)
        }
    }

    // Relative time for the notification centre ("now", "4m", "2h", "3d").
    function ago(ms) {
        var s = Math.max(0, Math.floor((Date.now() - ms) / 1000))
        if (s < 45) return "now"
        if (s < 3600) return Math.floor(s / 60) + "m"
        if (s < 86400) return Math.floor(s / 3600) + "h"
        return Math.floor(s / 86400) + "d"
    }
}
