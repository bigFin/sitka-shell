pragma ComponentBehavior: Bound

import QtQuick

// A fixed bank of wells. Only the ink changes with the reading, never the pitch.
Item {
    id: root
    required property real remaining
    required property color ink
    required property color warningInk
    property color wellInk: Qt.alpha(ink, 0.24)
    property bool incomplete: false
    property bool keyed: false
    property int slots: 10
    property int gap: 2
    readonly property bool measured: remaining >= 0 && remaining <= 100
    readonly property int gutter: keyed ? (width >= 42 ? 14 : 8) : 0
    implicitWidth: 88
    implicitHeight: 10
    Accessible.ignored: true

    Text {
        visible: root.keyed
        width: root.gutter - 1
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignHCenter
        text: !root.measured || root.incomplete ? "?" : root.width >= 42 ? "Q" : ""
        color: root.ink
        font.bold: true
        font.pixelSize: root.width >= 42 ? 12 : 10
        Accessible.ignored: true
    }
    Item {
        id: track
        x: root.gutter
        width: Math.max(0, parent.width - x)
        height: parent.height
        // Rounding endpoints rather than slot widths lands both ends on whole pixels.
        readonly property real pitch: (width + root.gap) / root.slots
        Repeater {
            model: root.slots
            delegate: Rectangle {
                id: well
                required property int index
                x: Math.round(index * track.pitch)
                width: Math.max(0, Math.round((index + 1) * track.pitch) - x - root.gap)
                y: Math.round((track.height - height) / 2)
                height: root.measured ? track.height : 2
                color: root.wellInk
                readonly property real fraction: Math.max(0, Math.min(1, root.remaining * root.slots / 100 - index))
                Rectangle {
                    height: parent.height
                    // A partial boundary keeps one pixel lit and one pixel unlit.
                    width: well.fraction <= 0 ? 0 : well.fraction >= 1 ? well.width
                        : Math.max(1, Math.min(well.width - 1, Math.round(well.width * well.fraction)))
                    color: root.remaining <= 10 ? root.warningInk : root.ink
                }
            }
        }
    }
}
