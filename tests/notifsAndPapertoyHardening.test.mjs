import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';

const executable = name => (process.env.PATH || '').split(':').filter(Boolean)
    .map(dir => join(dir, name)).find(existsSync);
const qs = process.env.QUICKSHELL || executable('quickshell');
const session = executable('dbus-run-session');
const python = executable('python3');
const qmlImportPath = process.env.QML_IMPORT_PATH;
const skip = !qs || !session || !python || !qmlImportPath
    ? 'requires Quickshell, dbus-run-session, Python and the built Sitka QML plugin' : false;
const notifsSkip = skip || (spawnSync(python, ['-c', 'import dbus_next']).status !== 0
    && 'requires Python dbus-next');

async function runFixture(files, services, driver) {
    const dir = mkdtempSync(join(tmpdir(), 'sitka-hardening-'));
    try {
        for (const sub of ['services', 'config', 'utils', 'run', 'home', 'bin', 'activation'])
            mkdirSync(join(dir, sub), { mode: 0o700 });
        for (const service of services)
            copyFileSync(new URL(`../services/${service}.qml`, import.meta.url), join(dir, `services/${service}.qml`));
        for (const [path, content] of Object.entries(files))
            writeFileSync(join(dir, path), content, { mode: path.startsWith('bin/') ? 0o700 : 0o600 });
        // An empty activation directory prevents handing off to a real notification daemon.
        writeFileSync(join(dir, 'dbus.conf'), `<busconfig>
  <type>session</type><auth>EXTERNAL</auth><listen>unix:abstract=sitka-${randomUUID()}</listen>
  <servicedir>${join(dir, 'activation')}</servicedir>
  <policy context="default"><allow send_destination="*"/><allow receive_sender="*"/><allow own="*"/></policy>
</busconfig>`);
        writeFileSync(join(dir, 'driver.py'), `import json, os, signal, subprocess, sys, time
from pathlib import Path

qs, fixture = sys.argv[1:]
def ipc(target, *args):
    return subprocess.check_output([qs, '-p', fixture, 'ipc', 'call', target, *args], text=True, timeout=2).strip()

def until(read, expected):
    deadline = time.monotonic() + 4
    while True:
        try: actual = read()
        except (FileNotFoundError, subprocess.CalledProcessError) as error: actual = str(error)
        if actual == expected: return
        assert time.monotonic() < deadline, (actual, expected)
        time.sleep(.02)

${driver}

def interrupted(*_): raise KeyboardInterrupt
signal.signal(signal.SIGTERM, interrupted)
shell = subprocess.Popen([qs, '--no-color', '-p', fixture])
try:
    until(lambda: Path(fixture, 'run/ready').exists(), True)
    exercise()
    ipc('fixture', 'quit')
    assert shell.wait(timeout=3) == 0
finally:
    if shell.poll() is None:
        shell.terminate()
        try: shell.wait(timeout=2)
        except subprocess.TimeoutExpired: shell.kill(); shell.wait()
`);
        const { status, signal, log } = await new Promise((resolve, reject) => {
            const child = spawn(session, [`--config-file=${join(dir, 'dbus.conf')}`, '--',
                python, join(dir, 'driver.py'), qs, dir], {
                cwd: dir, detached: true, stdio: ['ignore', 'pipe', 'pipe'], env: {
                    PATH: `${join(dir, 'bin')}:${process.env.PATH}`, LANG: 'C.UTF-8',
                    HOME: join(dir, 'home'), XDG_RUNTIME_DIR: join(dir, 'run'),
                    DBUS_SYSTEM_BUS_ADDRESS: `unix:path=${join(dir, 'disabled-system-bus')}`,
                    QT_QPA_PLATFORM: 'offscreen', QT_QUICK_BACKEND: 'software', QT_QPA_PLATFORMTHEME: 'generic',
                    QML_IMPORT_PATH: qmlImportPath, QML2_IMPORT_PATH: qmlImportPath,
                },
            });
            let log = '';
            for (const stream of [child.stdout, child.stderr])
                stream.setEncoding('utf8').on('data', chunk => { log += chunk; });
            const watchdog = setTimeout(() => {
                if (!child.pid) return;
                try { process.kill(-child.pid, 'SIGKILL'); }
                catch (error) { if (error.code !== 'ESRCH') reject(error); }
            }, 20000);
            child.once('error', error => { clearTimeout(watchdog); reject(error); });
            child.once('close', (status, signal) => { clearTimeout(watchdog); resolve({ status, signal, log }); });
        });
        assert.equal(status, 0, `${signal ?? ''}\n${log}`);
        assert.doesNotMatch(log, /TypeError|ReferenceError|Cannot close destroyed notification/);
    } finally {
        rmSync(dir, { recursive: true, force: true });
    }
}

