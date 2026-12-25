pragma ComponentBehavior: Bound

import qs.components
import qs.services
import QtQuick

OptionalBarKey {
    id: key
    required property bool requested
    required property real availableWidth

    objectName: "settingsKey"
    visible: requested && availableWidth >= width
    label: ""
    description: qsTr("Quick Settings")
    inlineInstrument: true
    Accessible.checkable: true
    Accessible.checked: selected

    MaterialIcon {
        objectName: "settingsGear"
        anchors.centerIn: parent
        text: "settings"
        font.pointSize: 12
        color: key.selected ? Colours.palette.m3onPrimary : key.exposedInk?.primary ?? Colours.palette.m3onSurface
        Accessible.ignored: true
    }
}
