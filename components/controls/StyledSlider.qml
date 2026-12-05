import qs.components
import qs.services
import "../../config"
import QtQuick
import QtQuick.Controls

Slider {
    id: root

    // An opt-in instrument face; one Slider still owns focus, drag and keys.
    property bool calibrated: false
    background: Item {
        Item {
            visible: root.calibrated
            anchors.fill: parent
            Rectangle {
                visible: root.visualFocus
                anchors.fill: parent; anchors.margins: -2
                color: "transparent"; border.width: 1; border.color: Colours.interactionInk
            }
            Rectangle {
                width: parent.width; height: 3; y: Math.floor(parent.height / 2) - 1
                color: Colours.jade ? Colours.palette.m3secondaryContainer : Colours.palette.m3outlineVariant
                Rectangle {
                    x: root.mirrored ? parent.width - width : 0
                    width: root.position * parent.width; height: parent.height
                    color: Colours.interactionInk
                }
            }
            Repeater {
                model: root.calibrated ? 9 : 0
                Rectangle {
                    required property int index
                    x: Math.round(index * (parent.width - 1) / 8)
                    y: Math.floor(parent.height / 2) + 4
                    width: 1; height: index % 4 === 0 ? 5 : 2
                    color: Colours.palette.m3outline
                }
            }
        }
        StyledRect {
            visible: !root.calibrated
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.topMargin: root.implicitHeight / 3
            anchors.bottomMargin: root.implicitHeight / 3

            implicitWidth: root.handle.x - root.implicitHeight / 6

            color: Colours.interactionInk
            radius: Config.appearance.rounding.full
            topRightRadius: root.implicitHeight / 15
            bottomRightRadius: root.implicitHeight / 15
        }

        StyledRect {
            visible: !root.calibrated
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            anchors.topMargin: root.implicitHeight / 3
            anchors.bottomMargin: root.implicitHeight / 3

            implicitWidth: parent.width - root.handle.x - root.handle.implicitWidth - root.implicitHeight / 6

            color: Colours.tPalette.m3surfaceContainer
            radius: Config.appearance.rounding.full
            topLeftRadius: root.implicitHeight / 15
            bottomLeftRadius: root.implicitHeight / 15
        }
    }

    handle: StyledRect {
        x: root.calibrated ? root.leftPadding + root.visualPosition * (root.availableWidth - width) : root.visualPosition * root.availableWidth - implicitWidth / 2
        y: root.calibrated ? Math.floor((root.height - height) / 2) : 0
        implicitWidth: root.calibrated ? 5 : root.implicitHeight / 4.5
        implicitHeight: root.calibrated ? 14 : root.implicitHeight
        enableFillets: !root.calibrated && Config.appearance.enableFilletEffects
        dithered: !root.calibrated
        color: root.calibrated && root.activeFocus ? Colours.palette.m3onSurface : Colours.interactionInk
        radius: root.calibrated ? 0 : Config.appearance.rounding.full

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton
            cursorShape: Qt.PointingHandCursor
        }
    }
}
