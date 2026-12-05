import QtQuick
import qs.components
import qs.services
import "../../config"
import "../../utils/scripts/quotaReadings.js" as Quota

QuotaIcon {
    required property bool selected
    property bool geminiOnly: false
    readonly property var windows: {
        if (!visible) return [];
        const settings = Config.services.agentUsage;
        const rows = Quota.windows(settings, AgentUsage.providers);
        if (!geminiOnly || !settings.showAntigravity) return rows;
        // Narrow side-by-side fallback must not promote a drawer-only AG bucket.
        return rows.filter(r => r.provider !== "antigravity").concat(Quota.geminiWeek(rows)
            ?? {provider:"antigravity", title:Quota.geminiTitle, weekly:true});
    }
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
