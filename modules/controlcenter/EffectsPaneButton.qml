import qs.components
import qs.services
import "../../config"
import "../../utils/scripts/keyboardActivation.js" as KeyboardActivation
import QtQuick

StyledRect {
    id: btn
    required property string label
    property string accessibleName: label
    property bool radio: false
    property bool selected: false
    property bool prominent: false
    property bool actionEnabled: true
    property bool compact: false
    signal activated()
    signal focused(Item item)

    implicitHeight: Math.max(36, btnText.implicitHeight + 8)
    radius: Config.appearance.rounding.normal
    color: prominent && actionEnabled ? Colours.palette.m3primary
        : selected ? Colours.palette.m3primaryContainer : Colours.tPalette.m3surfaceContainerHigh
    opacity: actionEnabled ? 1.0 : 0.45; enabled: actionEnabled; enableFillets: false
    border.width: activeFocus ? 2 : 0
    border.color: prominent && actionEnabled ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
    activeFocusOnTab: actionEnabled
    Accessible.role: radio ? Accessible.RadioButton : Accessible.Button
    Accessible.name: accessibleName; Accessible.checkable: radio; Accessible.checked: radio && selected
    Accessible.onPressAction: fire()
    Keys.onReturnPressed: event => KeyboardActivation.invoke(event, fire)
    Keys.onEnterPressed: event => KeyboardActivation.invoke(event, fire)
    Keys.onSpacePressed: event => KeyboardActivation.invoke(event, fire)
    onActiveFocusChanged: if (activeFocus) btn.focused(btn)
    function fire(): void { if (actionEnabled) activated(); }
    StyledText {
        objectName: "buttonLabel"
        id: btnText; anchors.centerIn: parent; width: Math.max(0, parent.width - 6)
        horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
        text: btn.label; font.bold: btn.selected || btn.prominent
        font.pointSize: btn.compact ? Config.appearance.font.size.small : Config.appearance.font.size.smaller
        color: btn.prominent && btn.actionEnabled ? Colours.palette.m3onPrimary
            : btn.selected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
    }
    StateLayer {
        disabled: !btn.actionEnabled; radius: btn.radius
        function onClicked(): void {
            btn.forceActiveFocus(Qt.MouseFocusReason);
            btn.fire();
        }
    }
}
