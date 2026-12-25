import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

// Exercise the shipped layout and instruments with isolated shell backends.
export function stageTopBar(dir, { liveUsage = false } = {}) {
    const read = name => readFileSync(new URL('../../' + name, import.meta.url), 'utf8');
    const write = (name, text) => writeFileSync(join(dir, name), text.replaceAll('../../utils/scripts/', ''));
    write('TopBar.qml', read('modules/bar/TopBar.qml').replace(/^import (qs\.\S+|"\.\.\/\.\.\/config"|Quickshell|Quickshell\.Widgets|Quickshell\.Services\.(UPower|SystemTray))$/gm,
        line => liveUsage && line === 'import qs.services' ? line : '')
        .replace('../utilities/glassInk.mjs', 'glassInk.mjs').replace(/required property (ShellScreen|PersistentProperties) /g, 'required property var '));
    write('glassInk.mjs', read('modules/utilities/glassInk.mjs'));

    write('LoadReadings.qml', read('modules/bar/LoadReadings.qml').replace(/^import qs\.\S+$/gm, ''));
    write('effectsDraft.mjs', read('utils/scripts/effectsDraft.mjs'));
    write('VfdWell.qml', read('components/effects/VfdWell.qml').replace(/^import qs\.\S+$/gm, ''));
    write('dashboardData.js', read('utils/scripts/dashboardData.js'));
    write('InlineVolume.qml', read('modules/bar/InlineVolume.qml').replace(/^import qs\.services$/gm, ''));

    for (const type of ['TopBarKey', 'OptionalBarKey', 'QuickSettingsKey'])
        write(`${type}.qml`, read(`modules/bar/${type}.qml`).replace(/^import (qs\.\S+|"\.\.\/\.\.\/config")$/gm, ''));
    write('quotaReadings.js', read('utils/scripts/quotaReadings.js'));
    write('quotaReports.js', read('utils/scripts/quotaReports.js'));
    write('QuotaTracks.qml', read('modules/bar/QuotaTracks.qml').replace(/^import (qs\.\S+|"\.\.\/\.\.\/config")$/gm, line => liveUsage && line === 'import qs.services' ? line : ''));
    for (const type of ['QuotaKey', 'QuotaKeyMark']) write(`${type}.qml`, read(`modules/bar/${type}.qml`).replace(/^import (qs\.\S+|"\.\.\/\.\.\/config")$/gm,
        line => liveUsage && line === 'import qs.services' ? line : ''));
    write('QuotaIcon.qml', read('components/QuotaIcon.qml'));
    for (const type of ['WeeklyDial', 'BatteryGauge', 'SpeakerMark']) write(`${type}.qml`, read(`modules/bar/${type}.qml`));
    write('BarConfig.qml', read('config/BarConfig.qml').replace('import Quickshell.Io', 'import QtQuick').replaceAll('JsonObject', 'QtObject'));
    write('StyledText.qml', 'import QtQuick\nText {}');
    write('MaterialIcon.qml', 'import QtQuick\nText {}');
    write('IconImage.qml', 'import QtQuick\nImage { property int implicitSize; width:implicitSize; height:implicitSize }');
    write('StyledRect.qml', 'import QtQuick\nRectangle { property bool enableFillets; property bool dithered: true; property real ditherRelief }');
    const doubles = {
        Paths: 'property string config: ""',

        SystemTray: 'property QtObject items: QtObject { property var values: [] }',
        SysInfo: 'property string osLogo; property bool isDefaultLogo: true',
        Audio: `property var sink: null; property bool muted; property real volume
            function setVolume(v) { volume = v; muted = false }
            function decrementVolume() { setVolume(volume - 0.1) }
            function incrementVolume() { setVolume(volume + 0.1) }`,
        Probe: 'property int deviceStarts: 0',
        Papertoy: 'property string mode: "off"; readonly property bool wallpaperRequested: mode === "on"; function toggle() { mode = wallpaperRequested ? "off" : "on" }',
        UPower: `Component.onCompleted: Probe.deviceStarts++; property bool onBattery: true; property QtObject displayDevice: QtObject { property bool ready; property bool isLaptopBattery; property bool isPresent; property int state; property real percentage; property real changeRate }`,
        UPowerDeviceState: 'enum State { Unknown, Charging, Discharging, Empty, FullyCharged, PendingCharge, PendingDischarge }',
        Config: 'property var dashboard: ({enabled:true}); property BarConfig bar: BarConfig {}; property var launcher: ({enabled:true}); property QtObject services: QtObject { property bool useTwelveHourClock; property QtObject agentUsage: QtObject { property bool showCodex: true; property bool showClaude: true; property bool showAntigravity: true } }; property var appearance: ({font:{family:{mono:"monospace"}}})',
        Colours: 'property bool light; property bool instrumentTop; property bool jade; property QtObject transparency: QtObject { property bool enabled }; property color instrumentLip; property color keyEnamel; property color keyRim; readonly property color interactionInk: palette.m3primary; readonly property color quotaWarning: palette.m3error; property var palette: ({m3onSurface:light ? "#5c6a72" : "white",m3onSurfaceVariant:light ? "#d3c2c9" : "silver",m3error:"salmon",m3primary:"green",m3onPrimary:"black",m3outline:"gray",m3surfaceContainerHigh:"gray",m3surfaceContainerHighest:"silver",m3secondaryContainer:"#384630"}); property var tPalette: ({m3surface:"black",m3surfaceContainer:"gray"})',
        WMService: `property bool isNiri: true; property string clicked
            function switchToWorkspace(target) { clicked = target }`,
        WorkspaceModel: 'property int count: 3; function getWorkspacesForOutput(name) { return Array.from({length:count}, (_,i) => ({id:i+8, name:"", is_active:i===0})) }',
        Time: 'property date date: new Date(); function format(fmt) { return fmt.includes("ddd") ? "Mon, Jan 2" : "12:00" }',
        Effects: 'property string vfdPreset: "off"; property var vfdValues: ({}); readonly property bool vfdEnabled: vfdPreset !== "off"',
        SystemUsage: `property int cpuRefs; property int memoryRefs; property int gpuRefs; property real gpuPerc; property var gpuState: ({available:false,stale:false}); property real cpuPerc: 0; property real memPerc: 0.75
            property var cpuState: ({available:false,stale:false}); property var memoryState: ({available:true,stale:true})
            function addRef(domain) { adjust(String(domain), 1) }
            function removeRef(domain) { adjust(String(domain), -1) }
            function adjust(domain, delta) { if(domain==='cpu') cpuRefs+=delta; else if(domain==='memory') memoryRefs+=delta; else if(domain==='gpu') gpuRefs+=delta; else throw Error(domain) }`,
    };
    if (!liveUsage) doubles.AgentUsage = `property var codexWeeklyQuota: null; property string codexError; property int codexRefs: 0
        property var providers: []; property var codexFiveHourQuotas: []; property var claudeFiveHourQuota: null
        property double codexUpdatedMs; property double claudeUpdatedMs; readonly property int refreshIntervalMs: 60000
        property var claudeQuota: null; property string claudeError; property int claudeRefs: 0
        property int viewRefs: 0; property bool codexLoading; property bool claudeLoading
        readonly property bool codexWanted: Config.services.agentUsage.showCodex && (codexRefs > 0 || viewRefs > 0)
        readonly property bool claudeWanted: Config.services.agentUsage.showClaude && (claudeRefs > 0 || viewRefs > 0)
        function addView() { viewRefs++ }
        function removeView() { viewRefs-- }
        function addClaudeView() { claudeRefs++ }
        function removeClaudeView() { claudeRefs-- }
        function addCodexView() { codexRefs++ }
        function removeCodexView() { codexRefs-- }`;
    write('qmldir', [
        ...['TopBar', 'LoadReadings', 'VfdWell', 'TopBarKey', 'OptionalBarKey', 'QuickSettingsKey', 'InlineVolume', 'WeeklyDial', 'BatteryGauge', 'QuotaIcon', 'QuotaKey', 'QuotaKeyMark', 'QuotaTracks', 'SpeakerMark', 'BarConfig', 'StyledText', 'MaterialIcon', 'StyledRect', 'IconImage'].map(name => `${name} 1.0 ${name}.qml`),
        ...Object.keys(doubles).map(name => `singleton ${name} 1.0 ${name}.qml`),
    ].join('\n'));
    for (const [name, body] of Object.entries(doubles)) write(name + '.qml', `pragma Singleton\nimport QtQuick\nQtObject { ${body} }`);
}
