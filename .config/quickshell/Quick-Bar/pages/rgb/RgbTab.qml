import QtQuick
import Quickshell
import Quickshell.Io
import qs.core
import qs.core.functions

// RgbTab — onglet RGB (OpenRGB), consolidé depuis l'ancien rgb-launcher.
// Liste les modes via scripts/rgb/backend.py (config.toml) et les applique au
// tap via launch_rgb_mode.sh (détaché, tue l'ancien mode). Couleurs = wallust.
Item {
    id: root

    readonly property string _dir:
        Quickshell.env("HOME") + "/.config/quickshell/Quick-Bar/scripts/rgb"

    property var  modes:   []
    property bool loading:  false
    property bool loaded:   false
    property string current: ""   // arg du mode actif (ex. "cava", "sequence_2")
    // Nom lisible du mode actif (via config), pour l'afficher au centre de l'en-tête.
    readonly property string currentName: {
        if (root.current.indexOf("custom_") === 0)
            return "Custom · " + root._effectName(root.current.split("_")[1])
        for (var i = 0; i < modes.length; i++) {
            var p = String(modes[i].command || "").trim().split(/\s+/)
            if (p[p.length - 1] === root.current) return modes[i].name
        }
        return ""
    }

    function _load() {
        if (root.loading) return
        root.loading = true
        backendProc.running = false
        backendProc.running = true
    }
    // On écrit seulement le mode dans sequence.txt : le watch daemon (seul maître)
    // arrête l'ancien contrôleur et lance le nouveau → un seul contrôleur, plus de
    // course qui bloque un ventilo/la RAM.
    function _writeSeq(arg) {
        applyProc.command = ["bash", "-c",
            "echo " + arg + " > '" + root._dir + "/script/conf/sequence.txt'"]
        applyProc.running = false
        applyProc.running = true
    }
    function _apply(cmd) {
        if (!cmd) return
        var parts = String(cmd).trim().split(/\s+/)
        var arg = parts[parts.length - 1]        // ex. "sequence_1", "off"
        root._writeSeq(arg)
        root.current = arg
    }
    // Nom de couleur wallust (color9, foreground…) → couleur éclaircie.
    function _wc(name) {
        var c
        if (!name) c = Appearance.colors.accent
        else if (name === "foreground") c = Appearance.colors.fg
        else c = Appearance.colors["color" + (name.indexOf("color") === 0 ? name.substring(5) : "11")]
        if (!c) c = Appearance.colors.accent
        return Qt.lighter(c, 1.25)
    }

    // ── Luminosité ─────────────────────────────────────────────────────────────
    // Écrite dans conf/brightness.txt, relue en direct par le moteur (par frame) →
    // les modes animés suivent en live ; on ré-applique le mode courant au
    // relâchement pour que les couleurs fixes se mettent aussi à jour.
    property int brightness: 100
    function setBrightness(v) {
        root.brightness = Math.round(Math.max(0, Math.min(100, v)))
        bwThrottle.restart()
    }
    function _writeBrightness() {
        bwProc.command = ["bash", "-c",
            "echo " + root.brightness + " > '" + root._dir + "/script/conf/brightness.txt'"]
        bwProc.running = false
        bwProc.running = true
    }
    function reapplyCurrent() {
        root._writeBrightness()
        // Couleurs fixes : ne relisent pas la luminosité en continu → re-déclencher
        // le mode. Modes animés : luminosité live, inutile (évite un flicker).
        if (root.current.indexOf("fixed_") === 0)
            root._writeSeq(root.current)
    }
    property var _bwProc: Process { id: bwProc }
    property var _bwThrottle: Timer { id: bwThrottle; interval: 60; onTriggered: root._writeBrightness() }
    property var _bwFile: FileView {
        path: "file://" + root._dir + "/script/conf/brightness.txt"
        onLoaded: { var v = parseInt(text()); if (!isNaN(v)) root.brightness = v }
    }
    // Suit le mode réellement actif (écrit par le contrôleur) → nom à jour même
    // s'il a été changé ailleurs.
    property var _seqFile: FileView {
        path: "file://" + root._dir + "/script/conf/sequence.txt"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { var v = text().trim(); if (v) root.current = v }
    }

    onVisibleChanged: if (visible && !root.loaded && !root.loading) _load()
    Component.onCompleted: if (visible) _load()

    property var _backendProc: Process {
        id: backendProc
        command: ["python3", root._dir + "/backend.py"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text)
                    root.modes = (d && d.modes) ? d.modes : []
                } catch (e) { root.modes = [] }
                root.loading = false
                root.loaded  = true
            }
        }
    }
    property var _applyProc: Process { id: applyProc }

    // Tiroir à droite : "" (fermé) ou "custom" (couleur + effet OpenRGB)
    property string drawer: ""

    // ── Custom : une couleur + un effet → « custom_<effet>_<#RRGGBB> » (OpenRGB_Controller.py) ──
    readonly property var effects: [["fixe", "Fixe", "󰝤"], ["respiration", "Respiration", "󰧞"],
        ["pulsation", "Pulsation", "󰣐"], ["vague", "Vague", "󰼸"], ["rotation", "Rotation", "󰑓"]]
    readonly property var presets: ["#ff1f4b", "#ff7a00", "#ffd400", "#3dff6e", "#00e5ff",
                                    "#2f6bff", "#8a3dff", "#ff2bd6", "#ffffff"]
    property string customColor: "#8a3dff"
    property string customEffect: "respiration"
    function _effectName(key) {
        for (var i = 0; i < effects.length; i++) if (effects[i][0] === key) return effects[i][1]
        return key
    }
    function _openCustom() {
        if (root.current.indexOf("custom_") === 0) {   // reprend le réglage en cours
            var p = root.current.split("_")
            root.customEffect = p[1]; root.customColor = p.slice(2).join("_")
        }
        root.drawer = "custom"
    }
    function _applyCustom() {
        var arg = "custom_" + root.customEffect + "_" + root.customColor
        root._writeSeq(arg); root.current = arg
        root.drawer = ""
    }

    Column {
        anchors.fill: parent
        spacing: 12

        // En-tête : titre (gauche) · thème actif (centre) · Rafraîchir (droite)
        Item {
            width: parent.width
            height: 34

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10
                Text {
                    text: "󰌵  RGB"
                    font.family: Appearance.font.family; font.pixelSize: 18; font.weight: Font.Bold
                    color: Appearance.colors.fg
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: root.loading ? "chargement…" : (root.modes.length + " modes")
                    font.family: Appearance.font.family; font.pixelSize: 12
                    color: Appearance.colors.dim
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            // Thème actif, centré
            Text {
                anchors.centerIn: parent
                visible: root.currentName !== ""
                text: "󰐌  " + root.currentName
                font.family: Appearance.font.family; font.pixelSize: 25; font.weight: Font.Bold
                color: Appearance.colors.dim
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Rectangle {
                    width: 110; height: 32; radius: 8
                    color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.5)
                    border.color: Qt.rgba(1, 1, 1, 0.08); border.width: 1
                    Text {
                        anchors.centerIn: parent; text: "󰑐  Rafraîchir"
                        font.family: Appearance.font.family; font.pixelSize: 12; color: Appearance.colors.fg
                    }
                    MouseArea { anchors.fill: parent; onClicked: root._load() }
                }
            }
        }

        // ── Barre de luminosité ──────────────────────────────────────────────────
        Item {
            width: parent.width
            height: 40

            Row {
                anchors.fill: parent
                spacing: 14

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 30
                    text: root.brightness < 34 ? "󰃞" : (root.brightness < 67 ? "󰃟" : "󰃠")
                    font.family: Appearance.font.family; font.pixelSize: 26
                    color: Appearance.colors.accent
                }

                Rectangle {
                    id: track
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 30 - 46 - 28
                    height: 12; radius: 6
                    color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.6)
                    border.color: Qt.rgba(1, 1, 1, 0.08); border.width: 1

                    Rectangle {   // remplissage jusqu'au centre de la poignée
                        width: knob.x + knob.width / 2
                        height: parent.height; radius: parent.radius
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: ColorUtils.applyAlpha(Appearance.colors.dim, 0.55) }
                            GradientStop { position: 0.5; color: ColorUtils.applyAlpha(Appearance.colors.color4, 0.55) }
                            GradientStop { position: 1.0; color: Appearance.colors.accent }
                        }
                    }
                    Rectangle {   // poignée — reste toujours dans le track (0→100%)
                        id: knob
                        x: (track.width - width) * root.brightness / 100
                        anchors.verticalCenter: parent.verticalCenter
                        width: 24; height: 24; radius: 12
                        color: Qt.lighter(Appearance.colors.accent, 1.2)
                        border.color: Appearance.colors.bg; border.width: 2
                        scale: barArea.pressed ? 1.15 : 1
                        Behavior on scale { NumberAnimation { duration: Appearance.dur(90) } }
                    }
                    MouseArea {
                        id: barArea
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: 44                       // zone tactile confortable
                        preventStealing: true
                        onPressed:         (m) => root.setBrightness(m.x / track.width * 100)
                        onPositionChanged: (m) => root.setBrightness(m.x / track.width * 100)
                        onReleased:        root.reapplyCurrent()
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 46
                    horizontalAlignment: Text.AlignRight
                    text: root.brightness + "%"
                    font.family: "JetBrains Mono"; font.pixelSize: 15; font.weight: Font.Bold
                    color: Appearance.colors.fg
                }
            }
        }

        GridView {
            id: grid
            width: parent.width
            height: parent.height - 96
            clip: true
            cellWidth:  Math.floor(width / Math.max(1, Math.floor(width / 300)))
            cellHeight: 240
            model: root.modes
            boundsBehavior: Flickable.StopAtBounds

            delegate: Item {
                id: cell
                required property var modelData
                width: grid.cellWidth; height: grid.cellHeight
                readonly property color mcol: root._wc(modelData.icon_color)
                readonly property string arg: {
                    var p = String(modelData.command || "").trim().split(/\s+/)
                    return p[p.length - 1]
                }
                readonly property bool isActive: root.current !== "" && (root.current === arg
                                                 || (arg === "custom" && root.current.indexOf("custom_") === 0))
                readonly property bool isOff: arg === "off"

                Rectangle {
                    id: card
                    anchors { fill: parent; margins: 8 }
                    radius: 31
                    clip: true
                    color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.55)
                    border.color: cell.isActive ? cell.mcol : Qt.rgba(1, 1, 1, 0.08)
                    border.width: cell.isActive ? 2 : 1
                    scale: tapArea.pressed ? 0.96 : 1
                    Behavior on scale { NumberAnimation { duration: Appearance.dur(100); easing.type: Easing.OutCubic } }

                    Column {
                        anchors.fill: parent

                        // ── Preview : glow dans la couleur du mode + icône ──
                        Rectangle {
                            width: parent.width
                            height: Math.round(card.height * 0.54)
                            radius: 31
                            gradient: Gradient {
                                GradientStop { position: 0.0
                                    color: cell.isOff ? Qt.rgba(1,1,1,0.05)
                                                      : ColorUtils.applyAlpha(cell.mcol, 0.85) }
                                GradientStop { position: 1.0
                                    color: cell.isOff ? Qt.rgba(1,1,1,0.02)
                                                      : ColorUtils.applyAlpha(cell.mcol, 0.10) }
                            }

                            Rectangle {   // cercle icône
                                anchors.centerIn: parent
                                width: 62; height: 62; radius: 31
                                color: Qt.rgba(0, 0, 0, 0.30)
                                border.color: ColorUtils.applyAlpha(cell.isOff ? Appearance.colors.fg : cell.mcol, 0.7)
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.icon || "󰌵"
                                    font.family: Appearance.font.family; font.pixelSize: 30
                                    color: cell.isOff ? Appearance.colors.fg : "#ffffff"
                                }
                            }

                            // Pastille "actif"
                            Rectangle {
                                visible: cell.isActive
                                anchors { top: parent.top; right: parent.right; margins: 8 }
                                width: 22; height: 22; radius: 11
                                color: cell.mcol
                                Text {
                                    anchors.centerIn: parent; text: "󰄬"
                                    font.family: Appearance.font.family; font.pixelSize: 13
                                    color: Appearance.colors.bg
                                }
                            }
                        }

                        // ── Texte ──
                        Item {
                            width: parent.width
                            height: parent.height - Math.round(card.height * 0.54)
                            Column {
                                anchors { fill: parent; margins: 12 }
                                spacing: 3
                                Text {
                                    width: parent.width
                                    text: modelData.name || ""
                                    elide: Text.ElideRight
                                    font.family: Appearance.font.family; font.pixelSize: 15; font.weight: Font.Bold
                                    color: cell.isActive ? cell.mcol : Appearance.colors.fg
                                }
                                Text {
                                    width: parent.width
                                    text: modelData.description || ""
                                    wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                                    font.family: Appearance.font.family; font.pixelSize: 11
                                    color: Appearance.colors.dim
                                }
                            }
                        }
                    }

                    MouseArea {
                        id: tapArea
                        anchors.fill: parent
                        onClicked: cell.arg === "custom" ? root._openCustom() : root._apply(modelData.command)
                    }
                }
            }
        }
    }

    Text {
        anchors.centerIn: parent
        visible: root.modes.length === 0
        font.family: Appearance.font.family; font.pixelSize: 14
        color: Appearance.colors.dim
        text: root.loading ? "Chargement des modes…" : "Aucun mode RGB."
    }

    // ── Tiroir du réglage Custom ─────────────────────────────────────────────────────
    MouseArea {   // voile : un tap à côté ferme le tiroir
        anchors.fill: parent
        visible: root.drawer !== ""
        onClicked: root.drawer = ""
        onWheel: (w) => w.accepted = true
        Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.45) }
    }
    Rectangle {
        id: panel
        width: Math.min(620, root.width * 0.46)
        height: root.height
        y: 0
        x: root.drawer !== "" ? root.width - width : root.width + 20
        Behavior on x { NumberAnimation { duration: Appearance.dur(320); easing.type: Easing.OutCubic } }
        visible: x < root.width
        radius: 22
        color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.94)
        border.color: ColorUtils.applyAlpha(Appearance.colors.accent, 0.35); border.width: 1
        MouseArea { anchors.fill: parent }   // les taps dans le tiroir ne le ferment pas

        // en-tête du tiroir
        Item {
            id: phead
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
            height: 34
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "  Custom"
                font.family: Appearance.font.family; font.pixelSize: 18; font.weight: Font.Bold
                color: Appearance.colors.fg
            }
            Rectangle {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                width: 34; height: 34; radius: 17
                color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.08)
                Text { anchors.centerIn: parent; text: "󰅖"; font.family: Appearance.font.family; font.pixelSize: 16; color: Appearance.colors.fg }
                MouseArea { anchors.fill: parent; onClicked: root.drawer = "" }
            }
        }

        // ── Custom : couleur + effet ──
        Column {
            visible: root.drawer === "custom"
            anchors { left: parent.left; right: parent.right; top: phead.bottom; margins: 18 }
            spacing: 14

            // aperçu : la couleur choisie, animée comme l'effet
            Rectangle {
                id: swatch
                width: parent.width; height: 70; radius: 18
                color: Qt.rgba(0, 0, 0, 0.35)
                Rectangle {
                    id: glow
                    anchors.centerIn: parent
                    width: parent.width - 24; height: 34; radius: 17
                    color: root.customColor
                    SequentialAnimation on opacity {
                        running: root.drawer === "custom" && (root.customEffect === "respiration" || root.customEffect === "pulsation")
                        loops: Animation.Infinite
                        onRunningChanged: if (!running) glow.opacity = 1
                        NumberAnimation { to: 0.1; duration: root.customEffect === "pulsation" ? 220 : 2000; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 1; duration: root.customEffect === "pulsation" ? 160 : 2000; easing.type: Easing.InOutSine }
                        PauseAnimation { duration: root.customEffect === "pulsation" ? 600 : 0 }
                    }
                }
            }

            Text { text: "COULEUR"; font.family: Appearance.font.family; font.pixelSize: 11; font.letterSpacing: 2; color: Appearance.colors.dim }
            Flow {   // palette wallust (color1 → color15) puis teintes vives
                width: parent.width; spacing: 8
                Repeater {
                    model: 24
                    delegate: Rectangle {
                        required property int index
                        readonly property string hex: index < 15 ? String(Appearance.colors["color" + (index + 1)])
                                                                  : root.presets[index - 15]
                        width: 40; height: 40; radius: 20
                        color: hex
                        border.color: root.customColor.toLowerCase() === hex.toLowerCase() ? Appearance.colors.fg : Qt.rgba(1, 1, 1, 0.12)
                        border.width: root.customColor.toLowerCase() === hex.toLowerCase() ? 3 : 1
                        MouseArea { anchors.fill: parent; onClicked: root.customColor = parent.hex }
                    }
                }
            }
            // teinte libre : une bande de couleurs, on glisse le doigt
            Rectangle {
                id: hue
                width: parent.width; height: 26; radius: 13
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.000; color: "#ff0000" }
                    GradientStop { position: 0.167; color: "#ffff00" }
                    GradientStop { position: 0.333; color: "#00ff00" }
                    GradientStop { position: 0.500; color: "#00ffff" }
                    GradientStop { position: 0.667; color: "#0000ff" }
                    GradientStop { position: 0.833; color: "#ff00ff" }
                    GradientStop { position: 1.000; color: "#ff0000" }
                }
                MouseArea {
                    anchors.fill: parent
                    preventStealing: true
                    function pick(m) { root.customColor = String(Qt.hsva(Math.max(0, Math.min(0.999, m.x / width)), 1, 1, 1)) }
                    onPressed: (m) => pick(m)
                    onPositionChanged: (m) => pick(m)
                }
            }

            Text { text: "EFFET"; font.family: Appearance.font.family; font.pixelSize: 11; font.letterSpacing: 2; color: Appearance.colors.dim }
            Flow {
                width: parent.width; spacing: 8
                Repeater {
                    model: root.effects
                    delegate: Rectangle {
                        id: ef
                        required property var modelData
                        readonly property bool on: root.customEffect === modelData[0]
                        width: (parent.width - 16) / 3; height: 52; radius: 14
                        color: on ? ColorUtils.applyAlpha(Appearance.colors.accent, 0.22) : ColorUtils.applyAlpha(Appearance.colors.fg, 0.05)
                        border.color: on ? Appearance.colors.accent : Qt.rgba(1, 1, 1, 0.06)
                        border.width: on ? 2 : 1
                        Row {
                            anchors.centerIn: parent; spacing: 8
                            Text { text: ef.modelData[2]; font.family: Appearance.font.family; font.pixelSize: 18
                                   color: ef.on ? Appearance.colors.accent : Appearance.colors.fg; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: ef.modelData[1]; font.family: Appearance.font.family; font.pixelSize: 13; font.weight: Font.Bold
                                   color: ef.on ? Appearance.colors.accent : Appearance.colors.fg; anchors.verticalCenter: parent.verticalCenter }
                        }
                        MouseArea { anchors.fill: parent; onClicked: root.customEffect = ef.modelData[0] }
                    }
                }
            }
            Text {
                width: parent.width; wrapMode: Text.WordWrap
                visible: root.customEffect === "vague" || root.customEffect === "rotation"
                text: "Vague et Rotation animent les ventilateurs ; le reste garde la couleur pleine."
                font.family: Appearance.font.family; font.pixelSize: 11; color: Appearance.colors.dim
            }
            Rectangle {
                width: parent.width; height: 50; radius: 16
                color: Appearance.colors.accent
                Text { anchors.centerIn: parent; text: "Appliquer"; font.family: Appearance.font.family
                       font.pixelSize: 15; font.weight: Font.Bold; color: Appearance.colors.bg }
                MouseArea { anchors.fill: parent; onClicked: root._applyCustom() }
            }
        }
    }
}
