import QtQuick
import Quickshell
import qs.config
import qs.services
import "modules/dashboard"
import "utils/scripts/quotaReadings.js" as Quota

ShellRoot {
    id: test
    readonly property var settings: Config.services.agentUsage
    readonly property var week: ({id:"codex-codex", provider:"codex", name:"Codex", usedPercent:100, resetsAt:1900000000000, plan:"PRIVATE_PLAN"})
    readonly property var modelLimit: ({id:"codex-extra", provider:"codex", name:"Model limit", usedPercent:99.999, resetsAt:null})
    readonly property var claude: ({id:"claude", provider:"claude", name:"Claude", usedPercent:0, resetText:"Resets Fri 9am"})
    property bool captured: false
    Window {
        id: host
        visible: true
        width: 500; height: 480
        Loader {
            id: loader
            sourceComponent: CodingUsage { active: false; availableWidth: 380; availableHeight: 460 }
        }
    }

    function check(condition, message) {
        if (!condition) throw Error(message);
    }
    readonly property var details: loader.item ? find(loader.item, i => i.groups !== undefined) : null
    function labels(item = details) {
        if (!item.visible) return [];
        return (typeof item.text === "string" && item.text ? [item.text] : []).concat(...item.children.map(c => labels(c)));
    }
    function shows(wanted, absent = []) {
        const actual = labels();
        check(wanted.every(s => actual.includes(s)) && absent.every(s => !actual.includes(s)), JSON.stringify(actual));
        check(!actual.some(s => s.startsWith("Lowest ") || s === "10% low"), "unexpected featured reading: " + JSON.stringify(actual));
        check(!actual.some(s => s.includes("PRIVATE")), "raw diagnostic or plan disclosed");
    }
    function rowNames(item = details) {
        if (!item.visible) return [];
        const own = item.Accessible.role === Accessible.StaticText && !item.Accessible.ignored && item.Accessible.name ? [item.Accessible.name] : [];
        return own.concat(...item.children.map(c => rowNames(c)));
    }
    function rows(expected) {
        const names = rowNames();
        check(names.length === expected.length && expected.every((s, i) => names[i] === s || names[i].startsWith(s + ", ")),
              "unexpected Usage rows: " + JSON.stringify(names));
    }
    function refs(count) { check(AgentUsage.refs === count, "expected " + count + " views; got " + AgentUsage.refs); }
    function find(item, predicate) {
        if (predicate(item)) return item;
        for (const child of item.children) {
            const found = find(child, predicate);
            if (found) return found;
        }
        return null;
    }
    function geometry(item) {
        if (!item.visible) return;
        if (typeof item.text === "string" && item.text && typeof item.contentWidth === "number") {
            const p = item.mapToItem(loader.item, 0, 0);
            check(p.x >= 0 && p.x + item.width <= loader.item.width + 1 && item.contentWidth <= item.width + 1,
                  "horizontal overflow: " + item.text);
        }
        for (const child of item.children) geometry(child);
    }
    property var steps: [
        () => { refs(0); check(Colours.themeName === "SunGraphite", "fixture theme"); loader.item.active = true; AgentUsage.codexLoading = true; },
        () => { refs(1); shows(["Codex", "Weekly", "Loading…"], ["Claude"]); console.log("CHECK: initial loading; Claude off");
                settings.showClaude = true; AgentUsage.claudeError = "PRIVATE_ERROR"; },
        () => { shows(["Claude", "Weekly", "Unavailable", "Loading…"]); AgentUsage.claudeError = ""; AgentUsage.codexLoading = false;
                settings.showAdditionalCodexLimits = true; AgentUsage.providers = [week, modelLimit, claude]; },
        () => { shows(["Codex", "Claude", "Weekly", "Codex · Model limit", "0% left", "100% left", "<1% left", claude.resetText], ["Loading…", "Unavailable"]);
                check(labels().filter(s => s.startsWith("Resets ")).length === 2, "invented reset"); geometry(loader.item);
                rows(["Codex, Weekly, 0% left", "Codex · Model limit, Window not reported, <1% left", "Claude, Weekly, 100% left"]);
                check(labels(loader.item).includes("Plan · Codex: PRIVATE_PLAN"), "missing HUD plan information");
                check(find(loader.item, i => i.Accessible.name.startsWith("Claude, Weekly, 100% left, Resets Fri 9am, As of ")), "missing accessible reading");
                check(find(loader.item, i => i.Accessible.name.includes(new Date(week.resetsAt).toLocaleString(Qt.locale(), Locale.ShortFormat))), "missing exact reset");
                console.log("CHECK: weekly and named limits; true zero, full and fractional remaining; both reset formats");
                const path = Quickshell.env("QUOTA_TEST_CAPTURE");
                if (path) loader.item.grabToImage(img => { test.captured = img.saveToFile(path); }); else test.captured = true; },
        () => { check(captured, "capture incomplete");
                Config.bar.layout = "top";
                for (const name of ["IrisInk", "LichenSlate"]) {
                    check(Colours.knownThemes.includes(name), "unregistered " + name);
                    Colours.themeOverride = name;
                    check(Colours.graphite && !Colours.light, "wrong finish: " + name);
                    check(Qt.colorEqual(Colours.interactionInk, Colours.palette.m3primary), "non-Jade interaction changed: " + name);
                    check(Qt.colorEqual(details.lowText, Colours.palette.warning) && !Qt.colorEqual(details.lowText, Colours.palette.m3error), "quota advisory must differ from failure: " + name);
                    shows(["0% left", "<1% left", "100% left"], ["0.001% left"]);
                }
                Colours.themeOverride = "OsakaJade";
                check(Qt.colorEqual(details.lowText, "#FF8B48"), "Jade low quota must use copper");
                check(Qt.colorEqual(Colours.interactionInk, "#D5BB84") && Qt.colorEqual(Colours.palette.m3primary, "#8AB994"), "Jade brass controls and fern readouts");
                check(Qt.colorEqual(Colours.palette.m3secondary, "#A2AF87") && Qt.colorEqual(Colours.palette.m3secondaryContainer, "#384630"), "Jade lichen trim and track");
                check(Qt.colorEqual(Colours.palette.info, "#ACD4CF") && Qt.colorEqual(Colours.palette.success, "#63B07A"), "diagnostics are independent of secondary UI ink");
                check(Qt.colorEqual(Colours.palette.warning, "#E5C736") && Qt.colorEqual(Colours.palette.m3error, "#DB9F9C"), "Jade system warning or failure changed");
                Colours.themeOverride = "";
                check(Qt.colorEqual(Colours.interactionInk, Colours.palette.m3primary), "Graphite interaction changed on return");
                check(Qt.colorEqual(details.lowText, Colours.sunGraphite.m3error), "Graphite warning changed on return");
                shows(["0% left", "<1% left"], ["Low · 0% left"]);
                AgentUsage.codexError = "PRIVATE_FAILURE"; AgentUsage.codexLoading = true; },
        () => { shows(["Stale", "Last: 0% left", "100% left"], ["0% left", "<1% left"]);
                rows(["Codex, Weekly, Stale, Last: 0% left", "Codex · Model limit, Window not reported, Stale, Last: <1% left",
                      "Claude, Weekly, 100% left, Resets Fri 9am"]);
                check(rowNames()[0].endsWith(", Refreshing…") && !rowNames()[0].includes("Resets"), "stale week advertised a reset or lost retry status");
                check(labels(loader.item).includes("Codex: PRIVATE_FAILURE"), "missing HUD diagnostic");
                console.log("CHECK: failed cached read stays stale on retry; Claude independent");
                AgentUsage.codexLoading = false; AgentUsage.codexError = ""; AgentUsage.providers = [modelLimit, claude]; },
        () => { shows(["Codex", "Weekly", "Unavailable", "Codex · Model limit", "<1% left"], ["Stale"]); settings.showAdditionalCodexLimits = false;
                AgentUsage.providers = [claude]; settings.showCodex = false; },
        () => { shows(["Claude", "Weekly", "100% left"], ["Codex · Model limit", "Codex"]); rows(["Claude, Weekly, 100% left"]); refs(1); settings.showClaude = false; },
        () => { refs(0); shows(["No providers enabled"], ["Claude", "Codex"]); settings.showCodex = true;
                AgentUsage.codexFiveHourQuotas = [Object.assign({}, week, {usedPercent:1}), Object.assign({}, modelLimit, {usedPercent:2})]; },
        () => { shows(["5-hour", "99% left", "Weekly", "Unavailable"], ["98% left"]);
                rows(["Codex, 5-hour, 99% left", "Codex, Weekly, Unavailable"]); settings.showAdditionalCodexLimits = true; },
        () => { shows(["Codex · Model limit", "98% left"]); AgentUsage.codexFiveHourQuotas = [];
                settings.showAntigravity = true;
                AgentUsage.providers = [{provider:"antigravity", group:"Report group", name:"Antigravity · Report group · 5h", window:"5h", usedPercent:null},
                    {provider:"antigravity", group:"Report group", name:"Antigravity · Report group · model", window:"model", usedPercent:38}]; },
        () => { shows(["Antigravity · Report group", "model", "62% left"], ["5-hour"]);
                const bucket = (window, left) => ({provider:"antigravity", group:"Gemini Models", name:"Antigravity · Gemini Models · " + window, window, usedPercent:100-left});
                AgentUsage.providers = [bucket("weekly", 3.60282994806767), bucket("5h", 94.2963659763362)]; },
        () => { shows(["Antigravity · Gemini Models", "Weekly", "4% left", "5-hour", "94% left"]); geometry(loader.item);
                rows(["Codex, Weekly, Unavailable", "Antigravity · Gemini Models, 5-hour, 94% left", "Antigravity · Gemini Models, Weekly, 4% left"]);
                const arabic = Qt.locale("ar_EG");
                check(Quota.percentLeft(6, arabic) === "٩٤" + arabic.percent, "locale digits and percent sign");
                check(Quota.percentLeft(Number.EPSILON) === ">99%", "tiny usage incorrectly printed as full");
                const meter = find(details, i => i.visible && i.remaining > 3.60 && i.remaining < 3.61);
                check(meter, "raw weekly meter rounded");
                loader.item.availableWidth = 550; Colours.themeOverride = "OsakaJade"; },
        () => { shows(["4% left", "94% left"]); geometry(loader.item);
                rows(["Codex, Weekly, Unavailable", "Antigravity · Gemini Models, 5-hour, 94% left", "Antigravity · Gemini Models, Weekly, 4% left"]);
                // A new lower week must update in place, not displace another provider's row.
                AgentUsage.providers = [week, ...AgentUsage.providers]; AgentUsage.codexUpdatedMs = Date.now(); },
        () => { rows(["Codex, Weekly, 0% left", "Antigravity · Gemini Models, 5-hour, 94% left", "Antigravity · Gemini Models, Weekly, 4% left"]);
                loader.item.availableWidth = 380; },
        () => { shows(["4% left", "94% left"], ["10% low"]); geometry(loader.item);
                console.log("CHECK: one ordinary row per limit, in scope and period order at both widths");
                Colours.themeOverride = "";
                settings.showAntigravity = false; AgentUsage.providers = []; },
        () => { refs(1); loader.visible = false; },
        () => { refs(0); loader.visible = true; },
        () => { refs(1); host.visible = false; },
        () => { refs(0); host.visible = true; },
        () => { refs(1); loader.item.active = false; },
        () => { refs(0); loader.item.active = true; loader.item.availableWidth = 235; loader.item.availableHeight = 130;
                settings.showAdditionalCodexLimits = true; AgentUsage.providers = [week, Object.assign({}, modelLimit, {name:"A long model-specific limit title"})]; },
        () => { refs(1); check(loader.item.width <= 235 && loader.item.height <= 130, "exceeds available bounds"); geometry(loader.item);
                const scroll = find(loader.item, i => i.contentHeight > i.height && i.flickableDirection === Flickable.VerticalFlick);
                check(scroll, "tall content not scrollable");
                const last = find(scroll, i => i.text === "<1% left");
                const target = last.mapToItem(scroll.contentItem, 0, 0).y;
                scroll.contentY = Math.min(target, scroll.contentHeight - scroll.height);
                check(scroll.contentY > 0, "test did not scroll");
                const y = last.mapToItem(scroll, 0, 0).y;
                check(y >= 0 && y + last.height <= scroll.height + 1, "last balance unreachable");
                console.log("CHECK: compact bounds, scroll to last limit; disable/hide/close release demand"); loader.active = false; },
        () => { refs(0); check(!loader.item, "pane was not unloaded");
                loader.active = true; },
        () => { refs(0); check(loader.item.width > 0 && loader.item.height > 0, "recreated pane has no layout");
                console.log("HUD_USAGE_OK"); Qt.quit(); }
    ]
    Timer {
        property int step: 0
        running: true; repeat: true; interval: 70
        onTriggered: {
            try { test.steps[step++](); }
            catch (error) { console.error("FAIL: step " + step + ": " + error); stop(); Qt.quit(); }
        }
    }
}
