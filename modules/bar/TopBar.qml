pragma ComponentBehavior: Bound

import qs.components
import qs.services
import qs.utils
import "../../config"
import "../../utils/scripts/dashboardData.js" as DashboardData
import Quickshell
import Quickshell.Services.UPower
import QtQuick
import QtQuick.Controls.impl as ControlsImpl

StyledRect {
    id: root

    required property ShellScreen screen
    required property PersistentProperties visibilities
    readonly property var workspaces: WorkspaceModel.getWorkspacesForOutput(screen.name)

    enableFillets: false
    color: Colours.tPalette.m3surface
    ditherRelief: 0.35

    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: Colours.palette.m3outline
    }

    // Keep the empty centre inert, not a dashboard hover/drag target.
    MouseArea { anchors.fill: parent; hoverEnabled: true }

    Keycap {
        id: apps
        anchors.left: parent.left
        anchors.leftMargin: 4
        height: parent.height
        width: visible ? 56 : 0
        visible: Config.launcher.enabled
        label: distroLogo.visible ? "" : qsTr("Apps")
        description: qsTr("Open launcher")
        selected: root.visibilities.launcher
        onTriggered: root.visibilities.setDrawer("launcher", !root.visibilities.launcher, "explicit")

        Image {
            id: distroLogo
            anchors.centerIn: parent
            width: Math.max(0, Math.min(18, apps.height - 10))
            height: width
            sourceSize: Qt.size(width, height)
            fillMode: Image.PreserveAspectFit
            source: SysInfo.isDefaultLogo ? "" : SysInfo.osLogo
            visible: status === Image.Ready
            Accessible.ignored: true

            // Edge the artwork in the key's ink without flattening multi-colour logos.
            ControlsImpl.ColorImage {
                z: -1
                anchors.fill: parent
                anchors.margins: -1
                source: distroLogo.source
                sourceSize: distroLogo.sourceSize
                fillMode: Image.PreserveAspectFit
                color: apps.selected ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
                Accessible.ignored: true
            }
        }
    }

    ListView {
        id: strip
        anchors.left: apps.right
        anchors.leftMargin: 4
        anchors.top: parent.top
        height: parent.height
        width: Math.max(0, Math.min(count * 30, rightGroup.x - x - 8))
        orientation: ListView.Horizontal
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        model: root.workspaces
        currentIndex: root.workspaces.findIndex(ws => ws.is_active)
        highlightMoveDuration: 0
        delegate: Keycap {
            required property int index
            required property var modelData
            width: 30
            height: strip.height
            label: String(index + 1)
            selected: modelData.is_active
            description: qsTr("Workspace %1").arg(modelData.name || label)
            // Niri's CLI takes a name or a one-based *position*, not its internal ID.
            onTriggered: WMService.switchToWorkspace(WMService.isNiri ? (modelData.name || label) : modelData.id)
        }
    }

    Row {
        id: rightGroup
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        spacing: 12

        // Use the full workspace strip and widest stale readings as the fit
        // budget, never the current sample or the already-clipped strip width.
        readonly property real requestedWidth: (Config.bar.telemetry.showCpu ? metrics.advanceWidth("CPU 100% stale") + spacing : 0)
            + (Config.bar.telemetry.showMemory ? metrics.advanceWidth("RAM 100% stale") + spacing : 0)
        readonly property real room: root.width - anchors.rightMargin - clock.width - 8 - strip.x - strip.count * 30
        readonly property bool canShow: root.visible && root.height > 0 && !!root.Window.window?.visible
            && room >= Math.ceil(requestedWidth)

        FontMetrics { id: metrics; font: clock.font }

        Loader {
            active: rightGroup.canShow && Config.bar.telemetry.showCpu
            visible: active
            sourceComponent: Reading {
                domain: "cpu"
                text: "CPU " + DashboardData.percent(SystemUsage.cpuPerc, SystemUsage.cpuState)
            }
        }
        Loader {
            active: rightGroup.canShow && Config.bar.telemetry.showMemory
            visible: active
            sourceComponent: Reading {
                domain: "memory"
                text: "RAM " + DashboardData.percent(SystemUsage.memPerc, SystemUsage.memoryState)
            }
        }
        Loader {
            id: battery
            // Never evict CPU/RAM or reserve space for a nonexistent battery.
            readonly property real room: rightGroup.room - Math.ceil(rightGroup.requestedWidth) - rightGroup.spacing
            readonly property int artwork: 36
            active: Config.bar.telemetry.showBattery && rightGroup.canShow && room >= artwork + 4 + Math.ceil(metrics.advanceWidth("100% charge"))
            visible: !!item && item.present
            sourceComponent: Instrument {
                id: cell
                objectName: "batteryReading"
                readonly property var dev: UPower.displayDevice
                readonly property bool present: !!dev?.ready && dev.isLaptopBattery && dev.isPresent
                readonly property var reading: present ? DashboardData.battery(dev, UPowerDeviceState) : null
                artwork: battery.artwork
                text: !reading ? "" : reading.rate && artwork + 4 + Math.ceil(metrics.advanceWidth(reading.rate)) <= battery.room ? reading.rate : reading.label
                Accessible.name: reading ? qsTr("Battery: %1").arg(reading.label) + (reading.rate ? ", " + reading.rate : "") : ""
                BatteryGauge {
                    anchors.verticalCenter: parent.verticalCenter
                    width: cell.artwork
                    level: cell.reading?.level ?? -1
                    charging: cell.reading?.charging ?? false
                    ink: Colours.palette.m3onSurface
                    fillInk: cell.dev?.state === UPowerDeviceState.Discharging && level > 0 && level <= 0.20 ? Colours.palette.m3error : ink
                }
            }
        }
        Loader {
            id: weekly
            // Budget the full CPU/RAM labels and the battery's chosen reading
            // first. Neither acquisition nor layout depends on the quota sample.
            readonly property real room: rightGroup.room - Math.ceil(rightGroup.requestedWidth) - rightGroup.spacing
                - (battery.visible ? battery.width + rightGroup.spacing : 0)
            readonly property int artwork: 27
            readonly property string usedFormat: qsTr("Codex %1% used")
            readonly property string unavailable: qsTr("Codex —")
            active: Config.bar.telemetry.showCodexWeekly && rightGroup.canShow
                && room >= artwork + 4 + Math.ceil(Math.max(metrics.advanceWidth(usedFormat.arg(100)), metrics.advanceWidth(unavailable)))
            visible: active
            sourceComponent: Instrument {
                id: counter
                artwork: weekly.artwork
                readonly property var quota: AgentUsage.codexError ? null : AgentUsage.codexWeeklyQuota
                readonly property string reset: quota?.resetsAt > 0 ? Qt.formatDateTime(new Date(quota.resetsAt), "ddd HH:mm") : ""
                readonly property string compact: quota ? weekly.usedFormat.arg(String(quota.usedPercent)) : weekly.unavailable
                readonly property string detail: reset ? qsTr("%1 · resets %2").arg(compact).arg(reset) : compact
                readonly property real textRoom: weekly.room - artwork - 4
                text: !quota || metrics.advanceWidth(detail) <= textRoom ? detail : metrics.advanceWidth(compact) <= textRoom ? compact : weekly.usedFormat.arg(Math.round(quota.usedPercent))
                Accessible.name: quota ? qsTr("Codex weekly: %1% used").arg(String(quota.usedPercent)) + (reset ? qsTr(", resets %1").arg(reset) : "") : qsTr("Codex weekly usage unavailable")
                WeeklyDial {
                    anchors.verticalCenter: parent.verticalCenter
                    width: counter.artwork
                    usedPercent: counter.quota?.usedPercent ?? -1
                    ink: Colours.palette.m3onSurface
                    sweepInk: usedPercent >= 90 ? Colours.palette.m3error : ink
                }
                Component.onCompleted: AgentUsage.addCodexView()
                Component.onDestruction: AgentUsage.removeCodexView()
            }
        }
        StyledText {
            id: clock
            text: Time.format((root.width >= 480 ? "ddd  " : "") + (Config.services.useTwelveHourClock ? "h:mm AP" : "HH:mm"))
            font.family: Config.appearance.font.family.mono
            font.pointSize: 10
            color: Colours.palette.m3onSurface
        }
    }

    component Instrument: Item {
        required property int artwork
        required property string text
        implicitWidth: artwork + 4 + Math.ceil(caption.implicitWidth)
        implicitHeight: Math.max(18, caption.implicitHeight)
        Accessible.role: Accessible.StaticText
        StyledText {
            id: caption
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: parent.text
            font: clock.font
            color: Colours.palette.m3onSurface
            Accessible.ignored: true
        }
    }

    component Reading: StyledText {
        required property string domain
        font: clock.font
        color: Colours.palette.m3onSurface
        Component.onCompleted: SystemUsage.addRef(domain)
        Component.onDestruction: SystemUsage.removeRef(domain)
    }

    component Keycap: MouseArea {
        id: key
        required property string label
        required property string description
        required property bool selected
        signal triggered()
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        Accessible.role: Accessible.Button
        Accessible.name: description
        Accessible.onPressAction: triggered()
        onClicked: triggered()

        StyledRect {
            anchors.fill: parent
            anchors.margins: 2
            anchors.topMargin: 4
            anchors.bottomMargin: 4
            enableFillets: false
            color: key.selected ? Colours.palette.m3primary : key.containsMouse ? Colours.palette.m3surfaceContainerHigh : Colours.tPalette.m3surfaceContainer
            ditherRelief: key.pressed ? -0.5 : 0.5
            Rectangle {
                width: parent.width
                height: 1
                color: key.selected ? Colours.palette.m3onPrimary : Colours.palette.m3outline
                opacity: 0.65
            }
        }
        StyledText {
            anchors.centerIn: parent
            text: key.label
            font.family: Config.appearance.font.family.mono
            font.pointSize: 10
            font.bold: key.selected
            color: key.selected ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
        }
    }
}
