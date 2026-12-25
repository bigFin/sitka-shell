pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.utils

Singleton {
    id: root

    // Scroll direction tracking
    property int lastFocusedColumn: -1
    property string scrollDirection: "none" // "left", "right", "none"

    // Outputs / Monitor management:
    property var outputs: ({})

    // Overview state
    property bool inOverview: false

    // Keyboard layout

    // TODO: Add capslock and numlock in the future

    property var kbLayoutsArray: []
    property bool capsLock: false
    property bool numLock: false
    property string defaultKbLayout: kbLayouts[0] || "?"
    property int kbLayoutIndex: 0
    property string kbLayouts: "?"
    readonly property string kbLayout: (kbLayoutsArray.length > 0 && kbLayoutIndex >= 0 && kbLayoutIndex < kbLayoutsArray.length) ? kbLayoutsArray[kbLayoutIndex].slice(0, 2).toLowerCase() : "?"

    Connections {
        target: ActiveWindowModel

        function onFocusSerialChanged(): void {
            const pos = ActiveWindowModel.window?.layout?.pos_in_scrolling_layout;
            if (!Array.isArray(pos) || typeof pos[0] !== "number" || !Number.isFinite(pos[0])) {
                root.scrollDirection = "none";
                return;
            }
            const currentCol = pos[0];
            if (root.lastFocusedColumn >= 0)
                root.scrollDirection = currentCol > root.lastFocusedColumn ? "right" : currentCol < root.lastFocusedColumn ? "left" : "none";
            root.lastFocusedColumn = currentCol;
        }
    }

    property bool niriAvailable: false
    property bool _shuttingDown: false
    property bool _eventStreamNeedsSync: false
    property var _pendingMoveTimers: []
    property var _workspaceSwitches: []
    Component.onCompleted: checkNiriAvailability()
    Component.onDestruction: {
        _shuttingDown = true;
        eventStreamRestartBackoff.stop();
        eventStreamProcess.running = false;
        initialDataQuery.running = false;
        initialOutputsQuery.running = false;
        initialWindowsQuery.running = false;
        initialFocusedWindowQuery.running = false;
        workspaceSwitchProcess.running = false;
        clearPendingMoveTimers();
    }

    Process {
        id: workspaceSwitchProcess
        onRunningChanged: {
            if (!running && !root._shuttingDown)
                Qt.callLater(root.runNextWorkspaceSwitch);
        }
    }

    Process {
        id: niriCheck
        command: ["which", "niri"]
        onExited: exitCode => {
            if (root._shuttingDown)
                return;
            root.niriAvailable = exitCode === 0;
            if (root.niriAvailable) {
                eventStreamProcess.running = true;
                root.loadInitialWorkspaceData();
            } else {
                eventStreamRestartBackoff.stop();
                eventStreamProcess.running = false;
            }
        }
    }

    function checkNiriAvailability() {
        if (!_shuttingDown && !niriCheck.running)
            niriCheck.running = true;
    }

    function parseInitialJson(raw, label) {
        const trimmed = typeof raw === "string" ? raw.trim() : "";
        if (!trimmed)
            return null;
        try {
            return JSON.parse(trimmed);
        } catch (e) {
            console.warn("NiriService: Failed to parse initial " + label + " data:", e);
            return null;
        }
    }

    Process {
        id: initialDataQuery
        command: ["niri", "msg", "-j", "workspaces"]
        running: false
        stdout: StdioCollector { id: initialDataStdout }
        onExited: (exitCode, exitStatus) => {
            if (root._shuttingDown || !eventStreamProcess.running || exitCode !== 0 || exitStatus !== 0)
                return;
            const workspaces = root.parseInitialJson(initialDataStdout.text, "workspace");
            if (Array.isArray(workspaces))
                WMStateMachine.enqueue(WMStateMachine.evtWorkspacesChanged, { workspaces: workspaces });
        }
    }

    Process {
        id: initialOutputsQuery
        command: ["niri", "msg", "-j", "outputs"]
        running: false
        stdout: StdioCollector { id: initialOutputsStdout }
        onExited: (exitCode, exitStatus) => {
            if (root._shuttingDown || !eventStreamProcess.running || exitCode !== 0 || exitStatus !== 0)
                return;
            const outputsData = root.parseInitialJson(initialOutputsStdout.text, "outputs");
            if (outputsData && typeof outputsData === "object" && !Array.isArray(outputsData))
                root.handleOutputsChanged(outputsData);
        }
    }

    Process {
        id: initialWindowsQuery
        command: ["niri", "msg", "-j", "windows"]
        running: false
        stdout: StdioCollector { id: initialWindowsStdout }
        onExited: (exitCode, exitStatus) => {
            if (root._shuttingDown || !eventStreamProcess.running || exitCode !== 0 || exitStatus !== 0)
                return;
            const windowsData = root.parseInitialJson(initialWindowsStdout.text, "windows");
            const payload = Array.isArray(windowsData) ? { windows: windowsData } : windowsData;
            if (payload && Array.isArray(payload.windows))
                WMStateMachine.enqueue(WMStateMachine.evtWindowsChanged, payload);
        }
    }

    Process {
        id: initialFocusedWindowQuery
        command: ["niri", "msg", "-j", "focused-window"]
        running: false
        stdout: StdioCollector { id: initialFocusedStdout }
        onExited: (exitCode, exitStatus) => {
            if (root._shuttingDown || !eventStreamProcess.running || exitCode !== 0 || exitStatus !== 0)
                return;
            const focusedData = root.parseInitialJson(initialFocusedStdout.text, "focused window");
            const id = focusedData && typeof focusedData === "object" ? focusedData.id : null;
            WMStateMachine.enqueue(WMStateMachine.evtWindowFocused, { id: id !== undefined ? id : null });
        }
    }

    function loadInitialWorkspaceData() {
        if (_shuttingDown || !niriAvailable)
            return;
        if (!initialDataQuery.running)
            initialDataQuery.running = true;
        if (!initialWindowsQuery.running)
            initialWindowsQuery.running = true;
        if (!initialFocusedWindowQuery.running)
            initialFocusedWindowQuery.running = true;
        if (!initialOutputsQuery.running)
            initialOutputsQuery.running = true;
    }

    function resetTransientStreamState() {
        initialOutputsQuery.running = false;
        inOverview = false;
        outputs = ({});
        lastFocusedColumn = -1;
        scrollDirection = "none";
    }

    function scheduleEventStreamRestart(reason) {
        if (_shuttingDown || !niriAvailable || eventStreamRestartBackoff.running)
            return;
        resetTransientStreamState();
        _eventStreamNeedsSync = true;
        eventStreamRestartAttempts = Math.min(eventStreamRestartAttempts + 1, 10);
        const delay = Math.min(1000 * Math.pow(2, eventStreamRestartAttempts - 1), 30000);
        eventStreamRestartBackoff.interval = delay;
        console.warn("NiriService: Event stream disconnected (" + reason + ") - restarting in", delay, "ms (attempt", eventStreamRestartAttempts + ")");
        eventStreamRestartBackoff.start();
    }

    property int eventStreamRestartAttempts: 0
    Timer {
        id: eventStreamRestartBackoff
        interval: 1000
        repeat: false
        onTriggered: {
            if (!root._shuttingDown && root.niriAvailable && !eventStreamProcess.running)
                eventStreamProcess.running = true;
        }
    }

    Process {
        id: eventStreamProcess
        command: ["niri", "msg", "-j", "event-stream"]
        running: false
        onRunningChanged: {
            if (running && root._eventStreamNeedsSync) {
                root._eventStreamNeedsSync = false;
                root.loadInitialWorkspaceData();
            } else if (!running) {
                // Quickshell skips onExited when the executable fails to start.
                root.scheduleEventStreamRestart("stopped");
            }
        }
        stdout: SplitParser {
            onRead: data => root.handleEventStreamLine(data)
        }
        onExited: exitCode => root.scheduleEventStreamRestart("exit " + exitCode)
    }

    function handleEventStreamLine(data) {
        const trimmed = typeof data === "string" ? data.trim() : "";
        if (!trimmed)
            return false;
        try {
            const event = JSON.parse(trimmed);
            if (!event || typeof event !== "object" || Array.isArray(event))
                return false;
            root.eventStreamRestartAttempts = 0;
            root.handleNiriEvent(event);
            return true;
        } catch (e) {
            console.warn("NiriService: Failed to parse event:", trimmed, e);
            return false;
        }
    }

    function handleNiriEvent(event) {
        if (!event || typeof event !== "object" || Array.isArray(event))
            return;
        if (event.WorkspacesChanged) {
            WMStateMachine.enqueue(WMStateMachine.evtWorkspacesChanged, event.WorkspacesChanged);
        } else if (event.WorkspaceActivated) {
            WMStateMachine.enqueue(WMStateMachine.evtWorkspaceActivated, event.WorkspaceActivated);
        } else if (event.WindowLayoutsChanged) {
            WMStateMachine.enqueue(WMStateMachine.evtLayoutChanged, event.WindowLayoutsChanged);
        } else if (event.WindowsChanged) {
            WMStateMachine.enqueue(WMStateMachine.evtWindowsChanged, event.WindowsChanged);
        } else if (event.WindowClosed) {
            WMStateMachine.enqueue(WMStateMachine.evtWindowClosed, event.WindowClosed);
        } else if (event.WindowFocusChanged) {
            WMStateMachine.enqueue(WMStateMachine.evtWindowFocused, event.WindowFocusChanged);
        } else if (event.WindowOpenedOrChanged) {
            WMStateMachine.enqueue(WMStateMachine.evtWindowOpened, event.WindowOpenedOrChanged);
        } else if (event.OverviewOpenedOrClosed) {
            handleOverviewChanged(event.OverviewOpenedOrClosed);
        } else if (event.KeyboardLayoutsChanged) {
            handleKeyboardLayoutsChanged(event.KeyboardLayoutsChanged);
        }
    }

    function handleKeyboardLayoutsChanged(data) {
        const names = data?.keyboard_layouts?.names;
        if (Array.isArray(names) && names.length > 0) {
            kbLayoutsArray = names;
            kbLayouts = names.join(",");
            const idx = data.keyboard_layouts.current_idx;
            kbLayoutIndex = (typeof idx === "number" && idx >= 0 && idx < names.length) ? idx : 0;
        } else {
            kbLayoutsArray = [];
            kbLayouts = "?";
            kbLayoutIndex = 0;
        }
    }

    function handleOutputsChanged(data) {
        outputs = (data && typeof data === "object" && !Array.isArray(data)) ? data : ({});
    }

    function handleOverviewChanged(data) {
        inOverview = Boolean(data && data.is_open);
    }

    function cleanWindowTitle(windowTitle) {
        if (windowTitle) {
            return windowTitle.replace(/^[^\x20-\x7E]+/, "");
        }
        return windowTitle;
    }

    function runAction(...args) {
        if (!niriAvailable)
            return false;
        Quickshell.execDetached(["niri", "msg", "action", ...args]);
        return true;
    }

    // Public API functions
    function getActiveWorkspaceName() { return WorkspaceModel.focusedWorkspace?.name || ""; }
    function getWorkspaceNameByIndex(idx) { return WorkspaceModel.getWorkspaceNameByIndex(idx); }
    function getWorkspaceNameById(id) { return WorkspaceModel.getWorkspaceNameById(id); }
    function getActiveWorkspaceWindows() { return WindowCollectionModel.getWindowsByWorkspaceId(WorkspaceModel.focusedWorkspaceId); }
    function getWindowsByWorkspaceId(wsid) { return WindowCollectionModel.getWindowsByWorkspaceId(wsid); }
    function getWindowsByWorkspaceIndex(index) { return WindowCollectionModel.getWindowsByWorkspaceIndex(index); }

    function workspaceCliName(workspace) {
        // Niri parses integer-looking names as indices too. In that case use
        // the actual index, not the number in the name.
        return workspace?.name && !/^[+-]?\d+$/.test(workspace.name) ? workspace.name : "";
    }
    function workspaceCliIndex(workspace) { return Number.isInteger(workspace?.idx) && workspace.idx > 0 ? String(workspace.idx) : ""; }

    function switchToWorkspace(workspace) {
        const name = workspaceCliName(workspace);
        const idx = workspaceCliIndex(workspace);
        const output = workspace?.output;
        if (!niriAvailable || _shuttingDown || (!name && !(output && idx)))
            return false;
        // Re-focusing an active workspace by index can toggle back to the previous one.
        _workspaceSwitches.push(workspace.is_active && output ? ["niri", "msg", "action", "focus-monitor", "--", output]
            : name ? ["niri", "msg", "action", "focus-workspace", "--", name]
            : ["sh", "-c", 'niri msg action focus-monitor -- "$1" && exec niri msg action focus-workspace -- "$2"', "sitka-workspace", output, idx]);
        runNextWorkspaceSwitch();
        return true;
    }

    function runNextWorkspaceSwitch() {
        // Serialize clicks so a second click cannot focus a different output
        // between the first click's focus-monitor and focus-workspace actions.
        if (_shuttingDown || workspaceSwitchProcess.running || !_workspaceSwitches.length)
            return;
        workspaceSwitchProcess.command = _workspaceSwitches.shift();
        workspaceSwitchProcess.running = true;
    }

    function switchToWorkspaceUpDown(string) {
        return (typeof string === "string" && string.trim()) ? runAction(`focus-workspace-${string.trim()}`) : false;
    }

    function toggleWindowFloating(windowId) {
        const targetId = windowId || ActiveWindowModel.idString;
        return targetId ? runAction("toggle-window-floating", "--id", targetId.toString()) : false;
    }

    function focusWindow(windowID) {
        if (!niriAvailable || windowID === undefined || windowID === null || windowID === "")
            return false;
        if (Number(windowID) === Number(ActiveWindowModel.idString) && Config.bar.workspaces.doubleClickToCenter)
            return centerWindow();
        return runAction("focus-window", "--id", windowID.toString());
    }

    function closeFocusedWindow() { return runAction("close-window"); }

    function closeWindow(windowId) {
        const targetId = windowId || ActiveWindowModel.idString;
        return targetId ? runAction("close-window", "--id", targetId.toString()) : false;
    }

    function toggleWindowOpacity() { return runAction("toggle-window-rule-opacity"); }
    function expandColumnToAvailable() { return runAction("expand-column-to-available-width"); }
    function centerWindow() { return runAction("center-window"); }
    function screenshotWindow() { return runAction("screenshot-window"); }
    function keyboardShortcutsInhibitWindow() { return runAction("toggle-keyboard-shortcuts-inhibit"); }
    function toggleWindowedFullscreen() { return runAction("toggle-windowed-fullscreen"); }
    function toggleFullscreen() { return runAction("fullscreen-window"); }
    function toggleMaximize() { return runAction("maximize-column"); }
    function toggleOverview() { return runAction("toggle-overview"); }

    function dispatch(cmd) {
        // Fallback/Placeholder for generic dispatch commands
        // This handles commands like 'pin address:...' which might come from shared code
        console.warn("NiriService: dispatch called with command:", cmd);
        
        // Example: Try to map 'pin address:...' to niri? 
        // For now, just logging to prevent crash.
        return false;
    }

    function doScreenTransition(delayMs = 500) {
        if (!niriAvailable)
            return false;
        const safeDelay = Number.isFinite(Number(delayMs)) ? Math.max(0, Math.round(Number(delayMs))) : 500;
        Quickshell.execDetached(["niri", "msg", "action", "do-screen-transition", "-d", safeDelay.toString()]);
        return true;
    }

    function clearPendingMoveTimers() {
        const timers = _pendingMoveTimers;
        _pendingMoveTimers = [];
        for (let i = 0; i < timers.length; i++) {
            const t = timers[i];
            if (t) {
                t.stop();
                t.destroy();
            }
        }
    }

    function scheduleMoveTimer(delayMs, callback) {
        if (_shuttingDown)
            return;
        const safeDelay = Number.isFinite(Number(delayMs)) ? Math.max(0, Math.round(Number(delayMs))) : 25;
        const timer = Qt.createQmlObject('import QtQuick; Timer { interval: ' + safeDelay + '; repeat: false }', root);
        _pendingMoveTimers.push(timer);
        timer.triggered.connect(function () {
            const idx = root._pendingMoveTimers.indexOf(timer);
            if (idx >= 0)
                root._pendingMoveTimers.splice(idx, 1);
            timer.stop();
            timer.destroy();
            if (!root._shuttingDown)
                callback();
        });
        timer.start();
    }

    function moveGroupColumnsSequential(curWindowId, windowIds, targetIndex, delayMs) {
        if (!niriAvailable || !Array.isArray(windowIds) || targetIndex === undefined || targetIndex === null)
            return false;
        const stepDelay = Number.isFinite(Number(delayMs)) && Number(delayMs) > 0 ? Number(delayMs) : 100;
        let i = 0;
        function moveNext() {
            if (i >= windowIds.length) {
                if (curWindowId !== undefined && curWindowId !== null && curWindowId !== "") {
                    scheduleMoveTimer(stepDelay * (i + 1), function () {
                        root.focusWindow(Number(curWindowId));
                    });
                }
                return;
            }
            const windowId = windowIds[i];
            scheduleMoveTimer(stepDelay * (i + 1), function () {
                root.moveColumnToIndexAfterFocus(windowId, targetIndex);
                i++;
                moveNext();
            });
        }
        moveNext();
        return true;
    }

    function moveColumnToIndexAfterFocus(windowId, index, delayMs = 2) {
        if (!niriAvailable || windowId === undefined || windowId === null || index === undefined || index === null)
            return false;
        if (Number(windowId) === Number(ActiveWindowModel.idString)) {
            Quickshell.execDetached(["niri", "msg", "action", "move-column-to-index", index.toString()]);
            return true;
        }
        if (!focusWindow(windowId))
            return false;
        const delay = Number.isFinite(Number(delayMs)) ? Math.max(0, Number(delayMs)) : 25;
        scheduleMoveTimer(delay, function () {
            Quickshell.execDetached(["niri", "msg", "action", "move-column-to-index", index.toString()]);
        });
        return true;
    }

    function moveColumnToIndex(windowId, index) {
        if (!niriAvailable || index === undefined || index === null)
            return false;
        if (focusWindow(windowId)) {
            Quickshell.execDetached(["niri", "msg", "action", "move-column-to-index", index.toString()]);
            return true;
        }
        return false;
    }

    function moveWindowToWorkspace(workspace) {
        // The older dashboard passes an ID. Resolve it in the model rather
        // than forwarding it as a position to Niri.
        if (workspace != null && typeof workspace !== "object")
            workspace = WorkspaceModel.currentOutputWorkspaces.find(w => String(w.id) === String(workspace));
        const name = workspaceCliName(workspace);
        const reference = name || workspaceCliIndex(workspace);
        const window = ActiveWindowModel.window;
        const source = WorkspaceModel.allWorkspaces.find(w => String(w.id) === String(window?.workspace_id));
        // The move menu only targets the focused window's output. Focusing
        // another output here would change which window gets moved.
        if (!reference || !window?.id || (!name && (!source?.output || workspace.output !== source.output)))
            return false;
        return runAction("move-window-to-workspace", "--window-id", String(window.id), "--", reference);
    }

    function switchToWorkspaceByIndex(index) {
        return switchToWorkspace(WorkspaceModel.getWorkspaceByIndex(index));
    }

    function switchToWorkspaceByNumber(number, output) {
        const targetOutput = output || WorkspaceModel.focusedMonitorName;
        const workspace = targetOutput && WorkspaceModel.getWorkspacesForOutput(targetOutput).find(w => w.idx === Number(number));
        if (!targetOutput)
            console.warn("NiriService: No output specified for workspace switching");
        else if (!workspace)
            console.warn("NiriService: No workspace", number, "found on output", targetOutput);
        return switchToWorkspace(workspace);
    }

    function getWorkspaceByIndex(index) { return WorkspaceModel.getWorkspaceByIndex(index); }
    function getWorkspaceCount() { return WorkspaceModel.workspaceCount; }

    function getOccupiedWorkspaceCount() {
        let count = 0;
        const occupied = WorkspaceModel.workspaceHasWindows || {};
        for (const key in occupied) {
            if (occupied[key])
                count++;
        }
        return count;
    }

    function getCurrentOutputWorkspaceNumbers() { return WorkspaceModel.currentOutputWorkspaces.map(w => w.idx); }
    function getCurrentWorkspaceNumber() { return WorkspaceModel.focusedWorkspace?.idx ?? 0; }

    function getWindowsInScreen(screenX, screenY, screenWidth, screenHeight, windowBorder, padding, outputName) {
        // Older callers supply the screen origin rather than its connector.
        const output = outputName || Quickshell.screens.find(s => s.x === screenX && s.y === screenY)?.name;
        const workspace = output && WorkspaceModel.getWorkspacesForOutput(output).find(w => w.is_active);
        if (!workspace)
            return [];
        const focusedWindow = String(workspace.id) === WorkspaceModel.focusedWorkspaceId ? ActiveWindowModel.window : null;
        const anchor = String(focusedWindow?.workspace_id) === String(workspace.id) ? focusedWindow.layout : null;
        // The UI collection can suppress position-only changes; snap from the live store.
        void WindowStore.collectionVersion;
        return WindowStore.getWindowsForWorkspace(workspace.id).map(stored => {
            const window = WindowCollectionModel.windowFromStore(stored);
            const layout = window.layout;
            if (!layout?.window_size || layout.window_size[0] <= 0 || layout.window_size[1] <= 0)
                return null;
            let winX, winY;
            if (stored.tilePosX !== -1 || stored.tilePosY !== -1) {
                [winX, winY] = [stored.tilePosX, stored.tilePosY];
            } else if (anchor?.pos_in_scrolling_layout && anchor.window_size && layout.pos_in_scrolling_layout) {
                // Older Niri releases do not report positions in the view.
                // Only approximate from the focused window on its own output.
                const colOffset = layout.pos_in_scrolling_layout[0] - anchor.pos_in_scrolling_layout[0];
                const rowOffset = layout.pos_in_scrolling_layout[1] - anchor.pos_in_scrolling_layout[1];
                const focusedWidth = anchor.window_size[0];
                const focusedScreenX = focusedWidth < screenWidth - windowBorder
                    ? (scrollDirection === "left" ? 5 : screenWidth - focusedWidth) : 0;
                winX = focusedScreenX + colOffset * layout.window_size[0] - windowBorder;
                winY = rowOffset * layout.window_size[1] + windowBorder;
            } else
                return null;
            const winW = layout.window_size[0] - padding * 2;
            const winH = layout.window_size[1] - padding * 2;
            return winX < screenWidth + windowBorder && winY < screenHeight && winX + winW > 0 && winY + winH > 0
                ? { window: window, screenX: winX, screenY: winY, screenW: winW, screenH: winH } : null;
        }).filter(item => item !== null);
    }
}
