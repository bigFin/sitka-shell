import qs.components
import qs.services
import "../../config"
import qs.components.effects
import QtQuick

Item {
    id: root

    required property Wrapper wrapper
    property var textureHub: null
    property size viewSize: Qt.size(width, height)
    property point surfaceOrigin: Qt.point(x, y)
    property bool glassActive: false
    property string glassPreset: "off"
    property var glassValues: ({})
    property bool isDarkTheme: true
    readonly property alias glassRendering: osdGlass.rendering
    
    width: wrapper.width
    height: wrapper.height
    visible: height > 0 && wrapper.buttressSize > 0.5

    property alias color: mainRect.color

    StyledRect {
        id: mainRect
        anchors.fill: parent
        visible: !osdGlass.rendering
        
        color: Colours.tPalette.m3surface
        
        // Apply large fillets for main containers
        filletSize: Config.appearance && Config.appearance.fillet ? Config.appearance.fillet.large : 6
        
        // Enable left fillets only
        topLeftFillet: true
        topRightFillet: false
        bottomLeftFillet: true
        bottomRightFillet: false
        fillDisabledFillets: true
    }

    LivingGlassPlate {
        id: osdGlass
        anchors.fill: parent
        active: root.glassActive && root.visible && root.height > 2
        textureHub: root.textureHub
        viewSize: root.viewSize
        surfaceOrigin: root.surfaceOrigin
        dockEdge: "right"
        cornerRadius: mainRect.filletSize
        preset: root.glassPreset
        values: root.glassValues
        isDarkTheme: root.isDarkTheme
    }

    // Top Buttress (Right Edge): Sits above, aligned right.
    // Orientation 2: Straight Right & Bottom edges.
    Buttress {
        id: topButtress
        visible: !osdGlass.rendering
        orientation: 2
        size: mainRect.filletSize
        color: mainRect.color
        anchors.right: parent.right
        anchors.bottom: parent.top
        width: root.wrapper.buttressSize
    }

    // Bottom Buttress (Right Edge): Sits below, aligned right.
    // Orientation 0: Straight Right & Top edges.
    Buttress {
        id: bottomButtress
        visible: !osdGlass.rendering
        orientation: 0
        size: mainRect.filletSize
        color: mainRect.color
        anchors.right: parent.right
        anchors.top: parent.bottom
        width: root.wrapper.buttressSize
    }
}
