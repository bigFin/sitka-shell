pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick
import qs.utils
import "../utils/scripts/effectsDraft.mjs" as EffectsDraft

Singleton {
    id: root

    readonly property var appliedState: parseSaved(stateFile.text())
    readonly property string livingGlassPreset: appliedState.effects.livingGlass.preset
    readonly property var livingGlassValues: appliedState.effects.livingGlass.values
    readonly property bool livingGlassEnabled: livingGlassPreset !== "off"
    readonly property var vfdState: EffectsDraft.resolveVfdState(appliedState)
    readonly property string vfdPreset: vfdState.preset
    readonly property var vfdValues: vfdState.values
    readonly property bool vfdEnabled: vfdState.enabled
    readonly property var vfdUniforms: EffectsDraft.resolveVfdUniforms(vfdPreset, vfdValues)

    function parseSaved(raw: string): var {
        if (!raw || !raw.trim())
            return EffectsDraft.createEffectsDraft().applied();
        try {
            const parsed = JSON.parse(raw);
            return EffectsDraft.createEffectsDraft(parsed).applied();
        } catch (err) {
            return EffectsDraft.createEffectsDraft().applied();
        }
    }

    function persist(canonical: var): var {
        const serialized = JSON.stringify(canonical, null, 2) + "\n";
        if (stateFile.text() !== serialized)
            stateFile.setText(serialized);
        return canonical;
    }

    function apply(snapshot: var): var {
        const source = snapshot && typeof snapshot === "object" ? snapshot : {};
        const baseEffects = appliedState && appliedState.effects ? appliedState.effects : {};
        const mergedEffects = Object.create(null);
        for (const key of Object.keys(baseEffects))
            mergedEffects[key] = baseEffects[key];
        if (source.effects && typeof source.effects === "object") {
            for (const key of Object.keys(source.effects))
                mergedEffects[key] = source.effects[key];
        }
        const canonical = EffectsDraft.createEffectsDraft({
            version: source.version,
            effects: mergedEffects
        }).applied();
        return persist(canonical);
    }

    function setLivingGlassPreset(id: string): bool {
        const draft = EffectsDraft.createEffectsDraft(appliedState);
        if (!draft.selectPreset(id))
            return false;
        persist(draft.apply());
        return true;
    }

    function resetLivingGlass(): bool {
        const draft = EffectsDraft.createEffectsDraft(appliedState);
        if (!draft.reset())
            return false;
        persist(draft.apply());
        return true;
    }

    function createDraft(): var {
        return EffectsDraft.createEffectsDraft(appliedState);
    }

    function setVfdPreset(id: string): bool {
        const draft = createDraft();
        if (!draft.selectVfdPreset(id))
            return false;
        persist(draft.apply());
        return true;
    }

    function resetVfd(): bool {
        const draft = createDraft();
        if (!draft.resetVfd())
            return false;
        persist(draft.apply());
        return true;
    }

    FileView {
        id: stateFile
        path: `${Paths.state}/effects.json`
        blockLoading: true
        blockWrites: true
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onSaveFailed: error => console.warn("Could not save Effects state:", error)
    }

    IpcHandler {
        target: "effects"

        function getPreset(): string { return root.livingGlassPreset; }
        function setPreset(id: string): bool { return root.setLivingGlassPreset(id); }
        function isEnabled(): bool { return root.livingGlassEnabled; }
        function reset(): bool { return root.resetLivingGlass(); }
        function disable(): bool { return root.setLivingGlassPreset("off"); }
        function getVfdPreset(): string { return root.vfdPreset; }
        function setVfdPreset(id: string): bool { return root.setVfdPreset(id); }
        function isVfdEnabled(): bool { return root.vfdEnabled; }
        function resetVfd(): bool { return root.resetVfd(); }
        function disableVfd(): bool { return root.setVfdPreset("off"); }
        function getState(): string { return JSON.stringify(root.appliedState); }
    }
}
