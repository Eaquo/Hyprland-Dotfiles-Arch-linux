// Config created by Keyitdev https://github.com/Keyitdev/sddm-astronaut-theme
// Copyright (C) 2022-2024 Keyitdev
// Based on https://github.com/MarianArlt/sddm-sugar-dark
// Distributed under the GPLv3+ License https://www.gnu.org/licenses/gpl-3.0.html

import QtQuick 2.15
import QtQuick.Layouts 1.15
import QtQuick.Controls 2.15
import Qt5Compat.GraphicalEffects
import QtMultimedia 6.2
import Qt.labs.folderlistmodel 2.15
import "Components"

Pane {
    id: root

    height: config.ScreenHeight || Screen.height
    width: config.ScreenWidth || Screen.ScreenWidth

    LayoutMirroring.enabled: config.ForceRightToLeft == "true" ? true : Qt.application.layoutDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true

    padding: config.ScreenPadding
    palette.button: "transparent"

    property string randomColor: selectRandomColor()

    palette.highlight: randomColor
    palette.highlightedText: config.OverrideTextFieldColor !== "" ? config.OverrideTextFieldColor : root.palette.highlight
    palette.text: randomColor
    palette.buttonText: randomColor
    palette.window: config.BackgroundColor

    font.family: config.Font
    font.pointSize: config.FontSize !== "" ? config.FontSize : parseInt(height / 80)
    focus: true

    property bool leftleft: config.HaveFormBackground == "true" &&
    config.PartialBlur == "false" &&
    config.FormPosition == "left" &&
    config.BackgroundImageHAlignment == "left"

    property bool leftcenter: config.HaveFormBackground == "true" &&
    config.PartialBlur == "false" &&
    config.FormPosition == "left" &&
    config.BackgroundImageHAlignment == "center"

    property bool rightright: config.HaveFormBackground == "true" &&
    config.PartialBlur == "false" &&
    config.FormPosition == "right" &&
    config.BackgroundImageHAlignment == "right"

    property bool rightcenter: config.HaveFormBackground == "true" &&
    config.PartialBlur == "false" &&
    config.FormPosition == "right" &&
    config.BackgroundImageHAlignment == "center"

    // --- Multi-écran : formulaire sur l'écran principal seulement ---
    property bool formOnPrimaryOnly: config.FormOnPrimaryOnly == "true"
    // Nom de l'écran qui portera le formulaire, résolu de façon SÛRE parmi les écrans
    // ACTIFS (voir resolvePrimaryName). Garantit qu'exactement un écran actif matche,
    // même si l'écran configuré (ex DP-1) est débranché → jamais de lockout.
    property string primaryScreenName: resolvePrimaryName()
    property bool isPrimaryScreen: Screen.name === primaryScreenName
    // Sur les écrans secondaires on masque saisie + boutons power (l'horloge/vidéo restent).
    property bool showFormInputs: !formOnPrimaryOnly || isPrimaryScreen

    // Citation cyberpunk affichée à l'accueil (synchronisée entre écrans comme la couleur).
    property string greetingQuote: selectRandomQuote()

    // Résout le nom de l'écran principal parmi les écrans ACTIFS. Comme Qt.application.screens
    // est identique pour toutes les instances de Main.qml, chaque écran calcule le même
    // résultat → exactement un écran matche, jamais zéro (donc jamais de lockout).
    function resolvePrimaryName() {
        var screens = Qt.application.screens;
        if (!screens || screens.length === 0)
            return Screen.name; // ultime secours : cet écran-ci

        // 1. Le nom configuré, s'il est réellement présent (branché/actif)
        if (config.PrimaryScreenName && config.PrimaryScreenName !== "") {
            for (var i = 0; i < screens.length; i++)
                if (screens[i].name === config.PrimaryScreenName)
                    return screens[i].name;
        }
        // 2. Sinon, l'écran situé en (0,0)
        for (var j = 0; j < screens.length; j++)
            if (screens[j].virtualX === 0 && screens[j].virtualY === 0)
                return screens[j].name;
        // 3. Repli garanti : le premier écran actif
        return screens[0].name;
    }

    function selectRandomColor() {
        // Palette cyberpunk néon (avec un écho de tes tons wallust chauds/teal)
        var colors = [
            "#00E5FF", // cyan néon
            "#FF3D9A", // magenta néon
            "#B06BFF", // violet électrique
            "#54F2C8", // teal électrique (nod à ton #98C3AF)
            "#FFB627", // ambre néon (nod à ton orange chaud)
            "#F5F749"  // jaune acide (nod à ton doré)
        ];

        // Synchronisé entre écrans MAIS varie à chaque session : on sème sur l'instant
        // de démarrage (paquets de 3 s). Les écrans chargent Main.qml quasi simultanément
        // → même paquet → même couleur ; mais chaque login se fait à un instant différent
        // → couleur différente à chaque fois.
        var seed = Math.floor(Date.now() / 3000);
        return colors[seed % colors.length];
    }

    function selectRandomQuote() {
        var quotes = [
            "Wake up, samurai.",
            "The future is now.",
            "Stay sharp, stay alive.",
            "Ghost in the machine.",
            "Reality is just bad code.",
            "Neon never sleeps.",
            "Jack in.",
            "Trust your instincts, not the net."
        ];
        // Même graine que la couleur → même citation sur tous les écrans, change à chaque session.
        var seed = Math.floor(Date.now() / 3000);
        return quotes[seed % quotes.length];
    }

    // Scan automatique du dossier Video/ — plus besoin de maintenir une liste à la main.
    function selectRandomVideo() {
        var count = videoFolderModel.count;
        if (count <= 0) {
            // Dossier vide : on reste sur l'image de fond (config.Background)
            videoPlayer.source = "";
            return;
        }

        var randomIndex = Math.floor(Math.random() * count);

        // Rôle "fileUrl" en Qt6 ; "fileURL" en Qt5 ; sinon on reconstruit depuis filePath.
        var url = videoFolderModel.get(randomIndex, "fileUrl");
        if (url === undefined)
            url = videoFolderModel.get(randomIndex, "fileURL");
        if (url === undefined) {
            var p = videoFolderModel.get(randomIndex, "filePath");
            if (p !== undefined)
                url = "file://" + p;
        }

        if (url !== undefined && url !== "")
            videoPlayer.source = url;
    }

    FolderListModel {
        id: videoFolderModel
        folder: Qt.resolvedUrl("Video")
        nameFilters: ["*.mp4", "*.MP4", "*.webm", "*.mkv"]
        showDirs: false
        sortField: FolderListModel.Name
        onStatusChanged: {
            if (status === FolderListModel.Ready)
                selectRandomVideo();
        }
    }

    Item {
        id: sizeHelper

        anchors.fill: parent
        height: parent.height
        width: parent.width

        MediaPlayer {
            id: videoPlayer
            source: ""
            videoOutput: videoOutput
            loops: MediaPlayer.Infinite

            onErrorChanged: {
                console.log("Video Error: " + errorString)
            }

            onSourceChanged: {
                if (source !== "") {
                    play()
                }
            }
        }

        VideoOutput {
            id: videoOutput
            anchors.fill: parent
            fillMode: VideoOutput.PreserveAspectCrop
            z: backgroundImage.z + 1
        }

        Rectangle {
            id: tintLayer
            anchors.fill: parent
            width: parent.width
            height: parent.height
            color: "black"
            opacity: config.DimBackgroundImage
            z: videoOutput.z + 1
        }

        // Dégradé cinématique : assombrit le côté du formulaire pour la lisibilité,
        // en laissant la vidéo visible de l'autre côté.
        Rectangle {
            id: cinematicVignette
            anchors.fill: parent
            z: tintLayer.z + 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop {
                    position: 0.0
                    color: config.FormPosition == "right" ? "#00000000" : "#cc000000"
                }
                GradientStop { position: 0.45; color: "#00000000" }
                GradientStop {
                    position: 1.0
                    color: config.FormPosition == "right" ? "#cc000000" : "#00000000"
                }
            }
        }

        Rectangle {
            id: formBackground
            anchors.fill: form
            anchors.centerIn: form
            color: root.palette.window
            visible: config.HaveFormBackground == "true" ? true : false
            opacity: config.PartialBlur == "true" ? 0.3 : 1
            z: cinematicVignette.z + 1
        }

        LoginForm {
            id: form

            height: virtualKeyboard.state == "visible" ? parent.height - virtualKeyboard.implicitHeight : parent.height
            width: parent.width / 2.5
            anchors.horizontalCenter: config.FormPosition == "center" ? parent.horizontalCenter : undefined
            anchors.left: config.FormPosition == "left" ? parent.left : undefined
            anchors.right: config.FormPosition == "right" ? parent.right : undefined
            virtualKeyboardActive: virtualKeyboard.state == "visible" ? true : false
            showInputs: root.showFormInputs
            z: formBackground.z + 1
        }

        Button {
            id: vkb
            onClicked: virtualKeyboard.switchState()
            visible: root.showFormInputs && virtualKeyboard.status == Loader.Ready && config.ForceHideVirtualKeyboardButton == "false"
            anchors.bottom: parent.bottom
            anchors.bottomMargin: implicitHeight
            anchors.horizontalCenter: form.horizontalCenter
            z: form.z + 1
            contentItem: Text {
                text: config.TranslateVirtualKeyboardButton || "Virtual Keyboard"
                color: parent.visualFocus ? palette.highlight : palette.text
                font.pointSize: root.font.pointSize * 0.8
            }
            background: Rectangle {
                id: vkbbg
                color: "transparent"
            }
        }

        // Pastille indicative bas-droite : rappel du raccourci TTY quand la session plante.
        // (Purement visuel : un thème SDDM ne peut pas changer de VT lui-même.)
        Rectangle {
            id: ttyHint
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: root.font.pointSize * 1.5
            height: ttyRow.implicitHeight + root.font.pointSize
            width: ttyRow.implicitWidth + root.font.pointSize * 2
            radius: config.RoundCorners || 0
            color: Qt.rgba(1, 1, 1, 0.06)
            border.color: Qt.rgba(1, 1, 1, 0.15)
            border.width: 1
            visible: root.showFormInputs
            z: form.z + 2
            opacity: hintMouse.containsMouse ? 1 : 0.6
            Behavior on opacity { NumberAnimation { duration: 150 } }

            Row {
                id: ttyRow
                anchors.centerIn: parent
                spacing: root.font.pointSize * 0.6

                Text {
                    text: "" // icône terminal (Nerd Font)
                    font.family: root.font.family
                    font.pointSize: root.font.pointSize
                    color: root.palette.highlight
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: "Ctrl+Alt+F2"
                    font.family: root.font.family
                    font.pointSize: root.font.pointSize * 0.85
                    color: root.palette.text
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            MouseArea {
                id: hintMouse
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.NoButton // indicatif, laisse passer les clics
            }
        }

        Loader {
            id: virtualKeyboard
            source: "Components/VirtualKeyboard.qml"
            state: "hidden"
            property bool keyboardActive: item ? item.active : false
            onKeyboardActiveChanged: keyboardActive ? state = "visible" : state = "hidden"
            width: parent.width
            z: vkb.z + 1
            function switchState() { state = state == "hidden" ? "visible" : "hidden" }
            states: [
                State {
                    name: "visible"
                    PropertyChanges {
                        target: form
                        systemButtonVisibility: false
                        clockVisibility: false
                    }
                    PropertyChanges {
                        target: virtualKeyboard
                        y: root.height - virtualKeyboard.height
                        opacity: 1
                    }
                },
                State {
                    name: "hidden"
                    PropertyChanges {
                        target: virtualKeyboard
                        y: root.height - root.height/4
                        opacity: 0
                    }
                }
            ]
            transitions: [
                Transition {
                    from: "hidden"
                    to: "visible"
                    SequentialAnimation {
                        ScriptAction {
                            script: {
                                virtualKeyboard.item.activated = true;
                                Qt.inputMethod.show();
                            }
                        }
                        ParallelAnimation {
                            NumberAnimation {
                                target: virtualKeyboard
                                property: "y"
                                duration: 100
                                easing.type: Easing.OutQuad
                            }
                            OpacityAnimator {
                                target: virtualKeyboard
                                duration: 100
                                easing.type: Easing.OutQuad
                            }
                        }
                    }
                },
                Transition {
                    from: "visible"
                    to: "hidden"
                    SequentialAnimation {
                        ParallelAnimation {
                            NumberAnimation {
                                target: virtualKeyboard
                                property: "y"
                                duration: 100
                                easing.type: Easing.InQuad
                            }
                            OpacityAnimator {
                                target: virtualKeyboard
                                duration: 100
                                easing.type: Easing.InQuad
                            }
                        }
                        ScriptAction {
                            script: {
                                Qt.inputMethod.hide();
                            }
                        }
                    }
                }
            ]
        }

        Image {
            id: backgroundImage

            height: parent.height
            width: config.HaveFormBackground == "true" && config.FormPosition != "center" && config.PartialBlur != "true" ? parent.width - formBackground.width : parent.width
            anchors.left: leftleft ||
            leftcenter ?
            formBackground.right : undefined

                anchors.right: rightright ||
                rightcenter ?
                formBackground.left : undefined

                    horizontalAlignment: config.BackgroundImageHAlignment == "left" ?
                    Image.AlignLeft :
                    config.BackgroundImageHAlignment == "right" ?
                    Image.AlignRight : Image.AlignHCenter

                    verticalAlignment: config.BackgroundImageVAlignment == "top" ?
                    Image.AlignTop :
                    config.BackgroundImageVAlignment == "bottom" ?
                    Image.AlignBottom : Image.AlignVCenter

                    source: config.background || config.Background
                    fillMode: config.ScaleImageCropped == "true" ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                    asynchronous: true
                    cache: true
                    clip: true
                    mipmap: true
        }

        MouseArea {
            anchors.fill: backgroundImage
            onClicked: parent.forceActiveFocus()
        }

        ShaderEffectSource {
            id: blurMask

            sourceItem: backgroundImage
            width: form.width
            height: parent.height
            anchors.centerIn: form
            sourceRect: Qt.rect(x,y,width,height)
            visible: config.FullBlur == "true" || config.PartialBlur == "true" ? true : false
        }

        GaussianBlur {
            id: blur

            height: parent.height
            width: config.FullBlur == "true" ? parent.width : form.width
            source: config.FullBlur == "true" ? backgroundImage : blurMask
            radius: config.BlurRadius
            samples: config.BlurRadius * 2 + 1
            cached: true
            anchors.centerIn: config.FullBlur == "true" ? parent : form
            visible: config.FullBlur == "true" || config.PartialBlur == "true" ? true : false
        }
    }
}
