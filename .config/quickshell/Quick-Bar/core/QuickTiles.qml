pragma Singleton
import QtQuick

// QuickTiles — tuiles des réglages rapides (pages/home/QuickSettings.qml : popup Dashboard + accueil du panneau tactile).
// Réglages › Dashboard › Réglages rapides. [quicksettings] dans config.toml :
//   tiles     = ["wifi", "bluetooth", …]   ordre des tuiles affichées (absente = toutes, ordre par défaut)
//   columns   = 0 | 2 | 3 | 4               0 = auto (3 sur une colonne large, 2 sur le popup étroit)
//   size      = "compact" | "normal" | "large"  hauteur des tuiles
//   style     = "full" | "name" | "icon"   icône + nom + détail (Wi-Fi, appareil…) / icône + nom / icône seule
QtObject {
    id: root
    // ordre par défaut ; key = nom utilisé dans QuickSettings.qml (tileGrid.comps)
    readonly property var all: [
        { key: "screen",    icon: "󰍹", label: "Écran de la barre" },
        { key: "touch",     icon: "󰦧", label: "Panneau tactile" },
        { key: "wifi",      icon: "󰤨", label: "Wi-Fi" },
        { key: "bluetooth", icon: "󰂱", label: "Bluetooth" },
        { key: "caffeine",  icon: "󰅶", label: "Caffeine (pas de veille)" },
        { key: "focus",     icon: "󱃕", label: "Mode focus" },
        { key: "dnd",       icon: "󰂛", label: "Ne pas déranger" },
        { key: "capture",   icon: "󰻂", label: "Capture d'écran" },
        { key: "coding",    icon: "󰖔", label: "Mode Coding" },
        { key: "filter",    icon: "󱡓", label: "Filtre d'écran" },
        { key: "config",    icon: "󰒓", label: "Réglages" },
        { key: "nightlight", icon: "󰖔", label: "Night Light (lumière chaude)" },
        { key: "hotspot",   icon: "󰀂", label: "Hotspot (partage de connexion)" },
        { key: "blur",      icon: "󰂵", label: "Flou des fenêtres" },
        { key: "opacity",   icon: "󰗘", label: "Transparence des fenêtres (et de kitty)" },
        { key: "power",     icon: "󰓅", label: "Profil d'alimentation" },
        { key: "jarvis",    icon: "󰚩", label: "JARVIS (clic droit : panneau)" }
    ]
    readonly property var shown: {
        const s = Config.get("quicksettings.tiles", null)
        return Array.isArray(s) ? s.filter(k => all.some(t => t.key === k)) : all.map(t => t.key)
    }
    readonly property int columns: Number(Config.get("quicksettings.columns", 0))
    readonly property string size: String(Config.get("quicksettings.size", "normal"))
    readonly property real ratio: size === "compact" ? 0.5 : size === "large" ? 0.9 : 0.7
    readonly property string style: String(Config.get("quicksettings.style", "full"))

    // liste pour SetOrderList : les tuiles affichées dans leur ordre, puis les masquées
    function orderItems() {
        const on = shown.map(k => Object.assign({ on: true }, all.find(t => t.key === k)))
        const off = all.filter(t => shown.indexOf(t.key) < 0).map(t => Object.assign({ on: false }, t))
        return on.concat(off)
    }
    function save(list) {
        const keys = list.filter(t => t.on).map(t => t.key)
        Config.set("quicksettings.tiles", keys.join() === all.map(t => t.key).join() ? null : keys)
    }
}
