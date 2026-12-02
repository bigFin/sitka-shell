import qs.components
import qs.components.containers
import qs.components.filedialog
import qs.services
import "../../config"
import qs.utils
import "../../utils/scripts/keyboardActivation.js" as KeyboardActivation
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Sitka
import QtQuick

Item {
    id: root
    anchors.fill: parent

    function ensureVisible(item: Item): void {
        scroll.cancelFlick();
        const top = item.mapToItem(scroll.contentItem, 0, 0).y;
        if (top < scroll.contentY) scroll.contentY = top;
        else if (top + item.height > scroll.contentY + scroll.height)
            scroll.contentY = Math.min(top, top + item.height - scroll.height);
    }

    property FileSystemModel defaultWallpapersModel: FileSystemModel {
        path: Paths.config + "/Images"
        filter: FileSystemModel.Images
        recursive: true
    }

    Component {
        id: wallpaperTile

        Item {
            id: tile
            required property FileSystemEntry modelData

            width: contentCol.width - 2 * contentCol.padding
            height: 150
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Set wallpaper: %1").arg(modelData.relativePath)
            Accessible.onPressAction: activate()
            Keys.onReturnPressed: event => KeyboardActivation.invoke(event, activate)
            Keys.onEnterPressed: event => KeyboardActivation.invoke(event, activate)
            Keys.onSpacePressed: event => KeyboardActivation.invoke(event, activate)

            function activate(): void {
                Wallpapers.setWallpaper(modelData.path);
            }

            onActiveFocusChanged: if (activeFocus) root.ensureVisible(tile)

            Item {
                anchors.fill: parent
                anchors.margins: 2
                clip: true

                Image {
                    anchors.fill: parent
                    source: tile.modelData.path
                    fillMode: Image.PreserveAspectCrop
                }

                StateLayer {
                    radius: Config.appearance.rounding.normal
                    function onClicked(): void { tile.activate(); }
                }

                // Two tones keep the indicator distinct on both dark and light photos.
                Rectangle {
                    anchors.fill: parent
                    visible: tile.activeFocus
                    color: "transparent"
                    border.color: "black"
                    border.width: 2

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: parent.border.width
                        color: "transparent"
                        border.color: "white"
                        border.width: 2
                    }
                }
            }
        }
    }

    StyledFlickable {
        id: scroll
        anchors.fill: parent
        contentHeight: contentCol.height
        clip: true

        Column {
            id: contentCol
            width: parent.width
            spacing: Config.appearance.spacing.normal
            padding: Config.appearance.padding.large

            StyledText {
                text: qsTr("Options")
                font.bold: true
                color: Colours.palette.m3onSurface
                font.pointSize: Config.appearance.font.size.large
            }

            // Use System Background Button
            StyledRect {
                width: parent.width
                height: 50
                radius: Config.appearance.rounding.normal
                color: Colours.tPalette.m3surfaceContainerHigh

                Row {
                    anchors.centerIn: parent
                    spacing: Config.appearance.spacing.normal
                    
                    MaterialIcon {
                        text: "delete"
                        color: Colours.palette.m3error
                        font.pointSize: Config.appearance.font.size.large
                    }
                    
                    StyledText {
                        text: qsTr("Use System Background")
                        font.bold: true
                        color: Colours.palette.m3onSurface
                    }
                }

                StateLayer {
                    radius: parent.radius
                    onClicked: Wallpapers.setWallpaper("")
                }
            }

            // Browse Button
            StyledRect {
                width: parent.width
                height: 50
                radius: Config.appearance.rounding.normal
                color: Colours.tPalette.m3surfaceContainerHigh
                
                FileDialog {
                     id: fileDialog
                     title: qsTr("Select a wallpaper")
                     filterLabel: qsTr("Image files")
                     filters: Images.validImageExtensions
                     onAccepted: path => Wallpapers.setWallpaper(path)
                }

                Row {
                    anchors.centerIn: parent
                    spacing: Config.appearance.spacing.normal
                    
                    MaterialIcon {
                        text: "folder_open"
                        color: Colours.palette.m3primary
                        font.pointSize: Config.appearance.font.size.large
                    }
                    
                    StyledText {
                        text: qsTr("Browse Files...")
                        font.bold: true
                        color: Colours.palette.m3onSurface
                    }
                }

                StateLayer {
                    radius: parent.radius
                    onClicked: fileDialog.open()
                }
            }

            // Papertoy Shader Background Section
            StyledText {
                text: qsTr("Shader Background (Papertoy)")
                font.bold: true
                color: Colours.palette.m3onSurface
                font.pointSize: Config.appearance.font.size.large
                topPadding: Config.appearance.padding.large
            }

            Row {
                id: modes
                width: parent.width - 2 * contentCol.padding
                spacing: Config.appearance.spacing.small

                Repeater {
                    model: ["off", "on", "auto"]
                    delegate: StyledRect {
                        id: choice
                        required property string modelData
                        readonly property bool selected: Papertoy.mode === modelData
                        readonly property string label: modelData === "off" ? qsTr("Off") : modelData === "on" ? qsTr("On") : qsTr("Auto")
                        width: (modes.width - 2 * modes.spacing) / 3
                        height: 40
                        radius: Config.appearance.rounding.normal
                        color: selected ? Colours.palette.m3primaryContainer : Colours.tPalette.m3surfaceContainerHigh
                        enableFillets: false // Keep the keyboard focus border visible in every theme.
                        border.width: activeFocus ? 2 : 0
                        border.color: selected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                        activeFocusOnTab: true
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: qsTr("Papertoy: %1").arg(label)
                        Accessible.checkable: true
                        Accessible.checked: selected
                        Accessible.onPressAction: selectMode()
                        Keys.onReturnPressed: event => KeyboardActivation.invoke(event, selectMode)
                        Keys.onEnterPressed: event => KeyboardActivation.invoke(event, selectMode)
                        Keys.onSpacePressed: event => KeyboardActivation.invoke(event, selectMode)
                        onActiveFocusChanged: if (activeFocus) root.ensureVisible(choice)
                        function selectMode(): void { Papertoy.setMode(modelData); }
                        StyledText {
                            anchors.centerIn: parent
                            text: choice.label
                            font.bold: choice.selected
                            color: choice.selected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                        }
                        StateLayer { radius: choice.radius; onClicked: choice.selectMode() }
                    }
                }
            }

            StyledText { text: qsTr("Auto runs only when plugged in."); color: Colours.palette.m3onSurfaceVariant }

            StyledText {
                text: !Papertoy.currentShaderPath ? qsTr("Choose a shader to start the wallpaper.")
                    : Papertoy.running ? qsTr("Shader running") : qsTr("Shader stopped")
                color: Colours.palette.m3onSurfaceVariant
            }

            // Current Shader Path Display
            StyledRect {
                width: parent.width
                height: shaderPathCol.implicitHeight + Config.appearance.padding.normal * 2
                radius: Config.appearance.rounding.normal
                color: Colours.tPalette.m3surfaceContainerHigh
                visible: Papertoy.currentShaderPath !== ""

                Column {
                    id: shaderPathCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: Config.appearance.padding.normal
                    spacing: Config.appearance.spacing.small

                    StyledText {
                        text: qsTr("Current Shader")
                        font.bold: true
                        color: Colours.palette.m3onSurfaceVariant
                        font.pointSize: Config.appearance.font.size.small
                    }

                    StyledText {
                        width: parent.width
                        text: Paths.shortenHome(Papertoy.currentShaderPath)
                        color: Colours.palette.m3onSurface
                        elide: Text.ElideMiddle
                    }
                }
            }

            // Browse Shader Button
            StyledRect {
                width: parent.width
                height: 50
                radius: Config.appearance.rounding.normal
                color: Colours.tPalette.m3surfaceContainerHigh
                
                FileDialog {
                    id: shaderFileDialog
                    title: qsTr("Select a shader")
                    filterLabel: qsTr("GLSL shader files")
                    filters: ["*.glsl", "*.frag", "*.vert"]
                    onAccepted: path => Papertoy.setShaderPath(path)
                }

                Row {
                    anchors.centerIn: parent
                    spacing: Config.appearance.spacing.normal
                    
                    MaterialIcon {
                        text: "folder_open"
                        color: Colours.palette.m3secondary
                        font.pointSize: Config.appearance.font.size.large
                    }
                    
                    StyledText {
                        text: qsTr("Browse Shaders...")
                        font.bold: true
                        color: Colours.palette.m3onSurface
                    }
                }

                StateLayer {
                    radius: parent.radius
                    onClicked: shaderFileDialog.open()
                }
            }

            StyledText {
                text: qsTr("Default Wallpapers")
                font.bold: true
                color: Colours.palette.m3onSurface
                font.pointSize: Config.appearance.font.size.large
                topPadding: Config.appearance.padding.large
            }

            Repeater {
                model: root.defaultWallpapersModel.entries
                delegate: wallpaperTile
            }

            StyledText {
                text: qsTr("User Wallpapers")
                font.bold: true
                color: Colours.palette.m3onSurface
                font.pointSize: Config.appearance.font.size.large
                topPadding: Config.appearance.padding.large
            }

            Repeater {
                model: Wallpapers.list
                delegate: wallpaperTile
            }
        }
    }
}