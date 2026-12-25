pragma ComponentBehavior: Bound

import qs.components
import qs.services
import "../../../config"
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root
    property var shelfInk: null

    readonly property bool hasOutput: !!Audio.sink?.ready && !!Audio.sink?.audio
    readonly property real level: hasOutput ? Audio.volume : 0
    readonly property string reading: hasOutput ? qsTr("%1%").arg(Math.round(level * 100)) : qsTr("Unavailable")
    readonly property bool muted: hasOutput && Audio.muted
    readonly property color railInk: muted ? shelfInk?.secondary ?? Colours.palette.m3onSurfaceVariant
        : shelfInk?.primary ?? Colours.interactionInk

    function focusRail(): bool {
        if (!slider.enabled) return false;
        slider.forceActiveFocus(Qt.TabFocusReason);
        return true;
    }

    spacing: 0
    RowLayout {
        Layout.fillWidth: true
        spacing: Config.appearance.spacing.small
        StyledText {
            text: qsTr("Volume")
            color: root.shelfInk?.primary ?? Colours.palette.m3onSurface
            font.pointSize: Config.appearance.font.size.normal
            font.weight: Font.DemiBold
        }
        Item { Layout.fillWidth: true }
        StyledText {
            objectName: "quickSettingsVolumeReading"
            text: root.reading
            color: root.railInk
            font.pointSize: root.hasOutput ? Config.appearance.font.size.large : Config.appearance.font.size.small
            font.family: Config.appearance.font.family.mono
            font.weight: Font.DemiBold
        }
    }

    LevelRail {
        id: slider
        objectName: "quickSettingsVolume"
        Layout.fillWidth: true
        enabled: root.hasOutput
        level: root.level
        ink: root.railInk
        Accessible.name: qsTr("Output volume")
        Accessible.description: root.muted ? qsTr("%1, muted").arg(root.reading) : root.reading
        onLevelRequested: value => Audio.setVolume(value)
        onStepRequested: delta => Audio.setVolume(level + delta)
        onWheelStep: direction => {
            if (direction > 0) Audio.incrementVolume();
            else Audio.decrementVolume();
        }
    }

    FlatButton {
        objectName: "quickSettingsMute"
        shelfInk: root.shelfInk
        minimumHeight: 27
        Layout.alignment: Qt.AlignRight
        enabled: root.hasOutput
        text: root.muted ? qsTr("Unmute") : qsTr("Mute")
        glyph: root.muted ? "volume_off" : "volume_up"
        reading: root.muted ? qsTr("Muted") : ""
        onClicked: if (root.hasOutput) Audio.sink.audio.muted = !Audio.muted
    }
}
