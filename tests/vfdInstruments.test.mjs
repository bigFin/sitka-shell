import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import { delimiter, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { EFFECT_CATALOG, VFD_PRESETS, createEffectsDraft, resolveVfdState, resolveVfdUniforms }
    from '../utils/scripts/effectsDraft.mjs';

test('VFD catalog, preset uniform defaults and slider limits', () => {
    assert.equal(EFFECT_CATALOG.vfd.slot, 'instruments');
    assert.equal(EFFECT_CATALOG.vfd.input, 'readout');
    assert.deepEqual(EFFECT_CATALOG.vfd.presets, ['off', 'noritakeCyan', 'jadePhosphor', 'amberAvionics']);
    assert.deepEqual(EFFECT_CATALOG.vfd.parameters.map(p => [p.key, p.label, p.min, p.max, p.step]), [
        ['glow', 'Phosphor glow', 0, 1, 0.02], ['grid', 'Anode mesh', 0, 1, 0.02], ['ghost', 'Unlit segments', 0, 1, 0.02],
    ]);
    for (const [id, defaults, ink, accent, well] of [
        ['noritakeCyan', [0.56, 0.44, 0.28], [0.38, 0.95, 0.84], [0.68, 1, 0.94], [0.035, 0.068, 0.068]],
        ['jadePhosphor', [0.48, 0.38, 0.24], [0.54, 0.92, 0.74], [0.80, 0.98, 0.86], [0.042, 0.074, 0.062]],
        ['amberAvionics', [0.54, 0.42, 0.26], [1, 0.72, 0.28], [1, 0.88, 0.58], [0.075, 0.052, 0.032]],
    ]) {
        const u = resolveVfdUniforms(id);
        assert.equal(u.enabled, true);
        assert.equal(u.preset, id);
        assert.deepEqual([u.glow, u.grid, u.ghost], defaults);
        assert.deepEqual([u.phosphorRgb, u.accentRgb, u.wellRgb], [ink, accent, well]);
        assert.equal(resolveVfdUniforms(id, { ghost: 0 }).ghostColor, u.wellColor);
        assert.notEqual(u.ghostColor, u.wellColor);
    }
    assert.deepEqual(VFD_PRESETS.off, { id: 'off', label: 'Off', enabled: false, defaults: {} });
    assert.equal(resolveVfdUniforms('__proto__').enabled, false);
    const { glow, grid, ghost } = resolveVfdUniforms('amberAvionics', { glow: 99, grid: -1, ghost: 0.334 });
    assert.deepEqual([glow, grid, ghost], [1, 0, 0.34]);
});

test('VFD draft preserves raw siblings, has isolated preset values, and cancels or commits both effects', () => {
    const raw = { enabled: true, glow: 0.42, nested: { scanlines: 2 } };
    const saved = { effects: { vfd: raw, livingGlass: { preset: 'jadeTint' }, futureEffect: { bias: 7 } } };
    const draft = createEffectsDraft(saved);
    assert.deepEqual(resolveVfdState(saved), { enabled: false, preset: 'off', values: {} });
    assert.equal(draft.adjustVfd('glow', 1), false);
    assert.equal(draft.resetVfd(), false);
    assert.equal(draft.selectVfdPreset('constructor'), false);
    draft.selectPreset('deeperJade');
    assert.deepEqual(draft.apply().effects.vfd, raw);
    draft.selectVfdPreset('noritakeCyan');
    assert.equal(draft.adjustVfd('__proto__', 1), false);
    assert.equal(draft.adjustVfd('glow', NaN), false);
    assert.equal(draft.adjustVfd('glow', 0.919), true);
    draft.selectVfdPreset('amberAvionics');
    assert.equal(draft.previewVfd().values.glow, 0.54);
    draft.selectVfdPreset('noritakeCyan');
    assert.equal(draft.previewVfd().values.glow, 0.92);
    assert.equal(draft.isVfdDirty(), true);
    assert.equal(draft.isDirty(), true);
    assert.equal(draft.resetVfd(), true);
    assert.equal(draft.previewVfd().values.glow, 0.56);
    draft.selectPreset('off');
    draft.cancel();
    assert.equal(draft.preview().preset, 'deeperJade');
    assert.equal(draft.previewVfd().preset, 'off');
    assert.deepEqual(draft.applied().effects.vfd, raw);
    draft.selectPreset('off');
    draft.selectVfdPreset('jadePhosphor');
    draft.adjustVfd('ghost', 0.6);
    const applied = draft.apply();
    assert.equal(draft.isDirty(), false);
    assert.equal(applied.effects.livingGlass.preset, 'off');
    assert.deepEqual(applied.effects.futureEffect, saved.effects.futureEffect);
    assert.deepEqual(resolveVfdState(applied), { enabled: true, preset: 'jadePhosphor', values: { glow: 0.48, grid: 0.38, ghost: 0.6 } });
    applied.effects.vfd.presets.jadePhosphor.ghost = 1;
    assert.equal(draft.previewVfd().values.ghost, 0.6);
    assert.deepEqual(saved.effects.vfd, raw);
    assert.equal(createEffectsDraft().apply().effects.vfd, undefined);
});

const qt = process.env.QMLTESTRUNNER
    || (process.env.PATH || '').split(delimiter).map(p => join(p, 'qmltestrunner')).find(existsSync);

test('VFD Qt fixture: allocation, pixels, instrument lifecycle and keyboard draft flow', {
    skip: !qt && 'set QMLTESTRUNNER or run in nix develop',
}, t => {
    // Reuse the Effects pane fixture, including the production Effects service.
    const env = { ...process.env, QMLTESTRUNNER: qt, SITKA_VFD_QT_SUITE: '1' };
    delete env.NODE_TEST_CONTEXT;
    const result = spawnSync(process.execPath, ['--test', fileURLToPath(new URL('effectsPane.test.mjs', import.meta.url))], {
        encoding: 'utf8', timeout: 30000, env,
    });
    const log = result.stdout + result.stderr;
    assert.ifError(result.error);
    assert.equal(result.status, 0, log);
    assert.match(log, /VfdInstruments::test_paneDraftFlow\(\)/);
    assert.match(log, /0 failed, 0 skipped/);
    t.diagnostic(log.trim());
});
