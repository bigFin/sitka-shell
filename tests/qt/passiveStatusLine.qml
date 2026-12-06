import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import "modules/bar"
import "modules/dashboard"

ShellRoot {
    id: fixture
    property int phase: 0
    property bool viewsOpen: true
    readonly property string title: "Antigravity · Gemini weekly"
    Window {
        visible: true; width: 500; height: 460
        Item { height: 32; width: 500
            QuotaKey { id: key; selected: false; live: fixture.viewsOpen && !Config.services.agentUsage.showCodex; expansionRoom: 450; compactWidth: 32; labelFont.pixelSize: 12 }
        }
        CodingUsage { id: usage; y: 36; active: fixture.viewsOpen && !Config.services.agentUsage.showCodex; availableWidth: 460; availableHeight: 420 }
    }
    function row(item) {
        if (item.visible && item.Accessible.role === Accessible.StaticText && item.Accessible.name.startsWith("Antigravity · Gemini, Weekly, ")) return item.Accessible.name;
        for (const child of item.children) { const found = row(child); if (found) return found; }
        return "";
    }
    Process { id: writer; command: [] }
    function publish(value) {
        writer.command = [Quickshell.env("TEST_NODE"), Quickshell.shellDir + "/publish.cjs", value];
        writer.running = true;
    }
    Timer {
        running: true; repeat: true; interval: 25
        onTriggered: {
            if (Config.services.agentUsage.showCodex || AgentUsage.pollingActive || AgentUsage.loading) return;
            const name = key.Accessible.name, report = fixture.row(usage);
            const state = (value) => name.includes(fixture.title + ": " + value) && report.includes(", Weekly, " + value);
            if (Config.services.agentUsage.pollAntigravity) {
                if (state("37% left") && !/fresh|stale|as of/i.test(report)) { console.log("POLL_OK"); Qt.quit(); }
                return;
            }
            if (fixture.phase === 0 && state("Unavailable")) { console.log("PASSIVE missing"); fixture.publish("0.37"); }
            else if (fixture.phase === 1 && state("37% left") && report.includes("Resets ")) { console.log("PASSIVE fresh 37 + reset"); fixture.publish("0"); }
            else if (fixture.phase === 2 && state("0% left")) { console.log("PASSIVE zero"); }
            else if (fixture.phase === 3 && state("Unavailable") && !report.includes("%")) { console.log("PASSIVE expired without write"); Config.bar.quotaDisplay = "aggregate"; }
            else if (fixture.phase === 4 && name.includes("unavailable") && !name.includes("%")) { console.log("PASSIVE aggregate excludes expired"); fixture.publish("1"); }
            else if (fixture.phase === 5 && state("100% left")) { console.log("PASSIVE recovered"); fixture.publish("age"); }
            else if (fixture.phase === 6 && state("61% left")) { console.log("PASSIVE near age limit"); }
            else if (fixture.phase === 7 && name.includes("unavailable") && !name.includes("%") && report.includes("Unavailable")) { console.log("PASSIVE aged out before reset"); fixture.viewsOpen = false; }
            else if (fixture.phase === 8 && AgentUsage.activeViewCount === 0 && !AgentUsage.antigravityQuota) { console.log("PASSIVE last view released"); fixture.publish("0.84"); }
            else if (fixture.phase === 9 && !writer.running && !AgentUsage.antigravityQuota) { fixture.viewsOpen = true; }
            else if (fixture.phase === 10 && state("84% left")) { console.log("PASSIVE reopened from current file"); Config.services.agentUsage.showAntigravityStatusLine = false; }
            else if (fixture.phase === 11 && !name.includes("Antigravity") && !report && !AgentUsage.antigravityQuota) { console.log("PASSIVE_OK"); Qt.quit(); }
            else return;
            fixture.phase++;
        }
    }
    Timer { running: true; interval: 8500; onTriggered: { console.error("PASSIVE_TIMEOUT", fixture.phase, key.Accessible.name, fixture.row(usage)); Qt.quit(); } }
}
