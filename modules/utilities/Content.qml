pragma ComponentBehavior: Bound

import qs.components
import qs.components.containers
import qs.services
import "../../config"
import "widgets" as Widgets
import "../dashboard" as Dashboard
import "themeNames.js" as ThemeNames
import QtQuick
import QtQuick.Layouts

StyledRect {
    id: root

    signal appActivated()
    signal themesRequested()
    function focusTheme(): void { themeEntry.forceActiveFocus(Qt.TabFocusReason); }

    readonly property bool instrument: Colours.instrumentTop
    implicitWidth: 320
    implicitHeight: content.implicitHeight + Config.appearance.padding.large * 2
    radius: instrument ? 0 : Config.appearance.rounding.large
    enableFillets: !instrument && Config.appearance.enableFilletEffects
    dithered: !instrument
    color: instrument ? ((Colours.jade || Colours.roseVellumActive) ? Colours.tPalette.m3surface : Colours.palette.m3surface) : Colours.tPalette.m3surfaceContainer

    GridLayout {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Config.appearance.padding.large
        columns: 1
        rowSpacing: Config.appearance.spacing.small

        RowLayout {
            Layout.row: 0; Layout.fillWidth: true
            StyledText {
                visible: root.instrument
                Layout.fillWidth: true
                text: qsTr("Quick Settings")
                font.weight: Font.DemiBold
                font.pointSize: Config.appearance.font.size.normal
                color: Colours.palette.m3onSurface
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }
            ThemeButton {
                id: themeEntry
                Layout.fillWidth: !root.instrument
                flatEntry: root.instrument
                Layout.preferredWidth: root.instrument ? implicitWidth + 18 : -1
                text: root.instrument ? ThemeNames.label(Colours.sessionTheme) : qsTr("Shell theme: %1").arg(ThemeNames.label(Colours.sessionTheme))
                Accessible.name: qsTr("Shell theme: %1").arg(ThemeNames.label(Colours.sessionTheme))
                marker: root.instrument ? "›" : ""
                onClicked: root.themesRequested()
            }
        }

        Item {
            id: deck
            Layout.row: root.instrument ? 1 : 9; Layout.fillWidth: true
            readonly property int inset: root.instrument ? 12 : 0
            implicitHeight: mixer.implicitHeight + inset * 2
            // Only the instrument is seated on the case. Offset its silhouette,
            // not its input region; all the other rows share a single flat face.
            Dashboard.IrisMeterDeck {
                visible: root.instrument
                x: 2; y: 3; width: parent.width; height: parent.height
                faceInk: Colours.roseVellumActive ? Qt.alpha(Colours.palette.m3shadow, 0.20) : Colours.jade ? Qt.alpha(Colours.palette.m3shadow, 0.65) : "#17151d"; lipInk: faceInk
            }
            Dashboard.IrisMeterDeck { visible: root.instrument; anchors.fill: parent }
            Widgets.VolumeMixer {
                id: mixer
                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                anchors.margins: deck.inset
            }
        }
        Rule { Layout.row: root.instrument ? 2 : 8; visible: !root.instrument }
        Widgets.QuickToggles { Layout.row: 3; Layout.fillWidth: true }
        Rule { Layout.row: 4 }
        Widgets.WifiNetworks { Layout.row: 5; Layout.fillWidth: true }
        Rule { Layout.row: 6 }
        Widgets.BluetoothDevices { Layout.row: 7; Layout.fillWidth: true }
        Widgets.AppDock {
            Layout.row: root.instrument ? 8 : 1; Layout.fillWidth: true
            onAppActivated: root.appActivated()
        }
        Rule { Layout.row: root.instrument ? 9 : 2 }
        Rule { Layout.row: 10; visible: !root.instrument }
        Widgets.PomodoroTimer { Layout.row: 11; Layout.fillWidth: true }
        Rule { Layout.row: 12 }
        Widgets.TodoList { Layout.row: 13; Layout.fillWidth: true }
    }

    component Rule: Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Colours.palette.m3outlineVariant
    }

    Behavior on implicitHeight {
        NumberAnimation {
            duration: Config.appearance.anim.durations.expressiveDefaultSpatial
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Config.appearance.anim.curves.expressiveDefaultSpatial
        }
    }
}
