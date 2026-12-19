import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell.Io
import qs.components
import qs.core
import qs.core.functions
import qs.services

// EqDash — page Equalizer du dashboard, en 3 blocs :
//   1. Zone du haut : titre + presets + reset + Now Playing + spectre live
//   2. Égaliseur    : preamp + échelle dB + 10 bandes
//   3. Volume       : volume maître + périphérique de sortie

Item {
    id: root

    // ── State EQ ────────────────────────────────────────────────────────────
    property var    gains:         [0,0,0,0,0,0,0,0,0,0]
    property string currentPreset: ""
    property real   preamp:        0
    // ── Presets (liste dynamique + sauvegarde) ──────────────────────────────
    property var    presets:        []
    property bool   presetMenuOpen: false
    property bool   saveMode:       false
    // Liste affichée : "Flat" en tête, on masque le fichier de travail interne.
    readonly property var presetList: {
        var out = ["Flat"]
        for (var i = 0; i < root.presets.length; i++) {
            var p = root.presets[i]
            // seulement les presets du casque en cours (core/Headphones.qml)
            if (p !== "quickbar_eq" && p !== "Flat" && Headphones.visible(p, root.currentPreset)) out.push(p)
        }
        return out
    }
    function presetDeletable(name) {
        return name !== "Flat" && name !== "HP" && name !== "quickbar_eq"
    }
    // couleur des coupes (dB négatifs) : texte de la palette, lisible sur tout fond et distinct de l'accent (hausses)
    readonly property color neg: ColorUtils.applyAlpha(Appearance.colors.fg, 0.8)
    readonly property var freqLabels: ["32","64","125","250","500","1k","2k","4k","8k","16k"]
    readonly property string scriptPath:
        Qt.resolvedUrl("../../scripts/audio/eq_control.py").toString().replace("file://", "")

    function setGain(idx, val) {
        var arr = root.gains.slice()
        arr[idx] = Math.round(val * 2) / 2
        root.gains = arr
        applyTimer.restart()
    }

    function applyGains() {
        var args = ["python3", root.scriptPath, "set_gains"]
        for (var i = 0; i < 10; i++) args.push(root.gains[i].toFixed(1))
        setGainsProc.command = args
        setGainsProc.running = true
    }

    // Preamp : décale toutes les bandes (le backend n'a pas de preamp natif)
    function applyPreamp(newVal) {
        var v     = Math.max(-12, Math.min(12, Math.round(newVal * 2) / 2))
        var delta = v - root.preamp
        root.preamp = v
        if (delta === 0) return
        var arr = root.gains.slice()
        for (var i = 0; i < 10; i++)
            arr[i] = Math.max(-12, Math.min(12, Math.round((arr[i] + delta) * 2) / 2))
        root.gains = arr
        applyTimer.restart()
    }

    function resetAll() {
        root.preamp = 0
        root.gains  = [0,0,0,0,0,0,0,0,0,0]
        applyGains()
    }

    function loadPreset(name) {
        loadPresetProc.command = ["python3", root.scriptPath, "load_preset", name]
        loadPresetProc.running = true
        root.currentPreset     = name
        root.preamp            = 0
        root.presetMenuOpen    = false
    }

    function savePreset(name) {
        var n = (name || "").trim()
        if (n === "") return
        var args = ["python3", root.scriptPath, "save_preset", n]
        for (var i = 0; i < 10; i++) args.push(root.gains[i].toFixed(1))
        saveProc.command = args
        saveProc.running = true
        root.currentPreset = n
        root.saveMode      = false
    }

    function deletePreset(name) {
        if (!root.presetDeletable(name)) return
        deleteProc.command = ["python3", root.scriptPath, "delete_preset", name]
        deleteProc.running = true
    }


    // ── Processes EQ ────────────────────────────────────────────────────────
    Process {
        id: getProc
        command: ["python3", root.scriptPath, "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text.trim())
                    root.gains         = d.gains
                    root.currentPreset = d.preset
                } catch(e) {}
            }
        }
    }
    Process { id: setGainsProc }
    Process {
        id: loadPresetProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text.trim())
                    if (d.gains)  root.gains         = d.gains
                    if (d.preset) root.currentPreset = d.preset
                } catch(e) {}
            }
        }
    }
    Process {
        id: listProc
        command: ["python3", root.scriptPath, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.presets = (JSON.parse(text.trim()).presets) || [] } catch(e) {}
            }
        }
    }
    Process {
        id: saveProc
        stdout: StdioCollector {
            onStreamFinished: listProc.running = true   // rafraîchir la liste
        }
    }
    Process {
        id: deleteProc
        stdout: StdioCollector {
            onStreamFinished: listProc.running = true
        }
    }
    Timer {
        id: applyTimer
        interval: 250; repeat: false
        onTriggered: root.applyGains()
    }
    Component.onCompleted: { getProc.running = true; listProc.running = true }
    Connections {
        target: Popups
        function onDashboardOpenChanged() {
            if (Popups.dashboardOpen) { getProc.running = true; listProc.running = true }
            else { root.presetMenuOpen = false; root.saveMode = false; root.appsExpanded = false }
        }
    }

    // ── Audio (PipeWire) ──────────────────────────────────────────────────────
    // Logique audio partagée : services/Mixer.qml
    readonly property var sink: Mixer.sink
    readonly property var sinkNodes: Mixer.outputs
    function deviceName(n) { return Mixer.deviceName(n) }
    function cycleOutput() { Mixer.cycleOutput() }

    // ── Volume par application (streams de lecture PipeWire) ──────────────────
    property bool appsExpanded: false
    readonly property var appStreams: Mixer.streams
    function appName(n) { return Mixer.name(n) }

    // ── Slider vertical réutilisable ──────────────────────────────────────────
    component GainSlider: Item {
        id: gs
        property real    value:       0     // -12 .. +12
        property string  bottomLabel: ""
        property int     trackH:      150
        signal moved(real v)
        signal resetReq()

        width:  34
        height: trackH + 44

        // même échelle pour la poignée, la barre et la courbe : 0 dB au milieu de la piste
        function yOf(v) { return (1 - (v + 12) / 24) * gs.trackH }
        function gainAt(my) {
            var ratio = 1.0 - Math.max(0, Math.min(gs.trackH, my)) / gs.trackH
            return Math.max(-12.0, Math.min(12.0, ratio * 24.0 - 12.0))
        }

        // colonne surlignée au survol / pendant le réglage
        Rectangle {
            x: -4; y: 14; width: parent.width + 8; height: gs.trackH + 8; radius: 10
            color: ColorUtils.applyAlpha(Appearance.colors.accent, gsMa.pressed ? 0.14 : gsMa.containsMouse ? 0.07 : 0)
            Behavior on color { ColorAnimation { duration: Appearance.dur(120) } }
        }

        Text {
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: -4 }
            text: Math.abs(gs.value) < 0.05 ? "0" : (gs.value > 0 ? "+" : "") + gs.value.toFixed(1)
            font.pixelSize: gsMa.pressed ? 15 : 13
            font.weight: Font.Bold
            font.family:    Appearance.font.family
            color: gs.value > 0.05 ? Appearance.colors.accent
                 : gs.value < -0.05 ? root.neg
                 : ColorUtils.applyAlpha(Appearance.colors.fg, 0.45)
            Behavior on color { ColorAnimation { duration: Appearance.dur(100) } }
        }

        Rectangle {
            id: gsTrack
            width: 8; height: gs.trackH
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 18 }
            radius: 4
            color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.10)

            Rectangle {                     // barre depuis 0 dB
                width: parent.width; radius: parent.radius
                readonly property real y0: gs.yOf(0)
                readonly property real y1: gs.yOf(gs.value)
                y: Math.min(y0, y1); height: Math.abs(y1 - y0)
                color: gs.value >= 0 ? Appearance.colors.accent : root.neg
                opacity: 0.8
                Behavior on y      { NumberAnimation { duration: Appearance.dur(80); easing.type: Easing.OutCubic } }
                Behavior on height { NumberAnimation { duration: Appearance.dur(80); easing.type: Easing.OutCubic } }
            }
            Rectangle {                     // poignée, centrée sur la valeur
                width: 20; height: 20; radius: 10
                anchors.horizontalCenter: parent.horizontalCenter
                y: gs.yOf(gs.value) - height / 2
                color: Appearance.colors.bg
                border.width: 3
                border.color: Math.abs(gs.value) < 0.05 ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.55)
                            : gs.value > 0 ? Appearance.colors.accent : root.neg
                scale: gsMa.pressed ? 1.2 : gsMa.containsMouse ? 1.1 : 1
                Behavior on y     { NumberAnimation { duration: Appearance.dur(80); easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: Appearance.dur(120) } }
                Behavior on border.color { ColorAnimation { duration: Appearance.dur(120) } }
            }
        }

        MouseArea {
            id: gsMa
            x: gsTrack.x - 13; y: gsTrack.y - 10
            width: 34; height: gsTrack.height + 20
            hoverEnabled: true
            cursorShape: Qt.SizeVerCursor
            onPressed:       (ev) => gs.moved(gs.gainAt(ev.y - 10))
            onMouseYChanged: if (pressed) gs.moved(gs.gainAt(mouseY - 10))
            onDoubleClicked: gs.resetReq()
            onWheel: (ev) => {
                var step = ev.modifiers & Qt.ShiftModifier ? 0.1 : 0.5
                gs.moved(gs.value + (ev.angleDelta.y > 0 ? step : -step))
            }
        }

        Text {
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
            text: gs.bottomLabel
            font.pixelSize: 12
            font.weight: Font.DemiBold
            font.family:    Appearance.font.family
            color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.75)
        }
    }

    // ── Visual : 3 blocs empilés, même largeur, centrés ───────────────────────
    ColumnLayout {
        id: blocks
        anchors.fill: parent
        anchors.topMargin: 8
        spacing: 8

        // ── Bloc 1 : zone du haut (fond = jaquette du morceau) ────────────
        StatCard {
            Layout.fillWidth: true
            Layout.preferredHeight: topCol.implicitHeight + padding * 2
            padding: 18
            artPath: Appearance.mediaArtPath

            ColumnLayout {
                id: topCol
                anchors.fill: parent
                spacing: 14

                // Titre + presets + reset
                RowLayout {
                    spacing: 10
                    Layout.fillWidth: true

                    Rectangle { width: 7; height: 7; radius: 3.5; color: Appearance.colors.accent }
                    Text {
                        text: "Equalizer"
                        font.family:    Appearance.font.family
                        font.pixelSize: Appearance.font.body
                        font.weight:    Font.Medium
                        color:          Appearance.colors.fg
                    }

                    Item { Layout.fillWidth: true; implicitWidth: 30 }

                    // Écouteurs (core/Headphones.qml) : clic = modèle suivant → liste filtrée + son preset HIFI chargé
                    Rectangle {
                        implicitWidth: iemRow.implicitWidth + 20
                        implicitHeight: 26
                        radius: 13
                        color: iemHov.hovered ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.12) : ColorUtils.applyAlpha(Appearance.colors.fg, 0.07)
                        border.color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.12)
                        border.width: 1
                        Behavior on color { ColorAnimation { duration: Appearance.dur(120) } }
                        Row {
                            id: iemRow
                            anchors.centerIn: parent
                            spacing: 6
                            Text { anchors.verticalCenter: parent.verticalCenter; text: "󰋋"; font.family: Appearance.font.family
                                   font.pixelSize: Appearance.font.small; color: Appearance.colors.accent }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: Headphones.iemName
                                   font.family: Appearance.font.family; font.pixelSize: Appearance.font.small - 1
                                   font.weight: Font.Medium; color: Appearance.colors.fg }
                        }
                        HoverHandler { id: iemHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            onTapped: {
                                const m = Headphones.models
                                const i = m.findIndex(x => x[0] === Headphones.iem)
                                const next = m[(i + 1) % m.length][0]
                                Config.set("audio.iem", next)
                                root.loadPreset(next + "-HIFI")   // charge et rafraîchit les curseurs
                            }
                        }
                    }

                    // Sélecteur de preset (liste déroulante)
                    Rectangle {
                        id: presetSelector
                        implicitWidth:  Math.max(110, selRow.implicitWidth + 20)
                        implicitHeight: 26
                        radius: 13
                        color: root.presetMenuOpen
                               ? ColorUtils.applyAlpha(Appearance.colors.accent, 0.18)
                               : ColorUtils.applyAlpha(Appearance.colors.fg, 0.07)
                        border.color: root.presetMenuOpen
                                      ? ColorUtils.applyAlpha(Appearance.colors.accent, 0.35)
                                      : ColorUtils.applyAlpha(Appearance.colors.fg, 0.12)
                        border.width: 1
                        Behavior on color { ColorAnimation { duration: Appearance.dur(120) } }

                        Row {
                            id: selRow
                            anchors.centerIn: parent
                            spacing: 8
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: (root.currentPreset && root.currentPreset !== "") ? root.currentPreset : "Preset"
                                font.pixelSize: Appearance.font.small - 1
                                font.family:    Appearance.font.family
                                font.weight:    Font.Medium
                                color: Appearance.colors.color10
                                elide: Text.ElideRight
                                width: Math.min(implicitWidth, 130)
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.presetMenuOpen ? "▴" : "▾"
                                font.pixelSize: 9
                                color: Appearance.colors.dim
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: { root.saveMode = false; root.presetMenuOpen = !root.presetMenuOpen }
                        }
                    }

                    // Bouton sauvegarder la courbe actuelle
                    Rectangle {
                        implicitWidth: 26; implicitHeight: 26; radius: 13
                        color: svHov.hovered ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.12) : "transparent"
                        border.color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.12)
                        border.width: 1
                        Behavior on color { ColorAnimation { duration: Appearance.dur(120) } }
                        Text {
                            anchors.centerIn: parent
                            text: "󰆓"
                            font.family:    Appearance.font.family
                            font.pixelSize: 13
                            color: svHov.hovered ? Appearance.colors.fg : Appearance.colors.dim
                        }
                        HoverHandler { id: svHov; cursorShape: Qt.PointingHandCursor }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.presetMenuOpen = false
                                saveField.text = (root.currentPreset && root.currentPreset !== "" && root.currentPreset !== "Flat")
                                                 ? root.currentPreset : ""
                                root.saveMode = true
                                saveField.forceActiveFocus()
                                saveField.selectAll()
                            }
                        }
                    }

                    // Reset
                    Rectangle {
                        implicitWidth: 26; implicitHeight: 26; radius: 13
                        color: rstHov.hovered ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.12) : "transparent"
                        border.color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.12)
                        border.width: 1
                        Behavior on color { ColorAnimation { duration: Appearance.dur(120) } }
                        Text {
                            anchors.centerIn: parent
                            text: "󰜉"
                            font.family:    Appearance.font.family
                            font.pixelSize: 13
                            color: rstHov.hovered ? Appearance.colors.fg : Appearance.colors.dim
                        }
                        HoverHandler { id: rstHov; cursorShape: Qt.PointingHandCursor }
                        MouseArea { anchors.fill: parent; onClicked: root.resetAll() }
                    }
                }

                // Now Playing
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Item {
                        width: 38; height: 38
                        Layout.alignment: Qt.AlignVCenter

                        Rectangle {
                            anchors.fill: parent; radius: width / 2
                            visible: Appearance.mediaArtPath === ""
                            color:        ColorUtils.applyAlpha(Appearance.colors.accent, 0.18)
                            border.width: 1
                            border.color: ColorUtils.applyAlpha(Appearance.colors.accent, 0.38)
                            Text {
                                anchors.centerIn: parent
                                text: "♪"; font.pixelSize: 18; color: Appearance.colors.accent
                            }
                        }
                        Rectangle { id: npMask; anchors.fill: parent; radius: width / 2; visible: false; layer.enabled: true }
                        Image {
                            anchors.fill: parent
                            source:  Appearance.mediaArtPath !== "" ? ("file://" + Appearance.mediaArtPath) : ""
                            fillMode: Image.PreserveAspectCrop
                            smooth:   true
                            visible:  Appearance.mediaArtPath !== ""
                            layer.enabled: true
                            layer.effect: MultiEffect {
                                maskEnabled: true; maskSource: npMask
                                maskThresholdMin: 0.5; maskSpreadAtMin: 1.0
                            }
                        }
                    }

                    Column {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            width: parent.width
                            text: Appearance.mediaStatus !== "Stopped" && Appearance.mediaTitle !== ""
                                  ? Appearance.mediaTitle : "Aucune lecture"
                            elide: Text.ElideRight
                            font.family:    Appearance.font.family
                            font.pixelSize: Appearance.font.small
                            font.weight:    Font.Medium
                            color: Appearance.colors.fg
                        }
                        Text {
                            width: parent.width
                            visible: Appearance.mediaArtist !== ""
                            text: Appearance.mediaArtist
                            elide: Text.ElideRight
                            font.family:    Appearance.font.family
                            font.pixelSize: Appearance.font.small - 2
                            color: Appearance.colors.dim
                        }
                    }
                }

                // Spectre live (CavaService) — agrandi + étalé sur la largeur
                Item {
                    id: spectre
                    Layout.fillWidth: true
                    implicitHeight: 56
                    opacity: CavaService.isPlaying ? 1 : 0.35
                    Behavior on opacity { NumberAnimation { duration: Appearance.dur(200) } }

                    readonly property int bw: 6

                    Row {
                        anchors.fill: parent
                        spacing: Math.max(2, (width - CavaService.barCount * spectre.bw)
                                              / Math.max(1, CavaService.barCount - 1))
                        Repeater {
                            model: CavaService.barCount
                            Item {
                                id: sBar
                                required property int index
                                property real lvl: CavaService.bars.length > index
                                    ? CavaService.bars[index] / 100.0 : 0.0
                                width:  spectre.bw
                                height: spectre.height
                                Rectangle {
                                    anchors.centerIn: parent
                                    width:  spectre.bw
                                    height: Math.max(spectre.bw, parent.height * sBar.lvl)
                                    radius: width / 2
                                    color: Appearance.specColor(sBar.index / CavaService.barCount + Appearance.specPhase)
                                    opacity: 0.30 + 0.70 * sBar.lvl
                                    Behavior on height { NumberAnimation { duration: Appearance.dur(60); easing.type: Easing.OutCubic } }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── Bloc 2 : l'égaliseur (preamp + dB + bandes) ───────────────────
        StatCard {
            Layout.fillWidth:  true
            Layout.fillHeight: true
            padding: 18

            RowLayout {
                id: slidersRow
                anchors.fill: parent
                spacing: 20

                // hauteur de piste = hauteur dispo - (texte gain + label)
                readonly property int trkH: Math.max(80, height - 44)

                // Preamp
                GainSlider {
                    Layout.alignment: Qt.AlignTop
                    trackH: slidersRow.trkH
                    value: root.preamp
                    bottomLabel: "Pre"
                    onMoved:    (v) => root.applyPreamp(v)
                    onResetReq: root.applyPreamp(0)
                }

                // Séparateur
                Rectangle {
                    implicitWidth: 1; implicitHeight: slidersRow.trkH
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: 18
                    color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.07)
                }

                // Échelle dB
                Item {
                    implicitWidth: 30
                    implicitHeight: slidersRow.trkH
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: 18
                    Repeater {
                        model: 5
                        Text {
                            required property int modelData
                            anchors.right: parent.right
                            y: (modelData / 4.0) * slidersRow.trkH - implicitHeight / 2
                            text: { var db = 12 - modelData * 6; return db > 0 ? "+" + db : String(db) }
                            font.pixelSize: 11
                            font.family:    Appearance.font.family
                            color: (12 - modelData * 6) === 0
                                ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.7)
                                : Appearance.colors.dim
                        }
                    }
                }

                // Bandes — réparties sur la largeur restante, courbe de réponse derrière
                Item {
                    id: bandsArea
                    Layout.fillWidth:  true
                    Layout.fillHeight: true
                    readonly property real gap: Math.max(6, (width - 10 * 34) / 9)
                    Canvas {
                        id: curve
                        anchors.fill: parent
                        readonly property var g: root.gains
                        readonly property color acc: Appearance.colors.accent
                        readonly property color fg: Appearance.colors.fg
                        onGChanged: requestPaint()
                        onAccChanged: requestPaint()
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onPaint: {
                            const c = getContext("2d"), T = 18, H = slidersRow.trkH
                            c.reset()
                            const yOf = v => T + (1 - (v + 12) / 24) * H
                            // repères ±12, ±6, 0 dB
                            for (const db of [12, 6, 0, -6, -12]) {
                                c.strokeStyle = Qt.rgba(fg.r, fg.g, fg.b, db === 0 ? 0.18 : 0.06)
                                c.lineWidth = 1; c.beginPath(); c.moveTo(0, yOf(db)); c.lineTo(width, yOf(db)); c.stroke()
                            }
                            const pts = []
                            for (let i = 0; i < 10; i++) pts.push([i * (34 + bandsArea.gap) + 17, yOf(g[i] || 0)])
                            // courbe lissée (milieux + quadratiques)
                            const path = () => {
                                c.moveTo(pts[0][0], pts[0][1])
                                for (let i = 1; i < pts.length - 1; i++) {
                                    const mx = (pts[i][0] + pts[i + 1][0]) / 2, my = (pts[i][1] + pts[i + 1][1]) / 2
                                    c.quadraticCurveTo(pts[i][0], pts[i][1], mx, my)
                                }
                                c.lineTo(pts[9][0], pts[9][1])
                            }
                            c.beginPath(); path(); c.lineTo(pts[9][0], yOf(0)); c.lineTo(pts[0][0], yOf(0)); c.closePath()
                            c.fillStyle = Qt.rgba(acc.r, acc.g, acc.b, 0.12); c.fill()
                            c.beginPath(); path()
                            c.strokeStyle = Qt.rgba(acc.r, acc.g, acc.b, 0.85); c.lineWidth = 2.5; c.stroke()
                        }
                    }
                    Row {
                        width: parent.width
                        spacing: bandsArea.gap
                        Repeater {
                            model: 10
                            GainSlider {
                                id: bandSlider
                                required property int index
                                trackH: slidersRow.trkH
                                value: root.gains.length > index ? root.gains[index] : 0.0
                                bottomLabel: root.freqLabels[index]
                                onMoved:    (v) => root.setGain(index, v)
                                onResetReq: root.setGain(index, 0.0)
                            }
                        }
                    }
                }
            }
        }

        // ── Bloc 3 : volume + sortie audio ────────────────────────────────
        StatCard {
            Layout.fillWidth: true
            Layout.preferredHeight: volRow.implicitHeight + padding * 2
            padding: 16

            RowLayout {
                id: volRow
                anchors.fill: parent
                spacing: 12

                // Molette n'importe où sur le bloc volume → règle le volume (Shift = pas fin)
                WheelHandler {
                    onWheel: function(ev) {
                        if (!root.sink?.ready) return
                        var step = (ev.modifiers & Qt.ShiftModifier) ? 0.02 : 0.05
                        root.sink.audio.volume = Math.max(0, Math.min(1,
                            root.sink.audio.volume + (ev.angleDelta.y > 0 ? step : -step)))
                    }
                }

                Text {
                    text: {
                        if (!root.sink?.ready)            return "󰖁"
                        if (root.sink.audio.muted)         return "󰖁"
                        if (root.sink.audio.volume > 0.6)  return "󰕾"
                        if (root.sink.audio.volume > 0.2)  return "󰖀"
                        return "󰕿"
                    }
                    font.family:    Appearance.font.family
                    font.pixelSize: 16
                    color: (root.sink?.ready && root.sink.audio.muted)
                        ? Appearance.colors.red : Appearance.colors.accent
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: if (root.sink?.ready) root.sink.audio.muted = !root.sink.audio.muted
                    }
                }

                Item {
                    id: volSlider
                    Layout.fillWidth: true
                    implicitHeight: 18
                    readonly property real val: root.sink?.ready ? root.sink.audio.volume : 0

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width; height: 5; radius: 2.5
                        color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.10)
                        Rectangle {
                            width: parent.width * volSlider.val; height: parent.height; radius: parent.radius
                            color: Appearance.colors.accent
                        }
                    }
                    Rectangle {
                        width: 13; height: 13; radius: 6.5; color: "#ffffff"
                        anchors.verticalCenter: parent.verticalCenter
                        x: (parent.width - width) * volSlider.val
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        function setv(mx) {
                            var v = Math.max(0, Math.min(1, mx / width))
                            if (root.sink?.ready) root.sink.audio.volume = v
                        }
                        onPressed:         (ev) => setv(ev.x)
                        onPositionChanged: if (pressed) setv(mouseX)
                    }
                }

                Text {
                    text: root.sink?.ready ? Math.round(root.sink.audio.volume * 100) + "%" : "--%"
                    font.family:    Appearance.font.family
                    font.pixelSize: Appearance.font.small - 1
                    color: Appearance.colors.fg
                    horizontalAlignment: Text.AlignRight
                    Layout.minimumWidth: 38
                }

                // Périphérique de sortie (clic = suivant)
                Rectangle {
                    implicitWidth: devRow.implicitWidth + 18
                    implicitHeight: 26
                    radius: 13
                    color: devHov.hovered ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.10)
                                          : ColorUtils.applyAlpha(Appearance.colors.fg, 0.05)
                    Behavior on color { ColorAnimation { duration: Appearance.dur(120) } }
                    Row {
                        id: devRow
                        anchors.centerIn: parent
                        spacing: 6
                        Text {
                            text: "󰓃"
                            font.family: Appearance.font.family
                            font.pixelSize: 12
                            color: Appearance.colors.dim
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: root.sink?.ready ? root.deviceName(root.sink) : "—"
                            font.family:    Appearance.font.family
                            font.pixelSize: Appearance.font.small - 2
                            color: Appearance.colors.fg
                            elide: Text.ElideRight
                            width: Math.min(implicitWidth, 160)
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                    HoverHandler { id: devHov; cursorShape: Qt.PointingHandCursor }
                    MouseArea { anchors.fill: parent; onClicked: root.cycleOutput() }
                }
            }
        }

        // ── Bloc 4 : header "volume par application" (liste = popup flottant) ──
        StatCard {
            id: appsCard
            Layout.fillWidth: true
            padding: 8
            Layout.preferredHeight: 22 + padding * 2

            Item {
                anchors.fill: parent
                Row {
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    spacing: 8
                    Text { anchors.verticalCenter: parent.verticalCenter; text: "󰕾"; font.family: Appearance.font.family; font.pixelSize: 13; color: Appearance.colors.accent }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: "Volume par application"; font.family: Appearance.font.family; font.pixelSize: Appearance.font.small - 1; font.weight: Font.Medium; color: Appearance.colors.fg }
                }
                Row {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: 8
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.appStreams.length + (root.appStreams.length > 1 ? " apps" : " app")
                        font.pixelSize: 10; font.family: Appearance.font.family; color: Appearance.colors.dim
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.appsExpanded ? "▾" : "▴"
                        font.pixelSize: 12; color: Appearance.colors.dim
                    }
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.appsExpanded = !root.appsExpanded }
            }
        }
    }

    // ── Overlays : liste déroulante + sauvegarde ──────────────────────────────

    // Clic en dehors → ferme les menus / la sauvegarde / le panneau apps
    MouseArea {
        anchors.fill: parent
        z: 290
        visible: root.presetMenuOpen || root.saveMode || root.appsExpanded
        onClicked: { root.presetMenuOpen = false; root.saveMode = false; root.appsExpanded = false }
    }

    // Popup volume par application (au-dessus de tout, remonte depuis le bas)
    Rectangle {
        id: appsOverlay
        z: 300
        visible: root.appsExpanded
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom
                  leftMargin: 4; rightMargin: 4; bottomMargin: 46 }
        height: Math.min(appsCol.implicitHeight + 16, 260)
        radius: 12
        color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.98)
        border.color: Appearance.colors.color15
        border.width: 1
        clip: true

        Column {
            id: appsCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
            spacing: 4

            Repeater {
                model: root.appStreams
                delegate: Item {
                    required property var modelData
                    width: parent.width; height: 30
                    readonly property bool muted: modelData.audio ? modelData.audio.muted : false

                    Text {
                        id: appMute
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        text: parent.muted ? "󰝟" : "󰕾"
                        font.family: Appearance.font.family; font.pixelSize: 13
                        color: parent.muted ? Appearance.colors.red : Appearance.colors.accent
                        MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                            onClicked: if (modelData.audio) modelData.audio.muted = !modelData.audio.muted }
                    }
                    Text {
                        id: appLbl
                        anchors { left: appMute.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
                        width: 130
                        text: root.appName(modelData)
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.small - 2; font.family: Appearance.font.family
                        color: Appearance.colors.fg
                    }
                    Item {
                        id: appVol
                        anchors { left: appLbl.right; leftMargin: 10; right: appPct.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        height: 16
                        readonly property real val: modelData.audio ? modelData.audio.volume : 0
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width; height: 5; radius: 2.5
                            color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.12)
                            Rectangle {
                                width: parent.width * Math.min(1, appVol.val); height: parent.height; radius: parent.radius
                                color: Appearance.colors.accent
                            }
                        }
                        Rectangle {
                            width: 12; height: 12; radius: 6; color: "#ffffff"
                            anchors.verticalCenter: parent.verticalCenter
                            x: (parent.width - width) * Math.min(1, appVol.val)
                        }
                        MouseArea {
                            anchors.fill: parent; anchors.margins: -4
                            cursorShape: Qt.PointingHandCursor
                            function setv(mx) { if (modelData.audio) modelData.audio.volume = Math.max(0, Math.min(1, mx / appVol.width)) }
                            onPressed:         (e) => setv(e.x)
                            onPositionChanged: if (pressed) setv(mouseX)
                        }
                        WheelHandler {
                            onWheel: function(e) { if (modelData.audio) modelData.audio.volume = Math.max(0, Math.min(1, modelData.audio.volume + (e.angleDelta.y > 0 ? 0.05 : -0.05))) }
                        }
                    }
                    Text {
                        id: appPct
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        width: 34; horizontalAlignment: Text.AlignRight
                        text: Math.round((modelData.audio ? modelData.audio.volume : 0) * 100) + "%"
                        font.pixelSize: 10; font.family: "JetBrains Mono"
                        color: Appearance.colors.dim
                    }
                }
            }

            Text {
                visible: root.appStreams.length === 0
                text: "Aucune application en lecture"
                font.pixelSize: 11; font.family: Appearance.font.family
                color: Appearance.colors.dim
            }
        }
    }

    // Liste déroulante des presets
    Rectangle {
        id: presetMenu
        z: 300
        visible: root.presetMenuOpen
        anchors { right: parent.right; top: parent.top; rightMargin: 26; topMargin: 54 }
        width:  210
        height: Math.min(menuList.contentHeight + 8, 290)
        radius: 12
        color:  ColorUtils.applyAlpha(Appearance.colors.bg, 0.98)
        border.color: Appearance.colors.color15
        border.width: 1
        clip: true

        ListView {
            id: menuList
            anchors.fill: parent
            anchors.margins: 4
            clip: true
            model: root.presetList
            boundsBehavior: Flickable.StopAtBounds

            delegate: Rectangle {
                required property string modelData
                width:  menuList.width
                height: 30
                radius: 7
                readonly property bool active: root.currentPreset === modelData
                color: active ? ColorUtils.applyAlpha(Appearance.colors.accent, 0.18)
                              : (itHov.hovered ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.07) : "transparent")
                Behavior on color { ColorAnimation { duration: Appearance.dur(90) } }

                Text {
                    anchors {
                        left: parent.left; leftMargin: 10
                        right: delBtn.left; rightMargin: 6
                        verticalCenter: parent.verticalCenter
                    }
                    text: parent.modelData
                    color: parent.active ? Appearance.colors.accent : Appearance.colors.fg
                    font.family:    Appearance.font.family
                    font.pixelSize: Appearance.font.small - 1
                    font.weight:    parent.active ? Font.Medium : Font.Normal
                    elide: Text.ElideRight
                }

                HoverHandler { id: itHov; cursorShape: Qt.PointingHandCursor }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: root.loadPreset(parent.modelData)
                }

                // Supprimer (presets non protégés uniquement)
                Rectangle {
                    id: delBtn
                    anchors { right: parent.right; rightMargin: 5; verticalCenter: parent.verticalCenter }
                    width: 20; height: 20; radius: 5
                    visible: root.presetDeletable(parent.modelData)
                    color: delHov.hovered ? ColorUtils.applyAlpha(Appearance.colors.red, 0.20) : "transparent"
                    Behavior on color { ColorAnimation { duration: Appearance.dur(100) } }
                    Text {
                        anchors.centerIn: parent
                        text: "󰩺"; font.family: Appearance.font.family; font.pixelSize: 11
                        color: delHov.hovered ? Appearance.colors.red : ColorUtils.applyAlpha(Appearance.colors.fg, 0.40)
                    }
                    HoverHandler { id: delHov; cursorShape: Qt.PointingHandCursor }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: root.deletePreset(delBtn.parent.modelData)
                    }
                }
            }
        }
    }

    // Panneau de sauvegarde
    Rectangle {
        id: savePanel
        z: 300
        visible: root.saveMode
        anchors { right: parent.right; top: parent.top; rightMargin: 26; topMargin: 54 }
        width: 240; height: 42
        radius: 12
        color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.98)
        border.color: Appearance.colors.color15
        border.width: 1

        Row {
            anchors.fill: parent
            anchors.margins: 6
            spacing: 6

            Rectangle {
                width:  parent.width - 36 - parent.spacing
                height: parent.height
                radius: 8
                color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.08)
                border.color: ColorUtils.applyAlpha(Appearance.colors.accent, 0.5)
                border.width: 1
                TextInput {
                    id: saveField
                    anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                    verticalAlignment: TextInput.AlignVCenter
                    color: Appearance.colors.fg
                    font.family:    Appearance.font.family
                    font.pixelSize: Appearance.font.small - 1
                    clip: true
                    selectByMouse: true
                    onAccepted: root.savePreset(text)
                    Keys.onEscapePressed: root.saveMode = false

                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: saveField.text.length === 0
                        text: "Nom du preset…"
                        color: Appearance.colors.dim
                        font.family:    Appearance.font.family
                        font.pixelSize: Appearance.font.small - 1
                    }
                }
            }

            Rectangle {
                width: 36; height: parent.height
                radius: 8
                color: okHov.hovered ? Appearance.colors.accent
                                     : ColorUtils.applyAlpha(Appearance.colors.accent, 0.6)
                Behavior on color { ColorAnimation { duration: Appearance.dur(100) } }
                Text { anchors.centerIn: parent; text: "󰆓"; font.family: Appearance.font.family; font.pixelSize: 13; color: Appearance.colors.bg }
                HoverHandler { id: okHov; cursorShape: Qt.PointingHandCursor }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.savePreset(saveField.text) }
            }
        }
    }
}
