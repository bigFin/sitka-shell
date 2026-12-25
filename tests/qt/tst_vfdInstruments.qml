import QtQuick
import QtTest
import Fixture
import "components/effects"
import "modules/bar"
import "modules/controlcenter"
import "modules/dashboard"
import "modules/dashboard/dash"
import "modules/osd"

TestCase {
    id: root
    name: "VfdInstruments"
    when: windowShown
    visible: true
    width: 640
    height: 820

    TestConfig { id: config }
    Component { id: wellComponent; VfdWell { width: 180; height: 60 } }
    Component { id: instrumentComponent; Instrument { width: 30; height: 150; label: "Volume"; glyph: "V"; reading: 0.42 } }
    Component { id: paneComponent; EffectsPane { anchors.fill: parent; shaderUrl: "" } }
    Component {
        id: loadComponent
        LoadReadings {
            slotsAvailable: 1; slotWidth: 84; labelFont: Qt.font({ family: "monospace", pixelSize: 12 })
            telemetry: ({ showCpu: true, showMemory: true, showGpu: true })
        }
    }
    Component { id: perfComponent; Performance {} }
    Component { id: resourcesComponent; Resources {} }

    function init() {
        Effects.resetForTest({ effects: {
            livingGlass: { preset: "jadeTint" }, vfd: { enabled: true, glow: 0.42, nested: { old: true } }, future: { keep: 5 }
        } });
        SystemUsage.cpuState = { available: true, stale: false };
    }

    function luminance(colour) {
        function linear(c) { return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4); }
        return 0.2126 * linear(colour.r) + 0.7152 * linear(colour.g) + 0.0722 * linear(colour.b);
    }

    function contrast(foreground, backing) {
        return (luminance(foreground) + 0.05) / (luminance(backing) + 0.05);
    }

    function press(item, key) {
        verify(item && item.visible && item.enabled);
        item.forceActiveFocus();
        verify(item.activeFocus);
        keyClick(key ?? Qt.Key_Return);
    }

    function test_wellFallbackAndAllocation() {
        const well = createTemporaryObject(wellComponent, root);
        verify(well && !well.enabled);
        compare(well.active, false);
        compare(findChild(well, "vfdShader"), null);
        compare(findChild(well, "vfdFallback"), null);

        // An empty URL forces fallback even when the suite runs with RHI.
        well.shaderUrl = "";
        for (const preset of ["noritakeCyan", "amberAvionics", "jadePhosphor"]) {
            verify(Effects.setVfdPreset(preset));
            compare(well.uniforms.preset, preset);
            compare(well.rendering, false);
            compare(findChild(well, "vfdShader"), null);
            verify(findChild(well, "vfdFallback").visible);
            waitForRendering(well, 300);
            const pixel = grabImage(well).pixel(90, 30);
            verify(Qt.colorEqual(pixel, well.wellColor));
            verify(contrast(well.phosphorColor, pixel) > 7);
            verify(contrast(well.accentColor, pixel) > 7);
            verify(contrast(well.dimColor, pixel) > 7);
        }
        well.visible = false;
        tryVerify(() => !findChild(well, "vfdFallback"));
        well.visible = true;
        verify(findChild(well, "vfdFallback"));
        verify(Effects.ipc.disableVfd());
        compare(well.active, false);
        tryVerify(() => !findChild(well, "vfdFallback"));
    }

    function test_shaderBackendAndRecovery() {
        const well = createTemporaryObject(wellComponent, root);
        verify(Effects.setVfdPreset("noritakeCyan"));
        if (!String(config.shaderUrl)) {
            compare(well.rendererSupported, false);
            compare(findChild(well, "vfdShader"), null);
            verify(findChild(well, "vfdFallback"));
            return;
        }

        tryCompare(well, "rendering", true);
        const shader = findChild(well, "vfdShader");
        verify(shader);
        waitForRendering(well, 300);
        const rendered = grabImage(well);
        verify(luminance(rendered.pixel(90, 30)) > luminance(rendered.pixel(90, 1)));
        verify(contrast(well.phosphorColor, rendered.pixel(90, 30)) > 7);
        ignoreWarning("qUncompress: Input data is corrupted");
        ignoreWarning("Attempted to deserialize QShader with unknown version 0.");
        ignoreWarning(/ShaderEffect: shader preparation failed for .*bad-vfd\.qsb/);
        ignoreWarning(/ShaderEffect: Failed to deserialize QShader from .*bad-vfd\.qsb\./);
        well.shaderUrl = config.badShaderUrl;
        tryCompare(well, "rendering", false);
        verify(findChild(well, "vfdFallback"));
        well.shaderUrl = config.shaderUrl;
        tryCompare(well, "rendering", true);
        well.active = false;
        tryVerify(() => !findChild(well, "vfdShader"));
    }

    function test_osdOffAndAllPresets() {
        const osd = createTemporaryObject(instrumentComponent, root);
        const digits = findChild(osd, "osdReadout");
        const slot = findChild(osd, "osdSlot0");
        const fill = findChild(osd, "osdFill0");
        const scale = findChild(osd, "osdScale");
        verify(osd && digits && slot && fill);
        compare(osd.vfdInk, null);
        const stock = [digits, slot, fill].map(item => String(item.color));
        const topPadding = osd.topPadding;
        const bottomPadding = osd.bottomPadding;

        for (const preset of ["noritakeCyan", "amberAvionics", "jadePhosphor"]) {
            verify(Effects.ipc.setVfdPreset(preset));
            compare(Effects.ipc.getVfdPreset(), preset);
            verify(Effects.ipc.isVfdEnabled());
            const well = osd.vfdInk;
            verify(well && !well.enabled);
            compare(digits.color, well.phosphorColor);
            compare(slot.color, well.ghostColor);
            compare(fill.color, well.phosphorColor);
            verify(!Qt.colorEqual(digits.color, stock[0]));
            compare(digits.text, "42%");
            compare(scale.slots, 10);
            compare(osd.topPadding, topPadding);
            compare(osd.bottomPadding, bottomPadding);
        }
        mouseClick(osd, osd.width / 2, topPadding + scale.height / 4);
        verify(Math.abs(osd.value - 0.75) <= 0.02);
        osd.muted = true;
        compare(findChild(osd, "osdMute").visible, true);
        compare(fill.height, 0);
        compare(osd.vfdInk.activity, 0);
        osd.available = false;
        compare(digits.text, "—");
        compare(osd.enabled, false);
        verify(Effects.ipc.disableVfd());
        compare(osd.vfdInk, null);
        compare([digits, slot, fill].map(item => String(item.color)), stock);
    }

    function test_barAndDashboardLeasesAndHiddenWells() {
        const load = createTemporaryObject(loadComponent, root);
        const cpu = findChild(load, "cpuReading");
        const perf = createTemporaryObject(perfComponent, root);
        const resources = createTemporaryObject(resourcesComponent, root);
        compare(SystemUsage.leases.cpu, 3);
        compare(cpu.width, 84);
        compare(cpu.text, "CPU 42%");
        compare(findChild(cpu, "vfdFallback"), null);
        verify(Effects.setVfdPreset("amberAvionics"));
        const wellItem = String(config.shaderUrl) ? "vfdShader" : "vfdFallback";
        verify(findChild(cpu, wellItem));
        verify(findChild(perf, wellItem));
        verify(findChild(resources, wellItem));
        compare(cpu.width, 84);
        compare(SystemUsage.leases.cpu, 3);

        SystemUsage.cpuState = { available: true, stale: true };
        compare(cpu.text, "CPU 42%*");
        SystemUsage.cpuState = { available: false, stale: false };
        compare(cpu.text, "CPU —");
        perf.active = false;
        resources.visible = false;
        tryVerify(() => !findChild(perf, wellItem) && !findChild(resources, wellItem));
        resources.active = false;
        compare(SystemUsage.leases.cpu, 1);
        resources.active = true;
        resources.visible = true;
        verify(findChild(resources, wellItem));
        verify(Effects.ipc.disableVfd());
        tryVerify(() => !findChild(cpu, wellItem) && !findChild(resources, wellItem));
        compare(SystemUsage.leases.cpu, 2);
    }

    function test_paneDraftFlow() {
        const pane = createTemporaryObject(paneComponent, root);
        const stage = findChild(pane, "vfdPreviewStage");
        const well = findChild(stage, "vfdPreviewWell");
        const cyan = findChild(pane, "vfdPreset:noritakeCyan");
        const amber = findChild(pane, "vfdPreset:amberAvionics");
        const off = findChild(pane, "vfdPreset:off");
        const toggle = findChild(pane, "vfdAdvancedToggle");
        const slider = findChild(pane, "vfdSlider:glow");
        const reset = findChild(pane, "vfdResetButton");
        verify(stage && well && slider);
        compare(off.Accessible.checked, true);
        compare(well.active, false);
        press(toggle);
        verify(!slider.enabled);
        press(cyan, Qt.Key_Space);
        compare(cyan.Accessible.checked, true);
        compare(well.uniforms.preset, "noritakeCyan");
        compare(slider.value, 0.56);
        press(slider, Qt.Key_Right);
        compare(well.uniforms.glow, 0.58);
        press(reset);
        compare(well.uniforms.glow, 0.56);
        press(slider, Qt.Key_Right);
        compare(Effects.applyCalls, 0);
        compare(Effects.vfdEnabled, false);
        press(findChild(pane, "cancelButton"));
        compare(well.active, false);
        compare(slider.enabled, false);
        compare(Effects.appliedState.effects.vfd.nested.old, true);

        press(amber);
        press(findChild(pane, "vfdSlider:grid"), Qt.Key_Right);
        press(findChild(pane, "vfdSlider:ghost"), Qt.Key_Left);
        compare(well.uniforms.grid, 0.44);
        compare(well.uniforms.ghost, 0.24);
        Effects.apply({ effects: { livingGlass: { preset: "deeperJade" } } });
        press(findChild(pane, "applyButton"));
        compare(Effects.applyCalls, 2);
        compare(Effects.vfdPreset, "amberAvionics");
        compare(Effects.vfdValues.grid, 0.44);
        compare(Effects.vfdValues.ghost, 0.24);
        compare(Effects.livingGlassPreset, "deeperJade");
        compare(Effects.appliedState.effects.future.keep, 5);
        verify(!pane.dirty);
        verify(Effects.ipc.resetVfd());
        compare(well.uniforms.grid, 0.42);
        press(off);
        press(findChild(pane, "applyButton"));
        verify(!Effects.vfdEnabled);
        compare(Effects.livingGlassPreset, "deeperJade");
    }
}
