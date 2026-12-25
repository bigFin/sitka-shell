import QtQuick
import QtTest
import Sitka
import "../../components/effects"

TestCase {
    id: testCase
    name: "LivingGlass"
    when: windowShown
    visible: true
    width: 320
    height: 180

    TestConfig { id: cfg }

    Rectangle {
        id: scene
        anchors.fill: parent
        color: "#3e275f"

        LivingGlassShelf {
            id: shelf
            anchors.fill: parent
            barHeight: 32
            shaderUrl: cfg.renderPixels ? cfg.shaderUrl : "qrc:/sitka/shaders/living-glass-shelf.frag.qsb"
        }
    }

    WallpaperFeed {
        id: feed
        visible: false // Same texture-provider-only path as the production shelf.
        width: 64
        height: 36
        pollIntervalMs: 15
        maxAgeMs: 1000
        feedDir: cfg.feedDir
        outputName: "DP-1"
        active: false
    }

    function postControl(path) {
        let done = false;
        let status = 0;
        const xhr = new XMLHttpRequest();
        xhr.open("POST", cfg.controlUrl + path);
        xhr.onreadystatechange = function() {
            if (xhr.readyState === XMLHttpRequest.DONE) {
                status = xhr.status;
                done = true;
            }
        };
        xhr.send("");
        tryVerify(() => done, 4000, "control request timed out: " + path);
        compare(status, 200, "control request failed: " + path);
    }

    function resetShelf() {
        shelf.active = false;
        shelf.preset = "off";
        shelf.wallpaperSource = "";
        shelf.feedItem = null;
        shelf.allowSoftwareRenderer = false;
        shelf.isDarkTheme = true;
        shelf.values = {};
        shelf.drawerRect = Qt.rect(0, 0, 0, 0);
    }

    function frame(wallpaper) {
        shelf.wallpaperSource = wallpaper;
        tryCompare(shelf, "staticWallpaperReady", true, 3000);
        tryCompare(shelf, "rendering", true, 3000);
        return grabImage(scene);
    }

    function maxDelta(a, b) {
        return 255 * Math.max(Math.abs(a.r - b.r), Math.abs(a.g - b.g), Math.abs(a.b - b.b));
    }

    function evidence(name, image) {
        if (cfg.evidenceDir)
            image.save(cfg.evidenceDir + "/" + name + ".png");
    }

    function luminance(c) {
        const linear = x => x <= 0.04045 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4);
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b);
    }

    function test_01_inactiveAndOff() {
        resetShelf();
        compare(shelf.enabled, false);
        compare(shelf.rendering, false);
        compare(shelf.shaderActive, false);
        compare(shelf.wantsStaticWallpaper, false);
        compare(shelf.uniforms.enabled, false);
        compare(shelf.staticWallpaperReady, false);
        if (cfg.renderPixels)
            compare(grabImage(scene).pixel(160, 16), scene.color);

        // Inactive with enabled preset still allocates nothing.
        shelf.preset = "jadeTint";
        shelf.wallpaperSource = cfg.wallpaperUrl;
        shelf.allowSoftwareRenderer = true;
        compare(shelf.rendering, false);
        compare(shelf.shaderActive, false);
        compare(shelf.wantsStaticWallpaper, false);

        // Active with preset "off" also stays disabled.
        shelf.active = true;
        shelf.preset = "off";
        compare(shelf.rendering, false);
        compare(shelf.shaderActive, false);
        compare(shelf.wantsStaticWallpaper, false);
        compare(shelf.uniforms.enabled, false);
    }

    function test_02_missingWallpaperFallback() {
        resetShelf();
        ignoreWarning(/Cannot open: file:\/\/\/nonexistent\/wall\.png/);
        shelf.active = true;
        shelf.preset = "jadeTint";
        shelf.allowSoftwareRenderer = true;
        shelf.wallpaperSource = "file:///nonexistent/wall.png";

        compare(shelf.wantsStaticWallpaper, true);
        wait(80);
        compare(shelf.sourceReady, false);
        compare(shelf.shaderActive, false);
        compare(shelf.rendering, false);
        compare(shelf.enabled, false);
    }

    function test_03_validStaticWallpaper() {
        resetShelf();
        shelf.active = true;
        shelf.preset = "jadeTint";
        shelf.allowSoftwareRenderer = true;
        shelf.wallpaperSource = cfg.wallpaperUrl;

        compare(shelf.uniforms.enabled, true);
        compare(shelf.wantsStaticWallpaper, true);
        compare(shelf.enabled, false);
        tryCompare(shelf, "sourceReady", true, 3000);
    }

    function test_04_vellumPixels() {
        if (!cfg.renderPixels)
            return;
        resetShelf();
        compare(scene.GraphicsInfo.api, GraphicsInfo.OpenGL);
        shelf.active = true;
        shelf.preset = "jadeTint";
        shelf.drawerRect = Qt.rect(24, 32, 272, 112);
        const jade = frame(cfg.black);
        shelf.isDarkTheme = false;
        shelf.values = { opacity: 0.62, edgeLight: 0 };
        const worstInk = Qt.color("#534640"); // Rose Vellum onSurfaceVariant
        const primaryInk = Qt.color("#25211f");
        const walls = [cfg.black, cfg.wallpaperUrl, ...cfg.referenceUrls];
        evidence("jade-black", jade);
        for (let i = 0; i < walls.length; ++i) {
            const still = frame(walls[i]);
            const withoutRim = still.pixel(24, 70);
            shelf.values = { opacity: 0.62, edgeLight: 0.48 };
            const withRim = grabImage(scene);
            const rim = withRim.pixel(24, 70);
            compare(withRim.pixel(160, 31), still.pixel(160, 31));
            compare(withRim.pixel(160, 32), still.pixel(160, 32));
            compare(withRim.pixel(8, 60), scene.color);
            compare(withRim.pixel(24, 143), scene.color); // Round drawer corner.
            verify(maxDelta(rim, withoutRim) >= 3, `rim did not change on backdrop ${i}`);
            if (i === 0) {
                verify(rim.r - rim.g > withoutRim.r - withoutRim.g
                       && rim.b - rim.g > withoutRim.b - withoutRim.g,
                       `expected a rose shift in the rim: ${withoutRim} to ${rim}`);
                verify(maxDelta(jade.pixel(160, 16), withRim.pixel(160, 16)) > 80);
                verify(maxDelta(withRim.pixel(160, 31), withRim.pixel(160, 32)) <= 1,
                       "uniform wallpaper exposes a false edge at the join");
            }
            let minimum = Infinity;
            for (const y of [16, 48, 80, 128]) {
                for (let x = 40; x <= 280; x += 4) {
                    const bg = luminance(withRim.pixel(x, y));
                    for (const ink of [primaryInk, worstInk])
                        minimum = Math.min(minimum, (bg + 0.05) / (luminance(ink) + 0.05));
                }
            }
            verify(minimum >= 4.5, `Rose Vellum contrast ${minimum} on backdrop ${i}`);
            console.info(`PIXEL_EVIDENCE vellum[${i}] ${minimum.toFixed(2)}:1, rim delta ${maxDelta(rim, withoutRim).toFixed(0)}`);
            evidence(`vellum-${i}`, withRim);
            shelf.values = { opacity: 0.62, edgeLight: 0 };
        }
        resetShelf();
    }

    function test_05_wallpaperFeedLifecycle() {
        resetShelf();
        feed.active = false;
        feed.feedDir = cfg.feedDir;
        feed.outputName = "DP-1";
        compare(feed.fresh, false);

        // (a) Live producer frame -> fresh, 64x36, contentGeneration 1.
        feed.active = true;
        tryCompare(feed, "fresh", true, 3000);
        compare(feed.frameSize, Qt.size(64, 36));
        compare(feed.contentGeneration, 1);

        // The static source remains loaded underneath a fresh live texture.
        shelf.active = true;
        shelf.preset = "jadeTint";
        shelf.allowSoftwareRenderer = true;
        shelf.wallpaperSource = cfg.underlay;
        tryCompare(shelf, "staticWallpaperReady", true, 3000);
        let staticPixels, blendReference;
        if (cfg.renderPixels) {
            shelf.drawerRect = Qt.rect(24, 32, 272, 112);
            blendReference = frame(cfg.blendReference);
            staticPixels = frame(cfg.underlay);
        }
        shelf.feedItem = feed;
        compare(shelf.liveFeedReady, true);
        compare(shelf.wantsStaticWallpaper, true);
        compare(shelf.sourceReady, true);

        // (b) Reject traversal outputName -> fresh flips false.
        feed.outputName = "../escape";
        compare(feed.fresh, false);
        compare(shelf.liveFeedReady, false);

        // Restore valid outputName -> fresh recovers.
        feed.outputName = "DP-1";
        tryCompare(feed, "fresh", true, 3000);
        compare(feed.contentGeneration, 1);
        if (cfg.renderPixels)
            tryVerify(() => maxDelta(grabImage(scene).pixel(160, 16), staticPixels.pixel(160, 16)) > 12);

        // (c) Bump content_gen -> contentGeneration updates to 2.
        postControl("/bump");
        tryCompare(feed, "contentGeneration", 2, 3000);
        compare(feed.fresh, true);
        if (cfg.renderPixels) {
            tryVerify(() => maxDelta(grabImage(scene).pixel(160, 16), blendReference.pixel(160, 16)) <= 2);
            const live = grabImage(scene);
            let worst = 0;
            // Includes each alpha band, filtered edges between bands, bar, join and drawer.
            for (const y of [16, 31, 32, 64, 142]) {
                for (let x = 40; x < 280; ++x)
                    worst = Math.max(worst, maxDelta(live.pixel(x, y), blendReference.pixel(x, y)));
            }
            verify(worst <= 2.01, `alpha-composited pixels differ by up to ${worst} RGB8 levels`);
            console.info(`PIXEL_EVIDENCE source-over 1200 pixels, worst delta ${worst.toFixed(0)} RGB8`);
            evidence("source-over-actual", live);
            evidence("source-over-reference", blendReference);

            const originalSceneColor = scene.color.toString();
            for (const darkTheme of [true, false]) {
                shelf.isDarkTheme = darkTheme;
                const withUnderlay = frame(cfg.underlay);
                shelf.wallpaperSource = "";
                compare(shelf.sourceReady, true);
                compare(shelf.staticWallpaperReady, false);
                scene.color = "#ffffff";
                const bright = grabImage(scene);
                scene.color = "#000000";
                const dark = grabImage(scene);
                // Compare the actual shelf body, not the untouched scene outside it.
                compare(bright.pixel(8, 64), Qt.color("#ffffff"));
                compare(dark.pixel(8, 64), Qt.color("#000000"));
                const foreground = luminance(Qt.color(darkTheme ? "#c1c497" : "#534640"));
                let minimum = Infinity;
                for (const y of [16, 64]) {
                    for (const x of [50, 160, 270]) {
                        compare(bright.pixel(x, y), dark.pixel(x, y), `scene leaked through the shelf at ${x},${y}`);
                        const background = luminance(bright.pixel(x, y));
                        minimum = Math.min(minimum, (Math.max(foreground, background) + 0.05)
                            / (Math.min(foreground, background) + 0.05));
                    }
                    verify(maxDelta(bright.pixel(50, y), bright.pixel(160, y)) > 3, "half-alpha feed got lost");
                    verify(maxDelta(bright.pixel(270, y), withUnderlay.pixel(270, y)) <= 1, "opaque feed changed");
                }
                verify(minimum >= 4.5, `live-only ${darkTheme ? "Jade" : "Vellum"} contrast ${minimum}`);
                console.info(`PIXEL_EVIDENCE live-only ${darkTheme ? "Jade" : "Vellum"} minimum ${minimum.toFixed(2)}:1 on black and white surrounds`);
                const material = darkTheme ? "jade" : "vellum";
                evidence(`live-only-${material}-bright`, bright);
                evidence(`live-only-${material}-dark`, dark);
            }
            scene.color = originalSceneColor;
            shelf.isDarkTheme = true;
            frame(cfg.underlay);
        }

        // (e) active: false flips fresh false cleanly, then re-activates.
        feed.active = false;
        compare(feed.fresh, false);
        compare(feed.contentGeneration, 0);
        feed.active = true;
        tryCompare(feed, "fresh", true, 3000);
        compare(feed.contentGeneration, 2);
        if (cfg.renderPixels)
            tryVerify(() => maxDelta(grabImage(scene).pixel(160, 16), blendReference.pixel(160, 16)) <= 2);

        // (d) SIGKILL producer -> dropped F_WRLCK detected, fresh flips false.
        postControl("/kill");
        tryCompare(feed, "fresh", false, 3000);
        compare(shelf.liveFeedReady, false);
        compare(shelf.staticWallpaperReady, true);
        if (cfg.renderPixels)
            tryVerify(() => grabImage(scene).equals(staticPixels), 3000, "producer death did not restore static-only pixels");

        shelf.preset = "off";
        compare(shelf.staticWallpaperReady, false);
        compare(shelf.rendering, false);
        if (cfg.renderPixels)
            compare(grabImage(scene).pixel(160, 16), scene.color);
        feed.active = false;
        compare(feed.fresh, false);
        resetShelf();
    }
}
