import Quickshell
import QtQuick

Item {
    id: root

    required property PersistentProperties visibilities
    required property Item panel
    property Item originRoot: null
    property var textureHub: null
    property size viewSize: Qt.size(width, height)
    property bool glassActive: false
    property string glassPreset: "off"
    property var glassValues: ({})
    property bool isDarkTheme: true

    visible: height > 0
    implicitHeight: content.implicitHeight
    implicitWidth: content.implicitWidth

    Content {
        id: content

        visibilities: root.visibilities
        panel: root.panel
        originRoot: root.originRoot
        textureHub: root.textureHub
        viewSize: root.viewSize
        glassActive: root.glassActive
        glassPreset: root.glassPreset
        glassValues: root.glassValues
        isDarkTheme: root.isDarkTheme
    }
}
