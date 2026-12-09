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

    LivingGlassShelf {
        id: shelf
        anchors.fill: parent
        viewSize: Qt.size(parent.width, parent.height)
        barHeight: 32
        active: false
        preset: "off"
        wallpaperSource: ""
        feedItem: null
        allowSoftwareRenderer: false
    }

    WallpaperFeed {
        id: feed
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
        shelf.drawerRect = Qt.rect(0, 0, 0, 0);
    }

    function test_01_inactiveAndOff() {
        resetShelf();
        compare(shelf.enabled, false);
        compare(shelf.rendering, false);
        compare(shelf.shaderActive, false);
        compare(shelf.wantsStaticWallpaper, false);
        compare(shelf.uniforms.enabled, false);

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

    function test_04_wallpaperFeedLifecycle() {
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

        // Shelf prefers live feed over static wallpaper.
        shelf.active = true;
        shelf.preset = "jadeTint";
        shelf.allowSoftwareRenderer = true;
        shelf.wallpaperSource = cfg.wallpaperUrl;
        shelf.feedItem = feed;
        compare(shelf.liveFeedReady, true);
        compare(shelf.wantsStaticWallpaper, false);
        compare(shelf.sourceReady, true);

        // (b) Reject traversal outputName -> fresh flips false.
        feed.outputName = "../escape";
        compare(feed.fresh, false);
        compare(shelf.liveFeedReady, false);

        // Restore valid outputName -> fresh recovers.
        feed.outputName = "DP-1";
        tryCompare(feed, "fresh", true, 3000);
        compare(feed.contentGeneration, 1);

        // (c) Bump content_gen -> contentGeneration updates to 2.
        postControl("/bump");
        tryCompare(feed, "contentGeneration", 2, 3000);
        compare(feed.fresh, true);

        // (e) active: false flips fresh false cleanly, then re-activates.
        feed.active = false;
        compare(feed.fresh, false);
        compare(feed.contentGeneration, 0);
        feed.active = true;
        tryCompare(feed, "fresh", true, 3000);
        compare(feed.contentGeneration, 2);

        // (d) SIGKILL producer -> dropped F_WRLCK detected, fresh flips false.
        postControl("/kill");
        tryCompare(feed, "fresh", false, 3000);
        compare(shelf.liveFeedReady, false);

        feed.active = false;
        compare(feed.fresh, false);
        resetShelf();
    }
}
