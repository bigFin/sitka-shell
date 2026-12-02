import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const fixture = fileURLToPath(new URL('./papertoy-mode.py', import.meta.url));
const available = process.env.QML_IMPORT_PATH && spawnSync('python3', ['-c',
    'import dbus_next, shutil; assert shutil.which("qs") and shutil.which("dbus-daemon")']).status === 0;

test('Papertoy persists intent and serializes renderer transitions on a private power bus', {
    skip: !available && 'requires the Sitka dev shell and Python dbus-next',
}, t => {
    const run = spawnSync('python3', [fixture], {encoding: 'utf8', timeout: 60000, killSignal: 'SIGTERM'});
    assert.ifError(run.error);
    assert.equal(run.status, 0, run.stdout + run.stderr);
    assert.match(run.stdout, /PASS: 13 serialized starts\/stops/);
    t.diagnostic(run.stdout.split('\n')[0]);
});
