import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { copyFileSync, cpSync, existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';

const qs = process.env.QUICKSHELL || process.env.PATH.split(':').map(p => join(p, 'quickshell')).find(existsSync);
const repo = path => new URL('../' + path, import.meta.url);
test('HUD Usage pane: filtered windows, read states, bounded geometry and visible demand', {
    skip: !(qs && process.env.QML_IMPORT_PATH) && 'run in nix develop for Quickshell and the Sitka plugin',
}, t => {
    const dir = mkdtempSync(join(tmpdir(), 'qp-'));
    t.after(() => rmSync(dir, { recursive: true, force: true }));
    // Real Sitka settings, palette, controls and component. Never stage the collector.
    for (const name of ['config', 'components', 'utils']) cpSync(repo(name), join(dir, name), { recursive: true });
    for (const sub of ['run', 'walls', 'bin', 'services', 'modules/dashboard', '.config/sitka', '.local/state/sitka/wallpaper'])
        mkdirSync(join(dir, sub), { recursive: true, mode: 0o700 });
    for (const name of ['Colours', 'Time', 'Wallpapers', 'M3Palette', 'SunGraphitePalette', 'SunWorkstationPalette', 'CeramicGlazePalette', 'LichenSlatePalette', 'IrisInkPalette', 'OsakaJadePalette'])
        copyFileSync(repo(`services/${name}.qml`), join(dir, `services/${name}.qml`));
    writeFileSync(join(dir, '.config/sitka/shell.json'), JSON.stringify({ general: { theme: 'SunGraphite' } }));
    writeFileSync(join(dir, '.local/state/sitka/wallpaper/path.txt'), '');
    writeFileSync(join(dir, 'services/AgentUsage.qml'), `pragma Singleton
import QtQuick
QtObject {
    property var providers: [] // The public, already filtered service model.
    property var codexFiveHourQuotas: []; property var claudeFiveHourQuota: null
    property double codexUpdatedMs: Date.now(); property double claudeUpdatedMs: Date.now(); readonly property int refreshIntervalMs: 60000
    property bool codexLoading; property bool claudeLoading
    readonly property bool loading: codexLoading || claudeLoading || antigravityLoading
    readonly property double lastUpdatedMs: Math.max(codexUpdatedMs, claudeUpdatedMs, antigravityUpdatedMs)
    property bool antigravityLoading; property string antigravityError; property double antigravityUpdatedMs: Date.now()
    property string codexError; property string claudeError
    property int refs: 0
    function openDetails() { refs++ }
    function removeView() { refs-- }
}`);
    for (const name of ['CodingUsage.qml', 'QuotaDetails.qml', 'IrisMeterDeck.qml', 'IrisCaliper.qml'])
        copyFileSync(repo('modules/dashboard/' + name), join(dir, 'modules/dashboard', name));
    copyFileSync(repo('tests/qt/hudUsage.qml'), join(dir, 'shell.qml'));
    const result = spawnSync(qs, ['--no-color', '-p', dir], { encoding: 'utf8', timeout: 10000, env: {
        HOME: dir, PATH: join(dir, 'bin'), XDG_RUNTIME_DIR: join(dir, 'run'), LANG: 'C.UTF-8',
        DBUS_SESSION_BUS_ADDRESS: `unix:path=${dir}/no-bus`, DBUS_SYSTEM_BUS_ADDRESS: `unix:path=${dir}/no-bus`,
        QML_IMPORT_PATH: process.env.QML_IMPORT_PATH, SITKA_WALLPAPERS_DIR: join(dir, 'walls'),
        QT_QPA_PLATFORM: 'offscreen', QT_QPA_PLATFORMTHEME: 'generic', QT_QUICK_BACKEND: 'software',
        QUOTA_TEST_CAPTURE: process.env.QUOTA_TEST_CAPTURE || '',
    } });
    const log = result.stdout + result.stderr;
    assert.ifError(result.error);
    assert.equal(result.status, 0, log);
    assert.doesNotMatch(log, /FAIL:|TypeError|ReferenceError|Binding loop|Unable to assign|Failed to load configuration/);
    assert.match(log, /HUD_USAGE_OK/, log);
    for (const line of log.split('\n').filter(line => line.includes('CHECK:'))) t.diagnostic(line.trim());
});
