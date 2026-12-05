import QtQuick
import QtQuick.Controls
import qs.services
import qs.components
import "../../../config"
import QtQuick.Layouts

ColumnLayout {
    id: root
    spacing: Config.appearance.padding.normal

    Component.onCompleted: {
        SysMonitorService.addRef(["metrics", "gpu"]);
    }
    Component.onDestruction: {
        SysMonitorService.removeRef(["metrics", "gpu"]);
    }

    function formatNetworkSpeed(bytesPerSec) {
        if (bytesPerSec < 1024)
            return bytesPerSec.toFixed(0) + " B/s";
        else if (bytesPerSec < 1024 * 1024)
            return (bytesPerSec / 1024).toFixed(1) + " KB/s";
        else if (bytesPerSec < 1024 * 1024 * 1024)
            return (bytesPerSec / (1024 * 1024)).toFixed(1) + " MB/s";
        else
            return (bytesPerSec / (1024 * 1024 * 1024)).toFixed(1) + " GB/s";
    }

    function formatDiskSpeed(bytesPerSec) {
        if (bytesPerSec < 1024 * 1024)
            return (bytesPerSec / 1024).toFixed(1) + " KB/s";
        else if (bytesPerSec < 1024 * 1024 * 1024)
            return (bytesPerSec / (1024 * 1024)).toFixed(1) + " MB/s";
        else
            return (bytesPerSec / (1024 * 1024 * 1024)).toFixed(1) + " GB/s";
    }

    // CPU Section
    StyledRect {
        Layout.alignment: Qt.AlignTop
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 320
        radius: Config.appearance.rounding.small
        color: Colours.tPalette.m3surfaceContainer

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Config.appearance.padding.normal
            spacing: Config.appearance.padding.large

            // TextEdit {
            //     text: "GPUS:\n" + JSON.stringify(SysMonitorService.gpus, null, 2)
            //     color: "white"
            //     font.family: "monospace"
            //     font.pointSize: 10
            //     readOnly: true
            //     selectByMouse: true
            //     wrapMode: TextEdit.Wrap
            //     width: parent.width
            // }

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 32
                spacing: Config.appearance.padding.normal

                StyledText {
                    text: "   CPU"
                    font.family: Config.appearance.font.family.mono
                    font.pointSize: Config.appearance.font.size.large
                    font.weight: Font.Bold
                    color: Colours.palette.m3onSurface
                    Layout.alignment: Qt.AlignVCenter
                }

                InfoBadge {
                    text: SysMonitorService.totalCpuUsage.toFixed(1) + "%"
                    badgeColor: Colours.palette.info
                    fontSize: Config.appearance.font.size.small
                    fontWeight: Font.Bold
                }

                InfoBadge {
                    text: SysMonitorService.cpuTemperature + "°C"
                    badgeColor: Colours.palette.warning
                    fontSize: Config.appearance.font.size.small
                    fontWeight: Font.Bold
                }

                Item {
                    Layout.fillWidth: true
                }

                InfoBadge {
                    implicitWidth: 110
                    text: SysMonitorService.cpuCount + " cores"
                    badgeColor: Colours.palette.success
                    fontSize: Config.appearance.font.size.small
                    fontWeight: Font.Bold
                    Layout.alignment: Qt.AlignVCenter
                }
            }

            ScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                ScrollBar.vertical.policy: ScrollBar.AsNeeded
                // TODO FIX
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                GridLayout {
                    columns: 2
                    Layout.fillHeight: true
                    width: parent.parent.width
                    rowSpacing: 6
                    columnSpacing: 6

                    Repeater {
                        model: SysMonitorService.perCoreCpuUsage

                        RowLayout {
                            id: individualCpuUsage
                            required property var modelData
                            required property var index

                            Layout.fillWidth: true
                            Layout.preferredHeight: 20
                            Layout.preferredWidth: parent.parent.width
                            spacing: Config.appearance.padding.small

                            InfoBadge {
                                text: individualCpuUsage.index
                                badgeColor: Colours.palette.m3onSurfaceVariant
                                fontSize: Config.appearance.font.size.small

                                implicitWidth: 50
                                implicitHeight: 20
                            }

                            StyledRect {
                                id: rectangul
                                Layout.fillWidth: true
                                Layout.preferredHeight: 6
                                Layout.preferredWidth: 60
                                radius: 0
                                color: Colours.tPalette.m3surfaceContainerLowest
                                Layout.alignment: Qt.AlignVCenter

                                StyledRect {
                                    width: parent.width * Math.min(1, individualCpuUsage.modelData / 100)
                                    height: parent.height
                                    radius: parent.radius
                                    color: {
                                        const usage = individualCpuUsage.modelData;
                                        if (usage > 80)
                                            return Colours.palette.error;
                                        if (usage > 60)
                                            return Colours.palette.warning;
                                        return Colours.palette.m3primary;
                                    }

                                    Behavior on width {
                                        NumberAnimation {
                                            //HAX
                                            from: rectangul.width * Math.min(1, SysMonitorService.perCoreCpuUsagePrev[individualCpuUsage.index] / 100)
                                            duration: Config.appearance.anim.durations.normal
                                        }
                                    }
                                }
                            }

                            InfoBadge {
                                text: individualCpuUsage.modelData ? individualCpuUsage.modelData.toFixed(0) + "%" : "0%"
                                badgeColor: Colours.palette.m3onSurface
                                fontSize: Config.appearance.font.size.small
                                fontWeight: Font.Medium

                                implicitWidth: 50
                                implicitHeight: 20
                            }
                        }
                    }
                }
            }
        }
    }

    // GPU Section
    // GPU Section (Multi-GPU Support)
    ColumnLayout {
        spacing: Config.appearance.padding.normal

        Repeater {
            model: SysMonitorService.gpus || []

            StyledRect {
                id: videocard
                Layout.alignment: Qt.AlignTop
                Layout.fillWidth: true
                Layout.preferredHeight: 120
                radius: Config.appearance.rounding.small
                color: Colours.tPalette.m3surfaceContainer
                required property var modelData
                property var gpu: modelData

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Config.appearance.padding.normal
                    spacing: 0

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Config.appearance.padding.normal

                        StyledText {
                            text: " 󰾲  GPU"
                            font.family: Config.appearance.font.family.mono
                            font.pointSize: Config.appearance.font.size.large
                            font.weight: Font.Bold
                            color: Colours.palette.m3onSurface
                            Layout.alignment: Qt.AlignVCenter
                        }

                        InfoBadge {
                            text: videocard.gpu.usage !== undefined ? videocard.gpu.usage.toFixed(1) + "%" : "N/A"
                            badgeColor: Colours.palette.info
                            fontSize: Config.appearance.font.size.small
                            fontWeight: Font.Bold
                        }

                        InfoBadge {
                            text: videocard.gpu.temperature !== undefined ? videocard.gpu.temperature + "°C" : "N/A"
                            badgeColor: Colours.palette.warning
                            fontSize: Config.appearance.font.size.small
                            fontWeight: Font.Bold
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        InfoBadge {
                            text: videocard.gpu.name ? videocard.gpu.name : "Unknown"
                            badgeColor: Colours.palette.success
                            implicitWidth: 340
                            fontSize: Config.appearance.font.size.small
                            fontWeight: Font.Bold
                            Layout.alignment: Qt.AlignVCenter
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Config.appearance.padding.normal

                        InfoBadge {
                            implicitWidth: 165
                            text: (videocard.gpu.memoryTotal) ? (videocard.gpu.memoryUsed / 1024).toFixed(0) + " GB / " + (videocard.gpu.memoryTotal / 1024).toFixed(0) + " GB" : "N/A"
                            badgeColor: Colours.palette.m3primary
                            fontSize: Config.appearance.font.size.small
                            fontWeight: Font.Bold
                        }

                        AnimatedBar {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 16
                            radius: 0
                            value: (videocard.gpu.memoryTotal > 0) ? (videocard.gpu.memoryUsed / videocard.gpu.memoryTotal) : 0
                            barColor: {
                                const usage = videocard.gpu.memoryTotal > 0 ? (videocard.gpu.memoryUsed / videocard.gpu.memoryTotal) : 0;
                                if (usage > 0.9)
                                    return Colours.palette.error;
                                if (usage > 0.7)
                                    return Colours.palette.warning;
                                return Colours.palette.m3primary;
                            }
                            backgroundColor: Colours.tPalette.m3surfaceContainerHigh
                            animationDuration: Config.appearance.anim.durations.normal
                        }
                    }
                }
            }
        }
    }

    // Memory & Swap Section
    StyledRect {
        Layout.alignment: Qt.AlignTop
        Layout.fillWidth: true
        Layout.preferredHeight: 120
        radius: Config.appearance.rounding.small
        color: Colours.tPalette.m3surfaceContainer

        RowLayout {
            anchors.fill: parent
            anchors.margins: Config.appearance.padding.normal
            spacing: 0

            // Memory
            RowLayout {
                ColumnLayout {
                    Layout.alignment: Qt.AlignLeft
                    spacing: Config.appearance.padding.large

                    RowLayout {
                        spacing: Config.appearance.padding.normal

                        StyledText {
                            text: "   MEMORY"
                            font.family: Config.appearance.font.family.mono
                            font.pointSize: Config.appearance.font.size.large
                            font.weight: Font.Bold
                            color: Colours.palette.m3onSurface
                        }

                        InfoBadge {
                            text: SysMonitorService.totalMemoryKB > 0 ? ((SysMonitorService.usedMemoryKB / SysMonitorService.totalMemoryKB) * 100).toFixed(1) + "%" : "Null"
                            badgeColor: Colours.palette.info
                            fontSize: Config.appearance.font.size.small
                            fontWeight: Font.Bold
                        }
                    }
                    RowLayout {
                        InfoBadge {
                            implicitWidth: 165
                            implicitHeight: 24
                            text: SysMonitorService.formatSystemMemory(SysMonitorService.usedMemoryKB) + " / " + SysMonitorService.formatSystemMemory(SysMonitorService.totalMemoryKB)
                            badgeColor: Colours.palette.m3tertiary
                            fontSize: Config.appearance.font.size.small
                            fontWeight: Font.Black
                        }
                        AnimatedBar {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 16
                            radius: Config.appearance.rounding.small
                            value: SysMonitorService.totalMemoryKB > 0 ? (SysMonitorService.usedMemoryKB / SysMonitorService.totalMemoryKB) : 0
                            barColor: {
                                const usage = SysMonitorService.totalMemoryKB > 0 ? (SysMonitorService.usedMemoryKB / SysMonitorService.totalMemoryKB) : 0;
                                if (usage > 0.9)
                                    return Colours.palette.error;
                                if (usage > 0.7)
                                    return Colours.palette.warning;
                                return Colours.jade ? Colours.palette.m3primary : Colours.palette.m3tertiary;
                            }
                            backgroundColor: Colours.tPalette.m3surfaceContainerHigh
                            animationDuration: Config.appearance.anim.durations.normal
                        }
                    }
                }
            }

            // Swap
            RowLayout {
                ColumnLayout {
                    Layout.alignment: Qt.AlignRight
                    spacing: Config.appearance.padding.large

                    RowLayout {
                        Layout.alignment: Qt.AlignRight

                        InfoBadge {
                            text: SysMonitorService.totalSwapKB > 0 ? ((SysMonitorService.usedSwapKB / SysMonitorService.totalSwapKB) * 100).toFixed(1) + "%" : "Not available"
                            badgeColor: Colours.palette.info
                            fontSize: Config.appearance.font.size.small
                            fontWeight: Font.Bold
                        }

                        StyledText {
                            text: "SWAP 󰿡 "
                            font.family: Config.appearance.font.family.mono
                            font.pointSize: Config.appearance.font.size.large
                            font.weight: Font.Bold
                            color: Colours.palette.m3onSurface
                        }
                    }

                    RowLayout {
                        AnimatedBar {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 16
                            radius: Config.appearance.rounding.small
                            value: SysMonitorService.totalSwapKB > 0 ? (SysMonitorService.usedSwapKB / SysMonitorService.totalSwapKB) : 0
                            barColor: {
                                if (!SysMonitorService.totalSwapKB)
                                    return Qt.rgba(Colours.palette.m3onSurface.r, Colours.palette.m3onSurface.g, Colours.palette.m3onSurface.b, 0.3);
                                const usage = SysMonitorService.usedSwapKB / SysMonitorService.totalSwapKB;
                                if (usage > 0.9)
                                    return Colours.palette.error;
                                if (usage > 0.7)
                                    return Colours.palette.warning;
                                return Colours.palette.m3tertiary;
                            }
                            backgroundColor: Colours.tPalette.m3surfaceContainerHigh
                            animationDuration: Config.appearance.anim.durations.normal
                        }

                        InfoBadge {
                            implicitWidth: 165
                            implicitHeight: 24
                            text: SysMonitorService.totalSwapKB > 0 ? SysMonitorService.formatSystemMemory(SysMonitorService.usedSwapKB) + " / " + SysMonitorService.formatSystemMemory(SysMonitorService.totalSwapKB) : "No swap configured"
                            badgeColor: Colours.palette.m3tertiary
                            fontSize: Config.appearance.font.size.small
                            fontWeight: Font.Black
                        }
                    }
                }
            }
        }
    }

    // Network & Disk Section
    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 80
        spacing: Config.appearance.padding.normal

        // Network
        StyledRect {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.preferredHeight: 80
            radius: Config.appearance.rounding.small
            color: Colours.tPalette.m3surfaceContainer

            RowLayout {
                anchors.fill: parent

                StyledText {
                    text: "  NETWORK"
                    font.family: Config.appearance.font.family.mono
                    font.pointSize: Config.appearance.font.size.large
                    font.weight: Font.Bold
                    color: Colours.palette.m3onSurface
                    Layout.alignment: Qt.AlignHCenter
                }

                ColumnLayout {
                    spacing: Config.appearance.padding.small
                    Layout.alignment: Qt.AlignHCenter

                    RowLayout {
                        spacing: Config.appearance.padding.small

                        StyledText {
                            text: "↑"
                            font.pointSize: Config.appearance.font.size.small
                            font.family: Config.appearance.font.family.mono
                            font.weight: Font.Black
                            color: Colours.palette.info
                        }
                        InfoBadge {
                            implicitWidth: 120
                            text: SysMonitorService.networkTxRate > 0 ? root.formatNetworkSpeed(SysMonitorService.networkTxRate) : "0 B/s"
                            badgeColor: Colours.palette.info
                            fontSize: Config.appearance.font.size.small
                            fontWeight: Font.Bold
                        }
                    }

                    RowLayout {
                        spacing: Config.appearance.padding.small

                        StyledText {
                            text: "↓"
                            font.pointSize: Config.appearance.font.size.small
                            font.family: Config.appearance.font.family.mono
                            font.weight: Font.Black
                            color: Colours.palette.success
                        }
                        InfoBadge {
                            implicitWidth: 120
                            text: SysMonitorService.networkRxRate > 0 ? root.formatNetworkSpeed(SysMonitorService.networkRxRate) : "0 B/s"
                            badgeColor: Colours.palette.success
                            fontSize: Config.appearance.font.size.small
                            fontWeight: Font.Bold
                        }
                    }
                }
            }
        }

        // Disk
        StyledRect {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.preferredHeight: 80
            radius: Config.appearance.rounding.small
            color: Colours.tPalette.m3surfaceContainer

            RowLayout {
                anchors.fill: parent

                StyledText {
                    text: "  DISK"
                    font.family: Config.appearance.font.family.mono
                    font.pointSize: Config.appearance.font.size.large
                    font.weight: Font.Bold
                    color: Colours.palette.m3onSurface
                    Layout.alignment: Qt.AlignHCenter
                }

                ColumnLayout {
                    spacing: Config.appearance.padding.small
                    Layout.alignment: Qt.AlignHCenter
                    RowLayout {
                        spacing: Config.appearance.padding.small

                        StyledText {
                            text: "W"
                            font.pointSize: Config.appearance.font.size.small
                            font.family: Config.appearance.font.family.mono
                            font.weight: Font.Black
                            color: Colours.palette.info
                        }

                        InfoBadge {
                            implicitWidth: 120
                            text: root.formatDiskSpeed(SysMonitorService.diskWriteRate)
                            badgeColor: Colours.palette.info
                            fontSize: Config.appearance.font.size.small
                            fontWeight: Font.Bold
                        }
                    }

                    RowLayout {
                        spacing: Config.appearance.padding.small

                        StyledText {
                            text: "R"
                            font.pointSize: Config.appearance.font.size.small
                            font.family: Config.appearance.font.family.mono
                            font.weight: Font.Black
                            color: Colours.palette.success
                        }
                        InfoBadge {
                            implicitWidth: 120
                            text: root.formatDiskSpeed(SysMonitorService.diskReadRate)
                            badgeColor: Colours.palette.success
                            fontSize: Config.appearance.font.size.small
                            fontWeight: Font.Bold
                        }
                    }
                }
            }
        }
    }

    component InfoBadge: StyledRect {
        id: badge
        property string text: ""
        property color badgeColor: "#e0e0e0"
        property int fontSize: 12
        property int fontWeight: Font.Bold
        // property real radius: 8
        property string fontFamily: Config.appearance.font.family.mono
        implicitWidth: 80
        implicitHeight: 24
        // radius: radius
        radius: Config.appearance.rounding.small
        color: Qt.rgba(badgeColor.r, badgeColor.g, badgeColor.b, 0.12)

        StyledText {
            anchors.centerIn: parent
            text: badge.text
            font.pointSize: badge.fontSize
            font.weight: badge.fontWeight
            color: badge.badgeColor
            font.family: badge.fontFamily
        }
    }

    component AnimatedBar: StyledRect {
        id: bar
        property real value: 0.0        // Value between 0 and 1
        property color barColor: "blue"
        property color backgroundColor: "#e0e0e0"
        // property real radius: 8
        property int animationDuration: 300

        implicitWidth: 120
        implicitHeight: 16
        color: backgroundColor

        StyledRect {
            id: fillBar
            width: bar.width * Math.min(1, Math.max(0, bar.value))
            height: bar.height
            radius: bar.radius
            color: bar.barColor

            Behavior on width {
                NumberAnimation {
                    duration: bar.animationDuration
                }
            }
        }
    }
}
