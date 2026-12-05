import qs.components.effects
import qs.services
import "../../config"
import QtQuick
import QtQuick.Shapes

Item {
    id: root

    required property Wrapper wrapper
    readonly property real buttressMinVisible: mainRect.filletSize - 0.5
    readonly property bool buttressesVisible: wrapper.buttressSize >= buttressMinVisible
    readonly property real shoulderSize: wrapper.passiveTopFlash ? mainRect.filletSize * wrapper.flashProgress : (buttressesVisible ? mainRect.filletSize : 0)
    readonly property alias dockOverhang: mainRect.dockOverhang
    readonly property bool glassFlash: Colours.jade && wrapper.passiveTopFlash && Colours.transparency.enabled
    readonly property real flashCut: mainRect.enableFillets && mainRect.filletStyle >= 0 ? mainRect.effectiveFilletSize : 0
    
    // Proxy properties for animation/layout
    property alias color: mainRect.color
    
    // Match wrapper dimensions explicitly
    width: wrapper.width
    height: wrapper.height
    visible: height > 0

    DrawerPlate {
        id: mainRect
        anchors.fill: parent
        visible: !root.glassFlash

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
    
    // The ordinary plate overlaps its centre fills over a full-silhouette
    // shadow. Glass needs one coat of the bar material, with ink only on the
    // exposed edge. The animated shoulders and contact gap remain shared.
    Loader {
        anchors.fill: parent
        active: root.glassFlash && root.visible
        sourceComponent: Shape {
            ShapePath {
                fillColor: mainRect.color
                strokeWidth: -1
                startX: -root.shoulderSize; startY: 0
                PathLine { x: root.width + root.shoulderSize; y: 0 }
                PathLine { x: root.width; y: root.shoulderSize }
                PathLine { x: root.width; y: root.height - root.flashCut }
                PathLine { x: root.width - root.flashCut; y: root.height }
                PathLine { x: root.flashCut; y: root.height }
                PathLine { x: 0; y: root.height - root.flashCut }
                PathLine { x: 0; y: root.shoulderSize }
                PathLine { x: -root.shoulderSize; y: 0 }
            }
            ShapePath {
                fillColor: "transparent"
                strokeColor: Qt.alpha(Colours.instrumentLip, mainRect.trimProgress)
                strokeWidth: 1
                capStyle: ShapePath.FlatCap
                startX: 0.5; startY: root.height - root.flashCut
                PathLine { x: root.flashCut; y: root.height - 0.5 }
                PathLine { x: root.width - root.flashCut; y: root.height - 0.5 }
                PathLine { x: root.width - 0.5; y: root.height - root.flashCut }
            }
        }
    }

    Rectangle {
        visible: Colours.jade && (mainRect.instrumentBed || root.glassFlash)
        x: 2 + (root.glassFlash ? root.flashCut : 0); y: root.height
        width: root.glassFlash ? Math.max(0, root.width - 2 * root.flashCut) : root.width; height: 3
        color: Qt.alpha(Colours.palette.m3shadow, 0.42)
        opacity: root.glassFlash ? mainRect.trimProgress : 1
    }

    // Left Buttress (Additive)
    Buttress {
        id: leftButtress
        orientation: 0 // Top-Left
        size: mainRect.filletSize
        color: mainRect.color
        anchors.right: parent.left
        anchors.top: parent.top
        visible: !root.glassFlash && width > 0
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
        visible: !root.glassFlash && width > 0
        width: root.shoulderSize
        height: width
    }
}
