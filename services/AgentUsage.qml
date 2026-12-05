pragma Singleton

import qs.config
import Quickshell
import Quickshell.Io
import QtQuick
import "../utils/scripts/shellParse.js" as ShellParse

Singleton {
    id: root

    readonly property bool available: providers.length > 0
    readonly property bool loading: codexLoading || claudeLoading || antigravityLoading
    readonly property real highestUsedPercent: {
        let highest = 0;
        for (const provider of providers)
            highest = Math.max(highest, provider.usedPercent);
        return highest;
    }

    property var providers: []
    // Additional model limits (or Claude) can be present without the default Codex week.
    readonly property var codexWeeklyQuota: providers.find(quota => quota.id === "codex-codex") ?? null
    property var codexQuotas: []
    property var claudeQuota: null
    // Details-only windows from the same replies. Do not add these to the
    // legacy provider model consumed by weekly dials and inline summaries.
    property var codexFiveHourQuotas: []
    property var claudeFiveHourQuota: null
    property bool codexLoading: false
    property bool claudeLoading: false
    property string codexError: ""
    property string claudeError: ""
    // Timestamp each provider independently: one successful CLI must not renew the other.
    property double codexUpdatedMs: 0
    property double claudeUpdatedMs: 0
    property var antigravityQuotas: []
    property double antigravityUpdatedMs: 0
    property string antigravityError: ""
    readonly property bool antigravityLoading: antigravityWanted && agy.running
    property int antigravityEpoch: 0
    readonly property double lastUpdatedMs: Math.max(codexUpdatedMs, claudeUpdatedMs, antigravityUpdatedMs)
    readonly property int refreshIntervalMs: 60000

    property int nextCodexRequestId: 1
    property int codexRequestTimeoutMs: 120000
    property bool codexInitialized: false
    property bool codexRetiring: false
    property int codexPendingId: 0 // Only one request (handshake or quota read) is outstanding.
    property int activeViewCount: 0
    property int codexViewCount: 0
    property int claudeViewCount: 0
    readonly property bool codexWanted: Config.services.agentUsage.showCodex && (activeViewCount > 0 || codexViewCount > 0)
    readonly property bool claudeWanted: Config.services.agentUsage.showClaude && (activeViewCount > 0 || claudeViewCount > 0)
    readonly property bool antigravityWanted: !!Config.services.agentUsage.showAntigravity && activeViewCount > 0
    readonly property bool pollingActive: codexWanted || claudeWanted || antigravityWanted

    onAntigravityWantedChanged: {
        antigravityEpoch++;
        antigravityQuotas = [];
        antigravityUpdatedMs = 0;
        antigravityError = "";
        rebuildProviders();
        if (antigravityWanted) refreshAntigravity();
    }

    // After idle, do not present an old balance as current during acquisition.
    onCodexWantedChanged: if (codexWanted) {
        codexQuotas = [];
        codexFiveHourQuotas = [];
        rebuildProviders();
        refreshCodex();
    }
    onClaudeWantedChanged: if (claudeWanted) {
        claudeQuota = null;
        claudeFiveHourQuota = null;
        rebuildProviders();
        refreshClaude();
    }

    function refresh(): void {
        if (codexWanted)
            refreshCodex();
        if (claudeWanted)
            refreshClaude();
        if (antigravityWanted)
            refreshAntigravity();
    }

    function addView(): void {
        activeViewCount++;
    }

    // Opening details is an explicit refresh, including after a failed read.
    // Already-leased providers share any in-flight request; new demand starts below.
    function openDetails(): void {
        refresh();
        addView();
    }

    function removeView(): void {
        activeViewCount = Math.max(0, activeViewCount - 1);
    }

    // Each visible instrument leases only its own provider.
    function addCodexView(): void { codexViewCount++; }
    function removeCodexView(): void { codexViewCount = Math.max(0, codexViewCount - 1); }
    function addClaudeView(): void { claudeViewCount++; }
    function removeClaudeView(): void { claudeViewCount = Math.max(0, claudeViewCount - 1); }

    function refreshCodex(): void {
        if (!Config.services.agentUsage.showCodex) {
            codexLoading = false;
            codexError = "";
            rebuildProviders();
            return;
        }
        codexLoading = true;
        // Only a successful read makes a cached value current again.
        // Process queues a start if the expired session has not exited yet.
        if (codexRetiring || !codexProcess.running)
            codexProcess.running = true;
        else
            requestCodex();
    }

    function refreshClaude(): void {
        if (!Config.services.agentUsage.showClaude) {
            claudeLoading = false;
            claudeError = "";
            rebuildProviders();
            return;
        }
        if (claudeProcess.running)
            return;
        claudeLoading = true;
        // A retry is not a successful read. Keep a cached failed value unavailable.
        claudeProcess.running = true;
    }

    function refreshAntigravity(): void {
        if (!antigravityWanted || agy.running) return;
        agy.epoch = antigravityEpoch;
        agy.rows = [];
        // Keep the previous failure until the next successful report.
        agy.running = true;
    }

    function sendCodex(message: var): void {
        codexProcess.write(JSON.stringify(message) + "\n");
    }

    function requestCodex(): void {
        if (!codexWanted) {
            codexLoading = false;
            return;
        }
        if (codexPendingId !== 0)
            return;
        const id = nextCodexRequestId++;
        codexPendingId = id;
        sendCodex(codexInitialized ? { id: id, method: "account/rateLimits/read" } : {
            id: id, method: "initialize", params: { clientInfo: { name: "sitka-shell", version: "1" } }
        });
    }

    function chooseLongestWindow(snapshot: var): var {
        return ShellParse.chooseLongestWindow(snapshot);
    }

    function parseCodexRateLimits(result: var): void {
        const quotas = ShellParse.extractCodexQuotas(result);
        codexQuotas = quotas;
        codexFiveHourQuotas = ShellParse.extractCodexQuotas(result, true);
        codexError = quotas.length || codexFiveHourQuotas.length ? "" : qsTr("No Codex quota reported");
        codexLoading = false;
        if (!codexError)
            codexUpdatedMs = Date.now();
        rebuildProviders();
    }

    function stripTerminalCodes(text: string): string {
        return ShellParse.stripTerminalCodes(text);
    }

    function parseClaudeUsage(text: string): void {
        const parsed = ShellParse.extractClaudeQuota(text);
        const session = ShellParse.extractClaudeQuota(text, true);

        claudeLoading = false;
        if (!parsed && !session) {
            claudeError = qsTr("No Claude quota reported");
            return;
        }

        claudeQuota = parsed;
        claudeFiveHourQuota = session;
        claudeError = "";
        claudeUpdatedMs = Date.now();
        rebuildProviders();
    }

    function rebuildProviders(): void {
        let values = [];
        if (Config.services.agentUsage.showCodex) {
            values = Config.services.agentUsage.showAdditionalCodexLimits
                ? codexQuotas.slice()
                : codexQuotas.filter(quota => quota.id === "codex-codex");
        }
        if (Config.services.agentUsage.showClaude && claudeQuota)
            values.push(claudeQuota);
        if (antigravityWanted)
            values = values.concat(antigravityQuotas);
        providers = values;
    }

    Component.onCompleted: rebuildProviders()

    Connections {
        target: Config.services.agentUsage

        function onShowCodexChanged(): void {
            root.rebuildProviders();
        }

        function onShowAdditionalCodexLimitsChanged(): void {
            root.rebuildProviders();
        }

        function onShowClaudeChanged(): void {
            root.rebuildProviders();
        }
    }

    Timer {
        interval: root.refreshIntervalMs
        running: root.pollingActive
        repeat: true
        onTriggered: root.refresh()
    }

    // A live app-server can stop replying. Retire the request at its deadline,
    // not at the next poll; a late reply must not make the dial current again.
    Timer {
        interval: root.codexRequestTimeoutMs
        running: root.codexPendingId !== 0
        onTriggered: {
            if (!root.codexInitialized) {
                // initialize is once per connection, even if its reply never reached us.
                root.codexRetiring = true;
                codexProcess.signal(9); // SIGKILL our private app-server.
            }
            root.codexPendingId = 0;
            root.codexLoading = false;
            root.codexError = qsTr("Codex request timed out");
        }
    }

    Process {
        id: codexProcess

        // A quota read needs neither writes nor interactive approval. Newer
        // CLIs reject the old "untrusted" policy before opening the RPC pipe.
        command: ["codex", "-s", "read-only", "-a", "never", "app-server"]
        stdinEnabled: true

        onStarted: root.requestCodex()
        // A failed exec has no exited signal; both failure and normal exit clear running.
        onRunningChanged: {
            if (running)
                return;
            root.codexInitialized = false;
            root.codexPendingId = 0;
            if (root.codexRetiring) {
                root.codexRetiring = false;
                return; // Preserve the timeout error and any refresh queued during shutdown.
            }
            root.codexLoading = false;
            root.codexError = qsTr("Codex CLI unavailable");
        }

        stdout: SplitParser {
            onRead: data => {
                let message;
                try {
                    message = JSON.parse(data);
                } catch (error) {
                    return;
                }

                if (root.codexPendingId === 0 || message?.id !== root.codexPendingId)
                    return;
                root.codexPendingId = 0;
                if (message.error) {
                    root.codexLoading = false;
                    root.codexError = message.error.message || (root.codexInitialized ? qsTr("Codex quota request failed") : qsTr("Codex initialization failed"));
                    return;
                }
                if (!root.codexInitialized) {
                    root.codexInitialized = true;
                    root.sendCodex({"method": "initialized"});
                    root.requestCodex();
                } else {
                    root.parseCodexRateLimits(message.result);
                }
            }
        }
    }

    Process {
        id: agy
        property int epoch
        property var rows: []
        command: ["python3", "-I", Quickshell.shellDir + "/scripts/antigravity-quota.py"]
        stdout: SplitParser {
            onRead: line => {
                try { agy.rows = JSON.parse(line); } catch (_) { agy.rows = []; }
            }
        }
        onExited: code => {
            if (!root.antigravityWanted) return;
            if (epoch !== root.antigravityEpoch) { Qt.callLater(root.refreshAntigravity); return; }
            if (code === 0 && Array.isArray(rows) && rows.length) {
                root.antigravityQuotas = rows;
                root.antigravityUpdatedMs = Date.now();
                root.antigravityError = "";
            } else {
                root.antigravityError = code === 2 ? qsTr("CLI not installed at the configured location")
                    : code === 3 ? qsTr("Read-only quota requires agy 1.1.11 or newer") : qsTr("Quota unavailable; check the CLI's signed-in session");
            }
            root.rebuildProviders();
        }
    }

    Process {
        id: claudeProcess

        command: ["timeout", "--signal=TERM", "--kill-after=2s", "10s", "script", "-qfec", "env -u CLAUDE_CODE_OAUTH_TOKEN claude /usage --allowed-tools ''", "/dev/null"]
        workingDirectory: Quickshell.env("HOME")

        onExited: root.claudeLoading = false

        stdout: StdioCollector {
            onStreamFinished: root.parseClaudeUsage(text)
        }
    }
}
