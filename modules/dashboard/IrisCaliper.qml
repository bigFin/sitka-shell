pragma ComponentBehavior: Bound

import qs.components
import qs.services
import "../../config"
import QtQuick
import QtQuick.Layouts

// The deck supplies the single cut case; this insert is only ink and wells.
ColumnLayout {
    id: root
    required property real remaining
    required property string percent
    required property string context
    required property string scope
    required property string resetNote
    readonly property color signalInk: remaining <= 10 ? Colours.quotaWarning : Colours.palette.m3primary
    spacing: 5

    RowLayout {
        Layout.fillWidth: true
        spacing: 16
        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 1
            StyledText {
                Layout.fillWidth: true
                text: root.context
                font.pointSize: Config.appearance.font.size.small
                color: Colours.palette.m3secondary
                wrapMode: Text.Wrap
                Accessible.ignored: true
            }
            StyledText {
                Layout.fillWidth: true
                text: root.scope
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
                Accessible.ignored: true
            }
        }
        RowLayout {
            spacing: 5
            StyledText {
                text: root.percent
                Layout.alignment: Qt.AlignBaseline
                font.family: Config.appearance.font.family.mono
                font.pixelSize: 42
                font.weight: Font.Bold
                color: root.signalInk
                Accessible.ignored: true
            }
            StyledText {
                Layout.alignment: Qt.AlignBaseline
                text: qsTr("left")
                color: Colours.palette.m3onSurfaceVariant
                Accessible.ignored: true
            }
        }
    }
    Item {
        id: scale
        Layout.fillWidth: true
        implicitHeight: 37
        QuotaIcon {
            width: parent.width
            height: 10
            slots: 50; gap: 2
            remaining: root.remaining
            ink: Colours.palette.m3primary
            warningInk: Colours.quotaWarning
            wellInk: Colours.palette.m3surfaceContainerHighest
        }
        // One division per 5 points. The long amber mark identifies the same
        // warning boundary as the signal color, independently of this reading.
        Repeater {
            model: 21
            Rectangle {
                required property int index
                x: Math.round((scale.width - 1) * index / 20)
                y: 12; width: 1
                height: index === 2 || index % 5 === 0 ? 6 : 3
                color: index === 2 ? Colours.quotaWarning : index % 5 === 0 ? Colours.palette.m3secondary : Colours.palette.m3outlineVariant
                Accessible.ignored: true
            }
        }
        Repeater {
            model: [0, 10, 50, 100]
            StyledText {
                required property int modelData
                readonly property string number: modelData.toLocaleString(Qt.locale(), "f", 0)
                x: Math.max(0, Math.min(scale.width - width, Math.round((scale.width - 1) * modelData / 100 - width / 2)))
                y: 19
                text: modelData === 10 ? qsTr("%1%2 low").arg(number).arg(Qt.locale().percent) : modelData === 100 ? number + Qt.locale().percent : number
                font.family: Config.appearance.font.family.mono
                font.pixelSize: 12
                color: modelData === 10 ? Colours.quotaWarning : Colours.palette.m3secondary
                Accessible.ignored: true
            }
        }
    }
    StyledText {
        Layout.fillWidth: true
        visible: !!text
        text: root.resetNote
        font.pointSize: Config.appearance.font.size.small
        color: Colours.palette.m3onSurfaceVariant
        wrapMode: Text.Wrap
        Accessible.ignored: true
    }
}
