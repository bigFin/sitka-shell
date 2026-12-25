import qs.components.effects
import qs.services
import "../../config"
import QtQuick
import QtQuick.Shapes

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
    // Geometry, not the expanded target, keeps the glass alive during retraction.
    readonly property bool glassDemand: glassActive && visible && width > 0 && height > 0 && !wrapper.passiveTopFlash
    readonly property alias glassRendering: glass.rendering
    readonly property real buttressMinVisible: mainRect.filletSize - 0.5
    readonly property bool buttressesVisible: wrapper.buttressSize >= buttressMinVisible
    readonly property real shoulderSize: wrapper.passiveTopFlash ? mainRect.filletSize * wrapper.flashProgress : (buttressesVisible ? mainRect.filletSize : 0)
    readonly property alias dockOverhang: mainRect.dockOverhang
    readonly property bool glassFlash: (Colours.jade || Colours.roseVellumActive) && wrapper.passiveTopFlash && Colours.transparency.enabled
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
        visible: !root.glassFlash && !root.glassRendering

        dockAtTop: true
        // Matte readout bed. Preserve the passive app flash and its shoulders.
        readonly property bool instrumentBed: Colours.sunTopDrawer && !root.wrapper.passiveTopFlash
        enableFillets: Config.appearance.enableFilletEffects && !((Colours.jade || Colours.roseVellumActive) && instrumentBed)
        dithered: !instrumentBed
        raisedTrim: !instrumentBed
        showLip: !(Colours.jade && root.wrapper.passiveTopFlash)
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
            Rectangle {
                visible: Colours.roseVellumActive
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                width: Math.min(48, parent.width)
                height: 3
                color: Colours.keyRim
            }
        }
    }

    LivingGlassPlate {
        id: glass
        x: -root.shoulderSize
        width: root.width + 2 * root.shoulderSize
        height: root.height
        active: root.glassDemand
        textureHub: root.textureHub
        viewSize: root.viewSize
        surfaceOrigin: Qt.point(root.surfaceOrigin.x + x, root.surfaceOrigin.y)
        preset: root.glassPreset
        values: root.glassValues
        isDarkTheme: root.isDarkTheme
        dockEdge: "top"
        shoulderWidth: root.shoulderSize
    }
    
    // The ordinary plate overlaps its centre fills over a full-silhouette
    // shadow. The glass nameplate is one unoutlined coat of the bar material.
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
        }
    }

    Rectangle {
        visible: Colours.jade && ((mainRect.instrumentBed && !root.glassRendering) || root.glassFlash)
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
        visible: !root.glassFlash && !root.glassRendering && width > 0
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
        visible: !root.glassFlash && !root.glassRendering && width > 0
        width: root.shoulderSize
        height: width
    }
}
