import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { chmodSync, existsSync, mkdtempSync, readFileSync, readdirSync, renameSync, rmSync, statSync, symlinkSync, unlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createInterface } from 'node:readline';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const helper = process.env.STATUSLINE_HELPER || fileURLToPath(new URL('../scripts/sitka-antigravity-statusline', import.meta.url));
const reset = '2032-03-01T01:02:03.123Z';
const payload = fraction => ({email:'PRIVATE', cwd:'/PRIVATE', transcript_path:'PRIVATE', quota:{'other-weekly':{remaining_fraction:0}, 'gemini-weekly':{remaining_fraction:fraction, reset_time:reset}}});
function fixture(t) {
    const dir = mkdtempSync(join(tmpdir(), 'sl-'));
    t.after(() => rmSync(dir, {recursive:true, force:true}));
    const file = join(dir, 'sitka-antigravity-weekly.json');
    const env = {HOME:dir, XDG_RUNTIME_DIR:dir, PATH:process.env.PATH};
    function publish(value) {
        const r = spawnSync(helper, [], {env, input:typeof value === 'string' ? value : JSON.stringify(value), encoding:'utf8', timeout:2000});
        assert.ifError(r.error); assert.equal(r.status,0); assert.equal(r.stdout+r.stderr,'');
    }
    return {dir,file,env,publish};
}
test('publication is atomic, private and limited to three numeric fields', t => {
    const {dir,file,publish} = fixture(t);
    for (const fraction of [0, 0.437, 1]) {
        const before = Date.now(); const inode = existsSync(file) && statSync(file).ino;
        publish(payload(fraction)); const sample = JSON.parse(readFileSync(file));
        assert.deepEqual(sample,{remaining_fraction:fraction, reset_ms:Date.parse(reset), observed_ms:sample.observed_ms});
        assert.ok(Number.isSafeInteger(sample.observed_ms) && before <= sample.observed_ms && sample.observed_ms <= Date.now());
        assert.equal(statSync(file).mode & 0o777,0o600); assert.notEqual(statSync(file).ino,inode);
        assert.deepEqual(readdirSync(dir), ['sitka-antigravity-weekly.json']);
    }
    for (const bad of [payload(null),payload(false),payload('0'),payload(-1),payload(2),{},'{}x','x'.repeat(65537),
        {quota:{'gemini-weekly':{remaining_amount:100,reset_time:reset}}},
        {quota:{'gemini-weekly':{remaining_fraction:1,reset_time:'no timezone'}}},
        {quota:{'gemini-weekly':{remaining_fraction:1,reset_time:reset,disabled:true}}}]) {
        publish(payload(.5)); publish(bad); assert.ok(!existsSync(file));
    }
    chmodSync(dir,0o755); publish(payload(1)); assert.ok(!existsSync(file));
});
test('event watcher handles missing, late creation, replacement, unsafe files and deletion', {timeout:5000}, async t => {
    const {dir,file,env,publish} = fixture(t);
    const watcher = spawn(helper,['--watch'],{env,stdio:['ignore','pipe','pipe']});
    t.after(()=>watcher.kill()); let errors=''; watcher.stderr.on('data',s=>errors+=s);
    const lines=createInterface({input:watcher.stdout})[Symbol.asyncIterator]();
    const next=async()=>JSON.parse((await lines.next()).value);
    assert.equal(await next(),null); publish(payload(.25)); assert.equal((await next()).remaining_fraction,.25);
    publish(payload(0)); const zero = await next(); assert.equal(zero.remaining_fraction,0);
    const tmp=join(dir,'new');
    for (const bad of [JSON.stringify({...zero, private:'PRIVATE'}), JSON.stringify({...zero, observed_ms:Date.now()+86400000}), ' '.repeat(300)+JSON.stringify(zero), '{']) {
        writeFileSync(tmp,bad,{mode:0o600}); renameSync(tmp,file); assert.equal(await next(),null);
        publish(payload(0)); assert.equal((await next()).remaining_fraction,0);
    }
    publish(payload(.5)); assert.equal((await next()).remaining_fraction,.5); chmodSync(file,0o644); assert.equal(await next(),null);
    chmodSync(file,0o600); assert.equal((await next()).remaining_fraction,.5);
    writeFileSync(tmp,JSON.stringify(zero),{mode:0o600});
    const symlink=join(dir,'link'); symlinkSync(tmp,symlink); renameSync(symlink,file); assert.equal(await next(),null);
    publish(payload(.75)); assert.equal((await next()).remaining_fraction,.75);
    assert.deepEqual(JSON.parse(readFileSync(tmp)),zero);
    unlinkSync(file); assert.equal(await next(),null);
    assert.equal(errors,'');
});
