pragma ComponentBehavior: Bound

import qs.components
import "../../config"
import Quickshell
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import qs.components.widgets
import qs.services

Item {
    id: root

    required property PersistentProperties visibilities
    required property PersistentProperties state
    required property bool expanded
    required property bool passiveTopFlash
    required property bool pinned
    required property int usageTab
    required property real availableWidth
    required property real availableHeight
    function scrollUsage(key: int): bool { return usage.item?.scrollKey(key) ?? false; }
    signal pinRequested()
    // Keep the drag grip off the footer controls.
    readonly property real windowActionsInset: viewWrapper.anchors.margins + styledRadialButton.Layout.rightMargin + windowActions.width
    readonly property real nonAnimWidth: view.implicitWidth + viewWrapper.anchors.margins * 2

    implicitWidth: nonAnimWidth
    implicitHeight: tabs.implicitHeight + tabs.anchors.topMargin + column.implicitHeight + viewWrapper.anchors.margins * 2

    // Mirror the bar's relief at the contact edge. Grain ends with the
    // selector rail: the instruments below are printed on a quiet face.
    StyledRect {
        visible: Colours.sunTopDrawer && root.expanded && !Colours.jade
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: tabs.bottom
        enableFillets: false
        color: Colours.tPalette.m3surface
        ditherRelief: -0.35
    }

    Tabs {
        id: tabs

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: Config.appearance.padding.normal
        anchors.margins: Config.appearance.padding.large

        nonAnimWidth: root.nonAnimWidth - anchors.margins * 2
        state: root.state
    }

    ClippingRectangle {
        id: viewWrapper

        anchors.top: tabs.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Config.appearance.padding.large

        radius: Config.appearance.rounding.normal
        color: "transparent"

        ColumnLayout {
            id: column
            // anchors.fill: parent

            Flickable {
                id: view

                readonly property int currentIndex: Math.max(0, Math.min(root.state.currentTab, row.children.length - 1))
                readonly property Item currentItem: row.children[currentIndex]

                // anchors.fill: parent

                flickableDirection: Flickable.HorizontalFlick

                implicitWidth: currentItem.implicitWidth
                implicitHeight: currentItem.implicitHeight

                contentX: currentItem.x
                contentWidth: row.implicitWidth
                contentHeight: row.implicitHeight

                onContentXChanged: {
                    if (!moving)
                        return;

                    const x = contentX - currentItem.x;
                    if (x > currentItem.implicitWidth / 2)
                        root.state.currentTab = Math.min(root.state.currentTab + 1, tabs.count - 1);
                    else if (x < -currentItem.implicitWidth / 2)
                        root.state.currentTab = Math.max(root.state.currentTab - 1, 0);
                }

                onDragEnded: {
                    const x = contentX - currentItem.x;
                    if (x > currentItem.implicitWidth / 10)
                        root.state.currentTab = Math.min(root.state.currentTab + 1, tabs.count - 1);
                    else if (x < -currentItem.implicitWidth / 10)
                        root.state.currentTab = Math.max(root.state.currentTab - 1, 0);
                    else
                        contentX = Qt.binding(() => currentItem.x);
                }


                RowLayout {
                    id: row

                    Pane {
                        sourceComponent: Dash {
                            visibilities: root.visibilities
                            state: root.state
                            systemUsageActive: root.expanded && root.state.currentTab === 0
                        }
                    }

                    Pane {
                        sourceComponent: Media {
                            active: root.expanded && root.state.currentTab === 1
                            visibilities: root.visibilities
                        }
                    }

                    Pane {
                        sourceComponent: Performance {
                            active: root.expanded && root.state.currentTab === 2
                        }
                    }

                    Pane {
                        sourceComponent: NiriThing {}
                    }

                    Pane {
                        id: usage
                        sourceComponent: CodingUsage {
                            active: root.expanded && root.state.currentTab === root.usageTab
                            availableWidth: root.availableWidth - 2 * viewWrapper.anchors.margins
                            availableHeight: root.availableHeight - tabs.implicitHeight - tabs.anchors.topMargin
                                - 2 * viewWrapper.anchors.margins - 2 * column.spacing - separator.Layout.topMargin
                                - separator.implicitHeight - styledRadialButton.Layout.topMargin - styledRadialButton.implicitHeight
                        }
                    }
                }

                Behavior on contentX {
                    enabled: root.expanded
                    Anim {}
                }
            }

            StyledRect {
                id: separator

                Layout.topMargin: Config.appearance.spacing.normal
                Layout.alignment: Qt.AlignHCenter
                Layout.fillWidth: true

                implicitHeight: 1
                color: Colours.palette.m3outlineVariant
            }

            RowLayout {
                id: styledRadialButton
                Layout.alignment: Qt.AlignLeft
                Layout.topMargin: Config.appearance.spacing.small
                Layout.leftMargin: Config.appearance.spacing.small
                Layout.rightMargin: Config.appearance.spacing.small

                ActiveWindow {
                    //TODO Add a way to mitigate overflow, I implemented a solution in dashboard/ActiveWindow but it's meh.
                    id: activeWindow
                    paperInk: Colours.jade && root.passiveTopFlash
                    Layout.fillWidth: true
                }

                Item {
                    Layout.fillWidth: true
                }

                WindowDecorations {
                    id: windowActions
                    maximizeReplacement: root.expanded && Config.bar.layout === "top" ? dashboardPin : null
                }
            }
        }
    }

    Component {
        id: dashboardPin

        Controls.Button {
            id: pin

            padding: 0
            implicitWidth: Config.appearance.font.size.normal
            implicitHeight: implicitWidth
            hoverEnabled: true
            focusPolicy: Qt.StrongFocus
            Accessible.name: qsTr("Keep dashboard open")
            checkable: true
            checked: root.pinned
            Controls.ToolTip.text: qsTr("Keep dashboard open")
            Controls.ToolTip.delay: 400
            Controls.ToolTip.visible: hovered
            onClicked: root.pinRequested()

            contentItem: Item {
                MaterialIcon {
                    anchors.centerIn: parent
                    text: "push_pin"
                    font.pointSize: Config.appearance.font.size.small
                    color: root.pinned ? Colours.palette.m3onPrimary : Colours.palette.m3onSecondaryContainer
                    opacity: root.pinned || pin.hovered || pin.visualFocus ? 1 : 0
                }
            }

            background: StyledRect {
                radius: Config.appearance.rounding.normal
                color: root.pinned ? Colours.interactionInk : Colours.palette.m3secondaryContainer
                border.width: pin.visualFocus ? 1 : 0
                border.color: root.pinned ? Colours.palette.m3onPrimary : Colours.interactionInk
            }
        }
    }

    Behavior on implicitWidth {
        enabled: root.expanded
        Anim {
            duration: Config.appearance.anim.durations.large
            easing.bezierCurve: Config.appearance.anim.curves.emphasized
        }
    }

    Behavior on implicitHeight {
        enabled: root.expanded
        Anim {
            duration: Config.appearance.anim.durations.large
            easing.bezierCurve: Config.appearance.anim.curves.emphasized
        }
    }

    component Pane: Loader {
        Layout.alignment: Qt.AlignTop
        // Keeping panes loaded avoids race conditions during incubation destruction
        active: true
    }
}
