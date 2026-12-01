// Config created by Keyitdev https://github.com/Keyitdev/sddm-astronaut-theme
// Copyright (C) 2022-2024 Keyitdev
// Based on https://github.com/MarianArlt/sddm-sugar-dark
// Distributed under the GPLv3+ License https://www.gnu.org/licenses/gpl-3.0.html

import QtQuick 2.15
import QtQuick.Controls 2.15
import Qt5Compat.GraphicalEffects

Column {
    id: clock
    spacing: root.font.pointSize * 0.3
    width: parent.width / 2

    // En-tête (HYPRLAND) — style techy, espacé, en couleur d'accent
    Label {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: config.HeaderText !== ""
        font.pointSize: config.HeaderText !== "" ? root.font.pointSize * 1.3 : 0
        font.letterSpacing: root.font.pointSize * 0.7
        font.capitalization: Font.AllUppercase
        font.bold: true
        color: root.palette.highlight
        opacity: 0.9
        renderType: Text.QtRendering
        text: config.HeaderText
    }

    // Heure XXL avec halo néon (cyberpunk)
    Label {
        id: timeLabel
        anchors.horizontalCenter: parent.horizontalCenter
        font.pointSize: root.font.pointSize * 6
        font.bold: true
        color: root.palette.text
        renderType: Text.QtRendering
        layer.enabled: true
        layer.effect: Glow {
            color: root.palette.highlight
            radius: root.font.pointSize * 0.8
            samples: 25
            spread: 0.15
            transparentBorder: true
        }
        function updateTime() {
            text = new Date().toLocaleTimeString(Qt.locale(config.Locale), config.HourFormat == "long" ? Locale.LongFormat : config.HourFormat !== "" ? config.HourFormat : Locale.ShortFormat)
        }
    }

    // Date
    Label {
        id: dateLabel
        anchors.horizontalCenter: parent.horizontalCenter
        color: root.palette.text
        opacity: 0.8
        font.pointSize: root.font.pointSize * 1.5
        font.capitalization: Font.Capitalize
        renderType: Text.QtRendering
        function updateTime() {
            text = new Date().toLocaleDateString(Qt.locale(config.Locale), config.DateFormat == "short" ? Locale.ShortFormat : config.DateFormat !== "" ? config.DateFormat : Locale.LongFormat)
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: true
        onTriggered: {
            dateLabel.updateTime()
            timeLabel.updateTime()
        }
    }

    Component.onCompleted: {
        dateLabel.updateTime()
        timeLabel.updateTime()
    }
}
