import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { delimiter, dirname, join } from 'node:path';
import { pathToFileURL } from 'node:url';

const qt = process.env.QMLTESTRUNNER
    || (process.env.PATH || '').split(delimiter).map(p => join(p, 'qmltestrunner')).find(existsSync);
const renderPixels = process.env.SITKA_LIVING_GLASS_GL === '1';
const source = path => readFileSync(new URL(`../${path}`, import.meta.url), 'utf8');

test('Wave B drawer wiring extends glass to popovers, OSD, and notifications while keeping session matte', () => {
    const drawers = source('modules/drawers/Drawers.qml');
    assert.equal([...drawers.matchAll(/WallpaperTextureHub\s*\{/g)].length, 1);
    assert.match(drawers, /visibilities\.audio \|\| visibilities\.trayOverflow/);
    assert.match(drawers, /panels\.osd\.visible && panels\.osd\.width > 0/);
    assert.match(drawers, /Notifs\.popups\.length > 0/);
    assert.match(drawers, /Backgrounds\s*\{[\s\S]*textureHub:\s*wallpaperHub[\s\S]*glassActive:\s*Effects\.livingGlassEnabled/);
    assert.match(drawers, /Panels\s*\{[\s\S]*textureHub:\s*wallpaperHub[\s\S]*glassActive:\s*Effects\.livingGlassEnabled/);

    const panels = source('modules/drawers/Panels.qml');
    assert.match(panels, /Notifications\.Wrapper\s*\{[\s\S]*originRoot:\s*root[\s\S]*textureHub:\s*root\.textureHub/);
    assert.match(panels, /Bar\.TrayOverflow\s*\{[\s\S]*surfaceOrigin:\s*trayPopover\.surfaceOrigin/);
    assert.match(panels, /Bar\.OutputPopover\s*\{[\s\S]*surfaceOrigin:\s*audioPopover\.surfaceOrigin/);

    const backgrounds = source('modules/drawers/Backgrounds.qml');
    assert.match(backgrounds, /Osd\.Background\s*\{[\s\S]*surfaceOrigin:\s*Qt\.point\(root\.x \+ x, root\.y \+ y\)/);

    const notif = source('modules/notifications/Notification.qml');
    assert.match(notif, /NotifActionButton\s*\{/);
    assert.match(notif, /dockEdge:\s*"none"/);
    assert.match(notif, /border\.width:\s*2[\s\S]*border\.color:\s*Colours\.palette\.m3error/);
    assert.match(notif, /GlassInk\.exposedInk/);
    assert.match(notif, /secondaryInk:\s*\(cardGlass\.rendering && isCritical && !Colours\.light\)\s*\?\s*primaryInk/);
    assert.doesNotMatch(notif, /component Action:/);

    const sessionDir = new URL('../modules/session/', import.meta.url);
    for (const file of readdirSync(sessionDir).filter(f => f.endsWith('.qml')))
        assert.doesNotMatch(source(`modules/session/${file}`), /LivingGlassPlate|LivingGlassShelf/, `${file} must remain matte`);
});

test(`Wave B Living Glass plates${renderPixels ? ' and OpenGL pixels' : ' (Qt bindings)'}`, {
    skip: !renderPixels && !qt && 'run in nix develop for qmltestrunner',
}, t => {
    assert.ok(qt, 'qmltestrunner is required');
    const dir = mkdtempSync(join(tmpdir(), 'sitka-glass-waveb-'));
    t.after(() => rmSync(dir, { recursive: true, force: true }));

    function write(path, text) {
        const full = join(dir, path);
        mkdirSync(dirname(full), { recursive: true });
        writeFileSync(full, text);
        return full;
    }
    function stage(path, destination = path) { write(destination, source(path)); }

    for (const file of ['WallpaperTextureHub', 'LivingGlassPlate', 'Buttress'])
        stage(`components/effects/${file}.qml`, `qs/components/effects/${file}.qml`);
    stage('utils/scripts/effectsDraft.mjs', 'qs/utils/scripts/effectsDraft.mjs');
    stage('utils/scripts/keyboardActivation.js', 'utils/scripts/keyboardActivation.js');
    stage('modules/utilities/glassInk.mjs', 'modules/utilities/glassInk.mjs');

    stage('modules/osd/Background.qml');
    stage('modules/bar/OutputPopover.qml');
    stage('modules/bar/TrayOverflow.qml');
    stage('modules/bar/popouts/Audio.qml');
    stage('modules/bar/popouts/TrayMenu.qml');
    stage('modules/notifications/NotifActionButton.qml');
    stage('modules/notifications/Notification.qml');
    stage('tests/qt/tst_livingGlassWaveB.qml');

    write('qs/components/effects/qmldir', 'module qs.components.effects\n' +
        ['WallpaperTextureHub', 'LivingGlassPlate', 'Buttress', 'DitherSurface']
            .map(name => `${name} 1.0 ${name}.qml`).join('\n'));
    write('qs/components/effects/DitherSurface.qml', `import QtQuick
Item {
    property bool active: true
    property bool rendering: false
    property bool composedFill: false
    property color color
    property real relief
    property int triangle
    property vector4d cornerSizes
    property vector4d cornerStyles
}`);
    stage('components/StyledRect.qml', 'qs/components/StyledRect.qml');
    write('qs/components/CornerPiece.qml', 'import QtQuick\nRectangle { property int filletStyle; property real filletSize; property int orientation }');
    write('qs/components/StyledClippingRect.qml', 'import QtQuick\nRectangle { clip: true; property bool dithered: true }');
    write('qs/components/StyledText.qml', 'import QtQuick\nText { property bool animate: false }');
    write('qs/components/MaterialIcon.qml', 'import QtQuick\nText { property bool animate: false; property real fill: 0 }');
    write('qs/components/Anim.qml', 'import QtQuick\nNumberAnimation { duration: 1 }');
    write('qs/components/CAnim.qml', 'import QtQuick\nColorAnimation { duration: 1 }');
    write('qs/components/ColouredIcon.qml', 'import QtQuick\nImage { property color colour }');
    write('qs/components/StateLayer.qml', `import QtQuick
MouseArea {
    property bool disabled: false
    property color color: "white"
    property real radius: 0
    anchors.fill: parent
    hoverEnabled: true
    function onClicked() {}
    onClicked: event => !disabled && onClicked(event)
}`);
    write('qs/components/qmldir', 'module qs.components\n' +
        ['StyledRect', 'CornerPiece', 'StyledClippingRect', 'StyledText', 'MaterialIcon', 'Anim', 'CAnim', 'ColouredIcon', 'StateLayer']
            .map(name => `${name} 1.0 ${name}.qml`).join('\n'));
    write('qs/components/controls/CustomMouseArea.qml', 'import QtQuick\nMouseArea {}');
    stage('components/controls/StyledSlider.qml', 'qs/components/controls/StyledSlider.qml');
    stage('components/controls/StyledRadioButton.qml', 'qs/components/controls/StyledRadioButton.qml');
    write('qs/components/controls/qmldir', 'module qs.components.controls\nCustomMouseArea 1.0 CustomMouseArea.qml\nStyledSlider 1.0 StyledSlider.qml\nStyledRadioButton 1.0 StyledRadioButton.qml');

    const config = `pragma Singleton
import QtQuick
QtObject {
    property var border: ({ thickness: 4, showStroke: false, rounding: 8 })
    property var general: ({ apps: { audio: [] } })
    property var bar: ({ sizes: { trayMenuWidth: 200 } })
    property var notifs: ({ sizes: { width: 280, image: 36, badge: 16 }, clearThreshold: 0.4, expandThreshold: 20, actionOnClick: false })
    property var appearance: ({
        enableFilletEffects: false,
        filletStyle: -1,
        fillet: { normal: 6, large: 10 },
        padding: { smaller: 2, small: 4, normal: 8, large: 12, larger: 14 },
        spacing: { smaller: 4, small: 6, normal: 8 },
        rounding: { small: 4, normal: 8, large: 12, full: 99 },
        font: { size: { small: 9, smaller: 10, normal: 11, large: 14 }, family: { sans: "sans-serif", mono: "monospace", material: "sans-serif" } },
        anim: {
            durations: { normal: 1, expressiveDefaultSpatial: 1 },
            curves: { standard: [0, 0, 1, 1, 1, 1], emphasizedDecel: [0, 0, 1, 1, 1, 1], expressiveDefaultSpatial: [0, 0, 1, 1, 1, 1] }
        }
    })
}`;
    for (const folder of ['config', 'qs/config']) {
        write(`${folder}/qmldir`, 'singleton Config 1.0 Config.qml');
        write(`${folder}/Config.qml`, config);
    }

    write('qs/services/qmldir', 'module qs.services\n' +
        ['Colours', 'Audio', 'Notifs', 'WMDetector'].map(name => `singleton ${name} 1.0 ${name}.qml`).join('\n'));
    write('qs/services/Colours.qml', `pragma Singleton
import QtQuick
QtObject {
    property bool jade: true
    property bool light: false
    readonly property bool roseVellumActive: light
    readonly property color interactionInk: light ? "#25211f" : "#D5BB84"
    readonly property var transparency: ({ enabled: true })
    readonly property var tPalette: ({
        m3surface: light ? "#f7f0de" : "#111c18",
        m3surfaceContainer: light ? "#eee4d1" : "#23372B",
        m3surfaceContainerHigh: light ? "#e9ddcb" : "#32473B",
        m3surfaceContainerHighest: light ? "#e0d1c1" : "#53685B"
    })
    readonly property var palette: ({
        m3shadow: "#000000",
        m3outline: light ? "#574941" : "#A2AF87",
        m3outlineVariant: light ? "#a79689" : "#76846B",
        m3surfaceBright: light ? "#fff9eb" : "#32473B",
        m3surfaceContainerHigh: light ? "#e9ddcb" : "#32473B",
        m3onSurface: light ? "#25211f" : "#D6D5BC",
        m3onSurfaceVariant: light ? "#534640" : "#C1C497",
        m3primary: light ? "#25211f" : "#8AB994",
        m3primaryContainer: light ? "#e7cdd0" : "#23372B",
        m3onPrimaryContainer: light ? "#25211f" : "#D6D5BC",
        m3secondary: light ? "#63474d" : "#A2AF87",
        m3onSecondary: light ? "#fff9eb" : "#090f0d",
        m3secondaryContainer: light ? "#e5d6cc" : "#384630",
        m3onSecondaryContainer: light ? "#25211f" : "#D6D5BC",
        m3error: light ? "#862b29" : "#db9f9c",
        m3onError: light ? "#fff9eb" : "#090f0d",
        m3errorContainer: light ? "#f1d1c7" : "#513925",
        m3onErrorContainer: light ? "#672725" : "#F7E8B2"
    })
}`);
    write('qs/services/Audio.qml', `pragma Singleton
import QtQuick
QtObject {
    property var sink: ({ id: 1, name: "speakers", description: "Speakers", ready: true, audio: ({ muted: false }) })
    property var sinks: [sink, ({ id: 2, name: "hdmi", description: "HDMI", ready: false, audio: null })]
    property var sources: []
    property var source: null
    property bool muted: false
    property real volume: 0.6
    function setAudioSink(s) { sink = s; }
    function setAudioSource(s) { source = s; }
    function setVolume(v) { volume = v; }
    function incrementVolume() { volume = Math.min(1, volume + 0.05); }
    function decrementVolume() { volume = Math.max(0, volume - 0.05); }
}`);
    write('qs/services/Notifs.qml', 'pragma Singleton\nimport QtQuick\nQtObject { property var popups: []; component Notif: QtObject { property string appName: ""; property string summary: ""; property string body: ""; property string timeStr: ""; property string image: ""; property string appIcon: ""; property int urgency: 1; property var actions: []; property var notification: QtObject { signal dismissed(); function dismiss() { dismissed(); } }; property var timer: QtObject { function stop() {} function start() {} } } }');
    write('qs/services/WMDetector.qml', 'pragma Singleton\nimport QtQuick\nQtObject { readonly property bool isHyprland: false }');
    write('qs/utils/qmldir', 'module qs.utils\nsingleton Icons 1.0 Icons.qml');
    write('qs/utils/Icons.qml', 'pragma Singleton\nimport QtQuick\nQtObject { function getNotifIcon(s, u) { return "notifications"; } }');
    write('modules/osd/Wrapper.qml', 'import QtQuick\nItem { property real buttressSize: 10 }');

    // Minimal Quickshell stubs for TrayOverflow, TrayMenu, Notification
    write('Quickshell/qmldir', 'module Quickshell\nQsMenuHandle 1.0 QsMenuHandle.qml\nQsMenuOpener 1.0 QsMenuOpener.qml\nRetainableLock 1.0 RetainableLock.qml\nsingleton Quickshell 1.0 Quickshell.qml\nsingleton QsWindow 1.0 QsWindow.qml\n');
    write('Quickshell/QsMenuHandle.qml', 'import QtQuick\nQtObject { property var items: []; property string text: ""; property string icon: ""; property bool enabled: true; property bool isSeparator: false; readonly property bool hasChildren: items.length > 0; signal triggered() }');
    write('Quickshell/QsMenuOpener.qml', 'import QtQuick\nQtObject { required property QsMenuHandle menu; readonly property var children: menu.items }');
    write('Quickshell/RetainableLock.qml', 'import QtQuick\nQtObject { property var object; property bool locked: false }');
    write('Quickshell/Quickshell.qml', 'pragma Singleton\nimport QtQuick\nQtObject { function iconPath(name) { return ""; } function execDetached(cmd) {} }');
    write('Quickshell/QsWindow.qml', 'pragma Singleton\nimport QtQuick\nQtObject { readonly property var window: null }');
    write('Quickshell/Widgets/qmldir', 'module Quickshell.Widgets\nIconImage 1.0 IconImage.qml\nClippingRectangle 1.0 ClippingRectangle.qml\n');
    write('Quickshell/Widgets/IconImage.qml', 'import QtQuick\nImage { property int implicitSize: 16 }');
    write('Quickshell/Widgets/ClippingRectangle.qml', 'import QtQuick\nRectangle { clip: true }');
    write('Quickshell/Hyprland/qmldir', 'module Quickshell.Hyprland\nHyprlandFocusGrab 1.0 HyprlandFocusGrab.qml\n');
    write('Quickshell/Hyprland/HyprlandFocusGrab.qml', 'import QtQuick\nQtObject { property bool active: false; property var windows: []; signal cleared() }');
    write('Quickshell/Services/Pipewire/qmldir', 'module Quickshell.Services.Pipewire\nsingleton PwObjectTracker 1.0 PwObjectTracker.qml\n');
    write('Quickshell/Services/Pipewire/PwObjectTracker.qml', 'pragma Singleton\nimport QtQuick\nQtObject {}');
    write('Quickshell/Services/Notifications/qmldir', 'module Quickshell.Services.Notifications\nNotificationUrgency 1.0 NotificationUrgency.qml\n');
    write('Quickshell/Services/Notifications/NotificationUrgency.qml', 'import QtQuick\nQtObject { enum Urgency { Low = 0, Normal = 1, Critical = 2 } }');
    write('Quickshell/Services/SystemTray/qmldir', 'module Quickshell.Services.SystemTray\nsingleton SystemTray 1.0 SystemTray.qml\nSystemTrayItem 1.0 SystemTrayItem.qml\n');
    write('Quickshell/Services/SystemTray/SystemTray.qml', 'pragma Singleton\nimport QtQuick\nQtObject { property var items: QtObject { property var values: [] } }');
    write('Quickshell/Services/SystemTray/SystemTrayItem.qml', 'import QtQuick\nQtObject { property string title: ""; property string tooltipTitle: ""; property string icon: ""; property bool hasMenu: false; property bool onlyMenu: false; property var menu: null; function activate() {} function secondaryActivate() {} }');

    function ppm(name, pixel) {
        const rgb = Buffer.alloc(360 * 240 * 3);
        for (let y = 0; y < 240; ++y) {
            for (let x = 0; x < 360; ++x)
                rgb.set(pixel(x, y), (360 * y + x) * 3);
        }
        return pathToFileURL(write(name, Buffer.concat([Buffer.from('P6\n360 240\n255\n'), rgb]))).href;
    }
    const testData = {
        underlay: ppm('underlay.ppm', () => [16, 40, 100]),
        quadrants: ppm('quadrants.ppm', (x, y) => [x < 180 ? 150 : 10, y < 120 ? 150 : 10, 25]),
    };
    const shaderPath = join(dir, 'plate.qsb');
    testData.plateShader = pathToFileURL(shaderPath).href;
    if (renderPixels) {
        assert.ok(process.env.DISPLAY, 'OpenGL pixel tests need a private Xvfb DISPLAY');
        const shaderSource = new URL('../plugin/src/Sitka/shaders/living-glass-plate.frag', import.meta.url);
        const qsbRes = spawnSync(process.env.QSB || 'qsb', ['--glsl', '100 es,120,150', '-o', shaderPath, shaderSource.pathname], { encoding: 'utf8' });
        assert.ifError(qsbRes.error);
        assert.equal(qsbRes.status, 0, qsbRes.stderr);
    }
    write('tests/qt/WaveBConfig.qml', `import QtQuick\nQtObject {
    readonly property bool renderPixels: ${renderPixels}
    readonly property url underlay: ${JSON.stringify(testData.underlay)}
    readonly property url quadrants: ${JSON.stringify(testData.quadrants)}
    readonly property url plateShader: ${JSON.stringify(testData.plateShader)}
}`);

    const env = {
        ...process.env,
        QT_QPA_PLATFORM: renderPixels ? 'xcb' : 'offscreen',
        QT_QPA_PLATFORMTHEME: 'generic',
        QT_QUICK_BACKEND: renderPixels ? 'rhi' : 'software',
        QSG_RHI_BACKEND: 'opengl',
        LIBGL_ALWAYS_SOFTWARE: '1',
        XDG_RUNTIME_DIR: dir, XDG_CACHE_HOME: dir, XDG_CONFIG_HOME: dir,
        DBUS_SYSTEM_BUS_ADDRESS: `unix:path=${join(dir, 'no-bus')}`,
        DBUS_SESSION_BUS_ADDRESS: `unix:path=${join(dir, 'no-bus')}`,
    };
    delete env.WAYLAND_DISPLAY;
    if (!renderPixels) delete env.DISPLAY;
    const result = spawnSync(qt, ['-import', dir, '-input', join(dir, 'tests/qt')], { env, encoding: 'utf8', timeout: renderPixels ? 60000 : 25000 });
    const log = result.stdout + result.stderr;
    assert.ok(!result.error, `${result.error}\n${log}`);
    assert.equal(result.status, 0, log);
    assert.doesNotMatch(log, /QWARN|ReferenceError|TypeError/, log);
    assert.match(log, /0 failed, 0 skipped/, log);
    for (const name of ['rightDockGeometryAndPixels', 'osdOuterCase', 'popoverGlassAndContrast', 'notificationGlassCriticalAndInk'])
        assert.match(log, new RegExp(`PASS\\s+: qmltestrunner::LivingGlassWaveB::test_${name}\\(\\)`));
    t.diagnostic(log.match(/Totals: .*/)?.[0] ?? '');
});
