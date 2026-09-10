pragma Singleton
//
// AiService — owns the AI backend process and all chat state.
//
// Spawns `python3 ai/agent.py` as a long-lived child and talks to it over
// line-delimited JSON (see ai/agent.py). Exposes:
//   • chat        — a ListModel of the open conversation's messages (live-streamed)
//   • conversations — list of stored conversations (for the history pane)
//   • modelList   — models available for the selected provider
//   • streaming / ready / currentId — UI state
// and the verbs send / stop / newChat / open / del / fetchModels / refresh.
//
// A singleton so the backend connection + a running stream survive the sidebar
// being closed and tab switches.
//
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: svc

    property bool ready: false
    property bool streaming: false
    property int  currentId: 0
    property var  conversations: []

    // cost meter — cumulative tokens for the open conversation
    property int  tokensIn: 0
    property int  tokensOut: 0

    // memory (memstate)
    property var  memories: []
    property string memTestState: ""   // "" | "testing" | result string
    property var  memTestResult: ({})
    property var  modelList: []
    property string modelsForProvider: ""   // which provider modelList belongs to
    property bool  modelsLoading: false

    // provider connection test (Settings → AI)
    property string testName: ""             // which provider was last tested
    property string testState: ""            // "" | "testing" | "ok" | "fail"
    property var    testModels: []
    property string testError: ""

    // encrypted secret store (API keys)
    property bool   secretsExists: false     // a secrets.gpg exists
    property bool   secretsUnlocked: false   // decrypted in memory this session
    property var    secretKeyed: []          // provider names that have a stored key
    property var    searchKeyed: []          // web-search provider ids that have a stored key
    property bool   secretTavily: false      // legacy: a Tavily key is stored
    property string secretsError: ""
    signal secretsMigrated(var names)
    signal secretRevealed(string scope, string name, string value)   // reply to getSecret()
    function secretsLocked() { return secretsExists && !secretsUnlocked }
    function isKeyed(name) { return (secretKeyed || []).indexOf(name) >= 0 }
    function isSearchKeyed(id) { return (searchKeyed || []).indexOf(id) >= 0 }

    // the open conversation's messages
    property alias chat: msgModel
    ListModel { id: msgModel }

    // queued commands sent before the backend says "ready"
    property var _q: []
    property int _curAssist: -1

    Process {
        id: proc
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/bar/ai/agent.py"]
        running: false
        stdinEnabled: true
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function (line) { svc._onLine(line) }
        }
        stderr: SplitParser {
            splitMarker: "\n"
            onRead: function (line) { console.log("[ai.py]", line) }
        }
        onRunningChanged: if (!running) { svc.ready = false; svc.streaming = false }
    }

    function ensureStarted() {
        if (!proc.running) {
            ready = false
            proc.running = true
        }
    }

    function _send(obj) {
        if (ready) proc.write(JSON.stringify(obj) + "\n")
        else { var q = _q.slice(); q.push(obj); _q = q }
    }

    function _flush() {
        var q = _q.slice(); _q = []
        for (var i = 0; i < q.length; i++) proc.write(JSON.stringify(q[i]) + "\n")
    }

    // ---- message-model helpers -------------------------------------------
    function _findByMid(mid) {
        for (var i = msgModel.count - 1; i >= 0; i--)
            if (msgModel.get(i).mid === mid) return i
        return -1
    }
    function _findByCall(callId) {
        for (var i = msgModel.count - 1; i >= 0; i--)
            if (msgModel.get(i).callId === callId) return i
        return -1
    }
    function _clearStreamingFlag() {
        if (_curAssist >= 0 && _curAssist < msgModel.count)
            msgModel.setProperty(_curAssist, "streaming", false)
    }

    // ---- public verbs -----------------------------------------------------
    function refresh() { _send({ cmd: "listConversations" }) }

    function newChat() {
        currentId = 0
        msgModel.clear()
        _curAssist = -1
        tokensIn = 0; tokensOut = 0
    }

    function open(id) {
        currentId = id
        msgModel.clear()
        _curAssist = -1
        // restore the cost meter from this conversation's stored totals
        tokensIn = 0; tokensOut = 0
        var cs = conversations || []
        for (var i = 0; i < cs.length; i++)
            if (cs[i].id === id) { tokensIn = cs[i].tokens_in || 0; tokensOut = cs[i].tokens_out || 0; break }
        _send({ cmd: "openConversation", id: id })
    }

    function del(id) {
        _send({ cmd: "deleteConversation", id: id })
        if (currentId === id) newChat()
    }

    function rename(id, title) { _send({ cmd: "renameConversation", id: id, title: title }) }

    function fetchModels(providerName) {
        if (!providerName) return
        modelsLoading = true
        modelsForProvider = providerName
        modelList = []
        _send({ cmd: "listModels", provider: providerName })
    }

    // ---- encrypted secret store verbs ----
    function unlockSecrets(pp) { secretsError = ""; ensureStarted(); _send({ cmd: "unlock", passphrase: pp }) }
    function createStore(pp)   { secretsError = ""; ensureStarted(); _send({ cmd: "createStore", passphrase: pp, migrate: true }) }
    function lockSecrets()     { _send({ cmd: "lock" }) }
    function resetStore()      { secretsError = ""; _send({ cmd: "resetStore" }) }
    function changePassphrase(pp) { _send({ cmd: "changePassphrase", passphrase: pp }) }
    function setSecret(scope, name, value) { _send({ cmd: "setSecret", scope: scope, name: name, value: value }) }
    function removeSecret(scope, name)     { _send({ cmd: "removeSecret", scope: scope, name: name }) }
    function getSecret(scope, name)        { _send({ cmd: "getSecret", scope: scope, name: name }) }   // → secretRevealed
    function refreshSecrets()  { _send({ cmd: "secretsStatus" }) }

    // test a (possibly unsaved) provider: pass the live {name,kind,endpoint,apiKey}
    function testProvider(obj) {
        ensureStarted()
        testName = obj.name || ""
        testState = "testing"
        testModels = []
        testError = ""
        _send({ cmd: "testProvider", provider: obj.name, providerObj: obj })
    }

    function send(text, providerName, modelId, auto, think, attachments, persona) {
        var hasText = text && text.trim().length
        var atts = attachments || []
        if (!hasText && !atts.length) return
        ensureStarted()
        streaming = true
        _send({
            cmd: "send",
            conversationId: currentId || null,
            text: text,
            provider: providerName,
            model: modelId,
            auto: auto === true,
            think: think === true,
            attachments: atts,
            persona: persona || null
        })
    }

    // ---- memory (memstate) verbs ----
    function listMemories() { _send({ cmd: "listMemories" }) }
    function addMemory(t)   { if (t && t.trim().length) _send({ cmd: "addMemory", text: t }) }
    function deleteMemory(id) { _send({ cmd: "deleteMemory", id: id }) }
    function clearMemories() { _send({ cmd: "clearMemories" }) }
    function testMemory()   { memTestState = "testing"; _send({ cmd: "testMemory" }) }
    function setPersona(id, persona) { _send({ cmd: "setPersona", id: id, persona: persona }) }

    function confirmTool(callId, approved) {
        _send({ cmd: "confirmTool", callId: callId, approved: approved })
        var i = _findByCall(callId)
        if (i >= 0) msgModel.setProperty(i, "status", approved ? "running" : "denied")
    }

    function stop() {
        if (currentId) _send({ cmd: "cancel", conversationId: currentId })
        streaming = false
        _clearStreamingFlag()
    }

    // ---- incoming events --------------------------------------------------
    function _onLine(line) {
        if (!line || !line.length) return
        var ev
        try { ev = JSON.parse(line) } catch (e) { console.log("[ai] bad line", line); return }
        var t = ev.type

        if (t === "ready") {
            ready = true
            _flush()
            refresh()
        } else if (t === "conversations") {
            conversations = ev.items || []
        } else if (t === "messages") {
            if (ev.conversationId !== currentId) return
            msgModel.clear(); _curAssist = -1
            var items = ev.items || []
            for (var i = 0; i < items.length; i++) _appendStored(items[i])
        } else if (t === "conversationCreated") {
            currentId = ev.id
            refresh()
        } else if (t === "title") {
            refresh()
        } else if (t === "userMessage") {
            // a stored conversation just got created; align id
            if (!currentId) currentId = ev.conversationId
            // avoid double-adding (we optimistically add on send); only add if missing
            if (_findByMid(ev.id) < 0)
                msgModel.append({ role: "user", content: ev.text, mid: ev.id,
                                  callId: "", name: "", args: "", result: "", reasoning: "",
                                  status: "", kind: "", needsConfirm: false, streaming: false,
                                  att: JSON.stringify(ev.attachments || []) })
        } else if (t === "assistantStart") {
            _clearStreamingFlag()
            msgModel.append({ role: "assistant", content: "", mid: ev.id,
                              callId: "", name: "", args: "", result: "", reasoning: "",
                              status: "", kind: "", needsConfirm: false, streaming: true, att: "" })
            _curAssist = msgModel.count - 1
        } else if (t === "delta") {
            var idx = _findByMid(ev.id)
            if (idx >= 0)
                msgModel.setProperty(idx, "content", msgModel.get(idx).content + ev.text)
        } else if (t === "reasoning") {
            var rdx = _findByMid(ev.id)
            if (rdx >= 0)
                msgModel.setProperty(rdx, "reasoning", msgModel.get(rdx).reasoning + ev.text)
        } else if (t === "toolCall") {
            _clearStreamingFlag()
            msgModel.append({
                role: "tool", content: "", mid: -1,
                callId: ev.callId, name: ev.name,
                args: JSON.stringify(ev.args, null, 2),
                result: "", kind: ev.kind || "", reasoning: "",
                needsConfirm: ev.needsConfirm === true,
                status: ev.needsConfirm ? "pending" : "running",
                streaming: false, att: ""
            })
        } else if (t === "toolResult") {
            var ti = _findByCall(ev.callId)
            if (ti >= 0) {
                msgModel.setProperty(ti, "result", ev.result || "")
                msgModel.setProperty(ti, "status",
                    ev.denied ? "denied" : (ev.ok ? "done" : "error"))
            }
        } else if (t === "assistantEnd") {
            _clearStreamingFlag()
            streaming = false
            refresh()
        } else if (t === "error") {
            _clearStreamingFlag()
            streaming = false
            msgModel.append({ role: "error", content: ev.message || "Something went wrong.",
                              mid: -1, callId: "", name: "", args: "", result: "", reasoning: "",
                              status: "", kind: "", needsConfirm: false, streaming: false, att: "" })
        } else if (t === "usage") {
            if (ev.conversationId === currentId) {
                tokensIn = ev.totalIn || 0
                tokensOut = ev.totalOut || 0
            }
        } else if (t === "memories") {
            memories = ev.items || []
        } else if (t === "memoryUpdated") {
            listMemories()
        } else if (t === "memoryTest") {
            memTestResult = ev
            memTestState = "done"
        } else if (t === "models") {
            if (ev.provider === modelsForProvider) {
                modelList = ev.items || []
                modelsLoading = false
            }
        } else if (t === "providerTest") {
            testName = ev.provider || ""
            testState = ev.ok ? "ok" : "fail"
            testModels = ev.models || []
            testError = ev.error || ""
        } else if (t === "secretsStatus") {
            secretsExists = ev.exists === true
            secretsUnlocked = ev.unlocked === true
            secretKeyed = ev.keyed || []
            searchKeyed = ev.searchKeyed || []
            secretTavily = ev.tavily === true
            secretsError = ev.error || ""
        } else if (t === "secretsCreated") {
            secretsMigrated(ev.migrated || [])
        } else if (t === "secretValue") {
            secretRevealed(ev.scope || "", ev.name || "", ev.value || "")
        }
    }

    // reconstruct a stored row into the live model
    function _appendStored(row) {
        if (row.role === "tool") {
            msgModel.append({
                role: "tool", content: "", mid: -1,
                callId: row.tool_call_id || "", name: row.name || "",
                args: row.args || "", result: row.content || "", kind: "", reasoning: "",
                needsConfirm: false, status: "done", streaming: false, att: "" })
        } else {
            msgModel.append({
                role: row.role, content: row.content || "", mid: row.id,
                callId: "", name: "", args: "", result: "", reasoning: row.reasoning || "",
                status: "", kind: "", needsConfirm: false, streaming: false,
                att: JSON.stringify(row.attachments || []) })
        }
    }
}
