import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Widgets
import qs.components
import qs.core
import qs.core.functions
import qs.services


// GithubPanel — profil GitHub du compte connecté à `gh` (connexion auto, sinon bouton « Se connecter »),
// qui sort du bord GAUCHE de l'écran principal, avec la même animation que SpotifyPanel (forme copiée de là).
// Ouvert par CTRL+SUPER+G :  qs -p …/shell.qml ipc call github toggle
// Contributions : survol / ←→↑↓ pour parcourir, clic = activité du jour sur GitHub, serpent qui les mange.
// Clavier : Échap ferme · F5 relit · PgPréc/PgSuiv année.
PanelWindow {
    id: root

    readonly property int fw: Appearance.notchRadius
    readonly property int fh: Appearance.notchRadius
    readonly property int animDuration: Appearance.animDuration
    readonly property int panelWidth:  Config.get("github.width", 560)     // [github] dans config.toml
    readonly property int panelHeight: Config.get("github.height", 700)
    readonly property bool onLeft: true

    // Écran principal = tout sauf le tactile Xeneon.
    screen: {
        const all = Quickshell.screens
        return all.find(s => !Config.isTouch(s)) || all[0]
    }

    color:   "transparent"
    visible: windowVisible
    anchors { top: true; left: true; right: true; bottom: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer:         WlrLayer.Overlay
    WlrLayershell.namespace:     "quickshell:github"
    WlrLayershell.keyboardFocus: (windowVisible && Popups.githubOpen) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    property bool windowVisible: false
    // créé par un LazyLoader (shell.qml) quand on l'ouvre, détruit après la fermeture : aucune RAM fermé
    Component.onCompleted: { if (Popups.githubOpen) openConn.onGithubOpenChanged() }
    Connections {
        id: openConn
        target: Popups
        function onGithubOpenChanged() {
            if (Popups.githubOpen) { closeTimer.stop(); root.windowVisible = true; keys.forceActiveFocus(); slideTimer.restart(); load(false) }
            else { slideTimer.stop(); root.slid = false; closeTimer.restart() }
        }
    }
    // Le glissement ne démarre qu'une fois la fenêtre affichée (sa création prend
    // quelques dizaines de ms) : sinon le début de l'animation est perdu.
    property bool slid: false
    Timer { id: slideTimer; interval: 60; onTriggered: root.slid = true }
    // La fenêtre reste affichée le temps de l'animation de fermeture (reveal.closeAnim)
    Timer { id: closeTimer; interval: 1550; onTriggered: root.windowVisible = false }

    // commandes IPC : dans shell.qml (le panneau n'existe que lorsqu'il est ouvert)


    // ── Données (scripts/github/github.sh : gh api graphql, cache 10 min) ────────
    property var v: null                 // viewer GitHub
    property string state: "loading"     // loading · auth · error · ok
    property int year: 0                 // 0 = 12 derniers mois
    readonly property int curYear: new Date().getFullYear()
    onYearChanged: load(false)
    function load(force) {
        dataProc.command = ["bash", Quickshell.shellDir + "/scripts/github/github.sh", String(year)].concat(force ? ["--force"] : [])
        dataProc.running = false; dataProc.running = true
    }
    Process {
        id: dataProc
        stdout: StdioCollector { onStreamFinished: {
            let j = null
            try { j = JSON.parse(text) } catch (e) {}
            if (j && j.auth === false) root.state = "auth"
            else if (!j || !j.data) root.state = root.v ? "ok" : "error"
            else { root.v = j.data.viewer; root.state = "ok"; root.buildDays() }
        } }
    }
    // Connexion : gh auth login dans le terminal choisi, puis relecture
    Process { id: loginProc; command: Config.term("GitHub", ["gh", "auth", "login", "--web", "--git-protocol", "https"]); onExited: root.load(true) }

    readonly property var repos: v ? v.repositories.nodes : []
    readonly property int stars: repos.reduce((a, r) => a + r.stargazerCount, 0)
    readonly property int forks: repos.reduce((a, r) => a + r.forkCount, 0)
    readonly property var pinned: {
        const name = v?.pinnedItems.nodes[0]?.name
        return repos.find(r => r.name === name) || repos.slice().sort((a, b) => b.stargazerCount - a.stargazerCount)[0] || null
    }
    function open(url) { Qt.openUrlExternally(url); Popups.githubOpen = false }

    // ── Calendrier des contributions ──────────────────────────────────────────
    property var days: []                // [{ date, n, w, d }] semaine par semaine
    property int maxN: 1
    property int cur: -1                 // case survolée / choisie au clavier
    function buildDays() {
        const out = []
        v.contributionsCollection.contributionCalendar.weeks.forEach((wk, w) =>
            wk.contributionDays.forEach(c => out.push({ date: c.date, n: c.contributionCount, w: w, d: new Date(c.date + "T12:00:00Z").getUTCDay() })))
        maxN = Math.max(1, ...out.map(c => c.n))
        cur = -1; snake = []; days = out
    }
    function level(n) { return n === 0 ? 0 : Math.min(4, Math.ceil(4 * Math.sqrt(n / maxN))) }   // racine : une grosse journée n'écrase pas les autres
    function moveCur(step) { if (days.length) cur = Math.max(0, Math.min(days.length - 1, (cur < 0 ? days.length - 1 : cur) + step)) }
    function dayLabel(c) {
        return (c.n === 0 ? "Aucune contribution" : c.n + (c.n > 1 ? " contributions" : " contribution")) + " · "
             + new Date(c.date + "T12:00:00Z").toLocaleDateString(Qt.locale("fr_FR"), "dddd d MMMM yyyy")
    }

    // ── Serpent : mange les contributions, case par case, puis tout repousse ───
    property bool snakeOn: true
    property var snake: []               // indices dans days, tête en premier
    readonly property int snakeLen: 6
    function snakeStep() {
        if (!days.length || !grid.count) return
        const at = {}; days.forEach((c, i) => at[c.w * 7 + c.d] = i)
        const head = snake.length ? snake[0] : 0
        const food = i => days[i].n > 0 && !grid.itemAt(i).eaten
        if (!days.some((c, i) => food(i))) { for (let i = 0; i < days.length; i++) grid.itemAt(i).eaten = false; return }
        // plus court chemin (BFS) jusqu'à la contribution la plus proche ; on avance d'une case
        const prev = { [head]: -1 }, q = [head]
        let goal = -1
        while (q.length && goal < 0) {
            const i = q.shift(), c = days[i]
            for (const [dw, dd] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
                const j = at[(c.w + dw) * 7 + c.d + dd]
                if (c.d + dd < 0 || c.d + dd > 6 || j === undefined || j in prev) continue
                prev[j] = i; q.push(j)
                if (food(j)) { goal = j; break }
            }
        }
        let next = goal
        while (next >= 0 && prev[next] !== head) next = prev[next]
        if (next < 0) next = head
        if (food(next)) grid.itemAt(next).eaten = true
        snake = [next].concat(snake).slice(0, snakeLen)
    }
    Timer { interval: 110; repeat: true; running: root.windowVisible && root.snakeOn && root.state === "ok"; onTriggered: root.snakeStep() }

    CachedArt { id: avatar; url: root.v?.avatarUrl ?? "" }

    // Clic à côté = fermer
    MouseArea { anchors.fill: parent; onClicked: Popups.githubOpen = false }

    Item {
        id: sizer
        // Bande pleine hauteur (pour le trait du bord droit) ; le panneau lui-même
        // garde sa taille et reste centré dedans : [bodyY, bodyY + bodyH].
        anchors { top: parent.top; bottom: parent.bottom
                  right: root.onLeft ? undefined : parent.right; left: root.onLeft ? parent.left : undefined }
        width: root.panelWidth
        clip: true
        // Côté gauche : toute la forme (trait du bord, raccords, animation) est retournée en miroir ;
        // le contenu est retourné une 2e fois pour rester lisible.
        transform: Scale { origin.x: sizer.width / 2; xScale: root.onLeft ? -1 : 1 }
        readonly property real bodyH: root.panelHeight + 2 * root.fh
        // Centré sur la hauteur de l'ÉCRAN, pas de la fenêtre : celle-ci vaut 0 un
        // instant à chaque ouverture, ce qui faisait arriver le panneau en diagonale.
        readonly property real bodyY: Math.round(((root.screen?.height ?? height) - bodyH) / 2)

        Item {
            id: keys
            focus: true
            Keys.onEscapePressed: Popups.githubOpen = false
            Keys.onRightPressed:  root.moveCur(7)
            Keys.onLeftPressed:   root.moveCur(-7)
            Keys.onDownPressed:   root.moveCur(1)
            Keys.onUpPressed:     root.moveCur(-1)
            Keys.onPressed: (e) => {
                if (e.key === Qt.Key_F5) root.load(true)
                else if (e.key === Qt.Key_PageUp) root.year = root.year === 0 ? root.curYear : Math.max(2008, root.year - 1)
                else if (e.key === Qt.Key_PageDown && root.year !== 0) root.year = root.year >= root.curYear ? 0 : root.year + 1
                else if (e.key === Qt.Key_Return && root.cur >= 0) root.open(root.v.url + "?tab=overview&from=" + root.days[root.cur].date + "&to=" + root.days[root.cur].date)
            }
        }

        // Ouverture — la forme animée est une vraie PopupShape (trait du bord + raccords
        // creux + corps, d'un seul tracé), donc toujours rattachée au bord comme le panneau fini :
        //   1. le trait du bord droit pousse depuis le centre vers le haut et le bas
        //   2. une demi-sphère naît contre ce trait, déjà raccordée par ses arrondis creux
        //   3. elle s'étire à la verticale, moitié vers le haut, moitié vers le bas
        //   4. elle s'élargit vers la gauche jusqu'aux dimensions exactes du panneau,
        //      puis le contenu apparaît ; le vrai panneau (identique) prend le relais
        // Fermeture : le même chemin à l'envers, jusqu'au trait qui se rétracte au centre.
        //
        // morphFill (dessous) : fond de la forme, raccords compris
        // reveal (milieu)     : découpe le vrai panneau + son contenu à la taille du corps
        // morphLine (dessus)  : bordure en dégradé de la forme
        component MorphShape: PopupShape {
            x: root.panelWidth - Math.max(reveal.rw, 2)
            width: Math.max(reveal.rw, 2)
            y: reveal.cy - reveal.lineH / 2
            height: Math.max(reveal.lineH, 1)
            attachedEdge: "right-full"
            bodyY:      reveal.cy - reveal.rh / 2 - flareHeight - y
            bodyHeight: reveal.rh + 2 * flareHeight
            // le corps doit loger l'arrondi ET le raccord : rayon ≤ largeur − raccord
            flareWidth:  Math.min(root.fw * reveal.flare, width)
            radius:      Math.max(0, Math.min(reveal.mr, reveal.rh / 2, reveal.rw - flareWidth))
            flareHeight: root.fh * reveal.flare
            opacity: reveal.lineOp
            visible: opacity > 0.01 && reveal.lineH > 0.5
        }
        MorphShape {
            id: morphFill
            color: Appearance.background
        }

        ClippingRectangle {
            id: reveal
            readonly property real cy: sizer.bodyY + sizer.bodyH / 2
            readonly property real dot: 34
            // Hauteur de l'ÉCRAN : la fenêtre vaut 0 un instant à l'ouverture (cf. sizer.bodyY)
            readonly property real fullH: root.screen?.height ?? sizer.height
            // Corps du panneau sans ses raccords : le déroulé s'arrête là
            readonly property real bodyH: root.panelHeight
            // état de départ = fermé (le panneau est créé à l'ouverture) ; finish() pose l'état final
            property real rw: 0                     // largeur du corps, comptée depuis le bord droit
            property real rh: 0                     // hauteur du corps
            property real mr: 0                     // rayon des coins de gauche
            property real flare: 0                  // taille des raccords creux (0 → 1)
            property real content: 0
            property real lineH: 0                  // longueur du trait du bord droit
            property real lineOp: 1                 // opacité de la forme animée (0 = vrai panneau)
            property bool done: false               // animation finie : plus de découpe
            // État final (aussi appliqué si l'animation est interrompue)
            function finish() {
                rw = Qt.binding(() => root.panelWidth); rh = Qt.binding(() => bodyH)
                mr = Appearance.cornerRadius; flare = 1; content = 1
                lineH = Qt.binding(() => fullH); done = true
            }
            // pendant l'animation : découpe au corps (le côté droit dépasse, hors écran) ;
            // ensuite : toute la bande, pour laisser voir les raccords du vrai panneau
            x: done ? 0 : root.panelWidth - rw
            y: done ? 0 : cy - rh / 2
            width: done ? root.panelWidth : rw + mr
            height: done ? fullH : rh
            radius: done ? 0 : Math.min(mr, rh / 2)
            color: "transparent"

            Connections {
                target: root
                function onSlidChanged() {
                    if (root.slid) { closeAnim.stop(); openAnim.restart() }
                    else { openAnim.stop(); closeAnim.restart() }
                }
            }
            SequentialAnimation {
                id: openAnim
                ScriptAction { script: {
                    reveal.done = false
                    reveal.rw = 0; reveal.rh = 0; reveal.mr = 0; reveal.flare = 0; reveal.content = 0
                    reveal.lineH = 0; reveal.lineOp = 1
                } }
                // 1. le trait du bord pousse depuis le centre
                NumberAnimation { target: reveal; property: "lineH"; to: reveal.fullH; duration: Appearance.dur(420); easing.type: Easing.OutCubic }
                // 2. la demi-sphère naît, raccordée au trait
                ParallelAnimation {
                    NumberAnimation { target: reveal; property: "rw"; to: reveal.dot + root.fw; duration: Appearance.dur(340); easing.type: Easing.OutBack; easing.overshoot: 1.6 }
                    NumberAnimation { target: reveal; property: "rh"; to: reveal.dot * 2; duration: Appearance.dur(340); easing.type: Easing.OutBack; easing.overshoot: 1.6 }
                    NumberAnimation { target: reveal; property: "mr"; to: reveal.dot; duration: Appearance.dur(340); easing.type: Easing.OutBack; easing.overshoot: 1.6 }
                    NumberAnimation { target: reveal; property: "flare"; to: 1; duration: Appearance.dur(340); easing.type: Easing.OutCubic }
                }
                // 3. déroulé vertical, centré (50 % en haut, 50 % en bas)
                NumberAnimation { target: reveal; property: "rh"; to: reveal.bodyH; duration: Appearance.dur(480); easing.type: Easing.OutCubic }
                // 4. élargissement vers la gauche, coins qui prennent le rayon du panneau
                ParallelAnimation {
                    NumberAnimation { target: reveal; property: "rw"; to: root.panelWidth; duration: Appearance.dur(460); easing.type: Easing.OutCubic }
                    NumberAnimation { target: reveal; property: "mr"; to: Appearance.cornerRadius; duration: Appearance.dur(460); easing.type: Easing.InOutCubic }
                    SequentialAnimation {
                        PauseAnimation { duration: Appearance.dur(200) }
                        NumberAnimation { target: reveal; property: "content"; to: 1; duration: Appearance.dur(340); easing.type: Easing.OutCubic }
                    }
                }
                ScriptAction { script: reveal.finish() }
                // le vrai panneau, identique, prend le relais de la forme animée
                NumberAnimation { target: reveal; property: "lineOp"; to: 0; duration: Appearance.dur(220) }
            }
            // Fermeture : le chemin inverse
            SequentialAnimation {
                id: closeAnim
                ScriptAction { script: {
                    reveal.lineOp = 1; reveal.rw = root.panelWidth; reveal.rh = reveal.bodyH
                    reveal.mr = Appearance.cornerRadius; reveal.flare = 1; reveal.lineH = reveal.fullH
                    reveal.done = false
                } }
                NumberAnimation { target: reveal; property: "content"; to: 0; duration: Appearance.dur(180); easing.type: Easing.InCubic }
                // 4⁻¹. resserrement vers le bord, coins qui s'arrondissent en demi-sphère
                ParallelAnimation {
                    NumberAnimation { target: reveal; property: "rw"; to: reveal.dot + root.fw; duration: Appearance.dur(360); easing.type: Easing.InOutCubic }
                    NumberAnimation { target: reveal; property: "mr"; to: reveal.dot; duration: Appearance.dur(360); easing.type: Easing.OutCubic }
                }
                // 3⁻¹. la bande se replie en demi-sphère
                NumberAnimation { target: reveal; property: "rh"; to: reveal.dot * 2; duration: Appearance.dur(380); easing.type: Easing.InOutCubic }
                // 2⁻¹. la demi-sphère rentre dans le trait
                ParallelAnimation {
                    NumberAnimation { target: reveal; property: "rw"; to: 0; duration: Appearance.dur(260); easing.type: Easing.InBack; easing.overshoot: 1.4 }
                    NumberAnimation { target: reveal; property: "rh"; to: 0; duration: Appearance.dur(260); easing.type: Easing.InCubic }
                    NumberAnimation { target: reveal; property: "mr"; to: 0; duration: Appearance.dur(260); easing.type: Easing.InCubic }
                    NumberAnimation { target: reveal; property: "flare"; to: 0; duration: Appearance.dur(260); easing.type: Easing.InCubic }
                }
                // 1⁻¹. le trait se rétracte vers le centre
                NumberAnimation { target: reveal; property: "lineH"; to: 0; duration: Appearance.dur(300); easing.type: Easing.InCubic }
            }

        // Corps du panneau, pleine taille, recalé sous la zone révélée
        Item {
            x: -reveal.x
            y: -reveal.y
            width: root.panelWidth
            height: reveal.fullH

            // Absorbe les clics sur le panneau seulement (au-dessus/en dessous,
            // un clic ferme comme partout ailleurs).
            MouseArea { y: sizer.bodyY; width: parent.width; height: sizer.bodyH }

            PopupShape {
                anchors.fill: parent
                attachedEdge: "right-full"
                bodyY:        sizer.bodyY
                bodyHeight:   sizer.bodyH
                color:        Appearance.background
                radius:       Appearance.cornerRadius
                flareWidth:   root.fw
                flareHeight:  root.fh
                borderColor:    Appearance.outline
                // masquée pendant l'animation : le contour animé la dessine à la même place,
                // elle ne revient qu'à la fin (une seule ligne visible à tout moment)
                borderWidth:    reveal.content >= 0.999 ? 2 : 0
                borderAnimated: root.windowVisible && Appearance.animationsEnabled
            }

            ColumnLayout {
                x: 22; width: parent.width - 44
                y: sizer.bodyY + root.fh + 18 + (1 - reveal.content) * 10
                transform: Scale { origin.x: (root.panelWidth - 44) / 2; xScale: root.onLeft ? -1 : 1 }
                opacity: reveal.content
                height: root.panelHeight - 36
                spacing: 14
                // ── En-tête ───────────────────────────────────────────────────
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Text {
                        text: "\u{F09B}"
                        font.family: Appearance.font.family; font.pixelSize: 26
                        color: Appearance.colors.accent
                    }
                    Text {
                        Layout.fillWidth: true
                        text: "GitHub"
                        font.family: Appearance.font.family; font.pixelSize: 19; font.weight: Font.Bold
                        color: Appearance.colors.fg
                    }
                    IconBtn { glyph: "󰑐"; enabled: !dataProc.running; onTap: root.load(true) }
                    IconBtn { glyph: "󰏌"; visible: root.v !== null; onTap: root.open(root.v.url) }
                    IconBtn { glyph: "󰅖"; onTap: Popups.githubOpen = false }
                }

                // ── Pas connecté / chargement / erreur ────────────────────────
                Item {
                    visible: root.state !== "ok"
                    Layout.fillWidth: true; Layout.fillHeight: true
                    Column {
                        anchors.centerIn: parent
                        spacing: 16
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "\u{F09B}"; font.family: Appearance.font.family; font.pixelSize: 90
                            color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.15)
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: root.state === "auth" ? "GitHub n'est pas connecté"
                                : root.state === "error" ? "GitHub injoignable" : "Chargement…"
                            font.family: Appearance.font.family; font.pixelSize: 16
                            color: Appearance.colors.dim
                        }
                        Rectangle {
                            visible: root.state === "auth" || root.state === "error"
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: loginTxt.implicitWidth + 44; height: 46; radius: 23
                            color: Appearance.colors.accent
                            Text {
                                id: loginTxt
                                anchors.centerIn: parent; text: root.state === "auth" ? "Se connecter" : "Réessayer"
                                font.family: Appearance.font.family; font.pixelSize: 15; font.weight: Font.Bold
                                color: Appearance.textOn(Appearance.colors.accent)
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: root.state === "auth" ? (loginProc.running = true) : root.load(true)
                            }
                        }
                    }
                }

                // ── Profil ────────────────────────────────────────────────────
                Card {
                    visible: root.state === "ok"
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 14
                        ClippingRectangle {
                            implicitWidth: 64; implicitHeight: 64; radius: 32
                            color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.08)
                            border.width: 2; border.color: Appearance.colors.accent
                            Image { anchors.fill: parent; anchors.margins: 3; source: avatar.local; sourceSize.width: 128; fillMode: Image.PreserveAspectCrop; asynchronous: true }
                        }
                        Column {
                            Layout.fillWidth: true
                            spacing: 2
                            Text { width: parent.width; text: root.v?.name || root.v?.login || ""; elide: Text.ElideRight
                                   font.family: Appearance.font.family; font.pixelSize: 18; font.weight: Font.Bold; color: Appearance.colors.fg }
                            Text { text: "@" + (root.v?.login ?? "") + "  ·  " + (root.v?.followers.totalCount ?? 0) + " abonnés"
                                   font.family: Appearance.font.family; font.pixelSize: 13; color: Appearance.colors.dim }
                            Text { width: parent.width; visible: text !== ""; text: root.v?.bio ?? ""; wrapMode: Text.WordWrap; maximumLineCount: 2
                                   font.family: Appearance.font.family; font.pixelSize: 13; font.italic: true; color: Appearance.colors.fg }
                        }
                    }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 4; columnSpacing: 8
                        Stat { glyph: "󰜘"; value: root.v?.contributionsCollection.totalCommitContributions ?? 0; label: "Commits" }
                        Stat { glyph: "󰓎"; value: root.stars; label: "Étoiles" }
                        Stat { glyph: "󰳏"; value: root.v?.repositories.totalCount ?? 0; label: "Dépôts" }
                        Stat { glyph: "󰓁"; value: root.forks; label: "Forks" }
                    }
                }

                // ── Contributions (navigables, serpent) ───────────────────────
                Card {
                    visible: root.state === "ok"
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text { text: "Contributions"; Layout.fillWidth: true
                               font.family: Appearance.font.family; font.pixelSize: 15; font.weight: Font.Bold; color: Appearance.colors.fg }
                        IconBtn { glyph: "\u{F150E}"; size: 30; on: root.snakeOn; onTap: root.snakeOn = !root.snakeOn }
                        IconBtn { glyph: "󰅁"; size: 30; enabled: root.year === 0 || root.year > 2008
                                  onTap: root.year = root.year === 0 ? root.curYear : root.year - 1 }
                        Text { Layout.preferredWidth: 110; horizontalAlignment: Text.AlignHCenter
                               text: root.year === 0 ? "12 derniers mois" : root.year
                               font.family: Appearance.font.family; font.pixelSize: 13; color: Appearance.colors.dim }
                        IconBtn { glyph: "󰅂"; size: 30; enabled: root.year !== 0
                                  onTap: root.year = root.year >= root.curYear ? 0 : root.year + 1 }
                    }
                    Item {
                        id: cal
                        Layout.fillWidth: true
                        readonly property real pitch: width / 53
                        implicitHeight: pitch * 7
                        Repeater {
                            id: grid
                            model: root.days
                            Rectangle {
                                required property var modelData
                                required property int index
                                property bool eaten: false
                                readonly property int lv: eaten ? 0 : root.level(modelData.n)
                                x: modelData.w * cal.pitch; y: modelData.d * cal.pitch
                                width: cal.pitch - 2; height: width; radius: 2
                                color: lv === 0 ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.07)
                                                : ColorUtils.applyAlpha(Appearance.colors.accent, [0.3, 0.5, 0.75, 1][lv - 1])
                                border.width: root.cur === index ? 1.5 : 0
                                border.color: Appearance.colors.fg
                                Behavior on color { ColorAnimation { duration: Appearance.dur(400) } }
                                HoverHandler { onHoveredChanged: if (hovered) root.cur = index }
                                // clic = l'activité de ce jour-là sur GitHub
                                TapHandler { onTapped: root.open(root.v.url + "?tab=overview&from=" + modelData.date + "&to=" + modelData.date) }
                            }
                        }
                        Repeater {
                            model: root.snakeLen
                            Rectangle {
                                required property int index
                                readonly property var c: index < root.snake.length ? root.days[root.snake[index]] : null
                                visible: c !== null && c !== undefined
                                x: (c?.w ?? 0) * cal.pitch; y: (c?.d ?? 0) * cal.pitch
                                width: cal.pitch - 2; height: width; radius: index === 0 ? width / 2 : 2
                                color: index === 0 ? Appearance.colors.fg : Appearance.colors.accent
                                opacity: 1 - index * 0.13
                                Behavior on x { NumberAnimation { duration: 110 } }
                                Behavior on y { NumberAnimation { duration: 110 } }
                            }
                        }
                    }
                    RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Text {
                        Layout.fillWidth: true; elide: Text.ElideRight
                        text: root.cur >= 0 && root.days[root.cur] ? root.dayLabel(root.days[root.cur])
                            : (root.v?.contributionsCollection.contributionCalendar.totalContributions ?? 0) + " contributions · ←→↑↓ pour parcourir"
                        font.family: Appearance.font.family; font.pixelSize: 12; color: Appearance.colors.dim
                    }
                    Text { text: "Moins"; font.family: Appearance.font.family; font.pixelSize: 11; color: Appearance.colors.dim }
                    Repeater {
                        model: 5
                        Rectangle {
                            required property int index
                            width: 10; height: 10; radius: 2
                            color: index === 0 ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.07)
                                               : ColorUtils.applyAlpha(Appearance.colors.accent, [0.3, 0.5, 0.75, 1][index - 1])
                        }
                    }
                    Text { text: "Plus"; font.family: Appearance.font.family; font.pixelSize: 11; color: Appearance.colors.dim }
                    }
                }

                // ── Dépôt épinglé + récents ───────────────────────────────────
                Card {
                    visible: root.state === "ok"
                    Repeater {
                        model: root.pinned ? [root.pinned].concat(root.repos.filter(r => r !== root.pinned).slice(0, 4)) : []
                        Rectangle {
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            implicitHeight: repoCol.implicitHeight + 16; radius: 12
                            color: repoHov.hovered ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.08)
                                 : index === 0 ? ColorUtils.applyAlpha(Appearance.colors.accent, 0.10) : "transparent"
                            Column {
                                id: repoCol
                                x: 10; y: 8; width: parent.width - 20
                                spacing: 3
                                RowLayout {
                                    width: parent.width
                                    spacing: 8
                                    Text { text: index === 0 ? "󰐃" : modelData.isPrivate ? "󰌾" : "󰳏"
                                           font.family: Appearance.font.family; font.pixelSize: 14; color: Appearance.colors.accent }
                                    Text { Layout.fillWidth: true; text: modelData.name; elide: Text.ElideRight
                                           font.family: Appearance.font.family; font.pixelSize: 14; font.weight: Font.Bold; color: Appearance.colors.fg }
                                    Text { text: (modelData.primaryLanguage?.name ?? "") + "   󰓎 " + modelData.stargazerCount + "   󰓁 " + modelData.forkCount
                                           font.family: Appearance.font.family; font.pixelSize: 12; color: Appearance.colors.dim }
                                }
                                Text { width: parent.width; visible: index === 0 && text !== ""; text: modelData.description ?? ""
                                       wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                                       font.family: Appearance.font.family; font.pixelSize: 12; color: Appearance.colors.dim }
                            }
                            HoverHandler { id: repoHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: root.open(modelData.url) }
                        }
                    }
                }

                Item { Layout.fillHeight: true }
            }
        }
        }

        // Bordure de la forme animée (trait du bord + raccords + corps, un seul tracé),
        // en dégradé animé comme celle du panneau fini
        MorphShape {
            id: morphLine
            color: "transparent"
            borderColor: Appearance.outline
            borderWidth: 2
            borderAnimated: Appearance.animationsEnabled && visible
        }
    }

    // ── Carte (fond léger, contenu en colonne) ────────────────────────────────
    component Card: Rectangle {
        default property alias content: col.data
        Layout.fillWidth: true
        implicitHeight: col.implicitHeight + 28
        radius: 16
        color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.04)
        border.width: 1; border.color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.07)
        ColumnLayout { id: col; x: 14; y: 14; width: parent.width - 28; spacing: 12 }
    }

    // ── Chiffre clé ───────────────────────────────────────────────────────────
    component Stat: Column {
        property string glyph
        property int value
        property string label
        Layout.fillWidth: true
        spacing: 2
        Row {
            spacing: 7
            Text { text: parent.parent.glyph; font.family: Appearance.font.family; font.pixelSize: 17; color: Appearance.colors.accent }
            Text { text: parent.parent.value; font.family: Appearance.font.family; font.pixelSize: 17; font.weight: Font.Bold; color: Appearance.colors.fg }
        }
        Text { text: parent.label; font.family: Appearance.font.family; font.pixelSize: 12; color: Appearance.colors.dim }
    }

    // ── Bouton rond ───────────────────────────────────────────────────────────
    component IconBtn: Rectangle {
        id: btn
        property string glyph
        property int size: 40
        property bool on: false
        property bool primary: false
        signal tap()
        implicitWidth: size; implicitHeight: size; radius: size / 2
        opacity: enabled ? 1 : 0.35
        color: primary ? Appearance.colors.accent
             : hov.hovered ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.14)
             : on ? ColorUtils.applyAlpha(Appearance.colors.accent, 0.25) : "transparent"
        Behavior on color { ColorAnimation { duration: Appearance.dur(120) } }
        Text {
            anchors.centerIn: parent; text: btn.glyph
            font.family: Appearance.font.family; font.pixelSize: btn.size * 0.5
            color: btn.primary ? Appearance.textOn(Appearance.colors.accent)
                 : btn.on ? Appearance.colors.accent : Appearance.colors.fg
        }
        HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
        MouseArea { anchors.fill: parent; onClicked: btn.tap() }
    }
}
