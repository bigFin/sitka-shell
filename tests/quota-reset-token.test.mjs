import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
const {resetToken} = vm.runInNewContext(readFileSync(new URL('../utils/scripts/quotaReadings.js',import.meta.url),'utf8')+';({resetToken})');
test('weekly reset suffix uses the reported instant, not the window or balance',()=>{
    const zero = 1800000000000;
    for (const [minutes,expected] of [[-1,'—'],[0,'—'],[0.1,'+1m'],[45,'+45m'],[59,'+59m'],[60,'+1h'],[301,'+5h'],[1439,'+23h'],[1440,'+1d'],[2881,'+2d'],[150000,'>99d']])
        assert.equal(resetToken({resetsAt:zero+minutes*60000},zero,zero),expected);
    assert.equal(resetToken({resetText:'Resets in 45 minutes'},zero,zero+60000),'+44m');
    for (const txt of ['', 'Resets Fri 9am','weekly','5h','in a while','Resets in 2h 15m'])
        assert.equal(resetToken({resetText:txt},zero,zero),'—');
    assert.equal(resetToken(null,zero,zero),'—');
});
