import QtQuick
import QtTest
import QtQuick.Controls as Controls
import "."

TestCase {
    id: testCase
    name: "TopBarQuota"
    when: windowShown
    visible: true
    width: 1000; height: 100
    QtObject {
        id: drawer
        property bool launcher: false
        property bool usageSelected: false
        property string request
        function toggleUsage() { usageSelected = !usageSelected; request = "usage:" + usageSelected; }
    }
    Component { id: bar; TopBar { height: 32; screen: ({name:"fixture"}); visibilities: drawer } }

    function test_quotaKey() {
        const first = createTemporaryObject(bar, testCase, {width: 1000});
        const key = () => findChild(first, "quotaKey");
        const visible = () => !!key()?.visible;
        compare(Config.bar.showQuota, false);
        verify(!visible());
        Config.services.agentUsage.showClaude = Config.services.agentUsage.showCodex = false;
        Config.bar.showQuota = true;
        verify(!visible(), "no provider, no target");
        for (const provider of ["showCodex", "showClaude"]) {
            Config.services.agentUsage[provider] = true;
            tryVerify(visible);
            tryCompare(AgentUsage, "viewRefs", 1, 500, "visible gauge acquires without opening details");
            const loading = provider === "showCodex" ? "codexLoading" : "claudeLoading";
            AgentUsage[loading] = true;
            compare(key().Accessible.name, "Usage limits · Checking " + (provider === "showCodex" ? "Codex" : "Claude") + " weekly…");
            AgentUsage[loading] = false;
            compare(key().Accessible.role, Accessible.Button);
            compare(key().width, 108);
            compare(AgentUsage.codexRefs, 0);
            compare(AgentUsage.claudeRefs, 0);
            for (const row of first.children.filter(c => c.forceLayout && c.spacing > 0).reverse()) row.forceLayout();
            mouseClick(key());
            compare(drawer.request, "usage:true");
            verify(key().Accessible.checked);
            mouseMove(key(), key().width / 2, key().height / 2);
            tryCompare(key(), "containsMouse", true);
            wait(800); // Also cover the platform's delayed tooltip.
            verify(!key().Controls.ToolTip.visible, "an open Usage tab must not have its tabs covered by the meter tooltip");
            key().Accessible.pressAction();
            compare(drawer.request, "usage:false");
            Config.services.agentUsage[provider] = false;
            verify(!visible());
            tryCompare(AgentUsage, "viewRefs", 0);
        }
        Config.services.agentUsage.showClaude = Config.services.agentUsage.showCodex = true;
        Config.bar.telemetry.showCodexWeekly = true;
        tryCompare(AgentUsage, "codexRefs", 1);
        verify(visible());
        Config.bar.showQuota = false;
        verify(!visible());
        compare(AgentUsage.codexRefs, 1);
        Config.bar.telemetry.showCodexWeekly = false;
        Config.bar.showQuota = true;
        first.width = 230;
        tryVerify(() => !visible());
        tryCompare(AgentUsage, "viewRefs", 0, 500, "width shedding releases demand");
        first.width = 1000;
        tryCompare(AgentUsage, "viewRefs", 1);
        first.height = 0;
        tryCompare(AgentUsage, "viewRefs", 0);
        first.height = 32;
        const other = createTemporaryObject(bar, testCase, {width: 1000});
        tryCompare(AgentUsage, "viewRefs", 2);
        first.visible = false;
        tryCompare(AgentUsage, "viewRefs", 1);
        other.visible = false;
        tryCompare(AgentUsage, "viewRefs", 0);
        tryCompare(first.children.find(child => child.count === 3), "width", 90);
        Config.bar.showQuota = false;
    }
    function test_settingsCaptionLeavesRoomForCompactQuota() {

        const panel = createTemporaryObject(bar, testCase, {width: 1000});
        const settings = findChild(panel, "settingsKey"), quota = findChild(panel, "quotaKey");
        try {
            Config.bar.showQuickSettings = Config.bar.showQuota = true;
            Config.bar.showTrayOverflow = true;
            SystemTray.items.values = ["one", "two", "three", "four"].map(title => ({title}));
            const keys = settings.parent;
            let checked = false;
            for (let w = 900; w >= 320; w -= 8) {
                panel.width = w;
                const available = keys.room - keys.trayMinimum;
                if (available >= settings.fullWidth && available < settings.fullWidth + keys.minimumQuota + keys.spacing) {
                    verify(quota.visible && settings.visible && !settings.full, "Keep both controls before expanding Settings at " + w);
                    checked = true;
                }
            }
            verify(checked);
        } finally {
            Config.bar.showQuickSettings = Config.bar.showQuota = Config.bar.showTrayOverflow = false;
            SystemTray.items.values = [];
        }
    }
    function test_quotaDisplay() {
        const panel = createTemporaryObject(bar, testCase, {width: 1000});
        const key = findChild(panel, "quotaKey");
        try {
            compare(Config.bar.quotaDisplay, "aggregate");
            Config.bar.showQuota = true;
            Config.bar.quotaDisplay = "stacked"; // retired mode selects the default gauge
            compare(key.width, 108);
            Config.bar.quotaDisplay = "side-by-side";
            tryCompare(key.Accessible, "name", "Usage limits · Codex weekly: Unavailable · Claude weekly: Unavailable");
            const tracks = key.children.find(c => c.item?.slots !== undefined).item;
            const left = findChild(tracks, "quotaTrack0"), right = findChild(tracks, "quotaTrack1");
            verify(left && right);
            compare(left.y, right.y);
            verify(right.x >= left.x + left.width + 8);
            verify(tracks.withReset);
            verify(key.width < 240 && key.width > 150);
            for (const path of ["", "relative", "https://example.invalid", "//example.invalid"]) {
                Paths.config = path;
                compare(tracks.logoBase, "");
            }

            compare(AgentUsage.viewRefs, 1);
            panel.width = 230;
            tryVerify(() => !key.visible);
            tryCompare(AgentUsage, "viewRefs", 0);
        } finally {
            Config.bar.showQuota = false;
            Config.bar.quotaDisplay = "aggregate";
            Paths.config = "";
        }
    }
    function test_inlineInstrumentPaint() {
        const panel = createTemporaryObject(bar, testCase, {width: 1000});
        try {
            Config.bar.showQuota = true;
            Config.bar.quotaDisplay = "side-by-side";
            AgentUsage.codexUpdatedMs = Time.date.getTime();
            const sample = used => { AgentUsage.providers = [{provider:"codex", id:"codex-codex", usedPercent:used}]; wait(40); };
            const key = findChild(panel, "quotaKey");
            sample(0);
            const cell = findChild(key, "quotaTrack0"), origin = cell.mapToItem(panel, 0, 0);
            const x0 = Math.round(origin.x), y0 = Math.round(origin.y), image = grabImage(panel);
            let lines = [];
            for (let y = 0; y < cell.height; y++) {
                if (Array.from({length:cell.width}, (_,x) => image.pixel(x0+x, y0+y)).every(c => Qt.colorEqual(c, Colours.palette.m3primary))) lines.push(y);
            }

            compare(lines.length, 2, "A full cell has one continuous two-pixel telemetry rail");
            compare(lines[1], lines[0]+1);
            const rail = () => { const im = grabImage(panel); return Array.from({length:cell.width}, (_,x) => im.pixel(x0+x, y0+lines[0]).toString()); };
            sample(100); const empty = rail();
            sample(99.999); const tiny = rail();
            compare(tiny[0], "#fa8072"); verify(empty[0] !== tiny[0]); compare(tiny.slice(1), empty.slice(1));
            sample(.001); const nearly = rail(); compare(nearly[nearly.length-1], empty[empty.length-1]);
            compare(nearly.filter(c => Qt.colorEqual(c, Colours.palette.m3primary)).length, nearly.length-1);
            const frame = key.mapToItem(panel, 3, 4);
            const edge = () => grabImage(panel).pixel(Math.round(frame.x), Math.round(frame.y));
            const idle = edge();
            key.forceActiveFocus(); tryVerify(() => key.activeFocus && Qt.colorEqual(edge(), Colours.palette.m3onSurface));
            verify(!Qt.colorEqual(idle, edge()));
            keyClick(Qt.Key_Space); verify(key.Accessible.checked);
            keyClick(Qt.Key_Return); verify(!key.Accessible.checked);
        } finally {
            Config.bar.showQuota = false; Config.bar.quotaDisplay = "aggregate"; AgentUsage.providers = [];
        }
    }
    function test_inlineGeminiWeek() {
        const panel = createTemporaryObject(bar, testCase, {width: 1800});
        const key = findChild(panel, "quotaKey"), cfg = Config.services.agentUsage;
        const google = "Antigravity · Gemini Models · weekly";
        const other = "Antigravity · Claude and GPT Models · weekly";
        const bucket = (name, usedPercent, window = "weekly") => ({provider:"antigravity", name, window, usedPercent});
        const short = bucket("Antigravity · Gemini Models · 5h", 99, "5h");
        try {
            Config.bar.showQuota = cfg.showAntigravity = true;
            Config.bar.quotaDisplay = "side-by-side";
            AgentUsage.antigravityUpdatedMs = Time.date.getTime();
            AgentUsage.providers = [bucket(other, 98), short, bucket(google, 57.5)];
            const prefix = "Usage limits · Codex weekly: Unavailable · Claude weekly: Unavailable · ";
            compare(key.Accessible.name, prefix + google + ": 43% left · 2 more in details");
            cfg.showCodex = cfg.showClaude = false;
            compare(key.Accessible.name, "Usage limits · " + google + ": 43% left · 2 more in details");
            AgentUsage.providers = [bucket(other, 98), short];
            compare(key.Accessible.name, "Usage limits · " + google + ": Unavailable · 2 more in details");
            // The compact fallback cannot promote the drawer-only group either.
            AgentUsage.providers = [bucket(other, 98), short, bucket(google, 57.5)];
            let compact = false;
            for (let w = 680; w >= 250; w -= 4) {
                panel.width = w;
                if (key.visible && key.width === 32) { compact = true; break; }
            }
            verify(compact);
            compare(key.Accessible.name, "Usage limits · " + google + ": 43% left");
            AgentUsage.providers = [bucket(other, 98)];
            compare(key.Accessible.name, "Usage limits · " + google + " unavailable");
            Config.bar.quotaDisplay = "aggregate";
            compare(key.Accessible.name, "Usage limits · " + other + ": 2% left");
        } finally {
            cfg.showAntigravity = Config.bar.showQuota = false;
            cfg.showCodex = cfg.showClaude = true;
            Config.bar.quotaDisplay = "aggregate";
            AgentUsage.providers = [];
        }
    }
    function test_countComposedDetails() {
        const panel = createTemporaryObject(bar, testCase, {width:1800});
        const cfg = Config.services.agentUsage, key = findChild(panel, "quotaKey");
        const ag = (group, window, usedPercent) => ({provider:"antigravity", group, window, usedPercent, name:"Antigravity · " + group + " · " + window});
        const google = ag("Gemini Models", "weekly", 25), other = ag("Other Models", "weekly", 98);
        const short = ag("Gemini Models", "5h", 99), invalid = ag("Other Models", "5h", null);
        const codex = {provider:"codex", id:"codex-codex", windowDurationMins:300, usedPercent:64};
        const claude = {provider:"claude", usedPercent:35};
        try {
            Config.bar.showQuota = cfg.showAntigravity = true; Config.bar.quotaDisplay = "side-by-side";
            AgentUsage.antigravityUpdatedMs = Time.date.getTime();
            AgentUsage.providers = [google, other, short, invalid];
            const prefix = "Usage limits · Codex weekly: Unavailable · Claude weekly: Unavailable · Antigravity · Gemini Models · weekly: ";
            compare(key.Accessible.name, prefix + "75% left · 2 more in details", "A rejected short sample is not a drawer row");
            AgentUsage.codexFiveHourQuotas = [codex]; AgentUsage.claudeFiveHourQuota = claude;
            compare(key.Accessible.name, prefix + "75% left · 4 more in details");
            AgentUsage.providers = [short, other];
            compare(key.Accessible.name, prefix + "Unavailable · 4 more in details", "The featured other week counts once");
            AgentUsage.claudeFiveHourQuota = null; AgentUsage.codexFiveHourQuotas = [];
            compare(key.Accessible.name, prefix + "Unavailable · 2 more in details");
            Config.bar.quotaDisplay = "aggregate";
            verify(key.Accessible.name.includes(other.name + ": 2% left"));
        } finally {
            Config.bar.showQuota = cfg.showAntigravity = false; Config.bar.quotaDisplay = "aggregate";
            AgentUsage.providers = []; AgentUsage.codexFiveHourQuotas = []; AgentUsage.claudeFiveHourQuota = null;
        }
    }
    function test_longCountAtBareBankThreshold() {
        const panel = createTemporaryObject(bar, testCase, {width:1000});
        const key = findChild(panel, "quotaKey"), cfg = Config.services.agentUsage;
        try {
            Config.bar.showQuota = cfg.showAntigravity = true; cfg.showClaude = false;
            Config.bar.quotaDisplay = "side-by-side";
            AgentUsage.providers = Array.from({length:100}, (_, i) => ({provider:"antigravity", window:"weekly",name:"group " + i, usedPercent:i}));
            let checked = false;
            for (let w = 320; w < 960; w++) {
                panel.width = w;
                const tracks = key.children.find(c => c.item?.slots !== undefined)?.item;
                if (!key.visible || !tracks || tracks.withReset) continue;
                const count = tracks.children.find(c => c.text === "+100"), last = findChild(tracks, "quotaTrack1");
                verify(!!count && !!last);
                verify(count.x >= last.mapToItem(tracks, last.width, 0).x + 2, "Long count needs space beyond the last bare readout");
                verify(count.x + count.width <= key.width - 5);
                checked = true; break;
            }
            verify(checked, "A compact two-track bank remains reachable");
        } finally {
            cfg.showClaude = true; Config.bar.showQuota = cfg.showAntigravity = false;
            Config.bar.quotaDisplay = "aggregate"; AgentUsage.providers = [];
        }
    }
    function test_quotaSegments() {
        const first = createTemporaryObject(bar, testCase, {width: 500});
        const key = findChild(first, "quotaKey");
        const icon = key.children.find(c => c.remaining !== undefined);
        const settings = Config.services.agentUsage;
        const codex = {provider:"codex", id:"codex-codex", usedPercent:60};
        const claude = {provider:"claude", id:"claude", usedPercent:22};
        const model = {provider:"codex", id:"codex-fast", name:"Fast", usedPercent:93, windowDurationMins:10080};
        const stamp = Time.date.getTime();
        try {
            Config.bar.showQuota = true;
            AgentUsage.codexUpdatedMs = AgentUsage.claudeUpdatedMs = stamp;
            AgentUsage.providers = [codex, claude, model, Object.assign({}, model, {name:"Hourly", usedPercent:100, windowDurationMins:60})];
            compare(key.Accessible.name, "Usage limits · Codex · Fast weekly: 7% left"); compare(icon.remaining, 7);
            AgentUsage.providers = [codex, claude];
            compare(icon.remaining, 40); verify(!icon.incomplete);
            AgentUsage.codexError = "fixture failure";
            compare(key.Accessible.name, "Usage limits · Claude weekly: 78% left · Codex weekly unavailable"); verify(icon.incomplete);
            AgentUsage.claudeUpdatedMs = stamp - 120000;
            compare(icon.remaining, -1); compare(key.Accessible.name, "Usage limits · Codex weekly, Claude weekly unavailable");
            AgentUsage.codexError = ""; settings.showClaude = false;
            const row = usedPercent => { AgentUsage.providers = [Object.assign({}, codex, {usedPercent})]; };
            const scan = () => {
                wait(40);
                const im = grabImage(first), p = icon.mapToItem(first, 0, 0);
                return Array.from({length:icon.width - icon.gutter}, (_,x) => im.pixel(Math.round(p.x)+icon.gutter+x, Math.round(p.y)+5).toString());
            };
            row(100); const empty = scan(); compare(icon.remaining, 0);
            row(99.999); const low = scan(); compare(low[0], "#fa8072"); compare(low.slice(1), empty.slice(1));
            verify(key.Accessible.name.endsWith("<1% left"));
            row(0); const full = scan(); compare(icon.remaining, 100);
            compare(full.filter(c => Qt.colorEqual(c, Colours.palette.m3primary)).length, full.length - (icon.slots - 1) * icon.gap);
            row(0.001); const almost = scan(); compare(almost.slice(0,-1), full.slice(0,-1)); compare(almost[almost.length-1], empty[empty.length-1]);
            verify(key.Accessible.name.endsWith(">99% left"));
            AgentUsage.providers = [Object.assign({}, codex, {resetsAt:stamp+1000})];
            compare(icon.remaining,40); Time.date = new Date(stamp+1000); compare(icon.remaining,-1);
            row(0); compare(icon.remaining,100);
            Time.date = new Date(stamp+120000); compare(icon.remaining,-1);
            compare(key.Accessible.name, "Usage limits · Codex weekly unavailable");
            compare(AgentUsage.codexRefs,0); compare(AgentUsage.claudeRefs,0);
        } finally {
            Config.bar.showQuota = false; settings.showClaude = true; AgentUsage.codexError = "";
            AgentUsage.providers = []; Time.date = new Date(stamp);
        }
    }
}
