import assert from 'node:assert/strict';
import { execFile, spawn } from 'node:child_process';
import { once } from 'node:events';
import { accessSync, chmodSync, constants, existsSync, mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { delimiter, dirname, join, resolve } from 'node:path';
import test from 'node:test';
import { setTimeout as wait } from 'node:timers/promises';
import { promisify } from 'node:util';

function executable(name) {
    return (process.env.PATH || '').split(delimiter).map(dir => resolve(dir, name)).find(path => {
        try { accessSync(path, constants.X_OK); return true; }
        catch { return false; }
    });
}

const qs = process.env.QUICKSHELL || executable('quickshell') || executable('qs');
const bash = executable('bash');
const stat = executable('stat');
const python = executable('python3');
const exec = promisify(execFile);

test('InternalBacklight in an isolated Quickshell process', {skip: (process.platform !== 'linux' || !qs || !bash || !stat || !python) && 'requires Linux, Quickshell, Bash, GNU stat and Python 3'}, async t => {
    const tmp = mkdtempSync(join(existsSync('/tmp/opencode') ? '/tmp/opencode' : tmpdir(), 'bl-'));
    const config = join(tmp, 'config');
    const path = join(config, 'shell.qml');
    const hardware = join(tmp, 'class', 'backlight');
    const primary = join(tmp, 'devices', 'card1-eDP-1', 'panel');
    const device = join(hardware, 'panel');
    const brightness = join(primary, 'brightness');
    const actual = join(primary, 'actual_brightness');
    const maximum = join(primary, 'max_brightness');
    const trace = join(tmp, 'trace');
    const mode = join(tmp, 'mode');
    const helper = join(tmp, 'bin', 'bash');
    let shell;
    let exited;
    let log = '';
    t.after(async () => {
        if (shell?.pid && shell.exitCode === null && shell.signalCode === null) {
            // On a failed test, also reap a helper that may still be blocked.
            try { process.kill(-shell.pid, 'SIGKILL'); }
            catch (err) { if (err.code !== 'ESRCH') throw err; }
            await exited;
        }
        rmSync(tmp, {recursive: true, force: true});
    });

    function write(file, value, options) {
        mkdirSync(dirname(file), {recursive: true});
        writeFileSync(file, value, options);
    }

    function replaceOne(source, from, to) {
        assert.equal(source.split(from).length, 2, `replacement must match exactly once: ${from}`);
        return source.replace(from, () => to);
    }

    // Substitute only the hardware inventory sources: even a failing test
    // cannot enter real /sys, and uses the real Process, timers and QML state.
    const read = name => readFileSync(new URL('../' + name, import.meta.url), 'utf8');
    const backend = replaceOne(read('modules/utilities/InternalBacklight.qml'), '"/sys/class/backlight"', JSON.stringify(hardware));
    assert.doesNotMatch(backend, /\/sys\/class\/backlight/);
    write(join(config, 'NativeScreenBacklight.qml'), backend);
    write(join(config, 'InternalBacklight.qml'), replaceOne(backend, 'Quickshell.screens', 'root.fixtureScreens'));
    write(path, read('tests/fixtures/InternalBacklightHarness.qml'));
    write(brightness, '80\n');
    write(actual, '40\n');
    write(maximum, '101\n');
    mkdirSync(hardware, {recursive: true});
    symlinkSync(primary, device);
    write(trace, '');
    write(mode, '');

    // Count launches, enforce the fixture path again at exec, and simulate
    // failure after -w succeeds (the kernel rejects this file-size increase).
    write(helper, `#!${python}
import os, pathlib, resource, signal, subprocess, sys, time
hardware, trace, mode, bash = ${JSON.stringify([hardware, trace, mode, bash])}
args = sys.argv[1:]
assert args[:3] == ['--noprofile', '--norc', '-c'] and args[4:6] == ['sitka-backlight', hardware], args
assert len(args) in (7, 11), args
writing = len(args) == 11
behavior = pathlib.Path(mode).read_text()
if behavior == 'hold' and not writing:
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    completed = subprocess.run([bash, *args], capture_output=True)
    pathlib.Path(mode).write_text('')
with open(trace, 'a') as file:
    print(' '.join([args[6], args[10] if writing else 'read']), file=file)
if behavior == 'hold' and not writing:
    time.sleep(0.8)
    sys.stdout.buffer.write(completed.stdout)
    sys.exit(completed.returncode)
if behavior == 'stall' and not writing:
    pathlib.Path(mode).write_text('')
    time.sleep(5)
if writing and behavior == 'hold-write':
    while pathlib.Path(mode).read_text() == 'hold-write':
        time.sleep(0.01)
if behavior == 'reject' and writing:
    signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
    resource.setrlimit(resource.RLIMIT_FSIZE, (0, 0))
os.execv(bash, [bash, *args])
`, {mode: 0o700});
    symlinkSync(stat, join(tmp, 'bin', 'stat'));

    const dirs = Object.fromEntries(['HOME', 'XDG_RUNTIME_DIR', 'XDG_CACHE_HOME', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME']
        .map(name => [name, join(tmp, name)]));
    for (const dir of Object.values(dirs)) mkdirSync(dir, {mode: 0o700});
    const env = {...process.env, ...dirs, QT_QPA_PLATFORM: 'offscreen', QT_QPA_PLATFORMTHEME: 'generic',
        QT_QUICK_BACKEND: 'software', PATH: join(tmp, 'bin')};
    for (const name of ['DISPLAY', 'WAYLAND_DISPLAY', 'DBUS_SESSION_BUS_ADDRESS', 'QS_CONFIG_PATH', 'QS_CONFIG_NAME', 'QS_MANIFEST']) delete env[name];
    shell = spawn(qs, ['--no-color', '-p', path], {env, detached: true, stdio: ['ignore', 'pipe', 'pipe']});
    exited = once(shell, 'close');
    shell.stdout.on('data', data => { log += data; });
    shell.stderr.on('data', data => { log += data; });

    const call = async (fn, ...args) => (await exec(qs, ['ipc', '--any-display', '-p', path, 'call', 'fixture', fn, ...args], {env, timeout: 1500})).stdout.trim();
    const state = async () => JSON.parse(await call('state'));
    // The CLI itself parses bare JSON arrays. Prefix them to pass a string.
    const open = (output = 'eDP-1', screens = ['eDP-1', 'DP-1']) => call('open', output, `:${JSON.stringify(screens)}`);
    const request = (...levels) => call('request', `:${JSON.stringify(levels)}`);
    const adjust = (...deltas) => call('adjust', `:${JSON.stringify(deltas)}`);
    const operations = () => readFileSync(trace, 'utf8').trim().split('\n').filter(Boolean);
    const writes = () => operations().filter(line => !line.endsWith(' read'));
    const written = () => readFileSync(brightness, 'utf8');
    async function until(check, label) {
        const end = Date.now() + 3500;
        let lastError;
        while (Date.now() < end) {
            try { if (await check()) return; }
            catch (err) { lastError = err; }
            await wait(30);
        }
        assert.fail(`${label}${lastError ? `: ${lastError}` : ''}\n${log}\nOperations: ${operations().join(', ')}`);
    }
    const verified = async (level, failed = false) => {
        await until(async () => {
            const [available, actualLevel, writeFailed] = await state();
            return available && actualLevel === level && failed === writeFailed;
        }, `expected confirmed level ${level}, writeFailed ${failed}`);
    };
    const unavailable = async () => assert.deepEqual((await state()).slice(0, 2), [false, null]);
    await until(async () => !!(await state()), 'Quickshell IPC ready');

    await t.test('closed, external, unadvertised and dual-internal outputs never launch a probe', async () => {
        await unavailable();
        assert.equal(await call('nativeAvailable'), 'false');
        for (const [output, screens] of [['DP-1', ['eDP-1', 'DP-1']], ['eDP-1', ['eDP-2']], ['eDP-1', ['eDP-1', 'DSI-1']]]) {
            await open(output, screens);
            await request(0.5);
            await wait(650);
            await unavailable();
            assert.deepEqual(operations(), []);
        }
    });

    await t.test('one mapped panel follows external changes, floors zero writes and coalesces bursts', async () => {
        await open();
        await verified(40 / 101);
        assert.equal(written(), '80\n', 'discovery must not try a write');
        write(actual, '0\n');
        await verified(0);
        await request(0);
        await until(() => written() === '6\n', '5% floor rounds up in hardware units');
        await verified(0); // not optimistic even after an accepted write
        await request(0.2, 0.4, 0.65);
        await until(() => written() === '66\n', 'last requested raw level is written');
        await verified(0);
        assert.deepEqual(writes(), ['eDP-1 6', 'eDP-1 66']);
        write(actual, '65\n');
        await verified(65 / 101);
    });

    await t.test('rejected write preserves readback, retries only on user request, clears error after success', async () => {
        write(mode, 'reject');
        await adjust(0.05, 0.05, 0.05);
        await verified(65 / 101, true);
        const rejected = writes().length;
        write(mode, '');
        await wait(750);
        assert.equal(writes().length, rejected, 'do not repeat a rejected write without user input');
        await adjust(0.05, 0.05, 0.05);
        await verified(65 / 101);
        assert.equal(written(), '80\n');
        assert.deepEqual(writes().slice(-2), ['eDP-1 80', 'eDP-1 80']);

        write(mode, 'hold-write');
        const before = writes().length;
        await adjust(0.05);
        await until(() => writes().length === before + 1, 'first relative write reached helper');
        await adjust(0.05, 0.05);
        write(mode, '');
        await until(() => written() === '80\n' && writes().length === before + 2, 'adjustments use in-flight target');
        assert.deepEqual(writes().slice(-2), ['eDP-1 70', 'eDP-1 80']);
    });

    await t.test('device loss/ambiguity disables the rail; an in-flight write rechecks before touching the node', async () => {
        const other = join(hardware, 'other');
        mkdirSync(other);
        write(actual, '64\n');
        await verified(64 / 101); // the probe must still read the usable one
        rmSync(other, {recursive: true});
        write(actual, '65\n');
        await verified(65 / 101);

        const secondary = join(tmp, 'devices', 'card1-eDP-1', 'secondary');
        write(join(secondary, 'brightness'), '3\n');
        write(join(secondary, 'actual_brightness'), '3\n');
        write(join(secondary, 'max_brightness'), '10\n');
        write(mode, 'hold-write');
        const count = writes().length;
        await request(0.25);
        await until(() => writes().length === count + 1, 'write reached helper');
        symlinkSync(secondary, other);
        write(mode, '');
        await until(async () => !(await state())[0], 'two usable devices are ambiguous');
        assert.equal(written(), '80\n');
        assert.equal(readFileSync(join(secondary, 'brightness'), 'utf8'), '3\n');
        rmSync(other);
        await verified(65 / 101, true);
        if (process.getuid() !== 0) {
            chmodSync(brightness, 0o400);
            await until(async () => !(await state())[0], 'read-only brightness attribute is not usable');
            await request(0.5);
            assert.equal(writes().length, count + 1);
            chmodSync(brightness, 0o600);
            await verified(65 / 101, true);
        }
        write(maximum, '0\n');
        await until(async () => !(await state())[0], 'max must be nonzero');
        write(maximum, '101\n');
        await verified(65 / 101, true);
        rmSync(device);
        await until(async () => !(await state())[0], 'missing backlight');
        const external = join(tmp, 'devices', 'card1-DP-1', 'external');
        write(join(external, 'brightness'), '10\n');
        write(join(external, 'actual_brightness'), '10\n');
        write(join(external, 'max_brightness'), '100\n');
        const before = operations().length;
        symlinkSync(external, device);
        await until(() => operations().length > before, 'probe encountered externally mapped backlight');
        await wait(70);
        await unavailable();
        await request(0.5);
        assert.equal(readFileSync(join(external, 'brightness'), 'utf8'), '10\n');
        rmSync(device);
        symlinkSync(primary, device);
        await verified(65 / 101, true);
    });

    await t.test('same-path/same-max replacement does not receive a request for the old device', async () => {
        write(mode, 'hold-write');
        const before = writes().length;
        await request(0.96);
        await until(() => writes().length === before + 1, 'old device write reached helper');
        const retired = `${primary}-retired`;
        renameSync(primary, retired);
        write(brightness, '25\n');
        write(actual, '65\n');
        write(maximum, '101\n');
        write(mode, '');
        // The unavailable interval can be shorter than a CLI round trip.
        // Recovery keeps the rejected intent flag and reads the replacement.
        await verified(65 / 101, true);
        assert.equal(written(), '25\n');
        assert.equal(readFileSync(join(retired, 'brightness'), 'utf8'), '80\n');
        await adjust(0.05);
        await verified(65 / 101);
        assert.equal(written(), '70\n');
    });

    await t.test('close invalidates in-flight read and queued write; reopen probes fresh and recovers from failed reads', async () => {
        write(actual, '21\n');
        write(mode, 'hold');
        await until(() => readFileSync(mode, 'utf8') === '', 'old read captured by test helper');
        const count = writes().length;
        await request(0.8);
        await call('close');
        await unavailable();
        write(actual, 'bad read\n');
        await open();
        const before = operations().length;
        await until(() => operations().length > before, 'reopen polls even after a canceled operation');
        await unavailable();
        assert.ok(!(await state())[3].includes(21 / 101), 'do not publish an old open’s completed read');
        assert.equal(writes().length, count, 'closing drops pending writes');
        write(actual, '33\n');
        await verified(33 / 101);
        write(mode, 'stall');
        await until(() => readFileSync(mode, 'utf8') === '', 'stalled read starts');
        await until(async () => !(await state())[0], 'stalled read times out');
        await verified(33 / 101);
        renameSync(helper, `${helper}.disabled`);
        await until(async () => !(await state())[0], 'process start failure invalidates the reading');
        assert.match(log, /Process failed to start/);
        renameSync(`${helper}.disabled`, helper);
        await verified(33 / 101);
        await call('close');
        const closedAt = operations().length;
        await wait(800);
        await unavailable();
        assert.equal(operations().length, closedAt, 'no idle subprocess polling after close');
    });

    await call('quit');
    assert.deepEqual(await exited, [0, null], log);
    assert.doesNotMatch(log, /ReferenceError|TypeError|Cannot assign|Unable to load|binding loop/i);
});
