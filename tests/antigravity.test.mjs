import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import test from 'node:test';
import vm from 'node:vm';

const helper = fileURLToPath(new URL('../scripts/antigravity-quota.py', import.meta.url));
const reset = '2032-01-01T04:30:00Z';
const bucket = (id, window, remaining_fraction) => ({id, window, remaining_fraction, reset_time: reset});
const report = { status: 'SUCCESS', num_turns: 0, usage: {total_tokens: 0}, command: {name: 'usage', data: {groups: [{name: 'Gemini Models', buckets: [bucket('a', 'weekly', 0.425), bucket('b','5h',0), bucket('weekly-sounding-id','model',1), {...bucket('d','5h',0.25), disabled:true}]}]}}};
function probe(t, version, data, install = true) {
    const home = mkdtempSync(join(tmpdir(), 'agy-')); t.after(() => rmSync(home, {recursive:true,force:true}));
    const dir = join(home, '.local/share/antigravity-cli'); mkdirSync(dir, {recursive:true});
    const trace = join(home, 'calls'); writeFileSync(trace,'');
    if (install) writeFileSync(join(dir, 'agy'), `#!${process.execPath}\nconst fs=require('node:fs'),a=process.argv.slice(2);fs.appendFileSync(${JSON.stringify(trace)},JSON.stringify(a)+'\\n');
if(process.env.GEMINI_API_KEY || process.env.DISPLAY || process.env.AGY_CLI_DISABLE_AUTO_UPDATE !== 'true')process.exit(4);
if(a.join(' ')==='--version') console.log(${JSON.stringify(version)}); else if(a.join(' ')==='-p /usage --output-format json --log-file /dev/null') {console.error('PRIVATE diagnostic'); console.log(${JSON.stringify(JSON.stringify(data))})} else process.exit(3);`, {mode:0o700});
    const r = spawnSync('python3',[helper],{env:{HOME:home,PATH:process.env.PATH,GEMINI_API_KEY:'synthetic',DISPLAY:':invalid'},encoding:'utf8'});
    const calls=readFileSync(trace,'utf8').trim().split('\n').filter(Boolean).map(JSON.parse);
    assert.equal(r.stderr,''); assert.doesNotMatch(r.stdout,/PRIVATE/); return {r, calls};
}
test('usage command retains explicit windows, zeroes, fractions and UTC reset',t=>{
    const {r,calls}=probe(t,'1.3.5',report);assert.equal(r.status,0);assert.equal(calls.length,2);
    const rows=JSON.parse(r.stdout);assert.deepEqual(rows.map(q=>[q.window,q.usedPercent,q.resetsAt]),[['weekly',57.5,Date.parse(reset)],['5h',100,Date.parse(reset)],['model',0,Date.parse(reset)]]);
    assert.match(rows[0].name,/Antigravity.*Gemini Models.*weekly/);
});
test('missing and unsupported CLIs never get the slash argument',t=>{
    for (const ver of ['1.1.10','bad','1.1.11-rc1']) {const {r,calls}=probe(t,ver,report);assert.notEqual(r.status,0);assert.deepEqual(calls,[['--version']]);}
    const {r,calls}=probe(t,'',report,false);assert.notEqual(r.status,0);assert.deepEqual(calls,[]);
});
test('rejects unrelated, unsuccessful and nonzero-turn reports without exposing diagnostics',t=>{
    for(const bad of [{...report,status:'ERROR'},{...report,num_turns:1},{...report,usage:{total_tokens:1}},{...report,command:{name:'credits'}}])assert.notEqual(probe(t,'1.1.11',bad).r.status,0);
});
test('does not invent a percentage or reset',t=>{
    const rows = [{...bucket('a','weekly',false)}, {...bucket('b','5h',2)}, {...bucket('c','weekly',0.8),reset_time:'not a timestamp'}, {id:'d',window:'model',remaining_amount:80,reset_time:reset}];
    const d={...report,command:{name:'usage',data:{groups:[{name:'Models',buckets:rows}]}}};
    const {r}=probe(t,'1.1.11',d);assert.equal(r.status,0);assert.ok(JSON.parse(r.stdout).every(q=>q.usedPercent===null));
});
test('only provider-declared current weekly readings enter the bar headline',()=>{
    const src=readFileSync(new URL('../utils/scripts/quotaReadings.js',import.meta.url),'utf8');
    const ctx=vm.createContext({Qt:{locale:()=>({percent:'%'})}});vm.runInContext(`String.prototype.arg=function(x){return this.replace(/%[12]/,x)}; function qsTr(s){return s};`+src,ctx);
    const providers=['weekly','5h','model'].map((w,i)=>({provider:'antigravity',window:w,name:'Antigravity '+w,usedPercent:[57.5,100,99][i],resetsAt:20000}));
    const service={antigravityUpdatedMs:1000,refreshIntervalMs:60000}; const clock={date:new Date(1001)};
    const rows=ctx.windows({showAntigravity:true},providers);assert.equal(rows.length,3);assert.equal(ctx.summary(rows,service,clock).left,42.5);
    service.antigravityError='unavailable';assert.equal(ctx.summary(rows,service,clock).left,-1);service.antigravityError='';clock.date=new Date(20000);assert.equal(ctx.summary(rows,service,clock).left,-1);
    assert.equal(ctx.windows({showAntigravity:false},providers).length,0);
});
