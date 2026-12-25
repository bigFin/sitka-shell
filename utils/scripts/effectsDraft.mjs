// Pure settings draft and shader uniform resolver for Appearance -> Effects.
// Safe for both Node tests and Qt 6 QML (no Node/DOM APIs).

const hasOwn = (obj, key) =>
    obj !== null && obj !== undefined && typeof obj === "object"
    && Object.prototype.hasOwnProperty.call(obj, key);
const FORBIDDEN_KEYS = new Set(["__proto__", "constructor", "prototype"]);
const isPlainObject = v => v !== null && typeof v === "object" && !Array.isArray(v);
const roundTo = (v, d = 6) => Number(v.toFixed(d));

function cloneJson(value) {
    if (value === null || typeof value !== "object") return value;
    if (Array.isArray(value)) return value.map(cloneJson);
    const out = {};
    for (const key of Object.keys(value)) {
        if (FORBIDDEN_KEYS.has(key) || !hasOwn(value, key)) continue;
        if (value[key] !== undefined) out[key] = cloneJson(value[key]);
    }
    return out;
}

export const LIVING_GLASS_PRESETS = Object.freeze({
    off: Object.freeze({ id: "off", label: "Off", enabled: false, defaults: Object.freeze({}) }),
    jadeTint: Object.freeze({
        id: "jadeTint",
        label: "Jade Tint",
        enabled: true,
        barRgb: Object.freeze([0.30, 0.407, 0.416]),
        drawerRgb: Object.freeze([0.15, 0.257, 0.231]),
        drawerAlphaOffset: 0.09,
        lipWidth: 6.0,
        depthRampPx: 24.0,
        cornerRadius: 7.0,
        defaults: Object.freeze({ opacity: 0.72, frost: 0.50, refraction: 0.69, edgeLight: 0.48 }),
    }),
    deeperJade: Object.freeze({
        id: "deeperJade",
        label: "Deeper Jade",
        enabled: true,
        barRgb: Object.freeze([0.22, 0.33, 0.33]),
        drawerRgb: Object.freeze([0.11, 0.21, 0.19]),
        drawerAlphaOffset: 0.06,
        lipWidth: 6.0,
        depthRampPx: 24.0,
        cornerRadius: 7.0,
        defaults: Object.freeze({ opacity: 0.84, frost: 0.65, refraction: 0.50, edgeLight: 0.36 }),
    }),
});

export const EFFECT_CATALOG = Object.freeze({
    livingGlass: Object.freeze({
        id: "livingGlass",
        label: "Living Glass",
        slot: "shelf",
        input: "wallpaper",
        presets: Object.freeze(["off", "jadeTint", "deeperJade"]),
        parameters: Object.freeze([
            Object.freeze({ key: "opacity", label: "Glass opacity", min: 0.62, max: 0.94, step: 0.01, default: 0.72 }),
            Object.freeze({ key: "frost", label: "Frost", min: 0.0, max: 1.0, step: 0.02, default: 0.50 }),
            Object.freeze({ key: "refraction", label: "Refraction", min: 0.0, max: 1.0, step: 0.02, default: 0.69 }),
            Object.freeze({ key: "edgeLight", label: "Edge light", min: 0.0, max: 1.0, step: 0.02, default: 0.48 }),
        ]),
    }),
});

const ENABLED_PRESETS = EFFECT_CATALOG.livingGlass.presets.filter(id => LIVING_GLASS_PRESETS[id].enabled);
const paramMap = {};
for (const p of EFFECT_CATALOG.livingGlass.parameters) paramMap[p.key] = p;
const PARAM_BY_KEY = Object.freeze(paramMap);
const isValidPresetId = id => typeof id === "string" && hasOwn(LIVING_GLASS_PRESETS, id);
const isEnabledPresetId = id => isValidPresetId(id) && LIVING_GLASS_PRESETS[id].enabled;

// Light themes use warm vellum and a dusty-rose rim for dark foreground ink.
const VELLUM_BAR = Object.freeze([0.98, 0.93, 0.87]);
const VELLUM_DRAWER = Object.freeze([0.94, 0.85, 0.79]);
const VELLUM_RIM = Object.freeze([0.73, 0.48, 0.52]);
const JADE_RIM = Object.freeze([0.68, 0.83, 0.73]);

function cleanParameter(param, rawValue, presetDefault) {
    if (typeof rawValue !== "number" || !Number.isFinite(rawValue))
        return roundTo(Math.max(param.min, Math.min(presetDefault, param.max)), 8);
    const bounded = Math.max(param.min, Math.min(rawValue, param.max));
    if (Math.abs(bounded - presetDefault) <= 1e-9)
        return roundTo(presetDefault, 8);
    const stepped = param.min + Math.round((bounded - param.min) / param.step) * param.step;
    return roundTo(Math.max(param.min, Math.min(param.max, stepped)), 8);
}

function cleanPresetValues(presetId, rawValues) {
    const preset = LIVING_GLASS_PRESETS[presetId];
    const source = isPlainObject(rawValues) ? rawValues : null;
    const out = {};
    for (const param of EFFECT_CATALOG.livingGlass.parameters) {
        const raw = source && hasOwn(source, param.key) ? source[param.key] : undefined;
        out[param.key] = cleanParameter(param, raw, preset.defaults[param.key]);
    }
    return out;
}

