import qs.components
import qs.components.effects
import qs.services
import "../../config"
import "popouts" as Popouts
import QtQuick
import QtQuick.Controls

StyledRect {
    id: root

    required property real availableWidth
    required property real availableHeight
    property var textureHub: null
    property size viewSize: Qt.size(width, height)
    property point surfaceOrigin: Qt.point(x, y)
    property bool glassActive: false
    property string glassPreset: "off"
    property var glassValues: ({})
    property bool isDarkTheme: true
    readonly property alias glassRendering: glass.rendering
    signal dismissed()

    readonly property int pad: Config.appearance.padding.larger
    implicitWidth: Math.min(availableWidth, 300)
    implicitHeight: Math.min(availableHeight, controls.implicitHeight + 2 * pad)
    color: glass.rendering ? "transparent" : Colours.tPalette.m3surfaceContainer
    dithered: !glass.rendering
    enableFillets: !glass.rendering
    border.width: glass.rendering ? 1 : 0
    border.color: glass.rendering ? Qt.alpha(Colours.palette.m3outlineVariant, 0.35) : "transparent"
    radius: Config.appearance.rounding.normal
    focus: true
    Keys.onEscapePressed: dismissed()

    LivingGlassPlate {
        id: glass
        anchors.fill: parent
        z: -1
        active: root.glassActive && root.visible && root.width > 0 && root.height > 0
        textureHub: root.textureHub
        viewSize: root.viewSize
        surfaceOrigin: root.surfaceOrigin
        dockEdge: "top"
        shoulderWidth: 0
        cornerRadius: root.radius
        preset: root.glassPreset
        values: root.glassValues
        isDarkTheme: root.isDarkTheme
    }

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
            glassSurface: root.glassRendering
            onRevealControl: control => {
                const y = control.mapToItem(controls, 0, 0).y;
                if (y < viewport.contentY) viewport.contentY = Math.max(0, y);
                else if (y + control.height > viewport.contentY + viewport.height)
                    viewport.contentY = Math.max(0, y + control.height - viewport.height);
            }
        }
    }
}