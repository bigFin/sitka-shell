pragma ComponentBehavior: Bound

import qs.components
import qs.services
import "../../../config"
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts

Controls.Button {
    id: root

    property string reading: ""
    property string annotation: ""
    property bool actionLabel: false
    property string glyph: ""
    property string trailingIcon: ""
    property var swatch: []
    property bool selected: false
    property int minimumHeight: 30
    property var shelfInk: null
    readonly property color primaryInk: shelfInk?.primary ?? Colours.palette.m3onSurface
    readonly property color secondaryInk: shelfInk?.secondary ?? Colours.palette.m3onSurfaceVariant

    hoverEnabled: true
    horizontalPadding: Config.appearance.padding.small
    verticalPadding: 4
    implicitWidth: implicitContentWidth + leftPadding + rightPadding
    implicitHeight: Math.max(minimumHeight, implicitContentHeight + topPadding + bottomPadding)
    Accessible.name: (reading ? qsTr("%1: %2").arg(text).arg(reading) : text) + (annotation ? ", " + annotation : "")
    Keys.onReturnPressed: event => { if (!event.isAutoRepeat) click(); }
    Keys.onEnterPressed: event => { if (!event.isAutoRepeat) click(); }

    background: Rectangle {
        color: Qt.alpha(root.primaryInk, root.down ? 0.15 : root.hovered || root.selected ? 0.08 : 0)
        border.width: root.activeFocus ? 1 : 0
        border.color: root.shelfInk?.primary ?? Colours.interactionInk
    }

    contentItem: RowLayout {
        spacing: Config.appearance.spacing.small
        Accessible.ignored: true

        MaterialIcon {
            visible: root.glyph !== ""
            text: root.glyph
            font.pointSize: Config.appearance.font.size.normal
            color: root.secondaryInk
        }
        Rectangle {
            visible: root.swatch.length === 2
            implicitWidth: 13; implicitHeight: 13
            color: root.swatch[0] ?? "transparent"
            border.color: root.secondaryInk
            Rectangle {
                anchors.centerIn: parent
                width: 5; height: 5; color: root.swatch[1] ?? "transparent"
            }
        }
        ColumnLayout {
            spacing: 0
            Layout.fillWidth: !root.reading || root.actionLabel
            StyledText {
                Layout.fillWidth: true
                text: root.text
                color: root.primaryInk
                font.pointSize: Config.appearance.font.size.small
                font.weight: Font.Medium
                wrapMode: !root.reading || root.actionLabel ? Text.Wrap : Text.NoWrap
            }
            StyledText {
                Layout.fillWidth: true
                visible: root.annotation !== ""
                text: root.annotation
                color: root.secondaryInk
                wrapMode: Text.Wrap
            }
        }
        StyledText {
            Layout.fillWidth: !root.actionLabel
            Layout.minimumWidth: root.actionLabel ? implicitWidth : 0
            visible: root.reading !== ""
            text: root.reading
            font.pointSize: Config.appearance.font.size.small
            color: root.secondaryInk
            horizontalAlignment: Text.AlignRight
            wrapMode: Text.Wrap
        }
        MaterialIcon {
            visible: root.trailingIcon !== ""
            text: root.trailingIcon
            font.pointSize: Config.appearance.font.size.normal
            color: root.selected ? root.shelfInk?.primary ?? Colours.interactionInk : root.secondaryInk
        }
    }
}
