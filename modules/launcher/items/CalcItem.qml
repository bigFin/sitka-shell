import qs.components
import qs.services
import "../../../config"
import Sitka
import Quickshell
import QtQuick
import QtQuick.Layouts
import "../../utilities/glassInk.mjs" as GlassInk

Item {
    id: root

    required property var list
    property bool glassSurface: list?.glassSurface ?? false
    readonly property var glassInk: GlassInk.exposedInk(glassSurface, Colours.light)
    readonly property var exposedInk: backing.selected || backing.containsMouse || backing.pressed ? null : glassInk
    readonly property string math: list.search.text.slice(`${Config.launcher.actionPrefix}calc `.length)

    function onClicked(): void {
        Quickshell.execDetached(["wl-copy", Qalculator.eval(math, false)]);
        root.list.visibilities.launcher = false;
    }

    implicitHeight: Config.launcher.sizes.itemHeight

    anchors.left: parent?.left
    anchors.right: parent?.right

    ResultStateLayer {
        id: backing
        selected: root.ListView.isCurrentItem
        radius: Config.appearance.rounding.full

        function onClicked(): void {
            root.onClicked();
        }
    }

    RowLayout {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Config.appearance.padding.larger

        spacing: Config.appearance.spacing.normal

        MaterialIcon {
            text: "function"
            color: root.exposedInk?.primary ?? Colours.palette.m3onSurface
            font.pointSize: Config.appearance.font.size.extraLarge
            Layout.alignment: Qt.AlignVCenter
        }

        StyledText {
            id: result

            color: {
                if (text.includes("error: ") || text.includes("warning: "))
                    return Colours.palette.m3error;
                if (!root.math)
                    return root.exposedInk?.secondary ?? Colours.palette.m3onSurfaceVariant;
                return root.exposedInk?.primary ?? Colours.palette.m3onSurface;
            }

            text: root.math.length > 0 ? Qalculator.eval(root.math) : qsTr("Type an expression to calculate")
            elide: Text.ElideLeft

            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
        }

        StyledRect {
            dithered: !Colours.instrumentTop
            color: Colours.palette.m3tertiary
            radius: Config.appearance.rounding.normal
            clip: true

            implicitWidth: (stateLayer.containsMouse ? label.implicitWidth + label.anchors.rightMargin : 0) + icon.implicitWidth + Config.appearance.padding.normal * 2
            implicitHeight: Math.max(label.implicitHeight, icon.implicitHeight) + Config.appearance.padding.small * 2

            Layout.alignment: Qt.AlignVCenter

            StateLayer {
                id: stateLayer
                dithered: !Colours.instrumentTop

                color: Colours.palette.m3onTertiary

                function onClicked(): void {
                    Quickshell.execDetached(["app2unit", "--", ...Config.general.apps.terminal, "fish", "-C", `exec qalc -i '${root.math}'`]);
                    root.list.visibilities.launcher = false;
                }
            }

            StyledText {
                id: label

                anchors.verticalCenter: parent.verticalCenter
                anchors.right: icon.left
                anchors.rightMargin: Config.appearance.spacing.small

                text: qsTr("Open in calculator")
                color: Colours.palette.m3onTertiary
                font.pointSize: Config.appearance.font.size.normal

                opacity: stateLayer.containsMouse ? 1 : 0

                Behavior on opacity {
                    Anim {}
                }
            }

            MaterialIcon {
                id: icon

                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: Config.appearance.padding.normal

                text: "open_in_new"
                color: Colours.palette.m3onTertiary
                font.pointSize: Config.appearance.font.size.large
            }

            Behavior on implicitWidth {
                Anim {
                    easing.bezierCurve: Config.appearance.anim.curves.emphasized
                }
            }
        }
    }
}
