import QtQuick
import QtTest
import "."

TestCase {
    id: testCase
    name: "TopBarAppearance"
    when: windowShown
    visible: true
    width: 1920
    height: 100

    Component {
        id: bar
        TopBar { width: 900; height: 32; screen: ({name:"fixture"}); visibilities: drawer }
    }
    QtObject {
        id: drawer
        property bool launcher
        property bool utilities
        property string request
        function setDrawer(name, open, intent) {
            request = [name, open, intent].join(":");
            if (name === "launcher") launcher = open;
        }
    }
    function label(item, text) {
        if (item.visible && item.text === text) return item;
        for (const child of item.children) {
            const found = label(child, text);
            if (found) return found;
        }
        return null;
    }

    function test_dashboardDockOutline() {
        const panel = createTemporaryObject(bar, testCase);
        const row = panel.height - 1;
        const outline = Colours.palette.m3outline;
        function inkAt(x, ink) { return Qt.colorEqual(grabImage(panel).pixel(x, row), ink); }
        tryVerify(() => inkAt(380, outline));
        panel.dockEdges = Qt.point(320, 440);
        tryVerify(() => inkAt(380, Colours.tPalette.m3surface));
        verify(inkAt(319, outline));
        verify(inkAt(320, Colours.tPalette.m3surface));
        verify(inkAt(439, Colours.tPalette.m3surface));
        verify(inkAt(440, outline));
        panel.dockEdges = Qt.point(panel.width, panel.width);
        tryVerify(() => inkAt(380, outline));
    }

    function test_jadeLauncherSharesBarFaceWhenIdle() {
        const first = createTemporaryObject(bar, testCase, {width: 1000});
        const key = first.children.find(child => child.Accessible.name === "Open launcher");
        verify(key);
        drawer.launcher = false;
        const ink = () => grabImage(first).pixel(12, 8).toString();
        try {
            mouseMove(first, 300, 16);
            Colours.jade = Colours.transparency.enabled = true;
            tryVerify(() => ink() === "#000000", 1000, "idle key has no backing above the bar");
            mouseMove(key, 8, 8);
            tryVerify(() => ink() === "#808080", 1000, "hover still shows the target");
            mouseClick(key, 2, 2); // The transparent key still owns the full target.
            tryVerify(() => ink() === "#008000", 1000, "open launcher still has a selected face");
            key.Accessible.pressAction();
            mouseMove(first, 300, 16);
            key.forceActiveFocus();
            const edge = () => grabImage(first).pixel(6, 8).toString();
            tryVerify(() => key.activeFocus && edge() === "#008000", 1000, "focus outline remains");
            key.focus = false;
            Colours.transparency.enabled = false;
            tryVerify(() => ink() === "#808080", 1000, "opaque Jade keeps its original key face");
            Colours.jade = false;
            Colours.transparency.enabled = true;
            tryVerify(() => ink() === "#808080", 1000, "other transparent finishes are unchanged");
        } finally {
            drawer.launcher = false;
            Colours.jade = Colours.transparency.enabled = false;
        }
    }

    function test_launcherLogo() {
        const first = createTemporaryObject(bar, testCase);
        const key = first.children.find(child => child.Accessible.name === "Open launcher");
        verify(key);
        compare(key.Accessible.role, Accessible.Button);
        compare(key.width, 56);
        compare(key.height, first.height);
        try {
            // A valid image marked as the shell default must still read Apps.
            SysInfo.osLogo = "data:image/x-portable-pixmap,P3%0A1%201%0A255%0A255%200%200%0A";
            verify(label(key, "Apps"));
            SysInfo.isDefaultLogo = false;
            tryVerify(() => !label(key, "Apps"), 1000, "a resolved distro logo replaces Apps");
            const image = key.children.find(child => child.status === Image.Ready && child.visible);
            verify(image && image.Accessible.ignored);
            tryVerify(() => grabImage(key).pixel(28, 16).toString() === "#ff0000", 1000, "preserve the artwork");
            tryVerify(() => grabImage(key).pixel(18, 16).toString() === "#ffffff", 1000, "normal foreground edge");
            mouseClick(key, 1, 1); // Target includes the area outside the artwork.
            compare(drawer.request, "launcher:true:explicit");
            compare(key.selected, true);
            tryVerify(() => grabImage(key).pixel(18, 16).toString() === "#000000", 1000, "selected foreground edge");
            key.Accessible.pressAction();
            compare(drawer.request, "launcher:false:explicit");
            compare(key.selected, false);
            mouseClick(key, key.width / 2, key.height / 2);
            compare(drawer.request, "launcher:true:explicit");
            compare(key.selected, true);
            SysInfo.osLogo = "";
            verify(label(key, "Apps"));
            SysInfo.isDefaultLogo = true;
            Config.launcher = ({enabled:false});
            verify(!key.visible);
            compare(key.width, 0);
        } finally {
            drawer.launcher = false;
            SysInfo.osLogo = "";
            SysInfo.isDefaultLogo = true;
            Config.launcher = ({enabled:true});
        }
    }

    function test_lightGlassForegroundIsScoped() {
        const panel = createTemporaryObject(bar, testCase, {width: 1440});
        const oldCpuState = SystemUsage.cpuState;
        const oldCpuPerc = SystemUsage.cpuPerc;
        const oldLauncher = drawer.launcher;
        try {
            Colours.light = true;
            drawer.launcher = false;
            SystemUsage.cpuState = { available: true, stale: false };
            SystemUsage.cpuPerc = 0.25;
            Config.bar.showQuickSettings = true;
            Config.bar.telemetry.showCpu = true;
            tryVerify(() => !!label(panel, "CPU 25%"));
            const clock = label(panel, "12:00"), date = label(panel, "Mon, Jan 2");
            const cpu = label(panel, "CPU 25%").children.find(item => item.text === "CPU 25%");
            const gear = findChild(panel, "settingsGear");
            const apps = label(panel, "Apps");
            verify(clock && date && cpu && gear && apps);
            verify(Qt.colorEqual(date.color, "#d3c2c9"));
            verify(Qt.colorEqual(clock.color, "#5c6a72"));

            panel.glassSurface = true;
            verify(Qt.colorEqual(date.color, "#28322d"));
            for (const text of [clock, cpu, gear]) verify(Qt.colorEqual(text.color, "#202624"));
            verify(Qt.colorEqual(apps.color, "#5c6a72"), "the launcher key has its own backing");
            drawer.utilities = true;
            verify(Qt.colorEqual(gear.color, Colours.palette.m3onPrimary), "selection has its own backing");
            drawer.utilities = false;

            panel.glassSurface = false;
            verify(Qt.colorEqual(date.color, "#d3c2c9"));
            for (const text of [clock, cpu, gear]) verify(Qt.colorEqual(text.color, "#5c6a72"));
            Colours.light = false;
            panel.glassSurface = true;
            verify(Qt.colorEqual(date.color, "silver"));
            for (const text of [clock, cpu, gear]) verify(Qt.colorEqual(text.color, "white"));
        } finally {
            Colours.light = false;
            SystemUsage.cpuState = oldCpuState;
            SystemUsage.cpuPerc = oldCpuPerc;
            drawer.launcher = oldLauncher;
            Config.bar.showQuickSettings = Config.bar.telemetry.showCpu = false;
            drawer.utilities = false;
        }
    }
}
