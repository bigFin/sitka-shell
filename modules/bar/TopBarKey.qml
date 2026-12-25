import qs.components
import qs.services
import "../../config"
import QtQuick

MouseArea {
    id: key
    required property string label
    required property string description
    required property bool selected
    // Instruments share the bar face until the whole target is engaged.
    property bool inlineInstrument: false
    property bool enamelKey: false
    property var shelfInk: null
    readonly property var exposedInk: !selected && !containsMouse && !(inlineInstrument && pressed)
        && (enamelKey || inlineInstrument) ? shelfInk : null
    signal triggered()
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    Accessible.role: Accessible.Button
    Accessible.name: description
    Accessible.onPressAction: triggered()
    onClicked: triggered()

    StyledRect {
        anchors.fill: parent
        anchors.margins: 2
        anchors.topMargin: key.enamelKey && key.selected ? 1 : 4
        anchors.bottomMargin: key.enamelKey && key.selected ? 1 : 4
        enableFillets: false
        visible: !key.inlineInstrument || key.containsMouse || key.activeFocus || key.selected
        dithered: !key.enamelKey && !key.inlineInstrument
        border.width: key.activeFocus ? 1 : 0
        border.color: key.selected ? Colours.palette.m3onPrimary : key.exposedInk?.primary ?? (Colours.jade ? Colours.interactionInk : Colours.palette.m3onSurface)
        color: key.enamelKey && key.selected ? Colours.keyEnamel : key.selected ? Colours.interactionInk
             : key.inlineInstrument && key.pressed ? Colours.palette.m3surfaceContainerHighest
             : key.containsMouse ? Colours.palette.m3surfaceContainerHigh
             : key.enamelKey || key.inlineInstrument ? "transparent" : Colours.tPalette.m3surfaceContainer
        ditherRelief: key.pressed ? -0.5 : 0.5
        Rectangle {
            visible: !key.inlineInstrument && (!key.enamelKey || key.selected)
            y: key.enamelKey ? parent.height - height : 0
            width: parent.width
            height: 1
            color: key.enamelKey ? Colours.keyRim : key.selected ? Colours.palette.m3onPrimary : Colours.palette.m3outline
            opacity: 0.65
        }
    }
    StyledText {
        anchors.centerIn: parent
        text: key.label
        font.family: Config.appearance.font.family.mono
        font.pointSize: 10
        font.bold: key.selected
        color: key.selected ? Colours.palette.m3onPrimary : key.exposedInk?.primary ?? Colours.palette.m3onSurface
    }
}
