import QtQuick
import qs.components
import qs.services
import "../../config"
import "../../utils/scripts/quotaReadings.js" as Quota

QuotaIcon {
    required property bool selected
    readonly property var windows: visible ? Quota.windows(Config.services.agentUsage, AgentUsage.providers, AgentUsage.antigravityQuota) : []
    readonly property var reading: visible ? Quota.summary(windows, AgentUsage, Time) : null
    readonly property string description: reading?.description ?? qsTr("Usage limits")
    readonly property string resetDetails: {
        const row = reading?.lowest, q = row?.quota;
        return row ? row.title + ": " + (q.resetsAt > 0 ? qsTr("Resets %1").arg(new Date(q.resetsAt).toLocaleString(Qt.locale(), Locale.ShortFormat)) : q.resetText || qsTr("Reset unavailable")) : "";
    }
    remaining: reading?.left ?? -1
    incomplete: reading?.incomplete ?? false
    keyed: true
    slots: width >= 70 ? 10 : 5
    gap: width >= 42 ? 2 : 1
    ink: selected ? Colours.palette.m3onPrimary : Colours.palette.m3primary
    wellInk: Colours.jade && !selected ? Colours.palette.m3secondaryContainer : Qt.alpha(ink, 0.24)
    warningInk: selected ? ink : Colours.quotaWarning
}
