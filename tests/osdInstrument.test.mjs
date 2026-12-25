import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { tmpdir } from 'node:os';
import { spawnSync } from 'node:child_process';

const runner = process.env.QMLTESTRUNNER || (process.env.PATH || '').split(path.delimiter)
  .filter(Boolean).map(dir => path.join(dir, 'qmltestrunner')).find(candidate => {
    try { fs.accessSync(candidate, fs.constants.X_OK); return true; } catch { return false; }
  });

test('Qt OSD instruments, input, config, and visibility lifecycle', {
  skip: !runner && 'qmltestrunner is not installed (set QMLTESTRUNNER)',
}, () => {
  const dir = fs.mkdtempSync(path.join(tmpdir(), 'sitka-osd-'));
  const read = file => fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8');
  const write = (name, text) => fs.writeFileSync(path.join(dir, name), text);
  try {
    // Keep the shipped instrument, geometry, native controls and bindings.
    // Only compositor types and backend services are replaced so no audio or
    // brightness writes can escape the fixture.
    for (const name of ['Instrument', 'Content', 'Wrapper', 'Interactions']) {
      write(`${name}.qml`, read(`modules/osd/${name}.qml`)
        .replace(/^import (?:qs\.\S+|Quickshell|"\.\.\/\.\.\/config")\n/gm, '')
        .replace('import QtQuick\n', 'import QtQuick\nimport "."\n')
        .replaceAll('property Brightness.Monitor', 'property QtObject')
        .replaceAll('property ShellScreen', 'property QtObject')
        .replaceAll('property PersistentProperties', 'property QtObject')
        .replace(/^Scope \{/m, 'Item {'));
    }
    for (const name of ['M3Palette', 'CeramicGlazePalette', 'OsakaJadePalette', 'RoseVellumPalette'])
      write(`${name}.qml`, read(`services/${name}.qml`));
    write('effectsDraft.mjs', read('utils/scripts/effectsDraft.mjs'));
    write('VfdWell.qml', read('components/effects/VfdWell.qml')
      .replace(/^import qs\.\S+\n/gm, '')
      .replace('../../utils/scripts/effectsDraft.mjs', 'effectsDraft.mjs'));
    write('CustomMouseArea.qml', read('components/controls/CustomMouseArea.qml'));
    write('tst_osdInstrument.qml', read('tests/qt/tst_osdInstrument.qml'));
    write('Anim.qml', 'import QtQuick\nNumberAnimation { duration: 0; easing.type: Easing.BezierSpline }');
    const models = {
      Config: `QtObject {
        readonly property QtObject osd: QtObject {
          property bool enabled: true; property bool enableBrightness: true; property bool enableMicrophone: false
          property int hideDelay: 60
          readonly property QtObject sizes: QtObject { property int sliderWidth: 30; property int sliderHeight: 150 }
        }
        readonly property var appearance: ({padding:{large:15}, spacing:{normal:12}, font:{size:{normal:13}, family:{mono:'monospace', material:'MaterialSymbolsSharp'}},
          fillet:{large:6}, anim:{durations:{expressiveDefaultSpatial:0}, curves:{emphasized:[0,0,1,1,1,1],expressiveDefaultSpatial:[0,0,1,1,1,1]}}})
      }`,
      Audio: `QtObject {
        property var sink: ({ready:true, audio:{}}); property var source: ({ready:true, audio:{}})
        property real volume: 0.42; property real sourceVolume: 0.36
        property bool muted; property bool sourceMuted; property bool acceptWrites: true; property int writes
        function setVolume(value) { ++writes; if (acceptWrites) { muted = false; volume = Math.min(1, Math.max(0, value)); } }
        function incrementVolume() { setVolume(volume + 0.1); } function decrementVolume() { setVolume(volume - 0.1); }
        function setSourceVolume(value) { ++writes; sourceMuted = false; sourceVolume = Math.min(1, Math.max(0, value)); }
        function incrementSourceVolume() { setSourceVolume(sourceVolume + 0.1); } function decrementSourceVolume() { setSourceVolume(sourceVolume - 0.1); }
      }`,
      Brightness: `QtObject { property QtObject monitor; function getMonitorForScreen(screen) { return monitor; } }`,
      Colours: `QtObject {
        property bool jade: true; readonly property bool roseVellumActive: !jade
        readonly property OsakaJadePalette jadePalette: OsakaJadePalette {}
        readonly property RoseVellumPalette rosePalette: RoseVellumPalette {}
        readonly property M3Palette palette: jade ? jadePalette : rosePalette
        readonly property color interactionInk: jade ? '#D5BB84' : palette.m3primary
      }`,
      Effects: `QtObject {
        property string vfdPreset: 'off'
        property var vfdValues: ({})
        readonly property bool vfdEnabled: vfdPreset !== 'off'
      }`,
    };
    write('qmldir', ['VfdWell 1.0 VfdWell.qml', ...Object.keys(models).map(name => `singleton ${name} 1.0 ${name}.qml`)].join('\n'));
    for (const [name, source] of Object.entries(models))
      write(`${name}.qml`, `pragma Singleton\nimport QtQuick\n${source}`);

    const args = ['-input', path.join(dir, 'tst_osdInstrument.qml')];
    for (const dir of (process.env.QML_IMPORT_PATH || '').split(path.delimiter).filter(Boolean))
      args.unshift('-import', dir);
    const env = { ...process.env, LC_ALL: 'C.UTF-8', QT_QPA_PLATFORM: 'offscreen', QT_QPA_PLATFORMTHEME: 'generic', QT_QUICK_CONTROLS_STYLE: 'Fusion', QT_QUICK_BACKEND: 'software' };
    delete env.DISPLAY;
    delete env.WAYLAND_DISPLAY;
    const result = spawnSync(runner, args, { env, encoding: 'utf8', timeout: 20000 });
    const output = `${result.stdout || ''}${result.stderr || ''}`;
    console.log(output);
    assert.ifError(result.error);
    assert.equal(result.status, 0, output);
    assert.doesNotMatch(output, /QWARN|Unable to assign|ReferenceError|TypeError/);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});
