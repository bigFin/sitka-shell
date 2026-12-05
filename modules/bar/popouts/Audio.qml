pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.services
import "../../../config"
import Quickshell
import Quickshell.Services.Pipewire
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

Item {
    id: root

    required property var wrapper
    property bool outputOnly: false
    readonly property bool hasOutput: !!Audio.sink?.ready && !!Audio.sink?.audio
    signal revealControl(Item control)

    // Resolve the current delegates at key time: devices can arrive or vanish
    // without the itemAt() result of an earlier navigation binding updating.
    function navigate(event, current, direction): void {
        event.accepted = outputOnly;
        if (!outputOnly) return;
        const order = [];
        for (let i = 0; i < outputs.count; ++i) order.push(outputs.itemAt(i));
        const active = order.concat([slider, mute]).filter(item => item?.enabled);
        if (active.length) active[(active.indexOf(current) + direction + active.length) % active.length]
            .forceActiveFocus(direction > 0 ? Qt.TabFocusReason : Qt.BacktabFocusReason);
    }

    implicitWidth: layout.implicitWidth + Config.appearance.padding.normal * 2
    implicitHeight: layout.implicitHeight + Config.appearance.padding.normal * 2

    ButtonGroup {
        id: sinks
    }

    ButtonGroup {
        id: sources
    }

    ColumnLayout {
        id: layout

        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: root.outputOnly ? parent.right : undefined
        spacing: 0

        StyledText {
            Layout.bottomMargin: Config.appearance.spacing.small / 2
            text: qsTr("Output device")
            font.weight: 500
        }

        Repeater {
            id: outputs
            model: Audio.sinks.filter(s => s)

            StyledRadioButton {
                id: control

                required property var modelData

                ButtonGroup.group: sinks
                Layout.fillWidth: root.outputOnly
                clip: root.outputOnly
                enabled: !root.outputOnly || !!modelData?.ready && !!modelData?.audio
                checked: Audio.sink?.id === (modelData?.id ?? -1)
                onClicked: Audio.setAudioSink(modelData)
                text: modelData?.description || modelData?.name || qsTr("Unknown output")
                onActiveFocusChanged: if (activeFocus && root.outputOnly) root.revealControl(this)
                FocusRing { visible: root.outputOnly && control.visualFocus }
                Keys.onTabPressed: event => root.navigate(event, control, 1)
                Keys.onBacktabPressed: event => root.navigate(event, control, -1)
            }
        }

        StyledText {
            Layout.topMargin: Config.appearance.spacing.normal
            Layout.bottomMargin: Config.appearance.spacing.small / 2
            visible: !root.outputOnly
            text: qsTr("Input device")
            font.weight: 500
        }

        Repeater {
            model: root.outputOnly ? [] : Audio.sources.filter(s => s)

            StyledRadioButton {
                required property var modelData

                ButtonGroup.group: sources
                checked: Audio.source?.id === (modelData?.id ?? -1)
                onClicked: Audio.setAudioSource(modelData)
                text: modelData?.description ?? qsTr("Unknown input")
            }
        }

        StyledText {
            Layout.topMargin: Config.appearance.spacing.normal
            Layout.bottomMargin: Config.appearance.spacing.small / 2
            text: root.outputOnly && !root.hasOutput ? qsTr("No active output")
                : qsTr("Volume (%1)").arg(Audio.muted ? qsTr("Muted") : `${Math.round(Audio.volume * 100)}%`)
            Accessible.role: Accessible.StaticText
            Accessible.name: text
            font.weight: 500
        }

        CustomMouseArea {
            Layout.fillWidth: true
            enabled: !root.outputOnly || root.hasOutput
            visible: enabled
            implicitHeight: Config.appearance.padding.normal * 3

            onWheel: event => {
                if (event.angleDelta.y > 0)
                    Audio.incrementVolume();
                else if (event.angleDelta.y < 0)
                    Audio.decrementVolume();
            }

            StyledSlider {
                id: slider
                enabled: !root.outputOnly || root.hasOutput
                anchors.left: parent.left
                anchors.right: parent.right
                implicitHeight: parent.implicitHeight

                value: Audio.volume
                focus: root.outputOnly && root.hasOutput
                stepSize: root.outputOnly ? 0.01 : 0
                Accessible.name: qsTr("Output volume")
                Keys.onTabPressed: event => root.navigate(event, slider, 1)
                Keys.onBacktabPressed: event => root.navigate(event, slider, -1)
                onActiveFocusChanged: if (activeFocus && root.outputOnly) root.revealControl(this)
                onMoved: Audio.setVolume(value)

                FocusRing { visible: root.outputOnly && slider.activeFocus }
                Behavior on value {
                    enabled: !root.outputOnly
                    Anim {}
                }
            }
        }

        Button {
            id: mute
            visible: root.outputOnly && root.hasOutput
            enabled: root.hasOutput
            Layout.topMargin: Config.appearance.spacing.small
            text: Audio.muted ? qsTr("Unmute output") : qsTr("Mute output")
            Keys.onTabPressed: event => root.navigate(event, mute, 1)
            Keys.onBacktabPressed: event => root.navigate(event, mute, -1)
            onClicked: if (root.hasOutput) Audio.sink.audio.muted = !Audio.muted
            onActiveFocusChanged: if (activeFocus) root.revealControl(this)
            background: StyledRect {
                color: Colours.palette.m3primaryContainer
                radius: Config.appearance.rounding.small
                FocusRing { visible: mute.visualFocus }
            }
            contentItem: StyledText {
                text: mute.text
                color: Colours.palette.m3onPrimaryContainer
                opacity: mute.enabled ? 1 : 0.5
            }
        }

        StyledRect {
            Layout.topMargin: Config.appearance.spacing.normal
            visible: !root.outputOnly && Config.general.apps.audio.length > 0

            implicitWidth: expandBtn.implicitWidth + Config.appearance.padding.normal * 2
            implicitHeight: expandBtn.implicitHeight + Config.appearance.padding.small

            radius: Config.appearance.rounding.normal
            color: Colours.palette.m3primaryContainer

            StateLayer {
                color: Colours.palette.m3onPrimaryContainer

                function onClicked(): void {
                    root.wrapper.hasCurrent = false;
                    Quickshell.execDetached(["app2unit", "--", ...Config.general.apps.audio]);
                }
            }

            RowLayout {
                id: expandBtn

                anchors.centerIn: parent
                spacing: Config.appearance.spacing.small

                StyledText {
                    Layout.leftMargin: Config.appearance.padding.smaller
                    text: qsTr("Open settings")
                    color: Colours.palette.m3onPrimaryContainer
                }

                MaterialIcon {
                    text: "chevron_right"
                    color: Colours.palette.m3onPrimaryContainer
                    font.pointSize: Config.appearance.font.size.large
                }
            }
        }
    }

    component FocusRing: Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.color: Colours.palette.m3onSurface
        border.width: 1
        radius: Config.appearance.rounding.small
    }
}
