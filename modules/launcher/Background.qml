import qs.components.effects
import qs.services
import "../../config"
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
    readonly property bool glassDemand: glassActive && visible && width > 0 && height > 0
        && Colours.instrumentTop && (Colours.jade || Colours.roseVellumActive)
    readonly property bool glassRendering: irisCase.item?.glassRendering ?? false
    
    // Proxy properties for animation/layout
    property alias color: mainRect.color
    
    // Match wrapper dimensions explicitly
    width: wrapper.width
    height: wrapper.height
    visible: height > 0 && wrapper.buttressSize > 0.5 // Hide completely when collapsed to prevent artifacts

    // A bottom-docked case: the cast and the cut belong to the exposed edge.
    Loader {
        id: irisCase
        active: Colours.instrumentTop && root.visible
        anchors.fill: parent
        sourceComponent: IrisLauncherCase {
            bridge: Config.border.showStroke ? 0 : Config.border.thickness
            face: mainRect.color
            relief: mainRect.ditherRelief
            textureHub: root.textureHub
            viewSize: root.viewSize
            surfaceOrigin: root.surfaceOrigin
            glassActive: root.glassDemand
            glassPreset: root.glassPreset
            glassValues: root.glassValues
            isDarkTheme: root.isDarkTheme
        }
    }

    DrawerPlate {
        id: mainRect
        anchors.fill: parent
        visible: !Colours.instrumentTop

        dockAtTop: false
        dockOverhang: bottomLeftButtress.visible ? bottomLeftButtress.width : 0
    }
    
    // Bottom-left Buttress
    Buttress {
        id: bottomLeftButtress
        visible: !Colours.instrumentTop && width > 1
        orientation: 2 // Bottom-Left
        size: mainRect.filletSize
        color: mainRect.color
        anchors.right: parent.left
        anchors.bottom: parent.bottom
        width: root.wrapper.buttressSize
    }
    
    // Bottom-right Buttress
    Buttress {
        id: bottomRightButtress
        visible: !Colours.instrumentTop && width > 1
        orientation: 3 // Bottom-Right
        size: mainRect.filletSize
        color: mainRect.color
        anchors.left: parent.right
        anchors.bottom: parent.bottom
        width: root.wrapper.buttressSize
    }
}
