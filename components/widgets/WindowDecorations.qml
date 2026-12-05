pragma ComponentBehavior: Bound

import qs.services
import qs.components.controls
import QtQuick
import QtQuick.Layouts
import "../../config"

// 3 Styled Radial buttons
RowLayout {
    id: root
    property var client: ActiveWindowModel.window
    property int implicitSize: Config.appearance.font.size.normal
    property Component maximizeReplacement: null
    property Component closeReplacement: null
    property bool outlined: false
    property real iconSize: Config.appearance.font.size.small
    
    readonly property bool isFloating: client?.is_floating || client?.floating || false
    readonly property bool isFocused: String(client?.id ?? "") === ActiveWindowModel.idString || client?.is_focused || false

    spacing: Config.appearance.padding.small / 2

    Loader {
        active: root.isFloating && !WMService.isNiri
        visible: active

        sourceComponent: StyledRadialButton {
            outlined: root.outlined
            basecolor: Colours.palette.m3secondaryContainer
            color: outlined ? Colours.palette.m3surfaceContainerLow : Colours.palette.m3onSecondaryContainer
            disabled: !root.client

            implicitSize: root.implicitSize

            icon: "push_pin"
            iconSize: root.iconSize
            function onClicked(): void {
                // Niri has no sticky-pin concept; hidden there (see Loader).
                const addr = root.client?.address || root.client?.id
                WMService.dispatch(`pin address:0x${addr}`);
            }
        }
    }

    StyledRadialButton {
        disabled: !root.client
        outlined: root.outlined
        basecolor: root.isFloating ? Colours.palette.m3primary : Colours.palette.m3secondaryContainer
        onColor: root.isFloating ? Colours.palette.m3onPrimary : Colours.palette.m3onSecondaryContainer

        implicitSize: root.implicitSize

        icon: root.isFloating ? "grid_view" : "picture_in_picture"
        iconSize: root.iconSize
        function onClicked(): void {
            WMService.toggleWindowFloating(root.client);
        }
    }

    Loader {
        active: root.maximizeReplacement !== null || root.isFocused
        asynchronous: root.maximizeReplacement === null
        visible: active
        sourceComponent: root.maximizeReplacement ?? maximizeButton
    }

    Component {
        id: maximizeButton

        StyledRadialButton {
            disabled: !root.client
            basecolor: Colours.palette.m3tertiary
            onColor: Colours.palette.m3onTertiary

            implicitSize: root.implicitSize

            icon: "fullscreen"
            function onClicked(): void {
                WMService.toggleMaximize();
            }
        }
    }

    Loader {
        sourceComponent: root.closeReplacement ?? closeButton
    }

    Component {
        id: closeButton
        StyledRadialButton {
            disabled: !root.client
            basecolor: Colours.palette.m3errorContainer
            onColor: Colours.palette.m3onErrorContainer
            icon: "close"
            implicitSize: root.implicitSize
            function onClicked(): void {
                WMService.closeWindow(root.client);
            }
        }
    }
}
