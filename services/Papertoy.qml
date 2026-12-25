pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick
import Sitka
import "../config"
import qs.utils

Singleton {
    id: root

    readonly property string mode: {
        const saved = modeFile.text().trim();
        return saved === "on" || saved === "auto" ? saved : "off";
    }
    readonly property bool wallpaperRequested: mode === "on" || (mode === "auto" && power.item?.onAc === true)
    readonly property bool enabled: !GameMode.enabled && !ScreensaverService.rendererPaused
        && (ScreensaverService.saverRequested || wallpaperRequested)
    readonly property bool running: renderer.running
    readonly property string layer: ScreensaverService.saverRequested ? "overlay"
        : ScreensaverService.lockShowing ? "background" : preferredLayer
    property string preferredLayer: "background"
    readonly property string currentShaderPath: shaderFile.text().trim() || Config.services.papertoy.shaderPath
    readonly property var explicitFeedDir: {
        const args = Config.services.papertoy.args;
        const index = args.findIndex(arg => arg === "--feed-dir" || arg.startsWith("--feed-dir="));
        if (index < 0) return null;
        const arg = args[index];
        return arg === "--feed-dir" ? (args[index + 1] || "") : arg.slice("--feed-dir=".length);
    }
    readonly property string runtimeFeedDir: {
        if (explicitFeedDir !== null) return explicitFeedDir;
        const runtimeDir = Quickshell.env("XDG_RUNTIME_DIR");
        return runtimeDir ? `${runtimeDir}/sitka-feed` : "";
    }
    readonly property bool feedRequested: Effects.livingGlassEnabled && runtimeFeedDir.length > 0
    readonly property bool automaticFeedRequested: feedRequested && explicitFeedDir === null
    // 0 = unchecked, 1 = supported, -1 = unsupported (older packaged papertoy binary).
    property int feedSupportState: 0
    readonly property var effectiveArgs: {
        const base = [...Config.services.papertoy.args];
        if (explicitFeedDir !== null && !feedRequested)
            return base.filter((arg, i) => arg !== "--feed-dir" && !arg.startsWith("--feed-dir=")
                && base[i - 1] !== "--feed-dir");
        // As before, only an automatically added feed needs a compatibility probe.
        if (automaticFeedRequested && feedSupportState === 1)
            base.push("--feed-dir", runtimeFeedDir);
        return base;
    }

    // The packaged CLI has no --layer. Logical layer changes must not restart it.
    // Resolve the initial command before starting a wallpaper. Otherwise a
    // successful probe immediately replaces the first renderer and flashes.
    readonly property bool waitingForProbe: automaticFeedRequested && feedSupportState === 0
    readonly property string launchSpec: enabled && currentShaderPath && !waitingForProbe
        ? JSON.stringify(["papertoy", currentShaderPath, ...effectiveArgs]) : ""
    property string appliedSpec: ""
    onLaunchSpecChanged: Qt.callLater(reconcile)
    onAutomaticFeedRequestedChanged: Qt.callLater(probeFeedSupport)
    onEnabledChanged: Qt.callLater(probeFeedSupport)
    Component.onCompleted: {
        Qt.callLater(probeFeedSupport);
        Qt.callLater(reconcile);
    }

    function ensureLoaded(): void {}

    function probeFeedSupport(): void {
        if (!automaticFeedRequested || !enabled || feedSupportState !== 0 || feedProbe.running) return;
        probeTimeout.restart();
        feedProbe.exec(["papertoy", "--help"]);
    }

    function reconcile(): void {
        if (appliedSpec === launchSpec) return;
        appliedSpec = launchSpec;
        if (!launchSpec) {
            // Cancels a queued replacement too, even if the old child is exiting.
            renderer.running = false;
        } else {
            // Process.exec replaces the child only after the old child has exited.
            renderer.exec(JSON.parse(launchSpec));
        }
    }

    function setMode(value: string): bool {
        if (value !== "off" && value !== "on" && value !== "auto") return false;
        if (value !== mode) modeFile.setText(value);
        return true;
    }
    function toggle(): void { setMode(wallpaperRequested ? "off" : "on"); }
    function setShaderPath(path: string): void { shaderFile.setText(path); }
    function setLayer(newLayer: string): void { preferredLayer = newLayer; }

    Loader { id: power; active: root.mode === "auto"; sourceComponent: ExternalPower {} }
    Process { id: renderer }
    Timer {
        id: probeTimeout
        interval: 2000
        onTriggered: {
            root.feedSupportState = -1;
            feedProbe.running = false;
        }
    }
    Process {
        id: feedProbe
        property string output: ""
        stdout: SplitParser { onRead: line => feedProbe.output += line + "\n" }
        stderr: SplitParser { onRead: line => feedProbe.output += line + "\n" }
        onStarted: output = ""
        onExited: code => {
            probeTimeout.stop();
            if (root.feedSupportState !== 0) return;
            root.feedSupportState = (code === 0 && output.includes("--feed-dir")) ? 1 : -1;
        }
    }

    // Keep user choices alongside the existing shader selection, not in shell.json
    // (which may be a read-only Home Manager symlink). Missing state defaults off.
    FileView {
        id: modeFile
        path: `${Paths.state}/papertoy/mode.txt`
        blockLoading: true
        blockWrites: true
        printErrors: false
        onSaveFailed: error => console.warn("Could not save Papertoy mode:", error)
    }
    FileView {
        id: shaderFile
        path: `${Paths.state}/papertoy/shader.txt`
        blockLoading: true
        blockWrites: true
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onSaveFailed: error => console.warn("Could not save Papertoy shader:", error)
    }

    IpcHandler {
        target: "papertoy"
        function getMode(): string { return root.mode; }
        function setMode(mode: string): bool { return root.setMode(mode); }
        function isEnabled(): bool { return root.enabled; }
        function isRunning(): bool { return root.running; }
        function toggle(): void { root.toggle(); }
        function enable(): void { root.setMode("on"); }
        function disable(): void { root.setMode("off"); }
        function getShaderPath(): string { return root.currentShaderPath; }
        function setShaderPath(path: string): void { root.setShaderPath(path); }
        function getLayer(): string { return root.layer; }
        function setLayer(newLayer: string): void { root.setLayer(newLayer); }
    }
}
