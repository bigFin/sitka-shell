pragma ComponentBehavior: Bound

import qs.components
import qs.services
import "../../../config"
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root
    property var shelfInk: null

    spacing: Config.appearance.spacing.small

    StyledText {
        text: qsTr("Quick Toggles")
        font.weight: 600
        font.pointSize: Config.appearance.font.size.normal
        color: root.shelfInk?.primary ?? Colours.palette.m3onSurface
    }

    // Toggle grid - 2 columns
    GridLayout {
        Layout.fillWidth: true
        columns: 2
        rowSpacing: Config.appearance.spacing.small
        columnSpacing: Config.appearance.spacing.small

        // Idle Inhibitor toggle
        QuickToggle {
            Layout.fillWidth: true
            label: qsTr("Caffeine")
            glyph: IdleInhibitor.enabled ? "coffee" : "coffee_maker"
            active: IdleInhibitor.enabled
            subtitle: IdleInhibitor.enabled ? qsTr("Screen stays on") : qsTr("Off")
            onClicked: IdleInhibitor.enabled = !IdleInhibitor.enabled
        }

        // Screen Recorder toggle
        QuickToggle {
            Layout.fillWidth: true
            label: qsTr("Record")
            glyph: Recorder.running ? "stop_circle" : "screen_record"
            active: Recorder.running
            subtitle: Recorder.running ? Recorder.formatElapsed() : qsTr("Off")
            onClicked: {
                if (Recorder.running)
                    Recorder.stop()
                else
                    Recorder.start()
            }
        }

        // Do Not Disturb toggle
        QuickToggle {
            Layout.fillWidth: true
            visible: Notifs.dndAvailable
            label: qsTr("DND")
            glyph: Notifs.dnd ? "do_not_disturb_on" : "do_not_disturb_off"
            active: Notifs.dnd
            subtitle: Notifs.dnd ? qsTr("Notifications muted") : qsTr("Off")
            onClicked: Notifs.setDnd(!Notifs.dnd)
        }

        // Night Light toggle
        QuickToggle {
            Layout.fillWidth: true
            label: qsTr("Night Light")
            glyph: NightLight.enabled ? "nightlight" : "light_mode"
            active: NightLight.enabled
            subtitle: NightLight.enabled ? `${NightLight.temperature}K` : qsTr("Off")
            onClicked: NightLight.toggle()
        }
    }

    component QuickToggle: FlatButton {
        id: toggle

        required property string label
        required property bool active
        property string subtitle: ""
        objectName: "quickSettingsToggle:" + label
        shelfInk: root.shelfInk
        text: label
        annotation: subtitle
        selected: active
        Accessible.role: Accessible.CheckBox
        Accessible.checkable: true
        Accessible.checked: active
    }
}
