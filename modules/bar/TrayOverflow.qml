pragma ComponentBehavior: Bound

import qs.components
import qs.components.effects
import qs.services
import "../../config"
import "../utilities/glassInk.mjs" as GlassInk
import "popouts" as Popouts
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import QtQuick
import QtQuick.Controls as Controls

StyledRect {
    id: root

    required property real availableHeight
    required property real availableWidth
    property var textureHub: null
    property size viewSize: Qt.size(width, height)
    property point surfaceOrigin: Qt.point(x, y)
    property bool glassActive: false
    property string glassPreset: "off"
    property var glassValues: ({})
    property bool isDarkTheme: true
    readonly property alias glassRendering: glass.rendering
    readonly property var glassInk: GlassInk.exposedInk(glass.rendering, Colours.light)
    signal dismissed()

    // A menu handle belongs to one SNI instance, not its current row or app ID.
    property var items: SystemTray.items.values
    property SystemTrayItem initialMenu: null
    property SystemTrayItem selected: null
    property bool showingMenu: false
    readonly property bool selectionValid: !!selected?.menu && SystemTray.items.values.includes(selected)
    function checkContents(): void {
        if (showingMenu ? !selectionValid : items.length === 0) dismissed();
    }
    onSelectionValidChanged: Qt.callLater(checkContents)
    onItemsChanged: Qt.callLater(checkContents)
    Component.onCompleted: {
        if (initialMenu) { selected = initialMenu; showingMenu = true; }
        Qt.callLater(checkContents);
        Qt.callLater(focusContents);
    }
    function focusContents(): void {
        if (showingMenu) root.forceActiveFocus();
        else rows.forceActiveFocus();
    }
    onShowingMenuChanged: Qt.callLater(focusContents)

    readonly property int pad: Config.appearance.padding.normal
    readonly property int rowHeight: Math.max(32, heading.implicitHeight + pad)
    implicitWidth: Math.min(availableWidth, Config.bar.sizes.trayMenuWidth + 4 * pad)
    implicitHeight: Math.min(availableHeight, heading.height + 3 * pad + (showingMenu ? menuLoader.implicitHeight : Math.min(8, rows.count) * rowHeight))
    color: glass.rendering ? "transparent" : Colours.tPalette.m3surfaceContainer
    dithered: !glass.rendering
    enableFillets: !glass.rendering
    border.width: glass.rendering ? 1 : 0
    border.color: glass.rendering ? Qt.alpha(Colours.palette.m3outlineVariant, 0.35) : "transparent"
    radius: Config.appearance.rounding.normal
    focus: true
    Keys.onEscapePressed: dismissed()
    Keys.onPressed: event => {
        if (showingMenu && menuLoader.item?.handleKey(event.key)) event.accepted = true;
    }

    LivingGlassPlate {
        id: glass
        anchors.fill: parent
        z: -1
        active: root.glassActive && root.visible && root.width > 0 && root.height > 0
        textureHub: root.textureHub
        viewSize: root.viewSize
        surfaceOrigin: root.surfaceOrigin
        dockEdge: "top"
        shoulderWidth: 0
        cornerRadius: root.radius
        preset: root.glassPreset
        values: root.glassValues
        isDarkTheme: root.isDarkTheme
    }

    function activate(item: SystemTrayItem, button: int): void {
        if (!item || !SystemTray.items.values.includes(item)) return;
        if (button === Qt.RightButton || (button === Qt.LeftButton && item.onlyMenu)) {
            if (item.hasMenu && item.menu) {
                selected = item;
                showingMenu = true;
            }
        } else {
            if (button === Qt.MiddleButton) item.secondaryActivate();
            else item.activate();
            dismissed();
        }
    }

    StyledText {
        id: heading
        anchors { top: parent.top; left: parent.left; right: parent.right; margins: root.pad }
        text: root.showingMenu ? (root.selected?.title || root.selected?.id || qsTr("Tray menu")) : qsTr("System tray")
        color: root.glassInk?.primary ?? Colours.palette.m3onSurface
        font.bold: true
        elide: Text.ElideRight
    }

    ListView {
        id: rows
        anchors { top: heading.bottom; left: parent.left; right: parent.right; bottom: parent.bottom; margins: root.pad }
        clip: true
        visible: !root.showingMenu
        model: root.items
        focus: visible
        keyNavigationEnabled: true
        Keys.onReturnPressed: currentItem?.invoke(Qt.LeftButton)
        Keys.onEnterPressed: currentItem?.invoke(Qt.LeftButton)
        Keys.onSpacePressed: currentItem?.invoke(Qt.LeftButton)
        Keys.onMenuPressed: currentItem?.invoke(Qt.RightButton)
        boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: Controls.ScrollBar {}
        delegate: MouseArea {
            id: row
            required property SystemTrayItem modelData
            width: rows.width
            height: root.rowHeight
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            cursorShape: Qt.PointingHandCursor
            Accessible.role: Accessible.Button
            Accessible.name: title.text
            function invoke(button): void { root.activate(modelData, button); }
            Accessible.onPressAction: invoke(Qt.LeftButton)
            onClicked: mouse => invoke(mouse.button)
            Rectangle {
                anchors.fill: parent
                radius: Config.appearance.rounding.small
                color: row.containsMouse
                    ? (root.glassRendering
                        ? Qt.alpha(Colours.light ? "#202624" : Colours.palette.m3onSurface, Colours.light ? 0.12 : 0.14)
                        : Colours.palette.m3surfaceContainerHigh)
                    : "transparent"
                border.width: row.ListView.isCurrentItem && rows.activeFocus ? 1 : 0
                border.color: root.glassInk?.primary ?? Colours.palette.m3onSurface
            }
            IconImage {
                id: icon
                anchors.left: parent.left
                anchors.leftMargin: root.pad
                anchors.verticalCenter: parent.verticalCenter
                implicitSize: Math.min(20, row.height)
                source: row.modelData?.icon ?? ""
            }
            StyledText {
                id: title
                anchors { left: icon.right; right: parent.right; verticalCenter: parent.verticalCenter; margins: root.pad }
                color: root.glassInk?.primary ?? Colours.palette.m3onSurface
                text: row.modelData?.title || row.modelData?.tooltipTitle || row.modelData?.id || qsTr("Tray item")
                elide: Text.ElideRight
            }
        }
    }

    Flickable {
        anchors.fill: rows
        clip: true
        visible: root.showingMenu
        contentHeight: menuLoader.height
        boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: Controls.ScrollBar {}
        Loader {
            id: menuLoader
            width: parent.width
            active: root.showingMenu && root.selectionValid
            sourceComponent: Popouts.TrayMenu {
                keyboardNavigation: true
                trayItem: root.selected.menu
                glassSurface: root.glassRendering
                glassInk: root.glassInk
                onDismissed: root.dismissed()
            }
        }
    }
}
