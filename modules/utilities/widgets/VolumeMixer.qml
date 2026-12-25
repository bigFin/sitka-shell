pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.services
import "../../../config"
import Quickshell.Services.Pipewire
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root
    property var shelfInk: null
    objectName: "quickSettingsOutput"

    spacing: Config.appearance.spacing.small

    // Get audio streams (apps playing audio)
    readonly property var streams: Pipewire.nodes.values.filter(node =>
        node && node.isStream && node.audio && node.audio.volume !== undefined
    )

    StyledText {
        text: qsTr("Output devices")
        font.weight: 600
        font.pointSize: Config.appearance.font.size.normal
        color: root.shelfInk?.primary ?? Colours.palette.m3onSurface
    }

    Repeater {
        model: Audio.sinks.filter(sink => sink)
        FlatButton {
            required property var modelData
            objectName: "quickSettingsSink:" + modelData.id
            shelfInk: root.shelfInk
            Layout.fillWidth: true
            text: modelData.description || modelData.name || qsTr("Unknown output")
            enabled: !!modelData.ready && !!modelData.audio
            selected: Audio.sink?.id === modelData.id
            reading: !enabled ? qsTr("Unavailable") : selected ? qsTr("Current") : ""
            actionLabel: true
            onClicked: if (!selected) Audio.setAudioSink(modelData)
        }
    }

    StyledText {
        visible: Audio.sinks.length === 0
        text: qsTr("No output devices")
        color: root.shelfInk?.secondary ?? Colours.palette.m3onSurfaceVariant
    }

    // Microphone
    VolumeMixerEntry {
        Layout.fillWidth: true
        visible: !!Audio.source?.ready && !!Audio.source?.audio
        label: qsTr("Microphone")
        icon: Audio.sourceMuted ? "mic_off" : "mic"
        volume: Audio.sourceVolume
        muted: Audio.sourceMuted
        onVolumeRequested: newVal => Audio.setSourceVolume(newVal)
        onMuteRequested: newVal => {
            if (Audio.source?.audio)
                Audio.source.audio.muted = newVal
        }
    }

    // Separator
    Rectangle {
        Layout.fillWidth: true
        Layout.topMargin: Config.appearance.spacing.small
        Layout.bottomMargin: Config.appearance.spacing.small
        height: 1
        color: Colours.palette.m3outlineVariant
        visible: streamRepeater.count > 0
    }

    // Per-app streams
    Repeater {
        id: streamRepeater
        model: root.streams

        VolumeMixerEntry {
            required property var modelData

            Layout.fillWidth: true
            label: modelData?.name || modelData?.description || qsTr("Unknown")
            icon: modelData?.audio?.muted ? "volume_off" : "speaker"
            volume: modelData?.audio?.volume ?? 0
            muted: modelData?.audio?.muted ?? false
            onVolumeRequested: newVal => {
                if (modelData?.audio)
                    modelData.audio.volume = newVal
            }
            onMuteRequested: newVal => {
                if (modelData?.audio)
                    modelData.audio.muted = newVal
            }
        }
    }

    // Empty state
    StyledText {
        visible: streamRepeater.count === 0
        text: qsTr("No apps playing audio")
        color: root.shelfInk?.secondary ?? Colours.palette.m3onSurfaceVariant
        font.pointSize: Config.appearance.font.size.small
    }

    PwObjectTracker {
        objects: root.streams
    }

    component VolumeMixerEntry: RowLayout {
        id: entry

        required property string label
        required property string icon
        required property real volume
        required property bool muted

        signal volumeRequested(real newVal)
        signal muteRequested(bool newVal)

        spacing: Config.appearance.spacing.small

        // Mute button
        FlatButton {
            glyph: entry.icon
            shelfInk: root.shelfInk
            selected: entry.muted
            Accessible.name: (entry.muted ? qsTr("Unmute %1") : qsTr("Mute %1")).arg(entry.label)
            onClicked: entry.muteRequested(!entry.muted)
        }

        // Label and slider
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            StyledText {
                text: entry.label
                font.pointSize: Config.appearance.font.size.small
                color: root.shelfInk?.primary ?? Colours.palette.m3onSurface
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            CustomMouseArea {
                Layout.fillWidth: true
                implicitHeight: Config.appearance.padding.normal * 2

                onWheel: event => {
                    const delta = event.angleDelta.y > 0 ? 0.05 : -0.05
                    entry.volumeRequested(Math.max(0, Math.min(1, entry.volume + delta)))
                }

                StyledSlider {
                    anchors.fill: parent
                    calibrated: true
                    Accessible.name: qsTr("%1 volume").arg(entry.label)
                    value: entry.volume
                    stepSize: 0.05
                    onMoved: entry.volumeRequested(value)
                }
            }
        }

        // The slot is stable even when a level grows to three digits.
        StyledText {
            text: `${Math.round(entry.volume * 100)}%`
            font.pointSize: Colours.instrumentTop ? Config.appearance.font.size.normal : Config.appearance.font.size.small
            font.family: Config.appearance.font.family.mono
            color: root.shelfInk?.secondary ?? Colours.palette.m3onSurfaceVariant
            Layout.preferredWidth: 40
            horizontalAlignment: Text.AlignRight
        }
    }
}
