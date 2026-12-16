//
// Sidebar — a left-edge "dashboard" drawer.
//
// Full-screen layer-shell overlay (dim + blur scrim via the quickshell-bar-popup
// namespace); a tall glass card slides in from the left edge. Stacks four tools:
//   • Music  — MPRIS now-playing + transport (any playing app)
//   • Calendar — month grid, today highlighted, page months
//   • Pomodoro — 25/5 focus/break timer with a ring
//   • Tasks   — add / tick / remove to-dos, persisted to tasks.json
//
// Opened by the bar's dashboard pill or SUPER+S; Esc / outside-click closes.
//
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Services.Mpris
import "."

PanelWindow {
    id: w

    property bool open: false
    property string tab: "general"                  // "general" | "ai"
    readonly property int cardW: tab === "ai" ? 660 : 376
    readonly property bool onRight: Settings.sidebarSide === "right"
    readonly property color ink: Qt.rgba(0.07, 0.07, 0.09, 1)

    // forwarded to shell.qml → opens the Settings app on the AI section
    signal requestSettings()
    // forwarded to shell.qml → it hides us, runs grim+slurp, re-opens us, and calls
    // addAiAttachment() with the captured PNG (driven there because we suspend while hidden)
    signal requestScreenshot()
    function addAiAttachment(kind, path, name) { aiChat.addAttachment(kind, path, name) }

    SystemClock { id: clock; precision: SystemClock.Minutes }
    readonly property string greet: {
        var h = clock.date.getHours()
        if (h < 5)  return "Good night"
        if (h < 12) return "Good morning"
        if (h < 17) return "Good afternoon"
        if (h < 21) return "Good evening"
        return "Good night"
    }

    // ======================================================================
    //  Music (MPRIS) — pick a playing player, else the first available
    // ======================================================================
    property int posTick: 0
    readonly property var player: {
        var ps = Mpris.players ? Mpris.players.values : []
        for (var i = 0; i < ps.length; i++) if (ps[i] && ps[i].isPlaying) return ps[i]
        return ps.length ? ps[0] : null
    }
    function fmtTime(s) {
        if (!s || s < 0 || isNaN(s)) return "0:00"
        s = Math.floor(s)
        var m = Math.floor(s / 60)
        var ss = s % 60
        return m + ":" + (ss < 10 ? "0" : "") + ss
    }
    Timer {
        interval: 1000; repeat: true; running: w.visible && w.player && w.player.isPlaying
        onTriggered: w.posTick++
    }

    // ======================================================================
    //  Calendar
    // ======================================================================
    property int viewYear: clock.date.getFullYear()
    property int viewMonth: clock.date.getMonth()     // 0..11
    readonly property var monthNames: ["January","February","March","April","May","June",
        "July","August","September","October","November","December"]
    readonly property var cells: {
        var first = new Date(viewYear, viewMonth, 1).getDay()       // 0=Sun
        var days = new Date(viewYear, viewMonth + 1, 0).getDate()
        var out = []
        for (var i = 0; i < first; i++) out.push(0)
        for (var d = 1; d <= days; d++) out.push(d)
        while (out.length % 7 !== 0) out.push(0)
        return out
    }
    function isToday(d) {
        var n = clock.date
        return d > 0 && d === n.getDate() && viewMonth === n.getMonth() && viewYear === n.getFullYear()
    }
    function pageMonth(delta) {
        var m = viewMonth + delta
        var y = viewYear
        if (m < 0) { m = 11; y-- }
        if (m > 11) { m = 0; y++ }
        viewMonth = m; viewYear = y
    }
    function calToday() { viewYear = clock.date.getFullYear(); viewMonth = clock.date.getMonth() }

    // ======================================================================
    //  Pomodoro — persisted, fully-configurable focus/break cycle
    //    Durations, long-break interval, per-phase auto-start, sound + daily
    //    goal all live in pomodoro.json. Phase progression is runtime state.
    // ======================================================================
    FileView {
        id: pomoView
        path: Quickshell.env("HOME") + "/.config/quickshell/bar/pomodoro.json"
        // we are the only writer — NO watchChanges/auto-write: a reload firing mid-write
        // (e.g. between applyPreset's four property sets) reads a half-written file and
        // clobbers an in-memory value, leaving the config unable to match a preset.
        watchChanges: false
        onLoadFailed: function (error) { if (error === FileViewError.FileNotFound) writeAdapter() }
        JsonAdapter {
            id: pomoCfg
            property int focusMins: 25
            property int shortMins: 5
            property int longMins: 15
            property int longEvery: 4        // long break after this many focus runs
            property bool autoBreaks: true   // auto-start a break when focus ends
            property bool autoFocus: false   // auto-start focus when a break ends
            property bool soundOn: true      // play a chime at each phase end
            property int dailyGoal: 8        // target focus runs per day
            property string sessDate: ""     // yyyy-MM-dd the counter belongs to
            property int sessToday: 0        // focus runs completed today
        }
    }

    // runtime (non-persisted) phase state
    property string pomoPhase: "focus"      // "focus" | "break" | "long"
    property int focusInSet: 0               // completed focus runs in the current set
    property bool pomoRunning: false
    property int pomoRemain: pomoCfg.focusMins * 60
    property bool pomoAdvanced: false        // advanced settings expanded?

    readonly property var pomoPresets: [
        { name: "Classic", f: 25, s: 5,  l: 15, e: 4 },
        { name: "Deep",    f: 50, s: 10, l: 20, e: 3 },
        { name: "Sprint",  f: 15, s: 3,  l: 12, e: 4 },
        { name: "Ultra",   f: 90, s: 20, l: 30, e: 2 }
    ]
    function pomoMatchesPreset(p) {
        return pomoCfg.focusMins === p.f && pomoCfg.shortMins === p.s
            && pomoCfg.longMins === p.l && pomoCfg.longEvery === p.e
    }

    readonly property int pomoTotal: pomoPhase === "long" ? pomoCfg.longMins * 60
                                   : pomoPhase === "break" ? pomoCfg.shortMins * 60
                                   : pomoCfg.focusMins * 60
    readonly property color pomoColor: pomoPhase === "focus" ? "#ff6b5e"
                                     : pomoPhase === "long" ? Theme.panel.btFg : Theme.panel.clockFg
    readonly property string pomoLabel: pomoPhase === "focus" ? "Focus"
                                      : pomoPhase === "long" ? "Long break" : "Break"

    function pomoSave() { pomoView.writeAdapter() }
    function pomoSyncRemain() { if (!pomoRunning) pomoRemain = pomoTotal }
    function setFocusMins(m) { pomoCfg.focusMins = Math.max(1, Math.min(120, m)); pomoSave(); pomoSyncRemain() }
    function setShortMins(m) { pomoCfg.shortMins = Math.max(1, Math.min(60, m));  pomoSave(); pomoSyncRemain() }
    function setLongMins(m)  { pomoCfg.longMins  = Math.max(1, Math.min(60, m));  pomoSave(); pomoSyncRemain() }
    function setLongEvery(n) { pomoCfg.longEvery = Math.max(2, Math.min(8, n));   pomoSave() }
    function setDailyGoal(n) { pomoCfg.dailyGoal = Math.max(1, Math.min(20, n));  pomoSave() }
    function applyPreset(p) {
        pomoCfg.focusMins = p.f; pomoCfg.shortMins = p.s
        pomoCfg.longMins = p.l;  pomoCfg.longEvery = p.e
        pomoSave(); pomoSyncRemain()
    }
    function pomoRollDay() {
        var t = Qt.formatDate(clock.date, "yyyy-MM-dd")
        if (pomoCfg.sessDate !== t) { pomoCfg.sessDate = t; pomoCfg.sessToday = 0; pomoSave() }
    }

    // advance to the next phase; `natural` = reached zero (counts toward the daily goal)
    function pomoAdvance(natural) {
        if (pomoPhase === "focus") {
            if (natural) { pomoRollDay(); pomoCfg.sessToday++; pomoSave(); focusInSet++ }
            if (focusInSet >= pomoCfg.longEvery) { pomoPhase = "long"; focusInSet = 0 }
            else pomoPhase = "break"
        } else {
            pomoPhase = "focus"
        }
        pomoRemain = pomoTotal
    }
    function pomoSkip() { pomoAdvance(false) }
    function pomoReset() {
        pomoRunning = false; pomoPhase = "focus"
        focusInSet = 0; pomoRemain = pomoCfg.focusMins * 60
    }

    Timer {
        interval: 1000; repeat: true; running: w.pomoRunning
        onTriggered: {
            if (w.pomoRemain > 1) { w.pomoRemain-- }
            else {                       // phase complete → ding + advance
                if (pomoCfg.soundOn) {
                    pomoDing.command = ["sh", "-c", "command -v canberra-gtk-play >/dev/null && canberra-gtk-play -i complete || true"]
                    pomoDing.running = true
                }
                w.pomoAdvance(true)
                // auto-start depends on which phase we just entered
                w.pomoRunning = (w.pomoPhase === "focus") ? pomoCfg.autoFocus : pomoCfg.autoBreaks
            }
        }
    }
    Process { id: pomoDing }

    // ======================================================================
    //  Quick notes (persisted scratchpad)
    // ======================================================================
    FileView {
        id: notesView
        path: Quickshell.env("HOME") + "/.config/quickshell/bar/notes.json"
        watchChanges: false      // we own it while editing — avoid reload clobbering the cursor
        onLoadFailed: function (error) { if (error === FileViewError.FileNotFound) writeAdapter() }
        JsonAdapter { id: notesData; property string text: "" }
    }

    // ======================================================================
    //  Quick toggles — DND, Caffeine (systemd-inhibit), Night light (hyprsunset)
    // ======================================================================
    // DND used to shell out to `swaync-client`. The shell is the notification
    // server itself now, so that binary is neither installed nor meaningful —
    // the tile was toggling nothing. It reads and writes the same state the
    // Alerts tab does, so the two can no longer disagree.
    readonly property bool dndOn: Notifications.doNotDisturb
    property bool caffeineOn: false
    property bool nightOn: false

    function toggleDnd() {
        Notifications.doNotDisturb = !Notifications.doNotDisturb
    }

    // caffeine: hold a logind idle/sleep inhibitor for as long as the process runs…
    Process {
        id: caffeineProc
        command: ["systemd-inhibit", "--what=idle:sleep", "--who=Quickshell", "--why=Caffeine", "sleep", "infinity"]
        running: w.caffeineOn
    }
    // …and stop hypridle while on (so it won't lock/dpms/suspend); restore via the
    // settings-driven idle-apply script so the user's idle prefs come back intact.
    Process { id: hypridleCtl }
    function toggleCaffeine() {
        w.caffeineOn = !w.caffeineOn
        hypridleCtl.command = w.caffeineOn
            ? ["sh", "-c", "systemctl --user stop hypridle 2>/dev/null; pkill -x hypridle"]
            : ["bash", Quickshell.env("HOME") + "/.config/hypr/scripts/idle-apply.sh"]
        hypridleCtl.running = true
    }

    // night light: hyprsunset applies the warm temperature while it runs; killing it resets
    Process {
        id: nightProc
        command: ["hyprsunset", "-t", "4000"]
        running: w.nightOn
    }
    function toggleNight() { w.nightOn = !w.nightOn }

    // ======================================================================
    //  Tasks (persisted)
    // ======================================================================
    function addTask(text) {
        var t = (text || "").trim()
        if (!t) return
        var a = (tasksData.items || []).slice()
        a.push({ text: t, done: false })
        tasksData.items = a
        tasksView.writeAdapter()
    }
    function toggleTask(i) {
        var a = (tasksData.items || []).slice()
        if (i < 0 || i >= a.length) return
        a[i] = { text: a[i].text, done: !a[i].done }
        tasksData.items = a
        tasksView.writeAdapter()
    }
    function removeTask(i) {
        var a = (tasksData.items || []).slice()
        if (i < 0 || i >= a.length) return
        a.splice(i, 1)
        tasksData.items = a
        tasksView.writeAdapter()
    }
    FileView {
        id: tasksView
        path: Quickshell.env("HOME") + "/.config/quickshell/bar/tasks.json"
        watchChanges: true
        onAdapterUpdated: writeAdapter()
        onLoadFailed: function (error) { if (error === FileViewError.FileNotFound) writeAdapter() }
        JsonAdapter { id: tasksData; property var items: [] }
    }

    // ======================================================================
    //  Window
    // ======================================================================
    anchors { top: true; left: true; right: true; bottom: true }
    exclusionMode: ExclusionMode.Ignore
    exclusiveZone: 0
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-sidebar"
    WlrLayershell.keyboardFocus: w.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    visible: false

    onOpenChanged: {
        if (open) {
            closeTimer.stop(); w.visible = true; focusTimer.restart()
            w.pomoRollDay()        // reset the daily counter if it's a new day
        } else closeTimer.restart()
    }
    Timer { id: closeTimer; interval: 240; onTriggered: if (!w.open) w.visible = false }
    Timer { id: focusTimer; interval: 24; onTriggered: keyCatcher.forceActiveFocus() }

    // dim/frost scrim + outside-click catcher
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.42)
        opacity: w.visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent; onClicked: w.open = false }
    }

    FocusScope {
        id: keyCatcher
        anchors.fill: parent
        Keys.onEscapePressed: w.open = false

        // ---- the sliding card ----
        // Pure horizontal slide from the left edge — the card stays fully opaque as it
        // travels in (no fade/scale), so it reads as a panel coming in from the side
        // rather than growing out of a corner. It parks off the physical screen edge
        // when closed, so nothing peeks.
        Item {
            id: cardWrap
            width: w.cardW
            anchors { top: parent.top; bottom: parent.bottom }
            anchors.topMargin: 12
            anchors.bottomMargin: 12
            Behavior on width { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            // dock to the configured edge; slide in from that side
            x: w.onRight
               ? (w.visible ? (parent.width - w.cardW - 12) : (parent.width + 48))
               : (w.visible ? 12 : -(w.cardW + 48))
            Behavior on x { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

            RectangularShadow {
                anchors.fill: bg
                radius: bg.radius
                blur: 46
                spread: 1
                offset.x: w.onRight ? -10 : 10
                color: Qt.rgba(0, 0, 0, 0.5)
            }

            Rectangle {
                id: bg
                anchors.fill: parent
                radius: 26
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.panel.popupBg }
                    GradientStop { position: 1.0; color: Theme.panel.popupBg2 }
                }
                border.width: 1
                border.color: Theme.panel.popupBorder
                MouseArea { anchors.fill: parent }   // swallow clicks

                // ---- tab switcher (General | AI) ----
                Item {
                    id: tabBar
                    anchors { top: parent.top; left: parent.left; right: parent.right }
                    anchors.topMargin: 14
                    anchors.leftMargin: 18
                    anchors.rightMargin: 18
                    height: 38
                    Rectangle {
                        anchors.fill: parent
                        radius: 12
                        color: Theme.inkP(0.05)
                        border.width: 1; border.color: Theme.inkP(0.07)
                        Row {
                            anchors.fill: parent
                            anchors.margins: 3
                            Repeater {
                                model: [{ id: "general", label: "General", glyph: "\u{f066d}" },
                                        { id: "notif",   label: "Alerts",  glyph: "\u{f009a}" },
                                        { id: "ai",      label: "AI",      glyph: "\u{f06a9}" }]
                                Item {
                                    required property var modelData
                                    width: parent.width / 3; height: parent.height
                                    Rectangle {
                                        anchors.fill: parent; radius: 9
                                        color: w.tab === modelData.id ? Theme.inkP(0.12) : "transparent"
                                        Behavior on color { ColorAnimation { duration: 130 } }
                                        Row {
                                            anchors.centerIn: parent
                                            spacing: 7
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: modelData.glyph
                                                font.family: Theme.iconFont; font.pixelSize: 14
                                                color: w.tab === modelData.id ? Theme.panel.text : Theme.inkP(0.5)
                                            }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: modelData.label
                                                font.family: Theme.font; font.pixelSize: 13
                                                font.bold: w.tab === modelData.id
                                                color: w.tab === modelData.id ? Theme.panel.text : Theme.inkP(0.5)
                                            }
                                            // Count badge — the reason to look
                                            // at the tab at all, so it belongs
                                            // on the tab rather than inside it.
                                            Rectangle {
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: modelData.id === "notif" && Notifications.count > 0
                                                width: Math.max(16, badgeT.implicitWidth + 9)
                                                height: 16
                                                radius: 8
                                                color: Notifications.doNotDisturb
                                                     ? Theme.inkP(0.2) : Theme.panel.accent
                                                Text {
                                                    id: badgeT
                                                    anchors.centerIn: parent
                                                    text: Notifications.count > 99 ? "99+" : Notifications.count
                                                    font.family: Theme.font; font.pixelSize: 9; font.bold: true
                                                    color: Notifications.doNotDisturb
                                                         ? Theme.panel.text
                                                         : Theme.on(Theme.panel, Theme.panel.accent)
                                                }
                                            }
                                        }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: w.tab = modelData.id
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- Notifications tab ----
                NotificationCenter {
                    anchors { top: tabBar.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
                    anchors.topMargin: 10
                    anchors.leftMargin: 18
                    anchors.rightMargin: 8
                    anchors.bottomMargin: 18
                    visible: w.tab === "notif"
                }

                // ---- AI tab ----
                AiChat {
                    id: aiChat
                    anchors { top: tabBar.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
                    anchors.topMargin: 12
                    anchors.leftMargin: 22
                    // right margin + the chat's internal scrollbar gutter (12) give the
                    // content ~22px right padding to match the left, with the scrollbar
                    // living in its own lane beyond the content
                    anchors.rightMargin: 10
                    anchors.bottomMargin: 18
                    visible: w.tab === "ai"
                    onRequestSettings: w.requestSettings()
                    // screenshot is driven by shell.qml (this window suspends while hidden)
                    onRequestScreenshot: w.requestScreenshot()
                }

                Flickable {
                    id: flick
                    anchors { top: tabBar.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
                    anchors.topMargin: 6
                    anchors.margins: 18
                    // smaller right margin so the scrollbar gutter (col reserves sbar.gutter)
                    // sits in the reclaimed space — keeps content's right edge level with the left
                    anchors.rightMargin: 6
                    visible: w.tab === "general"
                    contentHeight: col.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: SlimScrollBar { id: sbar }

                    Column {
                        id: col
                        width: flick.width - sbar.gutter
                        spacing: 14

                        // ---- header ----
                        Item {
                            width: parent.width; height: 40
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1
                                Text {
                                    text: w.greet
                                    font.family: Theme.font; font.pixelSize: 18; font.bold: true
                                    color: Theme.panel.text
                                }
                                Text {
                                    text: Qt.formatDateTime(clock.date, "dddd, dd MMMM")
                                    font.family: Theme.font; font.pixelSize: 12
                                    color: Theme.inkP(0.5)
                                }
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: Theme.clock24h ? Qt.formatDateTime(clock.date, "HH:mm")
                                                     : Qt.formatDateTime(clock.date, "h:mm AP")
                                font.family: Theme.font; font.pixelSize: 20; font.bold: true
                                color: Theme.panel.clockFg
                            }
                        }

                        // ============================ QUICK TOGGLES ============================
                        Row {
                            width: parent.width
                            spacing: 10
                            readonly property real tileW: (width - 2 * spacing) / 3
                            ToggleTile {
                                width: parent.tileW
                                label: "Do Not Disturb"; glyph: "\u{f009b}"
                                on: w.dndOn; accent: Theme.panel.btFg
                                onTrigger: w.toggleDnd()
                            }
                            ToggleTile {
                                width: parent.tileW
                                label: "Caffeine"; glyph: "\u{f0176}"
                                on: w.caffeineOn; accent: Theme.panel.volFg
                                onTrigger: w.toggleCaffeine()
                            }
                            ToggleTile {
                                width: parent.tileW
                                label: "Night Light"; glyph: "\u{f0594}"
                                on: w.nightOn; accent: "#ff9d4d"
                                onTrigger: w.toggleNight()
                            }
                        }

                        // ============================ MUSIC ============================
                        Rectangle {
                            width: parent.width
                            radius: 18
                            color: Theme.inkP(0.04)
                            border.width: 1; border.color: Theme.inkP(0.06)
                            implicitHeight: musicCol.implicitHeight + 28

                            Column {
                                id: musicCol
                                anchors.fill: parent
                                anchors.margins: 14
                                spacing: 12

                                SecTitle { text: "NOW PLAYING"; accent: Theme.panel.accent; glyph: "\u{f075a}" }

                                // no player → placeholder
                                Text {
                                    visible: !w.player
                                    width: parent.width
                                    text: "Nothing playing"
                                    font.family: Theme.font; font.pixelSize: 13
                                    color: Theme.inkP(0.4)
                                }

                                Row {
                                    visible: !!w.player
                                    width: parent.width
                                    spacing: 12
                                    Rectangle {
                                        width: 58; height: 58; radius: 12
                                        color: Theme.inkP(0.06)
                                        clip: true
                                        Image {
                                            anchors.fill: parent
                                            source: w.player && w.player.trackArtUrl ? w.player.trackArtUrl : ""
                                            fillMode: Image.PreserveAspectCrop
                                            visible: status === Image.Ready
                                        }
                                        Text {
                                            anchors.centerIn: parent
                                            visible: !(w.player && w.player.trackArtUrl)
                                            text: "\u{f075a}"
                                            font.family: Theme.iconFont; font.pixelSize: 24
                                            color: Theme.panel.accent
                                        }
                                    }
                                    Column {
                                        width: parent.width - 70
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 3
                                        Text {
                                            width: parent.width
                                            text: w.player ? (w.player.trackTitle || "Unknown") : ""
                                            elide: Text.ElideRight
                                            font.family: Theme.font; font.pixelSize: 14; font.bold: true
                                            color: Theme.panel.text
                                        }
                                        Text {
                                            width: parent.width
                                            text: w.player ? (w.player.trackArtist || "") : ""
                                            elide: Text.ElideRight
                                            font.family: Theme.font; font.pixelSize: 12
                                            color: Theme.inkP(0.5)
                                        }
                                    }
                                }

                                // progress
                                Column {
                                    visible: !!w.player && w.player.lengthSupported && w.player.length > 0
                                    width: parent.width
                                    spacing: 4
                                    WavyProgress {
                                        width: parent.width
                                        activeColor: Theme.panel.accent
                                        trackColor: Theme.inkP(0.10)
                                        playing: !!w.player && w.player.isPlaying
                                        progress: {
                                            w.posTick   // refresh tick
                                            if (!w.player || !w.player.length) return 0
                                            return Math.min(1, w.player.position / w.player.length)
                                        }
                                    }
                                    Item {
                                        width: parent.width; height: 12
                                        Text {
                                            anchors.left: parent.left
                                            text: { w.posTick; return w.player ? w.fmtTime(w.player.position) : "0:00" }
                                            font.family: Theme.font; font.pixelSize: 10
                                            color: Theme.inkP(0.45)
                                        }
                                        Text {
                                            anchors.right: parent.right
                                            text: w.player ? w.fmtTime(w.player.length) : "0:00"
                                            font.family: Theme.font; font.pixelSize: 10
                                            color: Theme.inkP(0.45)
                                        }
                                    }
                                }

                                // transport
                                Row {
                                    visible: !!w.player
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    spacing: 18
                                    CircleBtn {
                                        glyph: "\u{f04ae}"; size: 38; pixel: 17
                                        enabled: w.player && w.player.canGoPrevious
                                        onTrigger: if (w.player) w.player.previous()
                                    }
                                    CircleBtn {
                                        glyph: w.player && w.player.isPlaying ? "\u{f03e4}" : "\u{f040a}"
                                        size: 50; pixel: 22; filled: true; accent: Theme.panel.accent
                                        enabled: w.player && w.player.canTogglePlaying
                                        onTrigger: if (w.player) w.player.togglePlaying()
                                    }
                                    CircleBtn {
                                        glyph: "\u{f04ad}"; size: 38; pixel: 17
                                        enabled: w.player && w.player.canGoNext
                                        onTrigger: if (w.player) w.player.next()
                                    }
                                }
                            }
                        }

                        // ============================ CALENDAR ============================
                        Rectangle {
                            width: parent.width
                            radius: 18
                            color: Theme.inkP(0.04)
                            border.width: 1; border.color: Theme.inkP(0.06)
                            implicitHeight: calCol.implicitHeight + 28

                            Column {
                                id: calCol
                                anchors.fill: parent
                                anchors.margins: 14
                                spacing: 10

                                Item {
                                    width: parent.width; height: 22
                                    Text {
                                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                        text: w.monthNames[w.viewMonth] + " " + w.viewYear
                                        font.family: Theme.font; font.pixelSize: 14; font.bold: true
                                        color: Theme.panel.text
                                    }
                                    Row {
                                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                        spacing: 6
                                        CircleBtn { glyph: "\u{f0141}"; size: 24; pixel: 14; onTrigger: w.pageMonth(-1) }
                                        CircleBtn { glyph: "\u{f0150}"; size: 24; pixel: 14; onTrigger: w.calToday() }
                                        CircleBtn { glyph: "\u{f0142}"; size: 24; pixel: 14; onTrigger: w.pageMonth(1) }
                                    }
                                }

                                Grid {
                                    width: parent.width
                                    columns: 7
                                    rowSpacing: 4
                                    readonly property real cell: width / 7
                                    Repeater {
                                        model: ["Su","Mo","Tu","We","Th","Fr","Sa"]
                                        Item {
                                            width: parent.cell; height: 18
                                            Text {
                                                anchors.centerIn: parent
                                                text: modelData
                                                font.family: Theme.font; font.pixelSize: 10; font.bold: true
                                                color: Theme.inkP(0.4)
                                            }
                                        }
                                    }
                                }
                                Grid {
                                    width: parent.width
                                    columns: 7
                                    rowSpacing: 2
                                    readonly property real cell: width / 7
                                    Repeater {
                                        model: w.cells
                                        Item {
                                            width: parent.cell; height: parent.cell
                                            Rectangle {
                                                anchors.centerIn: parent
                                                width: Math.min(parent.width, parent.height) - 4
                                                height: width; radius: width / 2
                                                visible: w.isToday(modelData)
                                                color: Theme.panel.clockFg
                                            }
                                            Text {
                                                anchors.centerIn: parent
                                                visible: modelData > 0
                                                text: modelData
                                                font.family: Theme.font
                                                font.pixelSize: 12
                                                font.bold: w.isToday(modelData)
                                                color: w.isToday(modelData) ? w.ink : Theme.inkP(0.82)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ============================ POMODORO ============================
                        Rectangle {
                            id: pomoSection
                            width: parent.width
                            radius: 18
                            color: Theme.inkP(0.04)
                            border.width: 1; border.color: Theme.inkP(0.06)
                            implicitHeight: pomoCol.implicitHeight + 28
                            readonly property color pomoAccent: w.pomoColor

                            Column {
                                id: pomoCol
                                anchors.fill: parent
                                anchors.margins: 14
                                spacing: 12

                                Item {
                                    width: parent.width; height: 18
                                    SecTitle {
                                        anchors.left: parent.left
                                        text: "POMODORO"; accent: pomoSection.pomoAccent; glyph: "\u{f051b}"
                                    }
                                    // subtle "running" pulse (phase identity now lives in the ring)
                                    Row {
                                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                        spacing: 6
                                        visible: w.pomoRunning
                                        Rectangle {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 6; height: 6; radius: 3
                                            color: pomoSection.pomoAccent
                                            SequentialAnimation on opacity {
                                                running: w.pomoRunning; loops: Animation.Infinite
                                                NumberAnimation { to: 0.25; duration: 700; easing.type: Easing.InOutSine }
                                                NumberAnimation { to: 1.0;  duration: 700; easing.type: Easing.InOutSine }
                                            }
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "RUNNING"
                                            font.family: Theme.font; font.pixelSize: 9; font.bold: true
                                            font.letterSpacing: 1
                                            color: pomoSection.pomoAccent
                                        }
                                    }
                                }

                                // ---- ring: thin track + rounded progress arc + soft glow ----
                                Item {
                                    width: parent.width; height: 160
                                    Rectangle {                       // glow halo
                                        anchors.centerIn: ring
                                        width: 128; height: 128; radius: 64
                                        color: pomoSection.pomoAccent
                                        opacity: w.pomoRunning ? 0.14 : 0.06
                                        Behavior on opacity { NumberAnimation { duration: 260 } }
                                    }
                                    Canvas {
                                        id: ring
                                        anchors.centerIn: parent
                                        width: 152; height: 152
                                        property color ac: pomoSection.pomoAccent
                                        property real frac: Math.max(0, Math.min(1, w.pomoRemain / w.pomoTotal))
                                        Behavior on frac { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                                        onFracChanged: requestPaint()
                                        onAcChanged: requestPaint()
                                        onPaint: {
                                            var ctx = getContext("2d")
                                            ctx.reset()
                                            var cx = width / 2, cy = height / 2, r = width / 2 - 7
                                            ctx.beginPath(); ctx.arc(cx, cy, r, 0, 2 * Math.PI)
                                            ctx.lineWidth = 7; ctx.strokeStyle = Theme.inkP(0.08); ctx.stroke()
                                            if (frac > 0.001) {
                                                ctx.beginPath()
                                                ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * frac)
                                                ctx.lineWidth = 7; ctx.lineCap = "round"; ctx.strokeStyle = ac; ctx.stroke()
                                            }
                                        }
                                    }
                                    Column {
                                        anchors.centerIn: parent
                                        spacing: 3
                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: w.pomoLabel.toUpperCase()
                                            font.family: Theme.font; font.pixelSize: 10; font.bold: true
                                            font.letterSpacing: 2
                                            color: pomoSection.pomoAccent
                                        }
                                        Text {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: w.fmtTime(w.pomoRemain)
                                            font.family: Theme.font; font.pixelSize: 38; font.bold: true
                                            color: Theme.panel.text
                                        }
                                        // set progress dots
                                        Row {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            spacing: 5
                                            Repeater {
                                                model: pomoCfg.longEvery
                                                Rectangle {
                                                    required property int index
                                                    width: 6; height: 6; radius: 3
                                                    property bool lit: index < w.focusInSet
                                                    color: lit ? pomoSection.pomoAccent : Theme.inkP(0.16)
                                                    Behavior on color { ColorAnimation { duration: 160 } }
                                                }
                                            }
                                        }
                                    }
                                }

                                // ---- media-style transport: reset · play/pause · skip ----
                                Row {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    spacing: 24
                                    CircleBtn {
                                        anchors.verticalCenter: parent.verticalCenter
                                        glyph: "\u{f0450}"; size: 42; pixel: 18      // refresh / reset
                                        onTrigger: w.pomoReset()
                                    }
                                    CircleBtn {
                                        glyph: w.pomoRunning ? "\u{f03e4}" : "\u{f040a}"
                                        size: 60; pixel: 27; filled: true; accent: pomoSection.pomoAccent
                                        onTrigger: w.pomoRunning = !w.pomoRunning
                                    }
                                    CircleBtn {
                                        anchors.verticalCenter: parent.verticalCenter
                                        glyph: "\u{f04ad}"; size: 42; pixel: 18      // skip phase
                                        onTrigger: w.pomoSkip()
                                    }
                                }

                                // ---- preset segmented control ----
                                Rectangle {
                                    width: parent.width; height: 30; radius: 10
                                    color: Theme.inkP(0.05)
                                    border.width: 1; border.color: Theme.inkP(0.08)
                                    Row {
                                        anchors.fill: parent; anchors.margins: 3
                                        Repeater {
                                            model: w.pomoPresets
                                            Item {
                                                required property var modelData
                                                width: parent.width / 4; height: parent.height
                                                Rectangle {
                                                    anchors.fill: parent; radius: 8
                                                    // read pomoCfg props directly so the binding re-evaluates on preset change
                                                    readonly property bool active: pomoCfg.focusMins === modelData.f
                                                                                && pomoCfg.shortMins === modelData.s
                                                                                && pomoCfg.longMins === modelData.l
                                                                                && pomoCfg.longEvery === modelData.e
                                                    color: active ? pomoSection.pomoAccent : "transparent"
                                                    Behavior on color { ColorAnimation { duration: 130 } }
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: modelData.name
                                                        font.family: Theme.font; font.pixelSize: 11; font.bold: parent.active
                                                        color: parent.active ? w.ink : Theme.inkP(0.6)
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                        onClicked: w.applyPreset(modelData)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // ---- daily goal progress ----
                                Column {
                                    width: parent.width; spacing: 6
                                    Item {
                                        width: parent.width; height: 12
                                        Text {
                                            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                            text: "TODAY"
                                            font.family: Theme.font; font.pixelSize: 9; font.bold: true
                                            font.letterSpacing: 1
                                            color: Theme.inkP(0.4)
                                        }
                                        Text {
                                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                            text: pomoCfg.sessToday + " / " + pomoCfg.dailyGoal
                                            font.family: Theme.font; font.pixelSize: 10; font.bold: true
                                            color: pomoCfg.sessToday >= pomoCfg.dailyGoal ? Theme.panel.clockFg : Theme.inkP(0.6)
                                        }
                                    }
                                    Rectangle {
                                        width: parent.width; height: 6; radius: 3
                                        color: Theme.inkP(0.08)
                                        Rectangle {
                                            height: parent.height; radius: 3
                                            width: parent.width * Math.min(1, pomoCfg.sessToday / Math.max(1, pomoCfg.dailyGoal))
                                            color: pomoCfg.sessToday >= pomoCfg.dailyGoal ? Theme.panel.clockFg : pomoSection.pomoAccent
                                            Behavior on width { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                                        }
                                    }
                                }

                                // ---- advanced settings (collapsible) ----
                                Rectangle { width: parent.width; height: 1; color: Theme.inkP(0.06) }

                                Item {
                                    width: parent.width; height: 22
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: w.pomoAdvanced = !w.pomoAdvanced
                                    }
                                    Row {
                                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                        spacing: 7
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "\u{f0493}"   // cog
                                            font.family: Theme.iconFont; font.pixelSize: 13
                                            color: Theme.inkP(0.5)
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "Settings"
                                            font.family: Theme.font; font.pixelSize: 12; font.bold: true
                                            color: Theme.inkP(0.6)
                                        }
                                    }
                                    Text {
                                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                        text: w.pomoAdvanced ? "\u{f0143}" : "\u{f0140}"   // chevron up/down
                                        font.family: Theme.iconFont; font.pixelSize: 15
                                        color: Theme.inkP(0.45)
                                    }
                                }

                                Column {
                                    width: parent.width
                                    spacing: 9
                                    visible: w.pomoAdvanced

                                    PomoSub { text: "TIMERS" }
                                    PomoRow { label: "Focus";       value: pomoCfg.focusMins; unit: "m"; onDec: w.setFocusMins(pomoCfg.focusMins - 5); onInc: w.setFocusMins(pomoCfg.focusMins + 5) }
                                    PomoRow { label: "Short break"; value: pomoCfg.shortMins; unit: "m"; onDec: w.setShortMins(pomoCfg.shortMins - 1); onInc: w.setShortMins(pomoCfg.shortMins + 1) }
                                    PomoRow { label: "Long break";  value: pomoCfg.longMins;  unit: "m"; onDec: w.setLongMins(pomoCfg.longMins - 5);  onInc: w.setLongMins(pomoCfg.longMins + 5) }

                                    PomoSub { text: "CYCLE" }
                                    PomoRow { label: "Long break every"; value: pomoCfg.longEvery; unit: ""; onDec: w.setLongEvery(pomoCfg.longEvery - 1); onInc: w.setLongEvery(pomoCfg.longEvery + 1) }
                                    PomoRow { label: "Daily goal";       value: pomoCfg.dailyGoal; unit: ""; onDec: w.setDailyGoal(pomoCfg.dailyGoal - 1); onInc: w.setDailyGoal(pomoCfg.dailyGoal + 1) }

                                    Item { width: 1; height: 3 }
                                    Rectangle { width: parent.width; height: 1; color: Theme.inkP(0.06) }
                                    Item { width: 1; height: 3 }

                                    PomoSub { text: "AUTOMATION" }
                                    SwitchRow { label: "Auto-start breaks"; on: pomoCfg.autoBreaks; accent: pomoSection.pomoAccent; onToggle: { pomoCfg.autoBreaks = !pomoCfg.autoBreaks; w.pomoSave() } }
                                    SwitchRow { label: "Auto-start focus";  on: pomoCfg.autoFocus;  accent: pomoSection.pomoAccent; onToggle: { pomoCfg.autoFocus = !pomoCfg.autoFocus; w.pomoSave() } }
                                    SwitchRow { label: "Chime when finished"; on: pomoCfg.soundOn;  accent: pomoSection.pomoAccent; onToggle: { pomoCfg.soundOn = !pomoCfg.soundOn; w.pomoSave() } }
                                }
                            }
                        }

                        // ============================ TASKS ============================
                        Rectangle {
                            width: parent.width
                            radius: 18
                            color: Theme.inkP(0.04)
                            border.width: 1; border.color: Theme.inkP(0.06)
                            implicitHeight: tasksCol.implicitHeight + 28

                            Column {
                                id: tasksCol
                                anchors.fill: parent
                                anchors.margins: 14
                                spacing: 10

                                Item {
                                    width: parent.width; height: 18
                                    SecTitle {
                                        anchors.left: parent.left
                                        text: "TASKS"; accent: Theme.panel.taskFg; glyph: "\u{f0139}"
                                    }
                                    Text {
                                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                        text: (tasksData.items ? tasksData.items.length : 0) + " items"
                                        font.family: Theme.font; font.pixelSize: 11
                                        color: Theme.inkP(0.4)
                                    }
                                }

                                // add field
                                Rectangle {
                                    width: parent.width; height: 38; radius: 11
                                    color: Theme.inkP(0.06)
                                    border.width: 1
                                    border.color: addField.activeFocus ? Theme.panel.taskFg : Theme.inkP(0.08)
                                    Row {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12; anchors.rightMargin: 8
                                        spacing: 8
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "\u{f0415}"
                                            font.family: Theme.iconFont; font.pixelSize: 15
                                            color: Theme.panel.taskFg
                                        }
                                        TextField {
                                            id: addField
                                            width: parent.width - 32
                                            anchors.verticalCenter: parent.verticalCenter
                                            placeholderText: "Add a task…"
                                            color: Theme.panel.text
                                            placeholderTextColor: Theme.inkP(0.35)
                                            font.family: Theme.font; font.pixelSize: 13
                                            background: null
                                            onAccepted: { w.addTask(text); text = "" }
                                        }
                                    }
                                }

                                // empty hint
                                Text {
                                    visible: !tasksData.items || tasksData.items.length === 0
                                    width: parent.width
                                    text: "No tasks yet — add one above."
                                    font.family: Theme.font; font.pixelSize: 12
                                    color: Theme.inkP(0.35)
                                }

                                // list
                                Column {
                                    width: parent.width
                                    spacing: 6
                                    Repeater {
                                        model: tasksData.items
                                        Item {
                                            required property var modelData
                                            required property int index
                                            width: tasksCol.width; height: 32
                                            Rectangle {
                                                anchors.fill: parent; radius: 9
                                                color: rowHover.hovered ? Theme.inkP(0.05) : "transparent"
                                            }
                                            HoverHandler { id: rowHover }
                                            Row {
                                                anchors.fill: parent
                                                anchors.leftMargin: 6; anchors.rightMargin: 6
                                                spacing: 10
                                                // checkbox
                                                Rectangle {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    width: 18; height: 18; radius: 6
                                                    color: modelData.done ? Theme.panel.taskFg : "transparent"
                                                    border.width: 1.5
                                                    border.color: modelData.done ? Theme.panel.taskFg : Theme.inkP(0.3)
                                                    Text {
                                                        anchors.centerIn: parent
                                                        visible: modelData.done
                                                        text: "\u{f012c}"
                                                        font.family: Theme.iconFont; font.pixelSize: 12
                                                        color: w.ink
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: w.toggleTask(index)
                                                    }
                                                }
                                                Text {
                                                    width: parent.width - 60
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: modelData.text
                                                    elide: Text.ElideRight
                                                    font.family: Theme.font; font.pixelSize: 13
                                                    font.strikeout: modelData.done
                                                    color: modelData.done ? Theme.inkP(0.4) : Theme.inkP(0.9)
                                                }
                                            }
                                            // remove
                                            Text {
                                                anchors.right: parent.right; anchors.rightMargin: 8
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: rowHover.hovered
                                                text: "\u{f0156}"
                                                font.family: Theme.iconFont; font.pixelSize: 15
                                                color: Theme.inkP(0.5)
                                                MouseArea {
                                                    anchors.fill: parent; anchors.margins: -6
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: w.removeTask(index)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ============================ NOTES ============================
                        Rectangle {
                            width: parent.width
                            radius: 18
                            color: Theme.inkP(0.04)
                            border.width: 1; border.color: Theme.inkP(0.06)
                            implicitHeight: notesCol.implicitHeight + 28

                            Column {
                                id: notesCol
                                anchors.fill: parent
                                anchors.margins: 14
                                spacing: 10

                                Item {
                                    width: parent.width; height: 18
                                    SecTitle {
                                        anchors.left: parent.left
                                        text: "QUICK NOTES"; accent: Theme.panel.netFg; glyph: "\u{f09a9}"
                                    }
                                    Text {
                                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                        text: notesSaveTimer.running ? "saving…" : "saved"
                                        font.family: Theme.font; font.pixelSize: 10
                                        color: Theme.inkP(0.3)
                                    }
                                }

                                Rectangle {
                                    width: parent.width
                                    radius: 11
                                    color: Theme.inkP(0.06)
                                    border.width: 1
                                    border.color: notesField.activeFocus ? Theme.panel.netFg : Theme.inkP(0.08)
                                    implicitHeight: Math.max(96, notesField.implicitHeight + 20)

                                    TextArea {
                                        id: notesField
                                        anchors.fill: parent
                                        anchors.margins: 10
                                        text: notesData.text
                                        placeholderText: "Jot something down…"
                                        placeholderTextColor: Theme.inkP(0.3)
                                        color: Theme.panel.text
                                        font.family: Theme.font; font.pixelSize: 13
                                        wrapMode: TextArea.Wrap
                                        selectByMouse: true
                                        background: null
                                        // persist shortly after typing stops (debounced)
                                        onTextChanged: if (text !== notesData.text) notesSaveTimer.restart()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Timer {
        id: notesSaveTimer
        interval: 600
        onTriggered: { notesData.text = notesField.text; notesView.writeAdapter() }
    }

    // ---- small inline helpers ----
    component SecTitle: Row {
        property string text: ""
        property string glyph: ""
        property color accent: Theme.panel.accent
        spacing: 7
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: parent.glyph
            font.family: Theme.iconFont; font.pixelSize: 13
            color: parent.accent
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: parent.text
            font.family: Theme.font; font.pixelSize: 11; font.bold: true
            color: Theme.inkP(0.55)
        }
    }

    component CircleBtn: Rectangle {
        id: cb
        property string glyph: ""
        property int size: 38
        property int pixel: 16
        property bool filled: false
        property color accent: Theme.panel.accent
        property bool enabled: true
        signal trigger()
        width: size; height: size; radius: size / 2
        color: filled ? accent
               : cbHover.hovered ? Theme.inkP(0.1) : Theme.inkP(0.05)
        opacity: enabled ? 1 : 0.35
        Behavior on color { ColorAnimation { duration: 110 } }
        Text {
            anchors.centerIn: parent
            text: cb.glyph
            font.family: Theme.iconFont; font.pixelSize: cb.pixel
            color: cb.filled ? Qt.rgba(0.07, 0.07, 0.09, 1) : Theme.panel.text
        }
        HoverHandler { id: cbHover; enabled: cb.enabled }
        MouseArea {
            anchors.fill: parent
            enabled: cb.enabled
            cursorShape: Qt.PointingHandCursor
            onClicked: cb.trigger()
        }
    }

    // labelled −/value/+ stepper used by the pomodoro settings
    component Stepper: Column {
        id: st
        property string label: ""
        property int value: 0
        property string suffix: "m"
        signal dec()
        signal inc()
        spacing: 4
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: st.label
            font.family: Theme.font; font.pixelSize: 10; font.bold: true
            color: Theme.inkP(0.45)
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 5
            CircleBtn { glyph: "\u{f0374}"; size: 22; pixel: 13; enabled: !w.pomoRunning; onTrigger: st.dec() }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: 32; horizontalAlignment: Text.AlignHCenter
                text: st.value + st.suffix
                font.family: Theme.font; font.pixelSize: 12; font.bold: true
                color: Theme.panel.text
            }
            CircleBtn { glyph: "\u{f0415}"; size: 22; pixel: 13; enabled: !w.pomoRunning; onTrigger: st.inc() }
        }
    }

    // small letter-spaced group header for the pomodoro settings
    component PomoSub: Text {
        topPadding: 4
        font.family: Theme.font; font.pixelSize: 10; font.bold: true
        font.letterSpacing: 1.5
        color: Theme.inkP(0.38)
    }

    // full-width setting row: label on the left, an inline − value + stepper pill right
    component PomoRow: Item {
        id: pr
        property string label: ""
        property int value: 0
        property string unit: "m"
        signal dec()
        signal inc()
        width: parent ? parent.width : 0
        height: 34
        Text {
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            text: pr.label
            font.family: Theme.font; font.pixelSize: 13
            color: Theme.inkP(0.82)
        }
        Rectangle {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            width: 112; height: 30; radius: 10
            color: Theme.inkP(0.05)
            border.width: 1; border.color: Theme.inkP(0.09)
            opacity: w.pomoRunning ? 0.4 : 1
            Text {
                id: minusT
                anchors.left: parent.left; anchors.leftMargin: 13; anchors.verticalCenter: parent.verticalCenter
                text: "\u{f0374}"
                font.family: Theme.iconFont; font.pixelSize: 16
                color: minusHover.hovered ? Theme.panel.text : Theme.inkP(0.55)
                HoverHandler { id: minusHover; enabled: !w.pomoRunning }
                MouseArea { anchors.fill: parent; anchors.margins: -9; enabled: !w.pomoRunning; cursorShape: Qt.PointingHandCursor; onClicked: pr.dec() }
            }
            Text {
                anchors.centerIn: parent
                text: pr.value + pr.unit
                font.family: Theme.font; font.pixelSize: 13; font.bold: true
                color: Theme.panel.text
            }
            Text {
                id: plusT
                anchors.right: parent.right; anchors.rightMargin: 13; anchors.verticalCenter: parent.verticalCenter
                text: "\u{f0415}"
                font.family: Theme.iconFont; font.pixelSize: 16
                color: plusHover.hovered ? Theme.panel.text : Theme.inkP(0.55)
                HoverHandler { id: plusHover; enabled: !w.pomoRunning }
                MouseArea { anchors.fill: parent; anchors.margins: -9; enabled: !w.pomoRunning; cursorShape: Qt.PointingHandCursor; onClicked: pr.inc() }
            }
        }
    }

    // small selectable chip (pomodoro presets)
    component Chip: Rectangle {
        id: chip
        property string label: ""
        property bool active: false
        property color accent: Theme.panel.accent
        signal trigger()
        implicitWidth: chipText.implicitWidth + 22
        height: 26; radius: 13
        color: active ? accent : (chipHover.hovered ? Theme.inkP(0.1) : Theme.inkP(0.05))
        border.width: 1
        border.color: active ? accent : Theme.inkP(0.1)
        Behavior on color { ColorAnimation { duration: 120 } }
        Text {
            id: chipText
            anchors.centerIn: parent
            text: chip.label
            font.family: Theme.font; font.pixelSize: 11; font.bold: true
            color: chip.active ? Qt.rgba(0.07, 0.07, 0.09, 1) : Theme.inkP(0.75)
        }
        HoverHandler { id: chipHover }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: chip.trigger() }
    }

    // full-width label + sliding toggle switch
    component SwitchRow: Item {
        id: sr
        property string label: ""
        property bool on: false
        property color accent: Theme.panel.accent
        signal toggle()
        width: parent ? parent.width : 0
        height: 22
        Text {
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
            text: sr.label
            font.family: Theme.font; font.pixelSize: 12
            color: Theme.inkP(0.7)
        }
        Rectangle {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            width: 36; height: 20; radius: 10
            color: sr.on ? sr.accent : Theme.inkP(0.12)
            Behavior on color { ColorAnimation { duration: 140 } }
            Rectangle {
                width: 15; height: 15; radius: 7.5; color: Theme.panel.text
                anchors.verticalCenter: parent.verticalCenter
                x: sr.on ? parent.width - width - 2.5 : 2.5
                Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            }
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sr.toggle() }
    }

    // square quick-toggle tile (icon + label, lit when on)
    component ToggleTile: Rectangle {
        id: tt
        property string label: ""
        property string glyph: ""
        property bool on: false
        property color accent: Theme.panel.accent
        signal trigger()
        height: 64; radius: 14
        color: on ? Qt.rgba(tt.accent.r, tt.accent.g, tt.accent.b, 0.16)
               : (ttHover.hovered ? Theme.inkP(0.07) : Theme.inkP(0.04))
        border.width: 1
        border.color: on ? tt.accent : Theme.inkP(0.07)
        Behavior on color { ColorAnimation { duration: 130 } }
        Behavior on border.color { ColorAnimation { duration: 130 } }
        Column {
            anchors.centerIn: parent
            spacing: 5
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: tt.glyph
                font.family: Theme.iconFont; font.pixelSize: 20
                color: tt.on ? tt.accent : Theme.inkP(0.55)
                Behavior on color { ColorAnimation { duration: 130 } }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: tt.width - 10
                horizontalAlignment: Text.AlignHCenter
                text: tt.label
                elide: Text.ElideRight
                font.family: Theme.font; font.pixelSize: 10; font.bold: tt.on
                color: tt.on ? Theme.panel.text : Theme.inkP(0.5)
            }
        }
        HoverHandler { id: ttHover }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: tt.trigger() }
    }

    component PillBtn: Rectangle {
        id: pb
        property string label: ""
        property bool filled: false
        property color accent: Theme.panel.accent
        signal trigger()
        implicitWidth: pbText.implicitWidth + 30
        height: 34; radius: 17
        color: filled ? accent
               : pbHover.hovered ? Theme.inkP(0.1) : Theme.inkP(0.05)
        border.width: filled ? 0 : 1
        border.color: Theme.inkP(0.1)
        Behavior on color { ColorAnimation { duration: 110 } }
        Text {
            id: pbText
            anchors.centerIn: parent
            text: pb.label
            font.family: Theme.font; font.pixelSize: 13; font.bold: true
            color: pb.filled ? Qt.rgba(0.07, 0.07, 0.09, 1) : Theme.panel.text
        }
        HoverHandler { id: pbHover }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: pb.trigger() }
    }
}
