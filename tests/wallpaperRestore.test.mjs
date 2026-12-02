import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { copyFileSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

test('a persisted wallpaper can load when output geometry arrives after the image hash', {
    skip: !process.env.SITKA_LIB_DIR && 'run in nix develop for the Sitka plugin',
}, t => {
    const dir = mkdtempSync(join(tmpdir(), 'sitka-wall-'));
    t.after(() => rmSync(dir, { recursive: true, force: true }));
    copyFileSync(new URL('qt/tst_wallpaperRestore.qml', import.meta.url), join(dir, 'tst_wallpaperRestore.qml'));
    writeFileSync(join(dir, 'wall.ppm'), 'P3\n1 1\n255\n49 133 68\n');
    const env = { ...process.env, HOME: dir, XDG_RUNTIME_DIR: dir, XDG_CACHE_HOME: dir, XDG_CONFIG_HOME: dir,
        DBUS_SESSION_BUS_ADDRESS: `unix:path=${dir}/no-bus`, DBUS_SYSTEM_BUS_ADDRESS: `unix:path=${dir}/no-bus`,
        QT_QPA_PLATFORM: 'offscreen', QT_QPA_PLATFORMTHEME: 'generic', QT_QUICK_BACKEND: 'software' };
    delete env.WAYLAND_DISPLAY; delete env.DISPLAY;
    const result = spawnSync(process.env.QMLTESTRUNNER || 'qmltestrunner', ['-input', dir], {env, encoding: 'utf8', timeout: 15000});
    const log = result.stdout + result.stderr;
    assert.ifError(result.error);
    assert.equal(result.status, 0, log);
    assert.match(log, /PASS\s+: qmltestrunner::WallpaperRestore::test_pathBeforeOutputGeometry\(\)/);
});
