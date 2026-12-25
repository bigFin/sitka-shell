pragma ComponentBehavior: Bound

import qs.components
import qs.services
import "../../../config"
import Quickshell
import Quickshell.Widgets
import Quickshell.Hyprland
import QtQuick
import QtQuick.Controls

StackView {
    id: root

    signal dismissed()
    required property QsMenuHandle trayItem
    property bool keyboardNavigation: false
    property bool glassSurface: false
    property var glassInk: null
    readonly property var resolvedGlassInk: glassInk ?? (glassSurface && Colours.roseVellumActive ? ({ primary: "#202624", secondary: "#28322d" }) : null)
    function handleKey(key): bool {
        if (!keyboardNavigation || !currentItem) return false;
        if (key === Qt.Key_Left || key === Qt.Key_Backspace) {
            if (depth > 1) pop();
            return true;
        }
        return currentItem.handleKey(key);
    }

    implicitWidth: currentItem?.implicitWidth ?? 0
    implicitHeight: currentItem?.implicitHeight ?? 0

    initialItem: SubMenu {
        handle: root.trayItem
    }

    pushEnter: NoAnim {}
    pushExit: NoAnim {}
    popEnter: NoAnim {}
    popExit: NoAnim {}

    HyprlandFocusGrab {
        active: WMDetector.isHyprland
        windows: [QsWindow.window]
        onCleared: root.dismissed()
    }

    component NoAnim: Transition {
        NumberAnimation {
            duration: 0
        }
    }

    component SubMenu: Column {
        id: menu

        required property QsMenuHandle handle
        property bool isSubMenu
        property bool shown
        property int keyboardIndex: -1

        function handleKey(key): bool {
            const previous = key === Qt.Key_Up || key === Qt.Key_Backtab;
            const move = previous || key === Qt.Key_Down || key === Qt.Key_Tab;
            if (key === Qt.Key_Right) {
                const row = entries.itemAt(keyboardIndex);
                if (row?.entry?.hasChildren) row.invoke();
                return true;
            }
            const activate = [Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(key);
            if (!move && !activate) return false;
            if (move || keyboardIndex < 0 || !entries.itemAt(keyboardIndex)?.entry?.enabled) {
                let index = keyboardIndex < 0 && previous ? 0 : keyboardIndex;
                for (let i = 0; i < entries.count; i++) {
                    index = (index + (previous ? -1 : 1) + entries.count) % entries.count;
                    const row = entries.itemAt(index);
                    if (row?.entry?.enabled && !row.entry.isSeparator) { keyboardIndex = index; break; }
                }
            }
            if (activate && keyboardIndex >= 0) entries.itemAt(keyboardIndex)?.invoke();
            return true;
        }

        padding: Config.appearance.padding.smaller
        spacing: Config.appearance.spacing.small

        opacity: shown ? 1 : 0
        scale: shown ? 1 : 0.8

        Component.onCompleted: shown = true
        StackView.onActivating: shown = true
        StackView.onDeactivating: shown = false
        StackView.onRemoved: destroy()

        Behavior on opacity {
            Anim {}
        }

        Behavior on scale {
            Anim {}
        }

        QsMenuOpener {
            id: menuOpener

            menu: menu.handle
        }

        Repeater {
            id: entries
            model: menuOpener.children

            StyledRect {
                id: item

                required property var modelData
                required property int index
                readonly property var entry: modelData
                function invoke(): void {
                    if (!entry?.enabled || entry.isSeparator) return;
                    if (entry.hasChildren)
                        root.push(subMenuComp.createObject(null, {handle: entry, isSubMenu: true}));
                    else {
                        entry.triggered();
                        root.dismissed();
                    }
                }

                Accessible.role: Accessible.MenuItem
                Accessible.name: entry?.text ?? ""
                Accessible.ignored: !root.keyboardNavigation || !!entry?.isSeparator
                Accessible.onPressAction: invoke()
                border.width: menu.keyboardIndex === index && root.keyboardNavigation ? 1 : 0
                border.color: root.resolvedGlassInk?.primary ?? Colours.palette.m3onSurface

                implicitWidth: Config.bar.sizes.trayMenuWidth
                implicitHeight: entry?.isSeparator ? 1 : children.implicitHeight

                radius: Config.appearance.rounding.full
                dithered: !root.glassSurface
                color: entry?.isSeparator
                    ? (root.resolvedGlassInk ? Qt.alpha(root.resolvedGlassInk.secondary, 0.35) : Colours.palette.m3outlineVariant)
                    : (root.glassSurface && rowHover.hovered && (entry?.enabled ?? false)
                        ? Qt.alpha(root.resolvedGlassInk?.primary ?? Colours.palette.m3onSurface, 0.1)
                        : "transparent")

                HoverHandler {
                    id: rowHover
                    enabled: root.glassSurface && !(item.entry?.isSeparator ?? true)
                }

                Loader {
                    id: children

                    anchors.left: parent.left
                    anchors.right: parent.right

                    active: !(item.entry?.isSeparator ?? true)
                    asynchronous: true

                    sourceComponent: Item {
                        implicitHeight: label.implicitHeight

                        StateLayer {
                            anchors.margins: -Config.appearance.padding.small / 2
                            anchors.leftMargin: -Config.appearance.padding.smaller
                            anchors.rightMargin: -Config.appearance.padding.smaller

                            radius: item.radius
                            color: root.resolvedGlassInk?.primary ?? Colours.palette.m3onSurface
                            disabled: !(item.entry?.enabled ?? false)

                            function onClicked(): void {
                                item.invoke();
                            }
                        }

                        Loader {
                            id: icon

                            anchors.left: parent.left

                            active: (item.entry?.icon ?? "") !== ""
                            asynchronous: true

                            sourceComponent: IconImage {
                                implicitSize: label.implicitHeight

                                source: item.entry?.icon ?? ""
                            }
                        }

                        StyledText {
                            id: label

                            anchors.left: icon.right
                            anchors.leftMargin: icon.active ? Config.appearance.spacing.smaller : 0

                            text: labelMetrics.elidedText
                            color: (item.entry?.enabled ?? false)
                                ? (root.resolvedGlassInk?.primary ?? Colours.palette.m3onSurface)
                                : (root.resolvedGlassInk?.secondary ?? Colours.palette.m3outline)
                            opacity: (item.entry?.enabled ?? false) ? 1 : (root.glassSurface ? 0.78 : 1)
                        }

                        TextMetrics {
                            id: labelMetrics

                            text: item.entry?.text ?? ""
                            font.pointSize: label.font.pointSize
                            font.family: label.font.family

                            elide: Text.ElideRight
                            elideWidth: Config.bar.sizes.trayMenuWidth - (icon.active ? icon.implicitWidth + label.anchors.leftMargin : 0) - (expand.active ? expand.implicitWidth + Config.appearance.spacing.normal : 0)
                        }

                        Loader {
                            id: expand

                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right

                            active: item.entry?.hasChildren ?? false
                            asynchronous: true

                            sourceComponent: MaterialIcon {
                                text: "chevron_right"
                                color: (item.entry?.enabled ?? false)
                                    ? (root.resolvedGlassInk?.primary ?? Colours.palette.m3onSurface)
                                    : (root.resolvedGlassInk?.secondary ?? Colours.palette.m3outline)
                                opacity: (item.entry?.enabled ?? false) ? 1 : (root.glassSurface ? 0.78 : 1)
                            }
                        }
                    }
                }
            }
        }

        Loader {
            active: menu.isSubMenu
            asynchronous: true

            sourceComponent: Item {
                implicitWidth: back.implicitWidth
                implicitHeight: back.implicitHeight + Config.appearance.spacing.small / 2

                Item {
                    anchors.bottom: parent.bottom
                    implicitWidth: back.implicitWidth
                    implicitHeight: back.implicitHeight

                    StyledRect {
                        anchors.fill: parent
                        anchors.margins: -Config.appearance.padding.small / 2
                        anchors.leftMargin: -Config.appearance.padding.smaller
                        anchors.rightMargin: -Config.appearance.padding.smaller * 2

                        radius: Config.appearance.rounding.full
                        color: Colours.palette.m3secondaryContainer

                        StateLayer {
                            radius: parent.radius
                            color: Colours.palette.m3onSecondaryContainer

                            function onClicked(): void {
                                root.pop();
                            }
                        }
                    }

                    Row {
                        id: back

                        anchors.verticalCenter: parent.verticalCenter

                        MaterialIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "chevron_left"
                            color: Colours.palette.m3onSecondaryContainer
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("Back")
                            color: Colours.palette.m3onSecondaryContainer
                        }
                    }
                }
            }
        }
    }

    Component {
        id: subMenuComp

        SubMenu {}
    }
}
