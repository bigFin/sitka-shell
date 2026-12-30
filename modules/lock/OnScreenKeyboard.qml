pragma ComponentBehavior: Bound

import qs.components
import qs.services
import "../../config"
import "lockKeyboardLayout.js" as KeyboardLayout
import QtQuick

StyledRect {
    id: root

    required property Pam pam
    property real keyScale: 1
    property int shiftState: 0
    property bool symbolsMode: false
    property bool hasSelection: false
    property int selectedRow: 0
    property int selectedCol: 0

    readonly property bool inputBlocked: pam.blocked
    readonly property var rows: symbolsMode ? KeyboardLayout.symbolRows : KeyboardLayout.mainRows
    readonly property int keyGap: Math.round(Config.appearance.spacing.small * keyScale)
    readonly property int cardPadding: Math.round(Config.appearance.padding.large * keyScale)
    readonly property int keyHeight: Math.max(1, Math.round(56 * keyScale))
    readonly property real keyUnit: Math.max(0, (width - 2 * cardPadding + keyGap) / KeyboardLayout.maxUnits)

    signal closeRequested

    objectName: "lockKeyboard"
    implicitHeight: keyRows.implicitHeight + cardPadding * 2
    color: Colours.palette.m3surfaceContainer
    radius: Config.appearance.rounding.large
    filletSize: Config.appearance.fillet.large

    function resetState(): void {
        shiftState = 0;
        symbolsMode = false;
        hasSelection = false;
        selectedRow = 0;
        selectedCol = 0;
    }

    function clampSelection(): void {
        selectedRow = Math.max(0, Math.min(rows.length - 1, selectedRow));
        selectedCol = Math.max(0, Math.min(rows[selectedRow].length - 1, selectedCol));
    }

    onRowsChanged: clampSelection()

    function displayCharacter(key: var): string {
        return !symbolsMode && shiftState ? key.shifted : key.text;
    }

    function activateKey(key: var): void {
        if (inputBlocked)
            return;

        switch (key.action) {
        case "shift":
            shiftState = (shiftState + 1) % 3;
            break;
        case "symbols":
            symbolsMode = !symbolsMode;
            break;
        case "clear":
            pam.backspace(true);
            break;
        case "backspace":
            pam.backspace(false);
            break;
        case "enter":
        case "unlock":
            pam.submit();
            break;
        case "hide":
            closeRequested();
            break;
        default:
            if (pam.appendText(displayCharacter(key)) && shiftState === 1)
                shiftState = 0;
        }
    }

    function handleNavigationKey(event: KeyEvent): bool {
        switch (event.key) {
        case Qt.Key_Up:
            selectedRow--;
            break;
        case Qt.Key_Down:
            selectedRow++;
            break;
        case Qt.Key_Left:
            selectedCol--;
            break;
        case Qt.Key_Right:
            selectedCol++;
            break;
        case Qt.Key_Return:
        case Qt.Key_Enter:
        case Qt.Key_Space:
            if (!hasSelection)
                return false;
            if (!event.isAutoRepeat) {
                clampSelection();
                activateKey(rows[selectedRow][selectedCol]);
            }
            return true;
        case Qt.Key_Escape:
            if (!event.isAutoRepeat) {
                if (hasSelection)
                    hasSelection = false;
                else
                    closeRequested();
            }
            return true;
        default:
            return false;
        }

        hasSelection = true;
        clampSelection();
        return true;
    }

    Column {
        id: keyRows

        anchors.centerIn: parent
        width: parent.width - 2 * root.cardPadding
        spacing: root.keyGap

        Repeater {
            // Do not instantiate the key caps and their effects on the desktop view.
            model: root.visible ? root.rows : []

            Row {
                id: keyRow

                required property int index
                required property var modelData

                anchors.horizontalCenter: parent.horizontalCenter
                spacing: root.keyGap

                Repeater {
                    model: keyRow.modelData

                    StyledRect {
                        id: cap

                        required property int index
                        required property var modelData
                        readonly property string action: modelData.action ?? ""
                        readonly property bool accented: action === "unlock" || (action === "symbols" && root.symbolsMode) || (action === "shift" && root.shiftState > 0)
                        readonly property bool selected: root.hasSelection && root.selectedRow === keyRow.index && root.selectedCol === index
                        readonly property color ink: accented ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
                        readonly property string icon: {
                            switch (action) {
                            case "backspace": return "backspace";
                            case "enter": return "keyboard_return";
                            case "hide": return "keyboard_hide";
                            case "shift": return root.shiftState === 0 ? "shift" : "";
                            default: return "";
                            }
                        }
                        readonly property string label: {
                            switch (action) {
                            case "symbols": return root.symbolsMode ? "ABC" : "!#=";
                            case "shift": return root.shiftState === 2 ? qsTr("Caps") : qsTr("Shift");
                            case "clear": return qsTr("Clear");
                            case "unlock": return qsTr("Unlock");
                            case "backspace": return qsTr("Backspace");
                            case "enter": return qsTr("Submit password");
                            case "hide": return qsTr("Hide keyboard");
                            default: return modelData.text === " " ? qsTr("Space") : root.displayCharacter(modelData);
                            }
                        }

                        objectName: `lockKey-${keyRow.index}-${index}`
                        Accessible.role: Accessible.Button
                        Accessible.name: label
                        Accessible.onPressAction: root.activateKey(modelData)

                        width: Math.max(0, root.keyUnit * modelData.units - root.keyGap)
                        height: root.keyHeight
                        color: accented ? Colours.palette.m3primary : Colours.palette.m3surfaceContainerHigh
                        radius: Config.appearance.rounding.normal
                        opacity: root.inputBlocked ? 0.45 : 1
                        enabled: !root.inputBlocked

                        Behavior on opacity {
                            Anim {}
                        }

                        StateLayer {
                            color: cap.ink

                            function onClicked(): void {
                                root.hasSelection = false;
                                root.activateKey(cap.modelData);
                            }
                        }

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 2
                            radius: cap.radius
                            color: "transparent"
                            border.color: cap.accented ? cap.ink : Colours.palette.m3primary
                            border.width: Math.max(2, Math.round(3 * root.keyScale))
                            visible: cap.selected
                        }

                        MaterialIcon {
                            anchors.centerIn: parent
                            visible: text !== ""
                            text: cap.icon
                            color: cap.ink
                            font.pointSize: Math.max(8, Math.round(Config.appearance.font.size.large * root.keyScale))
                        }

                        StyledText {
                            anchors.centerIn: parent
                            width: Math.max(0, cap.width - root.keyGap)
                            visible: cap.icon === ""
                            text: cap.label
                            color: cap.ink
                            horizontalAlignment: Text.AlignHCenter
                            fontSizeMode: Text.HorizontalFit
                            minimumPointSize: 8
                            font.pointSize: Math.max(8, Math.round((cap.action ? Config.appearance.font.size.normal : Config.appearance.font.size.large) * root.keyScale))
                            font.bold: cap.accented
                        }
                    }
                }
            }
        }
    }
}
