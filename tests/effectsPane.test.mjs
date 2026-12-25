import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { delimiter, dirname, isAbsolute, join } from 'node:path';
import { tmpdir } from 'node:os';
import { pathToFileURL } from 'node:url';

const qt = process.env.QMLTESTRUNNER
    || (process.env.PATH || '').split(delimiter).map(p => join(p, 'qmltestrunner')).find(existsSync);

test('Appearance -> Effects pane: backdrop recovery, keyboard draft controls and compact layout', {
    skip: !qt && 'set QMLTESTRUNNER or run in nix develop',
}, t => {
    const dir = mkdtempSync(join(tmpdir(), 'sitka-effects-pane-'));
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
    write('modules/controlcenter/EffectsPane.qml', read('modules/controlcenter/EffectsPane.qml')
        .replace(/^import (?:qs\.\S+|"\.\.\/\.\.\/config")\n/gm, '')
        .replace('import QtQuick\n', 'import QtQuick\nimport Fixture\nimport "../../components/effects"\n'));

    const types = {
        StyledRect: 'Rectangle { property bool enableFillets; property bool dithered }',
        StyledText: 'Text { font.family: Config.appearance.font.family.sans; font.pointSize: Config.appearance.font.size.smaller; color: Colours.palette.m3onSurface; textFormat: Text.PlainText }',
        StyledFlickable: 'Flickable {}',
        StateLayer: 'MouseArea { property bool disabled; property color color; property real radius; function onClicked() {} anchors.fill: parent; enabled: !disabled; onClicked: event => !disabled && onClicked(event) }',
        MaterialIcon: 'Item { property string text; property alias color: glyph.color; property alias font: glyph.font; implicitWidth: glyph.implicitWidth; implicitHeight: glyph.implicitHeight; Text { id: glyph; anchors.centerIn: parent; text: parent.text === "tune" ? "≡" : parent.text === "expand_more" ? "⌄" : "›" } }',
    };

    const singletons = {
        Config: `QtObject { property var appearance: ({
            padding: { small: 4, normal: 8, large: 12 }, spacing: { small: 6, normal: 10, large: 16 },
            rounding: { small: 4, normal: 8, large: 12, full: 24 },
            font: { family: { sans: "sans-serif", mono: "monospace" }, size: { small: 11, smaller: 12, normal: 13, large: 16 } }
        }) }`,
        Colours: `QtObject {
            property bool light: false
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
                m3onPrimaryContainer: "#e6ece8", m3outlineVariant: "#3d5650"
            })
            readonly property var tPalette: palette
        }`,
        Wallpapers: 'QtObject { property string current: "" }',
    };

    write('Fixture/Effects.qml', `pragma Singleton
import QtQuick
import "../utils/scripts/effectsDraft.mjs" as EffectsDraft
QtObject {
    property var appliedState: EffectsDraft.createEffectsDraft().applied()
    property int applyCalls: 0
    function resetForTest(saved) { applyCalls = 0; appliedState = EffectsDraft.createEffectsDraft(saved).applied(); }
    function apply(snapshot) {
        applyCalls++;
        const source = snapshot && typeof snapshot === "object" ? snapshot : {};
        const base = appliedState && appliedState.effects ? appliedState.effects : {};
        const merged = {};
        for (const k of Object.keys(base)) if (k !== "livingGlass") merged[k] = base[k];
        if (source.effects && typeof source.effects === "object")
            for (const k of Object.keys(source.effects)) merged[k] = source.effects[k];
        appliedState = EffectsDraft.createEffectsDraft({ version: source.version, effects: merged }).applied();
        return appliedState;
    }
}`);

    for (const [name, body] of Object.entries(types)) write(`Fixture/${name}.qml`, `import QtQuick\n${body}`);
    for (const [name, body] of Object.entries(singletons)) write(`Fixture/${name}.qml`, `pragma Singleton\nimport QtQuick\n${body}`);
    write('Fixture/qmldir', [
        'module Fixture',
        ...Object.keys(types).map(n => `${n} 1.0 ${n}.qml`),
        ...Object.keys(singletons).map(n => `singleton ${n} 1.0 ${n}.qml`),
        'singleton Effects 1.0 Effects.qml',
    ].join('\n'));
    write('tst_effectsPane.qml', read('tests/qt/tst_effectsPane.qml'));
    const shader = process.env.EFFECTS_PANE_TEST_SHADER;
    const captureDir = process.env.EFFECTS_PANE_TEST_CAPTURES;
    if (shader) assert.ok(isAbsolute(shader) && existsSync(shader), 'use an absolute path to a compiled glass shader');
    if (captureDir) assert.ok(isAbsolute(captureDir) && existsSync(captureDir), 'use an existing absolute capture directory');
    write('Desk #1 100% é.ppm', 'P3\n2 2\n255\n255 31 48  255 31 48\n255 31 48  255 31 48\n');
    write('Desk #2.ppm', 'P3\n2 2\n255\n31 78 238  31 78 238\n31 78 238  31 78 238\n');
    write('unreadable.ppm', 'invalid image contents\n');
    write('black.ppm', 'P3\n1 1\n255\n0 0 0\n');
    write('white.ppm', 'P3\n1 1\n255\n255 255 255\n');
    write('TestConfig.qml', `import QtQuick
QtObject {
    readonly property string missing: ${JSON.stringify(join(dir, 'missing.ppm'))}
    readonly property string unreadable: ${JSON.stringify(join(dir, 'unreadable.ppm'))}
    readonly property string wallpaperPath: ${JSON.stringify(join(dir, 'Desk #1 100% é.ppm'))}
    readonly property string wallpaperUrl: ${JSON.stringify(pathToFileURL(join(dir, 'Desk #2.ppm')).href)}
    readonly property string black: ${JSON.stringify(join(dir, 'black.ppm'))}
    readonly property string white: ${JSON.stringify(join(dir, 'white.ppm'))}
    readonly property url shaderUrl: ${JSON.stringify(shader ? pathToFileURL(shader).href : '')}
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

    const result = spawnSync(qt, ['-import', dir, '-input', join(dir, 'tst_effectsPane.qml')], {
        encoding: 'utf8', timeout: 20000, env,
    });
    const log = (result.stdout || '') + (result.stderr || '');
    assert.ifError(result.error);
    assert.equal(result.status, 0, log);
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
