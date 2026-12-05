import QtQuick
import QtQuick.Controls as Controls

TopBarKey {
    height: parent.height
    activeFocusOnTab: true
    Keys.onSpacePressed: event => { if (!event.isAutoRepeat) triggered(); }
    Keys.onReturnPressed: event => { if (!event.isAutoRepeat) triggered(); }
    Keys.onEnterPressed: event => { if (!event.isAutoRepeat) triggered(); }
    Controls.ToolTip.visible: containsMouse
    Controls.ToolTip.text: description
}
