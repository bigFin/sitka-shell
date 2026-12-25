import qs.components
import "../../config"
import Quickshell
import QtQuick

FocusScope {
    id: root

    focus: visibilities.keyboardOwner === "launcher"

    required property PersistentProperties visibilities
    required property var panels
    property bool glassSurface: false

    property real buttressSize: (visibilities.launcher && Config.launcher.enabled) ? Config.appearance.fillet.large : 0
    Behavior on buttressSize {
        Anim {
            duration: Config.appearance.anim.durations.expressiveDefaultSpatial
            easing.bezierCurve: Config.appearance.anim.curves.expressiveDefaultSpatial
        }
    }

    visible: height > 0
    implicitHeight: 0
    implicitWidth: content.implicitWidth

    states: State {
        name: "visible"
        when: root.visibilities.launcher && Config.launcher.enabled

        PropertyChanges {
            root.implicitHeight: content.implicitHeight
        }
    }

    transitions: [
        Transition {
            from: ""
            to: "visible"

            Anim {
                target: root
                property: "implicitHeight"
                duration: Config.appearance.anim.durations.expressiveDefaultSpatial
                easing.bezierCurve: Config.appearance.anim.curves.expressiveDefaultSpatial
            }
        },
        Transition {
            from: "visible"
            to: ""

            Anim {
                target: root
                property: "implicitHeight"
                easing.bezierCurve: Config.appearance.anim.curves.emphasized
            }
        }
    ]

    Content {
        id: content

        wrapper: root
        visibilities: root.visibilities
        panels: root.panels
        glassSurface: root.glassSurface
    }
}
