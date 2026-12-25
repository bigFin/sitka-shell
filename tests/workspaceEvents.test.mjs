import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { accessSync, constants, copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { delimiter, join, resolve } from 'node:path';
import test from 'node:test';

const qs = process.env.QUICKSHELL || (process.env.PATH || '').split(delimiter).map(dir => resolve(dir, 'quickshell')).find(path => {
    try { accessSync(path, constants.X_OK); return true; }
    catch { return false; }
});
const options = { skip: !qs && 'Quickshell is required for the workspace event integration test' };

function replay(t, batches, ids) {
    const dir = mkdtempSync(join(existsSync('/tmp/opencode') ? '/tmp/opencode' : tmpdir(), 'wm-'));
    t.after(() => rmSync(dir, { recursive: true, force: true }));
    for (const path of ['home', 'run', 'cache', 'data', 'state', 'services', 'utils/scripts', 'config'])
        mkdirSync(join(dir, path), { recursive: true, mode: 0o700 });
    const services = ['Niri', 'WMStateMachine', 'WindowStore', 'WorkspaceModel', 'ActiveWindowModel'];
    const copy = (src, dest = src) => copyFileSync(new URL(`../${src}`, import.meta.url), join(dir, dest));
    const write = (path, text) => writeFileSync(join(dir, path), text);
    for (const service of services) copy(`services/${service}.qml`);
    copy('utils/scripts/shellParse.js');
    copy('tests/fixtures/WorkspaceEvents.qml', 'shell.qml');
    write('services/qmldir', [...services, 'Hypr', 'WMDetector'].map(name => `singleton ${name} ${name}.qml\n`).join(''));
    write('services/Hypr.qml', 'pragma Singleton\nimport QtQuick\nQtObject { property var focusedWindow: null }');
    write('services/WMDetector.qml', 'pragma Singleton\nimport QtQuick\nQtObject { readonly property bool isNiri: true }');
    write('config/qmldir', 'singleton Appearance Appearance.qml\n');
    write('config/Appearance.qml', 'pragma Singleton\nimport QtQuick\nQtObject { property var anim: ({ durations: { normal: 100 } }) }');
    copy('utils/Images.qml');
    const env = {
        ...process.env,
        PATH: dir, // Do not let Niri.qml start a real compositor client.
        HOME: join(dir, 'home'), XDG_CONFIG_HOME: join(dir, 'config'), XDG_RUNTIME_DIR: join(dir, 'run'),
        XDG_CACHE_HOME: join(dir, 'cache'), XDG_DATA_HOME: join(dir, 'data'), XDG_STATE_HOME: join(dir, 'state'),
        NIRI_SOCKET: join(dir, 'not-a-socket'), DBUS_SESSION_BUS_ADDRESS: `unix:path=${dir}/no-bus`,
        DBUS_SYSTEM_BUS_ADDRESS: `unix:path=${dir}/no-system-bus`, QT_QPA_PLATFORM: 'offscreen',
        QT_QPA_PLATFORMTHEME: 'generic', QT_QUICK_BACKEND: 'software',
        WORKSPACE_BATCHES: JSON.stringify(batches), WORKSPACE_IDS: JSON.stringify(ids)
    };
    delete env.DISPLAY;
    delete env.WAYLAND_DISPLAY;
    const res = spawnSync(qs, ['--no-color', '-p', join(dir, 'shell.qml')], { env, encoding: 'utf8', timeout: 8000 });
    const log = res.stdout + res.stderr;
    assert.equal(res.status, 0, log + (res.error || ''));
    assert.doesNotMatch(log, /ReferenceError|TypeError|Unable to assign/);
    const states = [...log.matchAll(/WORKSPACE_STATE (.+)$/gm)].map(m => JSON.parse(m[1]));
    assert.deepEqual(states.map(s => s.batchSize), batches.map(b => b.length));
    return states;
}

const workspace = (id, idx, output, is_active = false, is_focused = false) =>
    ({ id, idx, output, name: null, is_active, is_focused, active_window_id: null });
const snapshot = (...workspaces) => ({ WorkspacesChanged: { workspaces } });
const activate = (id, focused) => ({ WorkspaceActivated: { id, focused } });

test('recorded Niri workspace stream retains the unnamed workspace after reorder and removal', options, t => {
    // Niri 26.04 nested on a private compositor, with named workspaces one/two/three.
    // Move three to index 1, focus three, unname two, then focus index 3 and one.
    const events = readFileSync(new URL('./fixtures/niri-workspace-reorder.jsonl', import.meta.url), 'utf8')
        .trim().split('\n').map(line => JSON.parse(line));
    const states = replay(t, events.map(event => [event]), [1, 2, 3, 4]);
    assert.deepEqual(states[1].slots, [1, 2, 0, 3]);
    assert.deepEqual(states[4].lookup, [1, null, 3, 4]);
    assert.deepEqual(states.map(s => s.focused), [1, 1, 3, 3, 3, 4, 1]);
    assert.deepEqual(states.map(s => s.monitor), Array(events.length).fill('winit'));
});

test('Niri workspace reorder and removal replace the ID map, including slots reused in the same batch', options, t => {
    const a = workspace(1, 1, 'A', true, true), b = workspace(2, 2, 'A'), c = workspace(3, 1, 'B', true);
    const [first, reordered, removed, unknown, returned] = replay(t, [
        [snapshot(a, b, c), { WindowsChanged: { windows: [{ id: 101, workspace_id: 1, is_focused: true }] } }],
        [snapshot({ ...b, idx: 1 }, { ...a, idx: 2 }, c)],
        // Workspace 3 moves from the now-invalid last slot into workspace 1's old slot.
        [snapshot({ ...b, idx: 1, is_active: true, is_focused: true }, c), activate(3, true)],
        [activate(1, true)],
        [snapshot(c, workspace(4, 2, 'B')), activate(4, true)],
    ], [1, 2, 3, 4]);
    assert.deepEqual(first.lookup, [1, 2, 3, null]);
    assert.equal(first.windowOutput, 'A');
    assert.deepEqual(reordered.lookup, [1, 2, 3, null]);
    assert.deepEqual(reordered.slots, [1, 0, 2, null]);
    assert.equal(reordered.focusedSlot, 1);
    assert.deepEqual(removed.lookup, [null, 2, 3, null]);
    assert.deepEqual(removed.slots, [null, 0, 1, null]);
    assert.equal(removed.focused, 3);
    assert.equal(removed.windowOutput, '');
    assert.equal(unknown.focused, 3);
    assert.equal(unknown.workspaceSerial, removed.workspaceSerial);
    assert.deepEqual(returned.lookup, [null, null, 3, 4]);
    assert.equal(returned.focused, 4);
});

test('Niri activation updates the active workspace per output and moves global focus only when requested', options, t => {
    const a = workspace(11, 1, 'A', true, true), b = workspace(12, 2, 'A');
    const c = workspace(21, 1, 'B', true), d = workspace(22, 2, 'B');
    const [initial, background, switched, paired, noop] = replay(t, [
        [snapshot(a, b, c, d)],
        [activate(22, false)],
        [activate(22, true)],
        [activate(12, true), activate(21, false)],
        [activate(12, false), activate(21, false)],
    ], [11, 12, 21, 22]);
    assert.equal(background.focused, 11);
    assert.equal(background.modelFocused, '11');
    assert.equal(background.monitor, 'A');
    assert.deepEqual(initial.activeIndices.slice(0, 2), [0, 0]);
    assert.deepEqual(background.activeIndices.slice(0, 2), [0, 1]);
    assert.deepEqual(background.flags, [[11, true, true], [12, false, false], [21, false, false], [22, true, false]]);
    assert.equal(switched.modelFocused, '22');
    assert.equal(switched.monitor, 'B');
    assert.deepEqual(switched.currentOutput, [21, 22]);
    assert.deepEqual(switched.flags, [[11, true, false], [12, false, false], [21, false, false], [22, true, true]]);
    assert.equal(paired.focused, 12);
    assert.deepEqual(paired.activeIndices.slice(0, 2), [1, 0]);
    assert.deepEqual(paired.flags, [[11, false, false], [12, true, true], [21, true, false], [22, false, false]]);
    assert.equal(noop.workspaceSerial, paired.workspaceSerial);
});

test('Niri snapshots supersede earlier deltas, clear missing focus, and allow later activation', options, t => {
    const a = workspace(11, 1, 'A', true, true), b = workspace(12, 2, 'A');
    const c = workspace(21, 1, 'B', true);
    const [initial, replaced, missing, unchanged, recovered, empty] = replay(t, [
        [snapshot(a, b, c)],
        [snapshot(a, b, c), activate(12, true), snapshot(a, b, c)],
        [snapshot({ ...a, is_focused: false }, b, c)],
        [snapshot({ ...a, is_focused: false }, b, c)],
        [snapshot(c, a, b), activate(21, true)],
        [snapshot()],
    ], [11, 12, 21]);
    assert.equal(initial.focused, 11);
    assert.equal(replaced.focused, 11);
    assert.equal(missing.focusedSlot, -1);
    assert.equal(missing.focused, null);
    assert.equal(missing.modelFocused, '');
    assert.equal(missing.monitor, '');
    assert.deepEqual(missing.activeIndices, [0, 0, -1]);
    assert.equal(unchanged.workspaceSerial, missing.workspaceSerial);
    assert.equal(recovered.focused, 21);
    assert.equal(recovered.monitor, 'B');
    assert.equal(empty.focusedSlot, -1);
    assert.deepEqual(empty.lookup, [null, null, null]);
    assert.deepEqual(empty.flags, []);
});
