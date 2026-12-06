pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.services
import "../../config"
import Quickshell
import Quickshell.Widgets
import QtQuick
import QtQuick.Controls

Item {
    id: root

    required property real nonAnimWidth
    required property PersistentProperties state
    readonly property alias count: bar.count

    implicitHeight: bar.implicitHeight + indicator.implicitHeight + indicator.anchors.topMargin + separator.implicitHeight

    TabBar {
        id: bar

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top

        currentIndex: Math.max(0, Math.min(root.state.currentTab, bar.count - 1))
        background: null

        onCurrentIndexChanged: root.state.currentTab = currentIndex

        Tab {
            iconName: "dashboard"
            text: qsTr("Dashboard")
        }

        Tab {
            iconName: "queue_music"
            text: qsTr("Media")
        }

        Tab {
            iconName: "speed"
            text: qsTr("Performance")
        }

        Tab {
            iconName: "workspaces"
            text: qsTr("Niri")
        }

        Tab {
            iconName: "code"
            text: qsTr("Usage")
        }
    }

    Item {
        id: indicator

        anchors.top: bar.bottom
        anchors.topMargin: Config.dashboard.sizes.tabIndicatorSpacing

        implicitWidth: bar.currentItem.implicitWidth
        implicitHeight: Config.dashboard.sizes.tabIndicatorHeight

        x: {
            const tab = bar.currentItem;
            if (Colours.sunTopDrawer)
                return tab.x + (tab.width - implicitWidth) / 2;
            const width = (root.nonAnimWidth - bar.spacing * (bar.count - 1)) / bar.count;
            return width * tab.TabBar.index + (width - tab.implicitWidth) / 2;
        }

        clip: true

        StyledRect {
            visible: !Colours.roseVellumActive || !Colours.sunTopDrawer
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            implicitHeight: parent.implicitHeight * 2

            color: Colours.interactionInk
            enableFillets: !Colours.sunTopDrawer && Config.appearance.enableFilletEffects
            radius: Colours.sunTopDrawer ? 0 : Config.appearance.rounding.full
            dithered: !Colours.sunTopDrawer
        }

        Behavior on x {
            Anim {}
        }

        Behavior on implicitWidth {
            Anim {}
        }
    }

    StyledRect {
        id: separator

        anchors.top: indicator.bottom
        anchors.left: parent.left
        anchors.right: parent.right

        implicitHeight: 1
        color: Colours.palette.m3outlineVariant
    }

    component Tab: TabButton {
        id: tab

        required property string iconName
        readonly property bool current: TabBar.tabBar.currentItem === this
        readonly property bool inkSelected: current && Colours.roseVellumActive && Colours.sunTopDrawer
        // Retain a stacked legend rather than eliding a tab at small widths.
        readonly property real legendWidth: icon.width + Config.appearance.spacing.small + label.width
        readonly property bool inlineLegend: Colours.sunTopDrawer && root.nonAnimWidth / bar.count >= legendWidth + 2 * padding

        background: null

        contentItem: CustomMouseArea {
            id: mouse

            implicitWidth: tab.inlineLegend ? tab.legendWidth : Math.max(icon.width, label.width)
            implicitHeight: tab.inlineLegend ? Math.max(24, icon.height, label.height) : icon.height + label.height

            cursorShape: Qt.PointingHandCursor

            onPressed: event => {
                root.state.currentTab = tab.TabBar.index;

                const stateY = stateWrapper.y;
                rippleAnim.x = event.x;
                rippleAnim.y = event.y - stateY;

                const dist = (ox, oy) => ox * ox + oy * oy;
                rippleAnim.radius = Math.sqrt(Math.max(dist(event.x, event.y + stateY), dist(event.x, stateWrapper.height - event.y), dist(width - event.x, event.y + stateY), dist(width - event.x, stateWrapper.height - event.y)));

                if (!Colours.sunTopDrawer) rippleAnim.restart();
            }

            function onWheel(event: WheelEvent): void {
                if (event.angleDelta.y < 0)
                    root.state.currentTab = Math.min(root.state.currentTab + 1, bar.count - 1);
                else if (event.angleDelta.y > 0)
                    root.state.currentTab = Math.max(root.state.currentTab - 1, 0);
            }

            SequentialAnimation {
                id: rippleAnim

                property real x
                property real y
                property real radius

                PropertyAction {
                    target: ripple
                    property: "x"
                    value: rippleAnim.x
                }
                PropertyAction {
                    target: ripple
                    property: "y"
                    value: rippleAnim.y
                }
                PropertyAction {
                    target: ripple
                    property: "opacity"
                    value: 0.08
                }
                Anim {
                    target: ripple
                    properties: "implicitWidth,implicitHeight"
                    from: 0
                    to: rippleAnim.radius * 2
                    duration: Config.appearance.anim.durations.normal
                    easing.bezierCurve: Config.appearance.anim.curves.standardDecel
                }
                Anim {
                    target: ripple
                    property: "opacity"
                    to: 0
                    duration: Config.appearance.anim.durations.normal
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Config.appearance.anim.curves.standard
                }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 1
                anchors.rightMargin: 1
                anchors.verticalCenter: parent.verticalCenter
                height: parent.height + Config.dashboard.sizes.tabIndicatorSpacing * 2 - 2
                visible: tab.inkSelected
                color: Colours.palette.m3primary

                Rectangle {
                    anchors.left: parent.left
                    width: 3; height: parent.height
                    color: Colours.keyRim
                }
            }

            ClippingRectangle {
                id: stateWrapper

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                implicitHeight: parent.height + Config.dashboard.sizes.tabIndicatorSpacing * 2

                color: "transparent"
                radius: Colours.sunTopDrawer ? 0 : Config.appearance.rounding.small

                StyledRect {
                    id: stateLayer

                    anchors.fill: parent

                    color: tab.inkSelected ? Colours.palette.m3onPrimary : tab.current ? Colours.interactionInk : Colours.palette.m3onSurface
                    // Keyboard focus has its own ink outline; don't wash out
                    // the small legends by adding a second focus fill.
                    enableFillets: !Colours.sunTopDrawer && Config.appearance.enableFilletEffects
                    dithered: !Colours.sunTopDrawer
                    opacity: Colours.sunTopDrawer ? (mouse.pressed ? 0.08 : tab.hovered ? 0.05 : 0)
                        : mouse.pressed ? 0.1 : tab.activeFocus ? 0.14 : tab.hovered ? 0.08 : 0

                    Behavior on opacity {
                        Anim {}
                    }
                }

                StyledRect {
                    id: ripple

                    radius: Config.appearance.rounding.full
                    color: tab.current ? Colours.interactionInk : Colours.palette.m3onSurface
                    opacity: 0

                    transform: Translate {
                        x: -ripple.width / 2
                        y: -ripple.height / 2
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2
                    visible: Colours.sunTopDrawer && tab.visualFocus
                    color: "transparent"
                    border.color: tab.inkSelected ? Colours.palette.m3onPrimary : Colours.jade ? Colours.interactionInk : Colours.palette.m3onSurface
                    border.width: 2
                }
            }

            MaterialIcon {
                id: icon

                anchors.horizontalCenter: parent.horizontalCenter
                anchors.horizontalCenterOffset: tab.inlineLegend ? (icon.width - tab.legendWidth) / 2 : 0
                anchors.bottom: tab.inlineLegend ? parent.bottom : label.top
                anchors.bottomMargin: tab.inlineLegend ? Math.round((mouse.height - height) / 2) : 0

                text: tab.iconName
                color: tab.inkSelected ? Colours.palette.m3onPrimary : tab.current ? Colours.interactionInk : Colours.palette.m3onSurfaceVariant
                fill: tab.current ? 1 : 0
                font.pointSize: Colours.sunTopDrawer ? Config.appearance.font.size.normal : Config.appearance.font.size.large

                Behavior on fill {
                    Anim {}
                }
            }

            StyledText {
                id: label

                anchors.horizontalCenter: parent.horizontalCenter
                anchors.horizontalCenterOffset: tab.inlineLegend ? (tab.legendWidth - label.width) / 2 : 0
                anchors.bottom: parent.bottom
                anchors.bottomMargin: tab.inlineLegend ? Math.round((mouse.height - height) / 2) : 0

                text: tab.text
                font.family: Colours.sunTopDrawer ? Config.appearance.font.family.mono : Config.appearance.font.family.sans
                font.pointSize: Colours.sunTopDrawer ? Config.appearance.font.size.extraSmall : Config.appearance.font.size.smaller
                font.bold: Colours.sunTopDrawer && tab.current
                // Spend the signal ink on the symbol and underline. The legend
                // stays readable even over the brightest hovered graphite grain.
                color: tab.inkSelected ? Colours.palette.m3onPrimary : tab.current ? (Colours.sunTopDrawer ? Colours.palette.m3onSurface : Colours.interactionInk) : Colours.palette.m3onSurfaceVariant
            }
        }
    }
}
