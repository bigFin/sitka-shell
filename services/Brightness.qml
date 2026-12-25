pragma Singleton
pragma ComponentBehavior: Bound

import qs.components.misc
import qs.services
import Quickshell
import Quickshell.Io
import QtQuick
import "../utils/scripts/shellParse.js" as ShellParse

Singleton {
    id: root

    property list<var> ddcMonitors: []
    readonly property list<Monitor> monitors: variants.instances
    property bool appleDisplayPresent: false
    property bool _shuttingDown: false
    property bool _ddcRescanPending: false

    Component.onDestruction: {
        _shuttingDown = true;
        ddcScanTimer.stop();
        ddcProc.running = false;
        appleDetectProc.running = false;
    }

    function parseDdcOutput(text: string): var {
        if (typeof text !== "string" || !text.trim())
            return [];
        const blocks = text.trim().split("\n\n");
        const result = [];
        for (let i = 0; i < blocks.length; i++) {
            const block = blocks[i];
            if (block.startsWith("Display ")) {
                const parsed = ShellParse.parseDdcDetectBlock(block);
                if (parsed)
                    result.push(parsed);
            }
        }
        return result;
    }

    function parseBrightnessOutput(text: string, isApple: bool): real {
        if (typeof text !== "string")
            return NaN;
        const trimmed = text.trim();
        if (!trimmed)
            return NaN;
        if (isApple) {
            if (!/^\d+$/.test(trimmed))
                return NaN;
            return Math.max(0, Math.min(1, Number(trimmed) / 101));
        }
        const parts = trimmed.split(/\s+/);
        if (parts.length < 5 || !/^\d+$/.test(parts[3]) || !/^\d+$/.test(parts[4]))
            return NaN;
        const curVal = Number(parts[3]);
        const maxVal = Number(parts[4]);
        if (!Number.isFinite(curVal) || !Number.isFinite(maxVal) || maxVal <= 0)
            return NaN;
        return Math.max(0, Math.min(1, curVal / maxVal));
    }

    function getMonitorForScreen(screen: ShellScreen): var {
        if (!screen)
            return null;
        return monitors.find(m => m && m.modelData === screen) ?? null;
    }

    function getMonitor(query: string): var {
        if (!query)
            return null;

        if (query === "active") {
            const output = WMDetector.isNiri ? WorkspaceModel.focusedMonitorName : Hypr.raw?.focusedMonitor?.name;
            return output ? monitors.find(m => m?.modelData?.name === output) ?? null : null;
        }

        if (query.startsWith("model:")) {
            const model = query.slice(6);
            return monitors.find(m => m?.modelData?.model === model) ?? null;
        }

        if (query.startsWith("serial:")) {
            const serial = query.slice(7);
            return monitors.find(m => m?.modelData?.serialNumber === serial) ?? null;
        }

        if (query.startsWith("id:")) {
            const text = query.slice(3);
            // Niri exposes connector names, not numeric output IDs.
            if (!/^\d+$/.test(text) || WMDetector.isNiri)
                return null;
            return monitors.find(m => m?.modelData && Hypr.raw?.monitorFor(m.modelData)?.id === Number(text)) ?? null;
        }

        return monitors.find(m => m?.modelData?.name === query) ?? null;
    }

    function increaseBrightness(): void {
        const monitor = getMonitor("active");
        if (monitor)
            monitor.setBrightness(monitor.brightness + 0.1);
    }

    function decreaseBrightness(): void {
        const monitor = getMonitor("active");
        if (monitor)
            monitor.setBrightness(monitor.brightness - 0.1);
    }

    function scheduleDdcScan(): void {
        if (_shuttingDown)
            return;
        ddcScanTimer.restart();
    }

    onMonitorsChanged: scheduleDdcScan()

    Timer {
        id: ddcScanTimer
        interval: 250
        repeat: false
        onTriggered: {
            if (root._shuttingDown)
                return;
            if (ddcProc.running) {
                root._ddcRescanPending = true;
                return;
            }
            root._ddcRescanPending = false;
            ddcProc.running = true;
        }
    }

    Variants {
        id: variants

        model: Quickshell.screens

        Monitor {}
    }

    Process {
        id: appleDetectProc
        running: true
        command: ["sh", "-c", "asdbctl get"] // To avoid warnings if asdbctl is not installed
        stdout: StdioCollector {
            id: appleDetectStdout
        }
        onExited: (exitCode, exitStatus) => {
            if (!root._shuttingDown)
                root.appleDisplayPresent = exitCode === 0 && exitStatus === 0 && appleDetectStdout.text.trim().length > 0;
        }
    }

    Process {
        id: ddcProc

        command: ["ddcutil", "detect", "--brief"]
        stdout: StdioCollector {
            id: ddcStdout
        }
        onExited: (exitCode, exitStatus) => {
            if (root._shuttingDown)
                return;
            if (exitCode === 0 && exitStatus === 0)
                root.ddcMonitors = root.parseDdcOutput(ddcStdout.text);
            if (root._ddcRescanPending) {
                root._ddcRescanPending = false;
                ddcScanTimer.restart();
            }
        }
        onRunningChanged: {
            // Quickshell skips onExited when the executable fails to start.
            if (!running && !root._shuttingDown && root._ddcRescanPending) {
                root._ddcRescanPending = false;
                ddcScanTimer.restart();
            }
        }
    }

    // CustomShortcut {
    //     name: "brightnessUp"
    //     description: "Increase brightness"
    //     onPressed: root.increaseBrightness()
    // }
    //
    // CustomShortcut {
    //     name: "brightnessDown"
    //     description: "Decrease brightness"
    //     onPressed: root.decreaseBrightness()
    // }

    IpcHandler {
        target: "brightness"

        function get(): real {
            return getFor("active");
        }

        // Allows searching by active/model/serial/id/name
        function getFor(query: string): real {
            const monitor = root.getMonitor(query);
            return monitor?.canSetBrightness ? monitor.brightness : -1;
        }

        function set(value: string): string {
            return setFor("active", value);
        }

        // Handles brightness value like brightnessctl: 0.1, +0.1, 0.1-, 10%, +10%, 10%-
        function setFor(query: string, value: string): string {
            const monitor = root.getMonitor(query);
            if (!monitor)
                return "Invalid monitor: " + query;
            if (!monitor.canSetBrightness)
                return "Brightness control is unavailable for monitor: " + monitor.modelData.name;
            if (typeof value !== "string" || !value.trim())
                return `Failed to parse value: ${value}\nExpected: 0.1, +0.1, 0.1-, 10%, +10%, 10%-`;

            let targetBrightness;
            if (value.endsWith("%-")) {
                const percent = parseFloat(value.slice(0, -2));
                targetBrightness = monitor.brightness - (percent / 100);
            } else if (value.startsWith("+") && value.endsWith("%")) {
                const percent = parseFloat(value.slice(1, -1));
                targetBrightness = monitor.brightness + (percent / 100);
            } else if (value.endsWith("%")) {
                const percent = parseFloat(value.slice(0, -1));
                targetBrightness = percent / 100;
            } else if (value.startsWith("+")) {
                const increment = parseFloat(value.slice(1));
                targetBrightness = monitor.brightness + increment;
            } else if (value.endsWith("-")) {
                const decrement = parseFloat(value.slice(0, -1));
                targetBrightness = monitor.brightness - decrement;
            } else if (value.includes("%") || value.includes("-") || value.includes("+")) {
                return `Invalid brightness format: ${value}\nExpected: 0.1, +0.1, 0.1-, 10%, +10%, 10%-`;
            } else {
                targetBrightness = parseFloat(value);
            }

            if (!Number.isFinite(targetBrightness))
                return `Failed to parse value: ${value}\nExpected: 0.1, +0.1, 0.1-, 10%, +10%, 10%-`;

            monitor.setBrightness(targetBrightness);

            return `Set monitor ${monitor.modelData.name} brightness to ${+monitor.brightness.toFixed(2)}`;
        }
    }

    component Monitor: QtObject {
        id: monitor

        required property ShellScreen modelData
        readonly property bool isDdc: Boolean(modelData && root.ddcMonitors.some(m => m.connector === modelData.name))
        readonly property string busNum: modelData ? (root.ddcMonitors.find(m => m.connector === modelData.name)?.busNum ?? "") : ""
        readonly property bool isAppleDisplay: Boolean(root.appleDisplayPresent && modelData?.model?.startsWith("StudioDisplay"))
        readonly property bool isInternal: /^(?:eDP|LVDS|DSI)-[0-9]+$/.test(modelData?.name ?? "")
        readonly property string brightnessBackend: isAppleDisplay ? "apple" : isDdc ? (busNum ? "ddc:" + busNum : "") : isInternal ? "backlight" : ""
        readonly property bool canSetBrightness: brightnessBackend !== ""
        property real brightness: 0
        property real queuedBrightness: NaN
        property bool _destroyed: false
        property bool _initInFlight: false
        property bool _initPending: false
        property int _initGeneration: 0
        property int _activeInitGeneration: -1
        property bool _initIsApple: false

        function _finishInit(ok: bool, text: string): void {
            if (!_initInFlight)
                return;
            const current = ok && !_destroyed && _activeInitGeneration === _initGeneration;
            const apple = _initIsApple;
            _initInFlight = false;
            _activeInitGeneration = -1;
            if (current) {
                const parsed = root.parseBrightnessOutput(text, apple);
                if (Number.isFinite(parsed))
                    monitor.brightness = parsed;
            }
            if (_initPending && !_destroyed) {
                _initPending = false;
                Qt.callLater(initBrightness);
            }
        }

        readonly property Process initProc: Process {
            stdout: StdioCollector {
                id: initStdout
            }
            onExited: (exitCode, exitStatus) => monitor._finishInit(exitCode === 0 && exitStatus === 0, initStdout.text)
            onRunningChanged: {
                // Quickshell skips onExited when the executable fails to start.
                if (!running)
                    monitor._finishInit(false, "");
            }
        }

        readonly property Timer timer: Timer {
            interval: 500
            onTriggered: {
                if (monitor._destroyed || !monitor.modelData)
                    return;
                if (!isNaN(monitor.queuedBrightness)) {
                    const next = monitor.queuedBrightness;
                    monitor.queuedBrightness = NaN;
                    monitor.setBrightness(next);
                }
            }
        }

        function setBrightness(value: real): void {
            const backend = brightnessBackend;
            const ddc = backend.startsWith("ddc:");
            if (_destroyed || !backend || !Number.isFinite(value))
                return;
            value = Math.max(0, Math.min(1, value));
            const rounded = Math.round(value * 100);
            if (Math.round(brightness * 100) === rounded) {
                queuedBrightness = NaN;
                return;
            }
            if (ddc && timer.running) {
                queuedBrightness = value;
                return;
            }

            brightness = value;

            if (backend === "apple")
                Quickshell.execDetached(["asdbctl", "set", String(rounded)]);
            else if (ddc)
                Quickshell.execDetached(["ddcutil", "-b", backend.slice(4), "setvcp", "10", String(rounded)]);
            else
                Quickshell.execDetached(["brightnessctl", "-c", "backlight", "s", `${rounded}%`]);

            if (ddc)
                timer.restart();
        }

        function initBrightness(): void {
            if (_destroyed || !modelData)
                return;
            _initGeneration++;
            const backend = brightnessBackend;
            if (!backend) {
                _initPending = false;
                initProc.running = false;
                queuedBrightness = NaN;
                timer.stop();
                return;
            }
            if (initProc.running || _initInFlight) {
                _initPending = true;
                initProc.running = false;
                return;
            }

            _initPending = false;
            _initIsApple = backend === "apple";
            _activeInitGeneration = _initGeneration;
            _initInFlight = true;

            if (_initIsApple)
                initProc.command = ["asdbctl", "get"];
            else if (backend.startsWith("ddc:"))
                initProc.command = ["ddcutil", "-b", backend.slice(4), "getvcp", "10", "--brief"];
            else
                initProc.command = ["sh", "-c", "c=$(brightnessctl -c backlight g) && m=$(brightnessctl -c backlight m) && echo a b c $c $m"];

            initProc.running = true;
        }

        onBrightnessBackendChanged: initBrightness()
        Component.onCompleted: initBrightness()
        Component.onDestruction: {
            _destroyed = true;
            _initPending = false;
            _initInFlight = false;
            queuedBrightness = NaN;
            timer.stop();
            initProc.running = false;
        }
    }
}
