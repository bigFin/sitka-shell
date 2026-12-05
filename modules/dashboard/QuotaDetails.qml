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
    property bool insetLead: false
    readonly property var settings: Config.services.agentUsage
    readonly property bool enabledProviders: settings.showCodex || settings.showClaude || !!settings.showAntigravity
    readonly property var windows: Quota.windows(settings, AgentUsage.providers)
    readonly property var reading: Quota.summary(windows, AgentUsage, Time)
    readonly property var lead: reading.lowest
    readonly property var groups: Reports.groups(windows, lead, settings, AgentUsage)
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
        property bool major: false
        color: root.insetLead && major && !Colours.jade ? "#100e15" : Colours.palette.m3surfaceContainerLowest
        implicitHeight: major ? 21 : 10
        Accessible.ignored: true
        Rectangle {
            width: parent.width
            height: 1
            color: Colours.palette.m3shadow
            opacity: 0.55
        }
        QuotaIcon {
            anchors.fill: parent
            anchors.margins: rail.major ? 4 : 2
            slots: rail.major ? 24 : 8
            gap: rail.major ? 3 : 1
            remaining: rail.remaining
            ink: Colours.palette.m3primary
            warningInk: Colours.quotaWarning
        }
    }
    Item {
        id: feature
        width: root.width
        visible: root.enabledProviders
        readonly property bool calibrated: root.insetLead && Colours.jade && !!root.lead && width >= 440
        implicitHeight: (calibrated ? instrument.implicitHeight : featureData.implicitHeight) + (root.insetLead ? 22 : 0)
        Accessible.role: Accessible.StaticText
        Accessible.name: root.lead ? [basis.text, Reports.scope(root.lead), Reports.period(root.lead), balance.text, root.reset(root.lead, true), root.observed(root.lead.provider), root.pending(root.lead) ? qsTr("Refreshing…") : ""].filter(Boolean).join(", ") : [basis.text, balance.text].join(", ")
        Loader {
            active: root.insetLead
            anchors.fill: parent
            sourceComponent: IrisMeterDeck {}
        }
        Loader {
            id: instrument
            active: feature.calibrated
            width: featureData.width
            anchors.centerIn: parent
            sourceComponent: IrisCaliper {
                remaining: root.reading.left
                percent: root.lead ? Quota.percentLeft(root.lead.quota.usedPercent) : ""
                context: basis.text
                scope: scopeLabel.text
                resetNote: note.text
            }
        }
        ColumnLayout {
            id: featureData
            visible: !feature.calibrated
            anchors.centerIn: parent
            width: Math.max(0, feature.width - (root.insetLead ? 28 : 0))
            spacing: 3
            Caption {
                id: basis
                Layout.fillWidth: true
                text: root.reading.incomplete ? qsTr("Lowest known weekly balance") : qsTr("Lowest weekly balance")
            }
            GridLayout {
                Layout.fillWidth: true
                columns: featureData.width >= 280 ? 2 : 1
                rowSpacing: 0
                columnSpacing: 8
                StyledText {
                    id: scopeLabel
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    visible: !!root.lead
                    text: root.lead ? qsTr("%1 · %2").arg(Reports.scope(root.lead)).arg(Reports.period(root.lead)) : ""
                    wrapMode: Text.Wrap
                    font.weight: Font.DemiBold
                    Accessible.ignored: true
                }
                StyledText {
                    id: balance
                    Layout.fillWidth: !root.lead
                    wrapMode: Text.Wrap
                    text: root.lead ? root.amount(root.lead) : qsTr("No current reading")
                    font.weight: Font.DemiBold
                    font.pointSize: root.lead ? Config.appearance.font.size.large : Config.appearance.font.size.smaller
                    color: root.lead && root.reading.left <= 10 ? root.lowText : Colours.palette.m3onSurface
                    Accessible.ignored: true
                }
            }
            Rail {
                major: true
                Layout.fillWidth: true
                remaining: root.reading.left
            }
            Caption {
                id: note
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.lead ? [root.reset(root.lead, false), root.observed(root.lead.provider), root.pending(root.lead) ? qsTr("Refreshing…") : ""].filter(Boolean).join("   ·   ") : ""
            }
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
                visible: !root.insetLead || group.index > 0
                implicitHeight: 1
                color: root.insetLead ? Qt.alpha(Colours.palette.m3outlineVariant, 0.5) : Colours.palette.m3outlineVariant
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
                            color: row.current && row.modelData.quota.usedPercent >= 90 ? root.lowText : Colours.palette.m3onSurface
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
