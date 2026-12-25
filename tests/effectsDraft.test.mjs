import assert from "node:assert/strict";
import { test } from "node:test";
import {
    EFFECT_CATALOG,
    LIVING_GLASS_PRESETS,
    createEffectsDraft,
    resolveLivingGlassUniforms,
} from "../utils/scripts/effectsDraft.mjs";

test("catalog declares exactly four whole-shelf sliders with expected bounds", () => {
    const params = EFFECT_CATALOG.livingGlass.parameters;
    assert.deepEqual(
        params.map(p => p.key),
        ["opacity", "frost", "refraction", "edgeLight"]
    );
    assert.deepEqual(
        EFFECT_CATALOG.livingGlass.presets,
        ["off", "jadeTint", "deeperJade"]
    );
    const byKey = Object.fromEntries(params.map(p => [p.key, p]));
    assert.deepEqual(
        { min: byKey.opacity.min, max: byKey.opacity.max, step: byKey.opacity.step },
        { min: 0.62, max: 0.94, step: 0.01 }
    );
    for (const key of ["frost", "refraction", "edgeLight"]) {
        assert.deepEqual(
            { min: byKey[key].min, max: byKey[key].max, step: byKey[key].step },
            { min: 0.0, max: 1.0, step: 0.02 }
        );
    }
    assert.equal(LIVING_GLASS_PRESETS.off.enabled, false);
    assert.equal(LIVING_GLASS_PRESETS.jadeTint.enabled, true);
    assert.equal(LIVING_GLASS_PRESETS.deeperJade.enabled, true);
});

test("resolveLivingGlassUniforms resolves off, jadeTint, and deeperJade defaults accurately", () => {
    assert.equal(resolveLivingGlassUniforms("off").enabled, false);
    assert.equal(resolveLivingGlassUniforms("__proto__").enabled, false);
    assert.equal(resolveLivingGlassUniforms("toString").enabled, false);
    assert.equal(resolveLivingGlassUniforms("unknown").enabled, false);

    const jade = resolveLivingGlassUniforms("jadeTint");
    assert.deepEqual(jade, {
        enabled: true,
        preset: "jadeTint",
        barTint: [0.30, 0.407, 0.416, 0.72],
        drawerTint: [0.15, 0.257, 0.231, 0.81],
        optics: [6.0, 11.0, 0.36, 24.0],
        frost: 0.50,
        cornerRadius: 7.0,
        inkLimitStrength: 1.0,
        inkLiftStrength: 0.0,
        rimRgb: [0.68, 0.83, 0.73],
    });

    const deeper = resolveLivingGlassUniforms("deeperJade");
    assert.deepEqual(deeper, {
        enabled: true,
        preset: "deeperJade",
        barTint: [0.22, 0.33, 0.33, 0.84],
        drawerTint: [0.11, 0.21, 0.19, 0.90],
        optics: [6.0, 8.0, 0.27, 24.0],
        frost: 0.65,
        cornerRadius: 7.0,
        inkLimitStrength: 1.0,
        inkLiftStrength: 0.0,
        rimRgb: [0.68, 0.83, 0.73],
    });

    for (const [preset, dark] of [["jadeTint", jade], ["deeperJade", deeper]]) {
        const light = resolveLivingGlassUniforms(preset, {}, { isDarkTheme: false });
        assert.deepEqual(light.barTint, [0.98, 0.93, 0.87, dark.barTint[3]]);
        assert.deepEqual(light.drawerTint, [0.94, 0.85, 0.79, dark.drawerTint[3]]);
        assert.deepEqual(light.rimRgb, [0.73, 0.48, 0.52]);
        assert.equal(light.inkLimitStrength, 0);
        assert.equal(light.inkLiftStrength, 1);
        assert.deepEqual(light.optics, dark.optics);
    }
    assert.equal(resolveLivingGlassUniforms("off", {}, { isDarkTheme: false }).inkLiftStrength, 0);
});

test("resolveLivingGlassUniforms enforces drawer opacity floor and slider ranges", () => {
    const low = resolveLivingGlassUniforms("jadeTint", {
        opacity: 0.1,
        frost: -5,
        refraction: -1,
        edgeLight: -1,
    });
    assert.equal(low.barTint[3], 0.62);
    assert.equal(low.drawerTint[3], 0.76);
    assert.ok(low.drawerTint[3] > low.barTint[3]);
    assert.equal(low.frost, 0.0);
    assert.equal(low.optics[1], 0.0);
    assert.equal(low.optics[2], 0.0);

    const high = resolveLivingGlassUniforms("jadeTint", {
        opacity: 2.0,
        frost: 9.0,
        refraction: 2.0,
        edgeLight: 2.0,
    });
    assert.equal(high.barTint[3], 0.94);
    assert.equal(high.drawerTint[3], 0.96);
    assert.ok(high.drawerTint[3] > high.barTint[3]);
    assert.equal(high.frost, 1.0);
    assert.equal(high.optics[1], 16.0);
    assert.equal(high.optics[2], 0.75);

    const deeperLow = resolveLivingGlassUniforms("deeperJade", { opacity: 0.62 });
    assert.equal(deeperLow.barTint[3], 0.62);
    assert.equal(deeperLow.drawerTint[3], 0.76);

    const nonFinite = resolveLivingGlassUniforms("jadeTint", {
        opacity: NaN,
        frost: Infinity,
        refraction: -Infinity,
        edgeLight: "0.5",
    });
    assert.deepEqual(nonFinite.barTint, [0.30, 0.407, 0.416, 0.72]);
    assert.equal(nonFinite.frost, 0.50);
    assert.equal(nonFinite.optics[1], 11.0);
    assert.equal(nonFinite.optics[2], 0.36);
});

