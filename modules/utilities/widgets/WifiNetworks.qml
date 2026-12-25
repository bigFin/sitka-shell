pragma ComponentBehavior: Bound

import qs.components
import qs.services
import "../../../config"
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root
    property var shelfInk: null
    objectName: "quickSettingsWifi"
    spacing: 2

    readonly property var visibleNetworks: [...Network.networks].filter(n => n && n.ssid).sort((a, b) => {
        if (a.active !== b.active) return b.active - a.active;
        return b.strength - a.strength;
    }).slice(0, 10)

    RowLayout {
        Layout.fillWidth: true
        spacing: Config.appearance.spacing.small
        FlatButton {
            objectName: "quickSettingsWifiPower"
            shelfInk: root.shelfInk
            Layout.fillWidth: true
            text: Network.wifiEnabled ? qsTr("Turn Wi-Fi off") : qsTr("Turn Wi-Fi on")
            onClicked: Network.toggleWifi()
        }
        FlatButton {
            objectName: "quickSettingsWifiScan"
            shelfInk: root.shelfInk
            visible: Network.wifiEnabled
            enabled: !Network.scanning
            text: Network.scanning ? qsTr("Scanning…") : qsTr("Scan")
            glyph: "refresh"
            Accessible.description: qsTr("Scan for Wi-Fi networks")
            onClicked: Network.rescanWifi()
        }
    }

    Repeater {
        model: Network.wifiEnabled ? root.visibleNetworks : []
        FlatButton {
            required property var modelData
            objectName: "quickSettingsNetwork:" + modelData.ssid
            shelfInk: root.shelfInk
            Layout.fillWidth: true
            text: modelData.ssid
            glyph: modelData.strength >= 75 ? "signal_wifi_4_bar"
                : modelData.strength >= 50 ? "network_wifi_3_bar"
                : modelData.strength >= 25 ? "network_wifi_2_bar" : "network_wifi_1_bar"
            annotation: (modelData.isSecure ? qsTr("Secured · %1% signal") : qsTr("Open · %1% signal")).arg(modelData.strength)
            reading: modelData.active ? qsTr("Disconnect") : qsTr("Connect")
            actionLabel: true
            selected: modelData.active
            onClicked: {
                if (modelData.active) Network.disconnectFromNetwork();
                else Network.connectToNetwork(modelData.ssid, "");
            }
        }
    }

    StyledText {
        visible: Network.wifiEnabled && !Network.scanning && root.visibleNetworks.length === 0
        text: qsTr("No networks found")
        color: root.shelfInk?.secondary ?? Colours.palette.m3onSurfaceVariant
    }
}
