import qs.components
import "../../config"
import Quickshell
import QtQuick
import QtQuick.Controls as Controls

FocusScope {
    id: root

    required property PersistentProperties visibilities
    property string outputName: ""
    property bool glassSurface: false
    readonly property bool choosing: content.choosingTheme
    readonly property bool ownsKeys: visibilities.keyboardOwner === "utilities"
    readonly property Item focusedControl: Window.window?.activeFocusItem ?? null
    onOwnsKeysChanged: if (!ownsKeys && content.choosingTheme) content.collapse()
    onFocusedControlChanged: revealFocus()
    focus: ownsKeys
    Keys.onEscapePressed: visibilities.utilities = false
    Keys.onTabPressed: event => {
        if (focusedControl === root) content.focusStart();
        else event.accepted = false;
    }

    function revealFocus(): void {
        const control = focusedControl;
        if (!ownsKeys || !control || !control.visible || viewport.height <= 0) return;
        for (let item = control; item; item = item.parent) {
            if (item !== content) continue;
            const y = control.mapToItem(content, 0, 0).y;
            if (y < viewport.contentY) viewport.contentY = Math.max(0, y);
            else if (y + control.height > viewport.contentY + viewport.height)
                viewport.contentY = Math.max(0, Math.min(viewport.contentHeight - viewport.height,
                    y + control.height - viewport.height));
            return;
        }
    }

    visible: height > 0
    enabled: visibilities.utilities
    implicitHeight: 0
    implicitWidth: Math.min(parent.width, content.implicitWidth)

    states: State {
        name: "visible"
        when: root.visibilities.utilities

        PropertyChanges {
            root.implicitHeight: Math.max(0, Math.min(root.parent.height, content.implicitHeight))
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

    Connections {
        target: root.visibilities
        function onUtilitiesChanged() {
            if (!root.visibilities.utilities) {
                content.collapse();
                viewport.contentY = 0;
            }
        }
    }

    InternalBacklight {
        id: internalBacklight
        outputName: root.outputName
        active: root.visibilities.utilities
    }

    Flickable {
        id: viewport
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: content.implicitHeight
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        onHeightChanged: Qt.callLater(root.revealFocus)
        onContentHeightChanged: Qt.callLater(root.revealFocus)
        Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }

        Content {
            id: content
            backlight: internalBacklight
            glassSurface: root.glassSurface
            width: viewport.width
            height: implicitHeight
            onThemeOpened: root.visibilities.setDrawer("utilities", true, "explicit")
            onAppActivated: {
                // Leave the pointer panel open, but let the activated app receive keys.
                if (root.ownsKeys) root.visibilities.keyboardDrawer = "";
            }
        }
    }
}
