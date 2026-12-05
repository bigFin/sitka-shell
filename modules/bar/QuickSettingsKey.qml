pragma ComponentBehavior: Bound

import qs.services
import QtQuick

OptionalBarKey {
    id: key
    required property bool requested
    required property int fullWidth
    required property real fullRoom
    required property int compactWidth
    required property real compactRoom
    readonly property string title: qsTr("Quick Settings")
    readonly property bool full: requested && fullRoom >= fullWidth

    objectName: "settingsKey"
    width: full ? fullWidth : compactWidth
    visible: full || (requested && compactRoom >= compactWidth)
    label: full ? title : ""
    description: qsTr("Quick Settings: sound, WiFi and Bluetooth")
    Accessible.checkable: true
    Accessible.checked: selected

    // Adjustment sliders, like the sidebar's tune icon, without an icon-font dependency.
    Column {
        anchors.centerIn: parent
        visible: !key.full
        spacing: 1
        Accessible.ignored: true
        Repeater {
            model: [3, 10, 5]
            delegate: Item {
                id: slider
                required property int modelData
                width: 16; height: 4
                Rectangle {
                    id: rail
                    width: slider.width; height: 1; y: 2
                    color: key.selected ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
                }
                Rectangle { x: slider.modelData; width: 3; height: slider.height; color: rail.color }
            }
        }
    }
}
