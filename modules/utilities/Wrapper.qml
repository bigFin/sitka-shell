import qs.components
import "../../config"
import Quickshell
import QtQuick
import QtQuick.Controls as Controls

Item {
    id: root

    required property PersistentProperties visibilities
    // Let the opt-in top-bar route scroll rather than clip controls above it.
    readonly property bool bounded: Config.bar.layout === "top" && Config.bar.showQuickSettings
    focus: visibilities.keyboardOwner === "utilities"
    Keys.onEscapePressed: visibilities.utilities = false

    visible: height > 0
    implicitHeight: 0
    implicitWidth: content.implicitWidth

    states: State {
        name: "visible"
        when: root.visibilities.utilities

        PropertyChanges {
            root.implicitHeight: root.bounded ? Math.min(root.parent.height, content.implicitHeight) : content.implicitHeight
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

    Flickable {
        id: viewport
        visible: root.bounded
        anchors.fill: parent
        clip: root.bounded
        contentHeight: content.implicitHeight
        interactive: root.bounded && contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: Controls.ScrollBar {}
    }

    Content {
        id: content
        parent: root.bounded ? viewport.contentItem : root
        onAppActivated: {
            // Leave the pointer panel open, but let the activated app receive keys.
            if (root.visibilities.keyboardOwner === "utilities")
                root.visibilities.keyboardDrawer = "";
        }
    }
}