const fixtureShell = (setup, methods) => `import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
ShellRoot {
    id: root
    ${setup}
    Process { id: ready; command: ["touch", "run/ready"] }
    IpcHandler {
        target: "fixture"
        function quit(): void { Qt.callLater(Qt.quit); }
        ${methods}
    }
}`;
const singleton = contents => `pragma Singleton\nimport QtQuick\nQtObject { ${contents} }`;
const qmldir = (...names) => names.map(name => `singleton ${name} ${name}.qml\n`).join('');
const configDir = { 'config/qmldir': qmldir('Config') };

test('built-in notification history evicts oldest, dismisses all, and accepts new arrivals', { skip: notifsSkip }, async () => {
    await runFixture({
        ...configDir,
        'config/Config.qml': singleton('property QtObject notifs: QtObject { property bool expire: false; property int defaultExpireTimeout: 10000 }'),
        'services/qmldir': qmldir('Notifs', 'Time'),
        'shell.qml': fixtureShell(`
    property var saved: []
    property bool holdOldest: true
    Component { id: watcher; QtObject { required property QtObject watched } }
    RetainableLock {
        object: root.saved[0]?.watched?.notification ?? null
        locked: root.holdOldest
    }
    Component.onCompleted: { Notifs.setDnd(false); ready.running = true; }`, `
        function history(): string { return JSON.stringify(Array.from(Notifs.list, n => n.summary)); }
        function popups(): int { return Notifs.popups.length; }
        function remember(): void {
            root.saved = root.saved.concat(Array.from(Notifs.list, n => watcher.createObject(root, {watched: n})));
        }
        function retained(): int { return root.saved.filter(w => w.watched !== null).length; }
        function releaseOldest(): void { root.holdOldest = false; }`),
    }, ['Notifs', 'Time'], `import asyncio
from dbus_next import Variant
from dbus_next.aio import MessageBus

async def exercise_bus():
    bus = await MessageBus().connect()
    name, path = 'org.freedesktop.Notifications', '/org/freedesktop/Notifications'
    iface = bus.get_proxy_object(name, path, await bus.introspect(name, path)).get_interface(name)
    closed = []
    def on_closed(id, reason): closed.append((id, reason))
    iface.on_notification_closed(on_closed)
    async def notify(n):
        return await iface.call_notify('fixture', 0, '', str(n), '', [], {'resident': Variant('b', True)}, 0)
    def history(): return json.loads(ipc('fixture', 'history'))
    async def expect_closed(expected):
        async def wait():
            while len(closed) < len(expected): await asyncio.sleep(.01)
        await asyncio.wait_for(wait(), 2)
        assert sorted(closed) == sorted(expected), closed

    ids = [await notify(n) for n in range(100)]
    assert history() == list(map(str, range(100)))
    ipc('fixture', 'remember')
    ids.extend([await notify(n) for n in range(100, 104)])
    assert history() == list(map(str, range(4, 104)))
    await expect_closed([(id, 2) for id in ids[:4]])
    # A UI delegate can keep the underlying object alive through its exit animation.
    until(lambda: ipc('fixture', 'retained'), '97')
    ipc('fixture', 'releaseOldest')
    until(lambda: ipc('fixture', 'retained'), '96')

    # Client-driven close must remove only the named entry, including at the cap.
    await iface.call_close_notification(ids[50])
    assert history() == [str(n) for n in range(4, 104) if n != 50]
    ipc('fixture', 'remember')
    ipc('notifs', 'clear')
    await expect_closed([(id, 3 if n == 50 else 2) for n, id in enumerate(ids)])
    assert history() == [] and ipc('fixture', 'popups') == '0'
    until(lambda: ipc('fixture', 'retained'), '0')

    ipc('notifs', 'clear')
    await notify(104)
    assert history() == ['104'] and ipc('fixture', 'popups') == '1'
    bus.disconnect()

def exercise(): asyncio.run(exercise_bus())`);
});

