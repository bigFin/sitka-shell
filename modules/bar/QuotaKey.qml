pragma ComponentBehavior: Bound

import qs.services
import "../../config"
import "../../utils/scripts/quotaReadings.js" as Quota
import "../../utils/scripts/quotaReports.js" as Reports
import QtQuick
import QtQuick.Controls as Controls

OptionalBarKey {
    id: root
    required property real expansionRoom
    required property int compactWidth
    required property font labelFont
    required property bool live
    objectName: "quotaKey"
    label: ""
    inlineInstrument: separate
    description: tracks.item?.description ?? mark.description
    readonly property bool separate: Config.bar.quotaDisplay === "side-by-side"
    readonly property var settings: Config.services.agentUsage
    readonly property int total: Number(settings.showCodex) + Number(settings.showClaude) + Number(Quota.antigravityEnabled(settings))
    readonly property int pair: Math.min(2, total)
    readonly property var weeklyInputs: separate ? Quota.windows(settings, AgentUsage.providers, AgentUsage.antigravityQuota) : []
    readonly property var reports: separate ? Reports.reportRows(weeklyInputs, settings, AgentUsage) : []
    // Use the same row objects for the named slots and the details projection.
    readonly property var namedSlots: {
        const list = [];
        function add(provider, title, matches) { list.push({provider, title, row:matches.length === 1 ? matches[0] : null}); }
        if (settings.showCodex) add("codex", qsTr("Codex weekly"), weeklyInputs.filter(r => r.title === qsTr("Codex weekly")));
        if (settings.showClaude) add("claude", qsTr("Claude weekly"), weeklyInputs.filter(r => r.provider === "claude" && r.weekly));
        if (Quota.antigravityEnabled(settings)) add("antigravity", Quota.geminiTitle(), weeklyInputs.filter(r => r.provider === "antigravity"));
        return list;
    }
    function hidden(n: int): int {
        return reports.length - namedSlots.slice(0, n).filter(s => s.row && reports.includes(s.row)).length;
    }
    FontMetrics { id: countMetrics; font.family: root.labelFont.family; font.pixelSize: 12 }
    // Measure each candidate bank independently of the active loader.
    function bank(n: int, reset: bool): int {
        const gutter = Math.max(24, Math.ceil(countMetrics.advanceWidth("+" + hidden(n))) + 2);
        return Quota.bankWidth(n, reset, gutter);
    }
    readonly property int minBank: bank(pair, false)
    readonly property int pairWithReset: bank(pair, true)
    readonly property int capacity: !separate || expansionRoom < minBank ? 0
        : expansionRoom >= bank(total, true) ? total : pair
    readonly property bool withReset: expansionRoom >= bank(capacity, true)
    width: capacity ? bank(capacity, withReset)
        : expansionRoom >= 108 ? 108 : expansionRoom >= 56 ? 56 : compactWidth
    Accessible.description: separate ? (tracks.item?.resetDetails ?? mark.resetDetails) : ""
    Controls.ToolTip.visible: containsMouse && !selected
    Controls.ToolTip.text: description + (Accessible.description ? "\n" + Accessible.description : "")
    Accessible.checkable: true
    Accessible.checked: selected

    Loader {
        active: root.visible && root.live
        sourceComponent: QtObject {
            Component.onCompleted: AgentUsage.addView()
            Component.onDestruction: AgentUsage.removeView()
        }
    }
    Loader {
        id: tracks
        active: root.visible && root.capacity > 0
        anchors.fill: parent
        sourceComponent: QuotaTracks {
            slots: root.namedSlots.slice(0, root.capacity)
            hiddenCount: root.hidden(root.capacity)
            labelFont: root.labelFont
            withReset: root.withReset
            selected: root.selected
            shelfInk: root.exposedInk
        }
    }
    QuotaKeyMark {
        id: mark
        visible: !root.capacity
        anchors.centerIn: parent
        width: root.width - (root.width <= root.compactWidth ? 6 : 12)
        selected: root.selected
    }
}
