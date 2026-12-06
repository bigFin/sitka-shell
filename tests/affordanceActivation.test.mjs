import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { tmpdir } from 'node:os';
import { spawnSync } from 'node:child_process';
import vm from 'node:vm';

const source = fs.readFileSync(new URL('../utils/scripts/keyboardActivation.js', import.meta.url), 'utf8')
  .replace(/^\.pragma library\s*/m, '');
const context = {};
vm.runInNewContext(`${source}\nthis.invoke = invoke;`, context);

test('keyboard activation invokes once and ignores auto-repeat', () => {
  let calls = 0;
  assert.equal(context.invoke({ isAutoRepeat: false }, () => calls++), true);
  assert.equal(context.invoke({ isAutoRepeat: true }, () => calls++), false);
  assert.equal(context.invoke(null, () => calls++), true);
  assert.equal(calls, 2);
});

function findExecutable(name) {
  const extensions = process.platform === 'win32' ? (process.env.PATHEXT || '.EXE;.CMD;.BAT').split(';') : [''];
  for (const directory of (process.env.PATH || '').split(path.delimiter)) {
    if (!directory)
      continue;
    for (const extension of extensions) {
      const candidate = path.join(directory, `${name}${extension}`);
      try {
        fs.accessSync(candidate, fs.constants.X_OK);
        return candidate;
      } catch {
        // Continue searching PATH.
      }
    }
  }
  return null;
}

