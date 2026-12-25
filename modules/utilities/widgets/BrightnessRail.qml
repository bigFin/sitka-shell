pragma ComponentBehavior: Bound

import qs.components
import qs.services
import "../../../config"
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root

    required property var backlight
    property var shelfInk: null
    readonly property string reading: visible ? qsTr("%1%").arg(Math.round(slider.confirmedPosition * 100)) : ""
    objectName: "quickSettingsBrightnessRail"
    visible: backlight.available
    spacing: 0

    function focusRail(): bool {
        if (!slider.visible || !slider.enabled) return false;
        slider.forceActiveFocus(Qt.TabFocusReason);
        return true;
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Config.appearance.spacing.small
        StyledText {
            text: qsTr("Brightness")
            color: root.shelfInk?.primary ?? Colours.palette.m3onSurface
            font.pointSize: Config.appearance.font.size.normal
            font.weight: Font.DemiBold
        }
        Item { Layout.fillWidth: true }
        StyledText {
            objectName: "quickSettingsBrightnessReading"
            text: root.reading
            color: root.shelfInk?.primary ?? Colours.interactionInk
            font.pointSize: Config.appearance.font.size.large
            font.family: Config.appearance.font.family.mono
            font.weight: Font.DemiBold
        }
    }

    LevelRail {
        id: slider
        objectName: "quickSettingsBrightness"
        Layout.fillWidth: true
        enabled: root.backlight.available
        level: enabled ? root.backlight.level : 0
        ink: root.shelfInk?.primary ?? Colours.interactionInk
        Accessible.name: qsTr("Built-in display brightness")
        Accessible.description: root.backlight.writeFailed ? qsTr("%1, couldn’t change brightness").arg(root.reading) : root.reading
        onLevelRequested: value => root.backlight.requestLevel(value)
        onStepRequested: delta => root.backlight.adjustLevel(delta)
        onWheelStep: direction => root.backlight.adjustLevel(direction * stepSize)
    }

    StyledText {
        objectName: "quickSettingsBrightnessError"
        Layout.fillWidth: true
        visible: root.backlight.writeFailed
        text: qsTr("Couldn’t change brightness")
        color: root.shelfInk?.secondary ?? Colours.palette.m3onSurfaceVariant
        wrapMode: Text.Wrap
    }
}
