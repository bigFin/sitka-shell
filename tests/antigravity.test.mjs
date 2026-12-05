import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import test from 'node:test';

test('the retired Antigravity quota collector is not shipped', () => {
    assert.ok(!existsSync(new URL('../scripts/antigravity-quota.py', import.meta.url)));
});
