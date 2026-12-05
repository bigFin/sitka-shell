pragma Singleton
pragma ComponentBehavior: Bound

/*
 * DrawerStats - debug counters for drawer/popout state churn.
 *
 * UI components write small state transitions here; StateStats reads the
 * counters over IPC so drawer animation churn can be measured without adding
 * visible UI.
 */

import QtQuick
import Quickshell

Singleton {
    id: root

    property bool dashboardVisible: false
    property bool dashboardExpanded: false
    property int dashboardCurrentTab: 0
    property bool dashboardFlashVisible: false
    property int dashboardStateSerial: 0
    property int dashboardFlashRequests: 0
    property int dashboardFlashAccepted: 0
    property int dashboardFlashCoalesced: 0
    property int dashboardFlashSuppressed: 0
    property int dashboardFlashHidden: 0

    property bool popoutHasCurrent: false
    property string popoutCurrentName: ""
    property string popoutDetachedMode: ""
    property string popoutQueuedMode: ""
    property int popoutStateSerial: 0
    property int popoutDetachCount: 0
    property int popoutCloseCount: 0

    // Telemetry only. An idle screen must not clear another screen's state.
    readonly property var dashboards: new Map()

    function recordDashboardState(wrapper: Item, visible: bool, expanded: bool, currentTab: int, flashVisible: bool): void {
        dashboards.set(wrapper, { visible, expanded, currentTab, flashVisible });
        syncDashboards();
    }

    function forgetDashboard(wrapper: Item): void {
        dashboards.delete(wrapper);
        syncDashboards();
    }

    function syncDashboards(): void {
        let visible = false, expanded = false, flashVisible = false, currentTab = dashboardCurrentTab;
        for (const state of dashboards.values()) {
            visible = visible || state.visible;
            expanded = expanded || state.expanded;
            flashVisible = flashVisible || state.flashVisible;
            if (state.visible)
                currentTab = state.currentTab;
        }
        if (dashboardVisible === visible && dashboardExpanded === expanded && dashboardCurrentTab === currentTab && dashboardFlashVisible === flashVisible)
            return;

        dashboardVisible = visible;
        dashboardExpanded = expanded;
        dashboardCurrentTab = currentTab;
        dashboardFlashVisible = flashVisible;
        dashboardStateSerial++;
    }

    function recordDashboardFlashRequest(): void {
        dashboardFlashRequests++;
    }

    function recordDashboardFlashAccepted(): void {
        dashboardFlashAccepted++;
    }

    function recordDashboardFlashCoalesced(): void {
        dashboardFlashCoalesced++;
    }

    function recordDashboardFlashSuppressed(): void {
        dashboardFlashSuppressed++;
    }

    function recordDashboardFlashHidden(): void {
        dashboardFlashHidden++;
    }

    function recordPopoutState(hasCurrent: bool, currentName: string, detachedMode: string, queuedMode: string): void {
        if (popoutHasCurrent === hasCurrent && popoutCurrentName === currentName && popoutDetachedMode === detachedMode && popoutQueuedMode === queuedMode)
            return;

        popoutHasCurrent = hasCurrent;
        popoutCurrentName = currentName;
        popoutDetachedMode = detachedMode;
        popoutQueuedMode = queuedMode;
        popoutStateSerial++;
    }

    function recordPopoutDetach(): void {
        popoutDetachCount++;
    }

    function recordPopoutClose(): void {
        popoutCloseCount++;
    }
}
