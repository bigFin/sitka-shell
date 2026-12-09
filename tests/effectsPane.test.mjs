import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { delimiter, dirname, join } from 'node:path';
import { tmpdir } from 'node:os';

const qt = process.env.QMLTESTRUNNER
    || (process.env.PATH || '').split(delimiter).map(p => join(p, 'qmltestrunner')).find(existsSync);

test('Appearance -> Effects pane: live preview draft, advanced sliders, Reset/Cancel/Apply, Off fallback', {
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
    write('components/effects/LivingGlassShelf.qml', read('components/effects/LivingGlassShelf.qml'));
    write('modules/controlcenter/EffectsPane.qml', read('modules/controlcenter/EffectsPane.qml')
        .replace(/^import (?:qs\.\S+|"\.\.\/\.\.\/config")\n/gm, '')
        .replace('import QtQuick\n', 'import QtQuick\nimport Fixture\nimport "../../components/effects"\n'));

    const types = {
        StyledRect: 'Rectangle { property bool enableFillets; property bool dithered }',
        StyledText: 'Text {}',
        StyledFlickable: 'Flickable {}',
        StateLayer: 'MouseArea { property bool disabled; property color color; property real radius; function onClicked() {} anchors.fill: parent; enabled: !disabled; onClicked: event => !disabled && onClicked(event) }',
        MaterialIcon: 'Item { property string text; property color color; property font font; implicitWidth: 16; implicitHeight: 16 }',
    };

    const singletons = {
        Config: `QtObject { property var appearance: ({
            padding: { small: 4, normal: 8, large: 12 }, spacing: { small: 6, normal: 10, large: 16 },
            rounding: { small: 4, normal: 8, large: 12, full: 24 },
            font: { family: { sans: "sans-serif", mono: "monospace" }, size: { small: 11, smaller: 12, normal: 13, large: 16 } }
        }) }`,
        Colours: `QtObject {
            readonly property bool light: false; readonly property color interactionInk: "#D5BB84"
            readonly property var palette: ({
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

    const env = {
        ...process.env,
        QT_QPA_PLATFORM: 'offscreen', QT_QPA_PLATFORMTHEME: 'generic',
        QT_QUICK_BACKEND: 'software', QT_QUICK_CONTROLS_STYLE: 'Basic', XDG_RUNTIME_DIR: dir,
    };
    delete env.DISPLAY;
    delete env.WAYLAND_DISPLAY;

    const result = spawnSync(qt, ['-import', dir, '-input', join(dir, 'tst_effectsPane.qml')], {
        encoding: 'utf8', timeout: 20000, env,
    });
    const log = (result.stdout || '') + (result.stderr || '');
    assert.ifError(result.error);
    assert.equal(result.status, 0, log);
    assert.doesNotMatch(log, /QWARN|ReferenceError|TypeError|Unable to assign/);
    assert.match(log, /0 failed, 0 skipped/);
    t.diagnostic(log.trim());
});
