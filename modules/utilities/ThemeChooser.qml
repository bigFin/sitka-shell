pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.components
import qs.services
import "../../config"
import "themeNames.js" as Themes

Rectangle {
    id: root
    signal finished()
    property string previewName: ""
    readonly property bool previewing: Colours.previewOwner === root && previewName !== Colours.sessionTheme
    readonly property var names: Colours.knownThemes
    readonly property int pad: Config.appearance.padding.large
    implicitHeight: header.implicitHeight + rows.implicitHeight + footer.implicitHeight + pad * 2 + layout.spacing * 2
    radius: Config.appearance.rounding.large
    color: Colours.palette.m3surface

    property Item focusedPreset: null
    // Opening the drawer lays out the list after it assigns initial focus.
    // Recheck against the settled viewport, particularly for the last preset.
    function revealFocus(): void {
        const row = focusedPreset;
        if (!row?.activeFocus || scroll.height <= 0) return;
        if (row.y < scroll.contentY) scroll.contentY = row.y;
        else if (row.y + row.height > scroll.contentY + scroll.height)
            scroll.contentY = row.y + row.height - scroll.height;
    }
    function focusRow(index: int): void {
        const row = presets.itemAt(Math.max(0, Math.min(index, presets.count - 1)));
        if (row) row.forceActiveFocus(Qt.TabFocusReason);
    }
    function finish(keep: bool): void {
        if (Colours.previewOwner === root) {
            if (keep && previewing) Colours.themeOverride = previewName;
            Colours.previewOwner = null;
        }
        finished();
    }
    Component.onCompleted: focusRow(names.indexOf(Colours.sessionTheme))
    Component.onDestruction: if (Colours.previewOwner === root) Colours.previewOwner = null
    Keys.onEscapePressed: finish(false)

    ColumnLayout {
        id: layout
        anchors.fill: parent; anchors.margins: root.pad
        spacing: Config.appearance.spacing.small
        Column {
            id: header
            Layout.fillWidth: true
            StyledText {
                text: qsTr("Shell theme"); font.weight: Font.DemiBold; font.pointSize: Config.appearance.font.size.normal
            }
            StyledText { text: qsTr("Current: %1").arg(Themes.label(Colours.sessionTheme)) }
            StyledText {
                width: parent.width; wrapMode: Text.WordWrap
                text: root.previewing ? qsTr("Preview: %1").arg(Themes.label(root.previewName)) : qsTr("Choose a finish to preview on the desktop.")
            }
        }
        Flickable {
            id: scroll
            onHeightChanged: Qt.callLater(root.revealFocus)
            onContentHeightChanged: Qt.callLater(root.revealFocus)
            Layout.fillWidth: true; Layout.fillHeight: true
            clip: true; contentHeight: rows.implicitHeight; boundsBehavior: Flickable.StopAtBounds
            Controls.ScrollBar.vertical: Controls.ScrollBar {}
            Column {
                id: rows
                width: parent.width
                Repeater {
                    id: presets
                    model: root.names
                    delegate: ThemeButton {
                        id: preset
                        required property string modelData
                        required property int index
                        width: rows.width
                        text: Themes.label(modelData)
                        marker: modelData === Colours.sessionTheme ? qsTr("Current") : root.previewing && modelData === root.previewName ? qsTr("Preview") : ""
                        swatch: Themes.swatch(modelData, Colours)
                        Accessible.description: qsTr("Preview this shell theme")
                        onClicked: {
                            root.previewName = modelData;
                            Colours.previewOwner = root;
                            forceActiveFocus(Qt.OtherFocusReason);
                        }
                        onActiveFocusChanged: if (activeFocus) {
                            root.focusedPreset = preset;
                            root.revealFocus();
                        }
                        onYChanged: if (activeFocus) Qt.callLater(root.revealFocus)
                        Keys.onUpPressed: root.focusRow(index - 1)
                        Keys.onDownPressed: root.focusRow(index + 1)
                        KeyNavigation.tab: cancel
                        KeyNavigation.backtab: keep.enabled ? keep : cancel
                    }
                }
            }
        }
        RowLayout {
            id: footer
            Layout.fillWidth: true
            ThemeButton {
                id: cancel
                Layout.fillWidth: true
                text: qsTr("Cancel"); onClicked: root.finish(false)
                Keys.onBacktabPressed: root.focusRow(root.names.indexOf(Colours.themeName))
                Keys.onTabPressed: if (keep.enabled) keep.forceActiveFocus(Qt.TabFocusReason); else root.focusRow(root.names.indexOf(Colours.themeName))
            }
            ThemeButton {
                id: keep
                Layout.fillWidth: true
                enabled: root.previewing; emphasized: enabled; opacity: enabled ? 1 : 0.5
                text: qsTr("Keep for session"); onClicked: root.finish(true)
                KeyNavigation.backtab: cancel
                Keys.onTabPressed: root.focusRow(root.names.indexOf(Colours.themeName))
            }
        }
    }
}
