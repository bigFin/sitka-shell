import QtQuick
import Quickshell
import qs.config
import qs.services

ShellRoot {
    id: root
    property int phase: 0

    Timer {
        running: true; repeat: true; interval: 25
        onTriggered: {
            if (root.phase === 0) {
                if (AgentUsage.pollingActive) return;
                // Honour the Codex service switch even with two wide bars.
                // These non-default values prove the legacy JSON was loaded.
                if (Config.services.agentUsage.showCodex || !Config.services.agentUsage.showClaude) return;
                AgentUsage.addCodexView();
                AgentUsage.addCodexView();
                if (AgentUsage.pollingActive) return;
                Config.services.agentUsage.showCodex = true;
            } else if (root.phase === 1) {
                if (AgentUsage.codexWeeklyQuota?.usedPercent !== 1) return;
                AgentUsage.addView(); // Just Claude is new demand.
                AgentUsage.addClaudeView(); // A second consumer must not start a second CLI.
                AgentUsage.removeCodexView();
                AgentUsage.removeCodexView();
                if (!AgentUsage.pollingActive) return;
            } else if (root.phase === 2) {
                if (AgentUsage.claudeLoading) return;
                AgentUsage.addCodexView();
                AgentUsage.removeView();
                if (!AgentUsage.claudeWanted) { Qt.quit(); return; }
                AgentUsage.removeClaudeView();
                if (!AgentUsage.pollingActive) return;
                AgentUsage.refresh(); // A bar-only poll must not read Claude.
            } else if (root.phase === 3) {
                if (AgentUsage.codexWeeklyQuota?.usedPercent !== 2) return;
                AgentUsage.removeCodexView();
                if (AgentUsage.pollingActive) return;
                AgentUsage.addClaudeView(); // Resume from idle: don't present the cached week.
                if (AgentUsage.codexWanted || AgentUsage.claudeQuota) { Qt.quit(); return; }
            } else if (root.phase === 4) {
                if (AgentUsage.claudeLoading || AgentUsage.claudeQuota?.usedPercent !== 67) return;
                AgentUsage.removeClaudeView();
                if (AgentUsage.pollingActive) return;
                Config.services.agentUsage.showCodex = Config.services.agentUsage.showClaude = false;
                AgentUsage.openDetails();
                AgentUsage.refresh();
            } else if (root.phase === 5) {
                // Legacy opt-in alone cannot acquire anything, even on explicit refresh.
                if (AgentUsage.pollingActive || AgentUsage.loading || AgentUsage.providers.length) { Qt.quit(); return; }
                AgentUsage.removeView();
                console.log("QUOTA_OK"); Qt.quit();
            }
            root.phase++;
        }
    }
    Timer { running: true; interval: 2000; onTriggered: Qt.quit() }
}
