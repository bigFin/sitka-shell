import qs.components
import qs.services
import "../../../config"
import qs.modules.launcher.services
import QtQuick
import "../../utilities/glassInk.mjs" as GlassInk

Item {
    id: root

    required property Actions.Action modelData
    required property var list
    property bool glassSurface: list?.glassSurface ?? false
    readonly property var glassInk: GlassInk.exposedInk(glassSurface, Colours.light)
    readonly property var exposedInk: backing.selected || backing.containsMouse || backing.pressed ? null : glassInk

    implicitHeight: Config.launcher.sizes.itemHeight

    anchors.left: parent?.left
    anchors.right: parent?.right

    ResultStateLayer {
        id: backing
        selected: root.ListView.isCurrentItem
        radius: Config.appearance.rounding.small

        function onClicked(): void {
            root.modelData?.onClicked(root.list);
        }
    }

    Item {
        anchors.fill: parent
        anchors.leftMargin: Config.appearance.padding.larger
        anchors.rightMargin: Config.appearance.padding.larger
        anchors.margins: Config.appearance.padding.smaller

        MaterialIcon {
            id: icon

            text: root.modelData?.icon ?? ""
            color: root.exposedInk?.primary ?? Colours.palette.m3onSurface
            font.pointSize: Config.appearance.font.size.extraLarge

            anchors.verticalCenter: parent.verticalCenter
        }

        Item {
            anchors.left: icon.right
            anchors.leftMargin: Config.appearance.spacing.normal
            anchors.verticalCenter: icon.verticalCenter

            implicitWidth: parent.width - icon.width
            implicitHeight: name.implicitHeight + desc.implicitHeight

            StyledText {
                id: name

                text: root.modelData?.name ?? ""
                color: root.exposedInk?.primary ?? Colours.palette.m3onSurface
                font.pointSize: Config.appearance.font.size.normal
            }

            StyledText {
                id: desc

                text: root.modelData?.desc ?? ""
                font.pointSize: Config.appearance.font.size.small
                color: root.exposedInk?.secondary ?? Colours.launcherSecondaryText

                elide: Text.ElideRight
                width: root.width - icon.width - Config.appearance.rounding.normal * 2

                anchors.top: name.bottom
            }
        }
    }
}
