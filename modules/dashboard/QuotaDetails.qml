pragma ComponentBehavior: Bound

import qs.components
import qs.services
import "../../config"
import "../../utils/scripts/quotaReadings.js" as Quota
import "../../utils/scripts/quotaReports.js" as Reports
import QtQuick
import QtQuick.Layouts

Column {
    id: root
    spacing: Config.appearance.spacing.normal
    readonly property var settings: Config.services.agentUsage
    readonly property bool activeProviders: settings.showCodex || settings.showClaude
    readonly property bool enabledProviders: activeProviders || !!settings.showAntigravityStatusLine
    readonly property var windows: Quota.windows(settings, AgentUsage.providers, AgentUsage.antigravityQuota)
    readonly property var groups: Reports.groups(windows, settings, AgentUsage)
    readonly property color lowText: Colours.light ? Colours.palette.m3onErrorContainer : Colours.quotaWarning

    function observed(provider: string): string {
        const stamp = AgentUsage[provider + "UpdatedMs"];
        if (!(stamp > 0))
            return "";
        const date = new Date(stamp);
        const today = date.toDateString() === Time.date.toDateString();
        return qsTr("As of %1").arg(Qt.formatDateTime(date, today ? "hh:mm" : "d MMM hh:mm"));
    }
    function amount(row: var): string {
        return Quota.balance(row.quota.usedPercent);
    }
    function reset(row: var, full: bool): string {
        const q = row?.quota;
        if (!q)
            return "";
        if (q.resetsAt > 0)
            return qsTr("Resets %1").arg(full ? new Date(q.resetsAt).toLocaleString(Qt.locale(), Locale.ShortFormat) : Qt.formatDateTime(new Date(q.resetsAt), "d MMM hh:mm"));
        return q.resetText || "";
    }
    function pending(row: var): bool {
        return !!AgentUsage[row.provider + "Loading"];
    }

    component Caption: StyledText {
        color: Colours.palette.m3onSurfaceVariant
        font.pointSize: Config.appearance.font.size.small
        wrapMode: Text.Wrap
        Accessible.ignored: true
    }
    component Rail: Rectangle {
        id: rail
        required property real remaining
        color: Colours.palette.m3surfaceContainerLowest
        implicitHeight: 10
        Accessible.ignored: true
        Rectangle {
            width: parent.width
            height: 1
            color: Colours.palette.m3shadow
            opacity: 0.55
        }
        QuotaIcon {
            anchors.fill: parent
            anchors.margins: 2
            slots: 8
            gap: 1
            remaining: rail.remaining
            ink: Colours.palette.m3primary
            wellInk: Colours.jade ? Colours.palette.m3secondaryContainer : Qt.alpha(ink, 0.24)
            warningInk: Colours.quotaWarning
        }
    }
    Repeater {
        model: root.groups
        delegate: ColumnLayout {
            id: group
            required property int index
            required property var modelData
            readonly property bool compact: root.width < 365
            width: root.width
            spacing: 3
            Rectangle {
                Layout.fillWidth: true
                visible: group.index > 0
                implicitHeight: 1
                color: Colours.instrumentTop ? Qt.alpha(Colours.palette.m3outlineVariant, 0.5) : Colours.palette.m3outlineVariant
                Accessible.ignored: true
            }
            GridLayout {
                Layout.fillWidth: true
                columns: root.width < 280 ? 1 : 2
                rowSpacing: 0
                StyledText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    wrapMode: Text.Wrap
                    text: group.modelData.name
                    font.weight: Font.DemiBold
                    Accessible.role: Accessible.Heading
                    Accessible.name: text
                }
                Caption {
                    Layout.alignment: Qt.AlignRight
                    text: [root.observed(group.modelData.provider), AgentUsage[group.modelData.provider + "Loading"] ? qsTr("Refreshing…") : ""].filter(Boolean).join(" · ")
                    visible: text.length > 0
                }
            }
            Repeater {
                model: group.modelData.rows
                delegate: ColumnLayout {
                    id: row
                    required property var modelData
                    readonly property bool current: Quota.current(modelData, AgentUsage, Time)
                    readonly property bool stale: !current && Number.isFinite(modelData.quota?.usedPercent)
                    readonly property string value: current ? root.amount(modelData) : stale ? qsTr("Stale") : root.pending(modelData) ? qsTr("Loading…") : qsTr("Unavailable")
                    readonly property string note: stale ? qsTr("Last: %1").arg(root.amount(modelData)) : current ? root.reset(modelData, false) : ""
                    Layout.fillWidth: true
                    spacing: 0
                    Accessible.role: Accessible.StaticText
                    Accessible.name: [group.modelData.name, Reports.period(modelData), value, stale ? note : current ? root.reset(modelData, true) : "", root.observed(modelData.provider), root.pending(modelData) ? qsTr("Refreshing…") : ""].filter(Boolean).join(", ")
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 7
                        Caption {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: Reports.period(row.modelData)
                            color: Colours.palette.m3onSurface
                        }
                        Rail {
                            visible: root.width >= 260
                            Layout.preferredWidth: 46
                            remaining: row.current ? 100 - row.modelData.quota.usedPercent : -1
                        }
                        StyledText {
                            Layout.preferredWidth: Math.max(86, implicitWidth)
                            horizontalAlignment: Text.AlignRight
                            text: row.value
                            font.pointSize: Config.appearance.font.size.small
                            font.weight: Font.DemiBold
                            color: !row.current ? Colours.palette.m3onSurface : row.modelData.quota.usedPercent >= 90 ? root.lowText
                                : Colours.jade ? Colours.palette.m3primary : Colours.palette.m3onSurface
                            Accessible.ignored: true
                        }
                        Caption {
                            visible: !group.compact
                            Layout.preferredWidth: 154
                            Layout.maximumWidth: 154
                            horizontalAlignment: Text.AlignRight
                            text: row.note || "—"
                        }
                    }
                    Caption {
                        visible: group.compact && !!text
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignRight
                        text: row.note
                    }
                }
            }
        }
    }
    StyledText {
        visible: !root.enabledProviders
        width: parent.width
        text: qsTr("No providers enabled")
        wrapMode: Text.Wrap
        color: Colours.palette.m3onSurfaceVariant
    }
}
