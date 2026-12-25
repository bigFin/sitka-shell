pragma ComponentBehavior: Bound

import qs.components
import qs.services
import "../../config"
import qs.utils
import Quickshell
import QtQuick
import QtQuick.Controls
import "../utilities/glassInk.mjs" as GlassInk

Item {
    id: root

    required property var wrapper
    required property PersistentProperties visibilities
    required property var panels
    required property TextField search
    required property int padding
    required property int rounding
    property bool glassSurface: false
    readonly property var glassInk: GlassInk.exposedInk(glassSurface, Colours.light)

    readonly property bool showWallpapers: search.text.startsWith(`${Config.launcher.actionPrefix}wallpaper `)
    readonly property Item currentList: showWallpapers ? wallpaperList.item : appList.item

    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom

    clip: true
    state: showWallpapers ? "wallpapers" : "apps"

    states: [
        State {
            name: "apps"

            PropertyChanges {
                // Keep the case, cut and contact shadow on the output when space is tight.
                root.implicitWidth: Colours.instrumentTop ? Math.min(Config.launcher.sizes.itemWidth, Math.max(1, root.panels.width - 2 * root.padding - 16)) : Config.launcher.sizes.itemWidth
                root.implicitHeight: appList.implicitHeight > 0 ? appList.implicitHeight : empty.implicitHeight
                appList.active: true
            }

            AnchorChanges {
                anchors.left: root.parent.left
                anchors.right: root.parent.right
            }
        },
        State {
            name: "wallpapers"

            PropertyChanges {
                root.implicitWidth: Math.max(Config.launcher.sizes.itemWidth * 1.2, wallpaperList.implicitWidth)
                root.implicitHeight: Config.launcher.sizes.wallpaperHeight
                wallpaperList.active: true
            }
        }
    ]

    Behavior on state {
        SequentialAnimation {
            Anim {
                target: root
                property: "opacity"
                from: 1
                to: 0
                duration: Config.appearance.anim.durations.small
            }
            PropertyAction {}
            Anim {
                target: root
                property: "opacity"
                from: 0
                to: 1
                duration: Config.appearance.anim.durations.small
            }
        }
    }

    Loader {
        id: appList

        active: false
        asynchronous: true

        anchors.left: parent.left
        anchors.right: parent.right

        sourceComponent: AppList {
            property bool glassSurface: root.glassSurface
            search: root.search
            visibilities: root.visibilities
        }
    }

    Loader {
        id: wallpaperList

        active: false
        asynchronous: true

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter

        sourceComponent: WallpaperList {
            property bool glassSurface: root.glassSurface
            search: root.search
            visibilities: root.visibilities
            panels: root.panels
            wrapper: root.wrapper
        }
    }

    Row {
        id: empty

        Accessible.role: Accessible.StaticText
        Accessible.name: emptyTitle.text + ". " + emptyHint.text
        Accessible.ignored: root.currentList?.count !== 0

        opacity: root.currentList?.count === 0 ? 1 : 0
        scale: root.currentList?.count === 0 ? 1 : 0.5

        spacing: Config.appearance.spacing.normal
        padding: Config.appearance.padding.large

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter

        MaterialIcon {
            text: root.state === "wallpapers" ? "wallpaper_slideshow" : "manage_search"
            color: root.glassInk?.secondary ?? Colours.palette.m3onSurfaceVariant
            font.pointSize: Config.appearance.font.size.extraLarge

            anchors.verticalCenter: parent.verticalCenter
        }

        Column {
            anchors.verticalCenter: parent.verticalCenter

            StyledText {
                id: emptyTitle
                text: root.state === "wallpapers" ? qsTr("No wallpapers found") : qsTr("No results")
                color: root.glassInk?.primary ?? Colours.palette.m3onSurfaceVariant
                font.pointSize: Config.appearance.font.size.larger
                font.weight: 500
            }

            StyledText {
                id: emptyHint
                text: root.state === "wallpapers" && Wallpapers.list.length === 0 ? qsTr("Try putting some wallpapers in %1").arg(Paths.shortenHome(Paths.wallsdir)) : qsTr("Try searching for something else")
                color: root.glassInk?.secondary ?? Colours.palette.m3onSurfaceVariant
                font.pointSize: Config.appearance.font.size.normal
            }
        }

        Behavior on opacity {
            Anim {}
        }

        Behavior on scale {
            Anim {}
        }
    }

    Behavior on implicitWidth {
        enabled: root.visibilities.launcher

        Anim {
            duration: Config.appearance.anim.durations.large
            easing.bezierCurve: Config.appearance.anim.curves.emphasizedDecel
        }
    }

    Behavior on implicitHeight {
        enabled: root.visibilities.launcher

        Anim {
            duration: Config.appearance.anim.durations.large
            easing.bezierCurve: Config.appearance.anim.curves.emphasizedDecel
        }
    }
}
