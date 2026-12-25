import QtQuick
import QtTest
import qs.components.effects
import qs.services
import "../../modules/dashboard" as Dashboard
import "../../modules/launcher" as Launcher

TestCase {
    id: testCase
    name: "LivingGlassPlates"
    when: windowShown
    visible: true
    width: 320
    height: 180

    PlatesConfig { id: cfg }

    Rectangle {
        id: scene
        anchors.fill: parent
        color: "#3e275f"

        WallpaperTextureHub {
            id: hub
            viewSize: Qt.size(scene.width, scene.height)
            active: shelf.active || launcher.glassDemand || dashboard.glassDemand
            allowSoftwareRenderer: !cfg.renderPixels
            wallpaperSource: cfg.underlay
            feedItem: feed
        }

        Item {
            id: translucentFeed
            anchors.fill: parent
            visible: false
            Rectangle { x: 100; width: 120; height: parent.height; color: Qt.rgba(192 / 255, 80 / 255, 40 / 255, 128 / 255) }
            Rectangle { x: 220; width: 100; height: parent.height; color: "#0c8030" }
        }
        ShaderEffectSource {
            id: feed
            property bool fresh: false
            visible: false
            sourceItem: fresh ? translucentFeed : null
        }

        LivingGlassShelf {
            id: shelf
            width: parent.width
            height: 32
            viewSize: hub.viewSize
            preset: "jadeTint"
            // If the shelf goes back to a private loader, its source won't match the hub.
            wallpaperSource: cfg.quadrants
            textureHub: hub
            shaderUrl: cfg.shelfShader
        }

        Launcher.Wrapper { id: launcherWrapper; visible: false; width: 264 }
        Launcher.Background {
            id: launcher
            wrapper: launcherWrapper
            x: 28; y: 115
            textureHub: hub
            viewSize: hub.viewSize
            glassPreset: "jadeTint"
            isDarkTheme: !Colours.light
        }

        Dashboard.Wrapper { id: dashboardWrapper; visible: false; width: 280 }
        Dashboard.Background {
            id: dashboard
            wrapper: dashboardWrapper
            x: 20; y: 32
            textureHub: hub
            viewSize: hub.viewSize
            glassPreset: "jadeTint"
            isDarkTheme: !Colours.light
        }

        Dashboard.ActiveWindow { id: windowInk; visible: false; glassSurface: dashboard.glassRendering }
    }

    function findPlate(item) {
        for (const child of item.children) {
            if (child.dockEdge !== undefined)
                return child;
            const nested = findPlate(child);
            if (nested)
                return nested;
        }
        return null;
    }

    function init() {
        shelf.active = false;
        launcher.glassActive = dashboard.glassActive = false;
        launcherWrapper.height = dashboardWrapper.height = 0;
        launcher.y = 115;
        dashboardWrapper.passiveTopFlash = false;
        hub.wallpaperSource = cfg.underlay;
        hub.viewSize = Qt.binding(() => Qt.size(scene.width, scene.height));
        feed.fresh = false;
        launcher.glassValues = dashboard.glassValues = {};
        windowInk.paperInk = false;
        Colours.light = false;
        Colours.jade = true;
        findPlate(dashboard).shaderUrl = cfg.plateShader;
    }

    function openLauncher() {
        launcherWrapper.height = 60;
        const plate = findPlate(launcher);
        verify(plate);
        plate.shaderUrl = cfg.plateShader;
        launcher.glassActive = true;
        tryCompare(launcher, "glassRendering", true);
        return plate;
    }

    function openDashboard() {
        dashboardWrapper.height = 75;
        dashboard.glassActive = true;
        tryCompare(dashboard, "glassRendering", true);
    }

    function delta(a, b) {
        return 255 * Math.max(Math.abs(a.r - b.r), Math.abs(a.g - b.g), Math.abs(a.b - b.b));
    }

    function test_hubSharingAndRecovery() {
        compare(hub.active, false);
        compare(hub.staticTexture, null);
        compare(hub.activeWallpaperTexture, null);
        compare(findPlate(dashboard).enabled, false);
        feed.fresh = true; // A ready provider cannot create demand for a closed screen.
        compare(hub.liveFeedReady, false);
        compare(hub.sourceReady, false);
        feed.fresh = false;

        const launcherPlate = openLauncher(); // A plate starts the hub without the shelf.
        const shared = hub.staticTexture;
        verify(shared);
        compare(shared.live, false);
        compare(shared.sourceItem.asynchronous, true);
        compare(hub.activeWallpaperTexture, shared);
        openDashboard();
        shelf.active = true;
        compare(shelf.activeWallpaperTexture, shared);
        compare(launcherPlate.textureHub.staticTexture, shared);
        compare(findPlate(dashboard).textureHub.staticTexture, shared);
        compare(shelf.wantsStaticWallpaper, false);

        hub.viewSize = Qt.size(4000, 2160);
        compare(shared.textureSize, Qt.size(1920, 1037));
        launcherWrapper.height = 0;
        dashboardWrapper.height = 0;
        compare(hub.staticTexture, shared); // Shelf remains the sole consumer.
        shelf.active = false;
        compare(hub.staticTexture, null);
        compare(hub.sourceReady, false);
        compare(launcher.glassRendering, false);
        compare(dashboard.glassRendering, false);

        // Missing wallpaper leaves the ordinary drawer; a late valid file recovers.
        hub.wallpaperSource = "";
        dashboardWrapper.height = 75;
        compare(dashboard.glassDemand, true);
        compare(dashboard.glassRendering, false);
        hub.wallpaperSource = cfg.underlay;
        tryCompare(dashboard, "glassRendering", true);
    }

    function test_alphaUnderlay() {
        openLauncher();
        openDashboard();
        shelf.active = true;
        hub.wallpaperSource = cfg.blended;
        tryCompare(hub, "staticWallpaperReady", true);
        const reference = cfg.renderPixels ? grabImage(scene) : null;
        hub.wallpaperSource = cfg.underlay;
        tryCompare(hub, "staticWallpaperReady", true);
        const staticOnly = cfg.renderPixels ? grabImage(scene) : null;

        feed.fresh = true;
        compare(hub.activeWallpaperTexture, feed);
        compare(shelf.activeWallpaperTexture, feed);
        compare(hub.staticWallpaperReady, true);
        if (cfg.renderPixels) {
            tryVerify(() => delta(grabImage(scene).pixel(160, 145), reference.pixel(160, 145)) <= 2);
            const blended = grabImage(scene);
            let worst = 0;
            for (const y of [16, 33, 55, 90, 125, 145, 170]) {
                for (let x = 42; x < 278; ++x)
                    worst = Math.max(worst, delta(blended.pixel(x, y), reference.pixel(x, y)));
            }
            verify(worst <= 2.01, `source-over diverged by ${worst} RGB8 levels`);
            verify(delta(blended.pixel(260, 57), staticOnly.pixel(260, 57)) > 8);
        }

        feed.fresh = false;
        compare(hub.activeWallpaperTexture, hub.staticTexture);
        if (cfg.renderPixels)
            tryVerify(() => grabImage(scene).equals(staticOnly));
    }

    function test_launcherGeometryAndOutputAlignment() {
        hub.wallpaperSource = cfg.quadrants;
        const plate = openLauncher();
        compare(plate.dockEdge, "bottom");
        compare(plate.topRightChamfer, 12);
        compare(plate.height, 64); // The hidden-frame bridge is part of the docked face.
        compare(plate.surfaceOrigin, Qt.point(28, 115));
        if (!cfg.renderPixels)
            return;

        const pixels = grabImage(scene);
        compare(pixels.pixel(291, 116), scene.color); // Outside the trimmed upper-right corner.
        compare(pixels.pixel(8, 145), scene.color); // No full-output paint.
        const west = pixels.pixel(105, 145), east = pixels.pixel(201, 145);
        verify(west.r - east.r > 0.06, "plate must sample the wallpaper at its output-relative x");
        compare(pixels.pixel(28, 115), pixels.pixel(27, 115)); // Rounded upper-left corner shows only the cast.
        launcher.y = 65;
        const higher = grabImage(scene).pixel(105, 95); // Same local coordinate, opposite side of wallpaper's y split.
        verify(higher.g - west.g > 0.04, `wallpaper did not move with output y: ${west} -> ${higher}`);
        launcher.y = 115;

        hub.wallpaperSource = cfg.underlay;
        tryCompare(hub, "staticWallpaperReady", true);
        launcher.glassValues = { edgeLight: 0 };
        const noRim = grabImage(scene);
        launcher.glassValues = { edgeLight: 0.48 };
        const rim = grabImage(scene);
        verify(delta(rim.pixel(28, 146), noRim.pixel(28, 146)) > 2);
        compare(rim.pixel(160, 178), noRim.pixel(160, 178)); // No rim at the bottom dock.
        compare(rim.pixel(160, 115), Qt.color(Colours.instrumentLip)); // Case retains the top 1px lip.
    }

    function test_dashboardPassiveAndRetraction() {
        dashboardWrapper.passiveTopFlash = true;
        dashboardWrapper.height = 45;
        shelf.active = true; // The screen may already have a prepared texture from its shelf.
        tryCompare(hub, "staticWallpaperReady", true);
        waitForRendering(dashboard);
        const passive = grabImage(scene);
        dashboard.glassActive = true;
        compare(dashboard.glassDemand, false);
        compare(dashboard.glassRendering, false);
        compare(dashboard.dockOverhang, 8);
        const passiveWithEffectsOn = grabImage(scene);
        for (let y = 32; y < 55; ++y) {
            for (let x = 112; x < 208; ++x)
                compare(passiveWithEffectsOn.pixel(x, y), passive.pixel(x, y));
        }
        compare(passive.pixel(160, 54), Qt.color(Colours.tPalette.m3surface));

        dashboardWrapper.passiveTopFlash = false;
        openDashboard();
        compare(dashboard.dockOverhang, 8);
        compare(findPlate(dashboard).dockEdge, "top");
        if (cfg.renderPixels) {
            dashboard.glassValues = { edgeLight: 0 };
            const noRim = grabImage(scene);
            dashboard.glassValues = { edgeLight: 0.48 };
            const rim = grabImage(scene);
            compare(rim.pixel(160, 32), noRim.pixel(160, 32)); // No top contact rim.
            compare(rim.pixel(16, 36), noRim.pixel(16, 36)); // Side optics are also faded at contact.
            verify(delta(rim.pixel(160, 106), noRim.pixel(160, 106)) > 2);
            compare(rim.pixel(20, 106), scene.color); // Rounded bottom corner.
        }
        for (const height of [70, 45, 18, 2, 1]) {
            dashboardWrapper.height = height;
            compare(dashboard.glassRendering, true);
        }
        dashboardWrapper.height = 0;
        compare(dashboard.glassRendering, false);
    }

    function test_lightAndDarkInk() {
        openDashboard();
        compare(windowInk.classColour, Qt.color(Colours.palette.m3primary));
        compare(windowInk.titleColour, Qt.color(Colours.palette.m3secondary));
        Colours.jade = false;
        Colours.light = true;
        compare(windowInk.classColour, Qt.color("#202624"));
        compare(windowInk.titleColour, Qt.color("#28322d"));
        dashboardWrapper.passiveTopFlash = true;
        compare(windowInk.classColour, Qt.color(Colours.palette.m3primary));
        Colours.jade = true;
        Colours.light = false;
        windowInk.paperInk = true;
        compare(windowInk.classColour, Qt.color(Colours.palette.m3onSurface));
        compare(windowInk.titleColour, Qt.color(Colours.palette.m3onSurfaceVariant));
    }
}
