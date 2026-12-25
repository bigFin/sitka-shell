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

function vfdPreset(id, label, phosphorRgb, wellRgb, accentRgb, defaults) {
    return Object.freeze({ id, label, enabled: true, phosphorRgb: Object.freeze(phosphorRgb),
        wellRgb: Object.freeze(wellRgb), accentRgb: Object.freeze(accentRgb), defaults: Object.freeze(defaults) });
}

export const VFD_PRESETS = Object.freeze({
    off: LIVING_GLASS_PRESETS.off,
    noritakeCyan: vfdPreset("noritakeCyan", "Noritake Cyan",
        [0.38, 0.95, 0.84], [0.035, 0.068, 0.068], [0.68, 1.0, 0.94], { glow: 0.56, grid: 0.44, ghost: 0.28 }),
    jadePhosphor: vfdPreset("jadePhosphor", "Jade Phosphor",
        [0.54, 0.92, 0.74], [0.042, 0.074, 0.062], [0.80, 0.98, 0.86], { glow: 0.48, grid: 0.38, ghost: 0.24 }),
    amberAvionics: vfdPreset("amberAvionics", "Amber Avionics",
        [1.0, 0.72, 0.28], [0.075, 0.052, 0.032], [1.0, 0.88, 0.58], { glow: 0.54, grid: 0.42, ghost: 0.26 }),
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
    vfd: Object.freeze({
        id: "vfd",
        label: "VFD Instruments",
        slot: "instruments",
        input: "readout",
        presets: Object.freeze(Object.keys(VFD_PRESETS)),
        parameters: Object.freeze([
            Object.freeze({ key: "glow", label: "Phosphor glow", min: 0, max: 1, step: 0.02, default: 0.56 }),
            Object.freeze({ key: "grid", label: "Anode mesh", min: 0, max: 1, step: 0.02, default: 0.44 }),
            Object.freeze({ key: "ghost", label: "Unlit segments", min: 0, max: 1, step: 0.02, default: 0.28 }),
        ]),
    }),
});

const ENABLED_PRESETS = EFFECT_CATALOG.livingGlass.presets.filter(id => LIVING_GLASS_PRESETS[id].enabled);
const paramMap = {};
for (const p of EFFECT_CATALOG.livingGlass.parameters) paramMap[p.key] = p;
const PARAM_BY_KEY = Object.freeze(paramMap);
const isValidPresetId = id => typeof id === "string" && hasOwn(LIVING_GLASS_PRESETS, id);
const isEnabledPresetId = id => isValidPresetId(id) && LIVING_GLASS_PRESETS[id].enabled;
const isVfdPresetId = id => typeof id === "string" && hasOwn(VFD_PRESETS, id);
const vfdParameters = EFFECT_CATALOG.vfd.parameters;
const vfdEnabledIds = EFFECT_CATALOG.vfd.presets.filter(id => VFD_PRESETS[id].enabled);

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

function cleanPresetValues(presetId, rawValues, presets = LIVING_GLASS_PRESETS, parameters = EFFECT_CATALOG.livingGlass.parameters) {
    const preset = presets[presetId];
    const source = isPlainObject(rawValues) ? rawValues : null;
    const out = {};
    for (const param of parameters) {
        const raw = source && hasOwn(source, param.key) ? source[param.key] : undefined;
        out[param.key] = cleanParameter(param, raw, preset.defaults[param.key]);
    }
    return out;
}

function cleanVfdValues(id, source) {
    return VFD_PRESETS[id].enabled ? cleanPresetValues(id, source, VFD_PRESETS, vfdParameters) : {};
}

function canonicalVfd(saved) {
    const raw = saved?.effects?.vfd;
    const preset = isPlainObject(raw) && isVfdPresetId(raw.preset) ? raw.preset : "off";
    const presets = {};
    for (const id of vfdEnabledIds) {
        const stored = raw?.presets;
        const source = hasOwn(stored, id) && isPlainObject(stored[id]) ? stored[id] : id === preset ? raw.values : null;
        presets[id] = cleanVfdValues(id, source);
    }
    return { preset, values: Object.assign({}, presets[preset]), presets };
}

export function resolveVfdState(saved) {
    const { preset, values } = canonicalVfd(saved);
    return { preset, values, enabled: VFD_PRESETS[preset].enabled };
}

const rgbHex = rgb => "#" + rgb.map(n => Math.round(n * 255).toString(16).padStart(2, "0")).join("");

export function resolveVfdUniforms(presetId, values) {
    const preset = isVfdPresetId(presetId) ? VFD_PRESETS[presetId] : VFD_PRESETS.off;
    const { phosphorRgb = [0, 0, 0], wellRgb = [0, 0, 0], accentRgb = [0, 0, 0] } = preset;
    const { glow = 0, grid = 0, ghost = 0 } = cleanVfdValues(preset.id, values);
    const ghostRgb = wellRgb.map((channel, i) => channel + (phosphorRgb[i] - channel) * ghost * 0.42);
    return {
        enabled: preset.enabled, preset: preset.id, phosphorRgb, wellRgb, accentRgb,
        phosphorColor: rgbHex(phosphorRgb), wellColor: rgbHex(wellRgb),
        ghostColor: rgbHex(ghostRgb), accentColor: rgbHex(accentRgb), glow, grid, ghost,
    };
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
    // Keep the raw VFD namespace intact until this draft actually changes VFD.
    let committedVfd = canonicalVfd(committed);
    let vfd = cloneJson(committedVfd);
    let replaceLegacyOff = false;
    const isVfdDirty = () => replaceLegacyOff || JSON.stringify(vfd) !== JSON.stringify(committedVfd);
    const isLivingGlassDirty = () => !sameLivingGlass(working.effects.livingGlass, committed.effects.livingGlass);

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
        selectVfdPreset(id) {
            if (!isVfdPresetId(id)) return false;
            replaceLegacyOff = id === "off" && hasOwn(committed.effects, "vfd")
                && !isVfdPresetId(committed.effects.vfd?.preset);
            vfd.preset = id;
            vfd.values = Object.assign({}, vfd.presets[id]);
            return true;
        },
        adjustVfd(key, value) {
            if (!VFD_PRESETS[vfd.preset].enabled || !vfdParameters.some(param => param.key === key)
                || typeof value !== "number" || !Number.isFinite(value)) return false;
            vfd.presets[vfd.preset] = cleanVfdValues(vfd.preset, Object.assign({}, vfd.values, { [key]: value }));
            vfd.values = Object.assign({}, vfd.presets[vfd.preset]);
            return true;
        },
        resetVfd() {
            if (!VFD_PRESETS[vfd.preset].enabled) return false;
            vfd.presets[vfd.preset] = cleanVfdValues(vfd.preset, null);
            vfd.values = Object.assign({}, vfd.presets[vfd.preset]);
            return true;
        },
        previewVfd() {
            return { preset: vfd.preset, enabled: VFD_PRESETS[vfd.preset].enabled, values: Object.assign({}, vfd.values) };
        },
        isVfdDirty,
        isLivingGlassDirty,
        cancel() {
            working = canonicalizeState(committed);
            vfd = cloneJson(committedVfd);
            replaceLegacyOff = false;
        },
        apply() {
            if (isVfdDirty()) working.effects.vfd = cloneJson(vfd);
            committed = canonicalizeState(working);
            working = canonicalizeState(committed);
            committedVfd = cloneJson(vfd);
            replaceLegacyOff = false;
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
            return isLivingGlassDirty() || isVfdDirty();
        },
    };
}
