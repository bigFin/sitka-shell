import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { delimiter, dirname, join } from 'node:path';
import { tmpdir } from 'node:os';

const qt = process.env.QMLTESTRUNNER || process.env.PATH.split(delimiter).map(p => join(p, 'qmltestrunner')).find(existsSync);

test('Quick Settings drawer: real Qt controls, isolated backend readback', {skip: !qt && 'set QMLTESTRUNNER or run in nix develop'}, t => {
    const dir = mkdtempSync(join(tmpdir(), 'sitka-qs-controls-'));
    t.after(() => rmSync(dir, {recursive: true, force: true}));
    const read = name => readFileSync(new URL('../' + name, import.meta.url), 'utf8');
    const write = (name, text) => {
        const file = join(dir, name);
        mkdirSync(dirname(file), {recursive: true});
        writeFileSync(file, text);
    };

    // Stage the shipped layouts, input handling, chooser, and timer unchanged;
    // isolate only shell/device services and unrelated drawing dependencies.
    const stage = (name, source = name, widgets = false) => write(name,
        read(source).replace(/^import (?:qs\.\S+|"(?:\.\.\/)+config"|"\.\."|Quickshell(?:\.\w+)*|Sitka)$/gm, '')
            .replace('import QtQuick\n', `import QtQuick\nimport Fixture\n${widgets ? 'import ".."\n' : ''}`));
    for (const name of ['Wrapper', 'Content', 'ThemeChooser', 'ThemeButton']) stage(`${name}.qml`, `modules/utilities/${name}.qml`);
    write('themeNames.js', read('modules/utilities/themeNames.js'));
    write('glassInk.mjs', read('modules/utilities/glassInk.mjs'));
    for (const name of ['AppDock', 'BluetoothDevices', 'BrightnessRail', 'FlatButton', 'LevelRail', 'PomodoroTimer', 'QuickToggles', 'VolumeMixer', 'VolumeRail', 'WifiNetworks'])
        stage(`widgets/${name}.qml`, `modules/utilities/widgets/${name}.qml`, true);
    write('InternalBacklight.qml', `import QtQuick
import Fixture
QtObject {
    property string outputName
    property bool active
    readonly property bool available: active && outputName === "eDP-1" && BacklightFixture.present
    readonly property real level: BacklightFixture.level
    readonly property bool writeFailed: BacklightFixture.writeFailed
    function requestLevel(value) {
        if (!available) return;
        BacklightFixture.lastRequest = value;
        BacklightFixture.requests++;
    }
    function adjustLevel(delta) { requestLevel(level + delta); }
}`);
    for (const name of ['StyledText', 'StateLayer', 'Anim', 'CAnim']) stage(`${name}.qml`, `components/${name}.qml`);
    for (const name of ['StyledSlider', 'CustomMouseArea']) stage(`${name}.qml`, `components/controls/${name}.qml`);
    write('StyledRect.qml', 'import QtQuick\nRectangle { property bool enableFillets; property bool dithered }');
    write('StyledClippingRect.qml', 'import QtQuick\nRectangle { clip: true; property bool dithered }');
    write('MaterialIcon.qml', 'import QtQuick\nItem { property string text; property color color; property font font; implicitWidth: 16; implicitHeight: 16 }');
    write('IconImage.qml', 'import QtQuick\nItem { property string source; property int status: Image.Null }');

    const types = {
        PersistentProperties: 'QtObject { property string reloadableId; property bool utilities; property string keyboardDrawer; readonly property string keyboardOwner: utilities ? keyboardDrawer : ""; function setDrawer(name, open, intent) { keyboardDrawer = open ? name : ""; utilities = open } }',
        PwObjectTracker: 'QtObject { property var objects }',
        BluetoothDevice: 'QtObject { enum Type { Headphones, Headset } }',
        M3Palette: read('services/M3Palette.qml'),
        CeramicGlazePalette: read('services/CeramicGlazePalette.qml'),
        OsakaJadePalette: read('services/OsakaJadePalette.qml'),
        RoseVellumPalette: read('services/RoseVellumPalette.qml'),
    };
    const services = {
        Config: `property var appearance: ({padding:{small:4,normal:8,large:12}, spacing:{small:4}, rounding:{small:4,normal:8,large:12,full:24}, enableFilletEffects:false,
            font:{family:{sans:"sans-serif",mono:"monospace"}, size:{smaller:10,small:11,normal:12,large:14,extraLarge:16}},
            anim:{durations:{small:0,normal:0,expressiveDefaultSpatial:0},curves:{standard:[0,0,1,1,1,1],standardDecel:[0,0,1,1,1,1],emphasized:[0,0,1,1,1,1],expressiveDefaultSpatial:[0,0,1,1,1,1]}}})`,
        Colours: `readonly property var knownThemes: ["OsakaJade", "RoseVellum"]; property QtObject previewOwner; property string themeOverride: "OsakaJade";
            readonly property string sessionTheme: themeOverride; readonly property string themeName: previewOwner?.previewName || sessionTheme;
            readonly property var osakaJade: OsakaJadePalette {}; readonly property var roseVellum: RoseVellumPalette {};
            readonly property var everforestLight: M3Palette { m3surface: "#fffbef"; m3onSurface: "#5c6a72"; m3primary: "#6c8f6c" };
            readonly property bool jade: themeName === "OsakaJade"; readonly property color jadeInteraction: "#D5BB84";
            readonly property bool light: themeName !== "OsakaJade";
            readonly property var palette: jade ? osakaJade : themeName === "EverforestLight" ? everforestLight : roseVellum; readonly property var tPalette: palette;
            readonly property color interactionInk: jade ? jadeInteraction : palette.m3primary`,
        Audio: `property var sink: null; property var sinks: []; property var source: null;
            readonly property bool muted: sink?.audio.muted ?? false; readonly property real volume: sink?.audio.volume ?? 0;
            readonly property bool sourceMuted: source?.audio.muted ?? false; readonly property real sourceVolume: source?.audio.volume ?? 0;
            property real requestedVolume; property int writes; property var requestedSink;
            function setVolume(v) { requestedVolume = Math.max(0,Math.min(1,v)); writes++ }
            function incrementVolume() { setVolume(volume + 0.05) } function decrementVolume() { setVolume(volume - 0.05) }
            function setAudioSink(s) { requestedSink = s } function setSourceVolume(v) { source.audio.volume = v }`,
        Bluetooth: 'property QtObject adapters: QtObject { property var values: [] }; property QtObject devices: QtObject { property var values: [] }',
        BacklightFixture: 'property bool present; property bool writeFailed; property real level; property real lastRequest; property int requests',
        Network: `property bool wifiEnabled: true; property var active: null; property bool scanning; property var networks: [];
            property string request; function toggleWifi(){ request = "power" } function rescanWifi(){ request = "scan"; scanning = true }
            function connectToNetwork(ssid,password){ request = ssid } function disconnectFromNetwork(){ request = "disconnect" }`,
        Pipewire: 'property QtObject nodes: QtObject { property var values: [] }',
        DesktopDatabase: 'property var applications: []',
        DesktopEntries: 'function heuristicLookup(id) { return null }',
        WindowCollectionModel: 'property var runningApps: []',
        WMService: 'property string requestedWindow; function focusWindow(id) { requestedWindow = id }',
        Quickshell: 'function execDetached(cmd) {}',
        IdleInhibitor: 'property bool enabled',
        Recorder: 'property bool running; function start() { running = true } function stop() { running = false } function formatElapsed() { return "0:00" }',
        Notifs: 'property bool dnd; property bool dndAvailable: true; function setDnd(on) { dnd = on }',
        NightLight: 'property bool enabled; property int temperature: 4500; function toggle() { enabled = !enabled }',
    };
    for (const [name, body] of Object.entries(types)) write(`Fixture/${name}.qml`, body.startsWith('import') ? body : `import QtQuick\n${body}`);
    for (const [name, body] of Object.entries(services)) write(`Fixture/${name}.qml`, `pragma Singleton\nimport QtQuick\nQtObject { ${body} }`);
    write('Fixture/qmldir', ['module Fixture', ...Object.keys(types).map(name => `${name} 1.0 ${name}.qml`),
        ...Object.keys(services).map(name => `singleton ${name} 1.0 ${name}.qml`)].join('\n'));
    write('tst_quickSettingsControls.qml', read('tests/qt/tst_quickSettingsControls.qml'));

    const result = spawnSync(qt, ['-import', dir, '-input', join(dir, 'tst_quickSettingsControls.qml')], {encoding:'utf8', timeout:20000,
        env: {...process.env, QT_QPA_PLATFORM:'offscreen', QT_QPA_PLATFORMTHEME:'generic',
            QT_QUICK_BACKEND:'software', QT_QUICK_CONTROLS_STYLE:'Basic', XDG_RUNTIME_DIR:dir}});
    const log = result.stdout + result.stderr;
    assert.ifError(result.error);
    assert.equal(result.status, 0, log);
    assert.doesNotMatch(log, /QWARN|ReferenceError|TypeError/);
    assert.match(log, /0 failed, 0 skipped/);
    t.diagnostic(log.trim());
});
