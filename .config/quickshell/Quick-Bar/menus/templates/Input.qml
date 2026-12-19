import QtQuick
import QtQuick.Layouts
import "." as T
import qs.core
import qs.core.functions

// Input — une saisie libre (recherche web, calcul…). Entrée renvoie le texte tapé ;
// avec --live (LIVE dans un script), la sortie de la commande s'affiche dessous et Entrée renvoie la ligne choisie.
// Onglet « term » (menu à onglets) : style panel, fiche à droite avec la commande qui sera lancée.
T.List {
    id: inp
    prefW: 700
    rows: 6
    listW: panel ? width * 0.58 : width
    countLabel: "suggestions · historique et complétion fish"
    rowGlyph: panel && menu.req.live ? "󰆍" : ""
    hints: menu.req.live ? "↑↓ choisir  ·  ⇥ compléter  ·  entrée lancer  ·  maj+entrée dans un terminal" : "entrée valider"
    readonly property string cmd: (menu.items[menu.cur] || {}).t || menu.query
    T.PanelCard {
        visible: inp.panel
        ColumnLayout {
            anchors.fill: parent; anchors.margins: 22; spacing: 14
            Text { text: "COMMANDE"; font.family: Appearance.font.family; font.pixelSize: 11; font.letterSpacing: 2; color: Appearance.colors.dim }
            Rectangle {
                Layout.fillWidth: true; Layout.preferredHeight: cmdTxt.implicitHeight + 32; radius: 14
                color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.6)
                border.width: 1; border.color: ColorUtils.applyAlpha(inp.menu.glow, 0.35)
                Text {
                    id: cmdTxt
                    x: 16; y: 16; width: parent.width - 32
                    text: inp.cmd ? "<font color=\"" + inp.menu.glow + "\">❯</font> " + inp.cmd.replace(/&/g, "&amp;").replace(/</g, "&lt;") : "Tape une commande…"
                    textFormat: Text.StyledText; wrapMode: Text.WrapAnywhere
                    font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 16; color: Appearance.colors.fg
                }
            }
            Text { Layout.fillWidth: true; wrapMode: Text.WordWrap
                   text: "Lancée par fish (sa syntaxe marche) et ajoutée à ton historique fish."
                   font.family: Appearance.font.family; font.pixelSize: 12; color: Appearance.colors.dim }
            Item { Layout.fillHeight: true }
            Row {
                Layout.alignment: Qt.AlignHCenter; spacing: 10
                T.PanelChip { glow: inp.menu.glow; glyph: "󰐊"; label: "Lancer  ↵"; strong: true; onTap: inp.menu.accept(false) }
                T.PanelChip { glow: inp.menu.glow; glyph: "󰆍"; label: "Terminal  ⇧↵"; onTap: if (inp.cmd) inp.menu.finish(10, inp.cmd) }
            }
        }
    }
}
