import test from 'node:test';
import assert from 'node:assert/strict';
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { delimiter, dirname, join } from 'node:path';
import { tmpdir } from 'node:os';
import { spawnSync } from 'node:child_process';
import vm from 'node:vm';

const source = name => readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
const lockDir = 'modules/lock';

test('the shipped lock keyboard layout covers exactly the 95 printable ASCII characters', () => {
    const [main, symbols] = vm.runInNewContext(source(`${lockDir}/lockKeyboardLayout.js`).replace(/^\.pragma library/, '') + '\n[mainRows, symbolRows]');
    const keys = [
        ...main.flat().filter(key => key.text !== undefined).flatMap(key => [key.text, key.shifted]),
        ...symbols.flat().filter(key => key.text !== undefined).map(key => key.text),
    ];
    const expected = Array.from({length: 95}, (_, i) => String.fromCharCode(32 + i));
    assert.deepEqual([...new Set(keys)].sort(), expected);
});

const runner = process.env.QMLTESTRUNNER
    || (process.env.PATH || '').split(delimiter).map(path => join(path, 'qmltestrunner')).find(existsSync);

test('QtQuick lock keyboard, PAM helpers, and lock surface integration', {
    skip: !runner && 'run in nix develop for qmltestrunner',
}, () => {
    const fixture = mkdtempSync(join(tmpdir(), 'sitka-lock-keyboard-'));
    const write = (name, text) => {
        const path = join(fixture, name);
        mkdirSync(dirname(path), {recursive: true});
        writeFileSync(path, text);
    };
    const qmlModule = (path, types) => {
        const entries = Object.entries(types);
        write(`${path}/qmldir`, `module ${path.replaceAll('/', '.')}\n` + entries.map(([name, qml]) =>
            `${qml.startsWith('pragma Singleton') ? 'singleton ' : ''}${name} 1.0 ${name}.qml\n`).join(''));
        for (const [name, qml] of entries)
            write(`${path}/${name}.qml`, qml);
    };
    const qml = body => `import QtQuick\n${body}`;
    const singleton = body => `pragma Singleton\n${qml(`QtObject { ${body} }`)}`;

    try {
        // Keep the real lock components and handlers; only the compositor, PAM
        // transport, side panels and unrelated visual/service types are doubled.
        for (const name of ['Center.qml', 'Content.qml', 'InputField.qml', 'LockSurface.qml', 'OnScreenKeyboard.qml', 'Pam.qml', 'lockKeyboardLayout.js'])
            write(`${lockDir}/${name}`, source(`${lockDir}/${name}`));
        for (const name of ['WeatherInfo', 'Fetch', 'Media', 'Resources', 'NotifDock'])
            write(`${lockDir}/${name}.qml`, qml('Item { property var lock; property real rootHeight; implicitHeight: 25 }'));
        write('config/qmldir', 'singleton Config 1.0 Config.qml\n');
        write('config/Config.qml', singleton('property AppearanceConfig appearance: AppearanceConfig {}; property LockConfig lock: LockConfig {}; property QtObject services: QtObject { property bool useTwelveHourClock: false }'));
        for (const name of ['AppearanceConfig', 'LockConfig'])
            write(`config/${name}.qml`, source(`config/${name}.qml`));

        qmlModule('qs/components', {
            StyledRect: qml('Rectangle { property bool enableFillets; property int filletSize; property bool dithered }'),
            StyledClippingRect: qml('Rectangle { clip: true; property bool dithered }'),
            StyledText: source('components/StyledText.qml').replace('import "../config"', 'import "../../config"'),
            MaterialIcon: source('components/MaterialIcon.qml').replace('import "../config"', 'import "../../config"'),
            StateLayer: source('components/StateLayer.qml').replace('import "../config"', 'import "../../config"'),
            Anim: qml('NumberAnimation { duration: 0 }'),
            CAnim: qml('ColorAnimation { duration: 0 }'),
        });
        qmlModule('qs/components/controls', { StyledBusyIndicator: qml('Item { property bool running }') });
        qmlModule('qs/components/images', { CachingImage: qml('Item { property string path }') });
        qmlModule('qs/services', {
            Colours: singleton(`property bool jade; property bool light; property var transparency: ({enabled: false});
                property var palette: ({m3surface: '#181818', m3surfaceContainer: '#222222', m3surfaceContainerHigh: '#363636',
                    m3onSurface: '#ffffff', m3onSurfaceVariant: '#eeeeee', m3outline: '#aaaaaa', m3shadow: '#000000',
                    m3primary: '#b8d9ff', m3onPrimary: '#142e40', m3secondary: '#a9d7ba', m3tertiary: '#d3c5e5', m3error: '#ffbcbc'});
                readonly property var tPalette: palette`),
            WMService: singleton('property string kbLayout; property string defaultKbLayout; property string kbLayoutFull; property bool capsLock; property bool numLock'),
            Time: singleton('function format(schema) { return schema === "hh:mm" ? "12:00" : "Tuesday, 29 December 2026"; }'),
        });
        qmlModule('qs/utils', { Paths: singleton('property string home: "/tmp"') });
        qmlModule('Quickshell', {
            Quickshell: singleton('property string shellDir'),
            Scope: qml('Item {}'),
            ScriptModel: qml('ListModel { property var values; onValuesChanged: { clear(); for (const value of values) append({character: value}); } }'),
        });
        qmlModule('Quickshell/Io', {
            JsonObject: qml('QtObject {}'),
            Process: qml('QtObject { property var command; property bool running; signal exited(int code) }'),
        });
        qmlModule('Quickshell/Wayland', {
            WlSessionLock: qml('QtObject { property bool secure: true; property bool locked: true; signal unlock() }'),
            WlSessionLockSurface: qml('Item { property color color; property QtObject screen: QtObject { property int width: 1920; property int height: 1080 } }'),
            ScreencopyView: qml('Item { property var captureSource }'),
        });
        qmlModule('Quickshell/Services/Pam', {
            PamContext: qml(`QtObject {
                property bool active; property bool responseRequired; property string message
                property string config; property string configDirectory; property int starts
                signal completed(int result)
                function start() { starts++; }
                function abort() { active = false; }
                function respond(value) {}
            }`),
            PamResult: qml('QtObject { enum Result { Success, Error, MaxTries, Failed } }'),
        });
        const testPath = join(fixture, 'tst_lockOnScreenKeyboard.qml');
        copyFileSync(new URL('./qt/tst_lockOnScreenKeyboard.qml', import.meta.url), testPath);
        const args = ['-import', fixture, '-input', testPath];
        for (const path of (process.env.QML_IMPORT_PATH || '').split(delimiter).filter(Boolean))
            args.push('-import', path);
        const env = {...process.env, QT_QPA_PLATFORM: 'offscreen', QT_QPA_PLATFORMTHEME: 'generic', QT_STYLE_OVERRIDE: 'Fusion', QT_QUICK_BACKEND: 'software'};
        delete env.DISPLAY;
        delete env.WAYLAND_DISPLAY;
        const result = spawnSync(runner, args, {env, encoding: 'utf8', timeout: 20000});
        const log = `${result.stdout || ''}${result.stderr || ''}`;
        console.log(log);
        assert.ifError(result.error);
        assert.equal(result.status, 0, log);
        assert.doesNotMatch(log, /QWARN|Unable to assign|ReferenceError|TypeError/);
    } finally {
        rmSync(fixture, {recursive: true, force: true});
    }
});