test('PaperToy launches with its explicit feed only while Living Glass needs it', { skip }, async () => {
    await runFixture({
        ...configDir,
        'config/Config.qml': singleton(`property QtObject services: QtObject {
    property QtObject papertoy: QtObject {
        property string shaderPath: "fixture.frag"
        property list<string> args: ["--flag-before", "--feed-dir", "/custom feed", "--flag-after"]
    }
}`),
        'services/qmldir': qmldir('Papertoy', 'Effects', 'GameMode', 'ScreensaverService'),
        'services/Effects.qml': singleton('property bool livingGlassEnabled: false'),
        'services/GameMode.qml': singleton('property bool enabled: false'),
        'services/ScreensaverService.qml': singleton('property bool rendererPaused: false; property bool saverRequested: false; property bool lockShowing: false'),
        'utils/qmldir': qmldir('Paths'),
        'utils/Paths.qml': 'pragma Singleton\nimport QtQuick\nimport Quickshell\nQtObject { property string state: Quickshell.env("HOME") }',
        'shell.qml': fixtureShell('Component.onCompleted: { Papertoy.ensureLoaded(); ready.running = true; }', `
        function glass(enabled: bool): void { Effects.livingGlassEnabled = enabled; }
        function useInlineFeed(): void {
            Config.services.papertoy.args = ["--flag-before", "--feed-dir=/another feed", "--flag-after"];
        }
        function feedDir(): string { return Papertoy.runtimeFeedDir; }`),
        // Record actual subprocess invocations, including any unexpected help probe.
        'bin/papertoy': `#!${python}
import json, signal, sys
with open('run/launches', 'a') as out: print(json.dumps(sys.argv[1:]), file=out)
if sys.argv[1:] == ['--help']:
    print('--feed-dir <dir>')
else:
    signal.pause()
`,
    }, ['Papertoy'], `def exercise():
    def launches(): return [json.loads(line) for line in Path('run/launches').read_text().splitlines()]
    assert ipc('fixture', 'feedDir') == '/custom feed'
    assert ipc('papertoy', 'setMode', 'on') == 'true'
    no_feed = ['fixture.frag', '--flag-before', '--flag-after']
    with_feed = ['fixture.frag', '--flag-before', '--feed-dir', '/custom feed', '--flag-after']
    until(launches, [no_feed])
    ipc('fixture', 'glass', 'true')
    until(launches, [no_feed, with_feed])
    ipc('fixture', 'glass', 'false')
    until(launches, [no_feed, with_feed, no_feed])
    ipc('fixture', 'useInlineFeed')
    assert ipc('fixture', 'feedDir') == '/another feed'
    ipc('fixture', 'glass', 'true')
    with_inline_feed = ['fixture.frag', '--flag-before', '--feed-dir=/another feed', '--flag-after']
    until(launches, [no_feed, with_feed, no_feed, with_inline_feed])
    ipc('fixture', 'glass', 'false')
    until(launches, [no_feed, with_feed, no_feed, with_inline_feed, no_feed])
    assert ipc('papertoy', 'isRunning') == 'true'
    assert ipc('papertoy', 'setMode', 'off') == 'true'
    until(lambda: ipc('papertoy', 'isRunning'), 'false')`);
});
