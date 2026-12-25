pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services

ShellRoot {
    id: root

    readonly property var batches: JSON.parse(Quickshell.env("WORKSPACE_BATCHES"))
    readonly property var workspaceIds: JSON.parse(Quickshell.env("WORKSPACE_IDS"))
    property int nextBatch: 0
    property int processedBefore: 0

    // Instantiate the real consumers before sending the first event.
    readonly property int serial: WorkspaceModel.workspaceSerial
    readonly property int details: ActiveWindowModel.detailSerial

    function sendBatch(): void {
        processedBefore = WMStateMachine.processedBatchCount;
        for (const event of batches[nextBatch++])
            Niri.handleNiriEvent(event);
    }

    function report(): void {
        const state = {
            batchSize: WMStateMachine.lastBatchSize,
            lookup: workspaceIds.map(id => WindowStore.getWorkspace(String(id))?.id ?? null),
            slots: workspaceIds.map(id => WindowStore.getWorkspace(String(id))?.slot ?? null),
            focusedSlot: WindowStore.focusedWorkspaceSlot,
            focused: WindowStore.getFocusedWorkspace()?.id ?? null,
            modelFocused: WorkspaceModel.focusedWorkspaceId,
            monitor: WorkspaceModel.focusedMonitorName,
            currentOutput: WorkspaceModel.currentOutputWorkspaces.map(ws => ws.id),
            flags: WorkspaceModel.allWorkspaces.map(ws => [ws.id, ws.is_active, ws.is_focused]).sort((a, b) => a[0] - b[0]),
            activeIndices: ["A", "B", ""].map(output => WorkspaceModel.getActiveIndexForOutput(output)),
            windowOutput: ActiveWindowModel.current.outputName,
            workspaceSerial: serial
        };
        console.log("WORKSPACE_STATE " + JSON.stringify(state));
    }

    Component.onCompleted: sendBatch()

    Timer {
        interval: 50
        running: true
        repeat: true
        onTriggered: {
            if (WMStateMachine.processedBatchCount === root.processedBefore ||
                    !WorkspaceModel.sameSnapshot(WorkspaceModel.current, WorkspaceModel.pending) ||
                    (ActiveWindowModel.pending && ActiveWindowModel.current.outputName !== ActiveWindowModel.pending.outputName))
                return;

            root.report();
            if (root.nextBatch === root.batches.length) {
                stop();
                Qt.quit();
            } else {
                root.sendBatch();
            }
        }
    }
}
