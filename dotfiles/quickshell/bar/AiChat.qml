//
// AiChat — the chat surface shown in the Sidebar's "AI" tab.
//
// Talks to the AiService singleton (which owns the python backend). Renders the
// open conversation as a thread of message bubbles: user messages in a right
// bubble, assistant responses full-width with Markdown, and tool calls as inline
// cards (with Run/Deny confirmation in manual mode). A growing multi-line input
// sits at the bottom; provider + model selectors and the auto-mode toggle at top;
// a sliding history pane lists stored conversations.
//
import QtQuick
import QtQuick.Controls
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import "."

Item {
    id: chat

    signal requestSettings()

    readonly property var providers: Settings.aiProviders || []
    property string providerName: Settings.aiActiveProvider
    property string modelId: Settings.aiActiveModel
    property bool historyOpen: false
    property string picker: ""          // full-area selector overlay: "" | "prov" | "model" | "persona"
    property int copiedMid: -1          // message whose "copied!" tick is showing

    // ---- personas (per-conversation system prompt) ----
    // A persona chosen here applies to the *next* new chat; reopening an old chat keeps
    // whatever persona it was created with (stored server-side per conversation).
    readonly property var personas: [
        { label: "Default",  glyph: "\u{f0004}", prompt: "" },
        { label: "Coder",    glyph: "\u{f0a30}", prompt: "You are an expert software engineer. Be precise and concise; prefer code and concrete commands over prose; explain only what's non-obvious. Assume a Linux/Hyprland desktop." },
        { label: "Shell",    glyph: "\u{f018d}", prompt: "You are a Linux shell expert. Answer with the exact command(s) to run, then a one-line explanation. Prefer running tools to inspect the system when helpful." },
        { label: "Writer",   glyph: "\u{f09a8}", prompt: "You are a sharp writing assistant. Improve clarity and flow, keep the user's voice, and be concise. Offer the revised text directly." },
        { label: "Tutor",    glyph: "\u{f1a64}", prompt: "You are a patient tutor. Explain step by step from first principles, check understanding, and use small concrete examples." }
    ]
    property int personaIdx: 0          // index into personas, for a new chat
    readonly property var curPersona: personas[Math.max(0, Math.min(personaIdx, personas.length - 1))]

    // copy an answer to the Wayland clipboard (Text isn't mouse-selectable)
    Process { id: copyProc }
    Timer { id: copiedReset; interval: 1200; onTriggered: chat.copiedMid = -1 }
    function copyAnswer(text, mid) {
        copyProc.command = ["sh", "-c", "printf '%s' \"$1\" | wl-copy", "_", text]
        copyProc.running = true
        chat.copiedMid = mid
        copiedReset.restart()
    }

    readonly property var providerNames: {
        var o = []
        for (var i = 0; i < chat.providers.length; i++) o.push(chat.providers[i].name)
        return o
    }

    function providerByName(n) {
        var ps = chat.providers
        for (var i = 0; i < ps.length; i++) if (ps[i].name === n) return ps[i]
        return ps.length ? ps[0] : null
    }
    readonly property var curProvider: providerByName(providerName)
    readonly property var modelOptions: {
        var base = []
        if (curProvider && curProvider.model) base.push(curProvider.model)
        var ml = AiService.modelList || []
        for (var i = 0; i < ml.length; i++) if (base.indexOf(ml[i]) < 0) base.push(ml[i])
        return base
    }

    function setProvider(n) {
        Settings.aiActiveProvider = n
        var p = providerByName(n)
        if (p && p.model) Settings.aiActiveModel = p.model
        Settings.save()
        chat.providerName = n
        chat.modelId = Settings.aiActiveModel
        chat.picker = ""
        // model fetch is driven by onProviderNameChanged (covers the startup case too,
        // where Settings loads its file after this component completes)
    }
    function setModel(m) {
        Settings.aiActiveModel = m
        Settings.save()
        chat.modelId = m
        chat.picker = ""
    }

    // Qt's Markdown (md4c) only recognises a GFM table when a blank line precedes it.
    // Many models emit "text:\n| a | b |\n|---|---|", which then renders as raw pipes.
    // Insert the missing blank line before any table header so tables format reliably.
    function mdNormalize(s) {
        if (!s || s.indexOf("|") < 0) return s
        var lines = s.split("\n")
        var out = []
        for (var i = 0; i < lines.length; i++) {
            var ln = lines[i]
            var next = i + 1 < lines.length ? lines[i + 1] : ""
            var isHeader = ln.indexOf("|") >= 0 && next.indexOf("-") >= 0
                           && /^[\s|:\-]+$/.test(next)
            if (isHeader && out.length > 0 && out[out.length - 1].trim() !== "")
                out.push("")
            out.push(ln)
        }
        return out.join("\n")
    }

    // ---- web_search rendering helpers ----
    function searchQuery(argsStr) {
        try { return JSON.parse(argsStr).query || "" } catch (e) { return "" }
    }
    function searchData(resultStr) {
        try { var d = JSON.parse(resultStr); return (d && d.results) ? d : null } catch (e) { return null }
    }
    function domainOf(url) {
        return (url || "").replace(/^https?:\/\//, "").replace(/^www\./, "").split("/")[0]
    }
    // ---- run_shell / python_eval / file tool helpers ----
    function shellData(resultStr) {
        try {
            var d = JSON.parse(resultStr)
            return (d && (d.command !== undefined || d.code !== undefined) && d.exit !== undefined) ? d : null
        } catch (e) { return null }
    }
    function httpData(resultStr) {
        try { var d = JSON.parse(resultStr); return (d && d.url !== undefined && d.text !== undefined) ? d : null }
        catch (e) { return null }
    }
    function argOf(argsStr, key) {
        try { return JSON.parse(argsStr)[key] || "" } catch (e) { return "" }
    }
    function baseName(p) {
        p = (p || "").replace(/\/+$/, "")
        var i = p.lastIndexOf("/")
        return i >= 0 ? p.slice(i + 1) : p
    }

    // ---- attachments (images / files the user adds to the next message) ----
    ListModel { id: pendingAtts }   // { kind: "image"|"text", path, name }
    readonly property string scratchDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/quickshell-ai"
    property bool filePickOpen: false
    property string pickPath: Quickshell.env("HOME") || "/home"
    onFilePickOpenChanged: if (filePickOpen) pickPath = Quickshell.env("HOME") || "/home"
    function pickParent() {
        var p = chat.pickPath.replace(/\/+$/, "")
        var i = p.lastIndexOf("/")
        chat.pickPath = i > 0 ? p.substring(0, i) : "/"
    }

    function addAttachment(kind, path, name) {
        if (!path || !path.length) return
        for (var i = 0; i < pendingAtts.count; i++)
            if (pendingAtts.get(i).path === path) return   // no dupes
        pendingAtts.append({ kind: kind, path: path, name: name || chat.baseName(path) })
    }
    function removeAttachment(i) { if (i >= 0 && i < pendingAtts.count) pendingAtts.remove(i) }
    function attachmentsArray() {
        var a = []
        for (var i = 0; i < pendingAtts.count; i++) {
            var m = pendingAtts.get(i)
            a.push({ kind: m.kind, path: m.path, name: m.name,
                     mime: m.kind === "image" ? "image/png" : "text/plain" })
        }
        return a
    }
    function isImageName(n) { return /\.(png|jpe?g|webp|gif|bmp)$/i.test(n || "") }
    function attsOf(s) { try { return JSON.parse(s || "[]") } catch (e) { return [] } }

    // ---- cost meter helpers ----
    function fmtTokens(n) {
        n = n || 0
        if (n >= 1000000) return (n / 1000000).toFixed(2) + "M"
        if (n >= 1000) return (n / 1000).toFixed(1) + "k"
        return "" + n
    }
    readonly property real estCost: (AiService.tokensIn / 1000000) * (Settings.aiPriceIn || 0)
                                  + (AiService.tokensOut / 1000000) * (Settings.aiPriceOut || 0)

    // Region screenshots are driven from shell.qml (the always-mapped bar), NOT here:
    // the sidebar must hide so it isn't in the shot / doesn't hold input focus, but a
    // hidden Quickshell window suspends its QML engine — so a capture timer living in
    // this window would never fire. shell.qml hides us, runs grim+slurp, then re-opens
    // us and calls addAttachment() with the result.
    signal requestScreenshot()
    function takeScreenshot() {
        if (AiService.streaming) return
        chat.requestScreenshot()
    }

    function doSend() {
        var txt = input.text
        if ((!txt || !txt.trim().length) && pendingAtts.count === 0) return
        if (AiService.streaming) return
        if (!chat.curProvider) { chat.requestSettings(); return }
        if (AiService.secretsLocked()) return   // the unlock overlay is shown
        // persona only matters when starting a fresh conversation
        var persona = (AiService.currentId === 0 && chat.personaIdx > 0)
                      ? { label: chat.curPersona.label, prompt: chat.curPersona.prompt } : null
        AiService.send(txt, chat.providerName, chat.modelId, Settings.aiAutoMode, Settings.aiThink,
                       chat.attachmentsArray(), persona)
        input.text = ""
        pendingAtts.clear()
    }

    Component.onCompleted: {
        AiService.ensureStarted()
        if (!chat.providerName && chat.providers.length) chat.setProvider(chat.providers[0].name)
    }
    // Fetch models whenever the active provider becomes known or changes. This fires
    // when Settings finishes loading settings.json (providerName binding updates) — the
    // case Component.onCompleted misses, since the file loads asynchronously.
    onProviderNameChanged: if (chat.providerName) AiService.fetchModels(chat.providerName)
    // re-default the provider if the list changes (e.g. first one added in Settings)
    Connections {
        target: Settings
        function onAiProvidersChanged() {
            if (!chat.providerByName(chat.providerName) && chat.providers.length)
                chat.setProvider(chat.providers[0].name)
        }
    }
    // reflect the opened conversation's persona (by label) in the toolbar glyph
    Connections {
        target: AiService
        function onCurrentIdChanged() {
            if (AiService.currentId === 0) return
            var cs = AiService.conversations || []
            for (var i = 0; i < cs.length; i++) {
                if (cs[i].id === AiService.currentId) {
                    var lbl = cs[i].persona || "Default"
                    for (var j = 0; j < chat.personas.length; j++)
                        if (chat.personas[j].label === lbl) { chat.personaIdx = j; break }
                    break
                }
            }
        }
    }

    // =======================================================================
    //  Empty state — no provider configured yet
    // =======================================================================
    Item {
        anchors.fill: parent
        visible: chat.providers.length === 0
        Column {
            anchors.centerIn: parent
            width: parent.width - 60
            spacing: 14
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "\u{f06a9}"
                font.family: Theme.iconFont; font.pixelSize: 46
                color: Theme.inkP(0.25)
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: "No AI provider yet.\nAdd an endpoint and API key to start chatting."
                font.family: Theme.font; font.pixelSize: 14
                color: Theme.inkP(0.55)
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 156; height: 38; radius: 12
                color: openHover.hovered ? Qt.lighter(Theme.panel.accent, 1.1) : Theme.panel.accent
                Text {
                    anchors.centerIn: parent
                    text: "Open AI Settings"
                    font.family: Theme.font; font.pixelSize: 13; font.bold: true
                    color: Qt.rgba(0.06, 0.06, 0.08, 1)
                }
                HoverHandler { id: openHover }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: chat.requestSettings() }
            }
        }
    }

    // =======================================================================
    //  Main column: toolbar · thread · input
    // =======================================================================
    Column {
        anchors.fill: parent
        spacing: 16
        visible: chat.providers.length > 0

        // ---------------- toolbar ----------------
        // toolbar / input keep a right inset equal to the thread's scrollbar gutter,
        // so their right edge lines up with the message content (scrollbar sits beyond it)
        Item {
            width: parent.width - threadScroll.gutter
            height: 36
            z: 50

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                IconBtn { glyph: "\u{f0363}"; tip: "Conversations"; onTrigger: chat.historyOpen = true }
                IconBtn { glyph: "\u{f0415}"; tip: "New chat"; onTrigger: { AiService.newChat() } }
                // persona — only selectable for a new chat; shows the active one otherwise
                IconBtn {
                    glyph: chat.curPersona.glyph
                    tip: "Persona: " + chat.curPersona.label
                    onTrigger: chat.picker = "persona"
                }
            }

            Row {
                anchors.centerIn: parent
                spacing: 8
                SelChip {
                    width: 138
                    current: chat.providerName
                    placeholder: "Provider"
                    onTrigger: chat.picker = "prov"
                }
                SelChip {
                    width: 152
                    current: chat.modelId
                    placeholder: AiService.modelsLoading ? "loading…" : "Model"
                    onTrigger: chat.picker = "model"
                }
            }

            // mode toggles: Think + Auto
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 7
                MiniToggle {
                    glyph: "\u{f1719}"; label: "Think"
                    on: Settings.aiThink; accent: Theme.panel.btFg
                    onToggle: { Settings.aiThink = !Settings.aiThink; Settings.save() }
                }
                MiniToggle {
                    glyph: "\u{f0241}"; label: "Auto"
                    on: Settings.aiAutoMode; accent: Theme.panel.clockFg
                    onToggle: { Settings.aiAutoMode = !Settings.aiAutoMode; Settings.save() }
                }
            }
        }

        // ---------------- thread ----------------
        ListView {
            id: thread
            width: parent.width
            // Fill the leftover space above the input. The Column's 16px spacing
            // applies to each visible gap (toolbar↔thread↔[costMeter]↔input): 2
            // gaps normally, 3 once the cost meter appears — hence the conditional
            // (a fixed 32 here used to overflow by 16px when the meter showed,
            // shoving the input box flush against the bottom). The trailing -2
            // leaves a small deliberate bottom padding below the input box.
            height: parent.height - 36 - inputBox.height - costMeter.height - (costMeter.visible ? 48 : 32) - 2
            clip: true
            spacing: 22
            model: AiService.chat
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: SlimScrollBar { id: threadScroll }
            cacheBuffer: 4000

            onCountChanged: positionViewAtEnd()
            Timer { running: AiService.streaming; interval: 120; repeat: true; onTriggered: thread.positionViewAtEnd() }

            // welcome hint inside an empty conversation
            Text {
                anchors.centerIn: parent
                visible: thread.count === 0
                width: thread.width - 40
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: "Ask anything — I can read your files, run commands, and search the web."
                font.family: Theme.font; font.pixelSize: 13
                color: Theme.inkP(0.32)
            }

            delegate: Item {
                id: del
                required property int index
                required property string role
                required property string content
                required property string name
                required property string args
                required property string result
                required property string status
                required property string kind
                required property string callId
                required property string reasoning
                required property bool needsConfirm
                required property bool streaming
                property bool thinkOpen: true
                property int webPage: 0   // web_search carousel page

                width: thread.width - threadScroll.gutter
                // collapse empty assistant placeholders that only carried a tool call (and no thinking)
                readonly property bool collapsed: role === "assistant" && content.length === 0
                                                  && reasoning.length === 0 && !streaming
                height: collapsed ? 0 : childCol.implicitHeight
                visible: !collapsed

                Column {
                    id: childCol
                    width: parent.width
                    spacing: 0

                    // ---- USER bubble (right) ----
                    Loader {
                        active: del.role === "user"
                        width: parent.width
                        sourceComponent: Column {
                            id: ucol
                            width: childCol.width
                            spacing: 6
                            readonly property var atts: chat.attsOf(del.att)

                            // attachments (right-aligned): image thumbnails + file chips
                            Flow {
                                visible: ucol.atts.length > 0
                                width: parent.width
                                layoutDirection: Qt.RightToLeft
                                spacing: 6
                                Repeater {
                                    model: ucol.atts
                                    Rectangle {
                                        required property var modelData
                                        readonly property bool isImg: modelData.kind === "image"
                                        width: isImg ? 132 : Math.min(uchipT.implicitWidth + 40, 200)
                                        height: isImg ? 92 : 38
                                        radius: 10
                                        color: Theme.inkP(0.06)
                                        border.width: 1; border.color: Theme.inkP(0.12)
                                        clip: true
                                        Image {
                                            visible: parent.isImg
                                            anchors.fill: parent; anchors.margins: 1
                                            source: parent.isImg ? "file://" + modelData.path : ""
                                            fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false
                                            sourceSize.height: 184
                                        }
                                        Row {
                                            visible: !parent.isImg
                                            anchors.left: parent.left; anchors.leftMargin: 10
                                            anchors.verticalCenter: parent.verticalCenter; spacing: 7
                                            Text { anchors.verticalCenter: parent.verticalCenter; text: "\u{f0219}"; font.family: Theme.iconFont; font.pixelSize: 16; color: Theme.panel.taskFg }
                                            Text {
                                                id: uchipT
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: modelData.name || "file"; elide: Text.ElideMiddle
                                                width: Math.min(implicitWidth, 130)
                                                font.family: Theme.font; font.pixelSize: 12; color: Theme.panel.text
                                            }
                                        }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: if (parent.isImg) Qt.openUrlExternally("file://" + modelData.path)
                                        }
                                    }
                                }
                            }

                            // text bubble (only when there's text)
                            Item {
                                width: parent.width
                                visible: (del.content || "").length > 0
                                implicitHeight: visible ? ububble.height : 0
                                Rectangle {
                                    id: ububble
                                    anchors.right: parent.right
                                    width: Math.min(implicitW, parent.width * 0.82)
                                    readonly property real implicitW: utext.implicitWidth + 28
                                    height: utext.implicitHeight + 20
                                    radius: 16
                                    color: Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.22)
                                    border.width: 1
                                    border.color: Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.35)
                                    Text {
                                        id: utext
                                        anchors.fill: parent
                                        anchors.margins: 10
                                        anchors.leftMargin: 14; anchors.rightMargin: 14
                                        text: del.content
                                        wrapMode: Text.Wrap
                                        font.family: Theme.font; font.pixelSize: 14
                                        color: Theme.panel.text
                                    }
                                }
                            }
                        }
                    }

                    // ---- ASSISTANT (full width, markdown) ----
                    Loader {
                        active: del.role === "assistant"
                        width: parent.width
                        sourceComponent: Column {
                            width: childCol.width
                            spacing: 20

                            // ---- THINKING (collapsible, scrollable) ----
                            Rectangle {
                                width: parent.width
                                visible: del.reasoning.length > 0
                                radius: 11
                                color: Qt.rgba(Theme.panel.btFg.r, Theme.panel.btFg.g, Theme.panel.btFg.b, 0.06)
                                border.width: 1; border.color: Qt.rgba(Theme.panel.btFg.r, Theme.panel.btFg.g, Theme.panel.btFg.b, 0.20)
                                implicitHeight: thinkCol.implicitHeight + 16
                                Behavior on implicitHeight { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                                clip: true
                                Column {
                                    id: thinkCol
                                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                    anchors.margins: 9
                                    spacing: 8
                                    // header
                                    Item {
                                        width: parent.width; height: 20
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: del.thinkOpen = !del.thinkOpen }
                                        Row {
                                            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                            spacing: 7
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "\u{f09d2}"
                                                font.family: Theme.iconFont; font.pixelSize: 14; color: Theme.panel.btFg
                                            }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: del.streaming && del.content.length === 0 ? "Thinking…" : "Thoughts"
                                                font.family: Theme.font; font.pixelSize: 12; font.bold: true
                                                color: Theme.panel.btFg
                                            }
                                        }
                                        Text {
                                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                            text: del.thinkOpen ? "\u{f0143}" : "\u{f0140}"
                                            font.family: Theme.iconFont; font.pixelSize: 14
                                            color: Qt.rgba(Theme.panel.btFg.r, Theme.panel.btFg.g, Theme.panel.btFg.b, 0.7)
                                        }
                                    }
                                    // scrollable reasoning body — capped height so it never grows huge
                                    Flickable {
                                        id: thinkFlick
                                        visible: del.thinkOpen
                                        width: parent.width
                                        height: Math.min(reasonText.implicitHeight, 168)
                                        contentHeight: reasonText.implicitHeight
                                        clip: true
                                        boundsBehavior: Flickable.StopAtBounds
                                        ScrollBar.vertical: SlimScrollBar { id: thinkScroll }
                                        // keep the latest thinking in view while it streams
                                        onContentHeightChanged: if (del.streaming) contentY = Math.max(0, contentHeight - height)
                                        Text {
                                            id: reasonText
                                            width: thinkFlick.width - thinkScroll.gutter
                                            text: chat.mdNormalize(del.reasoning)
                                            textFormat: Text.MarkdownText
                                            wrapMode: Text.WordWrap
                                            lineHeight: 1.15
                                            lineHeightMode: Text.ProportionalHeight
                                            font.family: Theme.font; font.pixelSize: 13
                                            color: Theme.inkP(0.62)
                                        }
                                    }
                                }
                            }

                            Item {
                                width: parent.width
                                visible: del.content.length > 0
                                implicitHeight: answerText.implicitHeight
                                Text {
                                    id: answerText
                                    width: parent.width
                                    text: chat.mdNormalize(del.content)
                                    textFormat: Text.MarkdownText
                                    wrapMode: Text.WordWrap
                                    lineHeight: 1.2
                                    lineHeightMode: Text.ProportionalHeight
                                    color: Qt.rgba(0.92, 0.92, 0.94, 1)
                                    font.family: Theme.font; font.pixelSize: 14
                                    onLinkActivated: Qt.openUrlExternally(link)
                                }
                                // copy button (hover) — Text isn't selectable, so offer copy
                                Rectangle {
                                    anchors.top: parent.top; anchors.right: parent.right
                                    visible: ansHover.hovered && !del.streaming
                                    width: 26; height: 26; radius: 7
                                    color: Qt.rgba(0.17, 0.17, 0.21, 0.96)
                                    border.width: 1; border.color: Theme.inkP(0.12)
                                    Text {
                                        anchors.centerIn: parent
                                        text: chat.copiedMid === del.mid ? "\u{f012c}" : "\u{f018f}"
                                        font.family: Theme.iconFont; font.pixelSize: 14
                                        color: chat.copiedMid === del.mid ? Theme.panel.clockFg : Theme.inkP(0.75)
                                    }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: chat.copyAnswer(del.content, del.mid) }
                                }
                                HoverHandler { id: ansHover }
                            }
                            // typing indicator while waiting for first tokens
                            Row {
                                visible: del.streaming && del.content.length === 0
                                spacing: 5
                                Repeater {
                                    model: 3
                                    Rectangle {
                                        required property int index
                                        width: 7; height: 7; radius: 3.5
                                        color: Theme.inkP(0.5)
                                        SequentialAnimation on opacity {
                                            running: del.streaming; loops: Animation.Infinite
                                            PauseAnimation { duration: index * 160 }
                                            NumberAnimation { to: 0.2; duration: 320 }
                                            NumberAnimation { to: 1.0; duration: 320 }
                                            PauseAnimation { duration: (2 - index) * 160 }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ---- TOOL card ----
                    Loader {
                        active: del.role === "tool"
                        width: parent.width
                        sourceComponent: Rectangle {
                            id: toolCard
                            readonly property string tname: del.name
                            readonly property string toolLabel: tname === "web_search" ? "Web search"
                                : tname === "run_shell" ? "Shell"
                                : tname === "python_eval" ? "Python"
                                : tname === "http_get" ? "Fetch URL"
                                : tname === "screenshot" ? "Screenshot"
                                : tname === "read_file" ? "Read file"
                                : tname === "list_dir" ? "List directory"
                                : tname === "write_file" ? "Write file" : tname
                            readonly property string toolIcon: tname === "web_search" ? "\u{f070f}"
                                : tname === "run_shell" ? "\u{f018d}"
                                : tname === "python_eval" ? "\u{f0320}"
                                : tname === "http_get" ? "\u{f059f}"
                                : tname === "screenshot" ? "\u{f0100}"
                                : tname === "read_file" ? "\u{f0219}"
                                : tname === "list_dir" ? "\u{f024b}"
                                : tname === "write_file" ? "\u{f0fdf}" : "\u{f018d}"
                            readonly property string toolDetail: tname === "read_file" || tname === "write_file" || tname === "list_dir"
                                ? chat.argOf(del.args, "path")
                                : tname === "http_get" ? chat.argOf(del.args, "url") : ""
                            readonly property bool known: ["web_search", "run_shell", "python_eval", "http_get", "read_file", "list_dir", "write_file"].indexOf(tname) >= 0
                            width: childCol.width
                            radius: 13
                            color: Theme.inkP(0.045)
                            border.width: 1
                            border.color: del.status === "pending" ? Qt.rgba(Theme.panel.volFg.r, Theme.panel.volFg.g, Theme.panel.volFg.b, 0.5)
                                        : del.status === "error" || del.status === "denied" ? Qt.rgba(0.9, 0.4, 0.4, 0.4)
                                        : Theme.inkP(0.08)
                            implicitHeight: toolCol.implicitHeight + 22
                            Column {
                                id: toolCol
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 9
                                // header
                                Row {
                                    width: parent.width
                                    spacing: 8
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: toolCard.toolIcon
                                        font.family: Theme.iconFont; font.pixelSize: 15
                                        color: Theme.panel.netFg
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: toolCard.toolLabel
                                        font.family: Theme.font; font.pixelSize: 13; font.bold: true
                                        color: Theme.panel.text
                                    }
                                    // the search query, inline (from live args, or the stored result JSON)
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        property string q: chat.searchQuery(del.args) || (webCol.sd && webCol.sd.query ? webCol.sd.query : "")
                                        visible: del.name === "web_search" && q.length > 0
                                        width: Math.min(implicitWidth, toolCol.width - 230)
                                        text: "“" + q + "”"
                                        elide: Text.ElideRight
                                        font.family: Theme.font; font.pixelSize: 12
                                        color: Theme.inkP(0.5)
                                    }
                                    // path detail for file tools
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: toolCard.toolDetail.length > 0
                                        width: Math.min(implicitWidth, toolCol.width - 200)
                                        text: toolCard.toolDetail
                                        elide: Text.ElideMiddle
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11
                                        color: Theme.inkP(0.5)
                                    }
                                    Item { width: 1; height: 1 }
                                    // status chip
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: del.status.length > 0
                                        width: chipT.implicitWidth + 16; height: 20; radius: 10
                                        color: del.status === "done" ? Qt.rgba(Theme.panel.clockFg.r, Theme.panel.clockFg.g, Theme.panel.clockFg.b, 0.2)
                                             : del.status === "pending" ? Qt.rgba(Theme.panel.volFg.r, Theme.panel.volFg.g, Theme.panel.volFg.b, 0.2)
                                             : del.status === "running" ? Theme.inkP(0.1)
                                             : Qt.rgba(0.9, 0.4, 0.4, 0.2)
                                        Text {
                                            id: chipT
                                            anchors.centerIn: parent
                                            text: del.status === "pending" ? "needs approval"
                                                : del.status === "running" ? "running…"
                                                : del.status
                                            font.family: Theme.font; font.pixelSize: 10; font.bold: true
                                            color: del.status === "done" ? Theme.panel.clockFg
                                                 : del.status === "pending" ? Theme.panel.volFg
                                                 : del.status === "denied" || del.status === "error" ? Qt.rgba(0.95, 0.55, 0.55, 1)
                                                 : Theme.inkP(0.7)
                                        }
                                    }
                                }
                                // args (monospace) — only for unknown tools (recognized ones show args nicely)
                                Rectangle {
                                    width: parent.width
                                    visible: del.args.length > 2 && !toolCard.known
                                    radius: 8
                                    color: Qt.rgba(0, 0, 0, 0.28)
                                    implicitHeight: argsT.implicitHeight + 16
                                    Text {
                                        id: argsT
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        text: del.args
                                        wrapMode: Text.WrapAnywhere
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                                        color: Qt.rgba(0.85, 0.88, 0.9, 1)
                                    }
                                }
                                // confirm buttons (manual mode)
                                Row {
                                    visible: del.status === "pending" && del.needsConfirm
                                    spacing: 8
                                    Rectangle {
                                        width: 78; height: 30; radius: 9
                                        color: denyHover.hovered ? Theme.inkP(0.12) : Theme.inkP(0.06)
                                        border.width: 1; border.color: Theme.inkP(0.12)
                                        Text { anchors.centerIn: parent; text: "Deny"; font.family: Theme.font; font.pixelSize: 12; font.bold: true; color: Theme.panel.text }
                                        HoverHandler { id: denyHover }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: AiService.confirmTool(del.callId, false) }
                                    }
                                    Rectangle {
                                        width: 78; height: 30; radius: 9
                                        color: runHover.hovered ? Qt.lighter(Theme.panel.clockFg, 1.12) : Theme.panel.clockFg
                                        Text { anchors.centerIn: parent; text: "Run"; font.family: Theme.font; font.pixelSize: 12; font.bold: true; color: Qt.rgba(0.05, 0.05, 0.07, 1) }
                                        HoverHandler { id: runHover }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: AiService.confirmTool(del.callId, true) }
                                    }
                                }
                                // result (monospace, collapsible) — unknown tools only
                                CodeBlock {
                                    width: parent.width
                                    visible: del.result.length > 0 && !toolCard.known
                                    content: del.result
                                }

                                // ---- run_shell / python_eval: terminal-style card ----
                                Column {
                                    id: shellCol
                                    width: parent.width
                                    readonly property bool isPy: del.name === "python_eval"
                                    visible: (del.name === "run_shell" || isPy) && del.result.length > 0
                                    spacing: 7
                                    property var shd: chat.shellData(del.result)
                                    readonly property string out: shd ? (shd.stdout + (shd.stderr ? (shd.stdout ? "\n" : "") + shd.stderr : "")) : ""
                                    // command / code line
                                    Rectangle {
                                        width: parent.width; radius: 8
                                        color: Qt.rgba(0, 0, 0, 0.34)
                                        implicitHeight: cmdRow.implicitHeight + 16
                                        Row {
                                            id: cmdRow
                                            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                            anchors.margins: 8
                                            spacing: 7
                                            Text {
                                                text: shellCol.isPy ? "\u{f0320}" : "$"
                                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 13; font.bold: true
                                                color: shellCol.isPy ? Theme.panel.btFg : Theme.panel.clockFg
                                            }
                                            Text {
                                                width: parent.width - 24
                                                text: shellCol.shd ? (shellCol.isPy ? shellCol.shd.code : shellCol.shd.command)
                                                                   : chat.argOf(del.args, shellCol.isPy ? "code" : "command")
                                                wrapMode: Text.WrapAnywhere
                                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                                                color: Qt.rgba(0.92, 0.94, 0.95, 1)
                                            }
                                        }
                                    }
                                    // output (stdout + stderr)
                                    CodeBlock {
                                        width: parent.width
                                        visible: shellCol.out.length > 0
                                        content: shellCol.out
                                    }
                                    // exit code badge + "no output" hint
                                    Row {
                                        spacing: 8
                                        Rectangle {
                                            visible: !!shellCol.shd
                                            width: exT.implicitWidth + 18; height: 20; radius: 10
                                            readonly property bool okExit: shellCol.shd && shellCol.shd.exit === 0
                                            color: okExit ? Qt.rgba(Theme.panel.clockFg.r, Theme.panel.clockFg.g, Theme.panel.clockFg.b, 0.18)
                                                          : Qt.rgba(0.9, 0.4, 0.4, 0.18)
                                            Text {
                                                id: exT
                                                anchors.centerIn: parent
                                                text: "exit " + (shellCol.shd ? shellCol.shd.exit : "")
                                                font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10; font.bold: true
                                                color: parent.okExit ? Theme.panel.clockFg : Qt.rgba(0.95, 0.55, 0.55, 1)
                                            }
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: shellCol.shd && shellCol.out.length === 0
                                            text: "no output"
                                            font.family: Theme.font; font.pixelSize: 11
                                            color: Theme.inkP(0.35)
                                        }
                                    }
                                }

                                // ---- read_file / list_dir: content block ----
                                CodeBlock {
                                    width: parent.width
                                    visible: (del.name === "read_file" || del.name === "list_dir") && del.result.length > 0
                                    content: del.result
                                    collapsedH: 200
                                }

                                // ---- write_file: success confirmation ----
                                Rectangle {
                                    width: parent.width
                                    visible: del.name === "write_file" && del.result.length > 0
                                    radius: 8
                                    color: del.status === "error" ? Qt.rgba(0.9, 0.4, 0.4, 0.1) : Qt.rgba(Theme.panel.clockFg.r, Theme.panel.clockFg.g, Theme.panel.clockFg.b, 0.1)
                                    implicitHeight: 36
                                    Row {
                                        anchors.left: parent.left; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter
                                        spacing: 8
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: del.status === "error" ? "\u{f0156}" : "\u{f012c}"
                                            font.family: Theme.iconFont; font.pixelSize: 14
                                            color: del.status === "error" ? "#ff7a7a" : Theme.panel.clockFg
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: del.result
                                            font.family: Theme.font; font.pixelSize: 12
                                            color: Qt.rgba(0.9, 0.92, 0.94, 1)
                                        }
                                    }
                                }

                                // ---- http_get: fetched page card ----
                                Column {
                                    id: httpCol
                                    width: parent.width
                                    visible: del.name === "http_get" && del.result.length > 0
                                    spacing: 7
                                    property var hd: chat.httpData(del.result)
                                    Rectangle {
                                        width: parent.width; radius: 8
                                        color: Qt.rgba(Theme.panel.btFg.r, Theme.panel.btFg.g, Theme.panel.btFg.b, 0.10)
                                        border.width: 1; border.color: Qt.rgba(Theme.panel.btFg.r, Theme.panel.btFg.g, Theme.panel.btFg.b, 0.22)
                                        implicitHeight: hdrCol.implicitHeight + 16
                                        Column {
                                            id: hdrCol
                                            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                            anchors.margins: 8; spacing: 2
                                            Text {
                                                width: parent.width; elide: Text.ElideRight
                                                visible: text.length > 0
                                                text: httpCol.hd ? (httpCol.hd.title || "") : ""
                                                font.family: Theme.font; font.pixelSize: 13; font.bold: true; color: Theme.panel.text
                                            }
                                            Text {
                                                width: parent.width; elide: Text.ElideMiddle
                                                text: httpCol.hd ? httpCol.hd.url : chat.argOf(del.args, "url")
                                                font.family: Theme.font; font.pixelSize: 11; color: Theme.panel.btFg
                                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                    onClicked: if (httpCol.hd && httpCol.hd.url) Qt.openUrlExternally(httpCol.hd.url) }
                                            }
                                        }
                                    }
                                    CodeBlock {
                                        width: parent.width
                                        visible: !!httpCol.hd && httpCol.hd.text.length > 0
                                        content: httpCol.hd ? httpCol.hd.text : ""
                                        collapsedH: 180
                                    }
                                }

                                // ---- web_search: a 2-up carousel of source cards ----
                                Column {
                                    id: webCol
                                    width: parent.width
                                    spacing: 9
                                    visible: del.name === "web_search" && del.result.length > 0
                                    property var sd: chat.searchData(del.result)
                                    property var results: sd ? sd.results : []
                                    property int pages: Math.max(1, Math.ceil(results.length / 2))

                                    // raw fallback if the result didn't parse (truncated/old format)
                                    Text {
                                        visible: !webCol.sd
                                        width: parent.width
                                        text: del.result
                                        wrapMode: Text.WrapAnywhere
                                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                                        color: Qt.rgba(0.8, 0.83, 0.85, 1)
                                    }

                                    // carousel:  ‹  [card] [card]  ›
                                    Item {
                                        visible: webCol.sd
                                        width: parent.width
                                        height: 150
                                        Rectangle {
                                            id: leftNav
                                            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                            width: 28; height: 28; radius: 14
                                            opacity: del.webPage > 0 ? 1 : 0.28
                                            color: lnHover.hovered && del.webPage > 0 ? Theme.inkP(0.15) : Theme.inkP(0.06)
                                            border.width: 1; border.color: Theme.inkP(0.1)
                                            Text { anchors.centerIn: parent; text: "\u{f0141}"; font.family: Theme.iconFont; font.pixelSize: 16; color: Theme.panel.text }
                                            HoverHandler { id: lnHover }
                                            MouseArea { anchors.fill: parent; anchors.margins: -3; cursorShape: Qt.PointingHandCursor; enabled: del.webPage > 0
                                                onClicked: del.webPage = Math.max(0, del.webPage - 1) }
                                        }
                                        Rectangle {
                                            id: rightNav
                                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                            width: 28; height: 28; radius: 14
                                            opacity: del.webPage < webCol.pages - 1 ? 1 : 0.28
                                            color: rnHover.hovered && del.webPage < webCol.pages - 1 ? Theme.inkP(0.15) : Theme.inkP(0.06)
                                            border.width: 1; border.color: Theme.inkP(0.1)
                                            Text { anchors.centerIn: parent; text: "\u{f0142}"; font.family: Theme.iconFont; font.pixelSize: 16; color: Theme.panel.text }
                                            HoverHandler { id: rnHover }
                                            MouseArea { anchors.fill: parent; anchors.margins: -3; cursorShape: Qt.PointingHandCursor; enabled: del.webPage < webCol.pages - 1
                                                onClicked: del.webPage = Math.min(webCol.pages - 1, del.webPage + 1) }
                                        }
                                        Row {
                                            id: cardRow
                                            anchors.left: leftNav.right; anchors.right: rightNav.left
                                            anchors.leftMargin: 8; anchors.rightMargin: 8
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 8
                                            opacity: 1
                                            readonly property real cardW: (width - spacing) / 2
                                            // crossfade on page change
                                            Behavior on opacity { NumberAnimation { duration: 110 } }
                                            Repeater {
                                                model: 2
                                                WebResultCard {
                                                    required property int index
                                                    width: cardRow.cardW
                                                    height: 150
                                                    visible: (del.webPage * 2 + index) < webCol.results.length
                                                    result: (del.webPage * 2 + index) < webCol.results.length
                                                            ? webCol.results[del.webPage * 2 + index] : null
                                                }
                                            }
                                        }
                                    }

                                    // page dots
                                    Row {
                                        visible: webCol.sd && webCol.pages > 1
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        spacing: 5
                                        Repeater {
                                            model: webCol.pages
                                            Rectangle {
                                                required property int index
                                                width: index === del.webPage ? 16 : 6
                                                height: 6; radius: 3
                                                color: index === del.webPage ? Theme.panel.netFg : Theme.inkP(0.2)
                                                Behavior on width { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                                MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: del.webPage = index }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ---- ERROR card ----
                    Loader {
                        active: del.role === "error"
                        width: parent.width
                        sourceComponent: Rectangle {
                            width: childCol.width
                            radius: 12
                            color: Qt.rgba(0.9, 0.35, 0.35, 0.12)
                            border.width: 1; border.color: Qt.rgba(0.9, 0.35, 0.35, 0.35)
                            implicitHeight: errT.implicitHeight + 22
                            Text {
                                id: errT
                                anchors.fill: parent
                                anchors.margins: 11
                                text: del.content
                                wrapMode: Text.Wrap
                                font.family: Theme.font; font.pixelSize: 13
                                color: Qt.rgba(0.97, 0.7, 0.7, 1)
                            }
                        }
                    }
                }
            }
        }

        // ---------------- cost meter ----------------
        Item {
            id: costMeter
            width: parent.width - threadScroll.gutter
            readonly property bool show: AiService.tokensIn > 0 || AiService.tokensOut > 0
            height: show ? 16 : 0
            visible: show
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "\u{f0b9a}"
                    font.family: Theme.iconFont; font.pixelSize: 11
                    color: Theme.inkP(0.32)
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "↑ " + chat.fmtTokens(AiService.tokensIn) + "   ↓ " + chat.fmtTokens(AiService.tokensOut) + " tokens"
                    font.family: Theme.font; font.pixelSize: 11
                    color: Theme.inkP(0.40)
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: chat.estCost > 0
                    text: "≈ $" + chat.estCost.toFixed(chat.estCost < 0.01 ? 4 : 2)
                    font.family: Theme.font; font.pixelSize: 11; font.bold: true
                    color: Qt.rgba(Theme.panel.clockFg.r, Theme.panel.clockFg.g, Theme.panel.clockFg.b, 0.85)
                }
            }
        }

        // ---------------- input ----------------
        Rectangle {
            id: inputBox
            width: parent.width - threadScroll.gutter
            radius: 16
            color: Theme.inkP(0.06)
            border.width: 1
            border.color: input.activeFocus ? Theme.panel.accent : Theme.inkP(0.10)
            Behavior on border.color { ColorAnimation { duration: 130 } }
            readonly property int chipsH: pendingAtts.count > 0 ? 64 : 0
            readonly property int textH: Math.min(Math.max(input.implicitHeight, 30), 120)
            implicitHeight: chipsH + textH + 44 + 14

            // attachment chips tray
            Flickable {
                id: chipsTray
                visible: pendingAtts.count > 0
                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                anchors.leftMargin: 12; anchors.rightMargin: 12; anchors.topMargin: 8
                height: inputBox.chipsH > 0 ? inputBox.chipsH - 6 : 0
                contentWidth: chipRow.width; clip: true
                flickableDirection: Flickable.HorizontalFlick
                Row {
                    id: chipRow
                    height: parent.height; spacing: 8
                    Repeater {
                        model: pendingAtts
                        Rectangle {
                            required property int index
                            required property string kind
                            required property string path
                            required property string name
                            height: chipRow.height; width: kind === "image" ? height : Math.min(nameT.implicitWidth + 54, 190)
                            radius: 10
                            color: Theme.inkP(0.07)
                            border.width: 1; border.color: Theme.inkP(0.12)
                            clip: true
                            // image thumbnail
                            Image {
                                visible: kind === "image"
                                anchors.fill: parent; anchors.margins: 1
                                source: kind === "image" ? "file://" + path : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true; cache: false
                                sourceSize.height: 120
                            }
                            // file chip
                            Row {
                                visible: kind !== "image"
                                anchors.left: parent.left; anchors.leftMargin: 9
                                anchors.verticalCenter: parent.verticalCenter; spacing: 7
                                Text { anchors.verticalCenter: parent.verticalCenter; text: "\u{f0219}"; font.family: Theme.iconFont; font.pixelSize: 16; color: Theme.panel.taskFg }
                                Text {
                                    id: nameT
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: name; elide: Text.ElideMiddle
                                    width: Math.min(implicitWidth, 120)
                                    font.family: Theme.font; font.pixelSize: 12; color: Theme.panel.text
                                }
                            }
                            // remove ×
                            Rectangle {
                                anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 3
                                width: 18; height: 18; radius: 9
                                color: Qt.rgba(0, 0, 0, 0.6)
                                Text { anchors.centerIn: parent; text: "\u{f0156}"; font.family: Theme.iconFont; font.pixelSize: 11; color: Theme.panel.text }
                                MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: chat.removeAttachment(index) }
                            }
                        }
                    }
                }
            }

            Flickable {
                id: inputFlick
                anchors.left: parent.left; anchors.right: sendBtn.left
                anchors.top: chipsTray.visible ? chipsTray.bottom : parent.top
                anchors.bottom: btnBar.top
                anchors.leftMargin: 14; anchors.rightMargin: 8
                anchors.topMargin: chipsTray.visible ? 2 : 8; anchors.bottomMargin: 2
                contentHeight: input.implicitHeight
                clip: true
                TextArea {
                    id: input
                    width: inputFlick.width
                    placeholderText: "Message…   (Enter to send · Shift+Enter for newline)"
                    placeholderTextColor: Theme.inkP(0.32)
                    color: Theme.panel.text
                    font.family: Theme.font; font.pixelSize: 14
                    wrapMode: TextArea.Wrap
                    selectByMouse: true
                    background: null
                    Keys.onPressed: function (event) {
                        if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                && !(event.modifiers & Qt.ShiftModifier)) {
                            chat.doSend()
                            event.accepted = true
                        }
                    }
                }
            }

            // bottom button bar: attach + screenshot (left)
            Row {
                id: btnBar
                anchors.left: parent.left; anchors.bottom: parent.bottom
                anchors.leftMargin: 10; anchors.bottomMargin: 7
                spacing: 6
                InputTool { glyph: "\u{f0c6}"; tip: "Attach a file or image"; onTrigger: chat.filePickOpen = true }
                InputTool { glyph: "\u{f0100}"; tip: "Screenshot a region"; onTrigger: chat.takeScreenshot() }
                InputTool {
                    glyph: "\u{f070f}"
                    toggle: true
                    on: Settings.aiWebSearch
                    accent: Theme.panel.wifiFg
                    tip: Settings.aiWebSearch ? "Web search: on" : "Web search: off"
                    onTrigger: { Settings.aiWebSearch = !Settings.aiWebSearch; Settings.save() }
                }
            }

            // send / stop button
            Rectangle {
                id: sendBtn
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 8
                width: 38; height: 38; radius: 19
                readonly property bool canSend: input.text.trim().length > 0 || pendingAtts.count > 0
                color: AiService.streaming ? Qt.rgba(0.9, 0.4, 0.4, 0.9)
                     : canSend ? Theme.panel.accent : Theme.inkP(0.10)
                Behavior on color { ColorAnimation { duration: 130 } }
                Text {
                    anchors.centerIn: parent
                    text: AiService.streaming ? "\u{f04db}" : "\u{f048a}"
                    font.family: Theme.iconFont; font.pixelSize: 18
                    color: AiService.streaming || sendBtn.canSend ? Qt.rgba(0.05, 0.05, 0.07, 1) : Theme.inkP(0.4)
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: AiService.streaming ? AiService.stop() : chat.doSend()
                }
            }
        }
    }

    // =======================================================================
    //  History pane (slides over the thread)
    // =======================================================================
    Rectangle {
        anchors.fill: parent
        z: 500
        visible: chat.historyOpen
        color: Qt.rgba(0.10, 0.10, 0.13, 0.98)
        radius: 18
        MouseArea { anchors.fill: parent }   // swallow

        Column {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 12
            Item {
                width: parent.width; height: 30
                Row {
                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    IconBtn { glyph: "\u{f0141}"; tip: "Back"; onTrigger: chat.historyOpen = false }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Conversations"
                        font.family: Theme.font; font.pixelSize: 15; font.bold: true
                        color: Theme.panel.text
                    }
                }
                Rectangle {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    width: 92; height: 30; radius: 9
                    color: newHover.hovered ? Theme.inkP(0.12) : Theme.inkP(0.06)
                    border.width: 1; border.color: Theme.inkP(0.12)
                    Row {
                        anchors.centerIn: parent; spacing: 6
                        Text { text: "\u{f0415}"; font.family: Theme.iconFont; font.pixelSize: 13; color: Theme.panel.text }
                        Text { text: "New"; font.family: Theme.font; font.pixelSize: 12; font.bold: true; color: Theme.panel.text }
                    }
                    HoverHandler { id: newHover }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: { AiService.newChat(); chat.historyOpen = false } }
                }
            }

            Text {
                visible: (AiService.conversations || []).length === 0
                text: "No conversations yet."
                font.family: Theme.font; font.pixelSize: 13
                color: Theme.inkP(0.4)
            }

            ListView {
                width: parent.width
                height: parent.height - 42
                clip: true
                spacing: 6
                model: AiService.conversations
                ScrollBar.vertical: SlimScrollBar { id: histScroll }
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width - histScroll.gutter
                    height: 46; radius: 11
                    color: modelData.id === AiService.currentId ? Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.18)
                         : rowH.hovered ? Theme.inkP(0.06) : "transparent"
                    HoverHandler { id: rowH }
                    MouseArea {
                        anchors.fill: parent
                        anchors.rightMargin: 36
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { AiService.open(modelData.id); chat.historyOpen = false }
                    }
                    Column {
                        anchors.left: parent.left; anchors.leftMargin: 12
                        anchors.right: parent.right; anchors.rightMargin: 40
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Text {
                            width: parent.width
                            text: modelData.title || "New chat"
                            elide: Text.ElideRight
                            font.family: Theme.font; font.pixelSize: 13; font.bold: true
                            color: Theme.panel.text
                        }
                        Text {
                            width: parent.width
                            text: (modelData.model || "") + (modelData.provider ? "  ·  " + modelData.provider : "")
                            elide: Text.ElideRight
                            font.family: Theme.font; font.pixelSize: 10
                            color: Theme.inkP(0.4)
                        }
                    }
                    Text {
                        anchors.right: parent.right; anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        visible: rowH.hovered
                        text: "\u{f0a7a}"
                        font.family: Theme.iconFont; font.pixelSize: 15
                        color: Qt.rgba(1, 0.5, 0.5, 0.85)
                        MouseArea {
                            anchors.fill: parent; anchors.margins: -8
                            cursorShape: Qt.PointingHandCursor
                            onClicked: AiService.del(modelData.id)
                        }
                    }
                }
            }
        }
    }

    // =======================================================================
    //  Provider / model selector — a full-area overlay (fills the chat area, so
    //  its list is reliably clickable; a floating popup below the 36px toolbar is
    //  not, because Qt won't deliver clicks to a child outside its parent's bounds)
    // =======================================================================
    Rectangle {
        anchors.fill: parent
        z: 600
        visible: chat.picker === "prov" || chat.picker === "model"
        color: Qt.rgba(0.10, 0.10, 0.13, 0.98)
        radius: 18
        MouseArea { anchors.fill: parent }   // swallow

        Column {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 12
            Item {
                width: parent.width; height: 30
                Row {
                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    IconBtn { glyph: "\u{f0141}"; tip: "Back"; onTrigger: chat.picker = "" }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: chat.picker === "prov" ? "Select provider" : "Select model"
                        font.family: Theme.font; font.pixelSize: 15; font.bold: true
                        color: Theme.panel.text
                    }
                }
                // refresh the model list (re-fetch from the provider)
                IconBtn {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    visible: chat.picker === "model" && chat.providerName.length > 0
                    glyph: "\u{f0450}"; tip: "Refresh models"
                    onTrigger: AiService.fetchModels(chat.providerName)
                }
            }
            Text {
                visible: chat.picker === "model" && AiService.modelsLoading
                text: "Loading models…"
                font.family: Theme.font; font.pixelSize: 12
                color: Theme.inkP(0.45)
            }
            Text {
                visible: chat.picker !== "" &&
                         (chat.picker === "prov" ? chat.providerNames.length === 0
                                                 : (chat.modelOptions.length === 0 && !AiService.modelsLoading))
                width: parent.width; wrapMode: Text.Wrap
                text: chat.picker === "prov" ? "No providers yet — add one in Settings → AI."
                                             : "No models found. Open Settings → AI and Test the provider to load its models, or type one as the default."
                font.family: Theme.font; font.pixelSize: 12
                color: Theme.inkP(0.4)
            }
            ListView {
                width: parent.width
                height: parent.height - 42
                clip: true
                spacing: 4
                model: chat.picker === "prov" ? chat.providerNames : chat.modelOptions
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: SlimScrollBar { id: selScroll }
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width - selScroll.gutter
                    height: 40; radius: 10
                    readonly property bool sel: modelData === (chat.picker === "prov" ? chat.providerName : chat.modelId)
                    color: sel ? Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.20)
                         : selHover.hovered ? Theme.inkP(0.07) : "transparent"
                    Text {
                        anchors.left: parent.left; anchors.leftMargin: 12
                        anchors.right: selTick.left; anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData; elide: Text.ElideRight
                        font.family: Theme.font; font.pixelSize: 13; font.bold: parent.sel
                        color: Theme.panel.text
                    }
                    Text {
                        id: selTick
                        anchors.right: parent.right; anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        visible: parent.sel
                        text: "\u{f012c}"
                        font.family: Theme.iconFont; font.pixelSize: 14; color: Theme.panel.accent
                    }
                    HoverHandler { id: selHover }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: chat.picker === "prov" ? chat.setProvider(modelData) : chat.setModel(modelData) }
                }
            }
        }
    }

    // =======================================================================
    //  Persona picker
    // =======================================================================
    Rectangle {
        anchors.fill: parent
        z: 620
        visible: chat.picker === "persona"
        color: Qt.rgba(0.10, 0.10, 0.13, 0.98)
        radius: 18
        MouseArea { anchors.fill: parent }   // swallow

        Column {
            anchors.fill: parent; anchors.margins: 14; spacing: 12
            Item {
                width: parent.width; height: 30
                Row {
                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                    IconBtn { glyph: "\u{f0141}"; tip: "Back"; onTrigger: chat.picker = "" }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Persona"
                        font.family: Theme.font; font.pixelSize: 15; font.bold: true; color: Theme.panel.text
                    }
                }
            }
            Text {
                width: parent.width; wrapMode: Text.Wrap
                visible: AiService.currentId !== 0
                text: "This conversation already started with the \"" + chat.curPersona.label
                      + "\" persona. Start a new chat to choose a different one."
                font.family: Theme.font; font.pixelSize: 11; color: Theme.inkP(0.4)
            }
            ListView {
                width: parent.width
                height: parent.height - 42 - (AiService.currentId !== 0 ? 30 : 0)
                clip: true; spacing: 6
                model: chat.personas
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: SlimScrollBar { id: persScroll }
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    width: ListView.view.width - persScroll.gutter
                    height: 58; radius: 11
                    readonly property bool sel: index === chat.personaIdx
                    readonly property bool locked: AiService.currentId !== 0
                    opacity: locked && !sel ? 0.4 : 1
                    color: sel ? Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.18)
                         : persHover.hovered ? Theme.inkP(0.07) : Theme.inkP(0.03)
                    border.width: sel ? 1 : 0; border.color: Theme.panel.accent
                    Row {
                        anchors.left: parent.left; anchors.leftMargin: 14
                        anchors.right: parent.right; anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter; spacing: 12
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.glyph
                            font.family: Theme.iconFont; font.pixelSize: 22
                            color: parent.parent.sel ? Theme.panel.accent : Theme.inkP(0.7)
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter; spacing: 2
                            width: parent.width - 70
                            Text {
                                text: modelData.label
                                font.family: Theme.font; font.pixelSize: 14; font.bold: true; color: Theme.panel.text
                            }
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: modelData.prompt.length ? modelData.prompt : "The standard assistant."
                                font.family: Theme.font; font.pixelSize: 11; color: Theme.inkP(0.45)
                            }
                        }
                    }
                    Text {
                        anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                        visible: parent.sel
                        text: "\u{f012c}"; font.family: Theme.iconFont; font.pixelSize: 14; color: Theme.panel.accent
                    }
                    HoverHandler { id: persHover }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: { if (AiService.currentId === 0) chat.personaIdx = index; chat.picker = "" }
                    }
                }
            }
        }
    }

    // =======================================================================
    //  Unlock overlay — shown when an encrypted key store exists but is locked
    // =======================================================================
    Rectangle {
        id: unlockOverlay
        property bool reveal: false
        property bool resetArmed: false
        anchors.fill: parent
        z: 800
        visible: AiService.secretsLocked()
        color: Qt.rgba(0.10, 0.10, 0.13, 0.99)
        radius: 18
        MouseArea { anchors.fill: parent }   // swallow
        onVisibleChanged: if (visible) { unlockField.forceActiveFocus(); unlockOverlay.resetArmed = false }

        Column {
            anchors.centerIn: parent
            width: parent.width - 80
            spacing: 14
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "\u{f033e}"
                font.family: Theme.iconFont; font.pixelSize: 40
                color: Qt.rgba(Theme.panel.volFg.r, Theme.panel.volFg.g, Theme.panel.volFg.b, 0.85)
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "AI keys are locked"
                font.family: Theme.font; font.pixelSize: 16; font.bold: true
                color: Theme.panel.text
            }
            Text {
                width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                text: "Enter your passphrase to unlock your API keys for this session."
                font.family: Theme.font; font.pixelSize: 13
                color: Theme.inkP(0.5)
            }
            Rectangle {
                width: parent.width; height: 42; radius: 12
                color: Theme.inkP(0.06)
                border.width: 1
                border.color: unlockField.activeFocus ? Theme.panel.accent : Theme.inkP(0.12)
                TextField {
                    id: unlockField
                    anchors.left: parent.left; anchors.right: eyeBtn.left
                    anchors.top: parent.top; anchors.bottom: parent.bottom
                    anchors.leftMargin: 14; anchors.rightMargin: 6
                    verticalAlignment: TextInput.AlignVCenter
                    echoMode: unlockOverlay.reveal ? TextInput.Normal : TextInput.Password
                    placeholderText: "Passphrase"
                    placeholderTextColor: Theme.inkP(0.32)
                    color: Theme.panel.text
                    font.family: Theme.font; font.pixelSize: 14
                    background: null
                    onAccepted: chat.doUnlock()
                }
                Text {
                    id: eyeBtn
                    anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                    text: unlockOverlay.reveal ? "\u{f0209}" : "\u{f0208}"
                    font.family: Theme.iconFont; font.pixelSize: 17
                    color: Theme.inkP(0.55)
                    MouseArea { anchors.fill: parent; anchors.margins: -8; cursorShape: Qt.PointingHandCursor
                        onClicked: unlockOverlay.reveal = !unlockOverlay.reveal }
                }
            }
            Text {
                visible: AiService.secretsError.length > 0
                width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                text: AiService.secretsError
                font.family: Theme.font; font.pixelSize: 12
                color: "#ff8a8a"
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 150; height: 40; radius: 12
                color: unlockField.text.length > 0 ? (unlHover.hovered ? Qt.lighter(Theme.panel.accent, 1.1) : Theme.panel.accent)
                                                   : Theme.inkP(0.1)
                Text {
                    anchors.centerIn: parent
                    text: "Unlock"
                    font.family: Theme.font; font.pixelSize: 14; font.bold: true
                    color: unlockField.text.length > 0 ? Qt.rgba(0.05, 0.05, 0.07, 1) : Theme.inkP(0.4)
                }
                HoverHandler { id: unlHover }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: chat.doUnlock() }
            }
            // forgot passphrase → reset (delete the store, re-enter keys). Two-click confirm.
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                text: unlockOverlay.resetArmed
                    ? "This deletes the encrypted store — you'll re-enter your keys. Tap again to confirm."
                    : "Forgot your passphrase?  Reset & start over"
                font.family: Theme.font; font.pixelSize: 12
                color: unlockOverlay.resetArmed ? "#ff8a8a" : Theme.inkP(0.45)
                MouseArea {
                    anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (unlockOverlay.resetArmed) { AiService.resetStore(); unlockOverlay.resetArmed = false; unlockField.text = "" }
                        else unlockOverlay.resetArmed = true
                    }
                }
            }
        }
        // clear the field once unlocked
        Connections {
            target: AiService
            function onSecretsUnlockedChanged() { if (AiService.secretsUnlocked) unlockField.text = "" }
        }
    }

    function doUnlock() {
        if (unlockField.text.length > 0) AiService.unlockSecrets(unlockField.text)
    }

    // =======================================================================
    //  File picker (attach an image or text file to the message)
    // =======================================================================
    Rectangle {
        anchors.fill: parent
        z: 700
        visible: chat.filePickOpen
        color: Qt.rgba(0.10, 0.10, 0.13, 0.985)
        radius: 18
        MouseArea { anchors.fill: parent }   // swallow

        Column {
            anchors.fill: parent; anchors.margins: 14; spacing: 10

            // header
            Item {
                width: parent.width; height: 30
                Row {
                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                    IconBtn { glyph: "\u{f0141}"; tip: "Back"; onTrigger: chat.filePickOpen = false }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Attach a file"
                        font.family: Theme.font; font.pixelSize: 15; font.bold: true; color: Theme.panel.text
                    }
                }
                // quick toggle: show/hide hidden files (mirrors Settings → AI)
                Rectangle {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    width: hidRow.implicitWidth + 20; height: 28; radius: 9
                    readonly property bool on: Settings.aiShowHidden
                    color: on ? Qt.rgba(Theme.panel.accent.r, Theme.panel.accent.g, Theme.panel.accent.b, 0.18) : Theme.inkP(0.06)
                    border.width: 1; border.color: on ? Theme.panel.accent : Theme.inkP(0.1)
                    Row {
                        id: hidRow
                        anchors.centerIn: parent; spacing: 6
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: parent.parent.on ? "\u{f0209}" : "\u{f0208}"
                            font.family: Theme.iconFont; font.pixelSize: 14
                            color: parent.parent.on ? Theme.panel.accent : Theme.inkP(0.6)
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Hidden"
                            font.family: Theme.font; font.pixelSize: 12; font.bold: parent.parent.on
                            color: parent.parent.on ? Theme.panel.text : Theme.inkP(0.65)
                        }
                    }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: { Settings.aiShowHidden = !Settings.aiShowHidden; Settings.save() }
                    }
                }
            }

            // path bar with up button
            Rectangle {
                width: parent.width; height: 36; radius: 10
                color: Theme.inkP(0.05); border.width: 1; border.color: Theme.inkP(0.08)
                Row {
                    anchors.fill: parent; anchors.leftMargin: 5; anchors.rightMargin: 10; spacing: 7
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 28; height: 28; radius: 8
                        color: fpUpHover.hovered ? Theme.inkP(0.12) : Theme.inkP(0.06)
                        Text { anchors.centerIn: parent; text: "\u{f005d}"; font.family: Theme.iconFont; font.pixelSize: 15; color: Theme.panel.text }
                        HoverHandler { id: fpUpHover }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: chat.pickParent() }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 42; elide: Text.ElideMiddle
                        text: chat.pickPath
                        font.family: Theme.font; font.pixelSize: 11; color: Theme.inkP(0.65)
                    }
                }
            }

            // entries: folders first, then image/text files
            ListView {
                id: fpList
                width: parent.width
                height: parent.height - 30 - 36 - 20
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: FolderListModel {
                    id: fpModel
                    folder: "file://" + chat.pickPath
                    showDirs: true
                    showDirsFirst: true
                    showDotAndDotDot: false
                    showHidden: Settings.aiShowHidden
                    // When hidden files are shown, broaden to all files so extensionless
                    // dotfiles (.bashrc, .gitconfig, .env…) are attachable, not just hidden
                    // files that happen to match the curated extensions.
                    nameFilters: Settings.aiShowHidden
                        ? ["*"]
                        : ["*.png", "*.jpg", "*.jpeg", "*.webp", "*.gif", "*.bmp",
                           "*.txt", "*.md", "*.log", "*.json", "*.csv", "*.xml",
                           "*.py", "*.qml", "*.sh", "*.js", "*.ts", "*.conf", "*.toml", "*.yaml", "*.yml"]
                    sortField: FolderListModel.Name
                }
                delegate: Rectangle {
                    id: fpRow
                    required property string filePath
                    required property string fileName
                    required property bool fileIsDir
                    width: fpList.width; height: 40; radius: 9
                    color: fpRowHover.hovered ? Theme.inkP(0.07) : "transparent"
                    Row {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 11
                        // thumbnail for images, glyph otherwise
                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 26; height: 26
                            Image {
                                visible: !fpRow.fileIsDir && chat.isImageName(fpRow.fileName)
                                anchors.fill: parent
                                source: (!fpRow.fileIsDir && chat.isImageName(fpRow.fileName)) ? "file://" + fpRow.filePath : ""
                                fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false
                                sourceSize.height: 52
                            }
                            Text {
                                visible: fpRow.fileIsDir || !chat.isImageName(fpRow.fileName)
                                anchors.centerIn: parent
                                text: fpRow.fileIsDir ? "\u{f024b}" : "\u{f0219}"
                                font.family: Theme.iconFont; font.pixelSize: 18
                                color: fpRow.fileIsDir ? Theme.panel.accent : Theme.panel.taskFg
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: fpList.width - 70; elide: Text.ElideMiddle
                            text: fpRow.fileName
                            font.family: Theme.font; font.pixelSize: 13; color: Theme.panel.text
                        }
                    }
                    Text {
                        visible: fpRow.fileIsDir
                        anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                        text: "\u{f0142}"; font.family: Theme.iconFont; font.pixelSize: 14; color: Theme.inkP(0.3)
                    }
                    HoverHandler { id: fpRowHover }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (fpRow.fileIsDir) { chat.pickPath = fpRow.filePath; return }
                            chat.addAttachment(chat.isImageName(fpRow.fileName) ? "image" : "text",
                                               fpRow.filePath, fpRow.fileName)
                            chat.filePickOpen = false
                        }
                    }
                }
                ScrollBar.vertical: ScrollBar {}
            }
        }
    }

    // =======================================================================
    //  Inline components
    // =======================================================================
    // collapsible monospace block (shell output / file content / dir listing)
    component CodeBlock: Rectangle {
        id: cb
        property string content: ""
        property int collapsedH: 168
        property bool expanded: false
        readonly property bool overflow: cbText.implicitHeight + 16 > collapsedH
        width: parent ? parent.width : 0
        radius: 8
        color: Qt.rgba(0, 0, 0, 0.34)
        implicitHeight: Math.min(cbText.implicitHeight + 16, expanded ? 1000000 : collapsedH)
        clip: true
        Behavior on implicitHeight { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
        Text {
            id: cbText
            width: parent.width - 16; x: 8; y: 8
            text: cb.content
            wrapMode: Text.WrapAnywhere
            font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
            color: Qt.rgba(0.82, 0.85, 0.87, 1)
        }
        Rectangle {
            visible: !cb.expanded && cb.overflow
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: 26
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 1; color: Qt.rgba(0.05, 0.05, 0.06, 0.96) }
            }
            Text { anchors.centerIn: parent; text: "show more"; font.family: Theme.font; font.pixelSize: 10; color: Theme.inkP(0.5) }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: cb.overflow ? Qt.PointingHandCursor : Qt.ArrowCursor
            enabled: cb.overflow
            onClicked: cb.expanded = !cb.expanded
        }
    }

    // a web-search source card: favicon · domain · title · snippet, opens the URL on click
    component WebResultCard: Rectangle {
        id: wrc
        property var result: null
        readonly property string url: result ? (result.url || "") : ""
        readonly property string title: result ? (result.title || "") : ""
        readonly property string snippet: result ? (result.content || "") : ""
        readonly property string domain: chat.domainOf(url)
        radius: 11
        color: wrcHover.hovered ? Theme.inkP(0.08) : Theme.inkP(0.04)
        border.width: 1
        border.color: wrcHover.hovered ? Qt.rgba(Theme.panel.netFg.r, Theme.panel.netFg.g, Theme.panel.netFg.b, 0.35) : Theme.inkP(0.08)
        Behavior on color { ColorAnimation { duration: 120 } }
        Column {
            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
            anchors.margins: 11
            spacing: 7
            Row {
                width: parent.width
                spacing: 8
                Rectangle {
                    width: 22; height: 22; radius: 6
                    color: Theme.inkP(0.08)
                    anchors.verticalCenter: parent.verticalCenter
                    clip: true
                    Image {
                        id: fav
                        anchors.fill: parent; anchors.margins: 2
                        source: wrc.domain.length ? ("https://icons.duckduckgo.com/ip3/" + wrc.domain + ".ico") : ""
                        sourceSize.width: 36; sourceSize.height: 36
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true; cache: true
                        visible: status === Image.Ready
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: fav.status !== Image.Ready
                        text: "\u{f059f}"
                        font.family: Theme.iconFont; font.pixelSize: 13
                        color: Theme.panel.netFg
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 30
                    text: wrc.domain
                    elide: Text.ElideRight
                    font.family: Theme.font; font.pixelSize: 11
                    color: Theme.inkP(0.45)
                }
            }
            Text {
                width: parent.width
                text: wrc.title || wrc.domain
                wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                lineHeight: 1.1; lineHeightMode: Text.ProportionalHeight
                font.family: Theme.font; font.pixelSize: 13; font.bold: true
                color: Theme.panel.text
            }
            Text {
                width: parent.width
                visible: wrc.snippet.length > 0
                text: wrc.snippet
                wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight
                lineHeight: 1.15; lineHeightMode: Text.ProportionalHeight
                font.family: Theme.font; font.pixelSize: 11
                color: Theme.inkP(0.5)
            }
        }
        HoverHandler { id: wrcHover }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
            onClicked: if (wrc.url.length) Qt.openUrlExternally(wrc.url) }
    }

    component IconBtn: Rectangle {
        property string glyph: ""
        property string tip: ""
        signal trigger()
        width: 32; height: 32; radius: 9
        color: ibHover.hovered ? Theme.inkP(0.12) : Theme.inkP(0.06)
        border.width: 1; border.color: Theme.inkP(0.08)
        Text {
            anchors.centerIn: parent
            text: parent.glyph
            font.family: Theme.iconFont; font.pixelSize: 16
            color: Theme.inkP(0.85)
        }
        HoverHandler { id: ibHover }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.trigger() }
    }

    // round icon button used in the input's bottom bar (attach / screenshot)
    component InputTool: Rectangle {
        id: it
        property string glyph: ""
        property string tip: ""
        property bool toggle: false      // toggle-style button (shows on/off state)
        property bool on: true
        property color accent: Theme.panel.accent
        signal trigger()
        width: 30; height: 30; radius: 15
        color: it.toggle && it.on ? Qt.rgba(it.accent.r, it.accent.g, it.accent.b, 0.20)
             : itHover.hovered ? Theme.inkP(0.13) : Theme.inkP(0.05)
        border.width: it.toggle && it.on ? 1 : 0
        border.color: it.accent
        Behavior on color { ColorAnimation { duration: 120 } }
        Text {
            anchors.centerIn: parent
            text: it.glyph
            font.family: Theme.iconFont; font.pixelSize: 16
            color: it.toggle ? (it.on ? it.accent : Theme.inkP(0.4))
                 : itHover.hovered ? Theme.panel.text : Theme.inkP(0.6)
        }
        // tiny "off" strike for the toggle's disabled state
        Rectangle {
            visible: it.toggle && !it.on
            anchors.centerIn: parent
            width: 22; height: 2; radius: 1; rotation: 45
            color: Theme.inkP(0.5)
        }
        HoverHandler { id: itHover }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: it.trigger() }
    }

    component MiniToggle: Rectangle {
        id: mt
        property string glyph: ""
        property string label: ""
        property bool on: false
        property color accent: Theme.panel.accent
        signal toggle()
        height: 30; radius: 15
        width: mtRow.implicitWidth + 18
        color: mt.on ? Qt.rgba(mt.accent.r, mt.accent.g, mt.accent.b, 0.18) : Theme.inkP(0.06)
        border.width: 1
        border.color: mt.on ? mt.accent : Theme.inkP(0.10)
        Behavior on color { ColorAnimation { duration: 140 } }
        Row {
            id: mtRow
            anchors.centerIn: parent
            spacing: 5
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: mt.glyph
                font.family: Theme.iconFont; font.pixelSize: 14
                color: mt.on ? mt.accent : Theme.inkP(0.5)
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: mt.label
                font.family: Theme.font; font.pixelSize: 12; font.bold: true
                color: mt.on ? mt.accent : Theme.inkP(0.6)
            }
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: mt.toggle() }
    }

    component SelChip: Rectangle {
        id: sc
        property string current: ""
        property string placeholder: ""
        signal trigger()
        height: 32; radius: 9
        color: scHover.hovered ? Theme.inkP(0.11) : Theme.inkP(0.06)
        border.width: 1; border.color: Theme.inkP(0.10)
        Row {
            anchors.fill: parent
            anchors.leftMargin: 11; anchors.rightMargin: 9
            Text {
                width: parent.width - 16
                anchors.verticalCenter: parent.verticalCenter
                text: sc.current && sc.current.length ? sc.current : sc.placeholder
                elide: Text.ElideRight
                font.family: Theme.font; font.pixelSize: 12
                font.bold: sc.current.length > 0
                color: sc.current.length ? Theme.panel.text : Theme.inkP(0.45)
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "\u{f0140}"
                font.family: Theme.iconFont; font.pixelSize: 13
                color: Theme.inkP(0.5)
            }
        }
        HoverHandler { id: scHover }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sc.trigger() }
    }
}
