import test from 'node:test';
import assert from 'node:assert/strict';
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { fileURLToPath } from 'node:url';

const bin = name => process.env.PATH.split(':').map(p=>join(p,name)).find(existsSync);
const src = process.env.SITKA_TEST_SHELL_DIR || fileURLToPath(new URL('../', import.meta.url));
const helper = process.env.STATUSLINE_HELPER || join(src,'scripts/sitka-antigravity-statusline');
for (const poll of [false, true]) test(poll ? 'Usage and bar share one local Antigravity poll' : 'native Usage and bar follow the passive file without acquiring a provider', {
    skip: !(bin('quickshell') && process.env.QML_IMPORT_PATH) && 'requires nix develop',
}, t => {
    const dir = mkdtempSync(join(tmpdir(),'ag-ui-'));
    t.after(()=>rmSync(dir,{recursive:true,force:true}));
    for (const sub of ['bin','run','walls','scripts','.config/sitka','.local/state/sitka/wallpaper','services','modules/bar','modules/dashboard'])
        mkdirSync(join(dir,sub),{recursive:true,mode:0o700});
    // Keep immutable package directories in place (including their permissions).
    for (const sub of ['config','components','utils']) symlinkSync(join(src,sub),join(dir,sub),'dir');
    for (const name of ['Colours','Time','Wallpapers','M3Palette','SunGraphitePalette','SunWorkstationPalette','CeramicGlazePalette','LichenSlatePalette','IrisInkPalette','OsakaJadePalette','RoseVellumPalette','AgentUsage'])
        copyFileSync(join(src,'services',name+'.qml'),join(dir,'services',name+'.qml'));
    for (const name of ['bar/TopBarKey','bar/OptionalBarKey','bar/QuotaKey','bar/QuotaKeyMark','bar/QuotaTracks','dashboard/CodingUsage','dashboard/QuotaDetails'])
        copyFileSync(join(src,'modules',name+'.qml'),join(dir,'modules',name+'.qml'));
    symlinkSync(helper,join(dir,'scripts/sitka-antigravity-statusline'));
    symlinkSync(bin('python3'),join(dir,'bin/python3'));
    for (const name of ['agy','codex','claude','timeout','curl','sqlite3']) writeFileSync(join(dir,'bin',name),`#!${process.execPath}\nrequire('node:fs').appendFileSync(process.env.TRACE, '${name}\\n');process.exit(1);`,{mode:0o700});
    if (poll) writeFileSync(join(dir,'bin/agy'),`#!${process.execPath}
require('node:fs').appendFileSync(process.env.TRACE, process.argv.slice(2).join(' ')+'\\n');
console.log(JSON.stringify({status:'SUCCESS',num_turns:0,usage:{total_tokens:0},command:{name:'usage',data:{groups:[{buckets:[{id:'gemini-weekly',window:'weekly',remaining_fraction:.37,reset_time:new Date(Date.now()+86400000).toISOString()}]}]}}}));`);
    writeFileSync(join(dir,'.local/state/sitka/wallpaper/path.txt'),'');
    writeFileSync(join(dir,'.config/sitka/shell.json'),JSON.stringify({general:{theme:'SunGraphite'},bar:{quotaDisplay:'side-by-side'},services:{agentUsage:{showCodex:false,showClaude:false,showAntigravityStatusLine:!poll,pollAntigravity:poll}}}));
    writeFileSync(join(dir,'publish.cjs'),`
const now = Date.now();
if (process.argv[2] === 'age') {
    // Only the synthetic reader fixture can supply a backdated observation.
    const fs = require('node:fs'), path = process.env.XDG_RUNTIME_DIR + '/sitka-antigravity-weekly.json';
    fs.writeFileSync(path + '.new', JSON.stringify({remaining_fraction:.61, observed_ms:now-119000, reset_ms:now+86400000}), {mode:0o600});
    fs.renameSync(path + '.new',path);
} else {
    const f = Number(process.argv[2]);
    const r = require('node:child_process').spawnSync(${JSON.stringify(helper)},[],{input:JSON.stringify({email:'PRIVATE_FIXTURE',quota:{'gemini-weekly':{remaining_fraction:f,reset_time:new Date(now+(f===0?1500:60000)).toISOString()}}})});
    if (r.status!==0 || r.stderr.length || r.stdout.length) process.exit(2);
}`);
    copyFileSync(new URL('qt/passiveStatusLine.qml',import.meta.url),join(dir,'shell.qml'));
    const trace=join(dir,'trace'); writeFileSync(trace,'');
    const r=spawnSync(bin('quickshell'),['--no-color','-p',dir],{encoding:'utf8',timeout:10000,env:{
        HOME:dir, PATH:join(dir,'bin'), TEST_NODE:process.execPath, TRACE:trace, LANG:'C.UTF-8', XDG_RUNTIME_DIR:join(dir,'run'),
        QT_QPA_PLATFORM:'offscreen',QT_QPA_PLATFORMTHEME:'generic',QT_QUICK_BACKEND:'software',QML_IMPORT_PATH:process.env.QML_IMPORT_PATH,
        DBUS_SESSION_BUS_ADDRESS:'unix:path='+dir+'/no-bus',DBUS_SYSTEM_BUS_ADDRESS:'unix:path='+dir+'/no-bus',SITKA_WALLPAPERS_DIR:join(dir,'walls'),
    }});
    const log=r.stdout+r.stderr;
    assert.ifError(r.error); assert.equal(r.status,0,log); assert.equal(readFileSync(trace,'utf8'),poll ? '-p /usage --output-format json\n' : '',log);
    assert.doesNotMatch(log,/PRIVATE_FIXTURE|TypeError|ReferenceError|Binding loop|Unable to assign/); assert.match(log,poll ? /POLL_OK/ : /PASSIVE_OK/,log);
    t.diagnostic(log.split('\n').filter(l=>l.includes('qml: PASSIVE')).join('\n'));
});
