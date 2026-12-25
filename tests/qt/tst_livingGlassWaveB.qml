import QtQuick
import QtTest
import qs.components.effects
import qs.services
import Quickshell
import Quickshell.Services.Notifications
import Quickshell.Services.SystemTray
import "../../modules/osd" as Osd
import "../../modules/bar" as Bar
import "../../modules/notifications" as Notifications

TestCase {
    id: testCase
    name: "LivingGlassWaveB"
    when: windowShown
    visible: true
    width: 360
    height: 240

    WaveBConfig { id: cfg }

    Rectangle {
        id: scene
        anchors.fill: parent
        color: "#3e275f"

        WallpaperTextureHub {
            id: hub
            viewSize: Qt.size(scene.width, scene.height)
            active: rightPlate.active || osdBg.glassActive || audioPopover.glassActive
                || trayPopover.glassActive || normalNotif.glassActive || critNotif.glassActive
            allowSoftwareRenderer: !cfg.renderPixels
            wallpaperSource: cfg.underlay
        }

        LivingGlassPlate {
            id: rightPlate
            x: 240; y: 40; width: 120; height: 100
            dockEdge: "right"
            cornerRadius: 14
            preset: "jadeTint"
            textureHub: hub
            viewSize: hub.viewSize
            surfaceOrigin: Qt.point(x, y)
            isDarkTheme: !Colours.light
            shaderUrl: cfg.plateShader
            visible: active
        }

        Osd.Wrapper { id: osdWrapper; width: 80; height: 140; visible: false }
        Osd.Background {
            id: osdBg
            wrapper: osdWrapper
            x: 280; y: 50
            textureHub: hub
            viewSize: hub.viewSize
            surfaceOrigin: Qt.point(x, y)
            glassPreset: "jadeTint"
            isDarkTheme: !Colours.light
            visible: glassActive && height > 0 && osdWrapper.buttressSize > 0.5
        }

        Bar.OutputPopover {
            id: audioPopover
            x: 20; y: 16
            availableWidth: 280; availableHeight: 200
            textureHub: hub
            viewSize: hub.viewSize
            surfaceOrigin: Qt.point(x, y)
            glassPreset: "jadeTint"
            isDarkTheme: !Colours.light
            visible: glassActive
        }

        Bar.TrayOverflow {
            id: trayPopover
            x: 20; y: 16
            availableWidth: 260; availableHeight: 180
            textureHub: hub
            viewSize: hub.viewSize
            surfaceOrigin: Qt.point(x, y)
            glassPreset: "jadeTint"
            isDarkTheme: !Colours.light
            visible: glassActive
        }

        Notifs.Notif {
            id: normalModel
            appName: "Mail"
            summary: "New message"
            body: "Hello from Living Glass"
            timeStr: "now"
            urgency: NotificationUrgency.Normal
        }

        Notifs.Notif {
            id: critModel
            appName: "System"
            summary: "Battery critical"
            body: "Plug in now"
            timeStr: "now"
            urgency: NotificationUrgency.Critical
        }

        Notifications.Notification {
            id: normalNotif
            modelData: normalModel
            y: 16
            textureHub: hub
            viewSize: hub.viewSize
            surfaceOrigin: Qt.point(x, y)
            glassPreset: "jadeTint"
            isDarkTheme: !Colours.light
            visible: glassActive
        }

        Notifications.Notification {
            id: critNotif
            modelData: critModel
            y: 120
            textureHub: hub
            viewSize: hub.viewSize
            surfaceOrigin: Qt.point(x, y)
            glassPreset: "jadeTint"
            isDarkTheme: !Colours.light
            visible: glassActive
        }
    }

    QsMenuHandle { id: enabledEntry; text: "Open"; enabled: true }
    QsMenuHandle { id: disabledEntry; text: "Unavailable"; enabled: false }
    QsMenuHandle { id: trayMenuHandle; items: [enabledEntry, disabledEntry] }
    SystemTrayItem { id: trayItem; title: "Sample App"; hasMenu: true; menu: trayMenuHandle }

    function findPlate(item) {
        if (!item) return null;
        for (const child of item.children) {
            if (child.dockEdge !== undefined) return child;
            const nested = findPlate(child);
            if (nested) return nested;
        }
        return null;
    }

    function findByText(item, target) {
        if (!item) return null;
        if (item.text === target) return item;
        for (const child of item.children) {
            const found = findByText(child, target);
            if (found) return found;
        }
        return null;
    }

    function findCriticalBorder(card) {
        for (const child of card.children) {
            if (child.border && child.border.width === 2 && child.visible)
                return child;
        }
        return null;
    }

    function delta(a, b) {
        return 255 * Math.max(Math.abs(a.r - b.r), Math.abs(a.g - b.g), Math.abs(a.b - b.b));
    }

    function init() {
        rightPlate.active = false;
        rightPlate.width = 120; rightPlate.height = 100; rightPlate.cornerRadius = 14; rightPlate.values = {};
        osdBg.glassActive = false; osdBg.glassValues = {};
        osdWrapper.width = 80; osdWrapper.height = 140;
        audioPopover.glassActive = false; audioPopover.glassValues = {};
        trayPopover.glassActive = false; trayPopover.glassValues = {};
        trayPopover.items = [trayItem]; trayPopover.selected = null; trayPopover.showingMenu = false;
        SystemTray.items.values = [trayItem];
        normalNotif.glassActive = false; normalNotif.glassValues = {}; normalNotif.x = 0;
        critNotif.glassActive = false; critNotif.glassValues = {}; critNotif.x = 0;
        Colours.light = false; Colours.jade = true;
        Audio.muted = false;
        hub.wallpaperSource = cfg.underlay;
        for (const owner of [osdBg, audioPopover, trayPopover, normalNotif, critNotif]) {
            const plate = findPlate(owner);
            if (plate) plate.shaderUrl = cfg.plateShader;
        }
    }

    function test_rightDockGeometryAndPixels() {
        rightPlate.active = true;
        tryCompare(rightPlate, "rendering", true);
        compare(rightPlate.dockEdge, "right");
        compare(rightPlate.effectiveRadius, 14);
        rightPlate.height = 20;
        compare(rightPlate.effectiveRadius, 10);
        rightPlate.height = 100;
        rightPlate.width = 10;
        compare(rightPlate.effectiveRadius, 10);
        rightPlate.width = 120;

        if (!cfg.renderPixels) return;

        hub.wallpaperSource = cfg.underlay;
        tryCompare(hub, "staticWallpaperReady", true);
        rightPlate.values = { edgeLight: 0 };
        const noRim = grabImage(scene);
        rightPlate.values = { edgeLight: 0.48 };
        const rim = grabImage(scene);
        // Right edge is docked: zero rim on middle right and square top-right / bottom-right corners.
        compare(rim.pixel(359, 90), noRim.pixel(359, 90));
        verify(delta(rim.pixel(359, 40), scene.color) > 6, "top-right corner must be square glass");
        verify(delta(rim.pixel(359, 139), scene.color) > 6, "bottom-right corner must be square glass");
        // Left corners are rounded.
        compare(rim.pixel(240, 40), scene.color);
        compare(rim.pixel(240, 139), scene.color);
        // Left, top, and bottom exposed edges carry the rim highlight.
        verify(delta(rim.pixel(240, 90), noRim.pixel(240, 90)) > 2, "exposed left edge must show rim");
        verify(delta(rim.pixel(290, 40), noRim.pixel(290, 40)) > 2, "exposed top edge must show rim");
        verify(delta(rim.pixel(290, 139), noRim.pixel(290, 139)) > 2, "exposed bottom edge must show rim");

        hub.wallpaperSource = cfg.quadrants;
        tryCompare(hub, "staticWallpaperReady", true);
        const q = grabImage(scene);
        verify(q.pixel(260, 90).g - q.pixel(260, 130).g > 0.04, "right-dock plate must sample output-relative y");
    }

    function test_osdOuterCase() {
        const plate = findPlate(osdBg);
        verify(plate);
        compare(plate.dockEdge, "right");
        osdBg.glassActive = true;
        tryCompare(osdBg, "glassRendering", true);
        for (const child of osdBg.children) {
            if (child !== plate) compare(child.visible, false);
        }
        osdWrapper.height = 2;
        compare(osdBg.glassRendering, false);
        osdWrapper.height = 140;
        tryCompare(osdBg, "glassRendering", true);
        if (cfg.renderPixels) {
            const img = grabImage(scene);
            compare(img.pixel(280, 50), scene.color);
            verify(delta(img.pixel(359, 50), scene.color) > 6);
        }
    }

    function test_popoverGlassAndContrast() {
        const audioPlate = findPlate(audioPopover);
        const trayPlate = findPlate(trayPopover);
        verify(audioPlate && trayPlate);
        compare(audioPlate.dockEdge, "top");
        compare(audioPlate.shoulderWidth, 0);
        compare(trayPlate.dockEdge, "top");
        compare(trayPlate.shoulderWidth, 0);

        audioPopover.glassActive = true;
        tryCompare(audioPopover, "glassRendering", true);
        tryCompare(audioPopover, "color", Qt.color("transparent"));
        compare(audioPopover.dithered, false);

        // Rose Vellum light ink + mute state visibility in Audio.
        Colours.jade = false; Colours.light = true;
        const outputHeading = findByText(audioPopover, "Output device");
        verify(outputHeading);
        tryCompare(outputHeading, "color", Qt.color("#202624"));
        Audio.muted = true;
        const mutedLabel = findByText(audioPopover, "Volume (Muted)");
        verify(mutedLabel);
        tryCompare(mutedLabel, "color", Qt.color(Colours.palette.m3error));
        audioPopover.glassActive = false;

        // TrayOverflow light ink + TrayMenu glass ink forwarding.
        trayPopover.glassActive = true;
        tryCompare(trayPopover, "glassRendering", true);
        tryCompare(trayPopover, "color", Qt.color("transparent"));
        compare(trayPopover.dithered, false);
        const trayHeading = findByText(trayPopover, "System tray");
        verify(trayHeading);
        tryCompare(trayHeading, "color", Qt.color("#202624"));

        trayPopover.selected = trayItem;
        trayPopover.showingMenu = true;
        tryVerify(() => findByText(trayPopover, "Open") !== null);
        const openItem = findByText(trayPopover, "Open");
        const offItem = findByText(trayPopover, "Unavailable");
        verify(openItem && offItem);
        tryCompare(openItem, "color", Qt.color("#202624"));
        tryCompare(offItem, "color", Qt.color("#28322d"));
        verify(offItem.opacity < 1);
    }

    function test_notificationGlassCriticalAndInk() {
        const normalPlate = findPlate(normalNotif);
        const critPlate = findPlate(critNotif);
        verify(normalPlate && critPlate);
        compare(normalPlate.dockEdge, "none");
        compare(normalPlate.cornerRadius, normalNotif.radius);

        normalNotif.glassActive = true;
        critNotif.glassActive = true;
        tryCompare(normalNotif, "glassRendering", true);
        tryCompare(critNotif, "glassRendering", true);
        tryCompare(normalNotif, "color", Qt.color("transparent"));
        compare(normalNotif.dithered, false);

        // Live output-relative surfaceOrigin tracks card swipe x offset.
        normalNotif.x = 42;
        tryCompare(normalPlate, "surfaceOrigin", Qt.point(42, 16));
        normalNotif.x = 0;

        // Rose Vellum light ink on secondary and primary notification text.
        Colours.jade = false; Colours.light = true;
        const summary = findByText(normalNotif, "New message");
        const time = findByText(normalNotif, "now");
        verify(summary && time);
        tryCompare(summary, "color", Qt.color("#202624"));
        tryCompare(time, "color", Qt.color("#28322d"));

        // Critical notification retains unmistakable 2px m3error accent border.
        const borderOverlay = findCriticalBorder(critNotif);
        verify(borderOverlay, "critical notification must render 2px error border over glass");
        compare(borderOverlay.border.width, 2);
        compare(borderOverlay.border.color, Qt.color(Colours.palette.m3error));
        if (cfg.renderPixels) {
            const img = grabImage(scene);
            const edge = img.pixel(Math.round(critNotif.width / 2), Math.round(critNotif.y));
            verify(delta(edge, Qt.color(Colours.palette.m3error)) <= 6, `expected m3error border pixel, got ${edge}`);
        }
    }
}
