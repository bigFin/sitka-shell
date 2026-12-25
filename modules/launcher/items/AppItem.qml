import "../services"
import qs.components
import qs.services
import "../../../config"
import Quickshell
import Quickshell.Widgets
import QtQuick
import "../../utilities/glassInk.mjs" as GlassInk

Item {
    id: root

    required property var modelData
    required property PersistentProperties visibilities
    property bool glassSurface: ListView.view?.glassSurface ?? false
    readonly property var glassInk: GlassInk.exposedInk(glassSurface, Colours.light)
    readonly property var exposedInk: backing.selected || backing.containsMouse || backing.pressed ? null : glassInk

    implicitHeight: Config.launcher.sizes.itemHeight

    Accessible.name: modelData?.name ?? ""
    Accessible.role: Accessible.ListItem
    Accessible.selectable: true
    Accessible.selected: ListView.isCurrentItem

    anchors.left: parent?.left
    anchors.right: parent?.right

    ResultStateLayer {
        id: backing
        selected: root.ListView.isCurrentItem
        radius: Config.appearance.rounding.small

        function onClicked(): void {
            Apps.launch(root.modelData);
            root.visibilities.launcher = false;
        }
    }

    Item {
        anchors.fill: parent
        anchors.leftMargin: Config.appearance.padding.larger
        anchors.rightMargin: Config.appearance.padding.larger
        anchors.margins: Config.appearance.padding.smaller

        IconImage {
            id: icon

            source: Quickshell.iconPath(root.modelData?.icon, "image-missing")
            implicitSize: parent.height * 0.8

            anchors.verticalCenter: parent.verticalCenter
        }

        Item {
            anchors.left: icon.right
            anchors.leftMargin: Config.appearance.spacing.normal
            anchors.verticalCenter: icon.verticalCenter

            implicitWidth: parent.width - icon.width
            implicitHeight: name.implicitHeight + comment.implicitHeight

            StyledText {
                id: name

                text: root.modelData?.name ?? ""
                color: root.exposedInk?.primary ?? Colours.palette.m3onSurface
                font.weight: Colours.instrumentTop && root.ListView.isCurrentItem ? Font.DemiBold : Font.Normal
                font.pointSize: Config.appearance.font.size.normal
            }

            StyledText {
                id: comment

                text: (root.modelData?.comment || root.modelData?.genericName || root.modelData?.name) ?? ""
                font.pointSize: Config.appearance.font.size.small
                color: root.exposedInk?.secondary ?? Colours.launcherSecondaryText

                elide: Text.ElideRight
                width: root.width - icon.width - Config.appearance.rounding.normal * 2

                anchors.top: name.bottom
            }
        }
    }
}
