import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import vm from 'node:vm';

const source = path => readFileSync(new URL(`../${path}`, import.meta.url), 'utf8');

function qmlFunction(context, file, name, indent = 4) {
    const pad = ' '.repeat(indent);
    const match = source(file).match(new RegExp(`^${pad}function ${name}\\(([^)]*)\\): \\w+ \\{([\\s\\S]*?)^${pad}\\}`, 'm'));
    assert.ok(match, `${file}: missing ${name}`);
    vm.runInContext(`function ${name}(${match[1].replace(/: \w+/g, '')}) {${match[2]}}`, context);
    return context[name];
}

test('drawer IPC waits for an unambiguous output and recovers after focus or registration changes', () => {
    const drawerCalls = [];
    const panel = output => ({ dashboard: false, keyboardOwner: '',
        setDrawer(...args) { drawerCalls.push([output, ...args]); } });
    const screens = new Map();
    const wm = { focusedMonitorName: '' };
    const logic = vm.createContext({});
    vm.runInContext(source('utils/scripts/drawerState.js').replace(/^\.pragma library\s*/, ''), logic);
    const route = vm.createContext({ screens, WMService: wm, DrawerState: logic });
    const getForActive = qmlFunction(route, 'services/Visibilities.qml', 'getForActive');
    const unload = qmlFunction(route, 'services/Visibilities.qml', 'unload');
    const warnings = [];
    const ipc = vm.createContext({ Visibilities: { getForActive }, console: { warn: msg => warnings.push(msg) } });
    const list = qmlFunction(ipc, 'modules/Shortcuts.qml', 'list', 8);
    const toggle = qmlFunction(ipc, 'modules/Shortcuts.qml', 'toggle', 8);

    assert.equal(list(), '');
    toggle('dashboard');
    const left = panel('DP-1');
    const right = panel('DP-2');
    screens.set('DP-1', left).set('DP-2', right);
    for (const output of ['', 'unplugged-output']) {
        wm.focusedMonitorName = output;
        assert.equal(list(), '');
        toggle('dashboard');
    }
    assert.deepEqual(drawerCalls, []);
    assert.deepEqual(warnings, []);

    wm.focusedMonitorName = 'DP-2';
    assert.equal(list(), 'dashboard\nquota');
    toggle('dashboard');
    unload('DP-2', right);
    toggle('dashboard'); // A stale focus name may fall back to the sole registered output.
    screens.set('DP-2', panel('DP-2 replacement'));
    unload('DP-2', right); // Late destruction must not remove the replacement.
    toggle('dashboard');
    assert.deepEqual(drawerCalls, [
        ['DP-2', 'dashboard', true, 'explicit'],
        ['DP-1', 'dashboard', true, 'explicit'],
        ['DP-2 replacement', 'dashboard', true, 'explicit'],
    ]);
    toggle('unsupported');
    assert.match(warnings[0], /Drawer "unsupported" does not exist/);
});

test('stateStats get reports the current output names and raw bar registration count', () => {
    const screens = new Map();
    const bars = new Map();
    const model = vm.createContext({
        Visibilities: { screens, bars }, WindowStore: {}, ActiveWindowModel: { current: {} }, WorkspaceModel: {},
        WindowCollectionModel: { windows: [], runningApps: [] }, WorkspaceIndicatorModel: {},
        SystemUsage: {}, SysMonitorService: { processes: [], gpus: [] }, DrawerStats: {},
        WMStateMachine: { eventQueue: [], oldestEventAgeMs: () => 0, queuedByTypeNow: () => ({}) },
    });
    const root = {};
    for (const name of ['stateName', 'snapshotObject', 'toJson'])
        root[name] = qmlFunction(model, 'services/StateStats.qml', name);
    const ipc = vm.createContext({ root });
    const get = qmlFunction(ipc, 'services/StateStats.qml', 'get', 8);
    const observed = () => {
        const { screens, bars } = JSON.parse(get());
        return { screens, bars };
    };
    assert.deepEqual(observed(), { screens: [], bars: 0 });
    const outputs = ['DP-1', 'DP-2'].map(name => ({ name }));
    for (const output of outputs) {
        const bar = {};
        screens.set(output.name, {});
        bars.set(output, bar).set(output.name, bar);
    }
    assert.deepEqual(observed(), { screens: ['DP-1', 'DP-2'], bars: 4 });
    screens.delete('DP-1');
    bars.delete(outputs[0]);
    bars.delete('DP-1');
    assert.deepEqual(observed(), { screens: ['DP-2'], bars: 2 });
});

test('offscreen Niri model startup skips Hyprland and resolves a valid logo without a scene warning', {
    skip: !process.env.SITKA_LIB_DIR && 'run in nix develop for Quickshell',
}, t => {
    const dir = mkdtempSync(join(tmpdir(), 'sitka-startup-'));
    t.after(() => rmSync(dir, { recursive: true, force: true }));
    for (const sub of ['services', 'utils/scripts', 'pixmaps', 'run'])
        mkdirSync(join(dir, sub), { recursive: true, mode: 0o700 });
    const write = (path, text) => writeFileSync(join(dir, path), text);
    for (const path of ['services/ActiveWindowModel.qml', 'services/Hypr.qml', 'services/WMDetector.qml',
        'services/WindowStore.qml', 'utils/scripts/shellParse.js'])
        write(path, source(path));
    write('utils/SysInfo.qml', source('utils/SysInfo.qml').replace('import Quickshell.Io', ''));
    write('utils/FileView.qml', `import QtQuick
QtObject {
    property string path
    signal loaded()
    function text() { return path.endsWith('uptime') ? '0 0' : 'ID=arch\\nLOGO=fixture-logo'; }
    function reload() { loaded(); }
    Component.onCompleted: loaded()
}`);
    write('pixmaps/fixture-logo.svg', '<svg xmlns="http://www.w3.org/2000/svg" width="18" height="18"><rect width="18" height="18"/></svg>');
    write('shell.qml', `import QtQuick
import Quickshell
import qs.services
import qs.utils
ShellRoot {
    readonly property string title: ActiveWindowModel.title
    readonly property string logo: SysInfo.distroLogo
    Timer {
        interval: 160; running: true; repeat: true
        onTriggered: {
            if (!WMDetector.isNiri) return;
            console.log('STARTED:', title, logo);
            Qt.quit();
        }
    }
}`);

    const env = {
        PATH: process.env.PATH, HOME: dir, XDG_DATA_HOME: dir, XDG_DATA_DIRS: dir,
        XDG_CONFIG_HOME: dir, XDG_STATE_HOME: dir, XDG_RUNTIME_DIR: join(dir, 'run'), XDG_CACHE_HOME: dir,
        QS_ICON_THEME: 'sitka-test', QT_QPA_PLATFORM: 'offscreen', QT_QPA_PLATFORMTHEME: 'generic',
        NIRI_SOCKET: join(dir, 'no-niri'), DBUS_SESSION_BUS_ADDRESS: `unix:path=${dir}/no-bus`,
        DBUS_SYSTEM_BUS_ADDRESS: `unix:path=${dir}/no-bus`,
    };
    const result = spawnSync('qs', ['--no-color', '-p', dir], { timeout: 6000, encoding: 'utf8', env });
    const log = result.stdout + result.stderr;
    assert.ifError(result.error);
    assert.equal(result.status, 0, log);
    assert.match(log, /STARTED: Desktop .*\/pixmaps\/fixture-logo\.svg/);
    assert.doesNotMatch(log, /HYPRLAND_INSTANCE_SIGNATURE is unset|Created graphical object was not placed in the graphics scene/);
});
