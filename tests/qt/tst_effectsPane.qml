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
    property int bubbledEscapes: 0

    Keys.onEscapePressed: bubbledEscapes++
    TestConfig { id: config }
    Rectangle { anchors.fill: parent; color: Colours.palette.m3surface }
    Item { id: beforePane; activeFocusOnTab: true }

    Component {
        id: paneComponent
        EffectsPane {
            anchors.fill: parent
            shaderUrl: config.shaderUrl
        }
    }

    function init() {
        width = 640;
        height = 820;
        bubbledEscapes = 0;
        Colours.light = false;
        Wallpapers.current = "";
        Effects.resetForTest({
            version: 1,
            effects: {
                livingGlass: { preset: "off" },
                vfd: { enabled: true, glow: 0.42 }
            }
        });
    }

    function openPane(props) {
        const pane = createTemporaryObject(paneComponent, testCase, props ?? {});
        verify(pane);
        waitForRendering(pane, 300);
        return pane;
    }

    function activate(item, key) {
        verify(item !== null && item !== undefined);
        verify(item.visible && item.enabled);
        item.forceActiveFocus();
        verify(item.activeFocus);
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

    function test_wallpaperDecodeAndRecovery() {
        const pane = openPane({ allowSoftwareRenderer: String(config.shaderUrl) === "" });
        const stage = findChild(pane, "previewStage");
        const glass = findChild(pane, "previewGlass");
        const image = findChild(pane, "desktopWallpaperImage");
        const fallback = findChild(pane, "desktopFallbackBackdrop");
        const caption = findChild(pane, "previewSourceLabel");
        const shaderExpected = String(config.shaderUrl) !== "";
        const stockUnderBar = grabImage(stage).pixel(60, 18);

        activate(findChild(pane, "preset:jadeTint"));
        compare(glass.liveFeedReady, true);
        tryCompare(glass, "rendering", shaderExpected);
        waitForRendering(stage, 300);
        const sample = grabImage(stage).pixel(30, 112);
        const sampleUnderBar = grabImage(stage).pixel(60, 18);
        if (shaderExpected) verify(!Qt.colorEqual(sampleUnderBar, stockUnderBar));

        for (const path of [config.missing, config.unreadable]) {
            ignoreWarning(/QML QQuickImage: (Cannot open|Error decoding): .*\/(missing|unreadable)\.ppm.*/);
            Wallpapers.current = path;
            tryCompare(image, "status", Image.Error);
            compare(image.visible, false);
            compare(fallback.visible, true);
            verify(caption.visible && caption.text.includes("unavailable"));
            compare(glass.liveFeedReady, true);
            compare(glass.wantsStaticWallpaper, false);
            tryCompare(glass, "rendering", shaderExpected);
            compare(grabImage(stage).pixel(30, 112), sample);
            compare(grabImage(stage).pixel(60, 18), sampleUnderBar);
        }

        Wallpapers.current = config.wallpaperPath;
        tryCompare(image, "status", Image.Ready);
        compare(fallback.visible, false);
        compare(caption.text, "Desktop wallpaper");
        tryVerify(() => Qt.colorEqual(grabImage(stage).pixel(30, 112), "#ff1f30"));
        if (shaderExpected)
            tryVerify(() => !Qt.colorEqual(grabImage(stage).pixel(60, 18), sampleUnderBar));

        Wallpapers.current = config.wallpaperUrl;
        tryCompare(image, "status", Image.Ready);
        tryVerify(() => Qt.colorEqual(grabImage(stage).pixel(30, 112), "#1f4eee"));

        const bright = findChild(pane, "backdrop:bright");
        mouseClick(bright, bright.width / 2, bright.height / 2);
        compare(pane.previewBackdrop, "bright");
        compare(caption.text, "Bright sample");
        if (shaderExpected) {
            compare(glass.rendering, true);
            verify(!findChild(pane, "previewRendererLabel").visible);
        } else {
            verify(findChild(pane, "previewRendererLabel").visible);
        }
        activate(findChild(pane, "backdrop:desktop"));
        tryCompare(image, "status", Image.Ready);
        compare(caption.text, "Desktop wallpaper");
        compare(Effects.applyCalls, 0);
    }

    function test_compactKeyboardPreviewAndCancel() {
        width = 240;
        height = 410;
        const pane = openPane();
        const scroll = findChild(pane, "effectsScroll");
        const off = findChild(pane, "preset:off");
        const jade = findChild(pane, "preset:jadeTint");
        const desktop = findChild(pane, "backdrop:desktop");
        const bright = findChild(pane, "backdrop:bright");
        const advanced = findChild(pane, "advancedToggle");
        const opacity = findChild(pane, "slider:opacity");
        const cancel = findChild(pane, "cancelButton");
        const apply = findChild(pane, "applyButton");

        beforePane.forceActiveFocus();
        keyClick(Qt.Key_Tab);
        verify(off.activeFocus && off.border.width > 0);
        keyClick(Qt.Key_Tab);
        verify(jade.activeFocus);
        keyClick(Qt.Key_Space);
        compare(pane.previewPreset, "jadeTint");
        keyClick(Qt.Key_Tab);
        keyClick(Qt.Key_Tab);
        verify(desktop.activeFocus);
        keyClick(Qt.Key_Tab);
        verify(bright.activeFocus);
        keyClick(Qt.Key_Return);
        compare(pane.previewBackdrop, "bright");
        keyClick(Qt.Key_Tab);
        verify(advanced.activeFocus);
        keyClick(Qt.Key_Return);
        keyClick(Qt.Key_Tab);
        verify(opacity.activeFocus);
        keyClick(Qt.Key_Right);
        verify(pane.previewValues.opacity > 0.72);

        for (const item of [off, jade, desktop, bright, advanced, opacity, cancel, apply]) {
            const x = item.mapToItem(pane, 0, 0).x;
            verify(x >= 0 && x + item.width <= pane.width);
        }
        compare(scroll.contentWidth, pane.width);
        for (let i = 0; i < 6; ++i) keyClick(Qt.Key_Tab);
        verify(apply.activeFocus);
        const y = apply.mapToItem(scroll, 0, 0).y;
        verify(y >= 0 && y + apply.height <= scroll.height);
        keyClick(Qt.Key_Tab, Qt.ShiftModifier);
        verify(cancel.activeFocus);
        keyClick(Qt.Key_Escape);
        compare(bubbledEscapes, 0);
        compare(pane.previewPreset, "off");
        compare(pane.previewBackdrop, "bright");
        compare(pane.dirty, false);
        verify(off.activeFocus);
        compare(Effects.applyCalls, 0);
        keyClick(Qt.Key_Escape);
        compare(bubbledEscapes, 1);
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

    function test_externalApplyWhileDirtyThenCancel() {
        const pane = openPane();
        activate(findChild(pane, "preset:deeperJade"));
        Effects.apply({ version: 1, effects: { livingGlass: { preset: "jadeTint" } } });
        compare(pane.previewPreset, "deeperJade");
        keyClick(Qt.Key_Escape);
        compare(pane.previewPreset, "jadeTint");
        compare(pane.dirty, false);
        compare(Effects.applyCalls, 1);
    }

    function test_previewPresentation_data() {
        return [
            { tag: "dark-wide", theme: "dark", size: 640 },
            { tag: "dark-compact", theme: "dark", size: 240 },
            { tag: "light-wide", theme: "light", size: 640 },
            { tag: "light-compact", theme: "light", size: 240 },
        ];
    }

    function test_previewPresentation(data) {
        const size = data.size;
        width = size;
        height = size === 640 ? 600 : 410;
        Colours.light = data.theme === "light";
        const pane = openPane();
        const stage = findChild(pane, "previewStage");
        verify(stage.width < pane.width && stage.height < pane.height / 2);
        verify(stage.mapToItem(pane, 0, stage.height).y <= pane.height);
        const sourceLabel = findChild(pane, "previewSourceLabel");
        verify(sourceLabel.mapToItem(pane, 0, sourceLabel.height).y <= pane.height);
        for (const backdrop of ["desktop", "bright"])
            compare(findChild(findChild(pane, "backdrop:" + backdrop), "buttonLabel").lineCount, 1);
        const prefix = config.captureDir + "/" + data.theme + "-" + size;
        const sample = grabImage(stage).pixel(30, 80);
        if (config.captureDir) grabImage(pane).save(prefix + "-off.png");

        activate(findChild(pane, "preset:jadeTint"));
        if (String(config.shaderUrl)) tryCompare(findChild(pane, "previewGlass"), "rendering", true);
        if (config.captureDir) grabImage(pane).save(prefix + "-desktop-sample.png");
        activate(findChild(pane, "backdrop:bright"));
        verify(!Qt.colorEqual(grabImage(stage).pixel(30, 80), sample));
        if (config.captureDir) grabImage(pane).save(prefix + "-bright.png");
    }

    function luminance(colour) {
        function linear(c) { return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4); }
        return 0.2126 * linear(colour.r) + 0.7152 * linear(colour.g) + 0.0722 * linear(colour.b);
    }

    function minimumContrast(backing, region, ink, pressedInk) {
        let ratio = Infinity;
        const front = luminance(ink) + 0.05;
        for (let y = region.y; y < region.y + region.height; ++y) {
            for (let x = region.x; x < region.x + region.width; ++x) {
                let pixel = backing.pixel(x, y);
                if (pressedInk) {
                    pixel = Qt.rgba(pixel.r * 0.85 + pressedInk.r * 0.15, pixel.g * 0.85 + pressedInk.g * 0.15,
                        pixel.b * 0.85 + pressedInk.b * 0.15, 1);
                }
                const back = luminance(pixel) + 0.05;
                ratio = Math.min(ratio, Math.max(front, back) / Math.min(front, back));
            }
        }
        return ratio;
    }

    function test_lightGlassInkAgainstRenderedShelf() {
        Colours.light = true;
        const pane = openPane();
        const stage = findChild(pane, "previewStage");
        const clock = findChild(pane, "previewClock");
        const settings = findChild(pane, "previewSettings");
        const glass = findChild(pane, "previewGlass");
        const wallpaper = findChild(pane, "desktopWallpaperImage");
        const base = clock.color;
        compare(settings.color, base);

        activate(findChild(pane, "preset:jadeTint"));
        if (!String(config.shaderUrl)) {
            compare(glass.rendering, false);
            compare(clock.color, base);
            compare(settings.color, base);
            return;
        }

        function textArea(item) {
            // Sample the actual text extents, not whitespace clipped at the shelf edge.
            const corner = item.mapToItem(stage, 0, 0);
            return Qt.rect(Math.ceil(corner.x), Math.ceil(corner.y), Math.floor(item.contentWidth), Math.floor(item.contentHeight));
        }
        const barArea = textArea(clock);
        const drawerArea = textArea(settings);
        verify(barArea.width > 0 && drawerArea.height > 0);
        const legacyPrimary = Qt.rgba(92 / 255, 106 / 255, 114 / 255, 1);
        const legacySecondary = Qt.rgba(211 / 255, 194 / 255, 201 / 255, 1);
        const bar = findChild(pane, "previewBarInk");
        const drawer = findChild(pane, "previewDrawerInk");
        bar.opacity = drawer.opacity = 0;

        for (const preset of ["jadeTint", "deeperJade"]) {
            activate(findChild(pane, "preset:" + preset));
            tryCompare(glass, "rendering", true);
            for (const image of [config.black, config.white]) {
                Wallpapers.current = image;
                tryCompare(wallpaper, "status", Image.Ready);
                const isBlack = image === config.black;
                tryVerify(() => Qt.colorEqual(grabImage(stage).pixel(30, 112), isBlack ? "black" : "white"));
                verify(Qt.colorEqual(clock.color, "#202624"));
                verify(Qt.colorEqual(settings.color, "#28322d"));
                for (const opacity of [null, 0.62, 0.94]) {
                    if (opacity === null) pane.resetDraft();
                    else pane.adjustParam("opacity", opacity);
                    waitForRendering(stage, 300);
                    const pixels = grabImage(stage);
                    const primaryRatio = minimumContrast(pixels, barArea, clock.color, null);
                    const secondaryRatio = minimumContrast(pixels, drawerArea, settings.color, clock.color);
                    console.info(preset, isBlack ? "black" : "white", opacity ?? "default", "minimum contrast", primaryRatio, secondaryRatio);
                    verify(primaryRatio >= 4.5, "Clock contrast: " + primaryRatio);
                    verify(secondaryRatio >= 4.5, "Drawer text over the pressed tint: " + secondaryRatio);
                    if (isBlack && opacity === null) {
                        verify(minimumContrast(pixels, barArea, legacyPrimary, null) < 4.5);
                        verify(minimumContrast(pixels, drawerArea, legacySecondary, null) < 4.5);
                    }
                }
            }
        }
        Colours.light = false;
        compare(clock.color, Colours.palette.m3onSurface);
        compare(settings.color, Colours.palette.m3onSurface);
    }
}
