pragma ComponentBehavior: Bound

import qs.components
import qs.services
import "../../config"
import "../../utils/scripts/keyboardActivation.js" as KeyboardActivation
import Quickshell.Services.Notifications
import QtQuick
import QtQuick.Layouts

StyledRect {
    id: action

    required property var modelData
    property bool expanded: false
    property int urgency: NotificationUrgency.Normal
    property int actionCount: 1
    property real containerWidth: 0
    property real rowSpacing: 0

    radius: Config.appearance.rounding.full
    activeFocusOnTab: action.expanded
    enabled: action.expanded
    Accessible.name: action.modelData.text
    Accessible.role: Accessible.Button
    Accessible.onPressAction: KeyboardActivation.invoke(null, action.activate)
    Keys.onReturnPressed: event => KeyboardActivation.invoke(event, action.activate)
    Keys.onEnterPressed: event => KeyboardActivation.invoke(event, action.activate)
    Keys.onSpacePressed: event => KeyboardActivation.invoke(event, action.activate)

    function activate(): void { action.modelData.invoke(); }
    color: action.urgency === NotificationUrgency.Critical ? Colours.palette.m3secondary : Colours.tPalette.m3surfaceContainerHigh

    Rectangle {
        anchors.fill: parent
        radius: parent.radius
        color: "transparent"
        border.width: action.activeFocus ? 2 : 0
        border.color: Colours.palette.m3primary
    }

    Layout.preferredWidth: actionText.width + Config.appearance.padding.normal * 2
    Layout.preferredHeight: actionText.height + Config.appearance.padding.small * 2
    implicitWidth: actionText.width + Config.appearance.padding.normal * 2
    implicitHeight: actionText.height + Config.appearance.padding.small * 2

    StateLayer {
        radius: Config.appearance.rounding.full
        color: action.urgency === NotificationUrgency.Critical ? Colours.palette.m3onSecondary : Colours.palette.m3onSurface

        function onClicked(): void {
            action.modelData.invoke();
        }
    }

    StyledText {
        id: actionText

        anchors.centerIn: parent
        text: actionTextMetrics.elidedText
        color: action.urgency === NotificationUrgency.Critical ? Colours.palette.m3onSecondary : Colours.palette.m3onSurfaceVariant
        font.pointSize: Config.appearance.font.size.small
    }

    TextMetrics {
        id: actionTextMetrics

        text: action.modelData.text
        font.family: actionText.font.family
        font.pointSize: actionText.font.pointSize
        elide: Text.ElideRight
        elideWidth: {
            const numActions = Math.max(1, action.actionCount);
            return Math.max(0, (action.containerWidth - action.rowSpacing * (numActions - 1)) / numActions - Config.appearance.padding.normal * 2);
        }
    }
}
