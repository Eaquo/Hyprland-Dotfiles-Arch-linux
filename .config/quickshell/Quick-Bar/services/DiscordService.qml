pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// DiscordService — pont vers le serveur Discord via scripts/discord/discord_bridge.py.
//
// Orienté serveur : `channels` = salons texte, `currentChannel` = salon affiché.
// Un process long (Gateway) diffuse tous les messages du serveur ; on ne garde
// dans `model` que ceux du salon courant (ou de ses threads). Le changement de
// salon recharge l'historique via un process one-shot `--history`.
//
// Statut : "connecting" | "ready" | "no-token" | "error".
QtObject {
    id: root

    readonly property string _script:
        Quickshell.env("HOME") + "/.config/quickshell/Quick-Bar/scripts/discord/discord_bridge.py"

    property string status:  "connecting"
    property string botUser: ""

    property var    channels:       []    // [{ id, name, pos }]
    property string guildId:        ""
    property string currentChannel: ""
    property string currentName:    ""
    property string currentParent:  ""    // salon parent quand currentChannel est un thread
    property var    threads:        []    // [{ id, name, parent }] threads actifs
    property var    unread:         ({})  // id salon/thread → nb de messages non lus
    property bool   loadingOlder:   false
    property bool   noMore:         false // tout l'historique est chargé
    property int    _insertAt:      0

    property int maxMessages: 400
    property ListModel model: ListModel {}
    property var _seen: ({})               // id → true (dédup historique/live)

    signal messageAdded(bool older)
    signal downloadResult(bool ok, string msg)

    // id peut être un salon ou un thread (son parent est retrouvé dans `threads`)
    function selectChannel(id, name) {
        if (!id) return
        const u = Object.assign({}, root.unread); delete u[id]; root.unread = u
        if (id === root.currentChannel) return
        const th = root.threads.find(t => t.id === id)
        root.currentChannel = id
        root.currentName     = name || (th ? th.name : "")
        root.currentParent   = th ? th.parent : ""
        root.model.clear()
        root._seen = ({})
        root.noMore = false; root.loadingOlder = false
        histProc.command = ["python3", root._script, "--history", id]
        histProc.running = false
        histProc.running = true
    }
    // messages plus anciens que le premier affiché (remontée de la liste)
    function loadOlder() {
        if (root.loadingOlder || root.noMore || histProc.running || root.model.count === 0) return
        root.loadingOlder = true; root._insertAt = 0
        histProc.command = ["python3", root._script, "--history", root.currentChannel, root.model.get(0).mid]
        histProc.running = false
        histProc.running = true
    }
    // Vesktop (scratchpad pypr « vesk ») ouvert sur le salon/thread affiché, ou sur un message précis
    function openVesktop(msgId) {
        if (root.guildId && root.currentChannel)
            Quickshell.execDetached(["xdg-open", "discord://-/channels/" + root.guildId + "/" + root.currentChannel + (msgId ? "/" + msgId : "")])
        Quickshell.execDetached(["pypr", "show", "vesk"])
    }
    function nameOf(id) {
        const c = root.channels.find(x => x.id === id) || root.threads.find(x => x.id === id)
        return c ? c.name : ""
    }

    function _append(o) {
        if (o.channel_id !== root.currentChannel) {
            // ailleurs : compteur de non-lus (pas pour l'historique ni ses propres messages)
            if (!o.hist && !o.self) { const u = Object.assign({}, root.unread); u[o.channel_id] = (u[o.channel_id] || 0) + 1; root.unread = u }
            return
        }
        if (o.id && root._seen[o.id]) return
        if (o.id) root._seen[o.id] = true
        const row = {
            mid:         o.id || "",
            author:      o.author || "?",
            authorId:    o.author_id || "",
            content:     o.content || "",
            ts:          o.ts || "",
            self:        o.self === true,
            thread:      o.thread || "",
            // Tableaux imbriqués → JSON string (ListModel ne les gère pas), reparsé
            // dans le delegate.
            embedsJson:  JSON.stringify(o.embeds || []),
            buttonsJson: JSON.stringify(o.buttons || []),
            avatar:      o.avatar || "",
            replyAuthor: o.reply ? o.reply.author : "",
            replyText:   o.reply ? o.reply.text : "",
            startedId:   o.started ? o.started.id : "",
            startedName: o.started ? o.started.name : "",
            startedCount: o.started ? o.started.count : 0
        }
        if (o.older) { root.model.insert(root._insertAt++, row); root.messageAdded(true); return }
        root.model.append(row)
        while (root.model.count > root.maxMessages)
            root.model.remove(0)
        root.messageAdded(false)
    }

    function _onLine(line) {
        if (!line || line.length === 0) return
        var o
        try { o = JSON.parse(line) } catch (e) { return }

        if (o.t === "msg") {
            root._append(o)
        } else if (o.t === "channels") {
            root.channels = o.list || []
            root.guildId = o.guild || ""
            if (root.currentChannel === "" && root.channels.length > 0)
                root.selectChannel(root.channels[0].id, root.channels[0].name)
        } else if (o.t === "threads") {
            root.threads = o.list || []
            if (root.currentChannel !== "" && root.currentParent === "") {
                const th = root.threads.find(t => t.id === root.currentChannel)
                if (th) root.currentParent = th.parent
            }
        } else if (o.t === "history-end") {
            if (o.older) { root.loadingOlder = false; if (o.n === 0) root.noMore = true }
            else if (o.n < 50) root.noMore = true
        } else if (o.t === "ready") {
            root.status  = "ready"
            root.botUser = o.user || ""
        } else if (o.t === "error") {
            root.status = (o.msg === "no-token") ? "no-token" : "error"
        }
    }

    // Envoi vers le salon courant. Un texte « /xxx » est traité comme commande
    // locale par le bridge (côté bot).
    function send(text) {
        if (!text || text.trim().length === 0 || root.currentChannel === "") return
        sendProc.command = ["python3", root._script, "--send", text, root.currentChannel]
        sendProc.running = false
        sendProc.running = true
    }

    // Déclenche le download d'un bouton « Télécharger » (custom_id) via bot.js.
    function triggerDownload(customId) {
        if (!customId || customId.length === 0) return
        dlProc.command = ["python3", root._script, "--dl", customId]
        dlProc.running = false
        dlProc.running = true
    }

    property var _bridge: Process {
        command: ["python3", root._script]
        running: true
        stdout: SplitParser { onRead: function(line) { root._onLine(line) } }
    }
    property var _dlProc: Process {
        id: dlProc
        stdout: SplitParser {
            onRead: function(line) {
                try {
                    var o = JSON.parse(line)
                    if (o.t === "dl") root.downloadResult(o.ok === true, o.msg || "")
                } catch (e) {}
            }
        }
    }
    property var _histProc: Process {
        id: histProc
        onExited: root.loadingOlder = false
        stdout: SplitParser { onRead: function(line) { root._onLine(line) } }
    }
    property var _sendProc: Process { id: sendProc }
}
