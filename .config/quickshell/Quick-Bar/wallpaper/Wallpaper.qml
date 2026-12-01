import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import qs.core

// Wallpaper — fond Quickshell (layer background) affichant l'image fixe courante.
// Source du futur shader glitch. Un par écran (Variants).
//
// Wallpaper courant = cible du symlink ~/.config/rofi/.current_wallpaper.
// Réactivité : chaque changement de wallpaper régénère wallust (wal.json) → on
// relit le symlink → l'Image recharge (le chemin réel change).
Scope {
    id: root

    readonly property string _symlink: Quickshell.env("HOME") + "/.config/rofi/.current_wallpaper"
    property string wallPath: ""

    Process {
        id: readlinkProc
        command: ["readlink", "-f", root._symlink]
        stdout: SplitParser {
            onRead: function(line) {
                var p = line.trim()
                if (p !== "") { root.wallPath = p; WallpaperState.currentWall = p }
            }
        }
    }
    Component.onCompleted: readlinkProc.running = true

    // Changement direct depuis Quick-Bar (fond par espace de travail, sans passer par wallust)
    Connections {
        target: WallpaperState
        function onCurrentWallChanged() { if (WallpaperState.currentWall !== "" && !WallpaperState.videoMode) root.wallPath = WallpaperState.currentWall }
    }

    // Effet « mana » : masque + couleurs du personnage du fond (scripts/system/wall-mana.py, mis en cache dans
    // user_data/mana/ ; ~1 s la première fois pour une image, instantané ensuite). Préparé seulement si le thème est actif.
    property string manaField: ""
    readonly property bool manaOn: WallpaperState.glitchTheme === "mana" && wallPath !== "" && !WallpaperState.videoMode
    function prepareMana() {
        if (!manaOn) return
        manaProc.command = ["python3", "-I", Quickshell.shellDir + "/scripts/system/wall-mana.py", wallPath]
        manaProc.running = false; manaProc.running = true
    }
    onWallPathChanged: prepareMana()
    onManaOnChanged: prepareMana()
    Process {
        id: manaProc
        stdout: StdioCollector {
            onStreamFinished: {
                try { const d = JSON.parse(text); root.manaField = d.field; WallpaperState.manaColors = d.colors || [] }
                catch (e) { root.manaField = ""; WallpaperState.manaColors = [] }
            }
        }
    }

    // Signal universel de changement de wallpaper : wal.json régénéré par wallust
    FileView {
        path: "file://" + Quickshell.env("HOME") + "/.cache/wal/wal.json"
        watchChanges: true
        onFileChanged: { readlinkProc.running = false; readlinkProc.running = true }
    }

    Variants {
        // Sous le TouchPanel (opaque, plein écran), le fond du Xeneon ne se voit pas :
        // pas de fenêtre ni de texture pour lui tant que le panneau est allumé.
        model: ShellState.touchPanelOn
            ? Quickshell.screens.filter(s => !Config.isTouch(s))
            : Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData

            WlrLayershell.layer:     WlrLayer.Background
            WlrLayershell.namespace: "quickshell:wallpaper"
            exclusiveZone: -1
            // Mode vidéo (gslapper) : fenêtre transparente → la vidéo dessous s'affiche
            color: WallpaperState.videoMode ? "transparent" : "black"

            anchors { top: true; left: true; right: true; bottom: true }

            // Image source (cachée) — fournit la texture au shader
            Image {
                id: wallImage
                anchors.fill:  parent
                visible:       false
                // En mode vidéo (gslapper), le shader est masqué → inutile de garder
                // la texture pleine résolution en mémoire (×chaque moniteur).
                source:        (!WallpaperState.videoMode && root.wallPath !== "")
                                   ? ("file://" + root.wallPath) : ""
                fillMode:      Image.PreserveAspectCrop
                smooth:        true
                asynchronous:  true
                cache:         false
            }

            // Champ du personnage pour le thème « mana » (même recadrage que le fond)
            Image {
                id: manaImage
                anchors.fill: parent
                visible: false
                source: root.manaOn && root.manaField !== "" ? "file://" + root.manaField : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
            }

            // Wallpaper rendu via le shader glitch (passe-plat quand intensity == 0)
            ShaderEffect {
                id: glitch
                anchors.fill: parent
                visible: !WallpaperState.videoMode   // masqué quand une vidéo tourne

                property variant source:    wallImage
                property real     intensity: 0.0
                property real     time:      0.0
                property vector2d resolution: Qt.vector2d(width, height)
                // Couleur de l'effet = accent wallust, ou la couleur choisie dans l'onglet Wall
                property vector4d accent: Qt.vector4d(WallpaperState.fxColor.r,
                                                      WallpaperState.fxColor.g,
                                                      WallpaperState.fxColor.b, 1.0)
                // Thème « mana » : le contour du personnage, ses couleurs ou la couleur choisie (ignorés par les autres thèmes)
                property variant field: manaImage
                property color color1: WallpaperState.fxColor
                property color color2: WallpaperState.fxColor2

                // Thème d'animation = un .frag par thème (WallpaperState.themes)
                fragmentShader: Qt.resolvedUrl("shaders/" + WallpaperState.glitchTheme + ".frag.qsb")
            }

            // Fond entièrement caché (fenêtre plein écran sur cet écran) : l'animation est figée, plus aucune image
            // redessinée ; elle reprend telle quelle à la sortie du plein écran (rien de visible ne change)
            readonly property bool covered: !!Hyprland.monitorFor(win.modelData)?.activeWorkspace?.hasFullscreen

            // `time` avance seulement pendant un burst (coût nul au repos) et quand le fond est visible
            FrameAnimation {
                running: glitch.intensity > 0.001 && !win.covered
                onTriggered: glitch.time += frameTime * WallpaperState.glitchSpeed
            }

            // Mode continu : l'effet reste à l'intensité configurée (pas de bursts).
            // En jeu, tous les effets sont suspendus : le GPU va au jeu (le shader
            // repasse en simple passe-plat dès que l'intensité retombe à 0).
            readonly property bool fxAllowed: WallpaperState.glitchEnabled && !WallpaperState.videoMode
                                              && !GameMode.active
            readonly property bool continuous: fxAllowed && WallpaperState.glitchContinuous
            readonly property real holdLevel: continuous ? WallpaperState.glitchIntensity : 0
            onHoldLevelChanged: { burst.stop(); holdAnim.to = holdLevel; holdAnim.restart() }
            Component.onCompleted: if (continuous) glitch.intensity = holdLevel
            NumberAnimation { id: holdAnim; target: glitch; property: "intensity"; duration: 600; easing.type: Easing.InOutQuad }

            // Burst : intensité 0 → pic configuré → 0 sur la durée configurée
            SequentialAnimation {
                id: burst
                // Montée 15 % · palier 55 % · descente 30 % : sur un burst long, l'effet
                // reste à pleine intensité au lieu de s'effacer dès le départ.
                NumberAnimation { target: glitch; property: "intensity"; to: WallpaperState.glitchIntensity; duration: Math.round(WallpaperState.glitchDuration * 0.15); easing.type: Easing.OutQuad }
                PauseAnimation  { duration: Math.round(WallpaperState.glitchDuration * 0.55) }
                NumberAnimation { target: glitch; property: "intensity"; to: 0.0;                            duration: Math.round(WallpaperState.glitchDuration * 0.30); easing.type: Easing.InQuad }
            }

            // Déclenche le glitch ; l'intervalle configuré (± 30 %) est le REPOS entre
            // deux bursts : on y ajoute la durée du burst, sinon un effet long se
            // recouperait lui-même.
            Timer {
                id: glitchTimer
                running:  win.fxAllowed && !win.continuous && !win.covered
                repeat:   true
                interval: WallpaperState.glitchInterval
                onTriggered: {
                    burst.restart()
                    interval = WallpaperState.glitchDuration
                             + Math.round(WallpaperState.glitchInterval * (0.7 + Math.random() * 0.6))
                }
            }
        }
    }
}
