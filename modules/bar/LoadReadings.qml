pragma ComponentBehavior: Bound

import qs.components
import qs.components.effects
import qs.services
import QtQuick
import QtQuick.Controls as Controls

Row {
    id: root
    required property int slotsAvailable
    required property real slotWidth
    required property font labelFont
    required property var telemetry
    property color captionInk: Colours.palette.m3onSurface
    spacing: 8
    visible: slotsAvailable > 0

    Loader {
        width: root.slotWidth
        active: root.telemetry.showCpu && root.slotsAvailable > 0
        visible: active
        sourceComponent: Reading {
            domain: "cpu"; title: qsTr("CPU")
            fraction: SystemUsage.cpuPerc; sample: SystemUsage.cpuState
        }
    }
    Loader {
        width: root.slotWidth
        active: root.telemetry.showMemory && root.slotsAvailable > Number(root.telemetry.showCpu)
        visible: active
        sourceComponent: Reading {
            domain: "memory"; title: qsTr("MEM")
            fraction: SystemUsage.memPerc; sample: SystemUsage.memoryState
        }
    }
    Loader {
        width: root.slotWidth
        active: root.telemetry.showGpu && root.slotsAvailable > Number(root.telemetry.showCpu) + Number(root.telemetry.showMemory)
        visible: active
        sourceComponent: Reading {
            domain: "gpu"; title: qsTr("GPU")
            fraction: SystemUsage.gpuPerc; sample: SystemUsage.gpuState
        }
    }

    component Reading: Item {
        id: reading
        required property string domain
        objectName: domain + "Reading"
        required property string title
        required property real fraction
        required property var sample
        readonly property bool known: sample.available && Number.isFinite(fraction) && fraction >= 0 && fraction <= 1
        readonly property string rounded: fraction > 0 && fraction < 0.005 ? "<1" : String(Math.round(fraction * 100))
        readonly property string precise: fraction > 0 && fraction < 0.00005 ? "<0.01" : String(Number((fraction * 100).toFixed(2)))
        readonly property string text: title + " " + (known ? rounded + "%" + (sample.stale ? "*" : "") : "—")
        implicitHeight: caption.implicitHeight + 4
        Accessible.role: Accessible.StaticText
        Accessible.name: !known ? qsTr("%1 unavailable").arg(title)
            : (sample.stale ? qsTr("%1 %2% stale") : qsTr("%1 %2%")).arg(title).arg(precise)
        Loader {
            id: well
            anchors.fill: parent
            anchors.leftMargin: -3
            anchors.rightMargin: -3
            active: Effects.vfdEnabled && visible
            sourceComponent: VfdWell { radius: 4; activity: reading.known && !reading.sample.stale ? reading.fraction : 0 }
        }
        StyledText {
            id: caption
            text: reading.text
            font: root.labelFont
            color: well.item ? (reading.known && !reading.sample.stale ? well.item.phosphorColor : well.item.dimColor) : root.captionInk
            Accessible.ignored: true
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 2
            visible: reading.known && !reading.sample.stale
            color: well.item?.ghostColor ?? (Colours.jade ? Colours.palette.m3secondaryContainer : Colours.palette.m3outline)
            Rectangle {
                width: reading.fraction > 0 ? Math.max(1, Math.round(parent.width * reading.fraction)) : 0
                height: parent.height
                color: well.item?.phosphorColor ?? Colours.palette.m3primary
            }
        }
        HoverHandler { id: hover }
        Controls.ToolTip.visible: hover.hovered
        Controls.ToolTip.text: Accessible.name
        Component.onCompleted: SystemUsage.addRef(domain)
        Component.onDestruction: SystemUsage.removeRef(domain)
    }
}
