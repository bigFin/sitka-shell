pragma ComponentBehavior: Bound

import qs.components
import qs.services
import qs.utils
import "../../config"
import "../../utils/scripts/dashboardData.js" as DashboardData
import Quickshell
import Quickshell.Services.UPower
import Quickshell.Services.SystemTray
import QtQuick
import QtQuick.Controls.impl as ControlsImpl
import QtQuick.Controls as Controls

StyledRect {
    id: root

    required property ShellScreen screen
    required property PersistentProperties visibilities
    readonly property var workspaces: WorkspaceModel.getWorkspacesForOutput(screen.name)
    readonly property bool trayAvailable: trayKey.visible
    readonly property real trayAnchor: keys.x + trayKey.x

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

    Loader {
        id: toy
        anchors.left: apps.right
        anchors.leftMargin: 4
        height: parent.height
        width: active ? 38 : 0
        // Yield the optional key before clipping the workspace rail or clock.
        active: Config.bar.entries.some(entry => entry.id === "papertoy" && entry.enabled)
            && root.width >= x + 38 + 4 + strip.count * 30 + 8 + clock.width + rightGroup.anchors.rightMargin
        sourceComponent: Keycap {
            objectName: "papertoyKey"
            label: Papertoy.mode === "auto" ? qsTr("Auto") : qsTr("Toy")
            description: qsTr("Papertoy wallpaper: %1").arg(Papertoy.mode)
            selected: Papertoy.wallpaperRequested
            Accessible.checkable: true
            Accessible.checked: selected
            activeFocusOnTab: true
            Keys.onSpacePressed: event => { if (!event.isAutoRepeat) triggered(); }
            Keys.onReturnPressed: event => { if (!event.isAutoRepeat) triggered(); }
            Keys.onEnterPressed: event => { if (!event.isAutoRepeat) triggered(); }
            onTriggered: Papertoy.toggle()
            Controls.ToolTip.visible: containsMouse
            Controls.ToolTip.text: description
        }
    }

    ListView {
        id: strip
        anchors.left: toy.right
        anchors.leftMargin: toy.active ? 4 : 0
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

    // Spend only the space left after the complete rail and telemetry. These
    // keys never participate in sizing the readings or the workspace viewport.
    Row {
        id: keys
        anchors.right: rightGroup.left
        anchors.rightMargin: 8
        height: parent.height
        spacing: 4
        readonly property real room: rightGroup.room - Math.ceil(rightGroup.requestedWidth) - anchors.rightMargin
            - (battery.visible ? battery.width + rightGroup.spacing : 0)
            - (codex.visible ? codex.width + rightGroup.spacing : 0)
            - (claude.visible ? claude.width + rightGroup.spacing : 0)

        OptionalKey {
            id: trayKey
            objectName: "trayKey"
            label: qsTr("Tray")
            description: qsTr("Open system tray")
            selected: !!root.visibilities.trayOverflow
            visible: Config.bar.showTrayOverflow && SystemTray.items.values.length > 0
                && keys.room >= width + (settingsKey.visible ? settingsKey.width + keys.spacing : 0)
            onTriggered: root.visibilities.setDrawer("trayOverflow", !selected, "explicit")
        }
        OptionalKey {
            id: settingsKey
            objectName: "settingsKey"
            label: qsTr("Quick Settings")
            description: qsTr("Quick Settings: sound, WiFi and Bluetooth")
            selected: !!root.visibilities.utilities
            visible: Config.bar.showQuickSettings && keys.room >= width
            onTriggered: root.visibilities.setDrawer("utilities", !selected, "explicit")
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
                Accessible.name: reading ? qsTr("Battery: %1").arg(reading.label) + (reading.rate ? ", " + reading.rate : "")
                    + (UPower.onBattery ? qsTr(", on battery") : qsTr(", AC power")) : ""
                BatteryGauge {
                    anchors.verticalCenter: parent.verticalCenter
                    width: cell.artwork
                    level: cell.reading?.level ?? -1
                    pluggedIn: !UPower.onBattery
                    ink: Colours.palette.m3onSurface
                    fillInk: !pluggedIn && cell.dev?.state === UPowerDeviceState.Discharging && level > 0 && level <= 0.20 ? Colours.palette.m3error : ink
                }
            }
        }
        // Reserve both compact readings before spending spare space on resets.
        readonly property real quotaRoom: room - Math.ceil(requestedWidth) - spacing
            - (battery.visible ? battery.width + spacing : 0)
        WeeklySlot {
            id: codex
            isCodex: true
            budget: rightGroup.quotaRoom
            captionRoom: budget - (claude.active ? claude.minimum + rightGroup.spacing : 0)
        }
        WeeklySlot {
            id: claude
            isCodex: false
            budget: rightGroup.quotaRoom - (codex.active ? codex.minimum + rightGroup.spacing : 0)
            captionRoom: rightGroup.quotaRoom - (codex.active ? codex.width + rightGroup.spacing : 0)
        }
        StyledText {
            id: clock
            text: Time.format((root.width >= 480 ? "ddd  " : "") + (Config.services.useTwelveHourClock ? "h:mm AP" : "HH:mm"))
            font.family: Config.appearance.font.family.mono
            font.pointSize: 10
            color: Colours.palette.m3onSurface
        }
    }

    component WeeklySlot: Loader {
        id: slot
        required property bool isCodex
        required property real budget
        required property real captionRoom
        readonly property string provider: isCodex ? "Codex" : "Claude"
        readonly property string format: qsTr("%1 %2% left").arg(provider)
        readonly property int minimum: 27 + 4 + Math.ceil(metrics.advanceWidth(format.arg("99.99")))
        active: rightGroup.canShow && budget >= minimum && (isCodex
            ? Config.bar.telemetry.showCodexWeekly && Config.services.agentUsage.showCodex
            : Config.bar.telemetry.showClaudeWeekly && Config.services.agentUsage.showClaude)
        visible: active
        sourceComponent: Instrument {
            id: counter
            artwork: 27
            readonly property var quota: slot.isCodex ? (AgentUsage.codexError ? null : AgentUsage.codexWeeklyQuota)
                : (AgentUsage.claudeError ? null : AgentUsage.claudeQuota)
            readonly property real remaining: Number.isFinite(quota?.usedPercent) ? 100 - quota.usedPercent : -1
            // Never round a small but nonzero balance down to an exhausted quota.
            readonly property string amount: remaining > 0 && remaining < 0.01 ? "<0.01" : String(Number(remaining.toFixed(2)))
            readonly property string compact: remaining < 0 ? qsTr("%1 —").arg(slot.provider) : slot.format.arg(amount)
            readonly property var date: quota?.resetsAt > 0 ? new Date(quota.resetsAt) : null
            readonly property string reset: date ? qsTr("resets on %1").arg(date.toLocaleDateString(Qt.locale(), Locale.ShortFormat)) : quota?.resetText || ""
            readonly property string detail: reset ? compact + " · " + reset : compact
            text: remaining >= 0 && artwork + 4 + Math.ceil(metrics.advanceWidth(detail)) <= slot.captionRoom ? detail : compact
            Accessible.name: remaining < 0 ? qsTr("%1 weekly usage unavailable").arg(slot.provider)
                : qsTr("%1 weekly: %2% left").arg(slot.provider).arg(amount) + (reset ? ", " + reset : "")
                    + (date ? " " + date.toLocaleTimeString(Qt.locale(), Locale.ShortFormat) : "")
            HoverHandler { id: hover }
            Controls.ToolTip.visible: hover.hovered
            Controls.ToolTip.text: Accessible.name
            WeeklyDial {
                anchors.verticalCenter: parent.verticalCenter
                width: counter.artwork
                remainingPercent: counter.remaining
                ink: Colours.palette.m3onSurface
                sweepInk: remainingPercent >= 0 && remainingPercent <= 10 ? Colours.palette.m3error : ink
            }
            Component.onCompleted: slot.isCodex ? AgentUsage.addCodexView() : AgentUsage.addClaudeView()
            Component.onDestruction: slot.isCodex ? AgentUsage.removeCodexView() : AgentUsage.removeClaudeView()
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

    component OptionalKey: Keycap {
        height: root.height
        width: Math.ceil(metrics.advanceWidth(label)) + 16
        Controls.ToolTip.visible: containsMouse
        Controls.ToolTip.text: description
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
            border.width: key.activeFocus ? 1 : 0
            border.color: key.selected ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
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
