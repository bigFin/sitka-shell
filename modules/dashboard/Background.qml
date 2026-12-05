import qs.components.effects
import qs.services
import "../../config"
import QtQuick

Item {
    id: root

    required property Wrapper wrapper
    readonly property real buttressMinVisible: mainRect.filletSize - 0.5
    readonly property bool buttressesVisible: wrapper.buttressSize >= buttressMinVisible
    readonly property real shoulderSize: wrapper.passiveTopFlash ? mainRect.filletSize * wrapper.flashProgress : (buttressesVisible ? mainRect.filletSize : 0)
    readonly property alias dockOverhang: mainRect.dockOverhang
    
    // Proxy properties for animation/layout
    property alias color: mainRect.color
    
    // Match wrapper dimensions explicitly
    width: wrapper.width
    height: wrapper.height
    visible: height > 0

    DrawerPlate {
        id: mainRect
        anchors.fill: parent

        dockAtTop: true
        // Matte readout bed. Preserve the passive app flash and its shoulders.
        readonly property bool instrumentBed: Colours.sunTopDrawer && !root.wrapper.passiveTopFlash
        enableFillets: Config.appearance.enableFilletEffects && !(Colours.jade && instrumentBed)
        dithered: !instrumentBed
        raisedTrim: !instrumentBed
        bottomLeftFillet: !instrumentBed
        bottomRightFillet: !instrumentBed
        dockOverhang: topButtressesVisible ? root.shoulderSize : (enableFillets && filletStyle >= 0 ? -effectiveFilletSize : 0)
        // The passive shoulders grow out of square corners; never flip between
        // a cutaway and a full buttress in the middle of the reveal.
        topButtressesVisible: root.wrapper.passiveTopFlash || root.buttressesVisible
        trimRevealHeight: root.wrapper.passiveTopFlash ? root.wrapper.compactHeight : 0
        Rectangle {
            visible: mainRect.instrumentBed
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Colours.instrumentTop ? Colours.instrumentLip : Colours.palette.m3outline
        }
    }
    
    Rectangle {
        visible: Colours.jade && mainRect.instrumentBed
        x: 2; y: root.height; width: root.width; height: 3
        color: Qt.alpha(Colours.palette.m3shadow, 0.42)
    }

    // Left Buttress (Additive)
    Buttress {
        id: leftButtress
        orientation: 0 // Top-Left
        size: mainRect.filletSize
        color: mainRect.color
        anchors.right: parent.left
        anchors.top: parent.top
        visible: width > 0
        width: root.shoulderSize
        height: width
    }
    
    // Right Buttress (Additive)
    Buttress {
        id: rightButtress
        orientation: 1 // Top-Right
        size: mainRect.filletSize
        color: mainRect.color
        anchors.left: parent.right
        anchors.top: parent.top
        visible: width > 0
        width: root.shoulderSize
        height: width
    }
}
