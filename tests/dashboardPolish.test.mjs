import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { delimiter, dirname, join } from 'node:path';

const qt = process.env.QMLTESTRUNNER || (process.env.PATH || '').split(delimiter)
    .map(path => join(path, 'qmltestrunner')).find(existsSync);
const source = path => readFileSync(new URL(`../${path}`, import.meta.url), 'utf8');

test('dashboard media lifecycle and footer geometry in offscreen Qt', {
    skip: !qt && 'run in nix develop for qmltestrunner',
}, t => {
    const dir = mkdtempSync(join(tmpdir(), 'sitka-dashboard-polish-'));
    t.after(() => rmSync(dir, { recursive: true, force: true }));

    function write(path, text) {
        const file = join(dir, path);
        mkdirSync(dirname(file), { recursive: true });
        writeFileSync(file, text);
        return file;
    }
    function stage(path, target = path, ids = []) {
        let qml = source(path);
        for (const id of ids) {
            const binding = new RegExp(`^( +)id: ${id}$`, 'm');
            assert.match(qml, binding);
            qml = qml.replace(binding, `$&\n$1objectName: "${id}"`);
        }
        write(target, qml);
    }
    function module(path, types, singletons = []) {
        write(`${path}/qmldir`, `module ${path.replaceAll('/', '.')}\n` +
            [...types.map(name => `${name} 1.0 ${name}.qml`),
                ...singletons.map(name => `singleton ${name} 1.0 ${name}.qml`)].join('\n') + '\n');
    }
    function singleton(path, body) {
        write(path, `pragma Singleton\nimport QtQuick\nQtObject { ${body} }`);
    }

    // Load the actual dashboard, action buttons, text animations and spruce.
    // Only replace external services, surfaces and the unrelated dashboard panes.
    stage('modules/dashboard/dash/Media.qml', undefined, ['cover', 'controls', 'mediaDecoration']);
    stage('modules/dashboard/Content.qml', undefined, ['activeWindow', 'windowActions']);
    stage('modules/dashboard/ActiveWindow.qml');
    stage('modules/utilities/glassInk.mjs');
    for (const type of ['AppearanceConfig', 'DashboardConfig']) stage(`config/${type}.qml`);
    write('config/qmldir', 'singleton Config 1.0 Config.qml\n');
    write('config/Config.qml', `pragma Singleton
import QtQuick
QtObject {
    property AppearanceConfig appearance: AppearanceConfig {}
    property DashboardConfig dashboard: DashboardConfig {}
    property var paths: ({ mediaGif: '', mediaGifDir: '', decorationCycleSeconds: 0 })
    property var bar: ({ layout: 'top' })
    property int fixturePaneWidth: 840
}`);
    const components = ['Anim', 'CAnim', 'MaterialIcon', 'StateLayer', 'StyledText'];
    module('qs/components', [...components, 'StyledClippingRect', 'StyledRect']);
    for (const type of components) stage(`components/${type}.qml`, `qs/components/${type}.qml`);
    // Those components normally reach the same Config through a relative import.
    write('qs/config/qmldir', 'singleton Config 1.0 ../../config/Config.qml\n');
    write('qs/components/StyledClippingRect.qml', 'import QtQuick\nRectangle { clip: true; property bool dithered }');
    write('qs/components/StyledRect.qml', `import QtQuick
Rectangle { property bool dithered; property real ditherRelief; property bool enableFillets }`);
    module('qs/components/misc', ['Unused']);
    write('qs/components/misc/Unused.qml', 'import QtQuick\nQtObject {}');
    module('qs/components/effects', ['SitkaTree']);
    stage('components/effects/SitkaTree.qml', 'qs/components/effects/SitkaTree.qml');
    module('qs/components/images', ['CyclingImage']);
    write('qs/components/images/CyclingImage.qml', `import QtQuick
Image { property bool active; property url fallbackSource; property string dir; property int cycleSeconds; source: fallbackSource }`);
    for (const [namespace, type] of [['widgets', 'WindowDecorations'], ['controls', 'StyledRadialButton']]) {
        module(`qs/components/${namespace}`, [type]);
        stage(`components/${namespace}/${type}.qml`, `qs/components/${namespace}/${type}.qml`);
    }
    module('Quickshell', ['PersistentProperties']);
    write('Quickshell/PersistentProperties.qml', 'import QtQuick\nQtObject { property bool dashboard: true; property int currentTab: 0 }');
    module('Quickshell/Io', ['JsonObject']);
    write('Quickshell/Io/JsonObject.qml', 'import QtQuick\nQtObject {}');
    module('Quickshell/Widgets', ['ClippingRectangle']);
    write('Quickshell/Widgets/ClippingRectangle.qml', 'import QtQuick\nRectangle { clip: true }');
    module('qs/utils', [], ['Icons', 'Paths']);
    singleton('qs/utils/Icons.qml', 'function getAppCategoryIcon(name, fallback) { return fallback; }');
    singleton('qs/utils/Paths.qml', 'function absolutePath(path) { return path; }');
    module('qs/services', [], ['ActiveWindowModel', 'Colours', 'Players', 'WMService']);
    singleton('qs/services/Players.qml', 'property QtObject active: null');
    singleton('qs/services/ActiveWindowModel.qml', `property string className: 'editor'
        property string title: 'Short'
        property string idString: '1'
        property var window: ({ id: 1 })`);
    singleton('qs/services/WMService.qml', 'readonly property bool isNiri: true');
    singleton('qs/services/Colours.qml', `property bool light: false
        property bool jade: false
        property bool sunTopDrawer: false
        property bool roseVellumActive: false
        property color interactionInk: '#123456'
        property var tPalette: palette
        property var palette: ({ ${['surface', 'surfaceContainerHigh', 'surfaceContainerLow', 'onSurface',
            'onSurfaceVariant', 'primary', 'secondary', 'outline', 'tertiary', 'primaryContainer',
            'secondaryContainer', 'onSecondaryContainer', 'tertiaryContainer', 'outlineVariant']
            .map(name => `m3${name}: '#456789'`).join(', ')} })`);
    for (const pane of ['Media', 'Performance', 'NiriThing', 'CodingUsage']) {
        write(`modules/dashboard/${pane}.qml`, `import QtQuick
import "../../config"
Item {
    property var visibilities; property bool active
    property real availableWidth; property real availableHeight
    implicitWidth: Config.fixturePaneWidth
    implicitHeight: 350
}`);
    }
    write('modules/dashboard/Dash.qml', `import QtQuick
import "../../config"
Item {
    property var visibilities; property var state; property bool systemUsageActive
    implicitWidth: Config.fixturePaneWidth; implicitHeight: 350
}`);
    write('modules/dashboard/Tabs.qml', `import QtQuick
Item { property real nonAnimWidth; property var state; property int count: 5; implicitHeight: 16 }`);
    write('art.ppm', 'P3\n2 2\n255\n255 0 0  0 255 0\n0 0 255  255 255 255\n');

    const fixture = write('tst_dashboardPolish.qml', `import QtQuick
import QtTest
import Quickshell
import qs.services
import "config"
import "modules/dashboard" as Dashboard
import "modules/dashboard/dash" as Dash

TestCase {
    id: testCase
    name: "DashboardPolish"
    when: windowShown
    visible: true
    width: 950; height: 500

    Item { width: panel.implicitWidth; height: 390; x: 10
        Dash.Media { id: panel; width: implicitWidth }
    }
    Dashboard.Content {
        id: dashboard
        y: 10
        visible: !panel.parent.visible
        expanded: true; passiveTopFlash: false; pinned: false; usageTab: 4
        availableWidth: testCase.width; availableHeight: testCase.height
        state: PersistentProperties {}
        visibilities: PersistentProperties {}
    }
    QtObject {
        id: player
        property var trackTitle
        property var trackAlbum
        property var trackArtist
        property url trackArtUrl
        property bool canGoPrevious: true
        property bool canGoNext: true
        property bool canTogglePlaying: true
        property bool isPlaying: false
    }
    function descendants(item) {
        let all = []
        for (const child of item.children) all.push(child, ...descendants(child))
        return all
    }
    function metadata() {
        const cover = findChild(panel, 'cover'), controls = findChild(panel, 'controls')
        return descendants(panel).filter(child => child.visible && child.opacity > 0 && child.text &&
            child.mapToItem(panel, 0, 0).y >= cover.y + cover.height &&
            child.mapToItem(panel, 0, 0).y < controls.y).map(child => child.text)
    }
    function bounds(item) { return [item.x, item.y, item.width, item.height] }
    function mediaGeometry() {
        return [panel.implicitWidth, ...bounds(panel), ...['cover', 'controls', 'mediaDecoration']
            .map(name => bounds(findChild(panel, name)))]
    }
    function controlsEnabled(enabled) {
        const controls = Array.from(findChild(panel, 'controls').children).filter(child => 'canUse' in child)
        compare(controls.length, 3)
        for (const control of controls) {
            compare(control.canUse, enabled)
            const hitArea = descendants(control).find(item => item instanceof MouseArea)
            compare(hitArea.enabled, enabled)
        }
    }

    function test_mediaLifecycle() {
        panel.parent.visible = true
        const decoration = findChild(panel, 'mediaDecoration')
        const treeLoader = Array.from(decoration.children).find(child => child instanceof Loader)
        const tree = treeLoader.item
        const image = descendants(findChild(panel, 'cover')).find(child => child instanceof Image)
        tryCompare(tree, 'ready', true)
        verify(tree.visible && decoration.height > 0)
        const idle = mediaGeometry()
        compare(panel.implicitWidth, Config.dashboard.sizes.mediaWidth)
        compare(panel.height, panel.parent.height)
        console.log('media geometry:', JSON.stringify(idle))
        compare(metadata(), ['No media'])
        controlsEnabled(false)
        compare(image.status, Image.Null)

        // Players may initially announce themselves before sending metadata.
        Players.active = player
        tryVerify(() => JSON.stringify(metadata()) === JSON.stringify(['Unknown title', 'Unknown album', 'Unknown artist']),
            2000, 'startup should not display the idle label: ' + metadata())
        controlsEnabled(true)
        compare(mediaGeometry(), idle)

        player.trackTitle = 'Track'; player.trackAlbum = 'Record'; player.trackArtist = 'Artist'
        player.trackArtUrl = Qt.resolvedUrl('art.ppm')
        tryVerify(() => metadata().join('|') === 'Track|Record|Artist')
        tryCompare(image, 'status', Image.Ready)
        compare(mediaGeometry(), idle)

        player.trackAlbum = ''; player.trackArtist = null
        tryVerify(() => metadata().join('|') === 'Track|Unknown album|Unknown artist')
        compare(mediaGeometry(), idle)

        // Disconnect while the text behavior is animating another update.
        player.trackTitle = 'Another track'
        Players.active = null
        compare(metadata(), ['No media'])
        controlsEnabled(false)
        compare(mediaGeometry(), idle)
        tryCompare(image, 'status', Image.Null)
        wait(Config.appearance.anim.durations.normal + 20)
        compare(metadata(), ['No media'])
        compare(mediaGeometry(), idle)
        compare(treeLoader.item, tree)

        // Reopening the player should show its new metadata, not a stale animation target.
        player.trackTitle = 'Reconnected'; player.trackAlbum = 'New record'; player.trackArtist = 'New artist'
        Players.active = player
        tryVerify(() => metadata().join('|') === 'Reconnected|New record|New artist')
        compare(mediaGeometry(), idle)
        Players.active = null
        compare(metadata(), ['No media'])
    }

    function test_footerTitle() {
        panel.parent.visible = false
        const title = findChild(dashboard, 'activeWindow'), actions = findChild(dashboard, 'windowActions')
        function actionPositions() {
            return Array.from(actions.children).filter(item => item.visible && item.width > 0).map(item => {
                const p = item.mapToItem(dashboard, 0, 0)
                return [p.x, p.y, item.width, item.height]
            })
        }
        function visibleText() {
            return descendants(title).filter(item => item.visible && item.opacity > 0 && item.text)
        }
        const longTitle = 'Long focused document title '.repeat(12)
        for (const width of [840, 440]) {
            Config.fixturePaneWidth = width
            ActiveWindowModel.title = 'Short'
            tryCompare(dashboard, 'width', width + 2 * Config.appearance.padding.large)
            tryVerify(() => visibleText().some(item => item.text === 'Short'))
            const before = actionPositions()
            compare(before.length, 3)
            let stationary = true, inside = true
            for (const value of [longTitle, 'Short']) {
                ActiveWindowModel.title = value
                for (let elapsed = 0; elapsed <= Config.appearance.anim.durations.large + 40; elapsed += 16) {
                    wait(16)
                    stationary = stationary && JSON.stringify(actionPositions()) === JSON.stringify(before)
                    inside = inside && actions.mapToItem(dashboard, actions.width, 0).x <= dashboard.width
                }
                console.log('footer width/title length:', width, value.length, 'actions:', JSON.stringify(before),
                    '->', JSON.stringify(actionPositions()), 'title:', visibleText().map(item => item.text).join(' '))
                verify(inside, 'the footer actions moved out of the dashboard')
                verify(stationary, 'the footer actions moved as the title changed')
                if (value === longTitle) {
                    verify(visibleText().some(item => item.text.startsWith('Long focused') && item.text.endsWith('…')),
                        'show a right-elided window title')
                } else {
                    verify(visibleText().some(item => item.text === 'Short'), 'recover the short title')
                }
                const actionLeft = actions.mapToItem(dashboard, 0, 0).x
                for (const item of visibleText())
                    verify(item.mapToItem(dashboard, item.width, 0).x <= actionLeft, 'title must not overlap actions')
            }
        }
        panel.parent.visible = true
    }
}`);

    const env = { ...process.env, QT_QPA_PLATFORM: 'offscreen', QT_QPA_PLATFORMTHEME: 'generic',
        QT_STYLE_OVERRIDE: 'Fusion', QT_QUICK_BACKEND: 'software' };
    delete env.DISPLAY;
    delete env.WAYLAND_DISPLAY;
    const run = spawnSync(qt, ['-import', dir, '-input', fixture], { env, encoding: 'utf8', timeout: 15000 });
    const log = run.stdout + run.stderr;
    assert.ifError(run.error);
    assert.equal(run.status, 0, log);
    assert.match(log, /PASS\s+: qmltestrunner::DashboardPolish::test_mediaLifecycle\(\)/);
    assert.match(log, /PASS\s+: qmltestrunner::DashboardPolish::test_footerTitle\(\)/);
    for (const line of log.split('\n').filter(line => line.includes('QDEBUG'))) t.diagnostic(line);
});
