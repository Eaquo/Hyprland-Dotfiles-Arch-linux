import QtQuick
import QtQuick.Layouts
import "." as T
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import qs.core
import qs.core.functions

// Windows — fenêtres ouvertes (onglet « window ») : liste à gauche, fiche à droite avec la capture en direct
// de la fenêtre choisie (comme ALT+TAB), son appli et son espace. Éléments : id = adresse 0x…, icon = classe.
T.List {
    id: w
    prefW: 1180
    listW: panel ? width * 0.5 : width
    countLabel: "fenêtres"
    hints: "↑↓ choisir  ·  entrée : aller sur la fenêtre"
    readonly property var it: menu.items[menu.cur] || null
    function toplevelFor(a) {
        const all = ToplevelManager.toplevels.values
        for (let i = 0; i < all.length; i++)
            if ("0x" + all[i].HyprlandToplevel?.address === a) return all[i]
        return null
    }
    T.PanelCard {
        ColumnLayout {
            anchors.fill: parent; anchors.margins: 18; spacing: 14
            ClippingRectangle {
                Layout.fillWidth: true; Layout.fillHeight: true; radius: 14
                color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.6)
                ScreencopyView {
                    id: shot
                    anchors.fill: parent; anchors.margins: 6
                    captureSource: w.it ? w.toplevelFor(w.it.id) : null
                    live: true
                }
                Image {
                    anchors.centerIn: parent
                    visible: !shot.hasContent
                    width: 96; height: 96; sourceSize: Qt.size(192, 192)
                    source: w.it ? w.menu.iconSrc(w.it.icon) : ""
                }
            }
            RowLayout {
                Layout.fillWidth: true; spacing: 14
                Image { Layout.preferredWidth: 44; Layout.preferredHeight: 44; sourceSize: Qt.size(96, 96)
                        source: w.it ? w.menu.iconSrc(w.it.icon) : "" }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 2
                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: w.it ? w.it.t : ""
                           font.family: Appearance.font.family; font.pixelSize: 17; font.weight: Font.Bold; color: Appearance.colors.fg }
                    Text { text: w.it ? (w.it.icon || "") + "  ·  " + (w.it.sub || "") : ""
                           font.family: Appearance.font.family; font.pixelSize: 12; color: Appearance.colors.dim }
                }
                T.PanelChip { glow: w.menu.glow; glyph: "󰁔"; label: "Aller  ↵"; strong: true; onTap: w.menu.choose(w.menu.cur) }
            }
        }
    }
}
