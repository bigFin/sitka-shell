import qs.components
import qs.services
import "../../config"
import "popouts" as Popouts
import QtQuick
import QtQuick.Controls

StyledRect {
    id: root

    required property real availableWidth
    required property real availableHeight
    signal dismissed()

    readonly property int pad: Config.appearance.padding.larger
    implicitWidth: Math.min(availableWidth, 300)
    implicitHeight: Math.min(availableHeight, controls.implicitHeight + 2 * pad)
    color: Colours.tPalette.m3surfaceContainer
    radius: Config.appearance.rounding.normal
    focus: true
    Keys.onEscapePressed: dismissed()

    Flickable {
        id: viewport
        anchors.fill: parent
        anchors.margins: root.pad
        clip: true
        contentWidth: width
        contentHeight: controls.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        ScrollBar.vertical: ScrollBar { id: scroll }

        Popouts.Audio {
            id: controls
            width: Math.max(0, viewport.width - scroll.implicitWidth)
            outputOnly: true
            wrapper: null
            onRevealControl: control => {
                const y = control.mapToItem(controls, 0, 0).y;
                if (y < viewport.contentY) viewport.contentY = Math.max(0, y);
                else if (y + control.height > viewport.contentY + viewport.height)
                    viewport.contentY = Math.max(0, y + control.height - viewport.height);
            }
        }
    }
}