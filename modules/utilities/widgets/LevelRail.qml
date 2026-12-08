pragma ComponentBehavior: Bound

import qs.services
import QtQuick
import QtQuick.Controls as Controls

Controls.Slider {
    id: slider

    required property real level
    required property color ink
    signal levelRequested(real level)
    signal stepRequested(real delta)
    signal wheelStep(int direction)

    readonly property real confirmedPosition: Math.max(0, Math.min(1, level))
    readonly property real visualReading: mirrored ? 1 - confirmedPosition : confirmedPosition

    implicitHeight: 27
    padding: 0
    value: level
    stepSize: 0.05
    wheelEnabled: false
    onMoved: levelRequested(value)
    onPressedChanged: if (!pressed) Qt.callLater(syncInput)

    function syncInput(): void {
        if (!pressed) value = Qt.binding(() => level);
    }

    Keys.onPressed: event => {
        switch (event.key) {
        case Qt.Key_Left: stepRequested(mirrored ? stepSize : -stepSize); break;
        case Qt.Key_Right: stepRequested(mirrored ? -stepSize : stepSize); break;
        case Qt.Key_Down: stepRequested(-stepSize); break;
        case Qt.Key_Up: stepRequested(stepSize); break;
        case Qt.Key_Home: levelRequested(0); break;
        case Qt.Key_End: levelRequested(1); break;
        default: return;
        }
        event.accepted = true;
    }

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            if (event.angleDelta.y !== 0) slider.wheelStep(Math.sign(event.angleDelta.y));
        }
    }

    background: Item {
        Rectangle {
            anchors.fill: parent
            color: "transparent"
            visible: slider.activeFocus
            border.color: Colours.interactionInk
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            x: slider.handle.width / 2
            width: Math.max(0, parent.width - slider.handle.width)
            height: 2
            color: Colours.palette.m3outline
            Rectangle {
                x: slider.mirrored ? parent.width - width : 0
                width: slider.enabled ? parent.width * slider.confirmedPosition : 0
                height: parent.height
                color: slider.ink
            }
        }
    }
    handle: Rectangle {
        implicitWidth: 9; implicitHeight: 9
        radius: width / 2
        x: slider.visualReading * (slider.availableWidth - width)
        anchors.verticalCenter: parent.verticalCenter
        visible: slider.enabled
        color: slider.ink
    }
}
