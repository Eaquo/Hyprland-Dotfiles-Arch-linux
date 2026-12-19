import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.core

// SessionPage — Réglages › Panneaux › Écran de session : style de l'écran de session ([session] style, lu par
// panels/SessionPanel.qml), thème et vitesse des menus Quick-Bar ([menu] style / speed), verrouillage ([lock]).
// Listes longues = SetDropdown (une rangée de 11 boutons débordait de la carte).
ColumnLayout {
    id: page
    spacing: 18

    // [valeur, libellé, description]
    readonly property var sessionStyles: [
        ["matrix",  "Matrix",    "pluie de code et invite de terminal"],
        ["minimal", "Minimal",   "grande heure, rien d'autre"],
        ["cyber",   "Netrunner", "écran « breach protocol » façon Cyberpunk"],
        ["jarvis",  "Jarvis",    "HUD avec réacteur au centre"],
        ["card",    "Carte",     "simple carte centrée"]
    ]
    readonly property var menuThemes: [
        ["",          "Comme l'écran de session"],
        ["matrix",    "Matrix"], ["cyber", "Netrunner"], ["jarvis", "Jarvis"], ["minimal", "Minimal (palette)"],
        ["card",      "Carte"], ["cyberpunk", "Cyberpunk 2077"], ["synthwave", "Synthwave"], ["amber", "Ambre"],
        ["holo",      "Hologramme"], ["glass", "Verre"], ["quickbar", "Quick-Bar"]
    ]
    readonly property string sessionStyle: String(Config.get("session.style", "matrix"))

    PageHeader { title: "Écran de session"; sub: "CTRL+ALT+P ou ⏻ dans la barre · [session], [menu], [lock] dans config.toml" }

    SetCard {
        title: "Écran de session"
        resetKeys: ["session.style"]
        SetRow {
            title: "Style"
            desc: (page.sessionStyles.find(s => s[0] === page.sessionStyle) || ["", "", ""])[2]
                  + " · le fond de l'écran de verrouillage suit ce style"
            SetDropdown {
                options: page.sessionStyles.map(s => [s[0], s[1]])
                current: page.sessionStyle
                onPicked: (v) => Config.set("session.style", v === "matrix" ? null : v)
            }
        }
        SetRow {
            title: "Aperçu"; desc: "ouvre l'écran de session (Échap pour revenir)"
            SetButton { label: "󰐥  Ouvrir"; onTap: Popups.sessionOpen = true }
        }
    }

    SetCard {
        title: "Menus Quick-Bar"
        resetKeys: ["menu.style", "menu.speed"]
        SetRow {
            title: "Thème"; desc: "lanceur (Super), scripts de jeux (SUPER+MAJ+G)… ; changeable aussi depuis l'en-tête de chaque menu"
            SetDropdown {
                options: page.menuThemes
                current: String(Config.get("menu.style", ""))
                onPicked: (v) => Config.set("menu.style", v === "" ? null : v)
            }
        }
        SetRow {
            title: "Ouverture"; desc: "instantanée comme rofi, rapide, ou avec l'animation complète"
            SetSeg {
                options: [["0", "Instantanée"], ["0.4", "Rapide"], ["1", "Complète"]]
                current: String(Config.get("menu.speed", 0.4))
                onPicked: (v) => Config.set("menu.speed", v === "0.4" ? null : Number(v))
            }
        }
    }

    SetCard {
        title: "Verrouillage"
        resetKeys: ["lock.auto_minutes", "lock.screen_off_minutes", "lock.video_inhibit", "lock.pause_media"]
        SetRow {
            title: "Verrouiller automatiquement après"; desc: "0 = jamais · un jeu ou une fenêtre en plein écran l'empêche aussi"
            SetSlider { implicitWidth: 300; from: 0; to: 60; step: 1; suffix: " min"; value: Number(Config.get("lock.auto_minutes", 0))
                        onMoved: (v) => Config.set("lock.auto_minutes", v === 0 ? null : v) }
        }
        SetRow {
            title: "Éteindre l'écran après"; desc: "0 = jamais"
            SetSlider { implicitWidth: 300; from: 0; to: 60; step: 1; suffix: " min"; value: Number(Config.get("lock.screen_off_minutes", 0))
                        onMoved: (v) => Config.set("lock.screen_off_minutes", v === 0 ? null : v) }
        }
        SetRow {
            title: "Pas de verrouillage pendant une vidéo"; desc: "film, YouTube, Jellyfin… en lecture ; la musique (Spotify) ne bloque pas"
            SetSwitch { on: Config.get("lock.video_inhibit", true) !== false
                        onToggled: Config.set("lock.video_inhibit", Config.get("lock.video_inhibit", true) !== false ? false : null) }
        }
        SetRow {
            title: "Mettre en pause au verrouillage"; desc: "musique et vidéos s'arrêtent quand l'écran se verrouille"
            SetSwitch { on: Config.get("lock.pause_media", true) !== false
                        onToggled: Config.set("lock.pause_media", Config.get("lock.pause_media", true) !== false ? false : null) }
        }
        SetRow {
            title: "Verrouiller maintenant"; desc: "SUPER+L"
            SetButton { label: "󰌾  Verrouiller"; onTap: Quickshell.execDetached(["qs", "-p", Quickshell.shellDir + "/shell.qml", "ipc", "call", "lock", "lock"]) }
        }
    }
}
