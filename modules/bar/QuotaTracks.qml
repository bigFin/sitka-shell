pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.utils
import "../../config"
import "../../utils/scripts/quotaReadings.js" as Quota

Item {
    id: root
    required property bool selected
    required property var slots
    required property int hiddenCount
    required property bool withReset
    required property font labelFont
    // Only fixed filenames under a local config root; never interpret a configured URL.
    readonly property string logoBase: Paths.config.startsWith("/") && !Paths.config.startsWith("//")
        ? "file://" + Paths.config.split("/").map(encodeURIComponent).join("/") + "/quota-logos/" : ""
    readonly property double minuteMs: Math.floor(Time.date.getTime() / 60000) * 60000
    property var shelfInk: null
    readonly property color ink: selected ? Colours.palette.m3onPrimary : shelfInk?.primary ?? Colours.palette.m3onSurface
    readonly property color fillInk: selected ? ink : Colours.palette.m3primary
    readonly property color secondaryInk: selected ? ink : shelfInk?.secondary ?? Colours.palette.m3onSurfaceVariant

    function reading(s) {
        const row = s.row;
        if (row && Quota.current(row, AgentUsage, Time)) return {left:100-row.quota.usedPercent, text:Quota.balance(row.quota.usedPercent)};
        const provider = s.provider;
        return {left:-1, text:AgentUsage[provider+"Loading"] && !AgentUsage[provider+"Error"] ? qsTr("Loading") : qsTr("Unavailable")};
    }
    readonly property string description: [qsTr("Usage limits"), ...slots.map(s => s.title + ": " + reading(s).text), hiddenCount ? qsTr("%1 more in details").arg(hiddenCount) : ""].filter(Boolean).join(" · ")
    readonly property string resetDetails: slots.map(s => {
        if (reading(s).left < 0) return s.title + ": " + qsTr("Reset unavailable");
        const q = s.row.quota;
        return s.title + ": " + (q.resetsAt > 0 ? qsTr("Resets %1").arg(new Date(q.resetsAt).toLocaleString(Qt.locale(), Locale.ShortFormat)) : q.resetText || qsTr("Reset unavailable"));
    }).join("\n")

    Accessible.ignored: true
    Row {
        x: 6; height: parent.height; spacing: Quota.cellGap
        Repeater {
            model: root.slots.length
            delegate: weeklyTrack
        }
    }
    Component {
        id: weeklyTrack
        Item {
            id: rowMark
            required property int index
            readonly property var slot: root.slots[index]
            readonly property var value: root.reading(slot)
            objectName: "quotaTrack" + index
            width: Quota.cellWidth(root.withReset)
            // Match LoadReadings' caption + 4 px instrument and bottom baseline.
            height: caption.implicitHeight + 4
            anchors.verticalCenter: parent.verticalCenter
            Image {
                id: die
                width: Quota.logoSize; height: width; anchors.verticalCenter: caption.verticalCenter
                source: root.logoBase ? root.logoBase + rowMark.slot.provider + ".png" : ""
                fillMode: Image.PreserveAspectFit
                mipmap: true
                visible: status === Image.Ready; Accessible.ignored: true
            }
            Text {
                visible: !die.visible; anchors.verticalCenter: caption.verticalCenter
                font.pixelSize: 10; font.weight: Font.DemiBold; color: root.ink
                text: ({codex:"Cd",claude:"Cl",antigravity:"A"})[rowMark.slot.provider]
                Accessible.ignored: true
            }
            Text {
                id: caption
                x: die.width + 4
                font: root.labelFont
                renderType: Text.NativeRendering
                color: root.ink
                readonly property real percentLeft: rowMark.value.left
                text: percentLeft < 0 ? (rowMark.value.text === qsTr("Unavailable") ? "—" : rowMark.value.text === qsTr("Loading") ? "…" : rowMark.value.text)
                    : Quota.percentLeft(rowMark.slot.row.quota.usedPercent)
                Accessible.ignored: true
            }
            Text {
                visible: root.withReset; anchors.right: parent.right; anchors.baseline: caption.baseline
                text: rowMark.value.left < 0 ? "—" : Quota.resetToken(rowMark.slot.row.quota, AgentUsage[rowMark.slot.provider + "UpdatedMs"], root.minuteMs)
                font.family: root.labelFont.family; font.pixelSize: 11
                color: root.secondaryInk; renderType: Text.NativeRendering; Accessible.ignored: true
            }
            Rectangle {
                width: parent.width; height: 2; anchors.bottom: parent.bottom
                visible: caption.percentLeft >= 0
                // Keep the used span below both signal inks even on the hover face.
                color: Colours.jade && !root.selected ? Colours.palette.m3secondaryContainer : Qt.alpha(root.ink, 0.14)
                Rectangle {
                    id: charge
                    height: parent.height
                    width: caption.percentLeft <= 0 ? 0 : caption.percentLeft >= 100 ? parent.width
                        : Math.max(1, Math.min(parent.width - 1, Math.round(parent.width * caption.percentLeft / 100)))
                    color: caption.percentLeft <= 10 && !root.selected ? Colours.quotaWarning : root.fillInk
                    Rectangle {
                        visible: caption.percentLeft > 0 && caption.percentLeft <= 10
                        anchors.bottom: parent.top; anchors.right: parent.right
                        width: 1; height: 2; color: charge.color
                    }
                }
            }
        }
    }

    Text {
        anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter
        visible: root.hiddenCount > 0
        text: "+"+root.hiddenCount
        font.family: root.labelFont.family; font.pixelSize: 12
        renderType: Text.NativeRendering; color: root.secondaryInk
        Accessible.ignored: true
    }
}
