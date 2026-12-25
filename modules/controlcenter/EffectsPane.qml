import qs.components
import qs.components.containers
import qs.services
import "../../config"
import "../../utils/scripts/effectsDraft.mjs" as EffectsDraft
import "../../utils/scripts/keyboardActivation.js" as KeyboardActivation
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root
    anchors.fill: parent

    property url shaderUrl: "qrc:/sitka/shaders/living-glass-shelf.frag.qsb"
    property bool allowSoftwareRenderer: false
    property bool advancedExpanded: false
    property string previewBackdrop: "desktop"
    property var draft: EffectsDraft.createEffectsDraft(Effects.appliedState)
    property string previewPreset: "off"
    property var previewValues: ({})
    property bool previewEnabled: false
    property bool dirty: false
    property bool canReset: false

    readonly property var presetIds: EffectsDraft.EFFECT_CATALOG.livingGlass.presets
    readonly property var parameters: EffectsDraft.EFFECT_CATALOG.livingGlass.parameters

    signal draftSynced()

    function ensureVisible(item: Item): void {
        scroll.cancelFlick();
        const top = item.mapToItem(scroll.contentItem, 0, 0).y;
        const target = top < scroll.contentY ? top : Math.max(scroll.contentY, Math.min(top, top + item.height - scroll.height));
        scroll.contentY = Math.max(0, Math.min(target, scroll.contentHeight - scroll.height));
    }

    function valuesDifferFromDefaults(presetId: string, vals: var): bool {
        const preset = EffectsDraft.LIVING_GLASS_PRESETS[presetId];
        if (!preset || !preset.enabled || !vals) return false;
        for (let i = 0; i < parameters.length; ++i) {
            const k = parameters[i].key;
            if (Math.abs((vals[k] ?? preset.defaults[k]) - preset.defaults[k]) > 1e-6) return true;
        }
        return false;
    }

    function syncFromDraft(): void {
        const p = draft.preview();
        previewPreset = p.preset;
        previewEnabled = p.enabled;
        previewValues = p.values;
        dirty = draft.isDirty();
        canReset = p.enabled && valuesDifferFromDefaults(p.preset, p.values);
        vfdSection.preview = draft.previewVfd();
        draftSynced();
    }

    function selectPreset(id: string): void { if (draft.selectPreset(id)) syncFromDraft(); }
    function adjustParam(key: string, value: real): void { if (draft.adjust(key, value)) syncFromDraft(); }
    function focusSelectedPreset(vfdOnly: bool): void {
        if (vfdOnly) {
            vfdSection.focusSelectedPreset();
            return;
        }
        const button = presetButtons.itemAt(presetIds.indexOf(previewPreset));
        if (button) button.forceActiveFocus();
    }

    function resetDraft(): void {
        if (!canReset || !draft.reset()) return;
        const hadFocus = resetButton.activeFocus;
        syncFromDraft();
        if (hadFocus) advancedToggle.forceActiveFocus();
    }

    function cancelDraft(): void {
        if (!dirty) return;
        const vfdOnly = draft.isVfdDirty() && !draft.isLivingGlassDirty();
        const focused = root.Window.window?.activeFocusItem;
        draft = EffectsDraft.createEffectsDraft(Effects.appliedState);
        syncFromDraft();
        if (focused && !focused.enabled) focusSelectedPreset(vfdOnly);
    }

    function applyDraft(): void {
        if (!dirty) return;
        const hadFocus = applyButton.activeFocus;
        const vfdDirty = draft.isVfdDirty();
        const glassDirty = draft.isLivingGlassDirty();
        const snapshot = draft.apply();
        // Do not replace an independently applied sibling with the draft's old copy.
        const effects = {};
        if (vfdDirty) effects.vfd = snapshot.effects.vfd;
        if (glassDirty) effects.livingGlass = snapshot.effects.livingGlass;
        Effects.apply({ version: snapshot.version, effects });
        draft = EffectsDraft.createEffectsDraft(Effects.appliedState);
        syncFromDraft();
        if (hadFocus) focusSelectedPreset(vfdDirty && !glassDirty);
    }

    Keys.onEscapePressed: event => {
        // Leave a clean pane's Escape to the surrounding shell. A held key
        // that just canceled a draft must not also dismiss the window.
        event.accepted = root.dirty || event.isAutoRepeat;
        if (root.dirty) KeyboardActivation.invoke(event, root.cancelDraft);
    }

    Component.onCompleted: syncFromDraft()
    Connections {
        target: Effects
        function onAppliedStateChanged(): void {
            if (!root.dirty) {
                root.draft = EffectsDraft.createEffectsDraft(Effects.appliedState);
                root.syncFromDraft();
            }
        }
    }

    component ActionButton: EffectsPaneButton {
        compact: contentCol.compact
        onFocused: item => root.ensureVisible(item)
    }

    StyledFlickable {
        id: scroll
        objectName: "effectsScroll"
        anchors.fill: parent; contentWidth: width; contentHeight: contentCol.height; clip: true
        flickableDirection: Flickable.VerticalFlick

        Column {
            id: contentCol
            width: parent.width; spacing: Config.appearance.spacing.normal; padding: Config.appearance.padding.large
            readonly property real innerWidth: Math.max(0, width - 2 * padding)
            readonly property bool compact: innerWidth < 260

            StyledText {
                text: qsTr("Living Glass"); font.bold: true
                color: Colours.palette.m3onSurface; font.pointSize: Config.appearance.font.size.large
            }
            StyledText {
                width: contentCol.innerWidth; wrapMode: Text.Wrap; color: Colours.palette.m3onSurfaceVariant
                text: qsTr("Frost and refract the wallpaper behind the top bar and Quick Settings.")
            }

            RowLayout {
                id: presetRow
                width: contentCol.innerWidth; spacing: Config.appearance.spacing.small
                Repeater {
                    id: presetButtons
                    model: root.presetIds
                    delegate: EffectsPaneButton {
                        compact: contentCol.compact
                        onFocused: item => root.ensureVisible(item)
                        required property string modelData
                        readonly property string presetLabel: EffectsDraft.LIVING_GLASS_PRESETS[modelData].label
                        objectName: "preset:" + modelData
                        Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1; Layout.minimumWidth: 0
                        radio: true; label: qsTr(presetLabel)
                        accessibleName: qsTr("Living Glass preset: %1").arg(label)
                        selected: root.previewPreset === modelData
                        onActivated: root.selectPreset(modelData)
                    }
                }
            }

            RowLayout {
                width: contentCol.innerWidth; spacing: Config.appearance.spacing.small
                StyledText {
                    visible: !contentCol.compact
                    Layout.fillWidth: true; Layout.minimumWidth: 0; wrapMode: Text.Wrap; text: qsTr("Preview"); font.bold: true
                    color: Colours.palette.m3onSurface
                    font.pointSize: Config.appearance.font.size.normal
                }
                Repeater {
                    model: [{ id: "desktop", label: qsTr("Desktop") }, { id: "bright", label: qsTr("Bright") }]
                    delegate: EffectsPaneButton {
                        compact: contentCol.compact
                        onFocused: item => root.ensureVisible(item)
                        required property var modelData
                        objectName: "backdrop:" + modelData.id
                        Layout.fillWidth: contentCol.compact
                        Layout.preferredWidth: 88
                        Layout.minimumWidth: 0; Layout.fillHeight: true
                        radio: true; label: modelData.label
                        accessibleName: qsTr("Preview backdrop: %1").arg(label)
                        selected: root.previewBackdrop === modelData.id
                        onActivated: root.previewBackdrop = modelData.id
                    }
                }
            }

            LivingGlassPreview {
                id: glassPreview
                width: contentCol.innerWidth
                viewportHeight: scroll.height
                compact: contentCol.compact
                previewBackdrop: root.previewBackdrop
                previewPreset: root.previewPreset
                previewValues: root.previewValues
                previewEnabled: root.previewEnabled
                shaderUrl: root.shaderUrl
                allowSoftwareRenderer: root.allowSoftwareRenderer
            }
            Loader { width: contentCol.innerWidth; sourceComponent: glassPreview.sourceLabel }
            Loader {
                width: contentCol.innerWidth; visible: glassPreview.showRendererStatus
                sourceComponent: glassPreview.rendererLabel
            }

            StyledText {
                visible: root.dirty
                width: contentCol.innerWidth; wrapMode: Text.Wrap
                font.pointSize: Config.appearance.font.size.small; color: Colours.palette.m3onSurfaceVariant
                text: qsTr("Unapplied changes. Press Esc to cancel.")
            }

            StyledRect {
                id: advancedToggle; objectName: "advancedToggle"
                width: contentCol.innerWidth; height: 40; radius: Config.appearance.rounding.normal
                color: Colours.tPalette.m3surfaceContainerHigh; enableFillets: false
                border.width: activeFocus ? 2 : 0; border.color: Colours.palette.m3onSurface; activeFocusOnTab: true
                Accessible.role: Accessible.Button; Accessible.name: qsTr("Advanced")
                Accessible.checkable: true; Accessible.checked: root.advancedExpanded; Accessible.onPressAction: toggleAdvanced()
                Keys.onReturnPressed: event => KeyboardActivation.invoke(event, toggleAdvanced)
                Keys.onEnterPressed: event => KeyboardActivation.invoke(event, toggleAdvanced)
                Keys.onSpacePressed: event => KeyboardActivation.invoke(event, toggleAdvanced)
                onActiveFocusChanged: if (activeFocus) root.ensureVisible(advancedToggle)
                function toggleAdvanced(): void { root.advancedExpanded = !root.advancedExpanded; }

                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: Config.appearance.padding.normal; anchors.rightMargin: Config.appearance.padding.normal; spacing: Config.appearance.spacing.small
                    MaterialIcon { text: root.advancedExpanded ? "expand_more" : "chevron_right"; color: Colours.palette.m3onSurface; font.pointSize: Config.appearance.font.size.large }
                    StyledText { Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight; text: qsTr("Advanced"); font.bold: true; color: Colours.palette.m3onSurface }
                    StyledText { visible: !contentCol.compact; text: !root.previewEnabled ? qsTr("Off") : (root.canReset ? qsTr("Modified") : qsTr("Preset defaults")); font.pointSize: Config.appearance.font.size.small; color: Colours.palette.m3onSurfaceVariant }
                }
                StateLayer { radius: advancedToggle.radius; function onClicked(): void { advancedToggle.toggleAdvanced(); } }
            }

            StyledRect {
                id: advancedPanel; objectName: "advancedPanel"
                width: contentCol.innerWidth; visible: root.advancedExpanded
                height: visible ? slidersCol.implicitHeight + Config.appearance.padding.normal * 2 : 0
                radius: Config.appearance.rounding.normal; color: Colours.tPalette.m3surfaceContainerLow

                Column {
                    id: slidersCol
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                    anchors.margins: Config.appearance.padding.normal; spacing: Config.appearance.spacing.normal
                    Repeater {
                        model: root.parameters
                        delegate: Column {
                            id: paramRow; required property var modelData
                            width: slidersCol.width; spacing: Config.appearance.spacing.small / 2
                            function syncSlider(): void {
                                const target = root.previewEnabled && root.previewValues[modelData.key] !== undefined ? root.previewValues[modelData.key] : modelData.default;
                                if (Math.abs(paramSlider.value - target) > 1e-6) paramSlider.value = target;
                            }
                            Component.onCompleted: syncSlider()
                            Connections { target: root; function onDraftSynced(): void { paramRow.syncSlider(); } }
                            RowLayout {
                                width: parent.width
                                StyledText { Layout.fillWidth: true; Layout.minimumWidth: 0; wrapMode: Text.Wrap; text: qsTr(paramRow.modelData.label); color: root.previewEnabled ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant }
                                StyledText { objectName: "value:" + paramRow.modelData.key; text: Math.round(paramSlider.value * 100) + "%"; font.family: Config.appearance.font.family.mono; color: root.previewEnabled ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant }
                            }
                            Slider {
                                id: paramSlider; objectName: "slider:" + paramRow.modelData.key
                                width: parent.width; from: paramRow.modelData.min; to: paramRow.modelData.max
                                stepSize: paramRow.modelData.step; snapMode: Slider.SnapAlways
                                enabled: root.previewEnabled; opacity: enabled ? 1.0 : 0.45
                                activeFocusOnTab: enabled; Accessible.name: qsTr(paramRow.modelData.label)
                                onActiveFocusChanged: if (activeFocus) root.ensureVisible(paramRow)
                                onMoved: root.adjustParam(paramRow.modelData.key, value)
                            }
                        }
                    }
                }
            }

            Rectangle {
                width: contentCol.innerWidth; height: 1; color: Colours.palette.m3outlineVariant
            }

            Item {
                id: vfdSlot
                width: contentCol.innerWidth; height: vfdSection.implicitHeight
            }

            RowLayout {
                width: contentCol.innerWidth; spacing: Config.appearance.spacing.small
                readonly property real buttonWidth: Math.max(0, Math.min(96, (width - 3 * spacing) / 3))
                ActionButton { id: resetButton; objectName: "resetButton"; Layout.fillHeight: true; Layout.preferredWidth: parent.buttonWidth; Layout.minimumWidth: 0; label: qsTr("Reset"); actionEnabled: root.canReset; onActivated: root.resetDraft() }
                Item { Layout.fillWidth: true }
                ActionButton { objectName: "cancelButton"; Layout.fillHeight: true; Layout.preferredWidth: parent.buttonWidth; Layout.minimumWidth: 0; label: qsTr("Cancel"); actionEnabled: root.dirty; onActivated: root.cancelDraft() }
                ActionButton { id: applyButton; objectName: "applyButton"; Layout.fillHeight: true; Layout.preferredWidth: parent.buttonWidth; Layout.minimumWidth: 0; label: qsTr("Apply"); prominent: true; actionEnabled: root.dirty; onActivated: root.applyDraft() }
            }
        }

        // Place VFD before the footer visually without moving the existing
        // Living Glass keyboard path to Reset, Cancel and Apply.
        VfdEffectsSection {
            id: vfdSection
            x: vfdSlot.x; y: vfdSlot.y
            width: vfdSlot.width
            compact: contentCol.compact
            onFocused: item => root.ensureVisible(item)
            onPresetSelected: preset => { if (root.draft.selectVfdPreset(preset)) root.syncFromDraft(); }
            onParameterAdjusted: (key, value) => { if (root.draft.adjustVfd(key, value)) root.syncFromDraft(); }
            onResetRequested: { if (root.draft.resetVfd()) root.syncFromDraft(); }
        }
    }
}
