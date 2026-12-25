pragma ComponentBehavior: Bound

import qs.services
import qs.components.controls
import qs.components.effects
import "../../config"
import QtQuick
import QtQuick.Controls

Slider {
    id: root

    required property string label
    required property string glyph
    required property real reading
    property bool available: true
    property bool muted: false
    signal stepped(int direction)

    readonly property bool hasReading: available && Number.isFinite(reading)
    readonly property int percent: Math.round(Math.max(0, reading) * 100)
    readonly property string readout: !hasReading ? "—"
        : reading > 0 && reading < 0.01 ? qsTr("<1%") : `${percent.toLocaleString(Qt.locale(), 'f', 0)}%`
    readonly property string spokenReading: reading > 0 && reading < 0.01 ? qsTr("Less than 1 percent") : readout
    readonly property real level: hasReading ? Math.max(0, Math.min(1, reading)) : 0
    readonly property color bezel: Colours.palette.m3surfaceContainerLow
    readonly property color ink: Colours.palette.m3onSurface
    readonly property color accent: Colours.roseVellumActive ? Colours.palette.m3surfaceTint : Colours.interactionInk
    readonly property color signalInk: Colours.jade ? Colours.palette.m3primary : Colours.palette.m3secondary
    readonly property color rimInk: Colours.jade || Colours.roseVellumActive
        ? Colours.palette.m3secondaryContainer : Colours.palette.m3surfaceContainerHighest
    readonly property color emptyInk: Colours.roseVellumActive ? Colours.palette.m3outlineVariant : rimInk
    readonly property var vfdInk: vfdWell.item

    implicitWidth: Config.osd.sizes.sliderWidth
    implicitHeight: Config.osd.sizes.sliderHeight
    orientation: Qt.Vertical
    enabled: hasReading
    focusPolicy: Qt.TabFocus
    value: level
    stepSize: 0.01
    // Align the native slider hit mapping with the visible scale end stops.
    topPadding: scaleWell.y
    bottomPadding: Math.max(0, height - scaleWell.y - scaleWell.height)
    leftPadding: 0
    rightPadding: 0
    handle: Item {}
    Accessible.role: Accessible.Slider
    Accessible.name: label
    Accessible.description: !root.hasReading ? qsTr("Unavailable") : root.muted ? qsTr("Muted, %1").arg(root.spokenReading) : root.spokenReading

    CustomMouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        cursorShape: Qt.PointingHandCursor

        function onWheel(event: WheelEvent): void {
            root.stepped(Math.sign(event.angleDelta.y));
        }
    }

    background: Rectangle {
        color: root.bezel
        radius: 2
        border.color: root.visualFocus ? (root.vfdInk?.accentColor ?? root.accent) : root.rimInk
        clip: true

        Loader {
            id: vfdWell
            anchors.fill: parent
            anchors.margins: 1
            active: Effects.vfdEnabled && visible
            sourceComponent: VfdWell { activity: root.muted ? 0 : root.level }
        }

        Text {
            id: symbol

            visible: parent.height >= 32
            x: 1
            width: parent.width - 2
            y: parent.height >= 56 ? 5 : 2
            height: !visible ? 0 : parent.height >= 56 ? 17 : 12
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.family: Config.appearance.font.family.material
            font.pixelSize: Math.max(8, Math.min(height, width))
            color: root.vfdInk ? (!root.hasReading || root.muted ? root.vfdInk.dimColor : root.vfdInk.accentColor)
                : !root.hasReading ? Colours.palette.m3onSurfaceVariant
                : root.muted ? Colours.palette.m3error : Colours.jade ? root.accent : root.ink
            text: root.glyph
            Accessible.ignored: true
        }

        Text {
            id: digits

            objectName: "osdReadout"
            x: 1
            width: parent.width - 2
            y: symbol.visible ? symbol.y + symbol.height + 2 : 3
            height: font.pixelSize + 3
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.family: Config.appearance.font.family.mono
            font.pixelSize: Math.max(8, Math.min(14, Config.appearance.font.size.normal, Math.floor(width / 2)))
            font.weight: Font.DemiBold
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 7
            color: root.vfdInk?.phosphorColor ?? root.ink
            text: root.readout
            Accessible.ignored: true
        }

        Item {
            id: scaleWell

            objectName: "osdScale"
            readonly property int slots: Math.min(10, Math.floor(height / 3))
            readonly property real fillLevel: root.muted ? 0 : root.level
            x: Math.floor((parent.width - width) / 2)
            width: Math.max(0, Math.min(18, parent.width - 8))
            y: Math.min(parent.height, digits.y + digits.height + 6)
            height: Math.max(0, parent.height - y - (parent.height >= 56 ? 18 : 3))

            Repeater {
                model: scaleWell.slots

                Rectangle {
                    id: slot

                    required property int index
                    readonly property real fraction: Math.max(0, Math.min(1, scaleWell.fillLevel * scaleWell.slots - index))
                    readonly property int lowerEdge: Math.round(index * scaleWell.height / scaleWell.slots)
                    readonly property int upperEdge: Math.round((index + 1) * scaleWell.height / scaleWell.slots)
                    objectName: `osdSlot${index}`
                    x: index === 0 || index === scaleWell.slots - 1 ? 0 : 2
                    y: scaleWell.height - upperEdge
                    width: Math.max(0, scaleWell.width - 2 * x)
                    height: upperEdge - lowerEdge - 2
                    color: root.vfdInk?.ghostColor ?? root.emptyInk

                    Rectangle {
                        objectName: `osdFill${slot.index}`
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: slot.fraction > 0 ? Math.max(1, Math.round(parent.height * slot.fraction)) : 0
                        color: root.vfdInk?.phosphorColor ?? root.signalInk

                        // A one-pixel datum sits inside the last lit cell, not over the next one.
                        Rectangle {
                            anchors.top: parent.top
                            width: parent.width
                            height: 1
                            visible: parent.height > 1 && slot.index === Math.ceil(scaleWell.fillLevel * scaleWell.slots) - 1
                            color: root.vfdInk?.accentColor ?? root.accent
                        }
                    }
                }
            }
        }

        Text {
            objectName: "osdMute"
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 3
            x: 1
            width: parent.width - 2
            visible: root.muted && root.hasReading && parent.height >= 56
            horizontalAlignment: Text.AlignHCenter
            font.family: Config.appearance.font.family.mono
            font.pixelSize: 10
            font.weight: Font.DemiBold
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 7
            color: root.vfdInk?.accentColor ?? Colours.palette.m3error
            text: qsTr("Mute")
            Accessible.ignored: true
        }
    }
}
