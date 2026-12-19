import QtQuick
import QtQuick.Layouts
import "." as T
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.core
import qs.core.functions

// Files — fichiers (liste : nom + dossier) et fiche à droite : en-tête (type, nom, taille, date),
// aperçu (image ou début du texte), boutons Ouvrir / Dossier. Chemin : métadonnée `path`, sinon `id`, sinon le texte.
T.List {
    id: f
    prefW: 1180
    hints: "↑↓ choisir  ·  maj+↑↓ ou molette : aperçu  ·  entrée ouvrir  ·  ctrl+entrée ouvrir avec"
    function scrollPreview(d) { flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, flick.contentY + d * 120)) }
    rows: 11
    minRows: 11
    listW: panel ? width * 0.58 : width * 0.46
    pathRows: panel
    countLabel: "fichiers"
    readonly property var it: menu.items[menu.cur] || null
    readonly property string path: { const p = it ? (it.path || it.id || it.t) : ""; return p.startsWith("/") ? p : "" }
    readonly property bool isImg: /\.(png|jpe?g|webp|gif|bmp|svg)$/i.test(path)
    property string info: ""
    onPathChanged: {
        prev.text = ""; info = ""
        if (!path) return
        if (!isImg) { cat.command = ["sh", "-c", 'case "$1" in *.txt|*.md|*.log) head -c 60000 "$1" ;; *) file -b "$1" | grep -qi text && head -c 60000 "$1" || file -b "$1" ;; esac', "_", path]; cat.running = true }
        st.command = ["sh", "-c", 'stat -c "%s %Y" "$1"', "_", path]; st.running = true
    }
    Process { id: cat; stdout: StdioCollector { onStreamFinished: prev.text = text } }
    Process { id: st; stdout: StdioCollector { onStreamFinished: {
        const p = text.trim().split(" "); if (p.length < 2) return
        const b = Number(p[0]), u = ["o", "Ko", "Mo", "Go"]; let i = 0, v = b
        while (v >= 1024 && i < 3) { v /= 1024; i++ }
        f.info = (i ? v.toFixed(1).replace(".", ",") : v) + " " + u[i] + "  ·  " + Qt.formatDateTime(new Date(Number(p[1]) * 1000), "dd/MM/yyyy HH:mm")
    } } }

    T.PanelCard {
        ColumnLayout {
            anchors.fill: parent; anchors.margins: 18; spacing: 12
            RowLayout {
                Layout.fillWidth: true; spacing: 14
                Text { text: f.path ? f.fileGlyph(f.path) : ""; font.family: Appearance.font.family; font.pixelSize: 34; color: f.menu.glow }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 2
                    Text { Layout.fillWidth: true; elide: Text.ElideMiddle; text: f.path ? f.baseName(f.path) : ""
                           font.family: Appearance.font.family; font.pixelSize: 19; font.weight: Font.Bold; color: Appearance.colors.fg }
                    Text { Layout.fillWidth: true; elide: Text.ElideMiddle; text: !f.panel && f.it && f.it.sub ? f.it.sub        // sub : un libellé à la place du chemin
                                 : (f.path ? f.dirName(f.path) : "") + (f.info ? "  ·  " + f.info : "")
                           font.family: Appearance.font.family; font.pixelSize: 11; color: Appearance.colors.dim }
                }
            }
            ClippingRectangle {
                Layout.fillWidth: true; Layout.fillHeight: true; radius: 14
                color: ColorUtils.applyAlpha(Appearance.colors.bg, 0.55)
                Image {
                    anchors.fill: parent; anchors.margins: 8
                    visible: f.isImg
                    source: f.isImg ? "file://" + f.path : ""
                    fillMode: Image.PreserveAspectFit; asynchronous: true
                    sourceSize: Qt.size(900, 900)
                }
                Flickable {
                    id: flick
                    visible: !f.isImg
                    anchors.fill: parent; anchors.margins: 14
                    contentWidth: prev.implicitWidth; contentHeight: prev.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    Behavior on contentY { NumberAnimation { duration: Appearance.dur(140); easing.type: Easing.OutCubic } }
                    Text {
                        id: prev
                        font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12
                        color: Appearance.colors.fg; opacity: 0.85
                        wrapMode: Text.NoWrap; textFormat: Text.PlainText
                        onTextChanged: flick.contentY = 0
                    }
                }
                Rectangle {   // barre de défilement
                    visible: !f.isImg && flick.contentHeight > flick.height
                    x: parent.width - 8; y: flick.y + flick.visibleArea.yPosition * flick.height
                    width: 4; height: Math.max(24, flick.visibleArea.heightRatio * flick.height); radius: 2
                    color: ColorUtils.applyAlpha(f.menu.glow, 0.6)
                }
            }
            Row {
                visible: f.panel
                Layout.alignment: Qt.AlignHCenter; spacing: 10
                T.PanelChip { glow: f.menu.glow; glyph: "󰏌"; label: "Ouvrir  ↵"; strong: true; onTap: f.menu.choose(f.menu.cur) }
                T.PanelChip { glow: f.menu.glow; glyph: "󰉋"; label: "Dossier"
                       onTap: { Quickshell.execDetached(["xdg-open", f.path.replace(/\/[^/]*$/, "")]); f.menu.finish(1, "") } }
            }
        }
    }
}
