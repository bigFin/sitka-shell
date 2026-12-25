pragma ComponentBehavior: Bound

import qs.services
import qs.components
import "../../../../config"
import QtQuick
import QtQuick.Layouts

Item {
    id: root

    required property var workspace
    property bool popupActive: (WMService.wsContextAnchor === root) || (WMService.wsContextAnchor === workspace) || (WMService.wsContextType === "workspaces")

    Layout.alignment: Qt.AlignLeft | Qt.AlignTop
    Layout.fillWidth: true

    implicitWidth: Config.bar.workspaces.windowIconSize + Config.bar.workspaces.windowIconGap + (popupActive ? Config.bar.workspaces.windowContextWidth : 0)
    Behavior on implicitWidth {
        Anim {
            easing.bezierCurve: Config.appearance.anim.curves.emphasized
        }
    }

    z: popupActive ? 90 : 0

    RowLayout {
        id: content
        anchors.left: parent ? parent.left : undefined
        spacing: Config.appearance.padding.small

        Item {
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: Config.bar.workspaces.windowIconSize + Config.bar.workspaces.windowIconGap
            Layout.preferredHeight: Config.bar.workspaces.windowIconSize + Config.bar.workspaces.windowIconGap

            StyledText {
                id: indicator
                width: parent ? parent.width : 0
                anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined

                animate: true
                elide: Text.ElideRight
                maximumLineCount: 1
                text: {
                    const mode = Config.bar.workspaces.displayMode;
                    const number = String(root.workspace.wsIdx);
                    const name = String(root.workspace.workspaceData.name || "");

                    if (mode === "number")
                        return number;
                    if (mode === "name")
                        return name || number;
                    if (mode === "both")
                        return name ? `${number} ${name}` : number;

                    const label = Config.bar.workspaces.label || number;
                    const occupiedLabel = Config.bar.workspaces.occupiedLabel || label;
                    const activeLabel = Config.bar.workspaces.activeLabel || occupiedLabel;
                    return root.workspace.activeWsId === root.workspace.wsId ? activeLabel : root.workspace.isOccupied ? occupiedLabel : label;
                }

                color: root.workspace.activeWsId === root.workspace.wsId ? Colours.palette.m3onPrimary : (root.workspace.isOccupied ? Colours.palette.m3onSurface : Colours.palette.m3outlineVariant)
                verticalAlignment: Text.AlignVCenter
            }
        }

        Loader {
            // anchors.verticalCenter: parent.verticalCenter
            // anchors.left: parent.right
            // anchors.leftMargin: Config.appearance.padding.large
            active: root.popupActive
            sourceComponent: StyledText {
                color: root.workspace.activeWsId === root.workspace.wsId ? Colours.palette.m3onPrimary
                 : (root.workspace.isOccupied ? Colours.palette.m3onSurface : Colours.palette.m3outlineVariant)

                font.family: Config.appearance.font.family.mono
                text: root.workspace.workspaceData.name || "Workspace " + root.workspace.ws
            }
        }
        z: 1
    }

    Interaction {
        id: interactionArea
    }

    // --------------------------
    // Interaction / Drag Handling
    // --------------------------
    component Interaction: StateLayer {
        id: mouseArea
        anchors.fill: root
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: (Qt.PointingHandCursor)
        pressAndHoldInterval: Config.appearance.anim.durations.small

        radius: Config.appearance.rounding.small

        hoverEnabled: true

        onClicked: mouse => {
            if (mouse.button === Qt.RightButton) {
                const thing = root.workspace;
                const winds = WMService.getWindowsByWorkspaceIndex(thing.index);

                if (thing && winds) {
                    WMService.wsContextAnchor = thing;
                    WMService.wsContextType = "workspace";
                    root.workspace.windowPopoutSignal.requestWindowPopout();
                }
                return;
            }
            if (mouse.button === Qt.LeftButton) {
                const thing = root.workspace;
                if (WMService.isNiri) {
                    if (!thing.workspaceData.is_focused)
                        WMService.switchToWorkspace(thing.workspaceData);
                } else if (thing.activeWsId !== thing.wsId) {
                    WMService.switchToWorkspace(thing.wsId);
                }
                return;
            }
        }
    }
}
