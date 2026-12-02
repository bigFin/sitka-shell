import QtQuick
import QtTest
import "."

TestCase {
    id: testCase
    name: "TopBarTelemetry"
    when: windowShown
    visible: true
    width: 1440
    height: 100

    Component {
        id: bar
        TopBar { width: 900; height: 32; screen: ({name:"fixture"}); visibilities: ({launcher:false}) }
    }
    function label(item, text) {
        if (item.visible && item.text === text) return item;
        for (const child of item.children) {
            const found = label(child, text);
            if (found) return found;
        }
        return null;
    }
    function counts(cpu, memory) {
        tryCompare(SystemUsage, "cpuRefs", cpu);
        tryCompare(SystemUsage, "memoryRefs", memory);
    }
    QtObject {
        id: drawer
        property bool launcher
        property string request
        function setDrawer(name, open, intent) { request = [name, open, intent].join(":"); launcher = open }
    }
    function test_optionalRoutes() {
        const first = createTemporaryObject(bar, testCase, {width: 1440, visibilities: drawer});
        function key(name) { const k = findChild(first, name); return k && k.visible ? k : null; }
        compare(Config.bar.showTrayOverflow, false);
        compare(Config.bar.showQuickSettings, false);
        Config.bar.showTrayOverflow = true;
        verify(!key("trayKey"), "empty tray takes no space");
        SystemTray.items.values = Array.from({length: 30}, (_, i) => ({title:"Item " + i}));
        verify(key("trayKey") && !key("settingsKey"));
        Config.bar.showTrayOverflow = false;
        Config.bar.showQuickSettings = true;
        verify(!key("trayKey") && key("settingsKey"));
        key("settingsKey").Accessible.pressAction();
        compare(drawer.request, "utilities:true:explicit");
        Config.bar.showTrayOverflow = true;
        Config.bar.telemetry.showCpu = Config.bar.telemetry.showMemory = true;
        tryVerify(() => !!key("trayKey") && !!key("settingsKey"));
        key("trayKey").Accessible.pressAction();
        compare(drawer.request, "trayOverflow:true:explicit");
        const strip = first.children.find(child => child.count === 3);
        let readingsOnly = false;
        for (let w = 1400; w >= 480; w -= 20) {
            first.width = w;
            for (const row of first.children.filter(c => c.forceLayout && c.spacing > 0).reverse()) row.forceLayout();
            compare(strip.width, 90);
            const controls = [strip, key("trayKey"), key("settingsKey"), label(first, "CPU —"), label(first, "RAM 75% stale"), label(first, "Mon  12:00")].filter(Boolean);
            if (!key("trayKey") && !key("settingsKey") && SystemUsage.cpuRefs && SystemUsage.memoryRefs) readingsOnly = true;
            for (let i = 1; i < controls.length; i++) {
                const a = controls[i-1], b = controls[i];
                const right = a.mapToItem(first, a.width, 0).x, left = b.mapToItem(first, 0, 0).x;
                verify(right <= left, `width ${w}: ${a.objectName || a.text} ends ${right}, ${b.objectName || b.text} starts ${left}`);
            }
        }
        verify(!key("trayKey") && !key("settingsKey"));
        verify(readingsOnly, "keys yielded before the readings");
        Config.bar.showTrayOverflow = Config.bar.showQuickSettings = false;
        Config.bar.telemetry.showCpu = Config.bar.telemetry.showMemory = false;
        SystemTray.items.values = [];
    }
    function test_launcherLogo() {
        const first = createTemporaryObject(bar, testCase, {visibilities: drawer});
        const key = first.children.find(child => child.Accessible.name === "Open launcher");
        verify(key);
        compare(key.Accessible.role, Accessible.Button);
        compare(key.width, 56);
        compare(key.height, first.height);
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
        Config.launcher = ({enabled:true});

    }
    function test_codexWeekly() {
        const first = createTemporaryObject(bar, testCase);
        compare(Config.bar.telemetry.showCodexWeekly, false);
        compare(AgentUsage.codexRefs, 0);
        Config.bar.telemetry.showCodexWeekly = true;
        const meter = label(first, "Codex —");
        verify(meter);
        const dial = meter.children.find(child => child.remainingPercent !== undefined);
        verify(dial);
        compare(dial.remainingPercent, -1);
        compare(meter.Accessible.name, "Codex weekly usage unavailable");
        tryCompare(AgentUsage, "codexRefs", 1);
        AgentUsage.codexWeeklyQuota = ({usedPercent: 0, resetsAt: null});
        verify(label(first, "Codex 100% left"));
        compare(dial.remainingPercent, 100);
        AgentUsage.codexWeeklyQuota = ({usedPercent: 43.25, resetsAt: null});
        verify(label(first, "Codex 56.75% left"));
        compare(dial.remainingPercent, 56.75);
        compare(meter.Accessible.name, "Codex weekly: 56.75% left");
        AgentUsage.codexWeeklyQuota = ({usedPercent: 89.9});
        compare(dial.sweepInk, dial.ink);
        AgentUsage.codexWeeklyQuota = ({usedPercent: 90});
        compare(dial.sweepInk, Qt.color(Colours.palette.m3error));
        AgentUsage.codexWeeklyQuota = ({usedPercent: 100});
        verify(label(first, "Codex 0% left"));
        const hasWarningMark = () => {
            const img = grabImage(first), pos = dial.mapToItem(first, 0, 0);
            for (let y = 10; y < 18; ++y) for (let x = 0; x < 7; ++x) {
                const c = img.pixel(Math.round(pos.x) + x, Math.round(pos.y) + y);
                if (c.r - c.g > 0.13) return true;
            }
            return false;
        };
        tryVerify(hasWarningMark, 1000, "an exhausted dial still has warning ink");
        AgentUsage.codexError = "request failed";
        verify(label(first, "Codex —"));
        compare(dial.remainingPercent, -1);
        compare(dial.sweepInk, dial.ink);
        tryVerify(() => !hasWarningMark());
        Config.bar.telemetry.showCodexWeekly = false;
        tryCompare(AgentUsage, "codexRefs", 0);
        verify(!label(first, "Codex —"));
        AgentUsage.codexError = "";
        AgentUsage.codexWeeklyQuota = null;
    }
    function test_weeklyFit() {
        Config.bar.telemetry.showCpu = Config.bar.telemetry.showMemory = Config.bar.telemetry.showBattery = true;
        const first = createTemporaryObject(bar, testCase);
        const dev = UPower.displayDevice;
        dev.ready = dev.isPresent = dev.isLaptopBattery = true;
        dev.state = UPowerDeviceState.Discharging;
        dev.percentage = 0.73;
        dev.changeRate = 11.7;
        const strip = first.children.find(child => child.count === 3);
        const reset = new Date(2030, 0, 2, 9, 15);
        AgentUsage.codexWeeklyQuota = ({usedPercent: 100, resetsAt: reset.getTime()});
        const compact = "Codex 0% left";
        const detail = compact + " · resets on " + reset.toLocaleDateString(Qt.locale(), Locale.ShortFormat);
        Config.bar.telemetry.showCodexWeekly = true;
        first.width = 1440;
        tryVerify(() => !!label(first, detail));
        const meter = label(first, detail);
        const caption = meter.children.find(c => c.visible && c.font && c.text === detail);
        verify(caption, "the reported local reset date is in the visible Text, not just its accessible name");
        const name = meter.Accessible.name;
        verify(name.includes(reset.toLocaleTimeString(Qt.locale(), Locale.ShortFormat)));
        AgentUsage.claudeQuota = ({usedPercent: 10, resetText:"Resets Fri 9am"});
        Config.bar.telemetry.showClaudeWeekly = true;
        tryVerify(() => !!label(first, "Claude 90% left · Resets Fri 9am"));
        let bothCompact = false, sawCompact = false, sawBatteryOnly = false;
        for (let w = 1000; w >= 450; w -= 20) {
            first.width = w;
            first.children.find(child => child.forceLayout && child.spacing === 12).forceLayout();
            compare(strip.width, 90);
            // Adding both keys must not change any existing instrument's caption or position.
            const instruments = () => first.children.find(c => c.forceLayout && c.spacing === 12).children
                .filter(c => c.visible && c.width > 0).map(c => [c.item?.text || c.text, c.mapToItem(first, 0, 0).x, c.width]);
            const without = instruments();
            SystemTray.items.values = [{}];
            Config.bar.showQuickSettings = Config.bar.showTrayOverflow = true;
            compare(instruments(), without);
            Config.bar.showQuickSettings = Config.bar.showTrayOverflow = false;
            SystemTray.items.values = [];
            const bat = label(first, "73% −11.7W");
            const weekly = label(first, compact) || label(first, detail);
            if (weekly) {
                verify(bat);
                verify(strip.x + strip.width + 8 <= bat.mapToItem(first, 0, 0).x);
                const batteryEnd = bat.mapToItem(first, bat.width, 0).x;
                const quotaStart = weekly.mapToItem(first, 0, 0).x;
                verify(batteryEnd < quotaStart, `width ${w}: battery ends ${batteryEnd}, quota starts ${quotaStart}`);
                if (weekly.text === compact) {
                    compare(caption.text, compact);
                    compare(weekly.Accessible.name, name);
                    sawCompact = true;
                }
                if (weekly.text === compact && label(first, "Claude 90% left")) bothCompact = true;
            } else if (bat) {
                sawBatteryOnly = true;
                counts(1, 1);
                compare(AgentUsage.codexRefs, 0);
            }
        }
        verify(sawCompact && sawBatteryOnly, "drop reset, then weekly, before existing telemetry");
        verify(bothCompact, "both providers fit before either reset caption");
        first.width = 1250;
        tryCompare(AgentUsage, "codexRefs", 1);
        first.visible = false;
        tryCompare(AgentUsage, "codexRefs", 0);
        tryCompare(AgentUsage, "claudeRefs", 0);
        Config.bar.telemetry.showCpu = Config.bar.telemetry.showMemory = Config.bar.telemetry.showBattery = false;
        Config.bar.telemetry.showCodexWeekly = false;
        Config.bar.telemetry.showClaudeWeekly = false;
        AgentUsage.codexWeeklyQuota = null;
    }
    function test_claudeWeekly() {
        const first = createTemporaryObject(bar, testCase);
        compare(Config.bar.telemetry.showClaudeWeekly, false);
        Config.bar.telemetry.showClaudeWeekly = true;
        const second = createTemporaryObject(bar, testCase);
        tryCompare(AgentUsage, "claudeRefs", 2);
        compare(AgentUsage.codexRefs, 0);
        AgentUsage.claudeQuota = ({usedPercent: 100});
        verify(label(first, "Claude 0% left"));
        AgentUsage.claudeError = "stale read";
        verify(label(first, "Claude —"));
        AgentUsage.claudeError = "";
        AgentUsage.claudeQuota = null;
        verify(label(second, "Claude —"));
        first.width = 230;
        tryCompare(AgentUsage, "claudeRefs", 1);
        Config.services.agentUsage.showClaude = false;
        tryCompare(AgentUsage, "claudeRefs", 0);
        verify(!label(second, "Claude —"));
        Config.bar.telemetry.showClaudeWeekly = false;
        Config.services.agentUsage.showClaude = true;
    }
    function test_papertoy() {
        const first = createTemporaryObject(bar, testCase);
        const second = createTemporaryObject(bar, testCase, {y:40});
        const keyOf = item => findChild(item, "papertoyKey");
        verify(!keyOf(first));
        const original = Config.bar.entries.slice();
        Config.bar.entries = [{id:"papertoy", enabled:true}];
        const key = keyOf(first);
        verify(key && key.visible);
        compare(key.Accessible.name, "Papertoy wallpaper: off");
        verify(key.Accessible.checkable && !key.Accessible.checked);
        const sample = key.mapToItem(first, 4, 8);
        const fill = () => grabImage(first).pixel(sample.x, sample.y).toString();
        tryVerify(() => fill() === "#808080");
        mouseClick(key);
        verify(Papertoy.mode === "on" && keyOf(second).selected && key.Accessible.checked);
        tryVerify(() => fill() === "#008000");
        key.Accessible.pressAction();
        compare(Papertoy.mode, "off");
        key.forceActiveFocus();
        keyClick(Qt.Key_Space);
        compare(Papertoy.mode, "on");
        keyClick(Qt.Key_Return);
        compare(Papertoy.mode, "off");
        Papertoy.mode = "auto";
        compare(key.label, "Auto");
        compare(keyOf(second).Accessible.name, "Papertoy wallpaper: auto");
        first.width = 230;
        tryVerify(() => !keyOf(first)?.visible);
        tryCompare(first.children.find(child => child.count === 3), "width", 90);
        Config.bar.entries = original;
        tryVerify(() => !keyOf(second)?.visible);
        compare(Papertoy.mode, "auto");
        Papertoy.mode = "off";
    }
    function test_battery() {
        const first = createTemporaryObject(bar, testCase);
        compare(Config.bar.telemetry.showBattery, false);
        compare(findChild(first, "batteryReading"), null);
        compare(Probe.deviceStarts, 0);
        Config.bar.telemetry.showBattery = true;
        const reading = findChild(first, "batteryReading");
        verify(reading);
        const gauge = reading.children.find(child => child.level !== undefined);
        verify(gauge);
        const dev = UPower.displayDevice;
        verify(!reading.visible);
        dev.ready = true;
        dev.isPresent = true;
        verify(!reading.visible); // Desktop or peripheral, not a system battery.
        dev.isLaptopBattery = true;
        verify(label(first, "—")); // Unknown state and default numeric fields.
        dev.state = UPowerDeviceState.Empty;
        verify(label(first, "0% empty"));
        compare(gauge.level, 0);
        dev.state = UPowerDeviceState.Charging;
        verify(label(first, "— charge")); // Optional Percentage also defaults to 0 in Quickshell.
        compare(gauge.level, -1);
        UPower.onBattery = false;
        compare(gauge.pluggedIn, true);
        dev.percentage = 0.73;
        dev.changeRate = 11.7;
        dev.state = UPowerDeviceState.Charging;
        verify(label(first, "73% +11.7W"));
        verify(reading.Accessible.name.includes("AC power") && reading.Accessible.name.includes("charge"));
        UPower.onBattery = true;
        dev.state = UPowerDeviceState.Discharging;
        verify(label(first, "73% −11.7W"));
        compare(gauge.level, 0.73);
        compare(gauge.pluggedIn, false);
        verify(reading.Accessible.name.includes("73% drain") && !reading.Accessible.name.includes("AC power"));
        dev.percentage = 0.201;
        compare(gauge.fillInk, gauge.ink);
        dev.percentage = 0.20;
        compare(gauge.fillInk, Qt.color(Colours.palette.m3error));
        for (const state of [UPowerDeviceState.Charging, UPowerDeviceState.PendingDischarge, UPowerDeviceState.Unknown]) {
            dev.state = state;
            compare(gauge.fillInk, gauge.ink);
        }
        dev.state = UPowerDeviceState.Discharging;
        dev.percentage = 0.73;
        dev.changeRate = 0; // UPower cannot distinguish an unsupported rate from zero.
        verify(label(first, "73% drain"));
        dev.percentage = NaN;
        verify(label(first, "— drain"));
        dev.percentage = 1;
        dev.state = UPowerDeviceState.FullyCharged;
        verify(label(first, "100% full"));
        UPower.onBattery = false;
        compare(gauge.pluggedIn, true);
        verify(reading.Accessible.name.includes("AC power"));
        // Both prongs are neutral; remove AC without changing the level or state.
        const prongs = () => {
            const img = grabImage(first), pos = gauge.mapToItem(first, 0, 0);
            return [30, 34].map(x => img.pixel(Math.round(pos.x) + x, Math.round(pos.y) + 4).r);
        };
        tryVerify(() => prongs().every(r => r > 0.4));
        dev.state = UPowerDeviceState.PendingCharge;
        verify(label(first, "100% hold") && gauge.pluggedIn);
        UPower.onBattery = true;
        tryVerify(() => prongs().every(r => r < 0.1));
        dev.state = UPowerDeviceState.FullyCharged;
        const other = createTemporaryObject(bar, testCase);
        verify(label(other, "100% full"));
        compare(Probe.deviceStarts, 1);
        counts(0, 0); // Neither screen leases polled CPU or RAM domains.
        first.width = 238;
        tryVerify(() => !findChild(first, "batteryReading"));
        verify(label(first, "12:00"));
        tryCompare(first.children.find(child => child.count === 3), "width", 90);
        first.width = 900;
        verify(label(first, "100% full"));
        other.visible = false;
        tryVerify(() => !findChild(other, "batteryReading"));
        dev.isPresent = false;
        verify(!label(first, "100% full"));
        // Absence shouldn't change CPU placement or the clock/workspace fit.
        Config.bar.telemetry.showCpu = true;
        first.width = 410;
        counts(1, 0);
        verify(label(first, "CPU —"));
        tryCompare(first.children.find(child => child.count === 3), "width", 90);
        dev.isPresent = true;
        counts(1, 0);
        tryVerify(() => !findChild(first, "batteryReading"));
        Config.bar.telemetry.showCpu = false;
        Config.bar.telemetry.showBattery = false;
        tryVerify(() => !findChild(first, "batteryReading"));
    }
    function test_lifecycle() {
        const first = createTemporaryObject(bar, testCase);
        verify(first);
        verify(Config.bar.telemetry !== undefined, "independent top-bar telemetry switches");
        compare(Config.bar.telemetry.showCpu, false);
        compare(Config.bar.telemetry.showMemory, false);
        counts(0, 0);
        Config.bar.telemetry.showCpu = true;
        counts(1, 0);
        verify(label(first, "CPU —"));
        SystemUsage.cpuState = ({available:true, stale:false});
        verify(label(first, "CPU 0%"));
        Config.bar.telemetry.showMemory = true;
        counts(1, 1);
        verify(label(first, "RAM 75% stale"));
        const other = createTemporaryObject(bar, testCase);
        counts(2, 2);
        other.visible = false;
        counts(1, 1);
        first.width = 238; // Three workspace buttons still fit beside the short clock.
        counts(0, 0);
        verify(!label(first, "CPU 0%") && !label(first, "RAM 75% stale"));
        verify(label(first, "12:00"));
        const strip = first.children.find(child => child.count === 3);
        verify(strip);
        tryCompare(strip, "width", 90);
        first.width = 900;
        counts(1, 1);
        Config.bar.telemetry.showCpu = false;
        counts(0, 1);
        verify(!label(first, "CPU 0%") && label(first, "RAM 75% stale"));
        other.visible = true;
        counts(0, 2);
        first.destroy();
        counts(0, 1);
        other.destroy();
        counts(0, 0);
    }
}
