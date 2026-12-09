import QtQuick
import QtTest
import Fixture
import "modules/controlcenter"

TestCase {
    id: testCase
    name: "EffectsPane"
    when: windowShown
    visible: true
    width: 640
    height: 820

    Component {
        id: paneComponent
        EffectsPane {
            anchors.fill: parent
            shaderUrl: ""
        }
    }

    function init() {
        Wallpapers.current = "";
        Effects.resetForTest({
            version: 1,
            effects: {
                livingGlass: { preset: "off" },
                vfd: { enabled: true, glow: 0.42 }
            }
        });
    }

    function openPane() {
        const pane = createTemporaryObject(paneComponent, testCase);
        verify(pane);
        waitForRendering(pane);
        return pane;
    }

    function activate(item, key) {
        verify(item !== null && item !== undefined);
        verify(item.visible && item.enabled);
        item.forceActiveFocus();
        keyClick(key ?? Qt.Key_Return);
    }

    function test_presetSelectionAndBackdropPreviewWithoutApply() {
        const pane = openPane();
        const glass = findChild(pane, "previewGlass");
        const stockBacking = findChild(pane, "stockSurfaceBacking");
        const desktopFallback = findChild(pane, "desktopFallbackBackdrop");
        const brightBackdrop = findChild(pane, "brightBackdrop");

        compare(pane.previewPreset, "off");
        compare(pane.previewEnabled, false);
        compare(pane.dirty, false);
        compare(pane.advancedExpanded, false);
        compare(glass.active, false);
        compare(glass.uniforms.enabled, false);
        compare(stockBacking.visible, true);
        compare(desktopFallback.visible, true);
        compare(brightBackdrop.visible, false);

        // Selecting Jade Tint updates live draft & preview uniforms without calling Effects.apply.
        const jadeBtn = findChild(pane, "preset:jadeTint");
        compare(jadeBtn.Accessible.role, Accessible.RadioButton);
        compare(jadeBtn.Accessible.checked, false);
        activate(jadeBtn, Qt.Key_Space);

        compare(pane.previewPreset, "jadeTint");
        compare(pane.previewEnabled, true);
        compare(pane.dirty, true);
        compare(pane.canReset, false);
        compare(jadeBtn.Accessible.checked, true);
        compare(glass.active, true);
        compare(glass.preset, "jadeTint");
        compare(glass.uniforms.enabled, true);
        compare(glass.uniforms.frost, 0.50);
        compare(Effects.applyCalls, 0);
        compare(Effects.appliedState.effects.livingGlass.preset, "off");

        // Toggling Desktop vs Bright backdrop updates preview stage state without modifying applied state.
        const brightBtn = findChild(pane, "backdrop:bright");
        const desktopBtn = findChild(pane, "backdrop:desktop");
        activate(brightBtn);
        compare(pane.previewBackdrop, "bright");
        compare(brightBackdrop.visible, true);
        compare(desktopFallback.visible, false);

        activate(desktopBtn);
        compare(pane.previewBackdrop, "desktop");
        compare(brightBackdrop.visible, false);
        compare(desktopFallback.visible, true);
        compare(Effects.applyCalls, 0);
    }

    function test_advancedSlidersResetCancelApplyAndOff() {
        const pane = openPane();
        const toggle = findChild(pane, "advancedToggle");
        const panel = findChild(pane, "advancedPanel");
        const resetBtn = findChild(pane, "resetButton");
        const cancelBtn = findChild(pane, "cancelButton");
        const applyBtn = findChild(pane, "applyButton");
        const glass = findChild(pane, "previewGlass");

        compare(panel.visible, false);
        activate(toggle);
        compare(pane.advancedExpanded, true);
        compare(panel.visible, true);

        // Exactly the 4 declared sliders exist; no corner-frost slider.
        const opacitySlider = findChild(pane, "slider:opacity");
        const frostSlider = findChild(pane, "slider:frost");
        const refractionSlider = findChild(pane, "slider:refraction");
        const edgeLightSlider = findChild(pane, "slider:edgeLight");
        verify(opacitySlider && frostSlider && refractionSlider && edgeLightSlider);
        compare(findChild(pane, "slider:cornerFrost"), null);

        // While preset is Off, sliders are disabled.
        compare(opacitySlider.enabled, false);
        compare(frostSlider.enabled, false);
        compare(refractionSlider.enabled, false);
        compare(edgeLightSlider.enabled, false);
        compare(resetBtn.enabled, false);
        compare(cancelBtn.enabled, false);
        compare(applyBtn.enabled, false);

        // Select Jade Tint -> sliders enable at preset defaults.
        activate(findChild(pane, "preset:jadeTint"));
        compare(frostSlider.enabled, true);
        compare(frostSlider.value, 0.50);
        compare(findChild(pane, "value:frost").text, "50%");
        compare(resetBtn.enabled, false);
        compare(cancelBtn.enabled, true);
        compare(applyBtn.enabled, true);

        // Adjust frost slider via keyboard -> marks dirty, updates draft & live uniforms, never calls Effects.apply.
        frostSlider.forceActiveFocus();
        keyClick(Qt.Key_Right);
        keyClick(Qt.Key_Right);
        fuzzyCompare(frostSlider.value, 0.54, 1e-6);
        fuzzyCompare(pane.previewValues.frost, 0.54, 1e-6);
        fuzzyCompare(glass.uniforms.frost, 0.54, 1e-6);
        compare(findChild(pane, "value:frost").text, "54%");
        compare(pane.dirty, true);
        compare(resetBtn.enabled, true);
        compare(Effects.applyCalls, 0);

        // Reset restores preset defaults without changing preset to off.
        activate(resetBtn);
        compare(pane.previewPreset, "jadeTint");
        fuzzyCompare(pane.previewValues.frost, 0.50, 1e-6);
        fuzzyCompare(frostSlider.value, 0.50, 1e-6);
        compare(resetBtn.enabled, false);
        compare(Effects.applyCalls, 0);

        // Cancel discards draft and restores last applied state (dirty === false).
        activate(cancelBtn);
        compare(pane.dirty, false);
        compare(pane.previewPreset, "off");
        compare(frostSlider.enabled, false);
        compare(glass.active, false);
        compare(Effects.applyCalls, 0);

        // Select Deeper Jade, adjust refraction, and Apply -> commits and preserves sibling namespaces.
        activate(findChild(pane, "preset:deeperJade"));
        refractionSlider.forceActiveFocus();
        keyClick(Qt.Key_Right);
        fuzzyCompare(pane.previewValues.refraction, 0.52, 1e-6);
        compare(pane.dirty, true);
        activate(applyBtn);

        compare(Effects.applyCalls, 1);
        compare(pane.dirty, false);
        compare(Effects.appliedState.effects.livingGlass.preset, "deeperJade");
        fuzzyCompare(Effects.appliedState.effects.livingGlass.values.refraction, 0.52, 1e-6);
        compare(Effects.appliedState.effects.vfd.enabled, true);
        compare(Effects.appliedState.effects.vfd.glow, 0.42);

        // Switching to Off disables sliders and disables preview glass.
        activate(findChild(pane, "preset:off"));
        compare(pane.previewPreset, "off");
        compare(pane.previewEnabled, false);
        compare(pane.dirty, true);
        compare(opacitySlider.enabled, false);
        compare(frostSlider.enabled, false);
        compare(refractionSlider.enabled, false);
        compare(edgeLightSlider.enabled, false);
        compare(glass.active, false);
        compare(glass.uniforms.enabled, false);
        compare(resetBtn.enabled, false);
    }

    function test_externalAppliedStateSyncWhenClean() {
        const pane = openPane();
        compare(pane.previewPreset, "off");
        Effects.apply({ version: 1, effects: { livingGlass: { preset: "jadeTint" } } });
        compare(pane.previewPreset, "jadeTint");
        compare(pane.dirty, false);
    }
}
