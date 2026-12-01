import QtQuick
import QtQuick.Layouts
import qs.core
import qs.core.functions

// SetOrderList — liste d'éléments à réordonner (glisser-déposer ou flèches) et activer (interrupteur).
// items = [{ key, icon, label, on, locked? }] ; edited(list) renvoie la liste complète modifiée.
ColumnLayout {
    id: ol
    property var items: []
    signal edited(var list)
    spacing: 6

    function _move(i, d) {
        const l = items.slice(), j = i + d
        if (j < 0 || j >= l.length) return
        const t = l[i]; l[i] = l[j]; l[j] = t
        edited(l)
    }
    // glisser-déposer : la ligne suit le pointeur, la ligne d'arrivée est soulignée, on dépose au relâchement
    property int dragFrom: -1
    property int dragTo: -1
    function _moveTo(i, j) {
        if (j < 0 || i === j) return
        const l = items.slice()
        l.splice(j, 0, l.splice(i, 1)[0])
        edited(l)
    }
    function _toggle(i) {
        const l = items.map(t => Object.assign({}, t))
        l[i].on = !l[i].on
        if (!l.some(t => t.on)) return          // garde au moins un élément actif
        edited(l)
    }

    Repeater {
        model: ol.items
        delegate: Rectangle {
            id: row
            required property var modelData
            required property int index
            Layout.fillWidth: true
            implicitHeight: 44; radius: 10
            color: ColorUtils.applyAlpha(Appearance.colors.fg, row.modelData.on ? 0.05 : 0.02)
            border.width: 1; border.color: ColorUtils.applyAlpha(Appearance.colors.fg, 0.08)
            opacity: dh.active ? 0.9 : row.modelData.on ? 1 : 0.55
            readonly property real pitch: implicitHeight + ol.spacing
            readonly property bool isTarget: ol.dragFrom >= 0 && ol.dragFrom !== row.index && ol.dragTo === row.index
            z: dh.active ? 10 : 0
            transform: Translate { y: dh.active ? dh.translation.y : 0 }
            // ligne d'arrivée : trait d'accent du côté où la ligne déplacée va s'insérer
            Rectangle {
                visible: row.isTarget
                x: 8; width: parent.width - 16; height: 2; radius: 1; color: Appearance.colors.accent
                y: ol.dragFrom > row.index ? -ol.spacing / 2 - 1 : parent.height + ol.spacing / 2 - 1
            }
            HoverHandler { cursorShape: dh.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor }
            DragHandler {
                id: dh
                target: null
                xAxis.enabled: false
                grabPermissions: PointerHandler.CanTakeOverFromAnything   // pris avant le défilement de la page
                onActiveChanged: {
                    if (active) { ol.dragFrom = row.index; ol.dragTo = row.index }
                    else { const f = ol.dragFrom, t = ol.dragTo; ol.dragFrom = -1; ol.dragTo = -1; ol._moveTo(f, t) }
                }
                onTranslationChanged: if (active)
                    ol.dragTo = Math.max(0, Math.min(ol.items.length - 1, row.index + Math.round(translation.y / row.pitch)))
            }
            RowLayout {
                anchors { fill: parent; leftMargin: 12; rightMargin: 10 }
                spacing: 10
                Text { text: "󰇙"; font.family: Appearance.font.family; font.pixelSize: 14; color: Appearance.colors.dim }   // poignée
                Text { text: (row.index + 1) + "."; font.family: Appearance.font.family; font.pixelSize: Appearance.font.small - 3; color: Appearance.colors.dim
                       Layout.preferredWidth: 22 }
                Text { text: row.modelData.icon || ""; font.family: Appearance.font.family; font.pixelSize: 16; color: Appearance.colors.accent }
                Text { Layout.fillWidth: true; text: row.modelData.label; elide: Text.ElideRight
                       font.family: Appearance.font.family; font.pixelSize: Appearance.font.small - 1; color: Appearance.colors.fg }
                Text { visible: !!row.modelData.note; text: row.modelData.note || ""
                       font.family: Appearance.font.family; font.pixelSize: Appearance.font.small - 4; color: Appearance.colors.dim }
                Arrow { glyph: "󰁝"; enabled: row.index > 0; onTap: ol._move(row.index, -1) }
                Arrow { glyph: "󰁅"; enabled: row.index < ol.items.length - 1; onTap: ol._move(row.index, 1) }
                SetSwitch { on: row.modelData.on; visible: !row.modelData.locked; onToggled: ol._toggle(row.index) }
            }
        }
    }

    component Arrow: Rectangle {
        id: ar
        property string glyph: ""
        signal tap()
        implicitWidth: 30; implicitHeight: 30; radius: 8
        opacity: enabled ? 1 : 0.25
        color: arMa.containsMouse && enabled ? ColorUtils.applyAlpha(Appearance.colors.fg, 0.12) : "transparent"
        Text { anchors.centerIn: parent; text: ar.glyph; font.family: Appearance.font.family; font.pixelSize: 15; color: Appearance.colors.fg }
        MouseArea { id: arMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (ar.enabled) ar.tap() }
    }
}
