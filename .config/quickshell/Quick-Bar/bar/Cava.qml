pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.core
import qs.services

Item {
    id: root

    readonly property int barCount: 14
    readonly property int barW:     3
    readonly property int barGap:   2
    readonly property int innerGap: 5

    // Jaquette ronde visible dès qu'un lecteur est actif
    readonly property bool showArt: Appearance.mediaStatus !== "Stopped"
    readonly property int  artSize: implicitHeight

    readonly property int barsWidth: barCount * barW + (barCount - 1) * barGap

    implicitWidth:  barsWidth + (showArt ? artSize + innerGap : 0)
    implicitHeight: Appearance.bar.height - 12

    // Niveaux 0..7 tirés du cava partagé (services/CavaService.qml, 32 barres 0..100) : un seul processus cava
    // pour toute l'interface (avant, la barre lançait le sien en plus).
    readonly property var levels: {
        const b = CavaService.bars, out = [], n = barCount
        for (let i = 0; i < n; i++) {
            const lo = Math.floor(i * b.length / n), hi = Math.max(lo + 1, Math.floor((i + 1) * b.length / n))
            let m = 0
            for (let k = lo; k < hi; k++) m = Math.max(m, b[k] || 0)
            out.push(Math.round(m / 100 * 7))
        }
        return out
    }

    // Poller média permanent → alimente Appearance.media* (jaquette).
    // (MediaPlayerPopup ne met à jour que quand sa popup est ouverte.)
    Process {
        id: mediaInfoProc
        command: ["bash", Qt.resolvedUrl("../scripts/media/music_info.sh").toString().replace("file://", "")]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text.trim())
                    Appearance.mediaStatus  = d.status  || "Stopped"
                    Appearance.mediaArtPath = d.artPath || ""
                    Appearance.mediaTitle   = d.title   || ""
                    Appearance.mediaArtist  = d.artist  || ""
                } catch(e) {}
            }
        }
    }
    // Relu sur les événements MPRIS (natif) au lieu de toutes les 2 s : changement de morceau, lecture/pause,
    // pochette, lecteur qui apparaît ou disparaît. Le script garde la résolution de pochette (data:, YouTube…).
    Instantiator {
        model: Mpris.players
        onObjectAdded: mediaKick.restart()
        onObjectRemoved: mediaKick.restart()
        delegate: Connections {
            required property var modelData
            target: modelData
            function onPlaybackStateChanged() { mediaKick.restart() }
            function onTrackTitleChanged() { mediaKick.restart() }
            function onTrackArtistChanged() { mediaKick.restart() }
            function onTrackArtUrlChanged() { mediaKick.restart() }
        }
    }
    Timer { id: mediaKick; interval: 300; onTriggered: { mediaInfoProc.running = false; mediaInfoProc.running = true } }
    Timer { interval: 60000; running: true; repeat: true; triggeredOnStart: true; onTriggered: mediaKick.restart() }   // secours

    // Clic sur le Cava → ouvre/ferme le Dashboard (page home)
    MouseArea {
        anchors.fill: parent
        cursorShape:  Qt.PointingHandCursor
        z: 10
        onClicked: {
            var next = !Popups.dashboardOpen
            Popups.closeAll()
            Popups.dashboardOpen = next
        }
    }

    Row {
        anchors.centerIn: parent
        spacing: root.innerGap

        // ── Jaquette ronde ────────────────────────────────────────────────
        Item {
            id: art
            width:   root.artSize
            height:  root.artSize
            visible: root.showArt
            anchors.verticalCenter: parent.verticalCenter

            // Fallback ♪ quand pas de pochette
            Rectangle {
                anchors.fill: parent
                radius:       width / 2
                visible:      Appearance.mediaArtPath === ""
                color:        Qt.rgba(Appearance.colors.accent.r, Appearance.colors.accent.g, Appearance.colors.accent.b, 0.18)
                border.width: 1
                border.color: Qt.rgba(Appearance.colors.accent.r, Appearance.colors.accent.g, Appearance.colors.accent.b, 0.38)
                Text {
                    anchors.centerIn: parent
                    text:           "♪"
                    font.pixelSize: parent.width * 0.5
                    color:          Appearance.colors.accent
                }
            }

            // Masque circulaire pour l'image
            Rectangle {
                id:            artMask
                anchors.fill:  parent
                radius:        width / 2
                visible:       false
                layer.enabled: true
            }

            Image {
                anchors.fill:  parent
                source:        Appearance.mediaArtPath
                fillMode:      Image.PreserveAspectCrop
                smooth:        true
                cache:         true
                visible:       Appearance.mediaArtPath !== ""
                layer.enabled: true
                layer.effect: MultiEffect {
                    maskEnabled:      true
                    maskSource:       artMask
                    maskThresholdMin: 0.5
                    maskSpreadAtMin:  1.0
                }
            }
        }

        // ── Barres cava ───────────────────────────────────────────────────
        Row {
            spacing: root.barGap
            anchors.verticalCenter: parent.verticalCenter

            Repeater {
                model: root.barCount

                Item {
                    id: barSlot
                    required property int index
                    property real level: root.levels.length > index ? root.levels[index] / 7.0 : 0.0

                    width:  root.barW
                    height: root.implicitHeight

                    // Barre centrée verticalement (grandit vers le haut ET le bas),
                    // bout arrondi en pilule, opacité pilotée par l'amplitude.
                    Rectangle {
                        anchors.centerIn: parent
                        width:  root.barW
                        height: Math.max(root.barW, parent.height * barSlot.level)
                        radius: width / 2
                        color:  Appearance.specColor(barSlot.index / root.barCount + Appearance.specPhase)
                        opacity: 0.28 + 0.72 * barSlot.level

                        Behavior on height  { NumberAnimation { duration: Appearance.dur(50); easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: Appearance.dur(50) } }
                    }
                }
            }
        }
    }
}
