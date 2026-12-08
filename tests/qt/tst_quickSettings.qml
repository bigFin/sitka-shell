import QtQuick
import QtQuick.Controls as Controls
import QtTest
import "."

TestCase {
    id: testCase
    name: "QuickSettings"
    when: windowShown
    visible: true
    width: 1200; height: 80

    component Output: QtObject {
        property bool launcher: false
        property bool utilities: false
        function setDrawer(name, open, intent) {
            testCase.compare(name, "utilities"); testCase.compare(intent, "explicit"); utilities = open;
        }
    }
    Component { id: bar; TopBar { height: 32; visibilities: Output {} } }
    function test_responsiveTarget() {
        const wide = createTemporaryObject(bar, testCase, {width: 1200, screen: {name:"wide"}});
        const panel = createTemporaryObject(bar, testCase, {width: 1200, y:40, screen: {name:"small"}});
        const key = findChild(panel, "settingsKey"), other = findChild(wide, "settingsKey");
        const name = "Quick Settings";
        try {
            Config.bar.showTrayOverflow = Config.bar.status.showAudio = Config.bar.showQuota = true;
            SystemTray.items.values = Array.from({length:12}, (_,i) => ({title:"App" + i, icon:""}));
            Config.bar.showQuickSettings = true;
            verify(other.visible);
            compare(other.label, "");
            compare(other.width, 28);
            compare(findChild(other, "settingsGear").text, "settings");
            waitForRendering(wide);
            mouseClick(other); verify(other.Accessible.checked && !key.selected);
            let sawCompact = false, sawAbsent = false;
            for (let w = 1000; w >= 240; w -= 8) {
                panel.width = w;
                wait(20); // Settle the clock width and nested rows before classifying the layout.
                const row = findChild(panel, "quotaKey").parent, strip = panel.children.find(c => c.count === 3);
                compare(strip.width, 90);
                let end = strip.x + strip.width;
                for (const control of row.children.filter(c => c.visible && c.width > 0)) {
                    const x = control.mapToItem(panel, 0, 0).x;
                    verify(x >= end, `width ${w}: ${control.objectName} starts at ${x}, previous ends at ${end}`);
                    end = x + control.width;
                }
                const clockGroup = panel.children.find(c => c.statCount !== undefined);
                verify(end <= clockGroup.x && clockGroup.x + clockGroup.width <= w);
                const availability = [panel.audioAvailable, panel.quotaAvailable];
                const shown = key.visible, n = panel.hiddenTrayItems.length;
                compare(panel.settingsEntryVisible, shown);
                Config.bar.showQuickSettings = false;
                compare([panel.audioAvailable, panel.quotaAvailable], availability, "keep volume and quota at " + w);
                if (!shown) compare(panel.hiddenTrayItems.length, n, "no invisible slot at " + w);
                Config.bar.showQuickSettings = true;
                if (!shown) { sawAbsent = true; continue; }
                compare(key.width, 28); compare(key.height, panel.height);
                compare(key.label, "");
                const clock = clockGroup.children.find(item => item.children.some(child => child.text === "12:00"));
                verify(clock.mapToItem(panel, clock.width, 0).x < key.mapToItem(panel, 0, 0).x);
                compare(key.mapToItem(panel, key.width, 0).x, w - 12);
                compare(panel.settingsAnchor, w - 12);
                verify(findChild(panel, "inline:App0").visible);
                compare(findChild(panel, "trayKey").visible, panel.hiddenTrayItems.length > 0);
                if (!sawCompact) {
                    wait(40); // Let the nested rows settle before sending pointer events.
                    compare(key.Accessible.name, name); compare(key.Accessible.role, Accessible.Button);
                    verify(findChild(key, "settingsGear").visible);
                    mouseMove(key, 1, 1); tryVerify(() => key.Controls.ToolTip.visible); compare(key.Controls.ToolTip.text, name);
                    mouseClick(key, 1, 1); verify(key.selected && key.Accessible.checked);
                    key.forceActiveFocus(); keyClick(Qt.Key_Space); verify(!key.selected);
                    key.Accessible.pressAction(); verify(key.selected && other.selected);
                    keyClick(Qt.Key_Return); verify(!key.selected && other.selected);
                    sawCompact = true;
                }
            }
            verify(sawCompact && sawAbsent);
            panel.width = 1200; tryVerify(() => panel.settingsEntryVisible);
            compare(key.width, 28);
            Config.bar.showQuickSettings = false; verify(!key.visible && !other.visible);
        } finally {
            Config.bar.showQuickSettings = Config.bar.showTrayOverflow = Config.bar.status.showAudio = Config.bar.showQuota = false;
            SystemTray.items.values = [];
        }
    }
}
