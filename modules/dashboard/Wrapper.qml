pragma ComponentBehavior: Bound

import qs.components
import qs.components.filedialog
import "../../config"
import qs.utils
import qs.services
import Quickshell
import Quickshell.Hyprland
import QtQuick
import Sitka

Item {
    id: root

    property bool expanded: false
    property bool handleActive: false
    property bool pointerOpened: false
    property bool pinned: false
    property bool glassSurface: false
    readonly property int usageTab: 4

    function toggleUsage(): void {
        if (!Config.dashboard.enabled) return;
        if (visibilities.usageSelected && visibilities.keyboardOwner === "dashboard") {
            setPointerOpen(false);
            return;
        }
        // Select before revealing. Unlike the hover grip, details stay open
        // while the pointer travels from the meter to the dashboard.
        hideFlash();
        pointerOpened = false;
        clearPin();
        state.currentTab = usageTab;
        visibilities.setDrawer("dashboard", true, "explicit");
        expanded = true;
        forceActiveFocus();
    }

    function setPointerOpen(open: bool): void {
        hideFlash();
        clearPin();
        pointerOpened = open;
        visibilities.setDrawer("dashboard", open, "explicit");
        expanded = open && visibilities.dashboard;
    }

    function togglePin(): void {
        if (pinned) {
            setPointerOpen(true);
        } else if (visibilities.dashboard) {
            pinned = true;
            pointerOpened = false;
            if (screen.name) Visibilities.dashboardPins.add(screen.name);
            // Keep the content, not an exclusive keyboard grab on this output.
            if (visibilities.keyboardOwner === "dashboard") visibilities.keyboardDrawer = "";
        }
    }

    function clearPin(): void {
        if (!pinned) return;
        pinned = false;
        Visibilities.dashboardPins.delete(screen?.name ?? "");
    }

    function restorePin(): void {
        if (Config.bar.layout !== "top" || !Config.dashboard.enabled || !Visibilities.dashboardPins.has(screen.name)) return;
        visibilities.setDrawer("dashboard", true, "passive");
        if (!visibilities.dashboard) return;
        pinned = true;
        expanded = true;
    }

    HoverHandler { id: panelHover }
    Timer {
        interval: 350
        running: root.pointerOpened && root.visibilities.dashboard && !root.handleActive && !panelHover.hovered
        onTriggered: root.setPointerOpen(false)
    }
    property bool isvisible: false
    readonly property real compactHeight: 45
    // isvisible is the target. Keep the passive paint path through retraction.
    property bool passiveTopFlash: false
    readonly property real flashProgress: Math.min(1, Math.max(0, height / compactHeight))

    focus: visibilities.keyboardOwner === "dashboard"

    property real buttressSize: (visibilities.dashboard || expanded || isvisible) ? Config.appearance.fillet.large : 0
    Behavior on buttressSize {
        Anim {
            duration: Config.appearance.anim.durations.expressiveDefaultSpatial
            easing.bezierCurve: Config.appearance.anim.curves.expressiveDefaultSpatial
        }
    }

    required property PersistentProperties visibilities
    required property ShellScreen screen
    readonly property PersistentProperties state: PersistentProperties {
        property int currentTab
        property date currentDate: new Date()

        readonly property FileDialog facePicker: FileDialog {
            title: qsTr("Select a profile picture")
            filterLabel: qsTr("Image files")
            filters: Images.validImageExtensions
            onAccepted: path => {
                if (CUtils.copyFile(Qt.resolvedUrl(path), Qt.resolvedUrl(`${Paths.home}/.face`)))
                    Quickshell.execDetached(["notify-send", "-a", "sitka-shell", "-u", "low", "-h", `STRING:image-path:${path}`, "Profile picture changed", `Profile picture changed to ${Paths.shortenHome(path)}`]);
                else
                    Quickshell.execDetached(["notify-send", "-a", "sitka-shell", "-u", "critical", "Unable to change profile picture", `Failed to change profile picture to ${Paths.shortenHome(path)}`]);
            }
        }
    }

    Keys.onEscapePressed: {
        root.visibilities.dashboard = false;
        root.expanded = false;
    }

    Keys.onPressed: event => {
        if (root.expanded && root.visibilities.usageSelected && content.item?.scrollUsage(event.key)) {
            event.accepted = true;
            return;
        }
        // Unhandled keys bubble from child controls. Their Enter/Space must not
        // collapse the drawer, and a held key should toggle only once.
        if (!root.activeFocus || !root.visibilities.dashboard || event.isAutoRepeat)
            return;
        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.expanded = !root.expanded;
            event.accepted = true;
        }
    }

    // Timer to control temporary visibility
    Timer {
        id: flashTimer
        interval: 500 // 0.5 second
        running: false
        repeat: false
        onTriggered: root.hideFlash()
    }

    function hideFlash(): void {
        if (!isvisible)
            return;
        flashTimer.stop();
        DrawerStats.recordDashboardFlashHidden();
        isvisible = false;
    }

    Connections {
        target: ActiveWindowModel
        function onFocusRouted(outputName: string): void {
            if (!outputName || root.screen.name !== outputName) {
                root.hideFlash();
                return;
            }
            DrawerStats.recordDashboardFlashRequest();

            if (!Config.dashboard.enabled || root.visibilities.dashboard || root.expanded || !ActiveWindowModel.hasWindow) {
                DrawerStats.recordDashboardFlashSuppressed();
                return;
            }

            if (root.isvisible) {
                DrawerStats.recordDashboardFlashCoalesced();
                // Keep the plate still and give the latest app its full dwell.
                if (root.passiveTopFlash)
                    flashTimer.restart();
                return;
            }

            DrawerStats.recordDashboardFlashAccepted();
            // A passive flash is informational; only explicit opening takes focus.
            root.passiveTopFlash = Config.bar.layout === "top";
            root.isvisible = true;
            flashTimer.restart();
        }
    }

    Component.onCompleted: syncDrawerStats()
    Component.onDestruction: DrawerStats.forgetDashboard(root)
    onIsvisibleChanged: syncDrawerStats()
    onExpandedChanged: syncDrawerStats()

    Connections {
        target: root.visibilities

        function onDashboardChanged(): void {
            if (root.visibilities.dashboard)
                root.passiveTopFlash = false;
            root.syncDrawerStats();
            if (!root.visibilities.dashboard) {
                root.expanded = false;
                root.pointerOpened = false;
                root.clearPin();
            }
        }

        function onKeyboardOwnerChanged(): void {
            if (root.visibilities.keyboardOwner === "dashboard") {
                root.clearPin();
                root.hideFlash();
                root.forceActiveFocus();
            }
        }
    }

    Connections {
        target: root.state

        function onCurrentTabChanged(): void {
            root.syncDrawerStats();
        }
    }

    function syncDrawerStats(): void {
        DrawerStats.recordDashboardState(root, root.visibilities.dashboard, root.expanded, root.state.currentTab, root.isvisible);
    }

    visible: height > 0
    implicitHeight: 0
    implicitWidth: content.implicitWidth

    states: [
        State {
            name: "visible"
            when: Config.dashboard.enabled && (root.isvisible || (root.visibilities.dashboard && !root.expanded))
            PropertyChanges {
                target: root
                implicitHeight: root.compactHeight
            }
        },
        State {
            name: "expanded"
            when: (Config.dashboard.enabled) && root.expanded
            PropertyChanges {
                target: root
                implicitHeight: content.implicitHeight
            }
        }
    ]

    transitions: [
        Transition {
            from: ""
            to: "visible"

            Anim {
                target: root
                property: "implicitHeight"
                duration: root.passiveTopFlash ? Config.appearance.anim.durations.normal : Config.appearance.anim.durations.expressiveDefaultSpatial
                easing.bezierCurve: root.passiveTopFlash ? Config.appearance.anim.curves.expressiveFastSpatial : Config.appearance.anim.curves.expressiveDefaultSpatial
            }
        },
        Transition {
            from: "visible"
            to: ""

            Anim {
                target: root
                property: "implicitHeight"
                easing.bezierCurve: root.passiveTopFlash ? Config.appearance.anim.curves.expressiveFastSpatial : Config.appearance.anim.curves.emphasized
            }
        },
        Transition {
            from: "*"
            to: "*"

            NumberAnimation {
                target: root
                property: "implicitHeight"
                duration: Config.appearance.anim.durations.expressiveDefaultSpatial
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Config.appearance.anim.curves.emphasized
            }
        }
    ]

    HyprlandFocusGrab {
        active: WMDetector.isHyprland && root.visibilities.keyboardOwner === "dashboard" && Config.dashboard.enabled
        windows: [QsWindow.window]
        onCleared: {
            if (root.visibilities.keyboardOwner === "dashboard")
                root.visibilities.dashboard = false;
        }
    }

    Loader {
        id: content

        active: true

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom

        sourceComponent: Content {
            usageTab: root.usageTab
            availableWidth: root.parent.width
            availableHeight: root.parent.height
            visibilities: root.visibilities
            state: root.state
            expanded: root.expanded
            passiveTopFlash: root.passiveTopFlash
            glassSurface: root.glassSurface
            pinned: root.pinned
            onPinRequested: root.togglePin()
            onDismissRequested: root.setPointerOpen(false)
            PullHandle {
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.rightMargin: parent.windowActionsInset
                height: root.compactHeight
                threshold: Config.dashboard.dragThreshold
                // Keep the pointer in the input region until the grab ends.
                deferUpwardPull: root.expanded && Config.bar.layout === "top"
                description: root.expanded ? qsTr("Retract dashboard") : qsTr("Expand dashboard")
                onPulled: down => root.setPointerOpen(down)
                onTapped: {
                    if (Config.bar.layout === "top") root.setPointerOpen(!root.expanded);
                    else {
                        root.visibilities.setDrawer("dashboard", true, "explicit");
                        root.expanded = !root.expanded;
                    }
                }
            }
        }
    }
}
