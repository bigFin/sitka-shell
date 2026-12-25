import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { accessSync, constants, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { delimiter, dirname, join, resolve } from 'node:path';
import test from 'node:test';

const bin = name => (process.env.PATH || '').split(delimiter).map(dir => resolve(dir, name)).find(path => {
    try { accessSync(path, constants.X_OK); return true; } catch { return false; }
});
const qs = process.env.QUICKSHELL || bin('quickshell') || bin('qs');
const options = { skip: !qs && 'Quickshell is required to exercise the QML services' };
const source = path => readFileSync(new URL(`../${path}`, import.meta.url), 'utf8');

function fixture(t, services, stubs = {}) {
    const dir = mkdtempSync(join(existsSync('/tmp/opencode') ? '/tmp/opencode' : tmpdir(), 'sitka-hardening-'));
    t.after(() => rmSync(dir, { recursive: true, force: true }));
    for (const sub of ['bin', 'run', 'home', 'config', 'cache', 'data', 'state'])
        mkdirSync(join(dir, sub), { mode: 0o700 });
    const write = (path, text, mode) => {
        mkdirSync(dirname(join(dir, path)), { recursive: true });
        writeFileSync(join(dir, path), text, { mode });
    };
    for (const name of ['sh', 'sleep', 'which']) {
        assert.ok(bin(name), `${name} is required by the fixture`);
        symlinkSync(bin(name), join(dir, 'bin', name));
    }
    for (const name of services)
        write(`services/${name}.qml`, source(`services/${name}.qml`));
    for (const [name, body] of Object.entries(stubs))
        write(`services/${name}.qml`, `pragma Singleton\nimport QtQuick\nQtObject { ${body} }`);
    write('services/qmldir', [...services, ...Object.keys(stubs)].map(name => `singleton ${name} ${name}.qml`).join('\n'));
    write('utils/scripts/shellParse.js', source('utils/scripts/shellParse.js'));
    write('utils/Images.qml', source('utils/Images.qml'));
    write('config/qmldir', 'singleton Appearance Appearance.qml\nsingleton Config Config.qml\n');
    write('config/Appearance.qml', 'pragma Singleton\nimport QtQuick\nQtObject { property var anim: ({durations: {normal: 100}}) }');
    write('config/Config.qml', 'pragma Singleton\nimport QtQuick\nQtObject { property var bar: ({workspaces: {doubleClickToCenter: false}}) }');
    write('components/misc/qmldir', 'Stub 1.0 Stub.qml\n');
    write('components/misc/Stub.qml', 'import QtQuick\nQtObject {}');
    write('events', '');
    return {
        dir, write,
        script: (name, body) => write(`bin/${name}`, `#!${bin('sh')}\n${body}\n`, 0o700),
        events: () => readFileSync(join(dir, 'events'), 'utf8').trim().split('\n').filter(Boolean),
        run(body, imports = '') {
            write('shell.qml', `pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
${imports}
ShellRoot {
    id: root
    function eq(label, actual, expected) {
        if (JSON.stringify(actual) !== JSON.stringify(expected)) {
            console.error(label + ': expected ' + JSON.stringify(expected) + ', got ' + JSON.stringify(actual));
            Qt.exit(1);
        }
    }
    FileView { id: events; path: ${JSON.stringify(join(dir, 'events'))}; blockLoading: true }
    function readEvents() { events.reload(); return events.text(); }
    ${body}
}`);
            const env = {
                ...process.env, PATH: join(dir, 'bin'), HOME: join(dir, 'home'), XDG_RUNTIME_DIR: join(dir, 'run'),
                XDG_CONFIG_HOME: join(dir, 'config'), XDG_CACHE_HOME: join(dir, 'cache'),
                XDG_DATA_HOME: join(dir, 'data'), XDG_STATE_HOME: join(dir, 'state'),
                QT_QPA_PLATFORM: 'offscreen', QT_QPA_PLATFORMTHEME: 'generic', QT_QUICK_BACKEND: 'software',
                NIRI_SOCKET: join(dir, 'no-niri'), DBUS_SESSION_BUS_ADDRESS: `unix:path=${dir}/no-session`,
                DBUS_SYSTEM_BUS_ADDRESS: `unix:path=${dir}/no-system`,
            };
            for (const key of ['DISPLAY', 'WAYLAND_DISPLAY', 'HYPRLAND_INSTANCE_SIGNATURE']) delete env[key];
            const result = spawnSync(qs, ['--no-color', '-p', join(dir, 'shell.qml')], { env, cwd: dir, encoding: 'utf8', timeout: 9000 });
            const log = (result.stdout || '') + (result.stderr || '');
            assert.equal(result.status, 0, log + (result.error || '') + '\nFixture events:\n' + readFileSync(join(dir, 'events'), 'utf8'));
            assert.doesNotMatch(log, /ReferenceError|TypeError|Unable to assign/);
            assert.match(log, /HARDENING_OK/);
        },
    };
}

test('Niri targets workspace positions on the correct output and snaps only to that output’s visible workspace', options, t => {
    const f = fixture(t, ['Niri', 'WMStateMachine', 'WindowStore', 'WorkspaceModel', 'ActiveWindowModel', 'WindowCollectionModel'], {
        Hypr: 'property var focusedWindow: null', WMDetector: 'property bool isNiri: true',
        WMService: 'readonly property bool isNiri: true',
        Colours: 'property var palette: ({m3primary: "white", m3secondaryContainer: "black"})',
    });
    // Run the picker binding and hit-test with a synthetic second screen, but
    // do not request Wayland screencopy from the offscreen Qt platform.
    f.write('modules/areapicker/Picker.qml', source('modules/areapicker/Picker.qml')
        .replace('required property ShellScreen screen', 'required property var screen')
        .replace('ScreencopyView {', 'Item {').replace('captureSource: root.screen', ''));
    f.write('components/qmldir', 'module qs.components\nStyledRect 1.0 StyledRect.qml\nAnim 1.0 Anim.qml\nCAnim 1.0 CAnim.qml\n');
    f.write('components/StyledRect.qml', 'import QtQuick\nRectangle {}');
    f.write('components/Anim.qml', 'import QtQuick\nNumberAnimation {}');
    f.write('components/CAnim.qml', 'import QtQuick\nColorAnimation {}');
    f.write('config/Config.qml', 'pragma Singleton\nimport QtQuick\nQtObject { property var bar: ({workspaces: {doubleClickToCenter: false}}); property var appearance: ({anim:{durations:{large:0,expressiveDefaultSpatial:0},curves:{expressiveDefaultSpatial:Easing.Linear}}}) }');
    const ws = (id, idx, output, is_active, is_focused = false, name = null) => ({ id, idx, output, is_active, is_focused, name });
    const win = (id, workspace_id, tile_pos_in_workspace_view, is_focused = false) => ({
        id, workspace_id, is_focused, layout: { tile_pos_in_workspace_view, pos_in_scrolling_layout: [1, 1], window_size: [300, 200] },
    });
    const workspaces = [ws(507, 1, 'DP-1', true, true), ws(771, 4, 'DP-1', false),
        ws(912, 1, 'DP-2', true), ws(993, 4, 'DP-2', false, false, '4'), ws(888, 5, 'DP-2', false, false, 'work room')];
    const windows = [win(20, 507, [19, 31], true), win(32, 912, [105, 217]), win(33, 993, [30, 40]), win(34, 912, [1900, 30])];
    f.script('niri', `
case "$*" in
    'msg -j workspaces') echo '${JSON.stringify(workspaces)}';;
    'msg -j windows') echo '${JSON.stringify(windows)}';;
    'msg -j focused-window') echo '${JSON.stringify(windows[0])}';;
    'msg -j event-stream') printf '%s\\n' '{"OverviewOpenedOrClosed":{"is_open":false}}'; exec sleep 30;;
    'msg -j outputs') echo '{}';;
    'msg action focus-monitor -- DP-missing') echo "monitor-failed:$5" >> events; exit 1;;
    'msg action focus-monitor -- '*) echo "$5" > focused; echo "monitor:$5" >> events;;
    'msg action focus-workspace -- '*)
        if [ "$5" = 'work room' ]; then echo DP-2 > focused; fi
        read -r output < focused; echo "focus:$output:$5" >> events;;
    'msg action move-window-to-workspace --window-id '*) echo "move:$5:$7" >> events;;
esac`);
    f.run(`
    property bool issued: false
    LazyLoader { id: pickerHost; property bool freeze: false; property bool closing: false }
    Item {
        Picker {
            id: picker
            loader: pickerHost
            screen: ({name: "DP-2", x: 1280, y: -30, width: 1280, height: 800})
        }
    }
    Timer {
        interval: 25; repeat: true; running: true
        onTriggered: {
            if (!Niri.niriAvailable || ActiveWindowModel.idString !== "20" || WorkspaceModel.allWorkspaces.length !== 5 || WindowCollectionModel.windows.length !== 4)
                return;
            if (root.issued) {
                if (root.readEvents().trim().split("\\n").length < 9) return;
                root.eq("pure geometry updates refresh the picker binding", picker.clients.map(c => c.lastIpcObject.at), [[1270, 190]]);
                console.log("HARDENING_OK"); Qt.quit(); return;
            }
            root.issued = true;
            const rects = output => Niri.getWindowsInScreen(1280, 0, 1280, 800, 0, 0, output).map(r => [r.window.id, r.screenX, r.screenY]);
            root.eq("focused output geometry", rects("DP-1"), [[20, 19, 31]]);
            root.eq("other output geometry ignores inactive workspace and offscreen tile", rects("DP-2"), [[32, 105, 217]]);
            root.eq("unknown output", rects("DP-missing"), []);
            root.eq("picker adapts to global coordinates", picker.clients.map(c => c.lastIpcObject.at), [[1385, 187]]);
            picker.checkClientRects(110, 230);
            root.eq("picker snaps back to local coordinates", [picker.sx, picker.sy, picker.ex, picker.ey], [105, 217, 405, 417]);
            Niri.handleNiriEvent({WindowLayoutsChanged: {changes: [[32, {tile_pos_in_workspace_view: [-10, 220]}]]}});
            root.eq("second output's active workspace can receive focus", Niri.switchToWorkspace(WorkspaceModel.getWorkspacesForOutput("DP-2")[0]), true);
            root.eq("numeric name still targets its own output", Niri.switchToWorkspaceByNumber(4, "DP-2"), true);
            root.eq("failed monitor request is queued", Niri.switchToWorkspace({idx: 2, output: "DP-missing"}), true);
            root.eq("public number is the real idx, not its array position", Niri.switchToWorkspaceByNumber(4, "DP-1"), true);
            root.eq("named output workspace", Niri.switchToWorkspaceByNumber(5, "DP-2"), true);
            root.eq("different-output numeric move is rejected", Niri.moveWindowToWorkspace(WorkspaceModel.getWorkspacesForOutput("DP-2")[0]), false);
            root.eq("numeric move uses idx", Niri.moveWindowToWorkspace(WorkspaceModel.getWorkspacesForOutput("DP-1")[1]), true);
            root.eq("legacy ID is resolved in model", Niri.moveWindowToWorkspace("507"), true);
        }
    }`, 'import "modules/areapicker"');
    const events = f.events();
    assert.deepEqual(events.filter(e => !e.startsWith('move:')), [
        'monitor:DP-2', 'monitor:DP-2', 'focus:DP-2:4', 'monitor-failed:DP-missing', 'monitor:DP-1', 'focus:DP-1:4', 'focus:DP-2:work room',
    ]);
    assert.deepEqual(events.filter(e => e.startsWith('move:')).sort(), ['move:20:1', 'move:20:4']);
});

test('Brightness resolves the compositor’s monitor and does not read or write backlight for an unsupported external', options, t => {
    const f = fixture(t, ['Brightness'], {
        WMDetector: 'property bool isNiri: true', WorkspaceModel: 'property string focusedMonitorName: "DP-1"',
        Hypr: `property QtObject raw: QtObject {
            property var focusedMonitor: ({name: "DP-2"})
            function monitorFor(screen) { return { id: ({"DP-1": 4, "DP-2": 9})[screen.name] }; }
        }`,
    });
    // Replace only the screen provider/type so the real monitor delegates run offscreen.
    const screens = [{ name: 'DP-1' }, { name: 'eDP-1' }, { name: 'DP-2' }, { name: 'DP-3', model: 'StudioDisplay' }];
    f.write('services/Brightness.qml', source('services/Brightness.qml')
        .replace('model: Quickshell.screens', `model: ${JSON.stringify(screens)}`)
        .replace('required property ShellScreen modelData', 'required property var modelData')
        .replace('target: "brightness"', 'id: brightnessIpc\n        target: "brightness"')
        .replace('    IpcHandler {', '    readonly property var testIpc: brightnessIpc\n    IpcHandler {'));
    f.script('brightnessctl', `echo "backlight:$*" >> events
case "$*" in *' g') echo 60;; *' m') echo 100;; esac`);
    f.script('asdbctl', `echo "apple:$*" >> events
if [ "$1" = get ]; then echo 51; fi`);
    f.script('ddcutil', `if [ "$1" = detect ]; then
    printf 'Display 1\\n   I2C bus: /dev/i2c-7\\n   DRM connector: card0-DP-2\\n'
else
    echo "ddc:$*" >> events
    echo 'VCP 10 C 40 100'
fi`);
    f.run(`
    property bool issued: false
    property bool checkedUnsupported: false
    Timer {
        interval: 25; repeat: true; running: true
        onTriggered: {
            if (root.issued) {
                const log = root.readEvents();
                if (!log.includes("backlight:-c backlight s 70%") || !log.includes("setvcp 10 71") || !log.includes("apple:set 72")) return;
                console.log("HARDENING_OK"); Qt.quit(); return;
            }
            const external = Brightness.getMonitor("DP-1");
            const internal = Brightness.getMonitor("eDP-1");
            const ddc = Brightness.getMonitor("DP-2");
            const apple = Brightness.getMonitor("DP-3");
            if (!root.checkedUnsupported && external && internal?.brightness === 0.6) {
                root.checkedUnsupported = true;
                external.setBrightness(0.69);
                root.eq("external write does not change brightness", external.brightness, 0);
            }
            if (!external || internal?.brightness !== 0.6 || ddc?.brightness !== 0.4 || apple?.brightness !== 51/101) return;
            root.issued = true;
            root.eq("active Niri output", Brightness.getMonitor("active").modelData.name, "DP-1");
            root.eq("Niri does not advertise monitor IDs", Brightness.getMonitor("id:4"), null);
            WMDetector.isNiri = false;
            root.eq("active Hyprland output", Brightness.getMonitor("active").modelData.name, "DP-2");
            root.eq("Hyprland ID lookup", Brightness.getMonitor("id:9").modelData.name, "DP-2");
            root.eq("invalid ID", Brightness.getMonitor("id:9junk"), null);
            root.eq("external read reports unavailable", Brightness.testIpc.getFor("DP-1"), -1);
            root.eq("external write does not report success", Brightness.testIpc.setFor("DP-1", "68%"), "Brightness control is unavailable for monitor: DP-1");
            internal.setBrightness(0.70); ddc.setBrightness(0.71); apple.setBrightness(0.72);
        }
    }`);
    assert.deepEqual(f.events().filter(e => e.startsWith('backlight:')).sort(), [
        'backlight:-c backlight g', 'backlight:-c backlight m', 'backlight:-c backlight s 70%',
    ]);
});

test('GPU polling resumes after idle interrupts detection and then an NVIDIA query', options, t => {
    const f = fixture(t, ['SysMonitorService'], {
        IdleService: 'property bool isIdle: false; signal idleChanged(bool idle); function setIdle(v) { isIdle = v; idleChanged(v); }',
    });
    f.script('detect-test-gpu', `echo detect-live >> events; exec sleep 30`);
    f.script('nvidia-smi', `
if [ ! -f first-query ]; then
    : > first-query
    echo query-live >> events
    exec sleep 30
fi
echo query-complete >> events
echo '42, 65, fixture GPU, 4096, 8192'`);
    f.run(`
    property var service: SysMonitorService
    property int phase: 0
    property int pausedAt: 0
    Component.onCompleted: {
        service.updateInterval = 125;
        service.gpuDetectScript = 'exec detect-test-gpu';
        service.addRef('gpu');
    }
    Timer {
        interval: 25; repeat: true; running: true
        onTriggered: {
            const log = root.readEvents();
            if ((root.phase === 0 && log.includes('detect-live')) || (root.phase === 1 && log.includes('query-live'))) {
                root.eq('in flight before idle, phase ' + root.phase, root.service.gpuUpdating, true);
                IdleService.setIdle(true);
                root.eq('released updating flag on idle, phase ' + root.phase, root.service.gpuUpdating, false);
                root.eq('cancelled poll did not publish', root.service.gpuSerial, 0);
                root.pausedAt = root.service.gpuPollCount;
                root.phase++;
                wake.restart();
            } else if (root.phase === 2 && root.service.gpuSerial >= 2) {
                root.eq('fresh query data after wake', root.service.gpus[0]?.usage, 42);
                root.service.removeRef('gpu');
                console.log('HARDENING_OK'); Qt.quit();
            }
        }
    }
    Timer {
        id: wake; interval: 200
        onTriggered: {
            root.eq('no polls while idle', root.service.gpuPollCount, root.pausedAt);
            root.service.gpuDetectScript = 'echo "card0|NVIDIA|0x10de|0x2684|nvidia|0000:01:00.0"';
            IdleService.setIdle(false);
        }
    }`);
    assert.deepEqual(f.events(), ['detect-live', 'query-live', 'query-complete', 'query-complete']);
});
