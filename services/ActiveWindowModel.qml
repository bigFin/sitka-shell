pragma Singleton
pragma ComponentBehavior: Bound

/*
 * ActiveWindowModel - derived UI model for focused-window display state.
 *
 * Window manager events update WindowStore. This model commits one stable
 * display snapshot per batch and gives visual components a single focus serial
 * to react to, instead of binding title, class, and id independently.
 */

import QtQuick
import Quickshell
import "."
import "../utils/scripts/shellParse.js" as ShellParse

Singleton {
    id: root

    readonly property int storeVersion: WindowStore.version
    readonly property var hypr: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ? Hypr : null

    property var current: desktopInfo()
    property var previous: desktopInfo()
    property int focusSerial: 0
    property int detailSerial: 0
    // Emitted for a new focus identity or when its workspace's output resolves.
    // Detail-only changes (e.g. a title update) must not extend the HUD dwell.
    signal focusRouted(string outputName)

    readonly property bool hasWindow: current.hasWindow
    readonly property string idString: current.id
    readonly property int numericId: current.numericId
    readonly property string appId: current.appId
    readonly property string className: current.className
    readonly property string title: current.title
    readonly property string rawTitle: current.rawTitle
    readonly property var window: current.window

    property var pending: null

    onStoreVersionChanged: scheduleFromSources()

    Connections {
        target: root.hypr

        function onFocusedWindowChanged(): void {
            root.scheduleFromSources();
        }
    }

    Timer {
        id: commitTimer
        interval: 16
        repeat: false
        onTriggered: root.commitPending()
    }

    Timer {
        id: clearTimer
        interval: 90
        repeat: false
        onTriggered: {
            root.pending = root.desktopInfo();
            commitTimer.restart();
        }
    }

    Component.onCompleted: scheduleFromSources()

    function scheduleFromSources(): void {
        const next = buildCurrentInfo();
        if (next.hasWindow) {
            clearTimer.stop();
            pending = next;
            commitTimer.restart();
            return;
        }

        pending = null;
        clearTimer.restart();
    }

    function commitPending(): void {
        if (!pending)
            return;

        const outputChanged = current.outputName !== pending.outputName;
        if (!outputChanged && sameInfo(current, pending))
            return;

        const focusChanged = !sameFocusIdentity(current, pending);
        if (focusChanged)
            previous = current;
        current = pending;
        if (focusChanged)
            focusSerial++;
        if (focusChanged || outputChanged)
            focusRouted(current.outputName);
        detailSerial++;
    }

    function buildCurrentInfo(): var {
        if (WindowStore.version > 0) {
            const focused = WindowStore.getFocusedWindow();
            if (focused)
                return infoFromStoreWindow(focused);
        }

        return hypr ? infoFromHypr() : desktopInfo();
    }

    function infoFromStoreWindow(win: var): var {
        const cleanApp = cleanWindowText(win.appId || "");
        const cleanTitle = cleanWindowText(win.title || "");
        return {
            hasWindow: true,
            id: normaliseId(win.id),
            numericId: Number(win.id),
            // Numeric arguments to getWorkspace() denote slots, not IPC IDs.
            outputName: WindowStore.getWorkspace(String(win.workspaceId))?.output || "",
            appId: cleanApp,
            className: cleanApp || "Desktop",
            rawTitle: win.title || "",
            title: cleanTitle || "(Unnamed window)",
            detailKey: detailKeyFromStoreWindow(win),
            window: clientFromStoreWindow(win)
        };
    }

    function infoFromHypr(): var {
        const win = hypr.focusedWindow || null;
        const id = normaliseId(win?.address ? `0x${win.address}` : "");
        if (!id)
            return desktopInfo();

        const cleanApp = cleanWindowText(win?.class || "");
        const cleanTitle = cleanWindowText(win?.title || "");
        return {
            hasWindow: true,
            id: id,
            numericId: Number.NaN,
            outputName: win.monitor?.name || hypr.raw.focusedMonitor?.name || "",
            appId: cleanApp,
            className: cleanApp || "Desktop",
            rawTitle: win?.title || "",
            title: cleanTitle || "(Unnamed window)",
            detailKey: detailKeyFromClient(win),
            window: win
        };
    }

    function desktopInfo(): var {
        return {
            hasWindow: false,
            id: "",
            numericId: -1,
            outputName: "",
            appId: "",
            className: "Desktop",
            rawTitle: "",
            title: "Desktop",
            detailKey: "",
            window: null
        };
    }

    function sameInfo(a: var, b: var): bool {
        return ShellParse.sameWindowInfo(a, b);
    }

    function sameFocusIdentity(a: var, b: var): bool {
        return ShellParse.sameFocusIdentity(a, b);
    }

    function clientFromStoreWindow(win: var): var {
        return ShellParse.clientFromStoreWindow(win);
    }

    function detailKeyFromStoreWindow(win: var): string {
        return ShellParse.detailKeyFromStoreWindow(win);
    }

    function detailKeyFromClient(win: var): string {
        return ShellParse.detailKeyFromClient(win);
    }

    function normaliseId(value: var): string {
        if (value === undefined || value === null)
            return "";
        return String(value);
    }

    function cleanWindowText(value: string): string {
        return ShellParse.cleanWindowText(value);
    }
}
