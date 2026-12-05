pragma ComponentBehavior: Bound

import qs.services
import QtQuick
import QtQuick.Controls as Controls

Item {
    id: root

    required property bool selected
    readonly property bool ready: !!Audio.sink?.ready && !!Audio.sink?.audio
    readonly property string reading: !ready ? qsTr("Sound output: unavailable")
        : qsTr("Sound output: %1, %2").arg(Audio.sink.description || Audio.sink.name)
            .arg(Audio.muted ? qsTr("Muted") : qsTr("%1%").arg(Math.round(Audio.volume * 100)))
    signal outputsRequested()

    MouseArea {
        id: speaker
        objectName: "audioKey"
        width: 28
        height: parent.height
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.outputsRequested()
        Accessible.role: Accessible.Button
        Accessible.name: root.reading
        Accessible.description: qsTr("Choose or mute the sound output")
        Accessible.checkable: true
        Accessible.checked: root.selected
        Accessible.onPressAction: root.outputsRequested()
        Controls.ToolTip.visible: containsMouse
        Controls.ToolTip.text: root.reading + "\n" + Accessible.description
        SpeakerMark {
            anchors.centerIn: parent
            silent: !root.ready || Audio.muted
            ink: speaker.containsMouse || root.selected ? Colours.interactionInk : Colours.palette.m3onSurface
        }
    }

    Controls.Slider {
        id: slider
        objectName: "inlineVolume"
        anchors.left: speaker.right
        anchors.right: parent.right
        height: parent.height
        enabled: root.ready
        focusPolicy: Qt.NoFocus // The idle layer belongs to the working app; use the audio drawer for keys.
        leftPadding: 3
        rightPadding: 4
        topPadding: 0
        bottomPadding: 0
        value: Audio.volume
        stepSize: 0.01
        onMoved: Audio.setVolume(value)
        Accessible.role: Accessible.Slider
        Accessible.name: qsTr("Output volume")
        Accessible.description: root.reading
        hoverEnabled: true
        Controls.ToolTip.visible: hovered && !pressed
        Controls.ToolTip.text: root.reading
        wheelEnabled: false
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                if (event.angleDelta.y > 0) Audio.incrementVolume();
                else if (event.angleDelta.y < 0) Audio.decrementVolume();
                event.accepted = true;
            }
        }

        // Paint the confirmed reading, not a second locally cached volume.
        readonly property real fill: Math.max(0, Math.min(1, Audio.volume))
        readonly property color activeInk: Audio.muted ? Colours.palette.m3onSurfaceVariant : Colours.interactionInk
        background: Rectangle {
            x: slider.leftPadding + slider.handle.width / 2
            y: Math.round((slider.height - height) / 2)
            width: slider.availableWidth - slider.handle.width
            height: 3
            radius: 1
            color: !root.ready ? "transparent" : Colours.jade ? Colours.palette.m3secondaryContainer : Colours.palette.m3outline
            Rectangle {
                width: root.ready ? parent.width * slider.fill : 0
                height: parent.height
                radius: parent.radius
                color: slider.activeInk
            }
            Rectangle {
                anchors.centerIn: parent
                width: 10; height: 2
                visible: !root.ready
                color: Colours.palette.m3onSurfaceVariant
            }
        }
        handle: Rectangle {
            x: slider.leftPadding + slider.fill * (slider.availableWidth - width)
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: 5; implicitHeight: 12
            radius: 1
            visible: root.ready
            color: slider.pressed || slider.hovered ? Colours.palette.m3onSurface : slider.activeInk
        }
    }
}
