import QtQuick
import qs.core
import qs.core.functions

// Fiche à droite des menus à onglets (List en mode panel : Files, Input, Windows) : carte arrondie,
// placée dans l'emplacement `side` de List.
Rectangle {
    x: 16; width: parent.width - 16; height: parent.height
    radius: 20; clip: true
    color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.04)
    border.width: 1; border.color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.08)
}
