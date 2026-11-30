import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

// Exercise the shipped resolver and the real Qt theme loader. Replace only
// FileView: the fixture supplies release text and never opens system files.
test('distro logo skips corrupt assets before trying exact-ID aliases or the shell default', {
    skip: !process.env.SITKA_LIB_DIR && 'run in nix develop for Quickshell',
}, t => {
    const dir = mkdtempSync(join(tmpdir(), 'sl-'));
    t.after(() => rmSync(dir, { recursive: true, force: true }));
    const write = (path, text) => writeFileSync(join(dir, path), text);
    // Quickshell includes XDG_DATA_DIRS/pixmaps in Qt's fallback theme paths.
    for (const sub of ['utils', 'assets', 'pixmaps', 'r']) mkdirSync(join(dir, sub), {recursive:true, mode:0o700});
    const svg = color => `<svg xmlns="http://www.w3.org/2000/svg" width="18" height="18"><rect width="18" height="18" fill="${color}"/></svg>`;
    write('assets/logo.svg', svg('blue'));
    for (const name of ['bad-logo', 'archlinux-logo', 'nix-snowflake']) write(`pixmaps/${name}.png`, 'not a PNG');
    write('pixmaps/distributor-logo-archlinux.svg', svg('red'));
    write('pixmaps/distributor-logo-nixos.svg', svg('yellow'));
    write('pixmaps/declared.svg', svg('lime'));
    write('utils/SysInfo.qml', readFileSync(new URL('../utils/SysInfo.qml', import.meta.url), 'utf8').replace('import Quickshell.Io', ''));
    write('utils/FileView.qml', `import QtQuick
import Quickshell
QtObject {
    property string path
    signal loaded()
    function text() { return path.endsWith('uptime') ? '0 0' : Quickshell.env('FIXTURE_RELEASE') }
    function reload() { loaded() }
    Component.onCompleted: loaded()
}`);
    write('shell.qml', `import QtQuick
import QtQuick.Window
import Quickshell
import qs.utils
ShellRoot {
    Window {
        visible: true; width: 18; height: 18
        Image { id: image; anchors.fill: parent; sourceSize: Qt.size(18, 18); source: SysInfo.osLogo }
        Timer {
            interval: 20; running: true; repeat: true
            onTriggered: {
                if (!SysInfo.osId || image.status !== Image.Ready) return;
                stop();
                image.grabToImage(result => {
                    console.log('LOGO:', SysInfo.isDefaultLogo, result.saveToFile(Quickshell.shellDir + '/logo.ppm'));
                    Qt.quit();
                });
            }
        }
    }
}`);
    const env = {
        PATH: process.env.PATH, LANG: 'C.UTF-8', HOME: dir, XDG_DATA_HOME: dir, XDG_DATA_DIRS: dir,
        XDG_CONFIG_HOME: dir, XDG_STATE_HOME: dir, XDG_RUNTIME_DIR: join(dir, 'r'), XDG_CACHE_HOME: dir,
        QS_ICON_THEME: 'sitka-test', QT_QPA_PLATFORM: 'offscreen', QT_QPA_PLATFORMTHEME: 'generic', QT_QUICK_BACKEND: 'software',
        DBUS_SESSION_BUS_ADDRESS: `unix:path=${dir}/no-bus`, DBUS_SYSTEM_BUS_ADDRESS: `unix:path=${dir}/no-bus`,
    };
    for (const [id, logo, isDefault, rgb] of [
        ['arch', 'bad-logo', false, [255, 0, 0]], ['arch', 'declared', false, [0, 255, 0]],
        ['nixos', 'bad-logo', false, [255, 255, 0]], ['derivative', 'bad-logo', true, [0, 0, 255]],
    ]) {
        const result = spawnSync('qs', ['--no-color', '-p', dir], {timeout:6000, encoding:'utf8',
            env:{...env, FIXTURE_RELEASE:`ID=${id}\nLOGO=${logo}\nID_LIKE=arch`}});
        const log = result.stdout + result.stderr;
        assert.ifError(result.error);
        assert.equal(result.status, 0, log);
        assert.match(log, new RegExp(`LOGO: ${isDefault} true`));
        const ppm = readFileSync(join(dir, 'logo.ppm'));
        assert.match(ppm.toString('ascii', 0, 13), /^P6\n18 18\n255\n/);
        // The checkerboard is purple here even though Image reports Ready.
        const lowerLeft = ppm.length - 18 * 3;
        assert.deepEqual([...ppm.subarray(lowerLeft, lowerLeft + 3)], rgb, `${id}/${logo}: rendered pixel\n${log}`);
    }
});
