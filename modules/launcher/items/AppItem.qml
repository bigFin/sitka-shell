import "../services"
import qs.components
import qs.services
import "../../../config"
import Quickshell
import Quickshell.Widgets
import QtQuick

Item {
    id: root

    required property var modelData
    required property PersistentProperties visibilities

    implicitHeight: Config.launcher.sizes.itemHeight

    Accessible.name: modelData?.name ?? ""
    Accessible.role: Accessible.ListItem
    Accessible.selectable: true
    Accessible.selected: ListView.isCurrentItem

    anchors.left: parent?.left
    anchors.right: parent?.right

    ResultStateLayer {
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
                font.weight: Colours.instrumentTop && root.ListView.isCurrentItem ? Font.DemiBold : Font.Normal
                font.pointSize: Config.appearance.font.size.normal
            }

            StyledText {
                id: comment

                text: (root.modelData?.comment || root.modelData?.genericName || root.modelData?.name) ?? ""
                font.pointSize: Config.appearance.font.size.small
                color: Colours.launcherSecondaryText

                elide: Text.ElideRight
                width: root.width - icon.width - Config.appearance.rounding.normal * 2

                anchors.top: name.bottom
            }
        }
    }
}
