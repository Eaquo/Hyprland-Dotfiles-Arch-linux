import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.components
import qs.core
import qs.core.functions
import qs.services

// DiscordChat — vue de l'onglet Discord (TouchPanel, Dashboard, panneau Discord SUPER+MAJ+D).
// Barre latérale : salons, et sous le salon ouvert ses threads actifs (+ ceux qui ont des non-lus).
// Fil : avatars, messages groupés par auteur, réponses citées, thread lancé depuis un message
// (clic = l'ouvrir), reste collé en bas sauf si on remonte (pastille « nouveaux »), remonter
// en haut charge les messages plus anciens. Alimenté par le singleton DiscordService.
//
// Saisie : clavier physique (le TouchPanel donne le focus clavier au layer).
// Un texte « /xxx » est traité comme commande locale par le bot.
Item {
    id: root

    function _initials(name) {
        var n = (name || "?").trim()
        return n.length > 0 ? n[0].toUpperCase() : "?"
    }
    function _hue(id) {
        var h = 0
        for (var i = 0; i < id.length; i++) h = (h * 31 + id.charCodeAt(i)) % 360
        return h
    }
    function _time(ts) {
        if (!ts) return ""
        var d = new Date(ts)
        return isNaN(d.getTime()) ? "" : Qt.formatTime(d, "HH:mm")
    }
    function _send() {
        if (input.text.trim().length === 0) return
        DiscordService.send(input.text)
        input.text = ""
    }
    // Rendu « riche » d'un texte Discord → HTML pour Text.StyledText :
    // timestamps <t:unix>, emojis custom <:name:id>, mentions, markdown **gras**.
    function _rich(s) {
        if (!s) return ""
        var t = String(s).replace(/\u001b\[[0-9;]*m/g, "")          // couleurs ANSI (blocs ```ansi du bot)
        t = t.replace(/```\w*\n?([\s\S]*?)\n?```/g, "\u0001$1\u0002")  // bloc de code → repère, mis en forme plus bas
        t = t.replace(/<t:(\d+)(?::[tTdDfFR])?>/g, function(m, u) {
            var d = new Date(parseInt(u) * 1000)
            return isNaN(d.getTime()) ? m : Qt.formatDateTime(d, "dd/MM HH:mm")
        })
        t = t.replace(/<a?:(\w+):\d+>/g, ":$1:")
        t = t.replace(/<@!?\d+>/g, "@user").replace(/<#\d+>/g, "#salon").replace(/<@&\d+>/g, "@rôle")
        t = t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
        t = t.replace(/\*\*([^*]+)\*\*/g, "<b>$1</b>")
        t = t.replace(/\*([^*\n]+)\*/g, "<i>$1</i>")
        t = t.replace(/__([^_]+)__/g, "<u>$1</u>")
        t = t.replace(/`([^`]+)`/g, '<font face="monospace">$1</font>')
        t = t.replace(/\n/g, "<br>")
        t = t.replace(/\u0001/g, '<font face="monospace">').replace(/\u0002/g, "</font>")
        return t
    }

    // Couleur de fond d'un bouton selon son style Discord.
    function _btnBg(style, isLink) {
        if (isLink || style === 1) return Appearance.colors.accent   // lien / primary
        if (style === 3) return Appearance.colors.green               // success
        if (style === 4) return Appearance.colors.red                 // danger
        return ColorUtils.applyAlpha(Appearance.colors.fg, 0.10)      // secondary
    }
    function _mins(a, b) { return Math.abs(new Date(a) - new Date(b)) / 60000 }

    // Barre latérale : salons, puis les threads du salon ouvert (ou de son parent) et ceux non lus
    readonly property string _openChan: DiscordService.currentParent || DiscordService.currentChannel
    readonly property var _side: {
        const out = []
        for (const c of DiscordService.channels) {
            out.push({ id: c.id, name: c.name, thread: false })
            for (const t of DiscordService.threads)
                if (t.parent === c.id && (c.id === root._openChan || DiscordService.unread[t.id]))
                    out.push({ id: t.id, name: t.name, thread: true })
        }
        return out
    }
    // non-lus d'un salon = les siens + ceux de ses threads repliés
    function _unreadOf(it) {
        let n = DiscordService.unread[it.id] || 0
        if (!it.thread && it.id !== root._openChan)
            for (const t of DiscordService.threads) if (t.parent === it.id) n += DiscordService.unread[t.id] || 0
        return n
    }

    // Toast de résultat de download (déclenché par DiscordService.downloadResult)
    property string _toast: ""
    property bool   _toastOk: true
    Connections {
        target: DiscordService
        function onDownloadResult(ok, msg) {
            root._toastOk = ok
            root._toast = (ok ? "⬇️ " : "⚠️ ") + msg
            toastTimer.restart()
        }
    }
    Timer { id: toastTimer; interval: 4000; onTriggered: root._toast = "" }

    Row {
        anchors.fill: parent
        spacing: 12

        // ══ Barre latérale : salons + threads ══
        Rectangle {
            id: side
            width: Math.min(190, root.width * 0.32); height: parent.height
            radius: Appearance.cornerRadius
            color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.35)
            border.color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.06); border.width: 1
            clip: true

            Column {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 8

                Text {
                    text: "󰙯  Serveur"
                    font.family: Appearance.font.family; font.pixelSize: 14
                    font.weight: Font.Bold; color: Appearance.colors.fg
                }

                ListView {
                    id: chanList
                    width: parent.width
                    height: parent.height - 30
                    spacing: 2
                    clip: true
                    model: root._side
                    boundsBehavior: Flickable.StopAtBounds
                    // les threads qui apparaissent / disparaissent glissent au lieu de sauter
                    add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Appearance.dur(200) } }
                    displaced: Transition { NumberAnimation { property: "y"; duration: Appearance.dur(200); easing.type: Easing.OutCubic } }

                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool cur: modelData.id === DiscordService.currentChannel
                        readonly property int unread: root._unreadOf(modelData)
                        width: chanList.width; height: modelData.thread ? 28 : 34
                        radius: 8
                        color: cur ? ColorUtils.applyAlpha(Appearance.colors.accent, 0.18)
                                   : (chHov.hovered ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.05) : "transparent")
                        Behavior on color { ColorAnimation { duration: Appearance.dur(140) } }
                        Text {
                            anchors { left: parent.left; right: badge.left; verticalCenter: parent.verticalCenter
                                      leftMargin: parent.modelData.thread ? 22 : 10; rightMargin: 6 }
                            text: (parent.modelData.thread ? "󰵜 " : "# ") + parent.modelData.name
                            elide: Text.ElideRight
                            font.family: Appearance.font.family; font.pixelSize: parent.modelData.thread ? 12 : 13
                            font.weight: parent.cur || parent.unread > 0 ? Font.Bold : Font.Normal
                            color: parent.cur ? Appearance.colors.accent
                                 : parent.unread > 0 ? Appearance.colors.fg
                                 : ColorUtils.applyAlpha(Appearance.colors.fg, parent.modelData.thread ? 0.55 : 0.7)
                        }
                        Rectangle {
                            id: badge
                            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            visible: parent.unread > 0 && !parent.cur
                            width: visible ? Math.max(18, unreadTxt.implicitWidth + 10) : 0; height: 18; radius: 9
                            color: Appearance.colors.accent
                            Text {
                                id: unreadTxt
                                anchors.centerIn: parent; text: parent.parent.unread > 99 ? "99+" : parent.parent.unread
                                font.family: Appearance.font.family; font.pixelSize: 10; font.weight: Font.Bold
                                color: Appearance.textOn(Appearance.colors.accent)
                            }
                        }
                        HoverHandler { id: chHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: DiscordService.selectChannel(modelData.id, modelData.name) }
                    }
                }
            }
        }

        // ══ Colonne chat ══
        Column {
            width: parent.width - side.width - parent.spacing
            height: parent.height
            spacing: 10

            // En-tête : salon ou thread courant (retour au salon) + statut
            Row {
                id: headRow
                width: parent.width
                height: 34
                spacing: 8
                Rectangle {
                    visible: DiscordService.currentParent !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    width: 30; height: 30; radius: 15
                    color: backHov.hovered ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.12) : "transparent"
                    Text { anchors.centerIn: parent; text: "󰁍"; font.family: Appearance.font.family; font.pixelSize: 16; color: Appearance.colors.fg }
                    HoverHandler { id: backHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: DiscordService.selectChannel(DiscordService.currentParent, DiscordService.nameOf(DiscordService.currentParent)) }
                }
                Text {
                    width: Math.min(implicitWidth, headRow.width - statusPill.width - 50)
                    elide: Text.ElideRight
                    text: DiscordService.currentName === "" ? "Discord"
                        : (DiscordService.currentParent !== "" ? "󰵜 " : "# ") + DiscordService.currentName
                    font.family: Appearance.font.family; font.pixelSize: 18
                    font.weight: Font.Bold; color: Appearance.colors.fg
                    anchors.verticalCenter: parent.verticalCenter
                }
                Rectangle {
                    id: statusPill
                    anchors.verticalCenter: parent.verticalCenter
                    width: statusText.implicitWidth + 20; height: 24; radius: 12
                    color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.5)
                    border.width: 1
                    border.color: DiscordService.status === "ready" ? ColorUtils.applyAlpha(Appearance.colors.accent, 0.6)
                                : DiscordService.status === "connecting" ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.15)
                                : Appearance.colors.red
                    Text {
                        id: statusText
                        anchors.centerIn: parent
                        font.family: Appearance.font.family; font.pixelSize: 11
                        color: Appearance.colors.dim
                        text: DiscordService.status === "ready" ? "connecté"
                            : DiscordService.status === "connecting" ? "connexion…"
                            : DiscordService.status === "no-token" ? "token manquant" : "erreur"
                    }
                }
            }

            // Liste des messages
            Rectangle {
                width: parent.width
                height: parent.height - parent.spacing * 2 - headRow.height - inputRow.height
                radius: Appearance.cornerRadius
                color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.35)
                border.color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.06); border.width: 1
                clip: true

                Text {
                    anchors.centerIn: parent
                    width: parent.width - 60
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    visible: DiscordService.model.count === 0
                    font.family: Appearance.font.family; font.pixelSize: 13
                    color: Appearance.colors.dim
                    text: DiscordService.status === "no-token"
                        ? "Token du bot manquant.\nDépose-le dans ~/.config/quickshell/Quick-Bar/.discord_token puis recharge."
                        : (DiscordService.status === "error"
                            ? "Connexion impossible.\nVérifie le token, l'intent Message Content et les permissions du bot."
                            : "Aucun message ici.")
                }

                ListView {
                    id: lv
                    anchors.fill: parent
                    anchors.margins: 10
                    clip: true
                    model: DiscordService.model
                    boundsBehavior: Flickable.StopAtBounds
                    cacheBuffer: 1500

                    // Collé en bas tant qu'on n'a pas remonté soi-même ; sinon les nouveaux
                    // messages s'accumulent dans la pastille au lieu de faire sauter la vue.
                    property bool stick: true
                    property bool _auto: false
                    property int fresh: 0
                    function toEnd() { _auto = true; positionViewAtEnd(); _auto = false; fresh = 0 }
                    onContentYChanged: {
                        if (_auto || !moving) return   // seul un défilement de l'utilisateur décolle la vue
                        stick = contentHeight - (contentY - originY) - height < 40
                        if (contentY - originY < 300 && count > 0 && !stick) DiscordService.loadOlder()
                    }
                    onContentHeightChanged: if (stick) Qt.callLater(toEnd)
                    onCountChanged: if (count === 0) { stick = true; fresh = 0 }
                    Connections {
                        target: DiscordService
                        function onMessageAdded(older) {
                            if (older) return
                            if (lv.stick) Qt.callLater(lv.toEnd)
                            else lv.fresh++
                        }
                    }
                    add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Appearance.dur(260); easing.type: Easing.OutCubic } }

                    header: Item {
                        width: lv.width
                        height: DiscordService.loadingOlder || DiscordService.noMore ? 34 : 0
                        Text {
                            anchors.centerIn: parent
                            visible: parent.height > 0
                            text: DiscordService.loadingOlder ? "Chargement…" : "Début de " + DiscordService.currentName
                            font.family: Appearance.font.family; font.pixelSize: 11
                            color: Appearance.colors.dim
                        }
                    }

                    delegate: Item {
                        id: msgDelegate
                        required property int index
                        required property var model
                        width: lv.width
                        // groupé avec le précédent : même auteur, moins de 7 min, pas une réponse
                        readonly property bool cont: {
                            lv.count   // relu quand des messages sont insérés avant
                            const p = index > 0 ? DiscordService.model.get(index - 1) : null
                            return p !== null && p !== undefined && p.authorId === model.authorId
                                && model.replyAuthor === "" && root._mins(p.ts, model.ts) < 7
                        }
                        height: msgRow.height + (cont ? 3 : 14)

                        readonly property var embeds:  { try { return JSON.parse(model.embedsJson  || "[]") } catch (e) { return [] } }
                        readonly property var buttons: { try { return JSON.parse(model.buttonsJson || "[]") } catch (e) { return [] } }

                        CachedArt { id: avatarArt; url: msgDelegate.cont ? "" : msgDelegate.model.avatar }

                        Row {
                            id: msgRow
                            y: msgDelegate.cont ? 0 : 11
                            width: parent.width
                            spacing: 10

                            // Avatar (initiale si pas d'image) ; vide pour un message groupé
                            Item {
                                width: 36; height: msgDelegate.cont ? 1 : 36
                                ClippingRectangle {
                                    id: avatarBox
                                    visible: !msgDelegate.cont
                                    anchors.fill: parent; radius: 18
                                    color: Qt.hsla(root._hue(msgDelegate.model.authorId) / 360, 0.5, 0.45, 1)
                                    Text {
                                        anchors.centerIn: parent
                                        visible: avatarImg.status !== Image.Ready
                                        text: root._initials(msgDelegate.model.author)
                                        font.family: Appearance.font.family; font.pixelSize: 15; font.weight: Font.Bold
                                        color: Appearance.textOn(avatarBox.color)
                                    }
                                    Image { id: avatarImg; anchors.fill: parent; source: avatarArt.local; asynchronous: true; sourceSize.width: 72 }
                                }
                            }

                            Column {
                                id: msgBody
                                width: parent.width - 46
                                spacing: 4

                                // Réponse citée
                                Row {
                                    visible: msgDelegate.model.replyAuthor !== ""
                                    width: parent.width
                                    spacing: 6
                                    Text { text: "↪"; font.family: Appearance.font.family; font.pixelSize: 12; color: Appearance.colors.dim }
                                    Text {
                                        width: parent.width - 20
                                        elide: Text.ElideRight
                                        text: "<b>" + msgDelegate.model.replyAuthor + "</b>  " + root._rich(msgDelegate.model.replyText).replace(/<br>/g, " ")
                                        textFormat: Text.StyledText
                                        font.family: Appearance.font.family; font.pixelSize: 11
                                        color: Appearance.colors.dim
                                    }
                                }

                                Row {
                                    visible: !msgDelegate.cont
                                    spacing: 8
                                    Text {
                                        text: msgDelegate.model.author
                                        font.family: Appearance.font.family
                                        font.pixelSize: 13; font.weight: Font.Bold
                                        color: msgDelegate.model.self ? Appearance.colors.accent : Appearance.colors.fg
                                    }
                                    Text {
                                        text: root._time(msgDelegate.model.ts)
                                        anchors.verticalCenter: parent.verticalCenter
                                        font.family: Appearance.font.family; font.pixelSize: 10
                                        color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.35)
                                    }
                                }

                                // Texte simple (souvent vide quand il y a un embed)
                                Text {
                                    width: parent.width
                                    visible: msgDelegate.model.content !== ""
                                    text: root._rich(msgDelegate.model.content)
                                    wrapMode: Text.WordWrap
                                    textFormat: Text.StyledText
                                    font.family: Appearance.font.family; font.pixelSize: 13
                                    color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.85)
                                }

                                // ── Embeds ────────────────────────────────────────────────
                                Repeater {
                                    model: msgDelegate.embeds
                                    delegate: Rectangle {
                                        required property var modelData
                                        width: msgBody.width
                                        implicitHeight: embCol.implicitHeight + 16
                                        radius: 6
                                        color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.04)

                                        // images distantes : jamais d'https dans un Image (CachedArt)
                                        CachedArt { id: thumbArt; url: modelData.thumb }
                                        CachedArt { id: imageArt; url: modelData.image }

                                        // Barre d'accent (couleur de l'embed, donnée par le message)
                                        Rectangle {
                                            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                            width: 3; radius: 2
                                            color: modelData.color !== "" ? modelData.color : Appearance.colors.accent
                                        }

                                        Column {
                                            id: embCol
                                            anchors { left: parent.left; right: parent.right; top: parent.top
                                                      leftMargin: 14; rightMargin: 10; topMargin: 8 }
                                            spacing: 5

                                            // Titre + miniature à droite
                                            Row {
                                                width: parent.width
                                                spacing: 10
                                                Column {
                                                    width: parent.width - (thumbImg.visible ? 68 : 0)
                                                    spacing: 3
                                                    Text {
                                                        width: parent.width
                                                        visible: modelData.author !== ""
                                                        text: modelData.author
                                                        elide: Text.ElideRight
                                                        font.family: Appearance.font.family; font.pixelSize: 11
                                                        color: Appearance.colors.dim
                                                    }
                                                    Text {
                                                        width: parent.width
                                                        visible: modelData.title !== ""
                                                        text: modelData.title
                                                        wrapMode: Text.WordWrap
                                                        font.family: Appearance.font.family; font.pixelSize: 14; font.weight: Font.Bold
                                                        color: modelData.url !== "" ? Appearance.colors.accent : Appearance.colors.fg
                                                        HoverHandler { enabled: modelData.url !== ""; cursorShape: Qt.PointingHandCursor }
                                                        TapHandler { enabled: modelData.url !== ""; onTapped: Qt.openUrlExternally(modelData.url) }
                                                    }
                                                    Text {
                                                        width: parent.width
                                                        visible: modelData.description !== ""
                                                        text: root._rich(modelData.description)
                                                        wrapMode: Text.WordWrap
                                                        textFormat: Text.StyledText
                                                        font.family: Appearance.font.family; font.pixelSize: 12
                                                        color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.75)
                                                    }
                                                }
                                                Image {
                                                    id: thumbImg
                                                    width: 58; height: 82
                                                    visible: thumbArt.local !== "" && status === Image.Ready
                                                    source: thumbArt.local
                                                    fillMode: Image.PreserveAspectCrop
                                                    asynchronous: true
                                                }
                                            }

                                            // Champs (inline = 1/3 de largeur, sinon pleine largeur)
                                            Flow {
                                                width: parent.width
                                                spacing: 10
                                                Repeater {
                                                    model: modelData.fields
                                                    delegate: Column {
                                                        required property var modelData
                                                        width: modelData.inline ? (embCol.width - 20) / 3 : embCol.width
                                                        spacing: 1
                                                        Text {
                                                            width: parent.width
                                                            text: modelData.name
                                                            elide: Text.ElideRight
                                                            font.family: Appearance.font.family; font.pixelSize: 11; font.weight: Font.Bold
                                                            color: Appearance.colors.fg
                                                        }
                                                        Text {
                                                            width: parent.width
                                                            text: root._rich(modelData.value)
                                                            wrapMode: Text.WordWrap
                                                            textFormat: Text.StyledText
                                                            font.family: Appearance.font.family; font.pixelSize: 11
                                                            color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.65)
                                                        }
                                                    }
                                                }
                                            }

                                            // Grande image
                                            Image {
                                                width: Math.min(parent.width, 360)
                                                visible: imageArt.local !== "" && status === Image.Ready
                                                source: imageArt.local
                                                fillMode: Image.PreserveAspectFit
                                                asynchronous: true
                                            }

                                            Text {
                                                width: parent.width
                                                visible: modelData.footer !== ""
                                                text: modelData.footer
                                                elide: Text.ElideRight
                                                font.family: Appearance.font.family; font.pixelSize: 10
                                                color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.4)
                                            }
                                        }
                                    }
                                }

                                // ── Thread lancé depuis ce message (clic = l'ouvrir) ──────
                                Rectangle {
                                    visible: msgDelegate.model.startedId !== ""
                                    width: Math.min(msgBody.width, startedTxt.implicitWidth + 24); height: 30; radius: 8
                                    color: startedHov.hovered ? ColorUtils.applyAlpha(Appearance.colors.accent, 0.22)
                                                              : ColorUtils.applyAlpha(Appearance.colors.accent, 0.12)
                                    border.width: 1; border.color: ColorUtils.applyAlpha(Appearance.colors.accent, 0.35)
                                    Text {
                                        id: startedTxt
                                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                                        elide: Text.ElideRight
                                        text: "󰵜  " + msgDelegate.model.startedName
                                            + (msgDelegate.model.startedCount > 0 ? "  ·  " + msgDelegate.model.startedCount + " messages" : "") + "  ›"
                                        font.family: Appearance.font.family; font.pixelSize: 12
                                        color: Appearance.colors.accent
                                    }
                                    HoverHandler { id: startedHov; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { onTapped: DiscordService.selectChannel(msgDelegate.model.startedId, msgDelegate.model.startedName) }
                                }

                                // ── Composants : une rangée Discord = une ligne (boutons, menus déroulants) ──
                                Repeater {
                                    model: msgDelegate.buttons
                                    delegate: Flow {
                                        required property var modelData
                                        width: msgBody.width
                                        spacing: 6
                                        Repeater {
                                            model: parent.modelData
                                            delegate: Loader {
                                                required property var modelData
                                                width: modelData.kind === "select" ? msgBody.width : implicitWidth
                                                sourceComponent: modelData.kind === "select" ? selectComp : buttonComp
                                                property var comp: modelData
                                                property string mid: msgDelegate.model.mid
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Pastille « nouveaux messages » / retour en bas
                Rectangle {
                    anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: 12 }
                    width: pillTxt.implicitWidth + 28; height: 30; radius: 15
                    opacity: lv.stick || DiscordService.model.count === 0 ? 0 : 1
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: Appearance.dur(180) } }
                    color: lv.fresh > 0 ? Appearance.colors.accent : ColorUtils.applyAlpha(Appearance.colors.bg, 0.92)
                    border.width: 1; border.color: ColorUtils.applyAlpha(Appearance.colors.accent, 0.6)
                    Text {
                        id: pillTxt
                        anchors.centerIn: parent
                        text: lv.fresh > 0 ? "󰁅  " + lv.fresh + (lv.fresh > 1 ? " nouveaux messages" : " nouveau message") : "󰁅  Bas"
                        font.family: Appearance.font.family; font.pixelSize: 12; font.weight: Font.Bold
                        color: lv.fresh > 0 ? Appearance.textOn(Appearance.colors.accent) : Appearance.colors.fg
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { lv.stick = true; lv.toEnd() } }
                }
            }

            // Saisie
            Row {
                id: inputRow
                width: parent.width
                height: 44
                spacing: 8

                Rectangle {
                    height: parent.height
                    width: parent.width - parent.spacing - sendBtn.width
                    radius: Appearance.cornerRadius
                    color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.5)
                    border.color: input.activeFocus ? ColorUtils.applyAlpha(Appearance.colors.accent, 0.5)
                                                    : ColorUtils.applyAlpha(Appearance.colors.fg, 0.08)
                    border.width: 1
                    Behavior on border.color { ColorAnimation { duration: Appearance.dur(140) } }

                    TextInput {
                        id: input
                        anchors.fill: parent
                        anchors.leftMargin: 14; anchors.rightMargin: 14
                        verticalAlignment: TextInput.AlignVCenter
                        font.family: Appearance.font.family; font.pixelSize: 13
                        color: Appearance.colors.fg
                        selectionColor: ColorUtils.applyAlpha(Appearance.colors.accent, 0.4)
                        clip: true
                        enabled: DiscordService.status === "ready" && DiscordService.currentChannel !== ""
                        onAccepted: { root._send(); lv.stick = true }
                    }
                    Text {
                        anchors.fill: input
                        verticalAlignment: Text.AlignVCenter
                        visible: input.text.length === 0
                        text: !input.enabled ? "Indisponible"
                            : DiscordService.currentParent !== "" ? "Répondre dans 󰵜 " + DiscordService.currentName
                            : "Message #" + DiscordService.currentName + "  (ou /commande)"
                        elide: Text.ElideRight
                        font.family: Appearance.font.family; font.pixelSize: 13
                        color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.3)
                    }
                }

                Rectangle {
                    id: sendBtn
                    height: parent.height; width: 56
                    radius: Appearance.cornerRadius
                    color: input.text.length > 0 ? Appearance.colors.accent
                                                 : ColorUtils.applyAlpha(Appearance.colors.bg, 0.5)
                    Behavior on color { ColorAnimation { duration: Appearance.dur(140) } }
                    Text {
                        anchors.centerIn: parent; text: "󰒊"
                        font.family: Appearance.font.family; font.pixelSize: 20
                        color: input.text.length > 0 ? Appearance.textOn(Appearance.colors.accent) : Appearance.colors.dim
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { root._send(); lv.stick = true } }
                }
            }
        }
    }

    // ── Bouton Discord ─────────────────────────────────────────────────────────
    // Cliquable : liens, et actions que l'API du bot accepte (télécharger, lecture, pause, annuler).
    // Les autres ne peuvent être cliqués que par un humain dans Discord : un clic ouvre Vesktop.
    function _openVesktop(why, msgId) {
        root._toastOk = true; root._toast = "󰙯 " + why + " → Vesktop"; toastTimer.restart()
        Popups.discordOpen = false
        DiscordService.openVesktop(msgId)
    }
    Component {
        id: buttonComp
        Rectangle {
            id: b
            readonly property var c: parent ? parent.comp : ({})
            readonly property string cid: c.custom_id || ""
            readonly property bool isLink: c.style === 5 && (c.url || "") !== ""
            readonly property bool isAction: /^dl_(confirm|play|pause|cancel)/.test(cid)
            readonly property bool isCancel: cid.indexOf("dl_cancel") === 0
            implicitWidth: bRow.implicitWidth + 22; height: 32; radius: 8
            color: isCancel ? Appearance.colors.red : root._btnBg(c.style, isLink)
            opacity: c.disabled ? 0.4 : bHov.hovered ? 0.85 : 1
            Behavior on opacity { NumberAnimation { duration: Appearance.dur(120) } }
            CachedArt { id: bEmo; url: b.c.emoji ? b.c.emoji.url : "" }
            Row {
                id: bRow
                anchors.centerIn: parent
                spacing: 6
                Image { visible: bEmo.local !== ""; source: bEmo.local; width: 18; height: 18; sourceSize.width: 36; anchors.verticalCenter: parent.verticalCenter; asynchronous: true }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: text !== ""
                    text: (b.c.emoji && b.c.emoji.text ? b.c.emoji.text + " " : "") + (b.c.label || "") + (b.isLink ? " 󰏌" : "")
                    font.family: Appearance.font.family; font.pixelSize: 12; font.weight: Font.DemiBold
                    color: b.c.style === 2 && !b.isLink ? Appearance.colors.fg : Appearance.textOn(b.color)
                }
            }
            HoverHandler { id: bHov; enabled: !b.c.disabled; cursorShape: Qt.PointingHandCursor }
            TapHandler {
                enabled: !b.c.disabled
                onTapped: b.isLink ? Qt.openUrlExternally(b.c.url)
                        : b.isAction ? DiscordService.triggerDownload(b.cid)
                        : root._openVesktop(b.c.label || "Action du bot", b.parent.mid)
            }
        }
    }
    // ── Menu déroulant Discord : se déplie pour lire les choix ; choisir se fait dans Vesktop ──
    Component {
        id: selectComp
        Rectangle {
            id: sel
            readonly property var c: parent ? parent.comp : ({})
            property bool open: false
            readonly property var picked: (c.options || []).find(o => o.default) || null
            implicitHeight: selCol.implicitHeight + 2; height: implicitHeight; radius: 8
            color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.6)
            border.width: 1; border.color: open ? ColorUtils.applyAlpha(Appearance.colors.accent, 0.6) : ColorUtils.applyAlpha(Appearance.colors.fg, 0.12)
            opacity: c.disabled ? 0.45 : 1
            clip: true
            Behavior on implicitHeight { NumberAnimation { duration: Appearance.dur(200); easing.type: Easing.OutCubic } }
            Column {
                id: selCol
                x: 1; y: 1; width: parent.width - 2
                Item {
                    width: parent.width; height: 36
                    Text {
                        anchors { left: parent.left; right: chev.left; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 8 }
                        elide: Text.ElideRight
                        text: sel.picked ? sel.picked.label : sel.c.placeholder
                        font.family: Appearance.font.family; font.pixelSize: 12
                        color: sel.picked ? Appearance.colors.fg : Appearance.colors.dim
                    }
                    Text { id: chev; anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                           text: sel.open ? "󰅃" : "󰅀"; font.family: Appearance.font.family; font.pixelSize: 14; color: Appearance.colors.dim }
                    HoverHandler { enabled: !sel.c.disabled; cursorShape: Qt.PointingHandCursor }
                    TapHandler { enabled: !sel.c.disabled; onTapped: sel.open = !sel.open }
                }
                Repeater {
                    model: sel.open ? sel.c.options : []
                    delegate: Rectangle {
                        id: opt
                        required property var modelData
                        width: selCol.width; height: optCol.implicitHeight + 12
                        color: optHov.hovered ? ColorUtils.applyAlpha(Appearance.colors.accent, 0.15)
                             : modelData.default ? ColorUtils.applyAlpha(Appearance.colors.accent, 0.08) : "transparent"
                        CachedArt { id: oEmo; url: opt.modelData.emoji ? opt.modelData.emoji.url : "" }
                        Row {
                            x: 12; y: 6; width: parent.width - 24
                            spacing: 8
                            Image { visible: oEmo.local !== ""; source: oEmo.local; width: 18; height: 18; sourceSize.width: 36; asynchronous: true }
                            Column {
                                id: optCol
                                width: parent.width - 26
                                Text { width: parent.width; elide: Text.ElideRight
                                       text: (opt.modelData.emoji && opt.modelData.emoji.text ? opt.modelData.emoji.text + " " : "") + opt.modelData.label
                                       font.family: Appearance.font.family; font.pixelSize: 12; font.weight: opt.modelData.default ? Font.Bold : Font.Normal
                                       color: Appearance.colors.fg }
                                Text { width: parent.width; visible: text !== ""; elide: Text.ElideRight
                                       text: opt.modelData.description || ""
                                       font.family: Appearance.font.family; font.pixelSize: 10; color: Appearance.colors.dim }
                            }
                        }
                        HoverHandler { id: optHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: { sel.open = false; root._openVesktop(opt.modelData.label, sel.parent.mid) } }
                    }
                }
            }
        }
    }

    // Toast (résultat de download)
    Rectangle {
        visible: root._toast !== ""
        anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: 60 }
        width: tToast.implicitWidth + 32; height: 40; radius: 20
        color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.96)
        border.width: 1
        border.color: root._toastOk ? ColorUtils.applyAlpha(Appearance.colors.accent, 0.7) : Appearance.colors.red
        Text {
            id: tToast
            anchors.centerIn: parent; text: root._toast
            font.family: Appearance.font.family; font.pixelSize: 13
            color: Appearance.colors.fg
        }
    }
}