const qmltestrunner = process.env.QMLTESTRUNNER || findExecutable('qmltestrunner');
test('QtQuick affordance focus and activation harness', {
  skip: qmltestrunner ? false : 'qmltestrunner is not installed (set QMLTESTRUNNER to enable the isolated QtQuick test)',
}, () => {
  const dir = fs.mkdtempSync(path.join(tmpdir(), 'sitka-affordances-'));
  const write = (name, text) => fs.writeFileSync(path.join(dir, name), text);
  try {
    fs.mkdirSync(path.join(dir, 'doubles'));
    // Keep the shipped item tree, handlers and native Tab chain. Replace only
    // service imports, required service types and visual primitives with doubles.
    let rail = fs.readFileSync(new URL('../modules/controlcenter/NavRail.qml', import.meta.url), 'utf8')
      .replace(/^import (?:qs\.[^\n]+|Quickshell|"\.\.\/\.\.\/config")\n/gm, '')
      .replace('import QtQuick\n', 'import QtQuick\nimport "doubles"\n')
      .replace('../../utils/scripts/keyboardActivation.js', 'keyboardActivation.js')
      .replace('required property ShellScreen screen', 'required property var screen')
      .replace('required property Session session', 'required property var session')
      .replace('id: menuBtn', 'id: menuBtn; objectName: "menu"')
      .replace('sourceComponent: StyledRect {', 'sourceComponent: StyledRect { objectName: "float"')
      .replace('id: item', 'id: item; objectName: label');
    write('NavRail.qml', rail);
    write('keyboardActivation.js', fs.readFileSync(new URL('../utils/scripts/keyboardActivation.js', import.meta.url)));
    write('tst_affordanceKeyboard.qml', fs.readFileSync(new URL('./qt/tst_affordanceKeyboard.qml', import.meta.url)));
    write('tst_launcherFocus.qml', fs.readFileSync(new URL('./qt/tst_launcherFocus.qml', import.meta.url)));
    write('tst_bluetoothRename.qml', fs.readFileSync(new URL('./qt/tst_bluetoothRename.qml', import.meta.url)));
    const isolatedImports = source => source.replace(/^import (?:qs\.\S+|"(?:\.\.\/)+config")\n/gm, '').replace('import QtQuick\n', 'import QtQuick\nimport "doubles"\n');
    for (const name of ['ThemeChooser.qml', 'ThemeButton.qml', 'themeNames.js'])
      write(name, isolatedImports(fs.readFileSync(new URL(`../modules/utilities/${name}`, import.meta.url), 'utf8')));
    write('tst_themeChooser.qml', fs.readFileSync(new URL('./qt/tst_themeChooser.qml', import.meta.url)));
    const bluetoothSource = file => fs.readFileSync(new URL(`../modules/controlcenter/bluetooth/${file}.qml`, import.meta.url), 'utf8');
    write('RenameEditor.qml', isolatedImports(bluetoothSource('RenameEditor')));
    // Exercise the shipped call-site bindings without loading a Bluetooth service.
    for (const page of ['Details', 'Settings']) {
      const rows = [...bluetoothSource(page).matchAll(/^( *)RenameEditor \{\n[\s\S]*?^\1\}/gm)];
      assert.equal(rows.length, 1);
      write(`${page}Rename.qml`, `import QtQuick\nimport QtQuick.Layouts\nimport "doubles"\nColumnLayout {\n id: root; required property var session; property var device: session.bt.active\n${rows[0][0]}\n}`);
    }
    write('drawerState.js', fs.readFileSync(new URL('../utils/scripts/drawerState.js', import.meta.url)));
    const launcher = fs.readFileSync(new URL('../modules/launcher/Content.qml', import.meta.url), 'utf8');
    const start = launcher.indexOf('StyledTextField {');
    assert.ok(start >= 0);
    let depth = 0, end = start;
    for (let i = launcher.indexOf('{', start); i < launcher.length; i++) {
      if (launcher[i] === '{') depth++;
      if (launcher[i] === '}' && --depth === 0) { end = i + 1; break; }
    }
    assert.ok(end > start);
    const focusBinding = fs.readFileSync(new URL('../modules/launcher/Wrapper.qml', import.meta.url), 'utf8').match(/focus: ([^\n]+)/)[1];
    write('LauncherSearch.qml', `import QtQuick
import "doubles"
FocusScope {
 id: root; required property var visibilities; property int padding: 8
 width: 400; height: 100; focus: ${focusBinding}
 property alias field: search
 Item { id: searchIcon; width: 20 }
 Item { id: clearIcon; x: 380 }
 QtObject { id: list; property var currentList: null; property bool showWallpapers: false }
 ${launcher.slice(start, end)}
}`);
    write('StyledTextField.qml', fs.readFileSync(new URL('../components/controls/StyledTextField.qml', import.meta.url), 'utf8')
      .replace(/^import (?:"\.\."|qs\.services|"\.\.\/\.\.\/config")\n/gm, '')
      .replace('import QtQuick\n', 'import QtQuick\nimport "doubles"\n'));
    write('doubles/qmldir', 'singleton Config 1.0 Config.qml\nsingleton Colours 1.0 Colours.qml\nsingleton WindowFactory 1.0 WindowFactory.qml\n');
    write('doubles/Config.qml', `pragma Singleton
import QtQuick
QtObject { property var bar: ({sizes: {trayMenuWidth: 200}}); property var appearance: ({padding: {smaller: 2, small: 4, normal: 8, large: 12, larger: 16}, spacing: {smaller: 2, small: 4, normal: 8, large: 12}, rounding: {small: 4, normal: 8, large: 12, full: 24}, fillet: {small: 2}, font: {size: {small: 10, smaller: 10, normal: 12, large: 14}, family: {sans: "monospace"}}, anim: {durations: {small: 0, normal: 0, expressiveFastSpatial: 0, expressiveDefaultSpatial: 0}, curves: {standard: [0,0,1,1,1,1], standardDecel: [0,0,1,1,1,1], expressiveFastSpatial: [0,0,1,1,1,1], expressiveDefaultSpatial: [0,0,1,1,1,1]}}}); property var launcher: ({actionPrefix: ":", vimKeybinds: false}) }`);
    write('doubles/Colours.qml', `pragma Singleton
import QtQuick
QtObject { property var knownThemes: ["SunWorkstation", "OsakaJade", "RoseVellum"]; property QtObject previewOwner; property string themeOverride; readonly property string sessionTheme: themeOverride || "SunWorkstation"; readonly property string themeName: previewOwner?.previewName || sessionTheme
 readonly property bool roseVellumActive: themeName === "RoseVellum"; readonly property var roseVellum: ({m3surface:"#faf4e6",m3surfaceTint:"#a86877"})
 readonly property bool jade: themeName === "OsakaJade"; readonly property color interactionInk: jade ? "#D5BB84" : palette.m3primary
 readonly property var sunWorkstation: palette; readonly property var osakaJade: palette
 readonly property color launcherSecondaryText: palette.m3outline; readonly property var tPalette: palette; property var palette: ({m3surface: "black", m3primary: "cyan", m3onPrimary: "white", m3primaryContainer: "navy", m3onPrimaryContainer: "white", m3secondaryContainer: "grey", m3onSecondaryContainer: "white", m3onSurface: "white", m3outline: "grey", m3error: "red", m3secondary: "teal", m3onSurfaceVariant: "grey", m3surfaceContainerHigh: "black"}) }`);
    write('doubles/WindowFactory.qml', `pragma Singleton
import QtQuick
QtObject { property int calls: 0; property var lastOptions; function create(parent, options) { calls++; lastOptions = options; } }`);
    write('StyledRect.qml', 'import QtQuick\nRectangle { property int filletSize: 4; property bool dithered: true; property bool enableFillets: true }');
    write('StyledClippingRect.qml', 'import QtQuick\nRectangle { clip: true; property bool dithered: true }');
    write('StyledText.qml', 'import QtQuick\nText { property bool animate }');
    write('MaterialIcon.qml', 'import QtQuick\nText { property real fill: 0; property bool animate }');
    write('Anim.qml', 'import QtQuick\nNumberAnimation { duration: 0 }');
    write('CAnim.qml', 'import QtQuick\nColorAnimation { duration: 0 }');
    write('StateLayer.qml', isolatedImports(fs.readFileSync(new URL('../components/StateLayer.qml', import.meta.url), 'utf8')));
    write('tst_wallpaperKeyboard.qml', fs.readFileSync(new URL('./qt/tst_wallpaperKeyboard.qml', import.meta.url)));
    write('BackgroundPane.qml', isolatedImports(fs.readFileSync(new URL('../modules/controlcenter/BackgroundPane.qml', import.meta.url), 'utf8'))
      .replace(/^import (?:Quickshell(?:\.\w+)?|Sitka)\n/gm, '')
      .replace('../../utils/scripts/keyboardActivation.js', 'keyboardActivation.js')
      .replace('required property FileSystemEntry modelData', 'required property var modelData'));
    write('StyledFlickable.qml', 'import QtQuick\nFlickable {}');
    write('FileDialog.qml', 'import QtQuick\nItem { property string title; property string filterLabel; property var filters; signal accepted(string path); function open() {} }');
    // Both repeaters use their shipped bindings and event handlers. Only the file sources and service are fake.
    const entry = group => `({relativePath: "${group} wallpaper.ppm", path: Qt.resolvedUrl("${group} wallpaper.ppm").toString()})`;
    write('default wallpaper.ppm', 'P3\n1 1\n255\n1 2 3\n');
    write('doubles/user wallpaper.ppm', 'P3\n1 1\n255\n1 2 3\n');
    write('FileSystemModel.qml', `import QtQuick\nQtObject { enum Filter { Images }\n property string path; property int filter; property bool recursive; property var entries: [${entry('default')}] }`);
    for (const [name, props] of Object.entries({
      Paths: 'property string config: ""; function shortenHome(path) { return path; }',
      Images: 'property var validImageExtensions: []',
      WMDetector: 'readonly property bool isHyprland: false',
      QsWindow: 'readonly property var window: null',
      Papertoy: 'property string mode: "off"; property bool running; function setMode(value) { mode = value } property string currentShaderPath: ""',
      Wallpapers: `property var list: [${entry('user')}]; property int calls; property string last; function setWallpaper(path) { last = path; calls++; }`,
    })) {
      fs.appendFileSync(path.join(dir, 'doubles/qmldir'), `singleton ${name} 1.0 ${name}.qml\n`);
      write(`doubles/${name}.qml`, `pragma Singleton\nimport QtQuick\nQtObject { ${props} }`);
    }
    // Keep the menu's StackView, delegates and navigation intact; supply a
    // local menu tree instead of a StatusNotifier client and compositor grab.
    write('TrayMenu.qml', isolatedImports(fs.readFileSync(new URL('../modules/bar/popouts/TrayMenu.qml', import.meta.url), 'utf8'))
      .replace(/^import Quickshell(?:\.\w+)?\n/gm, ''));
    write('QsMenuHandle.qml', `import QtQuick\nQtObject { property var items: []; property string text; property bool enabled: true; property bool isSeparator; readonly property bool hasChildren: items.length > 0; signal triggered() }`);
    write('QsMenuOpener.qml', 'import QtQuick\nQtObject { required property QsMenuHandle menu; readonly property var children: menu.items }');
    write('HyprlandFocusGrab.qml', 'import QtQuick\nQtObject { property bool active; property var windows; signal cleared() }');
    write('IconImage.qml', 'import QtQuick\nImage { property int implicitSize }');
    write('tst_trayMenuKeyboard.qml', fs.readFileSync(new URL('./qt/tst_trayMenuKeyboard.qml', import.meta.url)));
    const runnerArgs = ['-input', dir];
    for (const importPath of (process.env.QML_IMPORT_PATH || '').split(path.delimiter).filter(Boolean))
      runnerArgs.unshift('-import', importPath);
    const env = {...process.env, QT_QPA_PLATFORM: 'offscreen', QT_QPA_PLATFORMTHEME: 'generic', QT_STYLE_OVERRIDE: 'Fusion', QT_QUICK_BACKEND: 'software'};
    delete env.DISPLAY;
    delete env.WAYLAND_DISPLAY;
    const result = spawnSync(qmltestrunner, runnerArgs, { env, encoding: 'utf8', timeout: 20000 });
    console.log(result.stdout, result.stderr);
    assert.ifError(result.error);
    assert.equal(result.status, 0, `${result.stdout || ''}${result.stderr || ''}`);
    assert.doesNotMatch(`${result.stdout}${result.stderr}`, /QWARN|Unable to assign|ReferenceError|TypeError/);
  } finally {
    fs.rmSync(dir, {recursive: true, force: true});
  }
});
