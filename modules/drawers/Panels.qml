import "../../config"
import qs.modules.osd as Osd
import qs.modules.notifications as Notifications
import qs.modules.session as Session
import qs.modules.launcher as Launcher
import qs.modules.dashboard as Dashboard
import qs.modules.bar.popouts as BarPopouts
import qs.modules.bar as Bar
import qs.modules.utilities as Utilities
import Quickshell
import QtQuick

Item {
    id: root

    required property ShellScreen screen
    required property PersistentProperties visibilities
    required property Item bar
    required property real trayAnchor
    required property var trayListItems
    required property var inlineMenuItem

    required property real audioAnchor
    required property real settingsAnchor
    required property bool utilitiesTop
    required property bool dashboardHandleActive
    property bool glassSurface: false

    readonly property Osd.Wrapper osd: osd
    readonly property Notifications.Wrapper notifications: notifications
    readonly property Session.Wrapper session: session
    readonly property Launcher.Wrapper launcher: launcher
    readonly property Dashboard.Wrapper dashboard: dashboard
    readonly property BarPopouts.Wrapper popouts: popouts
    readonly property Utilities.Wrapper utilities: utilities
    anchors.fill: parent
    anchors.margins: Config.border.thickness
    anchors.leftMargin: bar.implicitWidth
    anchors.topMargin: bar.topInset

    Osd.Wrapper {
        id: osd

        clip: root.visibilities.session
        screen: root.screen
        visibilities: root.visibilities

        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: session.width
    }

    Notifications.Wrapper {
        id: notifications

        visibilities: root.visibilities
        panel: root

        anchors.top: parent.top
        anchors.right: parent.right
    }

    Session.Wrapper {
        id: session

        visibilities: root.visibilities

        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
    }

    Launcher.Wrapper {
        id: launcher

        visibilities: root.visibilities
        panels: root

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
    }

    Dashboard.Wrapper {
        id: dashboard
        screen: root.screen

        // Don't let the unrevealed dashboard contents show through a translucent bar.
        clip: root.bar.topLayout
        handleActive: root.dashboardHandleActive
        visibilities: root.visibilities

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
    }

    BarPopouts.Wrapper {
        id: popouts

        screen: root.screen

        x: isDetached ? (root.width - nonAnimWidth) / 2 : 0
        y: {
            if (isDetached)
                return (root.height - nonAnimHeight) / 2;

            const off = currentCenter - root.y - nonAnimHeight / 2;
            const diff = root.height - Math.floor(off + nonAnimHeight);
            if (diff < 0)
                return off + diff;
            return Math.max(off, 0);
        }
    }

    // As a direct child this drawer's bounds also define its input region.
    PopoverLoader {
        x: Math.max(0, Math.min(root.width - width, root.trayAnchor - root.x))
        active: root.visibilities.trayOverflow
        focus: root.visibilities.keyboardOwner === "trayOverflow"
        sourceComponent: Bar.TrayOverflow {
            availableHeight: root.height
            availableWidth: root.width
            items: root.trayListItems
            initialMenu: root.inlineMenuItem
            onDismissed: root.visibilities.setDrawer("trayOverflow", false, "explicit")
        }
    }


    PopoverLoader {
        x: Math.max(0, Math.min(root.width - width, root.audioAnchor - root.x))
        active: root.visibilities.audio
        focus: root.visibilities.keyboardOwner === "audio"
        sourceComponent: Bar.OutputPopover {
            availableWidth: root.width
            availableHeight: root.height
            onDismissed: root.visibilities.setDrawer("audio", false, "explicit")
        }
    }

    Utilities.Wrapper {
        id: utilities
        objectName: "quickSettingsDrawer"

        visibilities: root.visibilities
        outputName: root.screen.name
        glassSurface: root.utilitiesTop && root.glassSurface

        x: root.utilitiesTop ? Math.max(0, Math.min(root.width - width, root.settingsAnchor - root.x - width)) : root.width - width
        y: root.utilitiesTop ? 0 : root.height - height
    }
}
