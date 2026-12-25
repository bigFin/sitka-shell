import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { accessSync, chmodSync, constants, copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { delimiter, join, resolve } from 'node:path';
import test from 'node:test';

const findBin = name => (process.env.PATH || '').split(delimiter).map(dir => resolve(dir, name)).find(path => {
    try { accessSync(path, constants.X_OK); return true; }
    catch { return false; }
});
const qs = process.env.QUICKSHELL || findBin('quickshell') || findBin('qs');
const options = { skip: !qs && 'Quickshell is required for service hardening integration tests' };

function makeTempRoot(t, prefix) {
    const dir = mkdtempSync(join(existsSync('/tmp/opencode') ? '/tmp/opencode' : tmpdir(), prefix));
    t.after(() => rmSync(dir, { recursive: true, force: true }));
    for (const sub of ['bin', 'home', 'run', 'cache', 'data', 'state', 'services', 'utils/scripts', 'config', 'components/misc'])
        mkdirSync(join(dir, sub), { recursive: true, mode: 0o700 });
    return dir;
}

function linkBins(dir, names) {
    for (const name of names) {
        const src = findBin(name);
        if (src)
            symlinkSync(src, join(dir, 'bin', name));
    }
}

function writeScript(dir, name, body) {
    const path = join(dir, 'bin', name);
    writeFileSync(path, body, { mode: 0o700 });
    chmodSync(path, 0o700);
    return path;
}

function runQs(dir, extraEnv = {}, timeout = 10000) {
    const env = {
        ...process.env,
        PATH: join(dir, 'bin'),
        HOME: join(dir, 'home'),
        XDG_CONFIG_HOME: join(dir, 'config'),
        XDG_RUNTIME_DIR: join(dir, 'run'),
        XDG_CACHE_HOME: join(dir, 'cache'),
        XDG_DATA_HOME: join(dir, 'data'),
        XDG_STATE_HOME: join(dir, 'state'),
        NIRI_SOCKET: join(dir, 'not-a-socket'),
        DBUS_SESSION_BUS_ADDRESS: `unix:path=${dir}/no-bus`,
        DBUS_SYSTEM_BUS_ADDRESS: `unix:path=${dir}/no-system-bus`,
        QT_QPA_PLATFORM: 'offscreen',
        QT_QPA_PLATFORMTHEME: 'generic',
        QT_QUICK_BACKEND: 'software',
        ...extraEnv
    };
    delete env.DISPLAY;
    delete env.WAYLAND_DISPLAY;
    const res = spawnSync(qs, ['--no-color', '-p', join(dir, 'shell.qml')], { env, encoding: 'utf8', timeout });
    const log = (res.stdout || '') + (res.stderr || '');
    assert.equal(res.status, 0, log + (res.error || ''));
    assert.doesNotMatch(log, /ReferenceError|TypeError|Unable to assign/);
    return log;
}

function copyCommon(dir, extraServices = []) {
    const copy = (src, dest = src) => copyFileSync(new URL(`../${src}`, import.meta.url), join(dir, dest));
    const write = (path, text) => writeFileSync(join(dir, path), text);
    for (const s of extraServices) copy(`services/${s}.qml`);
    copy('utils/scripts/shellParse.js');
    copy('utils/Images.qml');
    write('config/qmldir', 'singleton Appearance Appearance.qml\nsingleton Config Config.qml\n');
    write('config/Appearance.qml', 'pragma Singleton\nimport QtQuick\nQtObject { property var anim: ({ durations: { normal: 100 } }) }');
    write('config/Config.qml', 'pragma Singleton\nimport QtQuick\nQtObject { property var bar: ({ workspaces: { doubleClickToCenter: false } }) }');
    write('components/misc/qmldir', 'module qs.components.misc\nStub 1.0 Stub.qml\n');
    write('components/misc/Stub.qml', 'import QtQuick\nQtObject {}\n');
    return { copy, write };
}

test('Niri service handles malformed events, reconnect backoff, re-sync, and action guards', options, t => {
    const dir = makeTempRoot(t, 'svc-niri-');
    linkBins(dir, ['which', 'sh', 'cat', 'sleep']);
    const actionLog = join(dir, 'niri-calls.log');
    const stateFile = join(dir, 'niri-stream-mode');
    writeFileSync(stateFile, 'fail');
    writeFileSync(actionLog, '');

    writeScript(dir, 'niri', `#!/bin/sh
echo "$*" >> ${JSON.stringify(actionLog)}
if [ "$1" = "msg" ] && [ "$2" = "-j" ] && [ "$3" = "event-stream" ]; then
    mode=$(cat ${JSON.stringify(stateFile)})
    if [ "$mode" = "fail" ]; then
        echo "fail" >&2
        exit 1
    fi
    echo '{"OverviewOpenedOrClosed":{"is_open":true}}'
    sleep 1
    exit 0
fi
if [ "$1" = "msg" ] && [ "$2" = "-j" ] && [ "$3" = "workspaces" ]; then
    echo '[{"id":7,"idx":1,"output":"DP-1","name":"main","is_active":true,"is_focused":true}]'
    exit 0
fi
if [ "$1" = "msg" ] && [ "$2" = "-j" ] && [ "$3" = "outputs" ]; then
    echo '{"DP-1":{"name":"DP-1"}}'
    exit 0
fi
if [ "$1" = "msg" ] && [ "$2" = "-j" ] && [ "$3" = "windows" ]; then
    echo '[{"id":42,"workspace_id":7,"is_focused":true,"app_id":"term","title":"sh"}]'
    exit 0
fi
if [ "$1" = "msg" ] && [ "$2" = "-j" ] && [ "$3" = "focused-window" ]; then
    echo 'null'
    exit 0
fi
exit 0
`);
    const { write } = copyCommon(dir, ['Niri', 'WMStateMachine', 'WindowStore', 'WorkspaceModel', 'ActiveWindowModel']);
    write('services/qmldir', ['Niri', 'WMStateMachine', 'WindowStore', 'WorkspaceModel', 'ActiveWindowModel', 'Hypr', 'WMDetector']
        .map(n => `singleton ${n} ${n}.qml\n`).join(''));
    write('services/Hypr.qml', 'pragma Singleton\nimport QtQuick\nQtObject { property var focusedWindow: null }');
    write('services/WMDetector.qml', 'pragma Singleton\nimport QtQuick\nQtObject { readonly property bool isNiri: true }');
    write('shell.qml', `pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
ShellRoot {
    id: root
    property int phase: 0
    property int firstAttempt: -1
    property int secondAttempt: -1
    property bool clearedOnDisconnect: false
    property bool recoveredAfterValid: false
    property var checks: ({})
    function assertEq(name, actual, expected) {
        if (JSON.stringify(actual) !== JSON.stringify(expected)) {
            console.log("FAIL " + name + " actual=" + JSON.stringify(actual) + " expected=" + JSON.stringify(expected));
            Qt.exit(1);
        }
    }
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            if (root.phase === 0 && Niri.niriAvailable) {
                root.assertEq("empty-line", Niri.handleEventStreamLine("   "), false);
                root.assertEq("bad-json", Niri.handleEventStreamLine("{partial"), false);
                root.assertEq("null-json", Niri.handleEventStreamLine("null"), false);
                root.assertEq("array-json", Niri.handleEventStreamLine("[1,2]"), false);
                Niri.handleNiriEvent(null);
                Niri.handleNiriEvent(42);
                Niri.handleNiriEvent([]);
                Niri.handleOverviewChanged({ is_open: true });
                root.assertEq("overview-true", Niri.inOverview, true);
                Niri.handleOverviewChanged(null);
                root.assertEq("overview-null", Niri.inOverview, false);
                Niri.handleOutputsChanged(null);
                root.assertEq("outputs-null", Niri.outputs, ({}));
                Niri.handleOutputsChanged([1, 2]);
                root.assertEq("outputs-array", Niri.outputs, ({}));
                Niri.handleKeyboardLayoutsChanged({ keyboard_layouts: { names: "not-array", current_idx: 0 } });
                root.assertEq("kb-bad-names", Niri.kbLayouts, "?");
                Niri.handleKeyboardLayoutsChanged({ keyboard_layouts: { names: ["English", "French"], current_idx: 99 } });
                root.assertEq("kb-clamp-idx", Niri.kbLayoutIndex, 0);
                root.assertEq("switch-null", Niri.switchToWorkspace(null), false);
                root.assertEq("switch-dir-empty", Niri.switchToWorkspaceUpDown(" "), false);
                root.assertEq("focus-null", Niri.focusWindow(null), false);
                root.assertEq("move-col-null", Niri.moveColumnToIndex(null, 1), false);
                root.assertEq("move-ws-null", Niri.moveWindowToWorkspace(null), false);
                root.assertEq("move-after-null", Niri.moveColumnToIndexAfterFocus(null, 1), false);
                root.assertEq("move-group-bad", Niri.moveGroupColumnsSequential(1, "bad", 2, 10), false);
                root.assertEq("transition", Niri.doScreenTransition(250), true);
                Niri.handleOutputsChanged({ "DP-1": { name: "DP-1" } });
                Niri.handleOverviewChanged({ is_open: true });
                root.firstAttempt = Niri.eventStreamRestartAttempts;
                root.phase = 1;
            } else if (root.phase === 1 && Niri.eventStreamRestartAttempts > root.firstAttempt) {
                root.secondAttempt = Niri.eventStreamRestartAttempts;
                root.clearedOnDisconnect = !Niri.inOverview && Object.keys(Niri.outputs).length === 0;
                root.assertEq("backoff-monotonic", root.secondAttempt >= root.firstAttempt + 1, true);
                root.assertEq("cleared-on-disconnect", root.clearedOnDisconnect, true);
                console.log("NIRI_OK attempts=" + root.firstAttempt + "," + root.secondAttempt);
                stop();
                Qt.quit();
            }
        }
    }
}
`);
    const log = runQs(dir, {}, 12000);
    assert.match(log, /NIRI_OK attempts=\d+,\d+/);
    const calls = readFileSync(actionLog, 'utf8');
    assert.match(calls, /msg action do-screen-transition -d 250/);
});

test('Niri reconnect resets backoff only after a valid event and resyncs outputs/focus', options, t => {
    const dir = makeTempRoot(t, 'svc-niri-sync-');
    linkBins(dir, ['which', 'sh', 'sleep']);
    const flag = join(dir, 'allow-stream');
    writeFileSync(flag, '0');
    writeScript(dir, 'niri', `#!/bin/sh
if [ "$1" = "msg" ] && [ "$2" = "-j" ] && [ "$3" = "event-stream" ]; then
    if [ "$(cat ${JSON.stringify(flag)})" = "0" ]; then
        echo "1" > ${JSON.stringify(flag)}
        exit 1
    fi
    echo '{"OverviewOpenedOrClosed":{"is_open":true}}'
    sleep 5
    exit 0
fi
if [ "$1" = "msg" ] && [ "$2" = "-j" ] && [ "$3" = "workspaces" ]; then
    echo '[{"id":9,"idx":1,"output":"DP-1","name":"ws","is_active":true,"is_focused":true}]'
    exit 0
fi
if [ "$1" = "msg" ] && [ "$2" = "-j" ] && [ "$3" = "outputs" ]; then
    echo '{"DP-1":{"name":"DP-1"}}'
    exit 0
fi
if [ "$1" = "msg" ] && [ "$2" = "-j" ] && [ "$3" = "windows" ]; then
    echo '[{"id":5,"workspace_id":9,"is_focused":true,"app_id":"a","title":"t"}]'
    exit 0
fi
if [ "$1" = "msg" ] && [ "$2" = "-j" ] && [ "$3" = "focused-window" ]; then
    echo 'null'
    exit 0
fi
exit 0
`);
    const { write } = copyCommon(dir, ['Niri', 'WMStateMachine', 'WindowStore', 'WorkspaceModel', 'ActiveWindowModel']);
    write('services/qmldir', ['Niri', 'WMStateMachine', 'WindowStore', 'WorkspaceModel', 'ActiveWindowModel', 'Hypr', 'WMDetector']
        .map(n => `singleton ${n} ${n}.qml\n`).join(''));
    write('services/Hypr.qml', 'pragma Singleton\nimport QtQuick\nQtObject { property var focusedWindow: null }');
    write('services/WMDetector.qml', 'pragma Singleton\nimport QtQuick\nQtObject { readonly property bool isNiri: true }');
    write('shell.qml', `pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
ShellRoot {
    property bool sawBackoff: false
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            if (Niri.eventStreamRestartAttempts > 0)
                sawBackoff = true;
            if (sawBackoff && Niri.eventStreamRestartAttempts === 0 && Niri.inOverview && Niri.outputs["DP-1"] && WorkspaceModel.focusedWorkspaceId === "9") {
                console.log("NIRI_SYNC_OK focusedWindow=" + ActiveWindowModel.idString);
                stop();
                Qt.quit();
            }
        }
    }
}
`);
    const log = runQs(dir, {}, 12000);
    assert.match(log, /NIRI_SYNC_OK focusedWindow=/);
});

test('Brightness guards parsing, DDC scan races, Infinity/NaN, and stringified writes', options, t => {
    const dir = makeTempRoot(t, 'svc-bright-');
    linkBins(dir, ['sh', 'cat']);
    const ddcMode = join(dir, 'ddc-mode');
    const writeLog = join(dir, 'writes.log');
    writeFileSync(ddcMode, 'ok');
    writeFileSync(writeLog, '');
    writeScript(dir, 'ddcutil', `#!/bin/sh
if [ "$1" = "detect" ]; then
    mode=$(cat ${JSON.stringify(ddcMode)})
    if [ "$mode" = "fail" ]; then
        exit 1
    fi
    if [ "$mode" = "empty" ]; then
        exit 0
    fi
    printf 'Display 1\\n   I2C bus: /dev/i2c-4\\n   DRM connector: card1-DP-1\\n\\nBad block\\n\\nDisplay 2\\n   I2C bus: /dev/i2c-7\\n   DRM connector: card0-HDMI-A-1\\n'
    exit 0
fi
echo "ddcutil $*" >> ${JSON.stringify(writeLog)}
echo "VCP 10 C 60 100"
exit 0
`);
    writeScript(dir, 'asdbctl', `#!/bin/sh
echo "asdbctl $*" >> ${JSON.stringify(writeLog)}
exit 1
`);
    writeScript(dir, 'brightnessctl', `#!/bin/sh
echo "brightnessctl $*" >> ${JSON.stringify(writeLog)}
if [ "$1" = "g" ]; then echo 50; exit 0; fi
if [ "$1" = "m" ]; then echo 100; exit 0; fi
exit 0
`);
    const { write } = copyCommon(dir, ['Brightness']);
    write('services/qmldir', 'singleton Brightness Brightness.qml\nsingleton Hypr Hypr.qml\n');
    write('services/Hypr.qml', 'pragma Singleton\nimport QtQuick\nQtObject { function monitorFor(s) { return null; } }');
    write('shell.qml', `pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
ShellRoot {
    function assertTrue(name, cond) {
        if (!cond) { console.log("FAIL " + name); Qt.exit(1); }
    }
    Component.onCompleted: {
        assertTrue("apple-valid", Math.abs(Brightness.parseBrightnessOutput("50", true) - 50 / 101) < 1e-6);
        assertTrue("apple-clamp", Brightness.parseBrightnessOutput("200", true) === 1);
        assertTrue("apple-neg", isNaN(Brightness.parseBrightnessOutput("-5", true)));
        assertTrue("apple-bad", isNaN(Brightness.parseBrightnessOutput("50abc", true)));
        assertTrue("ddc-valid", Brightness.parseBrightnessOutput("VCP 10 C 50 100", false) === 0.5);
        assertTrue("ddc-ws", Brightness.parseBrightnessOutput("VCP   10\\tC   75   100\\n", false) === 0.75);
        assertTrue("ddc-clamp", Brightness.parseBrightnessOutput("VCP 10 C 150 100", false) === 1);
        assertTrue("ddc-zero-max", isNaN(Brightness.parseBrightnessOutput("VCP 10 C 50 0", false)));
        assertTrue("ddc-err", isNaN(Brightness.parseBrightnessOutput("VCP 10 ERR", false)));
        assertTrue("bl-empty", isNaN(Brightness.parseBrightnessOutput("a b c  ", false)));
        assertTrue("get-null-screen", Brightness.getMonitorForScreen(null) === null);
        assertTrue("get-empty", Brightness.getMonitor("") === null);
        assertTrue("get-bad-id", Brightness.getMonitor("id:abc") === null);
        const parsed = Brightness.parseDdcOutput("Display 1\\n   I2C bus: /dev/i2c-4\\n   DRM connector: card1-DP-1\\n\\nJunk\\n\\nDisplay 2\\n   No bus");
        assertTrue("ddc-parse-len", parsed.length === 1 && parsed[0].busNum === "4" && parsed[0].connector === "DP-1");
        Brightness.scheduleDdcScan();
    }
    Timer {
        id: ddcPhaseTimer
        property int phase: 0; property int waits: 0
        interval: 450
        repeat: true
        running: true
        onTriggered: {
            if (phase === 0) {
                if (Brightness.ddcMonitors.length !== 2 && ++waits < 5) return;
                assertTrue("ddc-scan-loaded", Brightness.ddcMonitors.length === 2); waits = 0;
                const modeWriter = modeProc;
                modeWriter.command = ["sh", "-c", "printf fail > " + JSON.stringify(Quickshell.env("DDC_MODE_FILE"))];
                modeWriter.running = true;
                phase = 1;
            } else if (phase === 1) {
                Brightness.scheduleDdcScan();
                phase = 2;
            } else if (phase === 2) {
                assertTrue("ddc-fail-keeps-existing", Brightness.ddcMonitors.length === 2);
                modeProc.command = ["sh", "-c", "printf empty > " + JSON.stringify(Quickshell.env("DDC_MODE_FILE"))];
                modeProc.running = true;
                phase = 3;
            } else if (phase === 3) {
                Brightness.scheduleDdcScan();
                phase = 4;
            } else if (phase === 4) {
                if (Brightness.ddcMonitors.length !== 0 && ++waits < 5) return;
                assertTrue("ddc-empty-clears", Brightness.ddcMonitors.length === 0);
                console.log("BRIGHTNESS_OK count=2->2->0");
                stop();
                Qt.quit();
            }
        }
    }
    Process {
        id: modeProc
    }
}
`);
    const log = runQs(dir, { DDC_MODE_FILE: ddcMode }, 10000);
    assert.match(log, /BRIGHTNESS_OK count=2->2->0/);
});

test('SysMonitorService stays idle when unsubscribed, guards parsing/math, and polls multi-GPU NVIDIA sequentially', options, t => {
    const dir = makeTempRoot(t, 'svc-sysmon-');
    linkBins(dir, ['sh', 'bash', 'awk', 'grep', 'cut', 'sed', 'cat', 'basename', 'readlink', 'tr', 'mktemp', 'rm', 'nproc', 'ps', 'head', 'tail', 'uname', 'hostname', 'who', 'df', 'wc']);
    const nvLog = join(dir, 'nvidia.log');
    writeFileSync(nvLog, '');
    const sysDrm = join(dir, 'drm');
    mkdirSync(sysDrm, { recursive: true });
    writeScript(dir, 'nvidia-smi', `#!/bin/sh
echo "$*" >> ${JSON.stringify(nvLog)}
if [ "$4" = "0" ]; then
    echo "42.5, 65, RTX 4090, 4096, 24576"
else
    echo "[N/A], Not Supported, Secondary GPU, 128, 8192"
fi
exit 0
`);
    const { write } = copyCommon(dir, ['SysMonitorService', 'IdleService']);
    write('services/qmldir', 'singleton SysMonitorService SysMonitorService.qml\nsingleton IdleService IdleService.qml\n');
    write('services/IdleService.qml', 'pragma Singleton\nimport QtQuick\nQtObject { property bool isIdle: false; signal idleChanged(bool idle); function setIdle(v) { isIdle = v; idleChanged(v); } }');
    write('shell.qml', `pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
ShellRoot {
    id: root
    property bool testedGpu: false
    function assertTrue(name, cond) {
        if (!cond) { console.log("FAIL " + name); Qt.exit(1); }
    }
    Component.onCompleted: {
        // 1. Inactive by default; direct updateGpuStats does not poll.
        assertTrue("inactive-default", !SysMonitorService.metricsActive && !SysMonitorService.gpuActive && !SysMonitorService.processesActive && !SysMonitorService.systemActive);
        SysMonitorService.updateGpuStats();
        assertTrue("gpu-blocked-inactive", SysMonitorService.gpuPollCount === 0);

        // 2. Parsing & math guards.
        assertTrue("bad-json", SysMonitorService.parseUnifiedStats("{bad", "metrics") === false);
        assertTrue("null-json", SysMonitorService.parseUnifiedStats("null", "metrics") === false);
        assertTrue("array-json", SysMonitorService.parseUnifiedStats("[]", "metrics") === false);
        assertTrue("empty-out", SysMonitorService.parseStatsOutput("", "metrics") === false);
        assertTrue("prefix-noise", SysMonitorService.parseStatsOutput('WARN noise\\n{"memory":{"total":1000,"free":900,"buffers":200,"cached":200,"swaptotal":100,"swapfree":250}}', "metrics") === true);
        assertTrue("mem-clamped", SysMonitorService.usedMemoryKB === 0 && SysMonitorService.memoryUsage === 0 && SysMonitorService.usedSwapKB === 0);

        assertTrue("zero-mem", SysMonitorService.parseUnifiedStats('{"memory":{"total":0,"free":0,"buffers":0,"cached":0}}', "metrics") === true);
        assertTrue("zero-mem-no-nan", SysMonitorService.memoryUsage === 0 && !isNaN(SysMonitorService.memoryUsage));

        // Division-by-zero guard when updateInterval is 0 + counter wrap + NaN network/disk fields.
        SysMonitorService.updateInterval = 0;
        assertTrue("net-first", SysMonitorService.parseUnifiedStats('{"network":[{"rx":1000,"tx":500}],"disk":[{"read":100,"write":200}]}', "metrics") === true);
        assertTrue("net-zero-interval", SysMonitorService.parseUnifiedStats('{"network":[{"rx":2000,"tx":null}],"disk":[{"read":50,"write":300}]}', "metrics") === true);
        assertTrue("rates-finite", Number.isFinite(SysMonitorService.networkRxRate) && Number.isFinite(SysMonitorService.networkTxRate) && Number.isFinite(SysMonitorService.diskReadRate) && Number.isFinite(SysMonitorService.diskWriteRate));

        SysMonitorService.updateInterval = 2000;
        assertTrue("procs-safe", SysMonitorService.parseUnifiedStats('{"processes":[{"pid":1,"command":"init","cpu":1,"memoryPercent":1,"memoryKB":10,"fullCommand":"init"},{"pid":2}]}', "processes") === true);
        assertTrue("procs-filtered", SysMonitorService.processes.length === 1);
        assertTrue("cpu-safe", SysMonitorService.parseUnifiedStats('{"cpu":{"count":0,"total":[1,2,3,4,5,6,7,8],"cores":[null,[1,2,3,4,5,6,7,8]]}}', "metrics") === true);
        assertTrue("cpu-count-min1", SysMonitorService.cpuCount === 1);

        // History ignores NaN/Infinity and bounds size.
        SysMonitorService.historySize = 2;
        const h = [];
        SysMonitorService.addToHistory(h, 1);
        SysMonitorService.addToHistory(h, NaN);
        SysMonitorService.addToHistory(h, Infinity);
        SysMonitorService.addToHistory(h, 2);
        SysMonitorService.addToHistory(h, 3);
        assertTrue("history-bounded", JSON.stringify(h) === "[2,3]");

        // Baseline reset when unsubscribed.
        SysMonitorService.addRef(["metrics"]);
        SysMonitorService.lastNetworkStats = { rx: 100, tx: 200 };
        SysMonitorService.removeRef(["metrics"]);
        assertTrue("baseline-cleared", SysMonitorService.lastNetworkStats === null && !SysMonitorService.metricsActive);

        // 3. Multi-GPU sequential NVIDIA polling (no deadlock, [N/A] -> null).
        SysMonitorService.gpuDetectScript = 'echo "card0|NVIDIA|0x10de|0x2684|nvidia|0000:01:00.0"; echo "card1|NVIDIA|0x10de|0x2204|nvidia|0000:02:00.0"';
        SysMonitorService.addRef(["gpu"]);
        root.testedGpu = true;
    }
    Timer {
        interval: 80
        repeat: true
        running: true
        onTriggered: {
            if (root.testedGpu && SysMonitorService.gpuSerial > 0 && !SysMonitorService.gpuUpdating) {
                assertTrue("two-gpus", SysMonitorService.gpus.length === 2);
                assertTrue("gpu0-ok", SysMonitorService.gpus[0].usage === 42.5 && SysMonitorService.gpus[0].temperature === 65);
                assertTrue("gpu1-na-null", SysMonitorService.gpus[1].usage === null && SysMonitorService.gpus[1].temperature === null && SysMonitorService.gpus[1].memoryUsed === 128);
                SysMonitorService.removeRef(["gpu"]);
                // Empty GPU detect returns [] instead of a bogus UNKNOWN entry.
                SysMonitorService.gpuDetectScript = 'true';
                SysMonitorService.addRef(["gpu"]);
                const prevSerial = SysMonitorService.gpuSerial;
                emptyCheckTimer.prevSerial = prevSerial;
                emptyCheckTimer.start();
                stop();
            }
        }
    }
    Timer {
        id: emptyCheckTimer
        property int prevSerial: 0
        interval: 120
        repeat: true
        onTriggered: {
            if (SysMonitorService.gpuSerial > prevSerial && !SysMonitorService.gpuUpdating) {
                assertTrue("empty-gpu-list", SysMonitorService.gpus.length === 0);
                SysMonitorService.removeRef(["gpu"]);
                console.log("SYSMON_OK");
                stop();
                Qt.quit();
            }
        }
    }
}
`);
    const log = runQs(dir, {}, 12000);
    assert.match(log, /SYSMON_OK/);
    const nvCalls = readFileSync(nvLog, 'utf8').trim().split('\n');
    assert.equal(nvCalls.length, 2, `expected 2 sequential nvidia-smi calls, got: ${nvCalls}`);
});

test('SysMonitorService bash scriptBody has valid syntax and handles missing cpu MHz', t => {
    const src = readFileSync(new URL('../services/SysMonitorService.qml', import.meta.url), 'utf8');
    const match = src.match(/readonly property string scriptBody: `([\s\S]*?)`\s*\n\s*function statsCommand/);
    assert.ok(match, 'scriptBody should be found');
    const body = match[1].replace(/\\\$/g, '$').replace(/\\\\/g, '\\');
    const check = spawnSync('bash', ['-n'], { input: body, encoding: 'utf8' });
    assert.equal(check.status, 0, check.stderr);
    assert.match(body, /END\{print \(v==""\?0:v\)\}/);
    assert.match(body, /\[ -n "\$cpu_temp" \] \|\| cpu_temp=0/);
});
