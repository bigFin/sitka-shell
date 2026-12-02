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

    // The packaged CLI has no --layer. Logical layer changes must not restart it.
    readonly property string launchSpec: enabled && currentShaderPath
        ? JSON.stringify(["papertoy", currentShaderPath, ...Config.services.papertoy.args]) : ""
    property string appliedSpec: ""
    onLaunchSpecChanged: Qt.callLater(reconcile)
    Component.onCompleted: Qt.callLater(reconcile)

    function ensureLoaded(): void {}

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
