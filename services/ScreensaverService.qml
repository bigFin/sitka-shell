pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import "../config"

Singleton {
    id: root

    // ═══════════════════════════════════════════════════════════════════════
    // STATE MACHINE
    // ═══════════════════════════════════════════════════════════════════════
    //
    // States:
    //   Active          - Normal desktop use
    //   Screensaver     - Screensaver running (papertoy enabled), not locked
    //   Locked          - Lock screen shown, no screensaver overlay
    //   LockedScreensaver - Lock screen with screensaver overlay (burn-in protection)
    //   DpmsOff         - Monitors powered off, papertoy paused
    //
    // Transitions:
    //   Active → Screensaver (idle timeout via swayidle)
    //   Active → Locked (manual lock via Super+Alt+L)
    //   Screensaver → LockedScreensaver (auto-lock delay timer)
    //   Screensaver → Active (activity + no auto-lock)
    //   Screensaver → Locked (activity + auto-lock, shows lock UI)
    //   Locked → LockedScreensaver (screensaver timeout while locked)
    //   LockedScreensaver → Locked (activity, shows lock UI)
    //   Locked → Active (successful unlock)
    //   Any → DpmsOff (dpms timeout)
    //   DpmsOff → (previous state) (activity)
    //
    // ═══════════════════════════════════════════════════════════════════════

    enum State {
        Active,
        Screensaver,
        Locked,
        LockedScreensaver,
        DpmsOff
    }

    // Current state
    property int state: ScreensaverService.State.Active
    
    // State before DPMS off (to restore)
    property int stateBeforeDpms: ScreensaverService.State.Active

    // These are temporary policy inputs, never snapshots of wallpaper intent.
    readonly property int sessionState: state === ScreensaverService.State.DpmsOff ? stateBeforeDpms : state
    readonly property bool saverRequested: sessionState === ScreensaverService.State.Screensaver
        || sessionState === ScreensaverService.State.LockedScreensaver
    readonly property bool lockShowing: sessionState === ScreensaverService.State.Locked
    readonly property bool rendererPaused: (state === ScreensaverService.State.DpmsOff && pausePapertoyOnDpms)
        || (lockShowing && !papertoyAsBackground)

    // Configuration aliases
    readonly property bool autoLockEnabled: Config.screensaver.autoLockEnabled
    readonly property int autoLockDelay: Config.screensaver.autoLockDelay * 1000 // convert to ms
    readonly property int screensaverWhileLockedTimeout: Config.screensaver.screensaverWhileLockedTimeout * 1000
    readonly property bool pausePapertoyOnDpms: Config.screensaver.pausePapertoyOnDpms
    readonly property bool papertoyAsBackground: Config.screensaver.papertoyAsBackground

    // Signals for Lock.qml to listen to
    signal lockRequested()
    signal unlockRequested()
    signal showLockUI()  // When activity detected during locked+screensaver

    // ═══════════════════════════════════════════════════════════════════════
    // PUBLIC API (called via IPC from swayidle)
    // ═══════════════════════════════════════════════════════════════════════

    function enableScreensaver(): void {
        if (state === ScreensaverService.State.Active) {
            state = ScreensaverService.State.Screensaver;
            
            // Start auto-lock timer if enabled
            if (autoLockEnabled && autoLockDelay > 0) {
                autoLockTimer.interval = autoLockDelay;
                autoLockTimer.start();
            } else if (autoLockEnabled && autoLockDelay === 0) {
                // Immediate auto-lock
                transitionToLocked(false);
            }
        } else if (state === ScreensaverService.State.Locked) {
            state = ScreensaverService.State.LockedScreensaver;
        }
    }

    function activityDetected(): void {
        
        switch (state) {
            case ScreensaverService.State.Screensaver:
                autoLockTimer.stop();
                if (autoLockEnabled) {
                    // Activity during screensaver with auto-lock: lock and show UI immediately
                    transitionToLocked(true);
                } else {
                    state = ScreensaverService.State.Active;
                }
                break;
                
            case ScreensaverService.State.LockedScreensaver:
                state = ScreensaverService.State.Locked;
                showLockUI();
                // Start timer to re-enable screensaver if no unlock
                screensaverWhileLockedTimer.restart();
                break;
                
            case ScreensaverService.State.DpmsOff:
                state = stateBeforeDpms;
                // Treat as activity in the restored state
                activityDetected();
                break;
                
            case ScreensaverService.State.Locked:
                // Already showing lock UI, restart screensaver timer
                screensaverWhileLockedTimer.restart();
                break;
        }
    }

    function dpmsOff(): void {
        if (state !== ScreensaverService.State.DpmsOff) {
            stateBeforeDpms = state;
            state = ScreensaverService.State.DpmsOff;
        }
    }

    function dpmsOn(): void {
        activityDetected();  // Treat DPMS on as activity
    }

    // Called by Lock.qml when lock is requested (manual or auto)
    function lock(): void {

        autoLockTimer.stop();

        if (state === ScreensaverService.State.Active) {
            state = ScreensaverService.State.Locked;
            lockRequested();
            // Start timer for screensaver overlay on lock screen
            screensaverWhileLockedTimer.start();
        } else if (state === ScreensaverService.State.Screensaver) {
            transitionToLocked(false);
        } else if (state === ScreensaverService.State.DpmsOff) {
            // Lock requests while monitors are off (before-sleep/manual) must still lock now.
            stateBeforeDpms = ScreensaverService.State.Locked;
            lockRequested();
        }
    }

    // Called by Lock.qml when unlock succeeds
    function unlock(): void {

        autoLockTimer.stop();
        screensaverWhileLockedTimer.stop();
        if (state === ScreensaverService.State.DpmsOff) stateBeforeDpms = ScreensaverService.State.Active;
        else state = ScreensaverService.State.Active;
        unlockRequested();
    }

    // ═══════════════════════════════════════════════════════════════════════
    // INTERNAL HELPERS
    // ═══════════════════════════════════════════════════════════════════════

    function transitionToLocked(showUi: bool): void {
        lockRequested();

        if (showUi) {
            state = ScreensaverService.State.Locked;
            showLockUI();
            screensaverWhileLockedTimer.restart();
        } else {
            // Keep screensaver overlay for burn-in protection until activity.
            state = ScreensaverService.State.LockedScreensaver;
        }
    }

    function stateToString(s: int): string {
        switch (s) {
            case ScreensaverService.State.Active: return "Active";
            case ScreensaverService.State.Screensaver: return "Screensaver";
            case ScreensaverService.State.Locked: return "Locked";
            case ScreensaverService.State.LockedScreensaver: return "LockedScreensaver";
            case ScreensaverService.State.DpmsOff: return "DpmsOff";
            default: return "Unknown";
        }
    }

    // ═══════════════════════════════════════════════════════════════════════
    // TIMERS
    // ═══════════════════════════════════════════════════════════════════════

    // Auto-lock timer: fires after screensaver has been active for autoLockDelay
    Timer {
        id: autoLockTimer
        repeat: false
        onTriggered: {
            if (root.state === ScreensaverService.State.Screensaver) {
                root.transitionToLocked(false);
            }
        }
    }

    // Screensaver-while-locked timer: re-enables screensaver overlay on lock screen
    Timer {
        id: screensaverWhileLockedTimer
        interval: root.screensaverWhileLockedTimeout
        repeat: false
        onTriggered: {
            if (root.state === ScreensaverService.State.Locked) {
                root.state = ScreensaverService.State.LockedScreensaver;
            }
        }
    }

    // ═══════════════════════════════════════════════════════════════════════
    // IPC HANDLER
    // ═══════════════════════════════════════════════════════════════════════

    IpcHandler {
        target: "screensaver"

        function enable(): void {
            root.enableScreensaver();
        }

        function activityDetected(): void {
            root.activityDetected();
        }

        function dpmsOff(): void {
            root.dpmsOff();
        }

        function dpmsOn(): void {
            root.dpmsOn();
        }

        function lock(): void {
            root.lock();
        }

        function getState(): string {
            return root.stateToString(root.state);
        }

        function isScreensaverActive(): bool {
            return root.state === ScreensaverService.State.Screensaver || 
                   root.state === ScreensaverService.State.LockedScreensaver;
        }

        function isLocked(): bool {
            return root.lockShowing || root.sessionState === ScreensaverService.State.LockedScreensaver;
        }
    }

}
