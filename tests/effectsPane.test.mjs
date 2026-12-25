import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { delimiter, dirname, isAbsolute, join } from 'node:path';
import { tmpdir } from 'node:os';
import { pathToFileURL } from 'node:url';

const qt = process.env.QMLTESTRUNNER
    || (process.env.PATH || '').split(delimiter).map(p => join(p, 'qmltestrunner')).find(existsSync);
const vfdSuite = process.env.SITKA_VFD_QT_SUITE === '1';

test(vfdSuite ? 'VFD instruments and Effects pane in Qt'
    : 'Appearance -> Effects pane: backdrop recovery, keyboard draft controls and compact layout', {
    skip: !qt && 'set QMLTESTRUNNER or run in nix develop',
}, t => {
    const dir = mkdtempSync(join(tmpdir(), 'sitka-effects-pane-'));
    const shader = vfdSuite ? process.env.VFD_TEST_SHADER : process.env.EFFECTS_PANE_TEST_SHADER;
    if (shader) assert.ok(isAbsolute(shader) && existsSync(shader), 'use an absolute path to a compiled shader');
    t.after(() => rmSync(dir, { recursive: true, force: true }));
    const read = name => readFileSync(new URL('../' + name, import.meta.url), 'utf8');
    const write = (name, text) => {
        const file = join(dir, name);
        mkdirSync(dirname(file), { recursive: true });
        writeFileSync(file, text);
    };

    write('utils/scripts/effectsDraft.mjs', read('utils/scripts/effectsDraft.mjs'));
    write('utils/scripts/keyboardActivation.js', read('utils/scripts/keyboardActivation.js'));
    write('utils/scripts/wallpaperUrl.mjs', read('utils/scripts/wallpaperUrl.mjs'));
    write('modules/utilities/glassInk.mjs', read('modules/utilities/glassInk.mjs'));
    write('components/effects/LivingGlassShelf.qml', read('components/effects/LivingGlassShelf.qml'));
    const stage = (file, localImports = '') => write(file, read(file)
        .replace(/^import (?:qs\.\S+|Quickshell(?:\.Io)?|"(?:\.\.\/)+config")\n/gm, '')
        .replace('import QtQuick\n', `import QtQuick\nimport Fixture\n${localImports}`));
    stage('components/effects/VfdWell.qml');
    if (vfdSuite && shader) {
        const staged = join(dir, 'components/effects/VfdWell.qml');
        writeFileSync(staged, readFileSync(staged, 'utf8')
            .replace('qrc:/sitka/shaders/vfd-display.frag.qsb', pathToFileURL(shader).href));
    }
    const effectImport = 'import "../../components/effects"\n';
    for (const name of ['EffectsPane', 'EffectsPaneButton', 'LivingGlassPreview', 'VfdEffectsSection'])
        stage(`modules/controlcenter/${name}.qml`, effectImport);
    if (vfdSuite) {
        stage('modules/osd/Instrument.qml', effectImport);
        stage('modules/bar/LoadReadings.qml', effectImport);
        stage('modules/dashboard/Performance.qml', effectImport);
        stage('modules/dashboard/dash/Resources.qml', 'import "../../../components/effects"\n');
        write('utils/scripts/dashboardData.js', read('utils/scripts/dashboardData.js'));
    }

    const types = {
        StyledRect: 'Rectangle { property bool enableFillets; property bool dithered }',
        StyledText: 'Text { font.family: Config.appearance.font.family.sans; font.pointSize: Config.appearance.font.size.smaller; color: Colours.palette.m3onSurface; textFormat: Text.PlainText }',
        StyledFlickable: 'Flickable {}',
        StateLayer: 'MouseArea { property bool disabled; property color color; property real radius; function onClicked() {} anchors.fill: parent; enabled: !disabled; onClicked: event => !disabled && onClicked(event) }',
        MaterialIcon: 'Item { property string text; property alias color: glyph.color; property alias font: glyph.font; implicitWidth: glyph.implicitWidth; implicitHeight: glyph.implicitHeight; Text { id: glyph; anchors.centerIn: parent; text: parent.text === "tune" ? "≡" : parent.text === "expand_more" ? "⌄" : "›" } }',
        Singleton: 'Item {}',
        FileView: `QtObject {
            property string path; property bool blockLoading; property bool blockWrites; property bool printErrors; property bool watchChanges
            property string contents; function text() { return contents; } function setText(value) { contents = value; }
            signal fileChanged(); signal saveFailed(string error)
            function reload() {}
        }`,
        IpcHandler: 'QtObject { property string target }',
        CustomMouseArea: 'MouseArea { function onWheel(event) {} }',
        Anim: 'NumberAnimation { duration: 0 }',
        CAnim: 'ColorAnimation { duration: 0 }',
    };

    const singletons = {
        Config: `QtObject { property var appearance: ({
            padding: { small: 4, normal: 8, large: 12 }, spacing: { small: 6, normal: 10, large: 16 },
            rounding: { small: 4, normal: 8, large: 12, full: 24, scale: 1 },
            font: { family: { sans: "sans-serif", mono: "monospace", material: "sans-serif" }, size: { small: 11, smaller: 12, normal: 13, large: 16, extraLarge: 20 } }
        }); property var osd: ({ sizes: { sliderWidth: 30, sliderHeight: 150 } });
            property var services: ({ useFahrenheit: false }); property var dashboard: ({ sizes: { resourceSize: 128, resourceProgessThickness: 6 } })
        }`,
        Colours: `QtObject {
            property bool light: false
            property bool jade: true
            property bool roseVellumActive: false
            readonly property color interactionInk: light ? "#60568a" : "#D5BB84"
            readonly property var palette: light ? ({
                m3surface: "#eeeae5", m3surfaceContainer: "#e6e1dc", m3surfaceContainerLow: "#eeebe6",
                m3surfaceContainerHigh: "#ded9d6", m3onSurface: "#292530", m3onSurfaceVariant: "#534d5a",
                m3primary: "#60568a", m3onPrimary: "#ffffff", m3primaryContainer: "#e7defc",
                m3onPrimaryContainer: "#302652", m3outlineVariant: "#c4bbc9"
            }) : ({
                m3surface: "#182825", m3surfaceContainer: "#1f322e", m3surfaceContainerLow: "#1b2c28",
                m3surfaceContainerHigh: "#263b37", m3onSurface: "#e6ece8", m3onSurfaceVariant: "#b3c2bc",
                m3primary: "#D5BB84", m3onPrimary: "#241d11", m3primaryContainer: "#35534c",
                m3onPrimaryContainer: "#e6ece8", m3outlineVariant: "#3d5650", m3outline: "#809e95",
                m3secondary: "#94c1a9", m3secondaryContainer: "#36594e", m3error: "#ff7286"
            })
            readonly property var tPalette: palette
        }`,
        Wallpapers: 'QtObject { property string current: "" }',
        Paths: `QtObject { property string state: ${JSON.stringify(dir)} }`,
        Audio: 'QtObject { property var sink: ({ ready: true, audio: {} }); property bool muted; property real volume: 0.62 }',
        SystemUsage: `QtObject {
            property var leases: ({ cpu: 0, memory: 0, storage: 0, gpu: 0, sensors: 0 })
            property real cpuPerc: 0.42; property real memPerc: 0.38; property real storagePerc: 0.31; property real gpuPerc: 0.22
            property real cpuTemp: 61; property real gpuTemp: 49; property real memUsed: 4; property real storageUsed: 120
            property var cpuState: ({ available: true, stale: false }); property var memoryState: cpuState
            property var storageState: cpuState; property var gpuState: cpuState
            function addRef(domains) { change(domains, 1); } function removeRef(domains) { change(domains, -1); }
            function change(domains, delta) {
                const next = Object.assign({}, leases);
                for (const domain of (typeof domains === "string" ? [domains] : domains)) next[domain] += delta;
                leases = next;
            }
            function formatKib(value) { return { value, unit: "GiB" }; }
        }`,
    };

    // Exercise the real merge, resolver and IPC methods against an in-memory FileView.
    write('Fixture/Effects.qml', read('services/Effects.qml')
        .replace(/^import (?:Quickshell(?:\.Io)?|qs\.utils)\n/gm, '')
        .replace('id: root', `id: root
    property int applyCalls: 0
    property alias ipc: ipcHandler
    function resetForTest(saved) { applyCalls = 0; stateFile.setText(JSON.stringify(saved)); }`)
        .replace('function apply(snapshot: var): var {', 'function apply(snapshot: var): var {\n        applyCalls++;')
        .replace('IpcHandler {', 'IpcHandler {\n        id: ipcHandler'));

    for (const [name, body] of Object.entries(types)) write(`Fixture/${name}.qml`, `import QtQuick\n${body}`);
    for (const [name, body] of Object.entries(singletons)) write(`Fixture/${name}.qml`, `pragma Singleton\nimport QtQuick\n${body}`);
    write('Fixture/qmldir', [
        'module Fixture',
        ...Object.keys(types).map(n => `${n} 1.0 ${n}.qml`),
        ...Object.keys(singletons).map(n => `singleton ${n} 1.0 ${n}.qml`),
        'singleton Effects 1.0 Effects.qml',
    ].join('\n'));
    const qtCase = vfdSuite ? 'tst_vfdInstruments.qml' : 'tst_effectsPane.qml';
    write(qtCase, read('tests/qt/' + qtCase));
    const captureDir = vfdSuite ? '' : process.env.EFFECTS_PANE_TEST_CAPTURES;
    if (captureDir) assert.ok(isAbsolute(captureDir) && existsSync(captureDir), 'use an existing absolute capture directory');
    write('Desk #1 100% é.ppm', 'P3\n2 2\n255\n255 31 48  255 31 48\n255 31 48  255 31 48\n');
    write('Desk #2.ppm', 'P3\n2 2\n255\n31 78 238  31 78 238\n31 78 238  31 78 238\n');
    write('unreadable.ppm', 'invalid image contents\n');
    write('black.ppm', 'P3\n1 1\n255\n0 0 0\n');
    write('white.ppm', 'P3\n1 1\n255\n255 255 255\n');
    write('bad-vfd.qsb', 'invalid shader package');
    write('TestConfig.qml', `import QtQuick
QtObject {
    readonly property string missing: ${JSON.stringify(join(dir, 'missing.ppm'))}
    readonly property string unreadable: ${JSON.stringify(join(dir, 'unreadable.ppm'))}
    readonly property string wallpaperPath: ${JSON.stringify(join(dir, 'Desk #1 100% é.ppm'))}
    readonly property string wallpaperUrl: ${JSON.stringify(pathToFileURL(join(dir, 'Desk #2.ppm')).href)}
    readonly property string black: ${JSON.stringify(join(dir, 'black.ppm'))}
    readonly property string white: ${JSON.stringify(join(dir, 'white.ppm'))}
    readonly property url shaderUrl: ${JSON.stringify(shader ? pathToFileURL(shader).href : '')}
    readonly property url badShaderUrl: ${JSON.stringify(pathToFileURL(join(dir, 'bad-vfd.qsb')).href)}
    readonly property string captureDir: ${JSON.stringify(captureDir || '')}
}`);

    const env = {
        ...process.env,
        QT_QPA_PLATFORM: shader ? process.env.QT_QPA_PLATFORM || 'offscreen' : 'offscreen', QT_QPA_PLATFORMTHEME: 'generic',
        QT_QUICK_BACKEND: 'software', QT_QUICK_CONTROLS_STYLE: 'Basic',
        HOME: dir, XDG_RUNTIME_DIR: dir, XDG_CONFIG_HOME: dir, XDG_CACHE_HOME: dir, XDG_DATA_HOME: dir,
    };
    if (shader) delete env.QT_QUICK_BACKEND;
    else delete env.DISPLAY;
    delete env.WAYLAND_DISPLAY;

    const result = spawnSync(qt, ['-import', dir, '-input', join(dir, qtCase)], {
        encoding: 'utf8', timeout: 20000, env,
    });
    const log = (result.stdout || '') + (result.stderr || '');
    assert.equal(result.error, undefined, log || String(result.error));
    assert.equal(result.status, 0, log || `qmltestrunner exited on ${result.signal}`);
    assert.doesNotMatch(log, /QWARN|ReferenceError|TypeError|Unable to assign/);
    assert.match(log, /0 failed, 0 skipped/);
    if (captureDir) {
        for (const theme of ['dark', 'light'])
            for (const width of [240, 640])
                for (const state of ['off', 'desktop-sample', 'bright'])
                    assert.ok(statSync(join(captureDir, `${theme}-${width}-${state}.png`)).size > 0);
    }
    t.diagnostic(log.trim());
});
