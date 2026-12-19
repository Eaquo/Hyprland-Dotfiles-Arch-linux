import QtQuick
import qs.core
import qs.core.functions

// Bouton pastille des fiches de menu (Ouvrir, Lancer, Aller…) ; strong = action principale, à la couleur du menu.
Rectangle {
    id: chip
    property string glyph: ""
    property string label
    property bool strong: false
    property color glow: Appearance.colors.accent
    signal tap()
    implicitWidth: chipRow.implicitWidth + 26; implicitHeight: 34; radius: 17
    color: strong ? glow : chipMa.containsMouse ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.12) : ColorUtils.applyAlpha(Appearance.colors.fg, 0.05)
    border.width: strong ? 0 : 1; border.color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.1)
    Row { id: chipRow; anchors.centerIn: parent; spacing: 8
        Text { visible: chip.glyph !== ""; text: chip.glyph; font.family: Appearance.font.family; font.pixelSize: 14; anchors.verticalCenter: parent.verticalCenter
               color: chip.strong ? Appearance.textOn(chip.glow) : chip.glow }
        Text { text: chip.label; font.family: Appearance.font.family; font.pixelSize: 12; font.weight: chip.strong ? Font.Bold : Font.Normal
               anchors.verticalCenter: parent.verticalCenter; color: chip.strong ? Appearance.textOn(chip.glow) : Appearance.colors.fg } }
    MouseArea { id: chipMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: chip.tap() }
}
