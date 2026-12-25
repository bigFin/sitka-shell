pragma ComponentBehavior: Bound

import qs.components
import qs.services
import "../../../config"
import Quickshell.Bluetooth
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root
    property var shelfInk: null
    objectName: "quickSettingsBluetooth"
    spacing: 2

    required property var adapter
    readonly property bool adapterEnabled: adapter?.enabled ?? false
    readonly property bool discovering: adapter?.discovering ?? false
    property QtObject scanAdapter: null
    readonly property var devices: Bluetooth.devices.values.filter(d => d && (d.paired || d.connected)).sort((a, b) => {
        if (a.connected !== b.connected) return b.connected - a.connected;
        return (a.name || "").localeCompare(b.name || "");
    })

    function stopOwnedScan(): void {
        const owner = scanAdapter;
        scanAdapter = null;
        if (owner?.discovering) owner.discovering = false;
    }

    onAdapterChanged: stopOwnedScan()
    Component.onDestruction: stopOwnedScan()

    Connections {
        target: root.scanAdapter
        function onDiscoveringChanged(): void {
            // A scan that ends elsewhere no longer belongs to this foldout.
            if (!root.scanAdapter?.discovering) root.scanAdapter = null;
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Config.appearance.spacing.small
        FlatButton {
            objectName: "quickSettingsBluetoothPower"
            shelfInk: root.shelfInk
            Layout.fillWidth: true
            enabled: !!root.adapter
            text: !root.adapter ? qsTr("No Bluetooth adapter") : root.adapterEnabled ? qsTr("Turn Bluetooth off") : qsTr("Turn Bluetooth on")
            onClicked: if (root.adapter) root.adapter.enabled = !root.adapterEnabled
        }
        FlatButton {
            objectName: "quickSettingsBluetoothScan"
            shelfInk: root.shelfInk
            visible: root.adapterEnabled
            enabled: !root.discovering || root.scanAdapter === root.adapter
            text: !root.discovering ? qsTr("Scan") : enabled ? qsTr("Stop scan") : qsTr("Scanning…")
            glyph: "search"
            Accessible.description: qsTr("Scan for Bluetooth devices")
            onClicked: {
                if (!root.adapterEnabled) return;
                if (root.discovering) {
                    root.stopOwnedScan();
                } else {
                    root.scanAdapter = root.adapter;
                    root.adapter.discovering = true;
                }
            }
        }
    }

    Repeater {
        model: root.adapterEnabled ? root.devices : []
        FlatButton {
            required property var modelData
            objectName: "quickSettingsDevice:" + modelData.name
            shelfInk: root.shelfInk
            Layout.fillWidth: true
            text: modelData.name || qsTr("Unknown device")
            glyph: modelData.type === BluetoothDevice.Headphones || modelData.type === BluetoothDevice.Headset ? "headphones" : "bluetooth"
            reading: modelData.connected ? qsTr("Disconnect") : qsTr("Connect")
            actionLabel: true
            annotation: modelData.batteryAvailable ? qsTr("Battery: %1%").arg(Math.round(modelData.battery * 100)) : ""
            selected: modelData.connected
            onClicked: {
                if (modelData.connected) modelData.disconnect();
                else modelData.connect();
            }
        }
    }

    StyledText {
        visible: root.adapterEnabled && root.devices.length === 0
        text: root.discovering ? qsTr("Scanning…") : qsTr("No paired devices")
        color: root.shelfInk?.secondary ?? Colours.palette.m3onSurfaceVariant
    }
}
