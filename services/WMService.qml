pragma Singleton
import QtQuick
import Quickshell
import "."

Singleton {
    id: root

    property bool isNiri: WMDetector.isNiri

    // --- Properties ---

    // Workspaces
    // Niri has arrays of objects. Hyprland likely has list of objects.
    // We expose what the UI needs.
    // UI uses: focusedWorkspaceIndex, currentOutputWorkspaces (array), getWorkspaceCount()
    
    readonly property int focusedWorkspaceIndex: WorkspaceModel.focusedWorkspaceIndex
    
    readonly property var currentOutputWorkspaces: WorkspaceModel.currentOutputWorkspaces
    
    readonly property bool capsLock: isNiri ? Niri.capsLock : (WMDetector.isHyprland ? Hypr.capsLock : false)
    readonly property bool numLock: isNiri ? Niri.numLock : (WMDetector.isHyprland ? Hypr.numLock : false)

    // --- UI State (Context Menus) ---
    // Moved/Shared from Niri.qml logic
    property var wsContextExpanded: false
    property var wsContextAnchor: null
    property string wsContextType: "none" // "item", "workspace", "workspaces", "none"
    property Timer wsAnchorClearTimer: Timer {
        interval: 300 // default normal duration
        repeat: false
        onTriggered: {
            if (root.wsContextAnchor === null) {
                root.wsContextType = "none";
            }
        }
    }

    onWsContextAnchorChanged: {
        wsAnchorClearTimer.stop();
        if (wsContextAnchor === null) {
            wsAnchorClearTimer.start();
        }
    }

    // --- Outputs ---
    readonly property var outputs: isNiri ? Niri.outputs : ({}) // TODO: Hyprland outputs
    
    readonly property string focusedWindowId: ActiveWindowModel.idString
    readonly property string focusedMonitorName: WorkspaceModel.focusedMonitorName
    
    readonly property bool hasFocusedWindow: ActiveWindowModel.hasWindow
    readonly property int activeWindowSerial: ActiveWindowModel.focusSerial
    readonly property int activeWindowDetailSerial: ActiveWindowModel.detailSerial
    readonly property var focusedWindowDisplay: ActiveWindowModel.current
    readonly property string focusedWindowClass: ActiveWindowModel.className
    readonly property string focusedWindowTitle: ActiveWindowModel.title
    
    readonly property string kbLayout: isNiri ? Niri.kbLayout : "us" // TODO Hyprland layout
    readonly property string kbLayoutFull: isNiri ? Niri.kbLayouts : "us" // Full layout string
    readonly property string defaultKbLayout: isNiri ? Niri.defaultKbLayout : "us"

    // Additional Niri properties for UI compatibility
    readonly property int workspaceSerial: WorkspaceModel.workspaceSerial
    readonly property var allWorkspaces: WorkspaceModel.allWorkspaces
    readonly property string focusedWorkspaceId: WorkspaceModel.focusedWorkspaceId
    readonly property var workspaceHasWindows: WorkspaceModel.workspaceHasWindows

    // --- Methods ---

    function getActiveWorkspaceWindows() {
        return WindowCollectionModel.getWindowsByWorkspaceId(WorkspaceModel.focusedWorkspaceId)
    }

    function switchToWorkspaceUpDown(direction) {
        if (isNiri) Niri.switchToWorkspaceUpDown(direction)
        else {
             // Hyprland doesn't have direct up/down workspace switch relative to grid usually without plugins
             // Assuming numeric workspace switch for now or generic dispatch
             if (direction === "up") Hypr.dispatch("workspace +1")
             else Hypr.dispatch("workspace -1")
        }
    }

    function focusWindow(windowID) {
        if (isNiri) Niri.focusWindow(windowID)
        else Hypr.dispatch(`focuswindow address:${windowID}`)
    }

    function getWorkspaceCount() {
        return WorkspaceModel.workspaceCount
    }

    function moveWindowToWorkspace(wsId) {
        if (isNiri) Niri.moveWindowToWorkspace(wsId)
        else Hypr.dispatch(`movetoworkspace ${wsId}`)
    }

    function centerWindow() {
        if (isNiri) Niri.centerWindow()
        else Hypr.dispatch("centerwindow")
    }

    function screenshotWindow() {
        if (isNiri) Niri.screenshotWindow()
        // Hyprland doesn't have a direct screenshot window dispatch usually, depends on external tools (grim/slurp)
        // Leaving empty or using exec
    }

    function keyboardShortcutsInhibitWindow() {
        if (isNiri) Niri.keyboardShortcutsInhibitWindow()
        // Hyprland equivalent?
    }

    function toggleWindowFloating(window) {
        if (isNiri) {
             // Niri expects ID
             const id = (window && typeof window === 'object' && window.id !== undefined) ? window.id : window;
             Niri.toggleWindowFloating(id);
        } else {
             Hypr.toggleWindowFloating(window)
        }
    }

    function toggleMaximize() {
        if (isNiri) Niri.toggleMaximize()
        else Hypr.dispatch("fullscreen 1") // Maximize (keep gaps) vs fullscreen 0
    }

    function closeFocusedWindow() {
        if (isNiri) Niri.closeFocusedWindow()
        else Hypr.closeFocusedWindow()
    }

    function closeWindow(window) {
        if (isNiri) {
             const id = (window && typeof window === 'object' && window.id !== undefined) ? window.id : window;
             Niri.closeWindow(id)
        } else {
             // Hyprland close by address
             const addr = (window && typeof window === 'object' && window.address !== undefined) ? window.address : window;
             // If addr is just ID string, assume it works or handle 0x prefix
             Hypr.dispatch(`closewindow address:${addr}`) 
        }
    }
    
    function dispatch(cmd) {
        if (isNiri) Niri.dispatch(cmd)
        else Hypr.dispatch(cmd)
    }

    // Additional methods for UI compatibility
    function getWindowsByWorkspaceId(wsId) {
        return WindowCollectionModel.getWindowsByWorkspaceId(wsId)
    }

    function getWindowsByWorkspaceIndex(index) {
        return WindowCollectionModel.getWindowsByWorkspaceIndex(index)
    }

    function groupWindowsByLayoutAndId(windows) {
        const sorted = sortWindowsByLayout(windows || []);
        const groups = [];
        let currentGroup = null;

        for (let i = 0; i < sorted.length; i++) {
            const win = sorted[i];
            if (!currentGroup || currentGroup.app_id !== win.app_id) {
                currentGroup = {
                    app_id: win.app_id,
                    id: win.id,
                    title: win.title,
                    windows: [win],
                    count: 1,
                    main: win
                };
                groups.push(currentGroup);
            } else {
                currentGroup.windows.push(win);
                currentGroup.count = currentGroup.windows.length;
            }
        }

        return groups;
    }

    function groupWindowsByApp(windows) {
        const groups = {};
        for (let i = 0; i < windows.length; i++) {
            const win = windows[i];
            const appId = win.app_id || win.title || "unknown";
            if (!groups[appId]) {
                groups[appId] = {
                    id: appId,
                    app_id: appId,
                    title: appId,
                    windows: []
                };
            }
            groups[appId].windows.push(win);
        }
        const result = Object.values(groups);
        for (let i = 0; i < result.length; i++) {
            result[i].count = result[i].windows.length;
            result[i].main = result[i].windows[0] || null;
        }
        return result;
    }

    function sortWindowsByLayout(windows) {
        return windows.slice().sort((a, b) => {
            const aPos = Array.isArray(a.layout?.pos_in_scrolling_layout) ? a.layout.pos_in_scrolling_layout : [0, 0];
            const bPos = Array.isArray(b.layout?.pos_in_scrolling_layout) ? b.layout.pos_in_scrolling_layout : [0, 0];
            if (aPos[0] !== bPos[0])
                return aPos[0] - bPos[0];
            return aPos[1] - bPos[1];
        });
    }

    function switchToWorkspace(workspaceId) {
        if (isNiri) return Niri.switchToWorkspace(workspaceId)
        // Hyprland: assume workspaceId is numeric
        Hypr.dispatch(`workspace ${workspaceId}`)
    }

    function switchToWorkspaceByIndex(index) {
        if (isNiri) return Niri.switchToWorkspaceByIndex(index)
        // Hyprland: workspace id is index + 1
        Hypr.dispatch(`workspace ${index + 1}`)
    }

    function moveGroupColumnsSequential(curWindowId, windowIds, targetIndex, delayMs) {
        if (isNiri) return Niri.moveGroupColumnsSequential(curWindowId, windowIds, targetIndex, delayMs)
        // TODO: Hyprland implementation - not supported
    }

    function moveColumnToIndexAfterFocus(windowId, index, delayMs) {
        if (isNiri) return Niri.moveColumnToIndexAfterFocus(windowId, index, delayMs)
        // TODO: Hyprland - not directly supported
    }

    function getWorkspaceNameByIndex(index) {
        return WorkspaceModel.getWorkspaceNameByIndex(index)
    }

    function getWorkspaceNameById(id) {
        return WorkspaceModel.getWorkspaceNameById(id)
    }

    function cleanWindowTitle(title) {
        if (isNiri) return Niri.cleanWindowTitle(title)
        // Basic cleanup
        return title ? title.replace(/^[^\x20-\x7E]+/, "") : title
    }

    function getWindowsInScreen(screenX, screenY, screenWidth, screenHeight, windowBorder, padding) {
        if (isNiri) return Niri.getWindowsInScreen(screenX, screenY, screenWidth, screenHeight, windowBorder, padding)
        // TODO: Hyprland implementation
        return []
    }

    function toggleFullscreen() {
        if (isNiri) return Niri.toggleFullscreen()
        Hypr.dispatch("fullscreen 0") // Toggle fullscreen
    }

    function toggleWindowedFullscreen() {
        if (isNiri) return Niri.toggleWindowedFullscreen()
        // Hyprland doesn't have windowed fullscreen, use regular fullscreen
        Hypr.dispatch("fullscreen 0")
    }

    function expandColumnToAvailable() {
        if (isNiri) return Niri.expandColumnToAvailable()
        // TODO: Hyprland equivalent?
    }

    function toggleWindowOpacity() {
        if (isNiri) return Niri.toggleWindowOpacity()
        // TODO: Hyprland opacity toggle
    }

    // ===== NEW ARCHITECTURE: WindowStore Accessors =====
    // These provide access to the new static buffer architecture
    // UI components can migrate to these incrementally
    
    readonly property int storeVersion: WindowStore.version
    
    // Direct buffer access for high-performance scenarios
    readonly property var windowBuffer: WindowStore.windowBuffer
    readonly property var workspaceBuffer: WindowStore.workspaceBuffer
    
    // Accessor functions that use the new store
    function getWindowFromStore(windowId) {
        return WindowStore.getWindow(windowId);
    }
    
    function getWorkspaceFromStore(workspaceId) {
        return WindowStore.getWorkspace(workspaceId);
    }
    
    function getWindowsFromStoreForWorkspace(workspaceId) {
        return WindowStore.getWindowsForWorkspace(workspaceId);
    }
    
    function getFocusedWindowFromStore() {
        return WindowStore.getFocusedWindow();
    }
    
    function getFocusedWorkspaceFromStore() {
        return WindowStore.getFocusedWorkspace();
    }
    
    // Window grouping from new architecture
    function getGroupsForWorkspace(workspaceId, forceRebuild) {
        return WindowGrouper.getGroupsForWorkspace(workspaceId, forceRebuild || false);
    }
    
    function getWindowsInGroup(groupSlot) {
        return WindowGrouper.getWindowsInGroup(groupSlot);
    }
    
    // Debug helpers
    function dumpStoreState() {
        WindowStore.debugDump();
        WindowGrouper.debugDump();
    }

}
