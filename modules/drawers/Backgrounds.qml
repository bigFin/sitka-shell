import qs.services
import "../../config"
import qs.components
import qs.modules.osd as Osd
import qs.modules.notifications as Notifications
import qs.modules.session as Session
import qs.modules.launcher as Launcher
import qs.modules.bar.popouts as BarPopouts
import qs.modules.utilities as Utilities
import QtQuick

Item {
    id: root

    required property Panels panels
    required property Item bar
    property var textureHub: null
    property size viewSize: Qt.size(width, height)
    property bool glassActive: false
    property string glassPreset: "off"
    property var glassValues: ({})
    property bool isDarkTheme: true

    anchors.fill: parent
    anchors.margins: Config.border.thickness
    anchors.leftMargin: bar.implicitWidth
    anchors.topMargin: bar.topInset

    StyledRect {
        // A collapsed bar still reserves the frame thickness, but has no face to paint.
        visible: Config.border.showStroke || root.bar.visible
        x: -bar.implicitWidth
        y: -root.y
        width: bar.implicitWidth
        height: root.height + root.y + Config.border.thickness
        color: Colours.tPalette.m3surface
        // Round only the exposed face; a collapsed rail keeps the original frame.
        topRightFilletStyle: root.bar.visible ? 2 : filletStyle
        bottomRightFilletStyle: topRightFilletStyle
    }

    Osd.Background {
        wrapper: root.panels.osd
        x: wrapper.x
        y: (root.height - wrapper.height) / 2
        width: wrapper.width
        height: wrapper.height
        textureHub: root.textureHub
        viewSize: root.viewSize
        surfaceOrigin: Qt.point(root.x + x, root.y + y)
        glassActive: root.glassActive
        glassPreset: root.glassPreset
        glassValues: root.glassValues
        isDarkTheme: root.isDarkTheme
    }

    Notifications.Background {
        wrapper: root.panels.notifications
        x: root.width
        y: 0
        width: wrapper.width
        height: wrapper.height
    }

    Session.Background {
        wrapper: root.panels.session
        x: root.width
        y: (root.height - wrapper.height) / 2
        width: wrapper.width
        height: wrapper.height
    }

    BarPopouts.Background {
        wrapper: root.panels.popouts
        invertBottomRounding: wrapper.y + wrapper.height + 1 >= root.height
        x: wrapper.x
        y: wrapper.y
        width: wrapper.width
        height: wrapper.height
    }

    Utilities.Background {
        wrapper: root.panels.utilities
        visible: !root.panels.utilitiesTop
        x: root.width
        y: root.height
        width: wrapper.width
        height: wrapper.height
    }
}
