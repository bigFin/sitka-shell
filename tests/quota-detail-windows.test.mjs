import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInThisContext } from 'node:vm';
import test from 'node:test';

const src = readFileSync(new URL('../utils/scripts/shellParse.js', import.meta.url), 'utf8').replace('.pragma library', '');
const [codex, claude] = runInThisContext(`(() => {${src}; return [extractCodexQuotas, extractClaudeQuota]})()`);
const load = name => readFileSync(new URL(`./fixtures/${name}`, import.meta.url), 'utf8');

test('Codex: retain only a single valid 300-minute window per limit for details; never change default week', () => {
    const payload = JSON.parse(load('quota-rate-limits.json'));
    const short = codex(payload, true);
    assert.deepEqual(short.map(q => [q.id, q.usedPercent, q.resetsAt]), [['codex-codex',36,1900000000000],['codex-spark',100,null]]);
    assert.deepEqual(codex(payload).map(q => q.usedPercent), [23,12]);
    for (const usedPercent of [-1,101,36.25,null,'6'])
        assert.deepEqual(codex({rateLimits:{primary:{windowDurationMins:300,usedPercent}}}, true), []);
    const window = {windowDurationMins:300,usedPercent:0};
    assert.deepEqual(codex({rateLimits:{primary:window, secondary:window}},true), []);
    assert.equal(codex({rateLimits:{secondary:window}},true)[0].usedPercent, 0);
    assert.deepEqual(codex({rateLimits:{secondary:window}}), []);
});

test('Claude: only Current session is the 5-hour quota; keep reset and percentage within that section', () => {
    const usage = load('quota-claude-usage.txt');
    assert.equal(claude(usage,true).usedPercent,12);
    assert.equal(claude(usage,true).resetText,'Resets 3am');
    assert.equal(claude(usage).usedPercent,93);
    assert.equal(claude('Current week (all models)\n7% left',true),null);
    for (const bad of ['Not a current session','Current session\nNo session reading','Current session\n101% used'])
        assert.equal(claude(bad+'\nCurrent week (all models)\n7% left',true),null);
    assert.equal(claude('Current session\n0% left',true).usedPercent,100);
    assert.equal(claude('Current session\n12% used'),null);
});
