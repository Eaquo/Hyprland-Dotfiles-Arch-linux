pragma Singleton
import QtQuick
import Quickshell

// Headphones — écouteurs filaires branchés sur la Scarlett (le Bose, en Bluetooth, est reconnu à part).
// Chaque modèle a ses presets EasyEffects « <Préfixe>-HIFI / -FPS / -Immersive » (~/.local/share/easyeffects/output).
//   [audio] iem = "ZS12" | "Hexa" | "KZ"   — choisi dans la page EQ (EqDash) ou Réglages › Audio
// Les listes de presets n'affichent que Flat + ceux du casque en cours (écouteurs choisis, ou Bose s'il est actif),
// et le mode jeu charge « <modèle>-FPS » (Bose-FPS si le Bose était actif).
QtObject {
    id: root
    // [préfixe des presets, nom affiché]
    readonly property var models: [
        ["ZS12", "KZ ZS12 Pro X"],
        ["Hexa", "Truthear Hexa"],
        ["KZ",   "KZ ZSN Pro X"]
    ]
    readonly property string iem: String(Config.get("audio.iem", "ZS12"))
    readonly property string iemName: (models.find(m => m[0] === iem) || [iem, iem])[1]

    // listes de presets : Flat + ceux du casque en cours — les écouteurs choisis, ou le Bose si c'est un preset Bose
    // qui est actif (le Bose se choisit par sa sortie audio, pas par cette liste) ; le preset actif reste toujours visible
    function owner(current) { return String(current || "").indexOf("Bose") === 0 ? "Bose" : iem }
    function visible(name, current) {
        return name === "Flat" || name === current || String(name).split("-")[0] === owner(current)
    }
    function filter(list, current) { return (list || []).filter(n => visible(n, current)) }
    function belongsToOther(name) { return !visible(name, "") }   // ancien nom, gardé pour compatibilité

    // preset du mode jeu : celui du Bose s'il était actif, sinon celui des écouteurs choisis
    function fpsFor(previousPreset) {
        return String(previousPreset).indexOf("Bose") === 0 ? "Bose-FPS" : iem + "-FPS"
    }

    // changer d'écouteurs : enregistre le choix et charge leur preset musique
    function select(key) {
        if (key === iem) return
        Config.set("audio.iem", key)
        Quickshell.execDetached(["python3", Quickshell.shellDir + "/scripts/audio/eq_control.py", "load_preset", key + "-HIFI"])
    }
}
