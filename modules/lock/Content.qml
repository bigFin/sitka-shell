pragma ComponentBehavior: Bound

import qs.components
import qs.services
import "../../config"
import QtQuick
import QtQuick.Layouts

GridLayout {
    id: root

    required property var lock
    property bool keyboardVisible: false

    readonly property real keyboardScale: Math.min(1.2, width / 880, height / 700)

    function closeKeyboard(): void {
        keyboardVisible = false;
        keyboard.resetState();
    }

    function ensureInputFocus(): void {
        center.ensureInputFocus();
    }

    readonly property bool isPortrait: height > width
    columns: isPortrait ? 2 : 3
    flow: GridLayout.LeftToRight

    rowSpacing: Config.appearance.spacing.large * (keyboardVisible ? 1 : 2)
    columnSpacing: Config.appearance.spacing.large * 2

    Connections {
        target: root.lock

        function onUnlockingChanged(): void {
            if (root.lock.unlocking)
                root.closeKeyboard();
        }

        function onSecureChanged(): void {
            root.closeKeyboard();
        }
    }

    Connections {
        target: Config.lock

        function onEnableOnScreenKeyboardChanged(): void {
            if (!Config.lock.enableOnScreenKeyboard)
                root.closeKeyboard();
        }
    }

    ColumnLayout {
        visible: !root.keyboardVisible
        Layout.row: root.isPortrait ? 1 : 0
        Layout.column: 0
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.alignment: Qt.AlignTop
        
        spacing: Config.appearance.spacing.normal

        StyledRect {
            Layout.fillWidth: true
            implicitHeight: weather.implicitHeight

            topLeftRadius: Config.appearance.rounding.large
            radius: Config.appearance.rounding.small
            color: Colours.tPalette.m3surfaceContainer

            WeatherInfo {
                id: weather

                rootHeight: root.height
            }
        }

        StyledRect {
            Layout.fillWidth: true
            Layout.fillHeight: true

            radius: Config.appearance.rounding.small
            color: Colours.tPalette.m3surfaceContainer

            Fetch {}
        }

        StyledClippingRect {
            Layout.fillWidth: true
            implicitHeight: media.implicitHeight

            bottomLeftRadius: Config.appearance.rounding.large
            radius: Config.appearance.rounding.small
            color: Colours.tPalette.m3surfaceContainer

            Media {
                id: media

                lock: root.lock
            }
        }
    }

    Item {
        visible: root.keyboardVisible
        Layout.row: 0
        Layout.columnSpan: root.columns
        Layout.fillHeight: true
    }

    Center {
        id: center
        Layout.row: root.keyboardVisible ? 1 : 0
        Layout.column: root.keyboardVisible || root.isPortrait ? 0 : 1
        Layout.columnSpan: root.keyboardVisible ? root.columns : root.isPortrait ? 2 : 1
        Layout.alignment: Qt.AlignHCenter | Qt.AlignVCenter
        Layout.fillHeight: !root.keyboardVisible && !root.isPortrait

        lock: root.lock
        onScreenKeyboard: keyboard
        keyboardVisible: root.keyboardVisible

        onKeyboardToggleRequested: {
            if (root.keyboardVisible)
                root.closeKeyboard();
            else if (Config.lock.enableOnScreenKeyboard && !root.lock.unlocking)
                root.keyboardVisible = true;
        }
    }

    OnScreenKeyboard {
        id: keyboard
        visible: root.keyboardVisible
        Layout.row: 2
        Layout.columnSpan: root.columns
        Layout.alignment: Qt.AlignHCenter
        Layout.preferredWidth: root.isPortrait ? root.width : Math.round(880 * keyScale)

        pam: root.lock.pam
        keyScale: root.keyboardScale

        onCloseRequested: root.closeKeyboard()
    }

    Item {
        visible: root.keyboardVisible
        Layout.row: 3
        Layout.columnSpan: root.columns
        Layout.fillHeight: true
    }

    ColumnLayout {
        visible: !root.keyboardVisible
        Layout.row: root.isPortrait ? 1 : 0
        Layout.column: root.isPortrait ? 1 : 2
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.alignment: Qt.AlignTop
        
        spacing: Config.appearance.spacing.normal

        StyledRect {
            Layout.fillWidth: true
            implicitHeight: resources.implicitHeight

            topRightRadius: Config.appearance.rounding.large
            radius: Config.appearance.rounding.small
            color: Colours.tPalette.m3surfaceContainer

            Resources {
                id: resources
            }
        }

        StyledRect {
            Layout.fillWidth: true
            Layout.fillHeight: true

            bottomRightRadius: Config.appearance.rounding.large
            radius: Config.appearance.rounding.small
            color: Colours.tPalette.m3surfaceContainer

            NotifDock {
                lock: root.lock
            }
        }
    }
}
