import QtQuick
import QtTest
import Fixture
import "."

TestCase {
    id: testCase
    name: "QuickSettingsControls"
    when: windowShown
    visible: true
    width: 324; height: 580

    Component {
        id: drawer
        Wrapper { visibilities: PersistentProperties { utilities: true; keyboardDrawer: "utilities" } }
    }
    QtObject { id: speakers; property int id: 1; property bool ready: true; property string description: "Built-in Analog Stereo Speakers"; property QtObject audio: QtObject { property real volume; property bool muted } }
    QtObject { id: headphones; property int id: 2; property bool ready: true; property string description: "Studio USB Headphones"; property QtObject audio: QtObject { property real volume: 0.4; property bool muted } }
    QtObject { id: adapter; property bool enabled: true; property bool discovering: false }
    QtObject {
        id: device
        property string name: "Wireless Studio Headphones (Bedroom)"
        property int type: BluetoothDevice.Headphones
        property bool paired: true
        property bool connected: true
        property bool batteryAvailable: true
        property real battery: 0.72
        property string request: ""
        function connect() { request = "connect" }
        function disconnect() { request = "disconnect" }
    }
    readonly property var wifi: ({ssid:"Fernnet upstairs studio network", strength:82, active:true, isSecure:true})
    readonly property var weakWifi: ({ssid:"Fernnet garden", strength:34, active:false, isSecure:true})

    function init() {
        testCase.width = 324;
        testCase.height = 580;
        Audio.sink = speakers;
        Audio.sinks = [speakers, headphones];
        Audio.source = null;
        Audio.requestedSink = null;
        Audio.writes = 0;
        BacklightFixture.present = false;
        BacklightFixture.writeFailed = false;
        BacklightFixture.level = 0.48;
        BacklightFixture.requests = 0;
        speakers.ready = true;
        speakers.audio.volume = 0.62;
        speakers.audio.muted = false;
        Colours.themeOverride = "OsakaJade";
        Network.wifiEnabled = true;
        Network.active = wifi;
        Network.networks = [wifi, weakWifi];
        Network.request = "";
        Network.scanning = false;
        adapter.enabled = true;
        adapter.discovering = false;
        Bluetooth.adapters.values = [adapter];
        Bluetooth.devices.values = [device];
        device.connected = true;
        device.batteryAvailable = true;
        device.battery = 0.72;
        device.request = "";
        WindowCollectionModel.runningApps = [];
        WMService.requestedWindow = "";
        IdleInhibitor.enabled = Recorder.running = Notifs.dnd = NightLight.enabled = false;
    }

    function showDrawer() {
        const panel = createTemporaryObject(drawer, testCase);
        verify(panel);
        waitForRendering(panel);
        return panel;
    }
    function row(panel, section) { return findChild(panel, "quickSettings:" + section); }
    function press(control, key) {
        verify(control?.visible && control.enabled);
        control.forceActiveFocus();
        keyClick(key ?? Qt.Key_Return);
    }

    function findText(item, text) {
        if (item.text === text && item.color !== undefined) return item;
        for (const child of item.children) {
            const found = findText(child, text);
            if (found) return found;
        }
        return null;
    }

    function test_lightGlassForegroundPreservesStockAndContainerInk() {
        const panel = showDrawer();
        Colours.themeOverride = "EverforestLight";
        panel.outputName = "eDP-1";
        BacklightFixture.present = true;
        const heading = findChild(panel, "quickSettingsHeading");
        const volume = findChild(panel, "quickSettingsVolumeReading");
        const brightness = findChild(panel, "quickSettingsBrightnessReading");
        const wifiRow = row(panel, "wifi");
        verify(Qt.colorEqual(heading.color, "#d3c2c9"));
        compare(volume.color, Colours.interactionInk);
        compare(brightness.color, Colours.interactionInk);

        panel.glassSurface = true;
        verify(Qt.colorEqual(heading.color, "#28322d"));
        verify(Qt.colorEqual(volume.color, "#202624"));
        verify(Qt.colorEqual(brightness.color, "#202624"));
        verify(Qt.colorEqual(wifiRow.secondaryInk, "#28322d"));
        press(wifiRow);
        const network = findChild(panel, "quickSettingsNetwork:" + wifi.ssid);
        verify(Qt.colorEqual(network.primaryInk, "#202624"));
        verify(Qt.colorEqual(network.secondaryInk, "#28322d"));

        press(row(panel, "more"));
        const timer = findText(findChild(panel, "quickSettingsPomodoro"), "25:00");
        verify(timer);
        compare(timer.color, Colours.palette.m3onPrimaryContainer);

        panel.glassSurface = false;
        compare(heading.color, Colours.palette.m3onSurfaceVariant);
        compare(timer.color, Colours.palette.m3onPrimaryContainer);
        Colours.themeOverride = "OsakaJade";
        panel.glassSurface = true;
        compare(heading.color, Colours.palette.m3onSurfaceVariant);
        compare(volume.color, Colours.interactionInk);
        compare(wifiRow.secondaryInk, Colours.palette.m3onSurfaceVariant);
    }

    function test_railConfirmedActionsAndRecovery() {
        const panel = showDrawer();
        const rail = findChild(panel, "quickSettingsVolume"), readout = findChild(panel, "quickSettingsVolumeReading"), mute = findChild(panel, "quickSettingsMute");
        compare(readout.text, "62%");
        mouseClick(rail, 35, rail.height / 2);
        compare(Audio.writes, 1);
        verify(Audio.requestedVolume < 0.2);
        compare(rail.confirmedPosition, 0.62);
        compare(readout.text, "62%");
        tryCompare(rail, "value", 0.62);
        mouseClick(rail, 35, rail.height / 2);
        compare(Audio.writes, 2, "a dropped request must not prevent retrying the same position");
        mouseDrag(rail, 70, rail.height / 2, 90, 0);
        verify(Audio.requestedVolume > 0.45 && Audio.requestedVolume < 0.65);
        speakers.audio.volume = 0;
        compare(readout.text, "0%");
        rail.forceActiveFocus();
        keyClick(Qt.Key_End);
        compare(Audio.requestedVolume, 1);
        keyClick(Qt.Key_Right);
        compare(Audio.requestedVolume, 0.05);
        mouseWheel(rail, 80, rail.height / 2, 0, 120);
        compare(Audio.requestedVolume, 0.05);
        speakers.audio.volume = 1;
        press(mute, Qt.Key_Space);
        compare(mute.text, "Unmute");
        compare(readout.text, "100%");
        verify(rail.Accessible.description.includes("muted"));
        press(mute);
        verify(!Audio.muted);
        Audio.sink = null;
        compare(readout.text, "Unavailable");
        verify(!rail.enabled && !mute.enabled);
        Audio.sink = headphones;
        compare(readout.text, "40%");
        verify(rail.enabled && mute.enabled);
    }

    function test_laptopBrightnessAppearsOnlyWithReadback() {
        const panel = showDrawer();
        const face = findChild(panel, "quickSettingsBrightnessRail");
        const control = findChild(panel, "quickSettingsBrightness");
        const value = findChild(panel, "quickSettingsBrightnessReading");
        const error = findChild(panel, "quickSettingsBrightnessError");
        const baseHeight = panel.height;
        BacklightFixture.present = true;
        panel.outputName = "DP-1";
        verify(!face.visible && !control.enabled);
        compare(panel.height, baseHeight);
        panel.outputName = "eDP-1";
        verify(face.visible && control.enabled);
        tryVerify(() => panel.height > baseHeight);
        compare(value.text, "48%");
        compare(control.Accessible.name, "Built-in display brightness");
        mouseClick(control, 80, control.height / 2);
        compare(BacklightFixture.requests, 1);
        verify(BacklightFixture.lastRequest < 0.4);
        compare(value.text, "48%");
        BacklightFixture.writeFailed = true;
        verify(error.visible);
        control.forceActiveFocus();
        keyClick(Qt.Key_Up);
        compare(BacklightFixture.requests, 2);
        fuzzyCompare(BacklightFixture.lastRequest, 0.53, 0.001);
        BacklightFixture.writeFailed = false;
        BacklightFixture.level = 0.5;
        compare(value.text, "50%");
        verify(!error.visible);
        BacklightFixture.level = 0;
        compare(value.text, "0%");
        mouseWheel(control, 80, control.height / 2, 0, 120);
        compare(BacklightFixture.lastRequest, 0.05);
        compare(value.text, "0%");
        BacklightFixture.present = false;
        verify(!face.visible);
        tryCompare(panel, "height", baseHeight);
        BacklightFixture.present = true;
        verify(face.visible);
        control.forceActiveFocus();
        keyClick(Qt.Key_Escape);
        verify(!panel.visibilities.utilities && !face.visible);
        compare(Audio.writes, 0);
    }

    function test_sharedDetailsAndConfirmedServices() {
        const panel = showDrawer();
        const details = findChild(panel, "quickSettingsDetails");
        verify(!details.visible);
        compare(row(panel, "wifi").reading, wifi.ssid);
        compare(row(panel, "bluetooth").reading, device.name);
        compare(row(panel, "output").reading, speakers.description);
        compare(row(panel, "theme").reading, "Osaka Jade");
        mouseClick(row(panel, "wifi"));
        verify(details.visible);
        const currentNetwork = findChild(panel, "quickSettingsNetwork:" + wifi.ssid);
        const weakNetwork = findChild(panel, "quickSettingsNetwork:" + weakWifi.ssid);
        verify(currentNetwork.selected && !weakNetwork.selected);
        compare(currentNetwork.glyph, "signal_wifi_4_bar");
        compare(weakNetwork.glyph, "network_wifi_2_bar");
        compare(currentNetwork.annotation, "Secured · 82% signal");
        compare(weakNetwork.annotation, "Secured · 34% signal");
        press(findChild(panel, "quickSettingsWifiPower"));
        compare(Network.request, "power");
        compare(row(panel, "wifi").reading, wifi.ssid);
        Network.wifiEnabled = false;
        compare(row(panel, "wifi").reading, "Off");
        verify(!findChild(panel, "quickSettingsWifiScan").visible);
        Network.wifiEnabled = true;
        press(findChild(panel, "quickSettingsWifiScan"));
        compare(Network.request, "scan");
        verify(!findChild(panel, "quickSettingsWifiScan").enabled);
        Network.scanning = false;
        press(findChild(panel, "quickSettingsNetwork:" + wifi.ssid));
        compare(Network.request, "disconnect");

        press(row(panel, "bluetooth"));
        verify(!findChild(panel, "quickSettingsWifi")?.visible);
        press(findChild(panel, "quickSettingsBluetoothScan"));
        verify(adapter.discovering);
        press(findChild(panel, "quickSettingsBluetoothScan"));
        verify(!adapter.discovering);
        const headphonesButton = findChild(panel, "quickSettingsDevice:" + device.name);
        compare(headphonesButton.annotation, "Battery: 72%");
        press(headphonesButton);
        compare(device.request, "disconnect");
        compare(row(panel, "bluetooth").reading, device.name);
        device.connected = false;
        compare(row(panel, "bluetooth").reading, "Not connected");
        press(findChild(panel, "quickSettingsBluetoothPower"));
        verify(!adapter.enabled);
        compare(row(panel, "bluetooth").reading, "Off");
        Bluetooth.adapters.values = [];
        compare(row(panel, "bluetooth").reading, "No adapter");
        verify(!findChild(panel, "quickSettingsBluetoothPower").enabled);

        press(row(panel, "output"));
        verify(!findChild(panel, "quickSettingsBluetooth")?.visible);
        press(findChild(panel, "quickSettingsSink:2"));
        compare(Audio.requestedSink, headphones);
        compare(row(panel, "output").reading, speakers.description);
        Audio.sink = headphones;
        compare(row(panel, "output").reading, headphones.description);
        compare(findChild(panel, "quickSettingsSink:2").reading, "Current");
        press(row(panel, "output"));
        verify(!details.visible);
    }

    function test_bluetoothBatteryReadback() {
        const panel = showDrawer();
        press(row(panel, "bluetooth"));
        const control = findChild(panel, "quickSettingsDevice:" + device.name);
        compare(control.annotation, "Battery: 72%");
        device.battery = 0;
        compare(control.annotation, "Battery: 0%");
        device.batteryAvailable = false;
        compare(control.annotation, "");
        device.battery = 0.72;
        compare(control.annotation, "", "stale battery fraction is unavailable");
        device.batteryAvailable = true;
        compare(control.annotation, "Battery: 72%");
    }

    function test_bluetoothScanLifecycle_data() {
        const cases = [];
        for (const exit of ["switch", "escape", "dismiss", "destroy"])
            for (const preExisting of [false, true])
                cases.push({tag: exit + (preExisting ? "-existing" : "-owned"), exit, preExisting});
        return cases;
    }

    function test_bluetoothScanLifecycle(data) {
        adapter.discovering = data.preExisting;
        const panel = showDrawer();
        press(row(panel, "bluetooth"));
        const scan = findChild(panel, "quickSettingsBluetoothScan");
        if (data.preExisting) {
            verify(scan.visible && !scan.enabled);
            mouseClick(scan);
        } else {
            press(scan);
        }
        verify(adapter.discovering);

        switch (data.exit) {
        case "switch":
            press(row(panel, "output"));
            verify(findChild(panel, "quickSettingsSink:2").visible);
            break;
        case "escape":
            keyClick(Qt.Key_Escape);
            verify(!panel.visibilities.utilities);
            break;
        case "dismiss":
            panel.visibilities.utilities = false;
            break;
        case "destroy":
            panel.destroy();
            break;
        }
        tryVerify(() => !findChild(testCase, "quickSettingsBluetoothScan"));
        compare(adapter.discovering, data.preExisting);
    }

    function test_bluetoothLeavesLaterDiscoveryAlone() {
        const panel = showDrawer();
        press(row(panel, "bluetooth"));
        const scan = findChild(panel, "quickSettingsBluetoothScan");
        press(scan);
        verify(adapter.discovering);
        adapter.discovering = false;
        adapter.discovering = true;
        verify(!scan.enabled);
        press(row(panel, "output"));
        tryVerify(() => !findChild(panel, "quickSettingsBluetoothScan"));
        verify(adapter.discovering);
    }

    function test_fullReadingsFitBothFinishes() {
        testCase.width = 270;
        const panel = showDrawer();
        for (const finish of ["OsakaJade", "RoseVellum"]) {
            Colours.themeOverride = finish;
            for (const section of ["wifi", "bluetooth", "output", "theme"]) {
                const control = row(panel, section);
                const label = control.contentItem.children.find(item => item.text === control.reading);
                verify(label?.visible && !label.truncated, `${finish}: ${control.reading}`);
                verify(label.contentWidth <= label.width + 1, `${finish}: ${control.reading} width`);
                verify(label.contentHeight <= label.height + 1, `${finish}: ${control.reading} height`);
                verify(control.Accessible.name.includes(control.reading));
            }
        }
    }

    function test_extraControlsAndAppKeyboardHandoff() {
        WindowCollectionModel.runningApps = [{id:"fixture", windows:[{id:"window-1"}]}];
        const panel = showDrawer();
        press(row(panel, "more"));
        for (const [name, active] of [["Caffeine", () => IdleInhibitor.enabled], ["Record", () => Recorder.running],
            ["DND", () => Notifs.dnd], ["Night Light", () => NightLight.enabled]]) {
            const control = findChild(panel, "quickSettingsToggle:" + name);
            press(control);
            verify(active() && control.Accessible.checked);
            press(control, Qt.Key_Space);
            verify(!active() && !control.Accessible.checked);
        }
        press(findChild(panel, "quickSettingsApp:fixture"));
        compare(WMService.requestedWindow, "window-1");
        verify(panel.visibilities.utilities && !panel.ownsKeys);
    }

    function test_themePreviewCancelKeepAndClose() {
        const panel = showDrawer();
        press(row(panel, "theme"));
        keyClick(Qt.Key_Down);
        keyClick(Qt.Key_Return);
        compare(Colours.themeName, "RoseVellum");
        compare(row(panel, "theme").reading, "Osaka Jade");
        keyClick(Qt.Key_Escape);
        verify(panel.visibilities.utilities && row(panel, "theme").activeFocus);
        compare(Colours.themeName, "OsakaJade");
        keyClick(Qt.Key_Return);
        keyClick(Qt.Key_Down);
        keyClick(Qt.Key_Return);
        keyClick(Qt.Key_Tab);
        keyClick(Qt.Key_Tab);
        keyClick(Qt.Key_Space);
        compare(Colours.themeOverride, "RoseVellum");
        compare(row(panel, "theme").reading, "Rose Vellum");
        keyClick(Qt.Key_Return);
        keyClick(Qt.Key_Up);
        keyClick(Qt.Key_Return);
        compare(Colours.themeName, "OsakaJade");
        verify(panel.choosing);
        panel.visibilities.utilities = false; // An outside dismissal comes through this property.
        compare(Colours.themeName, "RoseVellum");
        compare(Colours.previewOwner, null);
        verify(!panel.choosing);
        compare(panel.height, 0);
    }

    function test_shortViewportAndMoreTimer() {
        testCase.width = 270;
        testCase.height = 170;
        const panel = showDrawer();
        const more = row(panel, "more"), details = findChild(panel, "quickSettingsDetails");
        panel.forceActiveFocus();
        keyClick(Qt.Key_Tab);
        verify(findChild(panel, "quickSettingsVolume").activeFocus);
        for (let i = 0; i < 6; i++) keyClick(Qt.Key_Tab);
        verify(more.activeFocus);
        const visibleInPanel = control => {
            const y = control.mapToItem(panel, 0, 0).y;
            return y >= -1 && y + control.height <= panel.height + 1;
        };
        tryVerify(() => visibleInPanel(more));
        keyClick(Qt.Key_Space);
        const pomodoro = findChild(panel, "quickSettingsPomodoro"), start = findChild(panel, "quickSettingsPomodoroPlay");
        verify(details.visible && pomodoro.visible);
        press(start);
        tryVerify(() => visibleInPanel(start));
        verify(pomodoro.isRunning);
        press(row(panel, "wifi"));
        verify(!pomodoro.visible && pomodoro.isRunning);
        tryVerify(() => pomodoro.remainingSeconds < 1500, 1600);
        press(more);
        compare(findChild(panel, "quickSettingsPomodoro"), pomodoro);
        press(start);
        verify(!pomodoro.isRunning);
        keyClick(Qt.Key_Escape);
        verify(!panel.visibilities.utilities);
        panel.visibilities.utilities = true;
        verify(!details.visible && !pomodoro.visible);
    }
}
