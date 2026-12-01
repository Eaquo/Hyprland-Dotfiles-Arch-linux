pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.core

// FocusMode — mode concentration (tuile « Focus » des réglages rapides, SUPER+F2 / IPC focus-toggle).
// À l'entrée, chaque point réglable dans [focus] (config.toml, true par défaut) ; tout revient à la sortie :
//   gaps     = fenêtres collées, sans marges (Hyprland general.gaps_in / gaps_out à 0)
//   dnd      = notifications coupées (sauf urgentes)
//   wall     = effet animé du fond d'écran coupé
//   hide_bar = barre masquée (bar/Bar.qml lit ShellState.focusMode)
QtObject {
    id: root
    readonly property bool active: ShellState.focusMode
    function opt(k) { return Config.get("focus." + k, true) !== false }

    property bool _dndWas: false
    property bool _wallWas: true
    property string _gapsIn: "4"
    property string _gapsOut: "8"

    function toggle() { active ? stop() : start() }

    function start() {
        if (active) return
        _dndWas = ShellState.dnd
        _wallWas = WallpaperState.glitchEnabled
        if (opt("dnd")) ShellState.dnd = true
        if (opt("wall")) WallpaperState.glitchEnabled = false
        if (opt("gaps")) { gapsRead.running = false; gapsRead.running = true }   // note les marges, puis les met à 0
        ShellState.focusMode = true
        Island.show({ title: "Mode focus", sub: "SUPER+F2 pour en sortir", glyph: "󱃕", accent: Appearance.colors.accent })
    }

    function stop() {
        if (!active) return
        if (opt("dnd")) ShellState.dnd = _dndWas
        if (opt("wall")) WallpaperState.glitchEnabled = _wallWas
        if (opt("gaps")) _gaps(_gapsIn, _gapsOut)
        ShellState.focusMode = false
        Island.show({ title: "Mode focus terminé", glyph: "󰍻", accent: Appearance.colors.accent })
    }

    // config Lua : `hyprctl keyword` n'existe plus → hl.config ; getoption renvoie "4 4 4 4" (css) → 1re valeur
    function _gaps(i, o) {
        Quickshell.execDetached(["hyprctl", "eval", "hl.config({ general = { gaps_in = " + i + ", gaps_out = " + o + " } })"])
    }
    property var _gapsRead: Process {
        id: gapsRead
        command: ["sh", "-c", "hyprctl getoption general:gaps_in -j | jq -r .css; hyprctl getoption general:gaps_out -j | jq -r .css"]
        stdout: StdioCollector {
            onStreamFinished: {
                const l = text.trim().split("\n").map(x => x.trim().split(/\s+/)[0])
                if (/^\d+$/.test(l[0] || "")) root._gapsIn = l[0]
                if (/^\d+$/.test(l[1] || "")) root._gapsOut = l[1]
                root._gaps(0, 0)
            }
        }
    }
}
