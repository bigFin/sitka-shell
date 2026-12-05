pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as Controls
import qs.services
import qs.components
import "../../config"

Controls.Button {
    id: root
    property bool flatEntry: false
    property bool emphasized: false
    property var swatch: []
    property string marker: ""
    readonly property color ink: emphasized ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
    hoverEnabled: true
    implicitWidth: Math.ceil(metrics.advanceWidth(text)) + 2 * horizontalPadding
    FontMetrics { id: metrics; font: root.font }
    implicitHeight: 32
    horizontalPadding: 10
    verticalPadding: 0
    font.family: Config.appearance.font.family.sans
    font.pointSize: Config.appearance.font.size.small
    Accessible.name: marker ? text + ", " + marker : text
    Keys.onReturnPressed: e => { if (!e.isAutoRepeat) click(); }
    Keys.onEnterPressed: e => { if (!e.isAutoRepeat) click(); }
    background: Rectangle {
        radius: root.flatEntry ? 0 : Config.appearance.rounding.small
        color: root.emphasized ? Colours.interactionInk : root.flatEntry ? Colours.palette.m3surfaceContainerHigh : Colours.palette.m3surface
        border.width: root.activeFocus ? 2 : 0
        border.color: Colours.jade && !root.emphasized ? Colours.interactionInk : root.ink
        Rectangle {
            anchors.fill: parent; radius: parent.radius
            color: root.ink; opacity: root.down ? 0.12 : root.hovered ? 0.06 : 0
        }
    }
    contentItem: Row {
        spacing: 8
        Rectangle {
            visible: root.swatch.length === 2
            width: 34; height: 18; anchors.verticalCenter: parent.verticalCenter
            radius: 3; color: root.swatch[0] ?? "transparent"
            border.color: Qt.alpha(root.ink, 0.4)
            Rectangle {
                x: 6; y: 5; width: 13; height: 8; radius: 1
                color: root.swatch[1] ?? "transparent"
            }
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            width: root.availableWidth - (root.swatch.length ? 42 : 0) - (status.visible ? status.width + 8 : 0)
            text: root.text; font: root.font; color: root.ink; elide: Text.ElideRight
            Accessible.ignored: true
        }
        StyledText {
            id: status
            visible: !!root.marker; anchors.verticalCenter: parent.verticalCenter
            text: root.marker; color: root.ink; Accessible.ignored: true
        }
    }
}
