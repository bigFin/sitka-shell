import assert from 'node:assert/strict';
import {execFile, spawnSync} from 'node:child_process';
import {existsSync, mkdtempSync, readFileSync, rmSync, statSync, symlinkSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';

const helper = process.env.STATUSLINE_HELPER || fileURLToPath(new URL('../scripts/sitka-antigravity-statusline', import.meta.url));
const reset = '2032-03-01T01:02:03.123Z';
const max = 1200000;
const weekly = {id:'gemini-weekly', window:'weekly', remaining_fraction:0, reset_time:reset};
const reply = (...groups) => ({status:'SUCCESS', num_turns:0, usage:{total_tokens:0},
    command:{name:'example', data:{groups:groups.map(buckets => ({name:'PRIVATE', buckets}))}}});
function fixture(t) {
    const dir = mkdtempSync(join(tmpdir(), 'poll-'));
    t.after(() => rmSync(dir, {recursive:true, force:true}));
    const sample = join(dir, 'sitka-antigravity-weekly.json');
    const lock = join(dir, 'sitka-antigravity-poll.lock');
    const env = {HOME:dir, XDG_RUNTIME_DIR:dir, PATH:dir + ':' + process.env.PATH};
    writeFileSync(join(dir, 'agy'), `#!/usr/bin/env python3
import json, os, sys, time
os.chdir(os.environ['XDG_RUNTIME_DIR'])
assert sys.argv[1:] == ['-p','/usage','--output-format','json']
assert os.path.samefile('/proc/self/fd/0','/dev/null')
with open('calls','a') as log: print(open('sitka-antigravity-poll.lock').read(),file=log)
print('PRIVATE',file=sys.stderr)
time.sleep(float(os.getenv('SLEEP','0')))
sys.stdout.write(open('response').read())
sys.exit(int(os.getenv('EXIT','0')))
`, {mode:0o700});
    async function poll(extra={}) {
        const {stdout, stderr} = await promisify(execFile)(helper, ['--poll-once'], {env:{...env, ...extra}, timeout:15000});
        assert.equal(stderr, '');
        assert.match(stdout, /^[1-9]\d*\n$/);
        assert.ok(Number(stdout) <= max);
        return Number(stdout);
    }
    const calls = () => existsSync(join(dir,'calls')) ? readFileSync(join(dir,'calls'),'utf8').trim().split('\n') : [];
    const respond = value => writeFileSync(join(dir, 'response'), typeof value === 'string' ? value : JSON.stringify(value));
    return {dir, env, sample, lock, poll, calls, respond};
}

test('a valid passive observation defers polling without spending a request', async t => {
    const f = fixture(t);
    const result = spawnSync(helper, [], {env:f.env, input:JSON.stringify({quota:{
        'gemini-weekly':{remaining_fraction:0, reset_time:reset}
    }})});
    assert.equal(result.status, 0);
    const before = readFileSync(f.sample);
    const delay = await f.poll();
    assert.ok(delay > 890000 && delay <= 900000);
    assert.deepEqual(f.calls(), []);
    assert.deepEqual(readFileSync(f.sample), before);
});

test('concurrent helpers and a subsequent restart share the failed attempt reservation', async t => {
    const f = fixture(t);
    f.respond('not JSON');
    const delays = await Promise.all(Array.from({length:6}, () => f.poll({SLEEP:'0.25'})));
    delays.push(await f.poll());
    assert.ok(delays.every(d => d > 895000 && d <= max));
    assert.equal(f.calls().length, 1);
    assert.match(f.calls()[0], /^\d{20}$/); // Already recorded when the fake CLI started.
    assert.equal(statSync(f.lock).mode & 0o777, 0o600);
    assert.ok(!existsSync(f.sample));
    writeFileSync(f.lock, '00000000000000000001'); // Simulate expiry without a 15-minute wait.
    await f.poll();
    assert.equal(f.calls().length, 2);
});

test('an unsafe lock fails closed and returns the fallback delay', async t => {
    const f = fixture(t);
    const target = join(f.dir, 'target');
    writeFileSync(target, 'unchanged');
    symlinkSync(target, f.lock);
    assert.equal(await f.poll(), max);
    assert.equal(readFileSync(target,'utf8'), 'unchanged');
    assert.deepEqual(f.calls(), []);
});

test('a stalled CLI is killed and remains on cooldown', async t => {
    const f = fixture(t);
    f.respond('{}');
    const started = Date.now();
    await f.poll({SLEEP:'60'});
    assert.ok(Date.now() - started < 15000);
    await f.poll();
    assert.equal(f.calls().length, 1);
    assert.ok(!existsSync(f.sample));
});

test('success replaces a stale snapshot with only the validated weekly projection', async t => {
    const f = fixture(t);
    writeFileSync(f.sample, '{}', {mode:0o600});
    const inode = statSync(f.sample).ino;
    f.respond(reply([{...weekly, id:'other'}], [weekly]));
    await f.poll();
    const s = JSON.parse(readFileSync(f.sample));
    assert.deepEqual(s, {remaining_fraction:0, reset_ms:Date.parse(reset), observed_ms:s.observed_ms});
    assert.ok(Date.now()-s.observed_ms < 2000 && Number.isSafeInteger(s.observed_ms));
    assert.equal(statSync(f.sample).mode & 0o777, 0o600);
    assert.notEqual(statSync(f.sample).ino, inode);
    assert.equal(f.calls().length, 1);
});

test('bad results and nonzero exits leave the previous snapshot untouched', async t => {
    for (const [value, env] of [
        [{...reply([weekly]), status:'ERROR'}], [{...reply([weekly]), num_turns:1}],
        [{...reply([weekly]), num_turns:false}], [reply([weekly], [weekly])],
        [reply([{...weekly, window:'daily'}])], [reply([])],
        [reply([{...weekly, remaining_fraction:null}])], [reply([{...weekly, disabled:true}])],
        [reply([{...weekly, reset_time:'bad'}])], ['{'], [' '.repeat(65537)],
        [reply([weekly]), {EXIT:'1'}]
    ]) {
        const f = fixture(t);
        f.respond(value);
        const old = '{"observed_ms":1,"reset_ms":2,"remaining_fraction":0.5}';
        writeFileSync(f.sample, old, {mode:0o600});
        const inode = statSync(f.sample).ino;
        await f.poll(env);
        await f.poll();
        assert.equal(f.calls().length, 1);
        assert.equal(readFileSync(f.sample, 'utf8'), old);
        assert.equal(statSync(f.sample).ino, inode);
    }
});