function canonicalizeState(saved) {
    const root = isPlainObject(saved) ? saved : {};
    const savedEffects = isPlainObject(root.effects) ? root.effects : {};
    const effects = {};

    for (const key of Object.keys(savedEffects)) {
        if (key === "livingGlass" || FORBIDDEN_KEYS.has(key) || !hasOwn(savedEffects, key)) continue;
        if (savedEffects[key] !== undefined) effects[key] = cloneJson(savedEffects[key]);
    }

    const savedLg = hasOwn(savedEffects, "livingGlass") && isPlainObject(savedEffects.livingGlass)
        ? savedEffects.livingGlass : {};
    const preset = isValidPresetId(savedLg.preset) ? savedLg.preset : "off";
    const savedPresets = hasOwn(savedLg, "presets") && isPlainObject(savedLg.presets)
        ? savedLg.presets : null;
    const savedValues = hasOwn(savedLg, "values") && isPlainObject(savedLg.values)
        ? savedLg.values : null;

    const presets = {};
    for (const id of ENABLED_PRESETS) {
        let source = null;
        if (savedPresets && hasOwn(savedPresets, id) && isPlainObject(savedPresets[id]))
            source = savedPresets[id];
        else if (preset === id && savedValues)
            source = savedValues;
        presets[id] = cleanPresetValues(id, source);
    }

    effects.livingGlass = {
        preset,
        values: isEnabledPresetId(preset) ? Object.assign({}, presets[preset]) : {},
        presets,
    };
    return { version: 1, effects };
}

function sameLivingGlass(a, b) {
    if (a.preset !== b.preset) return false;
    for (const id of ENABLED_PRESETS) {
        for (const param of EFFECT_CATALOG.livingGlass.parameters) {
            if (a.presets[id][param.key] !== b.presets[id][param.key]) return false;
        }
    }
    return true;
}

export function resolveLivingGlassUniforms(presetId, values, options = {}) {
    if (!isEnabledPresetId(presetId)) {
        return {
            enabled: false,
            preset: "off",
            barTint: [0, 0, 0, 0],
            drawerTint: [0, 0, 0, 0],
            optics: [0, 0, 0, 0],
            frost: 0,
            cornerRadius: 0,
            inkLimitStrength: 0,
            inkLiftStrength: 0,
            rimRgb: [0, 0, 0],
        };
    }

    const preset = LIVING_GLASS_PRESETS[presetId];
    const clean = cleanPresetValues(presetId, values);
    const isDarkTheme = options?.isDarkTheme !== false;
    const barAlpha = roundTo(clean.opacity, 6);
    const drawerAlpha = roundTo(
        Math.max(0.76, Math.min(0.96, clean.opacity + preset.drawerAlphaOffset)), 6
    );

    return {
        enabled: true,
        preset: preset.id,
        barTint: [...(isDarkTheme ? preset.barRgb : VELLUM_BAR), barAlpha],
        drawerTint: [...(isDarkTheme ? preset.drawerRgb : VELLUM_DRAWER), drawerAlpha],
        optics: [preset.lipWidth, roundTo(clean.refraction * 16.0, 1), roundTo(clean.edgeLight * 0.75, 6), preset.depthRampPx],
        frost: roundTo(clean.frost, 6),
        cornerRadius: preset.cornerRadius,
        inkLimitStrength: isDarkTheme ? 1.0 : 0.0,
        inkLiftStrength: isDarkTheme ? 0.0 : 1.0,
        rimRgb: isDarkTheme ? JADE_RIM : VELLUM_RIM,
    };
}

export function createEffectsDraft(saved = {}) {
    let committed = canonicalizeState(saved);
    let working = canonicalizeState(committed);

    return {
        selectPreset(id) {
            if (!isValidPresetId(id)) return false;
            const lg = working.effects.livingGlass;
            lg.preset = id;
            lg.values = isEnabledPresetId(id) ? Object.assign({}, lg.presets[id]) : {};
            return true;
        },
        adjust(key, value) {
            const lg = working.effects.livingGlass;
            if (!isEnabledPresetId(lg.preset)) return false;
            if (typeof key !== "string" || !hasOwn(PARAM_BY_KEY, key)) return false;
            if (typeof value !== "number" || !Number.isFinite(value)) return false;
            const next = Object.assign({}, lg.presets[lg.preset], { [key]: value });
            lg.presets[lg.preset] = cleanPresetValues(lg.preset, next);
            lg.values = Object.assign({}, lg.presets[lg.preset]);
            return true;
        },
        reset() {
            const lg = working.effects.livingGlass;
            if (!isEnabledPresetId(lg.preset)) return false;
            lg.presets[lg.preset] = cleanPresetValues(lg.preset, null);
            lg.values = Object.assign({}, lg.presets[lg.preset]);
            return true;
        },
        cancel() {
            working = canonicalizeState(committed);
        },
        apply() {
            committed = canonicalizeState(working);
            working = canonicalizeState(committed);
            return canonicalizeState(committed);
        },
        preview() {
            const lg = working.effects.livingGlass;
            const enabled = isEnabledPresetId(lg.preset);
            return { preset: lg.preset, enabled, values: enabled ? Object.assign({}, lg.presets[lg.preset]) : {} };
        },
        applied() {
            return canonicalizeState(committed);
        },
        isDirty() {
            return !sameLivingGlass(working.effects.livingGlass, committed.effects.livingGlass);
        },
    };
}
