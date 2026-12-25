import qs.components
import qs.components.effects
import qs.services
import "../../config"
import "../../utils/scripts/wallpaperUrl.mjs" as WallpaperUrl
import "../utilities/glassInk.mjs" as GlassInk
import QtQuick

Rectangle {
    id: root

    required property real viewportHeight
    required property bool compact
    required property string previewBackdrop
    required property string previewPreset
    required property var previewValues
    required property bool previewEnabled
    required property url shaderUrl
    required property bool allowSoftwareRenderer

    readonly property url wallpaperUrl: WallpaperUrl.wallpaperUrl(Wallpapers.current)
    readonly property bool usingDesktopImage: previewBackdrop === "desktop" && desktopWallpaperImage.status === Image.Ready
    readonly property var shelfInk: GlassInk.exposedInk(previewGlass.rendering, Colours.light)
    readonly property bool showRendererStatus: previewEnabled && !rendering
    readonly property alias rendering: previewGlass.rendering

    objectName: "previewStage"
    height: Math.max(148, Math.min(220, Math.round(width * 0.57), Math.round(root.viewportHeight * 0.46)))
    color: "#182926"; clip: true
    readonly property real barHeight: 32
    readonly property real drawerWidth: Math.min(220, Math.round(width * 0.56))
    readonly property real drawerHeight: height - barHeight - 28

    Item {
        id: previewBackdropLayer; anchors.fill: parent
        clip: true

        // A dark landscape with strong edges beneath both glass surfaces.
        Rectangle {
            objectName: "desktopFallbackBackdrop"; anchors.fill: parent
            visible: root.previewBackdrop === "desktop" && !root.usingDesktopImage
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#4f756f" }
                GradientStop { position: 0.57; color: "#b1c5a9" }
                GradientStop { position: 1.0; color: "#36594e" }
            }
            Rectangle {
                x: parent.width * 0.37; y: parent.height * 0.12
                width: parent.height * 0.30; height: width; radius: width / 2
                color: "#d7c59b"
            }
            Rectangle {
                x: -parent.width * 0.23; y: parent.height * 0.47
                width: parent.width * 1.36; height: parent.height
                rotation: -Math.atan(parent.height * 0.37 / Math.max(1, parent.width)) * 180 / Math.PI
                transformOrigin: Item.TopLeft; color: "#466b5f"
            }
            Rectangle {
                x: -parent.width * 0.22; y: parent.height * 0.51
                width: parent.width * 1.45; height: parent.height
                rotation: Math.atan(parent.height * 0.26 / Math.max(1, parent.width)) * 180 / Math.PI
                transformOrigin: Item.TopLeft; color: "#294b43"
            }
            Rectangle {
                x: -parent.width * 0.12; y: parent.height * 0.96
                width: parent.width * 1.33; height: parent.height
                rotation: -Math.atan(parent.height * 0.44 / Math.max(1, parent.width)) * 180 / Math.PI
                transformOrigin: Item.TopLeft; color: "#18352e"
            }
        }
        Image {
            id: desktopWallpaperImage; objectName: "desktopWallpaperImage"; anchors.fill: parent
            visible: root.usingDesktopImage
            source: root.previewBackdrop === "desktop" ? root.wallpaperUrl : ""
            fillMode: Image.PreserveAspectCrop; asynchronous: true
            sourceSize: Qt.size(960, 540)
        }
        Rectangle {
            objectName: "brightBackdrop"; anchors.fill: parent; visible: root.previewBackdrop === "bright"
            color: "#ecf0e8"
            Repeater {
                model: 10
                Rectangle {
                    required property int index
                    x: (index - 2) * (root.width / 7); y: -28
                    width: index % 3 === 0 ? 5 : 1; height: root.height * 2
                    rotation: 24; transformOrigin: Item.Top; color: "#b0c5ba"
                }
            }
            Rectangle {
                x: parent.width * 0.26; y: parent.height * 0.55
                width: parent.width * 0.86; height: parent.height * 0.24
                rotation: -18; transformOrigin: Item.TopLeft; color: "#fffef7"
            }
        }
    }

    Loader {
        id: previewFeedLoader
        anchors.fill: parent
        // The same pixels are visible around the shelf and sampled inside
        // it, including while a Desktop image is loading or has failed.
        active: root.visible && root.previewEnabled && previewGlass.rendererSupported
        sourceComponent: ShaderEffectSource { readonly property bool fresh: true; sourceItem: previewBackdropLayer; live: true; smooth: true; visible: false }
    }

    Item {
        id: stockSurfaceBacking; objectName: "stockSurfaceBacking"
        anchors.fill: parent; visible: !previewGlass.rendering
        Rectangle {
            width: parent.width; height: root.barHeight; color: Colours.tPalette.m3surface
            Rectangle { anchors.left: parent.left; anchors.bottom: parent.bottom; width: parent.width - root.drawerWidth; height: 1; color: Colours.palette.m3outlineVariant }
        }
        Rectangle {
            x: parent.width - root.drawerWidth; y: root.barHeight
            width: root.drawerWidth; height: root.drawerHeight
            color: Colours.tPalette.m3surfaceContainer; border.width: 1; border.color: Colours.palette.m3outlineVariant
        }
    }

    LivingGlassShelf {
        id: previewGlass; objectName: "previewGlass"; anchors.fill: parent
        active: root.visible && root.previewEnabled; viewSize: Qt.size(root.width, root.height)
        barHeight: root.barHeight
        drawerRect: Qt.rect(root.width - root.drawerWidth, root.barHeight, root.drawerWidth, root.drawerHeight)
        preset: root.previewPreset; values: root.previewValues; isDarkTheme: !(Colours.light ?? false)
        feedItem: previewFeedLoader.item; shaderUrl: root.shaderUrl; allowSoftwareRenderer: root.allowSoftwareRenderer
    }

    Item {
        objectName: "previewBarInk"
        width: parent.width; height: root.barHeight
        Row {
            anchors.left: parent.left; anchors.leftMargin: Config.appearance.padding.normal
            anchors.verticalCenter: parent.verticalCenter; spacing: Config.appearance.spacing.small
            Repeater {
                model: root.width < 260 ? ["1", "2"] : ["1", "2", "3", "4"]
                StyledText { required property string modelData; text: modelData; Accessible.ignored: true; font.family: Config.appearance.font.family.mono; font.pointSize: Config.appearance.font.size.small; font.bold: modelData === "1"; color: root.shelfInk?.primary ?? (modelData === "1" ? Colours.interactionInk : Colours.palette.m3onSurface) }
            }
        }
        StyledText { objectName: "previewClock"; anchors.centerIn: parent; text: "09:41"; Accessible.ignored: true; font.family: Config.appearance.font.family.mono; font.pointSize: Config.appearance.font.size.small; font.bold: true; color: root.shelfInk?.primary ?? Colours.palette.m3onSurface }
        MaterialIcon { anchors.right: parent.right; anchors.rightMargin: Config.appearance.padding.normal; anchors.verticalCenter: parent.verticalCenter; text: "tune"; Accessible.ignored: true; color: root.shelfInk?.primary ?? Colours.palette.m3onSurface; font.pointSize: Config.appearance.font.size.normal }
    }

    Column {
        objectName: "previewDrawerInk"
        x: root.width - root.drawerWidth + Config.appearance.padding.normal
        y: root.barHeight + Config.appearance.padding.normal
        width: Math.max(0, root.drawerWidth - Config.appearance.padding.normal * 2)
        spacing: Config.appearance.spacing.small
        StyledText { objectName: "previewSettings"; width: parent.width; elide: Text.ElideRight; text: root.compact ? qsTr("Settings") : qsTr("Quick Settings"); Accessible.ignored: true; font.pointSize: Config.appearance.font.size.small; font.bold: true; color: root.shelfInk?.secondary ?? Colours.palette.m3onSurface }
        StyledText { width: parent.width; elide: Text.ElideRight; text: qsTr("Volume 62%"); Accessible.ignored: true; font.family: Config.appearance.font.family.mono; font.pointSize: Config.appearance.font.size.small; color: root.shelfInk?.primary ?? Colours.palette.m3onSurface }
        Rectangle { width: parent.width; height: 4; color: Colours.palette.m3outlineVariant; Rectangle { width: parent.width * 0.62; height: parent.height; color: root.shelfInk?.primary ?? Colours.interactionInk } }
        StyledText { visible: root.drawerHeight >= 105; width: parent.width; elide: Text.ElideRight; text: qsTr("Wi-Fi connected"); Accessible.ignored: true; font.pointSize: Config.appearance.font.size.small; color: root.shelfInk?.secondary ?? Colours.palette.m3onSurfaceVariant }
    }

    Rectangle {
        anchors.fill: parent; color: "transparent"
        border.width: 1; border.color: Colours.palette.m3outlineVariant
    }

    readonly property Component sourceLabel: Component {
        StyledText {
            objectName: "previewSourceLabel"
            wrapMode: Text.Wrap
            font.pointSize: Config.appearance.font.size.small; color: Colours.palette.m3onSurfaceVariant
            text: root.previewBackdrop === "bright" ? qsTr("Bright sample")
                : root.usingDesktopImage ? qsTr("Desktop wallpaper")
                : desktopWallpaperImage.status === Image.Loading ? qsTr("Showing sample while wallpaper loads")
                : qsTr("Desktop unavailable. Showing sample.")
        }
    }

    readonly property Component rendererLabel: Component {
        StyledText {
            objectName: "previewRendererLabel"
            wrapMode: Text.Wrap
            font.pointSize: Config.appearance.font.size.small; color: Colours.palette.m3onSurfaceVariant
            text: qsTr("Glass preview unavailable. Showing standard surfaces.")
        }
    }
}
