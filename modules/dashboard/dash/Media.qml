import qs.components
import qs.components.misc
import qs.services
import qs.components.effects
import "../../../config"
import qs.utils
import QtQuick
import QtQuick.Shapes
import qs.components.images

Item {
    id: root

    property bool active: true
    readonly property bool hasPlayer: !!Players.active

    property real playerProgress: {
        const active = Players.active;
        return active?.length ? active.position / active.length : 0;
    }

    anchors.top: parent.top
    anchors.bottom: parent.bottom
    implicitWidth: Config.dashboard.sizes.mediaWidth

    Behavior on playerProgress {
        Anim {
            duration: Config.appearance.anim.durations.large
        }
    }

    Timer {
        running: root.active && root.visible && (Players.active?.isPlaying ?? false)
        interval: Config.dashboard.mediaUpdateInterval
        triggeredOnStart: true
        repeat: true
        onTriggered: Players.active?.positionChanged()
    }

    Shape {
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.tPalette.m3surfaceContainerHigh
            strokeWidth: Config.dashboard.sizes.mediaProgressThickness
            capStyle: Config.appearance.rounding.scale === 0 ? ShapePath.SquareCap : ShapePath.RoundCap

            PathAngleArc {
                centerX: cover.x + cover.width / 2
                centerY: cover.y + cover.height / 2
                radiusX: (cover.width + Config.dashboard.sizes.mediaProgressThickness) / 2 + Config.appearance.spacing.small
                radiusY: (cover.height + Config.dashboard.sizes.mediaProgressThickness) / 2 + Config.appearance.spacing.small
                startAngle: -90 - Config.dashboard.sizes.mediaProgressSweep / 2
                sweepAngle: Config.dashboard.sizes.mediaProgressSweep
            }

            Behavior on strokeColor {
                CAnim {}
            }
        }

        ShapePath {
            fillColor: "transparent"
            strokeColor: Colours.palette.m3primary
            strokeWidth: Config.dashboard.sizes.mediaProgressThickness
            capStyle: Config.appearance.rounding.scale === 0 ? ShapePath.SquareCap : ShapePath.RoundCap

            PathAngleArc {
                centerX: cover.x + cover.width / 2
                centerY: cover.y + cover.height / 2
                radiusX: (cover.width + Config.dashboard.sizes.mediaProgressThickness) / 2 + Config.appearance.spacing.small
                radiusY: (cover.height + Config.dashboard.sizes.mediaProgressThickness) / 2 + Config.appearance.spacing.small
                startAngle: -90 - Config.dashboard.sizes.mediaProgressSweep / 2
                sweepAngle: Config.dashboard.sizes.mediaProgressSweep * root.playerProgress
            }

            Behavior on strokeColor {
                CAnim {}
            }
        }
    }

    StyledClippingRect {
        id: cover

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Config.appearance.padding.large + Config.dashboard.sizes.mediaProgressThickness + Config.appearance.spacing.small

        implicitHeight: width
        color: Colours.tPalette.m3surfaceContainerHigh
        radius: Infinity

        MaterialIcon {
            anchors.centerIn: parent

            grade: 200
            text: "art_track"
            color: Colours.palette.m3onSurfaceVariant
            font.pointSize: (parent.width * 0.4) || 1
        }

        Image {
            id: image

            anchors.fill: parent

            source: Players.active?.trackArtUrl ?? ""
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: width
            sourceSize.height: height
        }
    }

    // Keep the three anchored text slots in place even when hidden, so the
    // transport controls and spruce stay put as a player comes and goes.
    StyledText {
        id: title

        anchors.top: cover.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Config.appearance.spacing.normal

        visible: root.hasPlayer
        animate: true
        horizontalAlignment: Text.AlignHCenter
        text: Players.active?.trackTitle || qsTr("Unknown title")
        color: Colours.palette.m3primary
        font.pointSize: Config.appearance.font.size.normal

        width: parent.implicitWidth - Config.appearance.padding.large * 2
        elide: Text.ElideRight
    }

    StyledText {
        id: album

        anchors.top: title.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Config.appearance.spacing.small

        visible: root.hasPlayer
        animate: true
        horizontalAlignment: Text.AlignHCenter
        text: Players.active?.trackAlbum || qsTr("Unknown album")
        color: Colours.palette.m3outline
        font.pointSize: Config.appearance.font.size.small

        width: parent.implicitWidth - Config.appearance.padding.large * 2
        elide: Text.ElideRight
    }

    StyledText {
        id: artist

        anchors.top: album.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Config.appearance.spacing.small

        visible: root.hasPlayer
        animate: true
        horizontalAlignment: Text.AlignHCenter
        text: Players.active?.trackArtist || qsTr("Unknown artist")
        color: Colours.palette.m3secondary

        width: parent.implicitWidth - Config.appearance.padding.large * 2
        elide: Text.ElideRight
    }

    StyledText {
        anchors.centerIn: album

        visible: !root.hasPlayer
        text: qsTr("No media")
        color: Colours.palette.m3outline
        font.pointSize: Config.appearance.font.size.small
        horizontalAlignment: Text.AlignHCenter
        width: album.width
        elide: Text.ElideRight
    }

    Row {
        id: controls

        anchors.top: artist.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Config.appearance.spacing.smaller

        spacing: Config.appearance.spacing.small

        Control {
            icon: "skip_previous"
            canUse: Players.active?.canGoPrevious ?? false

            function onClicked(): void {
                Players.active?.previous();
            }
        }

        Control {
            icon: Players.active?.isPlaying ? "pause" : "play_arrow"
            canUse: Players.active?.canTogglePlaying ?? false

            function onClicked(): void {
                Players.active?.togglePlaying();
            }
        }

        Control {
            icon: "skip_next"
            canUse: Players.active?.canGoNext ?? false

            function onClicked(): void {
                Players.active?.next();
            }
        }
    }

    // Media decoration - SitkaTree or custom image
    Item {
        id: mediaDecoration
        
        anchors.top: controls.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: Config.appearance.spacing.small
        anchors.bottomMargin: Config.appearance.padding.large
        anchors.margins: Config.appearance.padding.large * 2
        
        // Show SitkaTree if no custom media gif is set, or if it's a sitka image
        property bool useSitkaTree: {
            const path = Config.paths.mediaGif || ""
            return path === "" || path.indexOf("sitka") >= 0
        }
        
        // Procedural ASCII Sitka Spruce Tree
        Loader {
            id: sitkaTreeLoader
            anchors.fill: parent
            active: mediaDecoration.useSitkaTree
            
            sourceComponent: SitkaTree {
                anchors.centerIn: parent
                animated: true
                active: root.active
                fontSize: 14
                treeHeight: Math.max(8, Math.floor(parent.height / 18))
                treeWidth: Math.max(7, Math.floor(parent.width / 14))
                
                // Click to regenerate
                MouseArea {
                    anchors.fill: parent
                    onClicked: parent.regenerate()
                }
            }
        }
        
        // Fallback to configured image, rotating through mediaGifDir when set
        CyclingImage {
            id: customImage
            active: root.active && !mediaDecoration.useSitkaTree
            anchors.fill: parent
            visible: !mediaDecoration.useSitkaTree

            fallbackSource: mediaDecoration.useSitkaTree ? "" : Paths.absolutePath(Config.paths.mediaGif)
            dir: Config.paths.mediaGifDir
            cycleSeconds: Config.paths.decorationCycleSeconds
            asynchronous: true
            fillMode: Image.PreserveAspectFit
        }
    }

    component Control: StyledRect {
        id: control

        required property string icon
        required property bool canUse
        function onClicked(): void {
        }

        implicitWidth: Math.max(icon.implicitHeight, icon.implicitHeight) + Config.appearance.padding.small
        implicitHeight: implicitWidth

        StateLayer {
            disabled: !control.canUse
            radius: Config.appearance.rounding.full

            function onClicked(): void {
                control.onClicked();
            }
        }

        MaterialIcon {
            id: icon

            anchors.centerIn: parent
            anchors.verticalCenterOffset: font.pointSize * 0.05

            animate: true
            text: control.icon
            color: control.canUse ? Colours.palette.m3onSurface : Colours.palette.m3outline
            font.pointSize: Config.appearance.font.size.large
        }
    }
}