test("draft rejects invalid/prototype keys and falls back cleanly on corrupt saved data", () => {
    const poisoned = JSON.parse(
        '{"effects":{"__proto__":{"polluted":true},"livingGlass":{"preset":"__proto__","presets":{"jadeTint":{"frost":2}}}}}'
    );
    poisoned.effects.livingGlass.presets.jadeTint.opacity = Infinity;
    const draft = createEffectsDraft(poisoned);
    assert.equal(draft.preview().preset, "off");
    assert.equal(draft.preview().enabled, false);
    assert.deepEqual(draft.preview().values, {});
    assert.equal(draft.isDirty(), false);
    assert.equal(draft.selectPreset("__proto__"), false);
    assert.equal(draft.selectPreset("constructor"), false);
    assert.equal(draft.selectPreset("toString"), false);
    assert.equal(draft.selectPreset("unknown"), false);
    assert.equal(draft.adjust("frost", 0.5), false);
    assert.equal(draft.reset(), false);
    assert.equal(Object.prototype.hasOwnProperty.call(draft.applied().effects, "__proto__"), false);
    assert.equal(({}).polluted, undefined);

    assert.equal(draft.selectPreset("jadeTint"), true);
    assert.deepEqual(draft.preview().values, {
        opacity: 0.72,
        frost: 1.0,
        refraction: 0.69,
        edgeLight: 0.48,
    });
    assert.equal(draft.adjust("__proto__", 0.5), false);
    assert.equal(draft.adjust("toString", 0.5), false);
    assert.equal(draft.adjust("cornerFrost", 0.5), false);
    assert.equal(draft.adjust("frost", NaN), false);
    assert.equal(draft.adjust("frost", Infinity), false);
    assert.equal(draft.adjust("frost", "0.4"), false);
});

test("draft tracks dirty state, preview, cancel, apply, and reset to preset defaults", () => {
    const draft = createEffectsDraft();
    assert.equal(draft.isDirty(), false);
    assert.equal(draft.selectPreset("jadeTint"), true);
    assert.equal(draft.isDirty(), true);
    assert.equal(draft.adjust("frost", 0.418), true);
    assert.equal(draft.preview().values.frost, 0.42);
    assert.equal(draft.applied().effects.livingGlass.preset, "off");

    draft.cancel();
    assert.equal(draft.isDirty(), false);
    assert.equal(draft.preview().preset, "off");

    assert.equal(draft.selectPreset("deeperJade"), true);
    assert.equal(draft.adjust("opacity", 0.90), true);
    assert.equal(draft.adjust("refraction", 0.25), true);
    assert.equal(draft.preview().values.refraction, 0.26);
    const committed = draft.apply();
    assert.equal(draft.isDirty(), false);
    assert.equal(committed.effects.livingGlass.preset, "deeperJade");
    assert.equal(committed.effects.livingGlass.values.opacity, 0.90);

    // Mutating returned snapshots must not leak into internal state.
    committed.effects.livingGlass.preset = "off";
    committed.effects.livingGlass.values.opacity = 0.62;
    assert.equal(draft.applied().effects.livingGlass.preset, "deeperJade");
    assert.equal(draft.applied().effects.livingGlass.values.opacity, 0.90);

    // Reset restores active preset's defaults without turning the effect off.
    assert.equal(draft.reset(), true);
    assert.equal(draft.preview().preset, "deeperJade");
    assert.deepEqual(draft.preview().values, LIVING_GLASS_PRESETS.deeperJade.defaults);
    assert.equal(draft.isDirty(), true);
    assert.equal(draft.applied().effects.livingGlass.values.opacity, 0.90);
});

test("draft preserves sibling effect namespaces untouched across cancel and apply", () => {
    const saved = {
        version: 1,
        effects: {
            vfd: { enabled: true, glow: 0.45, tint: "phosphor", nested: { scanlines: 2 } },
            livingGlass: {
                preset: "jadeTint",
                values: { opacity: 0.78, frost: 0.40, refraction: 0.50, edgeLight: 0.30 },
            },
        },
    };
    const draft = createEffectsDraft(saved);
    assert.equal(draft.isDirty(), false);
    assert.equal(draft.preview().preset, "jadeTint");
    assert.equal(draft.preview().values.opacity, 0.78);

    draft.selectPreset("deeperJade");
    draft.adjust("frost", 0.80);
    draft.cancel();
    assert.deepEqual(draft.applied().effects.vfd, saved.effects.vfd);

    draft.selectPreset("deeperJade");
    draft.adjust("frost", 0.80);
    const next = draft.apply();
    assert.deepEqual(next.effects.vfd, saved.effects.vfd);

    // Deep-clone isolation on sibling namespaces too.
    next.effects.vfd.nested.scanlines = 99;
    assert.equal(draft.applied().effects.vfd.nested.scanlines, 2);
});
