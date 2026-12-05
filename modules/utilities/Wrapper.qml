import qs.components
import qs.services
import "../../config"
import Quickshell
import QtQuick
import QtQuick.Controls as Controls

Item {
    id: root

    required property PersistentProperties visibilities
    // Also keep the entry reachable from the corner/shortcut on short screens.
    readonly property bool bounded: (Config.bar.layout === "top" && Config.bar.showQuickSettings) || content.implicitHeight > parent.height
    property bool choosing: false
    readonly property bool ownsKeys: visibilities.keyboardOwner === "utilities"
    onOwnsKeysChanged: if (!ownsKeys) choosing = false
    focus: visibilities.keyboardOwner === "utilities"
    Keys.onEscapePressed: visibilities.utilities = false
    Keys.onTabPressed: event => {
        if (activeFocus && !choosing) content.focusTheme();
        else event.accepted = false;
    }

    visible: height > 0
    implicitHeight: 0
    implicitWidth: Math.min(parent.width, content.implicitWidth)

    states: State {
        name: "visible"
        when: root.visibilities.utilities

        PropertyChanges {
            root.implicitHeight: root.choosing ? Math.min(root.parent.height, chooser.item?.implicitHeight ?? 0) : root.bounded ? Math.min(root.parent.height, content.implicitHeight) : content.implicitHeight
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

    // External contact cast; do not attenuate the translucent case underneath.
    Rectangle {
        visible: Colours.jade && Colours.instrumentTop && !root.choosing
        x: -3; y: 2; width: 3; height: root.height
        color: Qt.alpha(Colours.palette.m3shadow, 0.42)
    }
    Flickable {
        id: viewport
        visible: root.bounded && !root.choosing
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
        width: root.width
        visible: !root.choosing
        onThemesRequested: {
            root.visibilities.setDrawer("utilities", true, "explicit");
            root.choosing = true;
        }
        onAppActivated: {
            // Leave the pointer panel open, but let the activated app receive keys.
            if (root.visibilities.keyboardOwner === "utilities")
                root.visibilities.keyboardDrawer = "";
        }
    }

    Loader {
        id: chooser
        anchors.fill: parent
        active: root.choosing
        sourceComponent: ThemeChooser {
            onFinished: {
                root.choosing = false;
                viewport.contentY = 0;
                content.focusTheme();
            }
        }
    }
}
