pragma ComponentBehavior: Bound

import qs.components
import qs.services
import "../../config"
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls

Flickable {
    id: root

    required property real availableWidth
    required property real availableHeight
    property bool active: false
    implicitWidth: Math.min(760, Math.max(0, availableWidth))
    implicitHeight: Math.min(body.implicitHeight, Math.max(0, availableHeight))
    contentWidth: width
    contentHeight: body.implicitHeight
    flickableDirection: Flickable.VerticalFlick
    boundsBehavior: Flickable.StopAtBounds
    clip: true
    Controls.ScrollBar.vertical: Controls.ScrollBar { id: scrollBar }
    onActiveChanged: if (!active) contentY = 0

    function scrollKey(key: int): bool {
        const delta = key === Qt.Key_PageDown ? height : key === Qt.Key_PageUp ? -height
            : key === Qt.Key_Down ? 32 : key === Qt.Key_Up ? -32 : 0;
        if (!delta || !active) return false;
        contentY = Math.max(0, Math.min(contentHeight - height, contentY + delta));
        return true;
    }

    Loader {
        active: root.active && root.visible && !!root.Window.window?.visible && details.enabledProviders
        sourceComponent: QtObject {
            Component.onCompleted: AgentUsage.openDetails()
            Component.onDestruction: AgentUsage.removeView()
        }
    }

    ColumnLayout {
        id: body
        width: Math.max(0, root.width - scrollBar.implicitWidth)
        spacing: Config.appearance.spacing.normal

        RowLayout {
            Layout.fillWidth: true
            StyledText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: qsTr("Coding agent usage")
                wrapMode: Text.Wrap
                Accessible.role: Accessible.Heading
                Accessible.name: text
                font.family: Colours.sunTopDrawer ? Config.appearance.font.family.mono : Config.appearance.font.family.sans
                font.pointSize: Colours.sunTopDrawer ? Config.appearance.font.size.larger : Config.appearance.font.size.extraLarge
                font.weight: Font.DemiBold
            }
            Controls.Button {
                id: refresh
                enabled: root.active && details.activeProviders && !AgentUsage.loading
                text: AgentUsage.loading ? qsTr("Refreshing…") : qsTr("Refresh")
                onClicked: AgentUsage.refresh()
                onActiveFocusChanged: if (activeFocus) root.contentY = 0
                contentItem: StyledText {
                    text: refresh.text
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: StyledRect {
                    color: Colours.tPalette.m3surfaceContainerHigh
                    radius: Config.appearance.rounding.small
                    border.width: refresh.visualFocus || refresh.hovered ? 1 : 0
                    border.color: Colours.palette.m3outline
                }
            }
        }
        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: AgentUsage.lastUpdatedMs > 0
                ? qsTr("Updated %1 · refreshes every minute while this tab is open").arg(Qt.formatTime(new Date(AgentUsage.lastUpdatedMs), Locale.ShortFormat))
                : qsTr("Waiting for provider data · refreshes while this tab is open")
            visible: details.activeProviders
            Accessible.name: text
            color: Colours.palette.m3onSurfaceVariant
            font.pointSize: Config.appearance.font.size.small
        }
        QuotaDetails { id: details; Layout.fillWidth: true }
        StyledText {
            Layout.fillWidth: true
            visible: !!details.settings.showAntigravityStatusLine
            text: qsTr("Antigravity updates only from an interactive status line.")
            wrapMode: Text.Wrap
            color: Colours.palette.m3onSurfaceVariant
        }
        Repeater {
            model: ["codex", "claude"]
            delegate: StyledText {
                required property string modelData
                readonly property string error: AgentUsage[modelData + "Error"]
                Layout.fillWidth: true
                visible: !!error
                text: qsTr("%1: %2").arg(({codex: "Codex", claude: "Claude"})[modelData]).arg(error)
                wrapMode: Text.Wrap
                Accessible.name: text
                color: Colours.palette.m3error
            }
        }
        Repeater {
            model: AgentUsage.providers.filter(q => q.plan).map(q => q.name + ": " + q.plan).filter((p, i, all) => all.indexOf(p) === i)
            delegate: StyledText {
                required property string modelData
                Layout.fillWidth: true
                text: qsTr("Plan · %1").arg(modelData)
                wrapMode: Text.Wrap
                Accessible.name: text
                color: Colours.palette.m3onSurfaceVariant
                font.pointSize: Config.appearance.font.size.small
            }
        }
    }
}
