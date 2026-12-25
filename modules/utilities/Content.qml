pragma ComponentBehavior: Bound

import qs.components
import qs.services
import "../../config"
import "widgets" as Widgets
import "themeNames.js" as ThemeNames
import "glassInk.mjs" as GlassInk
import Quickshell.Bluetooth
import QtQuick
import QtQuick.Layouts

Rectangle {
    id: root

    signal appActivated()
    signal themeOpened()
    required property var backlight
    property bool glassSurface: false
    readonly property var shelfInk: GlassInk.exposedInk(glassSurface, Colours.light)
    property string detail: ""
    readonly property bool choosingTheme: detail === "theme"
    readonly property var adapter: Bluetooth.adapters.values[0] ?? null
    readonly property var connectedDevices: Bluetooth.devices.values.filter(device => device?.connected)
    readonly property int inset: Config.appearance.padding.large

    function collapse(): void { detail = ""; }
    function focusStart(): void {
        if (!volume.focusRail() && !brightness.focusRail()) wifi.forceActiveFocus(Qt.TabFocusReason);
    }
    function toggleDetail(section: string, trigger: Item): void {
        trigger.forceActiveFocus(Qt.OtherFocusReason);
        detail = detail === section ? "" : section;
        if (choosingTheme) themeOpened();
    }

    implicitWidth: 324
    implicitHeight: face.implicitHeight + 2 * inset
    color: glassSurface ? "transparent" : Colours.tPalette.m3surface
    border.width: glassSurface ? 0 : 1
    border.color: Qt.alpha(Colours.palette.m3onSurface, 0.24)

    ColumnLayout {
        id: face
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: root.inset
        spacing: 0

        StyledText {
            objectName: "quickSettingsHeading"
            Layout.bottomMargin: Config.appearance.spacing.small
            text: qsTr("Quick Settings")
            font.family: Config.appearance.font.family.mono
            font.pointSize: Config.appearance.font.size.small
            font.weight: Font.DemiBold
            color: root.shelfInk?.secondary ?? Colours.palette.m3onSurfaceVariant
            Accessible.role: Accessible.Heading
            Accessible.name: text
        }

        Widgets.VolumeRail { id: volume; Layout.fillWidth: true; shelfInk: root.shelfInk }
        Widgets.BrightnessRail {
            id: brightness
            Layout.fillWidth: true
            Layout.topMargin: Config.appearance.spacing.small
            backlight: root.backlight
            shelfInk: root.shelfInk
        }
        Rule { Layout.topMargin: Config.appearance.spacing.small }
        StatusRow {
            id: wifi
            section: "wifi"
            text: qsTr("Wi-Fi")
            glyph: Network.wifiEnabled ? "wifi" : "wifi_off"
            reading: !Network.wifiEnabled ? qsTr("Off") : Network.active?.ssid || qsTr("Not connected")
        }
        Rule {}
        StatusRow {
            section: "bluetooth"
            text: qsTr("Bluetooth")
            glyph: root.adapter?.enabled ? "bluetooth" : "bluetooth_disabled"
            reading: !root.adapter ? qsTr("No adapter") : !root.adapter.enabled ? qsTr("Off")
                : root.connectedDevices.length > 1 ? qsTr("%1 connected").arg(root.connectedDevices.length)
                : root.connectedDevices.length ? root.connectedDevices[0].name || qsTr("Connected") : qsTr("Not connected")
        }
        Rule {}
        StatusRow {
            section: "output"
            text: qsTr("Output")
            glyph: "speaker"
            reading: volume.hasOutput ? Audio.sink.description || Audio.sink.name || qsTr("Unknown output") : qsTr("Unavailable")
        }
        Rule {}
        StatusRow {
            id: theme
            section: "theme"
            text: qsTr("Theme")
            reading: ThemeNames.label(Colours.sessionTheme)
            swatch: ThemeNames.swatch(Colours.sessionTheme, Colours)
        }
        Rule {}
        StatusRow {
            section: "more"
            text: qsTr("More")
            glyph: "more_horiz"
        }

        ColumnLayout {
            id: details
            objectName: "quickSettingsDetails"
            Layout.fillWidth: true
            visible: root.detail !== ""
            spacing: Config.appearance.spacing.small

            Rule {}
            Loader {
                Layout.fillWidth: true
                active: root.detail !== "" && root.detail !== "more"
                sourceComponent: {
                    switch (root.detail) {
                    case "wifi": return wifiDetails;
                    case "bluetooth": return bluetoothDetails;
                    case "output": return outputDetails;
                    case "theme": return themeDetails;
                    default: return null;
                    }
                }
            }

            // Keep the timer and app dock alive even when another section is shown.
            ColumnLayout {
                id: more
                objectName: "quickSettingsMore"
                Layout.fillWidth: true
                visible: root.detail === "more"
                spacing: Config.appearance.spacing.small
                Widgets.QuickToggles { Layout.fillWidth: true; shelfInk: root.shelfInk }
                Rule {}
                Widgets.PomodoroTimer { Layout.fillWidth: true; shelfInk: root.shelfInk }
                Rule {}
                Widgets.AppDock {
                    Layout.fillWidth: true
                    shelfInk: root.shelfInk
                    onAppActivated: root.appActivated()
                }
            }
        }
    }

    Component { id: wifiDetails; Widgets.WifiNetworks { shelfInk: root.shelfInk } }
    Component { id: bluetoothDetails; Widgets.BluetoothDevices { adapter: root.adapter; shelfInk: root.shelfInk } }
    Component { id: outputDetails; Widgets.VolumeMixer { shelfInk: root.shelfInk } }
    Component {
        id: themeDetails
        ThemeChooser {
            // Bound the presets inside the shared area; the chooser scrolls its list.
            implicitHeight: 240
            onFinished: {
                root.collapse();
                theme.forceActiveFocus(Qt.TabFocusReason);
            }
        }
    }

    component Rule: Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Qt.alpha(Colours.palette.m3onSurface, 0.19)
    }

    component StatusRow: Widgets.FlatButton {
        id: row
        required property string section
        objectName: "quickSettings:" + section
        Layout.fillWidth: true
        shelfInk: root.shelfInk
        minimumHeight: 35
        selected: root.detail === section
        trailingIcon: selected ? "expand_less" : "expand_more"
        Accessible.description: selected ? qsTr("Hide details") : qsTr("Show details")
        onClicked: root.toggleDetail(section, this)
    }
}
