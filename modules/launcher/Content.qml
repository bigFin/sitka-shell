pragma ComponentBehavior: Bound

import "services"
import qs.components
import qs.components.controls
import qs.services
import "../../config"
import Quickshell
import QtQuick

Item {
    id: root

    required property var wrapper
    required property PersistentProperties visibilities
    required property var panels
    property bool glassSurface: false

    readonly property int padding: Config.appearance.padding.large
    readonly property int rounding: Config.appearance.rounding.large

    implicitWidth: listWrapper.width + padding * 2
    implicitHeight: searchWrapper.height + listWrapper.height + padding * 2

    anchors.top: parent.top
    anchors.horizontalCenter: parent.horizontalCenter

    Item {
        id: listWrapper

        implicitWidth: list.width
        implicitHeight: list.height + root.padding

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: searchWrapper.top
        anchors.bottomMargin: root.padding

        ContentList {
            id: list

            wrapper: root.wrapper
            visibilities: root.visibilities
            panels: root.panels
            search: search
            padding: root.padding
            rounding: root.rounding
            glassSurface: root.glassSurface
        }
    }

    StyledRect {
        id: searchWrapper

        dithered: !Colours.instrumentTop
        enableFillets: !Colours.instrumentTop && Config.appearance.enableFilletEffects
        color: Colours.instrumentTop ? Colours.palette.m3surfaceContainerLowest : Colours.tPalette.m3surfaceContainer
        border.width: Colours.instrumentTop ? 1 : 0
        border.color: !search.activeFocus ? Colours.palette.m3outlineVariant : Colours.jade ? Colours.interactionInk : Colours.instrumentLip
        radius: Colours.instrumentTop ? 2 : Config.appearance.rounding.small

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: root.padding

        implicitHeight: Math.max(searchIcon.implicitHeight, search.implicitHeight, clearIcon.implicitHeight)

        MaterialIcon {
            id: searchIcon

            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: root.padding

            text: "search"
            color: Colours.palette.m3onSurfaceVariant
        }

        StyledTextField {
            id: search
            Accessible.name: qsTr("Search launcher")
            font.pointSize: Colours.instrumentTop ? Config.appearance.font.size.normal : Config.appearance.font.size.smaller

            // Keep the blink without repainting the drawer throughout a fade.
            animateCursorOpacity: false

            anchors.left: searchIcon.right
            anchors.right: clearIcon.left
            anchors.leftMargin: Config.appearance.spacing.small
            anchors.rightMargin: Config.appearance.spacing.small

            topPadding: Config.appearance.padding.larger
            bottomPadding: Config.appearance.padding.larger

            // EverforestLight keeps the legacy dark container; use its variant ink when opaque.
            color: Colours.themeName === "EverforestLight" && !Colours.transparency.enabled ? Colours.palette.m3onSurfaceVariant : Colours.palette.m3onSurface
            placeholderTextColor: Colours.launcherSecondaryText
            placeholderText: qsTr("Type \"%1\" for commands").arg(Config.launcher.actionPrefix)

            // A click promotes a hover preview (or a revoked monitor) without
            // intercepting the TextField's own pointer handling.
            onPressed: root.visibilities.setDrawer("launcher", true, "explicit")

            onAccepted: {
                const currentItem = list.currentList?.currentItem;
                if (currentItem) {
                    if (list.showWallpapers) {
                        Wallpapers.setWallpaper(currentItem.modelData.path);
                        root.visibilities.launcher = false;
                    } else if (text.startsWith(Config.launcher.actionPrefix)) {
                        if (text.startsWith(`${Config.launcher.actionPrefix}calc `))
                            currentItem.onClicked();
                        else
                            currentItem.modelData.onClicked(list.currentList);
                    } else {
                        Apps.launch(currentItem.modelData);
                        root.visibilities.launcher = false;
                    }
                }
            }

            Keys.onUpPressed: list.currentList?.decrementCurrentIndex()
            Keys.onDownPressed: list.currentList?.incrementCurrentIndex()
            Keys.onEscapePressed: root.visibilities.launcher = false

            Keys.onPressed: event => {
                if ((event.key === Qt.Key_Left || event.key === Qt.Key_Right)
                    && (event.modifiers === Qt.NoModifier || event.modifiers === Qt.KeypadModifier)
                    && !inputMethodComposing && list.showWallpapers && list.currentList?.filterQuery === "") {
                    if (event.key === Qt.Key_Left)
                        list.currentList.decrementCurrentIndex();
                    else
                        list.currentList.incrementCurrentIndex();
                    event.accepted = true;
                    return;
                }

                if (!Config.launcher.vimKeybinds)
                    return;

                if (event.modifiers & Qt.ControlModifier) {
                    if (event.key === Qt.Key_J) {
                        list.currentList?.incrementCurrentIndex();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_K) {
                        list.currentList?.decrementCurrentIndex();
                        event.accepted = true;
                    }
                } else if (event.key === Qt.Key_Tab) {
                    list.currentList?.incrementCurrentIndex();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
                    list.currentList?.decrementCurrentIndex();
                    event.accepted = true;
                }
            }

            Connections {
                target: root.visibilities

                function onLauncherChanged(): void {
                    if (root.visibilities.launcher)
                        search.focus = true;
                    else {
                        // The carousel loader can outlive the drawer's close event.
                        if (list.showWallpapers)
                            list.currentList?.stopPreview();
                        search.text = "";
                        const current = list.currentList;
                        if (current)
                            current.currentIndex = 0;
                    }
                }

                function onSessionChanged(): void {
                    if (root.visibilities.launcher && !root.visibilities.session)
                        search.focus = true;
                }
            }
        }

        MaterialIcon {
            id: clearIcon

            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: root.padding

            width: search.text ? implicitWidth : implicitWidth / 2
            opacity: {
                if (!search.text)
                    return 0;
                if (mouse.pressed)
                    return 0.7;
                if (mouse.containsMouse)
                    return 0.8;
                return 1;
            }

            text: "close"
            color: Colours.palette.m3onSurfaceVariant

            MouseArea {
                id: mouse

                anchors.fill: parent
                hoverEnabled: true
                cursorShape: search.text ? Qt.PointingHandCursor : undefined

                onClicked: search.text = ""
            }

            Behavior on width {
                Anim {
                    duration: Config.appearance.anim.durations.small
                }
            }

            Behavior on opacity {
                Anim {
                    duration: Config.appearance.anim.durations.small
                }
            }
        }
    }
}
