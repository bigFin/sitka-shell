import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { delimiter, dirname, join } from 'node:path';
import { pathToFileURL } from 'node:url';

const qt = process.env.QMLTESTRUNNER
    || (process.env.PATH || '').split(delimiter).map(p => join(p, 'qmltestrunner')).find(existsSync);
const renderPixels = process.env.SITKA_LIVING_GLASS_GL === '1';
const source = path => readFileSync(new URL(`../${path}`, import.meta.url), 'utf8');

test('drawer wiring keeps input bounds, shelf fallback, and opaque-control inks separate', () => {
    const drawers = source('modules/drawers/Drawers.qml');
    assert.equal([...drawers.matchAll(/WallpaperTextureHub\s*\{/g)].length, 1);
    assert.match(drawers, /model: panels.children/);
    assert.match(drawers, /launcherBg\.glassDemand \|\| dashboardPlate\.glassDemand/);
    assert.match(drawers, /launcherGlassSurface: launcherBg\.glassRendering/);
    assert.match(drawers, /dashboardGlassSurface: dashboardPlate\.glassRendering/);
    assert.match(drawers, /visible: Colours\.sunTopDrawer && !livingGlassShelf\.rendering/);
    assert.match(drawers, /sourceComponent: TopBar\s*\{[\s\S]+glassSurface: livingGlassShelf\.rendering/);
    assert.match(drawers, /dockEdges: Math\.round\(dashboardPlate\.height \* \(Window\.window\?\.devicePixelRatio \?\? 1\)\) > 0/);
    assert.match(source('modules/launcher/Content.qml'), /color: Colours\.instrumentTop \? Colours\.palette\.m3surfaceContainerLowest/);
    assert.match(source('modules/launcher/items/CalcItem.qml'), /return Colours\.palette\.m3error;[\s\S]*color: Colours\.palette\.m3onTertiary/);
    assert.match(source('modules/dashboard/Wrapper.qml'), /readonly property real compactHeight: 45/);
    assert.match(source('modules/dashboard/Content.qml'), /paperInk: Colours\.jade && root\.passiveTopFlash/);
});

test(`shared Living Glass plates${renderPixels ? ' and OpenGL pixels' : ' (Qt bindings)'}`, {
    skip: !renderPixels && !qt && 'run in nix develop for qmltestrunner',
}, t => {
    assert.ok(qt, 'qmltestrunner is required');
    const dir = mkdtempSync(join(tmpdir(), 'sitka-glass-plates-'));
    t.after(() => rmSync(dir, { recursive: true, force: true }));

    function write(path, text) {
        const full = join(dir, path);
        mkdirSync(dirname(full), { recursive: true });
        writeFileSync(full, text);
        return full;
    }
    function stage(path, destination = path) { write(destination, source(path)); }
    for (const file of ['WallpaperTextureHub', 'LivingGlassShelf', 'LivingGlassPlate', 'DrawerPlate', 'Buttress'])
        stage(`components/effects/${file}.qml`, `qs/components/effects/${file}.qml`);
    stage('utils/scripts/effectsDraft.mjs', 'qs/utils/scripts/effectsDraft.mjs');
    stage('modules/utilities/glassInk.mjs', 'modules/utilities/glassInk.mjs');
    for (const file of ['launcher/Background', 'launcher/IrisLauncherCase', 'dashboard/Background', 'dashboard/ActiveWindow'])
        stage(`modules/${file}.qml`);
    stage('tests/qt/tst_livingGlassPlates.qml');

    // Use the real drawer backgrounds, shoulders, and Iris case. Stand in for the
    // Quickshell wrapper geometry, theme service, and ordinary dither fill.
    write('qs/components/effects/qmldir', 'module qs.components.effects\n' +
        ['WallpaperTextureHub', 'LivingGlassShelf', 'LivingGlassPlate', 'DrawerPlate', 'Buttress', 'DitherSurface']
            .map(name => `${name} 1.0 ${name}.qml`).join('\n'));
    write('qs/components/effects/DitherSurface.qml', `import QtQuick
Item {
    property bool active: true
    property bool rendering: false
    property bool caseTexture
    property color color
    property real relief
    property vector4d cornerSizes
    property vector4d cornerStyles
    property int triangle
}`);
    write('qs/components/StyledRect.qml', `import QtQuick
Rectangle {
    property bool dithered
    property real ditherRelief
    property bool enableFillets: true
    property real filletSize
    property int filletStyle: 1
    readonly property real effectiveFilletSize: Math.min(filletSize, height / 2)
    property bool topLeftFillet
    property bool topRightFillet
    property bool bottomLeftFillet
    property bool bottomRightFillet
    property int topLeftFilletStyle
    property int topRightFilletStyle
    property int bottomLeftFilletStyle
    property int bottomRightFilletStyle
}`);
    for (const name of ['StyledText', 'MaterialIcon']) {
        write(`qs/components/${name}.qml`, 'import QtQuick\nText { property bool animate }');
    }
    write('qs/components/qmldir', 'module qs.components\nStyledRect 1.0 StyledRect.qml\nStyledText 1.0 StyledText.qml\nMaterialIcon 1.0 MaterialIcon.qml');
    const config = `pragma Singleton
import QtQuick
QtObject {
    property var border: ({ thickness: 4, showStroke: false })
    property var appearance: ({ enableFilletEffects: true, fillet: { large: 8 }, spacing: { small: 4 },
        font: { size: { smaller: 10 }, family: { mono: "monospace" } },
        anim: { durations: { large: 1, normal: 1 }, curves: { emphasized: [0, 0, 1, 1, 1, 1], standard: [0, 0, 1, 1, 1, 1] } } })
}`;
    for (const folder of ['config', 'qs/config']) {
        write(`${folder}/qmldir`, 'singleton Config 1.0 Config.qml');
        write(`${folder}/Config.qml`, config);
    }
    write('qs/services/qmldir', 'module qs.services\nsingleton Colours 1.0 Colours.qml\nsingleton ActiveWindowModel 1.0 ActiveWindowModel.qml');
    write('qs/services/ActiveWindowModel.qml', 'pragma Singleton\nimport QtQuick\nQtObject { property string className: "test"; property string title: "Test window" }');
    write('qs/services/Colours.qml', `pragma Singleton
import QtQuick
QtObject {
    property bool jade: true
    property bool light: false
    readonly property bool roseVellumActive: light
    readonly property bool instrumentTop: jade || roseVellumActive
    readonly property bool sunTopDrawer: true
    readonly property bool sunMaterial: true
    readonly property color instrumentLip: "#776655"
    readonly property color keyRim: "#124525"
    readonly property var transparency: ({ enabled: true })
    readonly property var tPalette: ({ m3surface: "#403020" })
    readonly property var palette: ({ m3shadow: "#000000", m3outline: "#645444", m3surfaceBright: "#554535", m3onSurface: "#eeeedd",
        m3onSurfaceVariant: "#ccccbb", m3primary: "#aacc77", m3secondary: "#ffbb99" })
}`);
    write('qs/utils/qmldir', 'module qs.utils\nsingleton Icons 1.0 Icons.qml');
    write('qs/utils/Icons.qml', 'pragma Singleton\nimport QtQuick\nQtObject { function getAppCategoryIcon(name, fallback) { return fallback; } }');
    write('modules/launcher/Wrapper.qml', 'import QtQuick\nItem { property real buttressSize: 8 }');
    write('modules/dashboard/Wrapper.qml', `import QtQuick
Item {
    property real buttressSize: 8
    property bool passiveTopFlash: false
    readonly property real compactHeight: 45
    readonly property real flashProgress: Math.min(1, height / compactHeight)
}`);

    function ppm(name, pixel) {
        const rgb = Buffer.alloc(320 * 180 * 3);
        for (let y = 0; y < 180; ++y) {
            for (let x = 0; x < 320; ++x)
                rgb.set(pixel(x, y), (320 * y + x) * 3);
        }
        return pathToFileURL(write(name, Buffer.concat([Buffer.from('P6\n320 180\n255\n'), rgb]))).href;
    }
    const testData = {
        underlay: ppm('underlay.ppm', () => [16, 40, 100]),
        blended: ppm('blended.ppm', x => x < 100 ? [16, 40, 100] : x < 220 ? [104, 60, 70] : [12, 128, 48]),
        quadrants: ppm('quadrants.ppm', (x, y) => [x < 160 ? 140 : 0, y < 120 ? 140 : 0, 20]),
    };
    for (const shader of ['shelf', 'plate']) {
        const shaderPath = join(dir, `${shader}.qsb`);
        testData[`${shader}Shader`] = pathToFileURL(shaderPath).href;
        if (!renderPixels) continue;
        assert.ok(process.env.DISPLAY, 'OpenGL pixel tests need a private Xvfb DISPLAY');
        const shaderSource = new URL(`../plugin/src/Sitka/shaders/living-glass-${shader}.frag`, import.meta.url);
        const result = spawnSync(process.env.QSB || 'qsb', ['--glsl', '100 es,120,150', '-o', shaderPath, shaderSource.pathname], { encoding: 'utf8' });
        assert.ifError(result.error);
        assert.equal(result.status, 0, result.stderr);
    }
    write('tests/qt/PlatesConfig.qml', `import QtQuick\nQtObject {
    readonly property bool renderPixels: ${renderPixels}
${Object.entries(testData).map(([name, value]) => `    readonly property url ${name}: ${JSON.stringify(value)}`).join('\n')}
}`);

    const env = {
        ...process.env, QT_QPA_PLATFORM: renderPixels ? 'xcb' : 'offscreen', QT_QPA_PLATFORMTHEME: 'generic',
        QT_QUICK_BACKEND: renderPixels ? 'rhi' : 'software', QSG_RHI_BACKEND: 'opengl', LIBGL_ALWAYS_SOFTWARE: '1',
        XDG_RUNTIME_DIR: dir, XDG_CACHE_HOME: dir, XDG_CONFIG_HOME: dir,
        DBUS_SYSTEM_BUS_ADDRESS: `unix:path=${join(dir, 'no-bus')}`, DBUS_SESSION_BUS_ADDRESS: `unix:path=${join(dir, 'no-bus')}`,
    };
    delete env.WAYLAND_DISPLAY;
    if (!renderPixels) delete env.DISPLAY;
    const result = spawnSync(qt, ['-import', dir, '-input', join(dir, 'tests/qt')], { env, encoding: 'utf8', timeout: renderPixels ? 60000 : 20000 });
    const log = result.stdout + result.stderr;
    assert.ok(!result.error, `${result.error}\n${log}`);
    assert.equal(result.status, 0, log);
    assert.doesNotMatch(log, /QWARN|ReferenceError|TypeError/, log);
    assert.match(log, /0 failed, 0 skipped/, log);
    for (const name of ['hubSharingAndRecovery', 'alphaUnderlay', 'launcherGeometryAndOutputAlignment', 'dashboardPassiveAndRetraction', 'lightAndDarkInk'])
        assert.match(log, new RegExp(`PASS\\s+: qmltestrunner::LivingGlassPlates::test_${name}\\(\\)`));
    t.diagnostic(log.match(/Totals: .*/)?.[0] ?? '');
});
