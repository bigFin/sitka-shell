import qs.components
import qs.services
import QtQuick

StateLayer {
    id: root
    required property bool selected
    dithered: !Colours.instrumentTop

    // Idle labels sit directly on the case. Give hover ink a flat backing;
    // a selected row already has one from the list highlight.
    Rectangle {
        z: -1
        anchors.fill: parent
        radius: root.radius
        visible: Colours.instrumentTop && !root.selected && (root.containsMouse || root.pressed)
        color: Colours.palette.m3surface
    }
}