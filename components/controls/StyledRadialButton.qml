import qs.services
import "../../config"
import QtQuick
import ".."

StyledRect {
    id: root
    property color basecolor: Colours.palette.m3secondaryContainer
    property bool outlined: false
    color: outlined ? Colours.palette.m3surfaceContainerLow : disabled ? Colours.tPalette.m3surfaceContainerLow : basecolor
    property color onColor: Colours.palette.m3onSurface
    property alias disabled: stateLayer.disabled
    property alias icon: icon.text

    property real implicitSize: Config.appearance.font.size.normal
    property real iconSize: Config.appearance.font.size.small

    function onClicked(): void {
    }

    enableFillets: !outlined && Config.appearance.enableFilletEffects
    border.width: outlined ? 1 : 0
    border.color: Colours.palette.m3outlineVariant
    radius: Config.appearance.rounding.normal
    implicitWidth: root.implicitSize
    implicitHeight: root.implicitSize

    MaterialIcon {
        id: icon
        color: root.outlined ? (root.disabled ? Colours.palette.m3outline : Colours.palette.m3onSurface) : root.onColor
        font.pointSize: root.iconSize
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter

        opacity: icon.text && (root.outlined || stateLayer.containsMouse) ? 1 : 0
        Behavior on opacity {
            Anim {}
        }
    }

    StateLayer {
        id: stateLayer
        color: root.outlined ? Colours.palette.m3onSurface : root.onColor
        function onClicked(): void {
            parent.onClicked();
        }
    }
}
