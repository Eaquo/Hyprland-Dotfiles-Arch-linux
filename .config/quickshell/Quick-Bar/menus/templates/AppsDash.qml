import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import qs.components
import qs.core
import qs.core.functions
import qs.services
import qs.pages.home

// AppsDash — disposition « Tableau » du lanceur (Apps.qml, [menu] apps_layout = "tableau").
// Sans recherche : un tableau de bord en blocs (dernier jeu, épinglés, lecture, fichiers récents, espaces,
// système) ; les blocs naissent en pilules et se déplient du centre vers les bords. ←→ parcourent les épinglés.
// Dès qu'on tape : le tableau se floute, les résultats se déroulent par-dessus. « =12*7 » calcule (Entrée copie).
// Données : scripts/apps/dash.py (dernier jeu Steam + fichiers récents), SysData, Updates, Mpris, Cava, Hyprland.
Item {
    id: d
    required property var tpl                     // le template Apps
    readonly property var menu: tpl.menu
    readonly property bool searching: menu.query.trim() !== ""
    readonly property bool calc: menu.query.trim().startsWith("=")
    readonly property string calcVal: {
        const e = menu.query.trim().slice(1)
        if (!/^[\d\s+\-*/%.()]+$/.test(e) || !/\d\s*\)?\s*$/.test(e)) return ""
        try { const v = Function("return (" + e + ")")(); return isFinite(v) ? String(Math.round(v * 1e10) / 1e10) : "" } catch (x) { return "" }
    }
    readonly property color glow: menu.glow

    // ── données ───────────────────────────────────────────────────────────────
    property var games: []                        // 5 derniers jeux (molette sur le bloc jeu)
    property int gameIdx: 0
    readonly property var game: games[gameIdx] || null
    property real swap: 1
    // couleur du jeu affiché (la plus vive de sa bannière, scripts/game/game_art.sh) : bordure et halo du bloc
    property color gameCol: game && game.colors && game.colors.length ? game.colors[0] : glow

    // nom d'icône → fichier en couleurs d'origine (dash.py --icons), mis en cache (icônes des espaces de travail)
    property var iconFiles: ({})
    property var _iconWant: []
    function iconFile(name) {
        if (!name) return ""
        if (name.startsWith("/")) return "file://" + name
        if (!(name in iconFiles)) { Qt.callLater(d.wantIcon, name); return "" }   // différé : pas de modification pendant une liaison
        return iconFiles[name] ? "file://" + iconFiles[name] : ""
    }
    function wantIcon(name) { if (!(name in iconFiles) && _iconWant.indexOf(name) < 0) { _iconWant = _iconWant.concat([name]); iconT.restart() } }
    Timer {
        id: iconT; interval: 30
        onTriggered: { iconProc.command = ["python3", "-I", Quickshell.shellDir + "/scripts/apps/dash.py", "--icons"].concat(d._iconWant); d._iconWant = []; iconProc.running = true }
    }
    Process {
        id: iconProc
        stdout: StdioCollector { onStreamFinished: { try { d.iconFiles = Object.assign({}, d.iconFiles, JSON.parse(text)) } catch (e) {} } }
    }
    onGameIdxChanged: gameSwap.restart()
    NumberAnimation { id: gameSwap; target: d; property: "swap"; from: 0; to: 1; duration: Appearance.dur(420); easing.type: Easing.OutCubic }
    property int fileOff: 0                       // fichiers récents : défilement à la molette
    property int sysPage: 0                       // système : CPU/RAM → températures → réseau → disques
    property int pinPage: 0                       // épinglés : pages de 8
    readonly property int pinPages: Math.ceil(tpl.pins.length / 8)
    Connections { target: d.menu; function onCurChanged() { if (!d.searching && d.menu.cur < d.tpl.pins.length) d.pinPage = Math.floor(d.menu.cur / 8) } }
    property real volFlash: 0                     // lecteur : affichage bref du volume
    // molette : un cran (120) = un pas ; les pavés tactiles envoient de petits deltas, cumulés
    property var _acc: ({})
    function wheelSteps(key, e) {
        const a = (d._acc[key] || 0) + e.angleDelta.y
        const n = Math.trunc(a / 120)
        d._acc[key] = a - n * 120
        return -n                                 // molette vers le bas = élément suivant
    }
    property var files: []
    Process {
        running: true
        command: ["python3", "-I", Quickshell.shellDir + "/scripts/apps/dash.py"]
        stdout: StdioCollector { onStreamFinished: { try { const j = JSON.parse(text); d.games = j.games || (j.game ? [j.game] : []); d.files = j.files || [] } catch (e) {} } }
    }
    Component.onCompleted: SysData.want("appsdash", true)
    Component.onDestruction: SysData.want("appsdash", false)
    readonly property var player: Mpris.players.values.find(p => p.playbackState === MprisPlaybackState.Playing)
                               || Mpris.players.values.find(p => (p.identity || "").toLowerCase() === "spotify") || Mpris.players.values[0] || null
    CachedArt { id: art; url: d.player?.trackArtUrl ?? "" }
    SystemClock { id: clock; precision: SystemClock.Minutes }
    function run(argv) { Quickshell.execDetached(argv); menu.finish(1, "") }

    // ── ouverture : pilules qui se déplient du centre vers les bords ───────────
    property real unfold: 0
    NumberAnimation on unfold { from: 0; to: 1; duration: Appearance.dur(1100); running: true }
    function blockT(b) {                          // avancement propre à un bloc, retardé selon sa distance au centre
        const cx = b.x + b.width / 2 - grid.width / 2, cy = b.y + b.height / 2 - grid.height / 2
        const delay = Math.min(0.45, Math.hypot(cx, cy) / Math.max(1, grid.width) * 0.7)
        return Math.max(0, Math.min(1, (d.unfold - delay) / 0.55))
    }

    // ═════ Tableau ═════
    // halo léger autour de chaque cadre, à sa couleur (derrière la grille, à sa position), qui respire doucement
    QtObject { id: glowPulse; property real p: 0 }
    SequentialAnimation {
        running: Appearance.animationsEnabled; loops: Animation.Infinite
        NumberAnimation { target: glowPulse; property: "p"; from: 0; to: 1; duration: 2600; easing.type: Easing.InOutSine }
        NumberAnimation { target: glowPulse; property: "p"; from: 1; to: 0; duration: 2600; easing.type: Easing.InOutSine }
    }
    RectangularShadow {
        x: gameBlk.x; y: gameBlk.y; width: gameBlk.width; height: gameBlk.height
        radius: gameBlk.radius
        blur: 36; spread: 2
        color: ColorUtils.applyAlpha(d.gameCol, 0.55)
        opacity: grid.opacity * gameBlk.opacity * (0.75 + 0.25 * glowPulse.p)
        visible: d.game !== null
    }
    GridLayout {
        id: grid
        anchors.fill: parent
        columns: 8; rowSpacing: 12; columnSpacing: 12
        opacity: d.searching ? 0.0 : 1
        // masqué pendant la recherche : retiré de l'affichage une fois le fondu fini (un HoverHandler réagit même
        // sur un élément désactivé — les épinglés cachés sous la fiche changeaient la sélection)
        enabled: !d.searching
        visible: opacity > 0.01
        scale: d.searching ? 0.97 : 1
        layer.enabled: d.searching || opacity < 1
        layer.effect: MultiEffect { blurEnabled: true; blur: d.searching ? 0.8 : 0; blurMax: 32 }
        Behavior on opacity { NumberAnimation { duration: Appearance.dur(260) } }
        Behavior on scale { NumberAnimation { duration: Appearance.dur(300); easing.type: Easing.OutCubic } }

        // ── Derniers jeux (molette : les 5 derniers) ──
        Block {
            id: gameBlk
            tint: d.gameCol
            cs: 3; rs: 2
            MouseArea {      // molette seulement (un WheelHandler ne recevait rien ici) ; clics et survol passent
                anchors.fill: parent; acceptedButtons: Qt.NoButton; z: 50
                onWheel: (e) => { const n = d.wheelSteps("game", e); if (n && d.games.length)
                                      d.gameIdx = ((d.gameIdx + n) % d.games.length + d.games.length) % d.games.length }
            }
            // changement de jeu : la bannière apparaît en fondu, le logo et le texte glissent
            ClippingRectangle {
                anchors.fill: parent; radius: parent.radius; color: "transparent"
                Image {
                    id: hero
                    width: parent.width * 1.08; height: parent.height * 1.08
                    x: -parent.width * 0.04; y: -parent.height * 0.04
                    source: d.game && d.game.hero ? "file://" + d.game.hero : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true
                    sourceSize.width: 1400
                    opacity: 0.25 + 0.75 * d.swap
                    // zoom lent (Ken Burns)
                    SequentialAnimation on scale { loops: Animation.Infinite; running: Appearance.animationsEnabled
                        NumberAnimation { from: 1; to: 1.06; duration: 14000; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 1.06; to: 1; duration: 14000; easing.type: Easing.InOutSine } }
                }
                Rectangle { anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.5) }
                        GradientStop { position: 0.45; color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.15) }
                        GradientStop { position: 1.0; color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.95) } } }
            }
            Row {
                x: 20; y: 18; spacing: 8
                Tag { text: !d.game ? "Aucun jeu récent" : d.gameIdx === 0 ? "Reprendre" : "Récent" }
                Tag { text: "Steam"; visible: d.game !== null }
            }
            // position dans les derniers jeux (molette)
            Row {
                anchors { right: parent.right; top: parent.top; rightMargin: 22; topMargin: 27 }
                spacing: 6; visible: d.games.length > 1
                Repeater {
                    model: d.games.length
                    Rectangle {
                        required property int index
                        width: index === d.gameIdx ? 18 : 7; height: 7; radius: 3.5
                        color: index === d.gameIdx ? d.gameCol : ColorUtils.applyAlpha(Appearance.colors.fg, 0.35)
                        Behavior on width { NumberAnimation { duration: Appearance.dur(200); easing.type: Easing.OutCubic } }
                        TapHandler { onTapped: d.gameIdx = index }
                    }
                }
            }
            Image {
                x: 22; anchors.bottom: gMeta.top; anchors.bottomMargin: 16
                width: Math.min(parent.width * 0.5, 360); height: 110; fillMode: Image.PreserveAspectFit; horizontalAlignment: Image.AlignLeft
                source: d.game && d.game.logo ? "file://" + d.game.logo : ""; asynchronous: true; sourceSize.width: 720
                visible: status === Image.Ready
                opacity: d.swap; transform: Translate { x: (1 - d.swap) * 40 }
            }
            Text {
                x: 22; anchors.bottom: gMeta.top; anchors.bottomMargin: 18; width: parent.width - 44
                visible: d.game && !d.game.logo; text: d.game ? d.game.name : ""; elide: Text.ElideRight
                opacity: d.swap; transform: Translate { x: (1 - d.swap) * 40 }
                font.family: Appearance.font.family; font.pixelSize: 30; font.weight: Font.Bold; color: Appearance.colors.fg
            }
            RowLayout {
                id: gMeta
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 20 }
                Text { Layout.fillWidth: true
                       text: d.game ? "Dernière partie " + d.game.last + (d.game.playtime ? "  ·  " + d.game.playtime + " de jeu" : "") : ""
                       font.family: Appearance.font.family; font.pixelSize: 13; color: Appearance.colors.fg; elide: Text.ElideRight }
                Rectangle {
                    visible: d.game !== null
                    implicitWidth: playTxt.implicitWidth + 36; implicitHeight: 44; radius: 22
                    color: d.gameCol
                    Text { id: playTxt; anchors.centerIn: parent; text: "󰐊  Jouer"; font.family: Appearance.font.family; font.pixelSize: 15; font.weight: Font.Bold
                           color: Appearance.textOn(d.gameCol) }
                    // halo qui pulse
                    Rectangle { anchors.centerIn: parent; width: parent.width + pulse.p * 26; height: parent.height + pulse.p * 26; radius: height / 2
                                color: "transparent"; border.width: 2; border.color: ColorUtils.applyAlpha(d.gameCol, 0.5 * (1 - pulse.p)) }
                    QtObject { id: pulse; property real p: 0 }
                    NumberAnimation { target: pulse; property: "p"; from: 0; to: 1; duration: 2200; loops: Animation.Infinite; running: Appearance.animationsEnabled }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: d.run(["xdg-open", d.game.launch]) }
                }
            }
        }

        // ── Épinglés (←→ au clavier · Ctrl+P / clic droit : épingler · Ctrl+←→ : déplacer) ──
        Block {
            cs: 3
            Label { text: "Épinglés" + (d.pinPages > 1 ? "  ·  " + (d.pinPage + 1) + " / " + d.pinPages : "") + "   ·   clic droit : lien" }
            MouseArea {      // clic droit sur une zone vide des épinglés : nouveau lien (commande)
                anchors.fill: parent; acceptedButtons: Qt.RightButton; z: -1
                onClicked: d.openLink(null)
            }
            MouseArea {      // molette seulement (un WheelHandler ne recevait rien ici) ; clics et survol passent
                anchors.fill: parent; acceptedButtons: Qt.NoButton; z: 50
                onWheel: (e) => { const n = d.wheelSteps("pins", e); if (!n || d.pinPages < 2) return
                                  d.pinPage = Math.max(0, Math.min(d.pinPages - 1, d.pinPage + n)); d.menu.cur = d.pinPage * 8 }
            }
            Grid {
                id: pinGrid
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; top: parent.top; margins: 14; topMargin: 40 }
                columns: 4; rowSpacing: 4; columnSpacing: 4
                readonly property real cw: (width - 12) / 4
                Repeater {
                    model: d.tpl.pins.slice(d.pinPage * 8, d.pinPage * 8 + 8)
                    delegate: Item {
                        id: pin
                        required property var modelData
                        required property int index
                        readonly property int gi: d.pinPage * 8 + index       // rang dans tous les épinglés
                        readonly property bool on: !d.searching && d.menu.cur === gi
                        readonly property bool running: Hyprland.toplevels.values.some(t => {
                            const c = (t.lastIpcObject?.class || "").toLowerCase(), id = (pin.modelData.entry?.id || "").toLowerCase()
                            return c !== "" && (id.indexOf(c) >= 0 || c.indexOf(id.split(".").pop()) >= 0)
                        })
                        width: pinGrid.cw; height: (pinGrid.height - 4) / 2
                        Rectangle { anchors.fill: parent; radius: 14; color: pin.on ? ColorUtils.applyAlpha(d.glow, 0.16) : hov.hovered ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.05) : "transparent"
                                    border.width: pin.on ? 2 : 0; border.color: d.glow
                                    Behavior on color { ColorAnimation { duration: Appearance.dur(140) } } }
                        Column {
                            anchors.centerIn: parent; spacing: 6
                            Text { anchors.horizontalCenter: parent.horizontalCenter; visible: !pin.modelData.icon; height: 44; verticalAlignment: Text.AlignVCenter
                                   text: pin.modelData.glyph || "󰆍"; font.family: Appearance.font.family; font.pixelSize: 34; color: d.glow }
                            Image { anchors.horizontalCenter: parent.horizontalCenter; width: 44; height: 44; sourceSize: Qt.size(96, 96)
                                    visible: !!pin.modelData.icon
                                    source: d.menu.iconSrc(pin.modelData.icon); asynchronous: true
                                    scale: pin.on ? 1.14 : 1; Behavior on scale { NumberAnimation { duration: Appearance.dur(200); easing.type: Easing.OutBack } } }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; width: pinGrid.cw - 10; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                                   text: pin.modelData.t; font.family: Appearance.font.family; font.pixelSize: 12; color: pin.on ? d.glow : Appearance.colors.fg }
                        }
                        Rectangle { visible: pin.running; width: 6; height: 6; radius: 3; color: d.glow
                                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 3 } }
                        HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered && !d.searching) d.tpl.hover(pin.gi) }
                        TapHandler { onTapped: d.menu.choose(pin.gi) }
                        TapHandler { acceptedButtons: Qt.RightButton; onTapped: d.openLink(pin.modelData) }
                    }
                }
            }
        }

        // ── Colonne de droite : réglages rapides (pages/home/QuickSettings.qml) + lecteur compact ──
        Block {
            cs: 2; rs: 2
            color: "transparent"; border.width: 0
            ColumnLayout {
                anchors.fill: parent; spacing: 12
                QuickSettings { Layout.fillWidth: true; Layout.fillHeight: true }
                Rectangle {
                    id: playerCard
                    Layout.fillWidth: true; Layout.preferredHeight: 124
                    // molette : volume du lecteur (flux PipeWire de l'appli) · Maj + molette : piste précédente / suivante
                    readonly property var streams: d.player ? Mixer.streamsOf((d.player.identity || "").toLowerCase()) : []
                    readonly property real vol: streams.length ? streams[0].audio.volume : (d.player?.volume ?? 0)
                    MouseArea {      // molette seulement (un WheelHandler ne recevait rien ici) ; clics et survol passent
                anchors.fill: parent; acceptedButtons: Qt.NoButton; z: 50
                        onWheel: (e) => {
                            const n = d.wheelSteps("vol", e); if (!n || !d.player) return
                            if (e.modifiers & Qt.ShiftModifier) { n > 0 ? d.player.next() : d.player.previous(); return }
                            const v = Math.max(0, Math.min(1, playerCard.vol - n * 0.05))
                            if (playerCard.streams.length) Mixer.setVolume(playerCard.streams, v); else d.player.volume = v
                            d.volFlash = 1; volHide.restart()
                        }
                    }
                    Timer { id: volHide; interval: 900; onTriggered: d.volFlash = 0 }
                    Rectangle {          // volume affiché brièvement
                        z: 5; anchors { right: parent.right; top: parent.top; margins: 10 }
                        width: volTxt.implicitWidth + 18; height: 24; radius: 12
                        color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.85)
                        opacity: d.volFlash; Behavior on opacity { NumberAnimation { duration: Appearance.dur(200) } }
                        Text { id: volTxt; anchors.centerIn: parent; text: "󰕾 " + Math.round(playerCard.vol * 100) + " %"
                               font.family: Appearance.font.family; font.pixelSize: 11; color: Appearance.colors.fg }
                    }
                    radius: 22; clip: true
                    color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.035)
                    border.width: 1; border.color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.08)
                    ClippingRectangle {
                        anchors.fill: parent; radius: parent.radius; color: "transparent"
                        Image { id: artBg; anchors.fill: parent; anchors.margins: -30; source: art.local; fillMode: Image.PreserveAspectCrop; visible: false; asynchronous: true }
                        MultiEffect { anchors.fill: artBg; source: artBg; blurEnabled: true; blur: 1; blurMax: 64; brightness: -0.45; saturation: 0.3; visible: art.local !== "" }
                    }
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 12; spacing: 12
                        ClippingRectangle {
                            Layout.preferredWidth: 88; Layout.preferredHeight: 88; radius: 14
                            color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.06)
                            Image { anchors.fill: parent; source: art.local; fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize.width: 200 }
                            Text { anchors.centerIn: parent; visible: art.local === ""; text: "󰝚"; font.family: Appearance.font.family; font.pixelSize: 36
                                   color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.2) }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; Layout.fillHeight: true; spacing: 2
                            Text { Layout.fillWidth: true; elide: Text.ElideRight; text: d.player?.trackTitle || "Rien en lecture"
                                   font.family: Appearance.font.family; font.pixelSize: 14; font.weight: Font.Bold; color: Appearance.colors.fg }
                            Text { Layout.fillWidth: true; elide: Text.ElideRight; text: d.player?.trackArtist || ""
                                   font.family: Appearance.font.family; font.pixelSize: 11; color: Appearance.colors.fg; opacity: 0.75 }
                            // visualiseur (Cava)
                            Row {
                                Layout.fillWidth: true; Layout.preferredHeight: 20; spacing: 3
                                // même style que le cava de la barre (bar/Cava.qml) : pilules centrées qui grandissent
                                // vers le haut et le bas, couleurs du spectre animé, opacité selon l'amplitude
                                Repeater {
                                    model: 16
                                    Item {
                                        id: cb
                                        required property int index
                                        readonly property real level: Math.min(1, (CavaService.bars[index * 2] || 0) / 100)
                                        width: (parent.width - 45) / 16; height: parent.height
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: Math.min(parent.width, 5); height: Math.max(width, parent.height * cb.level)
                                            radius: width / 2
                                            color: Appearance.specColor(cb.index / 16 + Appearance.specPhase)
                                            opacity: 0.28 + 0.72 * cb.level
                                            Behavior on height { NumberAnimation { duration: Appearance.dur(50); easing.type: Easing.OutCubic } }
                                            Behavior on opacity { NumberAnimation { duration: Appearance.dur(50) } }
                                        }
                                    }
                                }
                            }
                            Item { Layout.fillHeight: true }
                            RowLayout {
                                spacing: 6
                                Ctl { glyph: "󰒮"; onTap: d.player?.previous() }
                                Ctl { glyph: d.player?.playbackState === MprisPlaybackState.Playing ? "󰏤" : "󰐊"; big: true; onTap: d.player?.togglePlaying() }
                                Ctl { glyph: "󰒭"; onTap: d.player?.next() }
                            }
                        }
                    }
                }
            }
        }

        // ── Fichiers récents ──
        Block {
            cs: 3
            Label { text: "Fichiers récents" + (d.files.length > 5 ? "  ·  " + (d.fileOff + 1) + "–" + Math.min(d.files.length, d.fileOff + 5) + " / " + d.files.length : "") }
            MouseArea {      // molette seulement (un WheelHandler ne recevait rien ici) ; clics et survol passent
                anchors.fill: parent; acceptedButtons: Qt.NoButton; z: 50
                onWheel: (e) => { const n = d.wheelSteps("files", e); if (n) d.fileOff = Math.max(0, Math.min(Math.max(0, d.files.length - 5), d.fileOff + n)) }
            }
            Column {
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14; topMargin: 40 }
                spacing: 2
                Repeater {
                    model: d.files.slice(d.fileOff, d.fileOff + 5)
                    delegate: Rectangle {
                        id: fr
                        required property var modelData
                        width: parent.width; height: 32; radius: 10
                        color: frHov.hovered ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.07) : "transparent"
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 10
                            Image { Layout.preferredWidth: 20; Layout.preferredHeight: 20; sourceSize: Qt.size(40, 40)
                                    source: Quickshell.iconPath((fr.modelData.mime || "").replace("/", "-"), "text-x-generic") }
                            Text { Layout.fillWidth: true; text: fr.modelData.name; elide: Text.ElideMiddle
                                   font.family: Appearance.font.family; font.pixelSize: 12; color: Appearance.colors.fg }
                            Text { text: fr.modelData.ago; font.family: Appearance.font.family; font.pixelSize: 10; color: Appearance.colors.dim }
                        }
                        HoverHandler { id: frHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: d.run(["xdg-open", fr.modelData.path]) }
                    }
                }
            }
        }

        // ── Espaces de travail ──
        Block {
            cs: 4; Layout.preferredHeight: 116; Layout.fillHeight: false
            Label { text: "Espaces de travail" }
            MouseArea {      // molette seulement (un WheelHandler ne recevait rien ici) ; clics et survol passent
                anchors.fill: parent; acceptedButtons: Qt.NoButton; z: 50
                onWheel: (e) => { const n = d.wheelSteps("ws", e); if (n) Hyprland.dispatch("hl.dsp.focus({ workspace = \"e" + (n > 0 ? "+" : "-") + Math.abs(n) + "\" })") }
            }
            Row {
                id: wsRow
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; top: parent.top; margins: 14; topMargin: 38 }
                spacing: 8
                readonly property var wss: Hyprland.workspaces.values.filter(w => w.id > 0).sort((x, y) => x.id - y.id).slice(0, 8)
                Repeater {
                    model: wsRow.wss
                    delegate: Rectangle {
                        id: ws
                        required property var modelData
                        readonly property bool act: Hyprland.focusedWorkspace?.id === modelData.id
                        readonly property var wins: Hyprland.toplevels.values.filter(t => t.workspace?.id === ws.modelData.id).slice(0, 3)
                        width: (wsRow.width - 8 * (wsRow.wss.length - 1)) / Math.max(1, wsRow.wss.length); height: wsRow.height; radius: 12
                        color: act ? ColorUtils.applyAlpha(d.glow, 0.16) : wsHov.hovered ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.07) : ColorUtils.applyAlpha(Appearance.colors.fg, 0.03)
                        border.width: 1; border.color: act ? d.glow : ColorUtils.applyAlpha(Appearance.colors.fg, 0.08)
                        Text { x: 7; y: 4; text: ws.modelData.id; font.family: Appearance.font.family; font.pixelSize: 10; color: Appearance.colors.dim }
                        Row {
                            anchors.centerIn: parent; spacing: 4
                            Repeater {
                                model: ws.wins
                                Image {
                                    required property var modelData
                                    width: 20; height: 20; sourceSize: Qt.size(40, 40); asynchronous: true
                                    readonly property string ic: DesktopEntries.heuristicLookup(modelData.lastIpcObject?.class || "")?.icon || modelData.lastIpcObject?.class || ""
                                    // fichier réel en priorité (le thème recoloré renvoie parfois l'icône générique « ! »)
                                    source: d.iconFile(ic) || Quickshell.iconPath(ic, "application-x-executable")
                                }
                            }
                        }
                        HoverHandler { id: wsHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: { Hyprland.dispatch("hl.dsp.focus({ workspace = " + ws.modelData.id + " })"); d.menu.finish(1, "") } }
                    }
                }
            }
        }

        // ── Système : heure, courbes (molette : CPU/RAM → températures → réseau → disques), mises à jour ──
        Block {
            MouseArea {      // molette seulement (un WheelHandler ne recevait rien ici) ; clics et survol passent
                anchors.fill: parent; acceptedButtons: Qt.NoButton; z: 50
                onWheel: (e) => { const n = d.wheelSteps("sys", e); if (n) d.sysPage = ((d.sysPage + n) % 4 + 4) % 4 }
            }
            cs: 4; Layout.preferredHeight: 116; Layout.fillHeight: false
            RowLayout {
                anchors.fill: parent; anchors.margins: 16; spacing: 18
                Column {
                    Text { text: Qt.formatDateTime(clock.date, "HH:mm"); font.family: Appearance.font.family; font.pixelSize: 34; font.weight: Font.Bold; color: Appearance.colors.fg }
                    Text { text: Qt.locale("fr_FR").toString(clock.date, "dddd d MMMM"); font.family: Appearance.font.family; font.pixelSize: 12; color: Appearance.colors.dim }
                }
                // molette : CPU / RAM → températures → réseau → disques
                Spark { Layout.fillWidth: true; Layout.fillHeight: true
                        readonly property var io: SysData.d && SysData.d.io ? SysData.d.io : ({ rd: 0, wr: 0 })
                        label: ["CPU", "TEMP. CPU", "RÉSEAU ↓", "DISQUE · LECTURE"][d.sysPage]
                        value: [SysData.cpu + " %", Math.round(SysData.cpuT) + " °C", SysData.rate(SysData.net.rx), SysData.rate(io.rd)][d.sysPage]
                        series: [SysData.hist.cpu, SysData.hist.tcpu, SysData.hist.rx, SysData.hist.rd][d.sysPage]
                        max: [100, 100, Math.max(1, ...SysData.hist.rx.slice(-40)), Math.max(1, ...SysData.hist.rd.slice(-40))][d.sysPage] }
                Spark { Layout.fillWidth: true; Layout.fillHeight: true
                        readonly property var io: SysData.d && SysData.d.io ? SysData.d.io : ({ rd: 0, wr: 0 })
                        label: ["RAM", "TEMP. GPU", "RÉSEAU ↑", "DISQUE · ÉCRITURE"][d.sysPage]
                        value: [SysData.memPct + " %", Math.round(SysData.gpuT) + " °C", SysData.rate(SysData.net.tx), SysData.rate(io.wr)][d.sysPage]
                        series: [SysData.hist.ram, SysData.hist.tgpu, SysData.hist.tx, SysData.hist.wr][d.sysPage]
                        max: [SysData.memTotal, 110, Math.max(1, ...SysData.hist.tx.slice(-40)), Math.max(1, ...SysData.hist.wr.slice(-40))][d.sysPage] }
                Rectangle {
                    implicitWidth: updCol.implicitWidth + 28; Layout.fillHeight: true; radius: 16
                    color: updHov.hovered ? ColorUtils.applyAlpha(d.glow, 0.16) : "transparent"
                    border.width: 1.5; border.color: Updates.count > 0 ? d.glow : ColorUtils.applyAlpha(Appearance.colors.fg, 0.15)
                    Column { id: updCol; anchors.centerIn: parent
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: Updates.count > 0 ? Updates.count : "󰄬"
                               font.family: Appearance.font.family; font.pixelSize: 24; font.weight: Font.Bold; color: Updates.count > 0 ? d.glow : Appearance.colors.dim }
                        Text { text: Updates.count > 0 ? "mises à jour" : "à jour"; font.family: Appearance.font.family; font.pixelSize: 11; color: Appearance.colors.dim } }
                    HoverHandler { id: updHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { Updates.upgrade(); d.menu.finish(1, "") } }
                }
            }
        }
    }

    // ═════ Recherche : résultats par-dessus le tableau flouté ═════
    Rectangle {
        id: results
        anchors.fill: parent
        visible: opacity > 0.01
        opacity: d.searching ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Appearance.dur(220) } }
        radius: 20; color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.6)
        border.width: 1; border.color: ColorUtils.applyAlpha(d.glow, 0.3)
        // déroulé depuis le haut (la barre de recherche)
        transform: Scale { origin.y: 0; yScale: d.searching ? 1 : 0.2; Behavior on yScale { NumberAnimation { duration: Appearance.dur(380); easing.type: Easing.OutCubic } } }

        // calcul
        Column {
            visible: d.calc
            anchors { left: parent.left; top: parent.top; margins: 30 }
            spacing: 6
            Text { text: "CALCUL"; font.family: Appearance.font.family; font.pixelSize: 11; font.letterSpacing: 2; color: Appearance.colors.dim }
            Text { text: d.calcVal || "…"; font.family: Appearance.font.family; font.pixelSize: 64; font.weight: Font.Bold; color: Appearance.colors.fg }
            Text { text: d.calcVal ? "Entrée : copier le résultat" : "Tape une opération : =12*7, =(1200-80)/3…"
                   font.family: Appearance.font.family; font.pixelSize: 14; color: d.glow }
        }
        // résultats (gauche) + fiche de l'appli choisie (droite)
        Item {
            visible: !d.calc
            anchors.fill: parent; anchors.margins: 16
            readonly property var cur: d.menu.items[d.menu.cur] || null
            ColumnLayout {
                id: resCol
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                width: parent.width * 0.58
                spacing: 10
                Text { text: d.menu.items.length ? d.menu.items.length + (d.menu.items.length > 1 ? " applis" : " appli") + "   ·   Ctrl+P ou clic droit : épingler"
                                                 : "Aucune appli · Entrée lance « " + d.menu.query + " » comme commande"
                       font.family: Appearance.font.family; font.pixelSize: 11; font.letterSpacing: 1.5; color: Appearance.colors.dim }
                ListView {
                    id: resList
                    Layout.fillWidth: true; Layout.fillHeight: true
                    clip: true; spacing: 4
                    model: d.searching && !d.calc ? d.menu.items : []
                    currentIndex: d.menu.cur
                    highlightMoveDuration: Appearance.dur(140)
                    boundsBehavior: Flickable.StopAtBounds
                    delegate: Rectangle {
                        id: rr
                        required property var modelData
                        required property int index
                        readonly property bool on: index === d.menu.cur
                        readonly property bool best: index === 0
                        width: resList.width; height: best ? 70 : 48; radius: 14
                        color: on ? Appearance.colors.fg : rHov.hovered ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.06)
                             : best ? ColorUtils.applyAlpha(d.glow, 0.08) : "transparent"
                        border.width: best && !on ? 1 : 0; border.color: ColorUtils.applyAlpha(d.glow, 0.3)
                        Behavior on color { ColorAnimation { duration: Appearance.dur(120) } }
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 16; spacing: 14
                            Image { Layout.preferredWidth: rr.best ? 44 : 30; Layout.preferredHeight: Layout.preferredWidth; sourceSize: Qt.size(96, 96)
                                    source: d.menu.iconSrc(rr.modelData.icon); asynchronous: true }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                Text { visible: rr.best; text: "MEILLEUR RÉSULTAT"; font.family: Appearance.font.family; font.pixelSize: 9; font.letterSpacing: 1.5
                                       color: rr.on ? ColorUtils.applyAlpha(Appearance.colors.bg, 0.6) : d.glow }
                                RowLayout {
                                    spacing: 12
                                    Text { text: d.menu.mark(rr.modelData.t, rr.on ? Appearance.colors.bg : ""); textFormat: Text.StyledText
                                           font.family: Appearance.font.family; font.pixelSize: rr.best ? 18 : 15; font.weight: rr.on || rr.best ? Font.Bold : Font.Normal
                                           color: rr.on ? Appearance.colors.bg : Appearance.colors.fg }
                                    Text { Layout.fillWidth: true; text: rr.modelData.sub; elide: Text.ElideRight
                                           font.family: Appearance.font.family; font.pixelSize: 12; color: rr.on ? ColorUtils.applyAlpha(Appearance.colors.bg, 0.7) : Appearance.colors.dim }
                                }
                            }
                            Text { visible: d.tpl.pins.indexOf(rr.modelData) >= 0; text: "󰐃"; font.family: Appearance.font.family; font.pixelSize: 15
                                   color: rr.on ? Appearance.colors.bg : d.glow }
                            Text { visible: rr.on; text: "↵"; font.family: Appearance.font.family; font.pixelSize: 16; font.weight: Font.Bold; color: Appearance.colors.bg }
                        }
                        // survol : la ligne se sélectionne si la souris s'y pose 180 ms ; la traverser en allant
                        // vers « Lancer » ne change rien
                        HoverHandler { id: rHov; cursorShape: Qt.PointingHandCursor
                                       onHoveredChanged: hovered ? intent.restart() : intent.stop() }
                        Timer { id: intent; interval: 180; onTriggered: if (rHov.hovered) d.tpl.hover(rr.index) }
                        TapHandler { onTapped: d.menu.choose(rr.index) }
                        TapHandler { acceptedButtons: Qt.RightButton; onTapped: d.tpl.togglePin(rr.modelData) }
                    }
                }
                // Aussi : fichiers récents qui correspondent + recherche web
                Flow {
                    Layout.fillWidth: true; spacing: 8
                    readonly property var hits: d.files.filter(f => f.name.toLowerCase().indexOf(d.menu.query.trim().toLowerCase()) >= 0).slice(0, 3)
                    Text { text: "AUSSI"; font.family: Appearance.font.family; font.pixelSize: 10; font.letterSpacing: 2; color: Appearance.colors.dim; height: 30; verticalAlignment: Text.AlignVCenter }
                    Repeater {
                        model: parent.hits
                        Chip { required property var modelData
                               icon: Quickshell.iconPath((modelData.mime || "").replace("/", "-"), "text-x-generic"); label: modelData.name
                               onTap: d.run(["xdg-open", modelData.path]) }
                    }
                    Chip { glyph: "󰖟"; label: "Chercher « " + d.menu.query.trim() + " » sur le web"
                           onTap: d.run(["xdg-open", "https://duckduckgo.com/?q=" + encodeURIComponent(d.menu.query.trim())]) }
                }
            }
            // fiche
            Rectangle {
                id: card
                readonly property var it: parent.cur
                anchors { right: parent.right; top: parent.top; bottom: parent.bottom; left: resCol.right; leftMargin: 16 }
                radius: 20; clip: true
                color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.04)
                border.width: 1; border.color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.08)
                visible: it !== null
                Image { id: halo; source: card.it ? d.menu.iconSrc(card.it.icon) : ""; sourceSize: Qt.size(256, 256); visible: false; asynchronous: true }
                MultiEffect { source: halo; width: 360; height: 360; anchors.horizontalCenter: parent.horizontalCenter; y: -40
                              blurEnabled: true; blur: 1; blurMax: 64; blurMultiplier: 2; opacity: 0.5; saturation: 0.3 }
                ColumnLayout {
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 26; topMargin: 34 }
                    spacing: 12
                    Image {
                        id: bigIcon
                        Layout.alignment: Qt.AlignHCenter; Layout.preferredWidth: 128; Layout.preferredHeight: 128
                        source: halo.source; sourceSize: Qt.size(256, 256); asynchronous: true
                        onSourceChanged: bump.restart()
                        SequentialAnimation { id: bump
                            NumberAnimation { target: bigIcon; property: "scale"; from: 0.85; to: 1.05; duration: Appearance.dur(180); easing.type: Easing.OutCubic }
                            NumberAnimation { target: bigIcon; property: "scale"; to: 1; duration: Appearance.dur(140) } }
                    }
                    Text { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                           text: card.it ? card.it.t : ""; font.family: Appearance.font.family; font.pixelSize: 26; font.weight: Font.Bold; color: Appearance.colors.fg }
                    Text { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight
                           text: card.it ? (card.it.entry && card.it.entry.comment) || card.it.sub || "" : ""; visible: text !== ""
                           font.family: Appearance.font.family; font.pixelSize: 13; color: Appearance.colors.dim }
                    Flow {
                        Layout.fillWidth: true; spacing: 6; layoutDirection: Qt.LeftToRight
                        Repeater {
                            model: d.tpl.cats(card.it)
                            Rectangle { required property var modelData
                                width: ct.implicitWidth + 20; height: 26; radius: 13
                                color: ColorUtils.applyAlpha(d.glow, 0.14); border.width: 1; border.color: ColorUtils.applyAlpha(d.glow, 0.4)
                                Text { id: ct; anchors.centerIn: parent; text: modelData; font.family: Appearance.font.family; font.pixelSize: 11; color: d.glow } }
                        }
                    }
                    // commande lancée
                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 34; radius: 10
                        visible: !!(card.it && card.it.entry && card.it.entry.execString)
                        color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.6)
                        Text { anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight
                               text: "$ " + (card.it && card.it.entry ? card.it.entry.execString || "" : "")
                               font.family: Appearance.font.family; font.pixelSize: 11; color: Appearance.colors.fg; opacity: 0.8 }
                    }
                }
                Row {
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 20 }
                    spacing: 10
                    Chip { glyph: "󰐊"; label: "Lancer  ↵"; strong: true; onTap: d.menu.choose(d.menu.cur) }
                    Chip { glyph: "󰐃"; label: card.it && d.tpl.pins.indexOf(card.it) >= 0 ? "Désépingler  ^P" : "Épingler  ^P"
                           onTap: d.tpl.togglePin(card.it) }
                }
            }
        }
    }

    // ═════ Boîte « lien » : clic droit dans les épinglés ═════
    // nouveau lien (zone vide) · modifier / supprimer (lien) · désépingler ou créer un lien (appli)
    property bool linkOpen: false
    property string linkMode: "new"           // new · edit · app
    property var linkItem: null
    property string linkOld: ""
    property var allIcons: []
    Process {
        id: iconList
        command: ["python3", "-I", Quickshell.shellDir + "/scripts/apps/dash.py", "--list-icons"]
        stdout: StdioCollector { onStreamFinished: { try { d.allIcons = JSON.parse(text) } catch (e) {} } }
    }
    function openLink(it) {
        linkItem = it
        linkMode = !it ? "new" : it.link ? "edit" : "app"
        const l = it && it.link ? it.link : { name: "", cmd: "", term: true, hold: false, icon: "" }
        linkOld = it && it.link ? l.name : ""
        lName.text = l.name; lCmd.text = l.cmd; lTerm.on = l.term !== false; lHold.on = !!l.hold; lIcon.text = l.icon || ""
        if (!allIcons.length) iconList.running = true
        linkOpen = true
        if (linkMode !== "app") Qt.callLater(() => lName.forceActiveFocus())
    }
    function closeLink() { linkOpen = false; menu.focusSearch() }
    // boîte d'une appli (sans champ) : taper dans la recherche la referme
    Connections { target: d.menu; function onQueryChanged() { if (d.linkOpen && d.linkMode === "app") d.linkOpen = false } }
    // logo suggéré : l'icône qui porte le nom de la commande (btop → btop), prise si aucun logo n'est choisi
    readonly property string iconGuess: { const w = lCmd.text.trim().split(/\s+/)[0].split("/").pop().toLowerCase(); return w && allIcons.indexOf(w) >= 0 ? w : "" }
    readonly property string iconPick: lIcon.text.trim() !== "" && allIcons.indexOf(lIcon.text.trim()) < 0 && !lIcon.text.trim().startsWith("/") ? iconGuess
                                       : lIcon.text.trim() || iconGuess
    readonly property var linkDraft: ({ name: lName.text.trim(), cmd: lCmd.text.trim(), term: lTerm.on, hold: lHold.on, icon: iconPick })
    readonly property bool linkValid: linkDraft.name !== "" && linkDraft.cmd !== ""
    readonly property var iconHits: {
        const q = lIcon.text.trim().toLowerCase()
        const base = q === "" ? allIcons : allIcons.filter(n => n.toLowerCase().indexOf(q) >= 0)
        // suggestion : le premier mot de la commande (btop → icône btop) en tête
        const w = iconGuess
        return (w ? [w] : []).concat(base.filter(n => n !== w)).slice(0, 40)
    }

    Rectangle {
        anchors.fill: parent; z: 200
        visible: opacity > 0.01; opacity: d.linkOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Appearance.dur(160) } }
        color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.7); radius: 20
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: d.closeLink(); onWheel: (w) => w.accepted = true }

        Rectangle {
            id: lbox
            width: 760; height: d.linkMode === "app" ? 210 : 560
            anchors.centerIn: parent
            radius: 20; color: Appearance.colors.bg
            border.width: 1.5; border.color: ColorUtils.applyAlpha(d.glow, 0.6)
            scale: d.linkOpen ? 1 : 0.94; Behavior on scale { NumberAnimation { duration: Appearance.dur(200); easing.type: Easing.OutCubic } }
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }       // les clics dans la boîte ne la ferment pas

            ColumnLayout {
                anchors.fill: parent; anchors.margins: 24; spacing: 14
                Text {
                    text: d.linkMode === "edit" ? "Modifier le lien" : d.linkMode === "app" ? (d.linkItem ? d.linkItem.t : "") : "Nouveau lien"
                    font.family: Appearance.font.family; font.pixelSize: 20; font.weight: Font.Bold; color: Appearance.colors.fg
                }
                // ── appli épinglée : désépingler, ou créer un lien
                Text { visible: d.linkMode === "app"; Layout.fillWidth: true; wrapMode: Text.WordWrap
                       text: "Appli épinglée. Un lien lance une commande de ton choix, dans le terminal ou non."
                       font.family: Appearance.font.family; font.pixelSize: 13; color: Appearance.colors.dim }
                Row {
                    visible: d.linkMode === "app"; spacing: 10
                    Chip { glyph: "󰐄"; label: "Désépingler"; onTap: { d.tpl.togglePin(d.linkItem); d.closeLink() } }
                    Chip { glyph: "󰐕"; label: "Nouveau lien"; strong: true; onTap: d.openLink(null) }
                    Chip { glyph: "󰅖"; label: "Fermer"; onTap: d.closeLink() }
                }
                // ── formulaire
                GridLayout {
                    visible: d.linkMode !== "app"
                    Layout.fillWidth: true; columns: 2; columnSpacing: 14; rowSpacing: 10
                    Text { text: "Nom"; font.family: Appearance.font.family; font.pixelSize: 13; color: Appearance.colors.dim }
                    Field { id: lName; Layout.fillWidth: true; placeholder: "btop"; next: lCmd }
                    Text { text: "Commande"; font.family: Appearance.font.family; font.pixelSize: 13; color: Appearance.colors.dim }
                    Field { id: lCmd; Layout.fillWidth: true; placeholder: "btop  ·  ~/scripts/sauvegarde.sh  ·  nmtui"; mono: true; next: lIcon }
                    Item { width: 1; height: 1 }
                    Row {
                        spacing: 10
                        Chip { id: lTerm; property bool on: true; glyph: on ? "󰄲" : "󰄱"; label: "Dans le terminal (" + Config.terminal + ")"; onTap: on = !on }
                        Chip { id: lHold; property bool on: false; visible: lTerm.on; glyph: on ? "󰄲" : "󰄱"; label: "Garder ouvert à la fin"; onTap: on = !on }
                    }
                    Text { text: "Logo"; font.family: Appearance.font.family; font.pixelSize: 13; color: Appearance.colors.dim }
                    RowLayout {
                        spacing: 10
                        Rectangle {
                            implicitWidth: 40; implicitHeight: 40; radius: 10; color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.06)
                            Image { anchors.centerIn: parent; width: 30; height: 30; sourceSize: Qt.size(64, 64); visible: d.iconPick !== ""
                                    source: d.iconPick !== "" ? d.menu.iconSrc(d.iconPick) : "" }
                            Text { anchors.centerIn: parent; visible: d.iconPick === ""; text: "󰆍"; font.family: Appearance.font.family; font.pixelSize: 22; color: d.glow }
                        }
                        Field { id: lIcon; Layout.fillWidth: true; placeholder: "chercher un logo (nom, ou chemin d'une image)"; next: lName }
                    }
                }
                // chercheur de logo : aperçus cliquables
                Flickable {
                    visible: d.linkMode !== "app"
                    Layout.fillWidth: true; Layout.fillHeight: true
                    clip: true; contentHeight: iconFlow.implicitHeight; boundsBehavior: Flickable.StopAtBounds
                    Flow {
                        id: iconFlow; width: parent.width; spacing: 6
                        Repeater {
                            model: d.linkMode !== "app" && d.linkOpen ? d.iconHits : []
                            Rectangle {
                                required property string modelData
                                width: 64; height: 64; radius: 12
                                color: d.iconPick === modelData ? ColorUtils.applyAlpha(d.glow, 0.22) : icHov.hovered ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.08) : "transparent"
                                border.width: d.iconPick === modelData ? 1.5 : 0; border.color: d.glow
                                Image { anchors.centerIn: parent; anchors.verticalCenterOffset: -6; width: 34; height: 34; sourceSize: Qt.size(68, 68)
                                        source: d.menu.iconSrc(parent.modelData); asynchronous: true }
                                Text { anchors { bottom: parent.bottom; bottomMargin: 3; horizontalCenter: parent.horizontalCenter }
                                       width: parent.width - 6; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                                       text: parent.modelData; font.family: Appearance.font.family; font.pixelSize: 9; color: Appearance.colors.dim }
                                HoverHandler { id: icHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: lIcon.text = parent.modelData }
                            }
                        }
                    }
                }
                RowLayout {
                    visible: d.linkMode !== "app"
                    Layout.fillWidth: true; spacing: 10
                    Chip { visible: d.linkMode === "edit"; glyph: "󰆴"; label: "Supprimer"; onTap: { d.tpl.deleteLink(d.linkOld); d.closeLink() } }
                    Item { Layout.fillWidth: true }
                    Chip { glyph: "󰐊"; label: "Tester"; enabled: d.linkValid; opacity: enabled ? 1 : 0.4
                           onTap: Quickshell.execDetached(d.tpl.linkRun(d.linkDraft)) }
                    Chip { glyph: "󰅖"; label: "Annuler"; onTap: d.closeLink() }
                    Chip { glyph: "󰐃"; label: d.linkMode === "edit" ? "Enregistrer" : "Épingler"; strong: true; enabled: d.linkValid; opacity: enabled ? 1 : 0.4
                           onTap: { d.tpl.saveLink(d.linkOld, d.linkDraft); d.closeLink() } }
                }
            }
        }
    }

    // ── composants ────────────────────────────────────────────────────────────
    component Field: Rectangle {
        id: fld
        property alias text: fin.text
        property string placeholder: ""
        property bool mono: false
        property Item next: null            // Tab : champ suivant
        function forceActiveFocus() { fin.forceActiveFocus() }
        implicitHeight: 40; radius: 10
        color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.05)
        border.width: 1; border.color: fin.activeFocus ? ColorUtils.applyAlpha(d.glow, 0.7) : ColorUtils.applyAlpha(Appearance.colors.fg, 0.1)
        TextInput {
            id: fin
            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
            verticalAlignment: TextInput.AlignVCenter; clip: true
            font.family: fld.mono ? "JetBrainsMono Nerd Font" : Appearance.font.family; font.pixelSize: 14
            color: Appearance.colors.fg; selectionColor: ColorUtils.applyAlpha(d.glow, 0.4)
            Keys.onEscapePressed: d.closeLink()
            Keys.onTabPressed: if (fld.next) fld.next.forceActiveFocus()
            Keys.onReturnPressed: if (d.linkValid) { d.tpl.saveLink(d.linkOld, d.linkDraft); d.closeLink() }
            Text { anchors.fill: parent; verticalAlignment: Text.AlignVCenter; visible: fin.text === ""; text: fld.placeholder; elide: Text.ElideRight
                   font: fin.font; color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.3) }
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.IBeamCursor; onPressed: (m) => { fin.forceActiveFocus(); m.accepted = false } }
    }
    // grille de 8 colonnes : 2 rangées égales + une rangée basse de 116 px ; tailles imposées (pas celles du contenu)
    readonly property real colW: (grid.width - 7 * 12) / 8
    readonly property real rowH: (grid.height - 116 - 2 * 12) / 2
    component Block: Rectangle {
        id: blk
        property int cs: 1                    // colonnes couvertes
        property int rs: 1                    // rangées couvertes
        Layout.columnSpan: cs; Layout.rowSpan: rs
        Layout.fillWidth: true; Layout.fillHeight: true
        Layout.preferredWidth: cs * d.colW + (cs - 1) * 12
        Layout.preferredHeight: rs * d.rowH + (rs - 1) * 12
        radius: 22
        color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.035)
        border.width: 1; border.color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.08)
        clip: true
        // teinte du cadre (couleur de son contenu) : bordure colorée par-dessus, halo dessiné par d (Repeater des halos)
        property color tint: "transparent"       // seul le bloc jeu en a une
        Behavior on tint { ColorAnimation { duration: Appearance.dur(450) } }
        Rectangle {
            z: 10; anchors.fill: parent; radius: parent.radius; color: "transparent"
            visible: blk.tint.a > 0
            border.width: 2; border.color: ColorUtils.applyAlpha(blk.tint, 0.9)
        }
        readonly property real t: d.blockT(blk)
        opacity: Math.min(1, t * 1.6)
        transform: Scale { origin.x: blk.width / 2; origin.y: blk.height / 2
                           xScale: 0.15 + 0.85 * blk.ease(blk.t); yScale: 0.08 + 0.92 * blk.ease(blk.t) }
        function ease(x) { const c = 1.4; return 1 + (c + 1) * Math.pow(x - 1, 3) + c * Math.pow(x - 1, 2) }   // OutBack
    }
    component Label: Text {
        x: 16; y: 14
        font.family: Appearance.font.family; font.pixelSize: 11; font.letterSpacing: 2; font.capitalization: Font.AllUppercase
        color: Appearance.colors.dim
    }
    component Tag: Rectangle {
        property alias text: tagTxt.text
        implicitWidth: tagTxt.implicitWidth + 20; implicitHeight: 26; radius: 13
        color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.6); border.width: 1; border.color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.15)
        Text { id: tagTxt; anchors.centerIn: parent; font.family: Appearance.font.family; font.pixelSize: 11; font.letterSpacing: 1.5
               font.capitalization: Font.AllUppercase; color: Appearance.colors.fg }
    }
    component Chip: Rectangle {
        id: chip
        property string glyph: ""
        property string icon: ""
        property string label
        property bool strong: false
        signal tap()
        implicitWidth: chipRow.implicitWidth + 24; implicitHeight: 32; radius: 16
        color: strong ? d.glow : chipHov.hovered ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.12) : ColorUtils.applyAlpha(Appearance.colors.fg, 0.05)
        border.width: strong ? 0 : 1; border.color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.1)
        Row {
            id: chipRow; anchors.centerIn: parent; spacing: 8
            Image { visible: chip.icon !== ""; source: chip.icon; width: 16; height: 16; sourceSize: Qt.size(32, 32); anchors.verticalCenter: parent.verticalCenter }
            Text { visible: chip.glyph !== ""; text: chip.glyph; font.family: Appearance.font.family; font.pixelSize: 14; anchors.verticalCenter: parent.verticalCenter
                   color: chip.strong ? Appearance.textOn(d.glow) : d.glow }
            Text { text: chip.label; font.family: Appearance.font.family; font.pixelSize: 12; font.weight: chip.strong ? Font.Bold : Font.Normal
                   anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideMiddle; width: Math.min(implicitWidth, 260)
                   color: chip.strong ? Appearance.textOn(d.glow) : Appearance.colors.fg }
        }
        HoverHandler { id: chipHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: chip.tap() }
    }
    component Ctl: Rectangle {
        id: ctl
        property string glyph
        property bool big: false
        signal tap()
        implicitWidth: big ? 38 : 32; implicitHeight: implicitWidth; radius: implicitWidth / 2
        color: big ? Appearance.colors.fg : ctlHov.hovered ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.14) : "transparent"
        Text { anchors.centerIn: parent; text: ctl.glyph; font.family: Appearance.font.family; font.pixelSize: ctl.big ? 20 : 17
               color: ctl.big ? Appearance.colors.bg : Appearance.colors.fg }
        HoverHandler { id: ctlHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: ctl.tap() }
    }
    component Spark: Item {
        id: sp
        property string label
        property string value
        property var series: []
        property real max: 100
        Column { spacing: 2
            Text { text: sp.label; font.family: Appearance.font.family; font.pixelSize: 10; font.letterSpacing: 2; color: Appearance.colors.dim }
            Text { text: sp.value; font.family: Appearance.font.family; font.pixelSize: 15; font.weight: Font.Bold; color: Appearance.colors.fg } }
        Canvas {
            id: cv
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: parent.height - 40
            readonly property int rev: SysData.histRev
            readonly property color col: d.glow
            readonly property var src: sp.series
            onRevChanged: requestPaint()
            onSrcChanged: requestPaint()          // changement de page (molette) : redessin immédiat
            onPaint: {
                const c = getContext("2d"), s = sp.series.slice(-40), n = s.length
                c.reset()
                if (n < 2) return
                c.beginPath()
                for (let i = 0; i < n; i++) { const x = i / (n - 1) * width, y = height - Math.min(1, s[i] / sp.max) * (height - 2) - 1; i ? c.lineTo(x, y) : c.moveTo(x, y) }
                c.strokeStyle = col; c.lineWidth = 2; c.stroke()
                c.lineTo(width, height); c.lineTo(0, height); c.closePath()
                c.fillStyle = Qt.rgba(col.r, col.g, col.b, 0.14); c.fill()
            }
        }
    }
}
