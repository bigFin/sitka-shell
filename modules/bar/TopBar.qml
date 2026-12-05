pragma ComponentBehavior: Bound

import qs.components
import qs.services
import qs.utils
import "../../config"
import "../../utils/scripts/dashboardData.js" as DashboardData
import "../../utils/scripts/quotaReadings.js" as Quota
import Quickshell
import Quickshell.Services.UPower
import Quickshell.Services.SystemTray
import Quickshell.Widgets
import QtQuick
import QtQuick.Controls.impl as ControlsImpl
import QtQuick.Controls as Controls

StyledRect {
    id: root

    required property ShellScreen screen
    required property PersistentProperties visibilities
    readonly property var workspaces: WorkspaceModel.getWorkspacesForOutput(screen.name)
    readonly property var trayItems: Config.bar.showTrayOverflow ? SystemTray.items.values : []
    readonly property var hiddenTrayItems: trayItems.slice(keys.inlineCount)
    property bool overflowOnly: false
    readonly property var trayListItems: overflowOnly ? hiddenTrayItems : trayItems
    property var menuItem: null
    property real menuAnchor: 0
    readonly property bool trayAvailable: trayItems.length > 0
    readonly property real trayAnchor: menuItem ? menuAnchor : keys.x + trayKey.x
    readonly property bool quotaRequested: Config.dashboard.enabled && Config.bar.showQuota && (Config.services.agentUsage.showCodex || Config.services.agentUsage.showClaude || !!Config.services.agentUsage.showAntigravityStatusLine)
    readonly property bool quotaAvailable: quotaKey.visible

    readonly property bool audioAvailable: audioKey.active
    readonly property real audioAnchor: keys.x + audioKey.x

    function toggleTrayList(hiddenOnly: bool): void {
        if (!trayAvailable) return;
        if (visibilities.trayOverflow) {
            const sameList = visibilities.keyboardOwner === "trayOverflow" && !menuItem && overflowOnly === hiddenOnly;
            visibilities.setDrawer("trayOverflow", false, "explicit");
            if (sameList) return;
        }
        overflowOnly = hiddenOnly;
        visibilities.setDrawer("trayOverflow", true, "explicit");
    }

    function activateTray(item, button, anchor): void {
        if (!item || !trayItems.includes(item)) return;
        if (button === Qt.RightButton || (button === Qt.LeftButton && item.onlyMenu)) {
            if (!item.hasMenu || !item.menu) return;
            if (visibilities.trayOverflow) visibilities.setDrawer("trayOverflow", false, "explicit");
            overflowOnly = false;
            menuAnchor = anchor;
            menuItem = item;
            visibilities.setDrawer("trayOverflow", true, "explicit");
        } else {
            if (button === Qt.MiddleButton) item.secondaryActivate();
            else item.activate();
            if (visibilities.trayOverflow) visibilities.setDrawer("trayOverflow", false, "explicit");
        }
    }

    enableFillets: false
    color: Colours.tPalette.m3surface
    ditherRelief: 0.35

    // Osaka leaves the material edge bare; other finishes keep their contact rule.
    property point dockEdges: Qt.point(width, width)
    readonly property color exposedEdge: Colours.jade ? "transparent" : Colours.instrumentTop ? Colours.instrumentLip : Colours.palette.m3outline
    Rectangle {
        anchors.bottom: parent.bottom
        width: Math.max(0, Math.min(root.width, root.dockEdges.x))
        height: 1
        color: root.exposedEdge
    }
    Rectangle {
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        width: Math.max(0, Math.min(root.width, root.width - root.dockEdges.y))
        height: 1
        color: root.exposedEdge
    }

    // A dedicated dashboard grip may use free space; never cover a rail or instrument.
    readonly property point dashboardGap: Qt.point(strip.x + strip.width + 4, keys.x - 4)
    signal backgroundPressed()
    // The rest of the empty centre stays inert.
    MouseArea { anchors.fill: parent; hoverEnabled: true; onPressed: root.backgroundPressed() }

    TopBarKey {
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
        sourceComponent: TopBarKey {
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

        delegate: TopBarKey {
            required property int index
            required property var modelData
            width: 30
            height: strip.height
            label: String(index + 1)
            enamelKey: Colours.instrumentTop
            selected: modelData.is_active
            description: qsTr("Workspace %1").arg(modelData.name || label)
            // Niri's CLI takes a name or a one-based *position*, not its internal ID.
            onTriggered: WMService.switchToWorkspace(WMService.isNiri ? (modelData.name || label) : modelData.id)
        }
    }

    // Protect the complete rail, time and power before allocating icon slots.
    Row {
        id: keys
        anchors.right: rightGroup.left
        anchors.rightMargin: rightGroup.spacing
        height: parent.height
        spacing: 2
        readonly property int targetSize: 28
        readonly property int minimumStrip: Math.min(2, root.trayItems.length) * (targetSize + spacing) - (root.trayItems.length ? spacing : 0)
        readonly property real roomBeforeAudio: rightGroup.freeAfterStats - anchors.rightMargin
        readonly property int minimumAudio: 68 // 28 px speaker, 40 px slider hit area
        readonly property int minimumQuota: 32
        readonly property real audioBudget: roomBeforeAudio - (root.trayItems.length ? minimumStrip + spacing : 0)
            - (root.quotaRequested ? minimumQuota + spacing : 0)
        readonly property real room: roomBeforeAudio - (audioKey.active ? audioKey.width + spacing : 0)
        readonly property real trayMinimum: root.trayItems.length ? minimumStrip + spacing : 0
        // Keep the existing label and pinned-gauge priorities. Only spend leftover room on the icon.
        readonly property real fullSettingsBudget: settingsKey.full ? settingsKey.fullWidth + spacing : 0
        function fitSlots(space: real): int { return Math.max(0, Math.floor((space + spacing) / (targetSize + spacing))); }
        // Pinned gauges get their ordinary tray/Settings budget before the optional quota key.
        readonly property int ordinarySlots: Math.min(root.trayItems.length, fitSlots(room - fullSettingsBudget))
        readonly property real ordinaryWidth: Math.max(0, fullSettingsBudget + ordinarySlots * (targetSize + spacing) - spacing)
        readonly property real afterGauges: room - (codex.visible ? codex.width + rightGroup.spacing : 0)
            - (claude.visible ? claude.width + rightGroup.spacing : 0)
        readonly property real afterQuota: afterGauges - (quotaKey.visible ? quotaKey.width + spacing : 0)
        readonly property int slots: fitSlots(afterQuota - (settingsKey.visible ? settingsKey.width + spacing : 0))
        readonly property int inlineCount: Math.min(root.trayItems.length, slots < root.trayItems.length ? Math.max(0, slots - 1) : slots)


        Loader {
            id: audioKey
            width: active ? Math.min(root.width < 760 ? keys.minimumAudio : 100, keys.audioBudget) : 0
            height: root.height
            visible: active
            active: Config.bar.status.showAudio && keys.audioBudget >= keys.minimumAudio
            sourceComponent: InlineVolume {
                selected: !!root.visibilities.audio
                onOutputsRequested: root.visibilities.setDrawer("audio", !selected, "explicit")
            }
        }
        QuotaKey {
            id: quotaKey
            labelFont: dateText.font
            compactWidth: keys.minimumQuota
            live: rightGroup.canShow
            // Grow only into spare space; expansion must never evict an existing key.
            expansionRoom: keys.afterGauges
                - (settingsKey.requested ? (settingsKey.full ? settingsKey.fullWidth : settingsKey.compactWidth) + keys.spacing : 0)
                - root.trayItems.length * (keys.targetSize + keys.spacing)
            selected: !!root.visibilities.usageSelected
            // Admit the compact button before reading any provider. Expanded forms
            // already fit expansionRoom. An unpinned Settings caption reserves the
            // minimum quota itself; pinned gauges keep their original priority.
            visible: root.quotaRequested && keys.afterGauges >= keys.minimumQuota + keys.trayMinimum
                + (rightGroup.pinnedWeekly ? keys.fullSettingsBudget : 0)
            onTriggered: root.visibilities.toggleUsage()
        }
        QuickSettingsKey {
            id: settingsKey
            requested: Config.bar.showQuickSettings
            fullWidth: Math.ceil(metrics.advanceWidth(title)) + 16
            // A Settings caption must not displace the compact quota control.
            // Spend only the caption, not the Settings or tray targets. Restore
            // the caption when it won't take a track or countdown back away.
            readonly property real bankRoom: keys.room - root.trayItems.length * (keys.targetSize + keys.spacing) - keys.spacing
            readonly property int pairBudget: bankRoom - compactWidth >= quotaKey.pairWithReset
                ? quotaKey.pairWithReset : quotaKey.minBank
            readonly property bool compactForTracks: root.quotaRequested && quotaKey.separate && !rightGroup.pinnedWeekly
                && bankRoom - compactWidth >= pairBudget && bankRoom - fullWidth < pairBudget
            fullRoom: compactForTracks ? 0 : keys.room - keys.trayMinimum - (root.quotaRequested && !rightGroup.pinnedWeekly ? keys.minimumQuota + keys.spacing : 0)
            compactWidth: keys.targetSize
            compactRoom: keys.afterQuota - keys.trayMinimum
            selected: !!root.visibilities.utilities
            onTriggered: root.visibilities.setDrawer("utilities", !selected, "explicit")
        }
        Repeater {
            model: root.trayItems.slice(0, keys.inlineCount)
            delegate: MouseArea {
                id: appIcon
                required property var modelData
                readonly property var app: modelData
                objectName: "inline:" + Accessible.name

                width: keys.targetSize; height: root.height
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                activeFocusOnTab: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                Accessible.role: Accessible.Button
                Accessible.name: app?.title || app?.tooltipTitle || app?.id || qsTr("Tray item")
                Accessible.onPressAction: invoke(Qt.LeftButton)
                Controls.ToolTip.visible: containsMouse
                Controls.ToolTip.text: Accessible.name
                function invoke(button): void { root.activateTray(app, button, keys.x + x); }
                onClicked: event => invoke(event.button)
                Keys.onPressed: event => {
                    if ([Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space, Qt.Key_Menu].includes(event.key)) {
                        if (!event.isAutoRepeat) invoke(event.key === Qt.Key_Menu ? Qt.RightButton : Qt.LeftButton);
                        event.accepted = true;
                    }
                }
                Rectangle {
                    anchors.fill: parent; anchors.topMargin: 3; anchors.bottomMargin: 3
                    color: appIcon.containsMouse ? Colours.palette.m3surfaceContainerHigh : "transparent"
                    border.width: appIcon.activeFocus ? 1 : 0
                    border.color: Colours.palette.m3onSurface
                }
                IconImage {
                    anchors.centerIn: parent
                    implicitSize: Math.min(18, appIcon.height)
                    source: appIcon.app?.icon ?? ""
                    Accessible.ignored: true
                }
            }
        }
        OptionalBarKey {
            id: trayKey
            objectName: "trayKey"
            width: keys.targetSize
            label: "⌄"
            description: qsTr("More tray icons (%1)").arg(root.hiddenTrayItems.length)
            selected: !!root.visibilities.trayOverflow && root.overflowOnly
            visible: keys.slots > 0 && root.hiddenTrayItems.length > 0
            onTriggered: root.toggleTrayList(true)
        }
    }

    Row {
        id: rightGroup
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        spacing: root.width < 760 && root.quotaRequested && !pinnedWeekly ? 8 : 12

        readonly property int statCount: Number(Config.bar.telemetry.showCpu) + Number(Config.bar.telemetry.showMemory) + Number(Config.bar.telemetry.showGpu)
        // Never let a sample (including its stale transition on release) size its own polling lease.
        readonly property int statWidth: Math.ceil(metrics.advanceWidth("CPU 100%*"))

        readonly property real room: root.width - anchors.rightMargin - clock.width - 8 - strip.x - strip.count * 30
        readonly property bool canShow: root.visible && root.height > 0 && !!root.Window.window?.visible
        readonly property real afterBattery: room - (battery.visible ? battery.width + spacing : 0)
        readonly property bool pinnedWeekly: (Config.bar.telemetry.showCodexWeekly && Config.services.agentUsage.showCodex)
            || (Config.bar.telemetry.showClaudeWeekly && Config.services.agentUsage.showClaude)
        // Allocate passive loads last. Nothing reserved here may depend on
        // freeAfterStats: letting a gauge size its own lease creates feedback.
        // Pinned gauges are budgeted after inline tray slots, not just overflow.
        readonly property real trayBudget: pinnedWeekly ? root.trayItems.length * (keys.targetSize + keys.spacing)
            : root.trayItems.length ? keys.minimumStrip + keys.spacing : 0
        readonly property real controlsReserve: trayBudget
            + (Config.bar.status.showAudio ? (root.width < 760 ? keys.minimumAudio : 100) + keys.spacing : 0)
            + (Config.bar.showQuickSettings ? (root.quotaRequested || pinnedWeekly ? settingsKey.fullWidth : settingsKey.compactWidth) + keys.spacing : 0)
            + (root.quotaRequested ? keys.minimumQuota + keys.spacing : 0)
            + (Config.bar.telemetry.showCodexWeekly && Config.services.agentUsage.showCodex ? codex.minimum + spacing : 0)
            + (Config.bar.telemetry.showClaudeWeekly && Config.services.agentUsage.showClaude ? claude.minimum + spacing : 0)
        readonly property int statSlots: Math.max(0, Math.min(statCount, Math.floor((afterBattery - (controlsReserve ? controlsReserve + spacing : 0) - spacing + stats.spacing) / (statWidth + stats.spacing))))
        readonly property real freeAfterStats: afterBattery - (statSlots ? spacing + statSlots * statWidth + (statSlots - 1) * stats.spacing : 0)

        FontMetrics { id: metrics; font: dateText.font }

        LoadReadings {
            id: stats
            anchors.verticalCenter: parent.verticalCenter
            slotsAvailable: rightGroup.canShow ? rightGroup.statSlots : 0
            slotWidth: rightGroup.statWidth
            labelFont: dateText.font
            telemetry: Config.bar.telemetry
        }
        Loader {
            id: battery
            readonly property int artwork: 36
            readonly property int reserved: artwork + 4 + Math.ceil(metrics.advanceWidth("100%"))
            active: Config.bar.telemetry.showBattery && rightGroup.canShow && rightGroup.room >= reserved + rightGroup.spacing
            width: reserved
            anchors.verticalCenter: parent.verticalCenter
            visible: !!item && item.present
            sourceComponent: Instrument {
                id: cell
                objectName: "batteryReading"
                readonly property var dev: UPower.displayDevice
                readonly property bool present: !!dev?.ready && dev.isLaptopBattery && dev.isPresent
                readonly property var reading: present ? DashboardData.battery(dev, UPowerDeviceState) : null
                artwork: battery.artwork
                text: reading?.level >= 0 ? Math.round(reading.level * 100) + "%" : "—"
                Accessible.name: reading ? qsTr("Battery: %1").arg(reading.label) + (reading.rate ? ", " + reading.rate : "")
                    + (UPower.onBattery ? qsTr(", on battery") : qsTr(", AC power")) : ""
                HoverHandler { id: powerHover }
                Controls.ToolTip.visible: powerHover.hovered
                Controls.ToolTip.text: Accessible.name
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
        readonly property real quotaRoom: freeAfterStats - (audioKey.active ? audioKey.width + keys.spacing : 0)
            - (keys.ordinaryWidth ? keys.ordinaryWidth + spacing : 0) - spacing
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
        Row {
            id: clock
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            StyledText {
                id: dateText
                visible: root.width >= 760
                text: Time.format("ddd, MMM d")
                font.family: Config.appearance.font.family.mono
                font.pointSize: 10
                color: Colours.palette.m3onSurfaceVariant
            }
            StyledText {
                text: Time.format(Config.services.useTwelveHourClock ? "hh:mm AP" : "HH:mm")
                font.family: dateText.font.family
                font.pointSize: dateText.font.pointSize
                font.bold: true
                color: Colours.palette.m3onSurface
            }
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
            readonly property string balance: remaining < 0 ? "" : Quota.balance(quota.usedPercent)
            readonly property string compact: remaining < 0 ? qsTr("%1 —").arg(slot.provider) : qsTr("%1 %2").arg(slot.provider).arg(balance)
            readonly property var date: quota?.resetsAt > 0 ? new Date(quota.resetsAt) : null
            readonly property string reset: date ? qsTr("resets on %1").arg(date.toLocaleDateString(Qt.locale(), Locale.ShortFormat)) : quota?.resetText || ""
            readonly property string detail: reset ? compact + " · " + reset : compact
            text: remaining >= 0 && artwork + 4 + Math.ceil(metrics.advanceWidth(detail)) <= slot.captionRoom ? detail : compact
            Accessible.name: remaining < 0 ? qsTr("%1 weekly usage unavailable").arg(slot.provider)
                : qsTr("%1 weekly: %2").arg(slot.provider).arg(balance) + (reset ? ", " + reset : "")
                    + (date ? " " + date.toLocaleTimeString(Qt.locale(), Locale.ShortFormat) : "")
            HoverHandler { id: hover }
            Controls.ToolTip.visible: hover.hovered
            Controls.ToolTip.text: Accessible.name
            WeeklyDial {
                anchors.verticalCenter: parent.verticalCenter
                width: counter.artwork
                remainingPercent: counter.remaining
                ink: Colours.palette.m3onSurface
                sweepInk: remainingPercent >= 0 && remainingPercent <= 10 ? Colours.quotaWarning
                    : remainingPercent > 10 && Colours.jade ? Colours.palette.m3primary : ink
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
            font: dateText.font
            color: Colours.palette.m3onSurface
            Accessible.ignored: true
        }
    }

}
