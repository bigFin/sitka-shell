pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.components.effects
import "../../modules/osd" as Osd
import "../../modules/utilities/glassInk.mjs" as GlassInk
import "../../utils/scripts/effectsDraft.mjs" as EffectsDraft

// Reusable headless visual stage for Sitka Living Glass, OSD instruments,
// docked glass plates, and VFD cavities. Toggle showOverlay off to sample
// uncontaminated background pixels for WCAG contrast measurements.
Item {
    id: root

    width: 1280
    height: 720

    property string scene: "shelf"
    property string preset: "jadeTint"
    property bool isDarkTheme: true
    property var values: ({})
    property string vfdPreset: "off"
    property url backdropUrl: ""
    property string backdropLabel: "Conifer Forest"
    property string titleLabel: ""
    property bool showOverlay: true
    property bool showBadge: true
    property var feedItem: null
    readonly property alias effectsPane: effectsPaneLoader.item

    property url shelfShaderUrl: "qrc:/sitka/shaders/living-glass-shelf.frag.qsb"
    property url plateShaderUrl: "qrc:/sitka/shaders/living-glass-plate.frag.qsb"
    property url vfdShaderUrl: "qrc:/sitka/shaders/vfd-display.frag.qsb"

    readonly property real barHeight: 36
    readonly property rect drawerRect: Qt.rect(Math.round((width - 620) / 2), barHeight, 620, 336)
    readonly property rect launcherRect: Qt.rect(Math.round((width - 560) / 2), height - 292, 560, 292)
    readonly property rect osdCardRect: Qt.rect(Math.round((width - 420) / 2), Math.round((height - 270) / 2), 420, 270)

    readonly property color primaryInk: isDarkTheme ? "#D6D5BC" : "#25211f"
    readonly property color variantInk: isDarkTheme ? "#C1C497" : "#534640"
    readonly property color accentInk: isDarkTheme ? "#8AB994" : "#a56576"
    readonly property color hairlineInk: isDarkTheme ? Qt.rgba(0.68, 0.83, 0.73, 0.22) : Qt.rgba(0.34, 0.29, 0.25, 0.20)
    readonly property var resolvedGlass: EffectsDraft.resolveLivingGlassUniforms(preset, values, { isDarkTheme: isDarkTheme })

    readonly property bool backdropReady: String(backdropUrl).length === 0 || desktopBackdrop.status === Image.Ready
    readonly property bool sceneReady: {
        if (!backdropReady)
            return false;
        if (scene === "shelf")
            return shelf.rendering;
        if (scene === "launcher-glass")
            return launcherPlate.rendering && shelf.rendering;
        if (scene === "dashboard-glass")
            return dashboardPlate.rendering && shelf.rendering;
        if (scene === "notifications-glass" || scene === "vfd-presets") {
            const specimens = scene === "notifications-glass" ? notificationCards : vfdWells;
            for (let i = 0; i < specimens.count; ++i) {
                if (!specimens.itemAt(i)?.rendering)
                    return false;
            }
        }
        if (scene === "effects-pane")
            return effectsPaneLoader.status === Loader.Ready;
        return true;
    }

    function syncTheme(): void {
        Colours.jade = root.isDarkTheme;
        Colours.light = !root.isDarkTheme;
        Effects.vfdPreset = root.scene === "vfd-instruments"
            ? (root.vfdPreset !== "off" ? root.vfdPreset : "noritakeCyan")
            : root.vfdPreset;
    }

    onIsDarkThemeChanged: syncTheme()
    onSceneChanged: syncTheme()
    onVfdPresetChanged: syncTheme()
    Component.onCompleted: syncTheme()

    Rectangle {
        anchors.fill: parent
        color: root.isDarkTheme ? "#0c1512" : "#e6dac7"
    }

    Image {
        id: desktopBackdrop
        anchors.fill: parent
        source: root.backdropUrl
        fillMode: Image.PreserveAspectCrop
        asynchronous: false
        cache: false
        smooth: true
        sourceSize: Qt.size(Math.max(1, root.width), Math.max(1, root.height))
    }

    ShaderEffectSource {
        anchors.fill: parent
        visible: Boolean(root.feedItem && root.feedItem.fresh)
        sourceItem: visible ? root.feedItem : null
        live: true
        hideSource: false
        smooth: true
    }

    WallpaperTextureHub {
        id: sharedHub
        viewSize: Qt.size(root.width, root.height)
        active: root.scene === "launcher-glass" || root.scene === "dashboard-glass" || root.scene === "notifications-glass"
        wallpaperSource: root.backdropUrl
        feedItem: root.feedItem
    }

    // Match floating notification plates and the shipped critical tint/rim.
    Grid {
        id: notificationGrid
        visible: root.scene === "notifications-glass"
        anchors.centerIn: parent
        anchors.verticalCenterOffset: Math.min(80, root.height * 0.1)
        columns: 2
        spacing: 24
        Repeater {
            id: notificationCards
            model: [
                { dark: true, critical: false }, { dark: false, critical: false },
                { dark: true, critical: true }, { dark: false, critical: true }
            ]
            Item {
                id: notificationCard
                required property var modelData
                required property int index
                readonly property alias rendering: notificationPlate.rendering
                readonly property var palette: modelData.dark ? jadePalette : vellumPalette
                readonly property var ink: GlassInk.exposedInk(rendering, !modelData.dark)
                readonly property color primaryInk: ink?.primary ?? palette.m3onSurface
                // The dark critical tint puts Jade's secondary ink below AA.
                // Use primary ink for the small print in this specimen only.
                readonly property color captionInk: modelData.dark && modelData.critical
                    ? primaryInk : (ink?.secondary ?? palette.m3onSurfaceVariant)
                objectName: "notificationCard" + index
                width: Math.min(410, (root.width - 72) / 2)
                height: 126

                LivingGlassPlate {
                    id: notificationPlate
                    anchors.fill: parent
                    active: notificationCard.visible
                    textureHub: sharedHub
                    viewSize: Qt.size(root.width, root.height)
                    surfaceOrigin: Qt.point(notificationGrid.x + notificationCard.x, notificationGrid.y + notificationCard.y)
                    dockEdge: "none"
                    cornerRadius: 12
                    preset: "jadeTint"
                    isDarkTheme: notificationCard.modelData.dark
                    shaderUrl: root.plateShaderUrl
                }

                Rectangle {
                    anchors.fill: parent
                    visible: notificationCard.rendering && notificationCard.modelData.critical
                    radius: notificationPlate.cornerRadius
                    color: Qt.alpha(notificationCard.palette.m3error, notificationCard.modelData.dark ? 0.18 : 0.14)
                    border.width: 2
                    border.color: notificationCard.palette.m3error
                }

                Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: 24
                    spacing: 6
                    Text {
                        text: (notificationCard.modelData.dark ? "OSAKA JADE" : "ROSE VELLUM")
                            + (notificationCard.modelData.critical ? "  /  CRITICAL" : "  /  NORMAL")
                        font.family: Config.appearance.font.family.mono
                        font.pixelSize: 12
                        color: notificationCard.captionInk
                        objectName: "variantInk"
                    }
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: notificationCard.modelData.critical ? "Battery critically low" : "Backup complete"
                        font.family: Config.appearance.font.family.sans
                        font.pixelSize: 22
                        font.weight: Font.DemiBold
                        color: notificationCard.primaryInk
                        objectName: "primaryInk"
                    }
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: notificationCard.modelData.critical ? "Connect to power to keep working." : "Your files are up to date."
                        font.family: Config.appearance.font.family.sans
                        font.pixelSize: 15
                        color: notificationCard.captionInk
                        objectName: "variantInk"
                    }
                }
            }
        }
    }

    OsakaJadePalette { id: jadePalette }
    RoseVellumPalette { id: vellumPalette }

    Row {
        visible: root.scene === "vfd-presets"
        anchors.centerIn: parent
        spacing: 20

        Repeater {
            id: vfdWells
            model: EffectsDraft.EFFECT_CATALOG.vfd.presets.filter(id => EffectsDraft.VFD_PRESETS[id].enabled)
            VfdWell {
                id: comparisonWell
                required property string modelData
                required property int index
                objectName: "vfdComparison" + index
                width: Math.min(356, (root.width - 80) / 3)
                height: 214
                active: visible
                preset: modelData
                values: ({})
                activity: 0.62
                radius: 12
                shaderUrl: root.vfdShaderUrl

                Column {
                    anchors.centerIn: parent
                    spacing: 10
                    Text {
                        objectName: "variantInk"
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: EffectsDraft.VFD_PRESETS[comparisonWell.preset].label
                        font.family: Config.appearance.font.family.mono
                        font.pixelSize: 18
                        color: comparisonWell.accentColor
                    }
                    Text {
                        objectName: "primaryInk"
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "09:41"
                        font.family: Config.appearance.font.family.mono
                        font.pixelSize: 52
                        font.weight: Font.DemiBold
                        color: comparisonWell.phosphorColor
                    }
                    Text {
                        objectName: "primaryInk"
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "CPU 37%   VOL 62%"
                        font.family: Config.appearance.font.family.mono
                        font.pixelSize: 15
                        color: comparisonWell.phosphorColor
                    }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 4
                        Repeater {
                            model: 10
                            Rectangle {
                                required property int index
                                width: 18
                                height: 5
                                radius: 1
                                color: index === 5 ? comparisonWell.accentColor
                                    : index < 5 ? comparisonWell.phosphorColor : comparisonWell.ghostColor
                            }
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        visible: root.scene === "effects-pane"
        width: Math.min(720, root.width - 48)
        height: root.height - 90
        anchors.centerIn: parent
        radius: 12
        color: Colours.palette.m3surface
        border.color: Colours.palette.m3outlineVariant

        Item {
            anchors.fill: parent
            anchors.margins: 4

            Loader {
                id: effectsPaneLoader
                width: parent.width / scale
                height: parent.height / scale
                // Fit both sections of the scrollable pane into one overview.
                scale: 0.72
                transformOrigin: Item.TopLeft
                active: parent.visible
                source: "../../modules/controlcenter/EffectsPane.qml"
            }
        }
    }

    // Scene 1: Living Glass top bar + attached drawer (also provides top bar in plate scenes)
    LivingGlassShelf {
        id: shelf
        anchors.fill: parent
        viewSize: Qt.size(root.width, root.height)
        active: root.scene === "shelf" || root.scene === "launcher-glass" || root.scene === "dashboard-glass"
        barHeight: root.barHeight
        drawerRect: root.scene === "shelf" ? root.drawerRect : Qt.rect(0, 0, 0, 0)
        preset: root.preset
        values: root.values
        isDarkTheme: root.isDarkTheme
        wallpaperSource: sharedHub.active ? "" : root.backdropUrl
        feedItem: sharedHub.active ? null : root.feedItem
        textureHub: sharedHub.active ? sharedHub : null
        shaderUrl: root.shelfShaderUrl
    }

    // Optional Scene: Bottom-docked Launcher LivingGlassPlate (chamfered top-right)
    LivingGlassPlate {
        id: launcherPlate
        visible: root.scene === "launcher-glass"
        active: visible
        x: root.launcherRect.x
        y: root.launcherRect.y
        width: root.launcherRect.width
        height: root.launcherRect.height
        textureHub: sharedHub
        viewSize: Qt.size(root.width, root.height)
        surfaceOrigin: Qt.point(x, y)
        dockEdge: "bottom"
        topRightChamfer: 12
        preset: root.preset
        values: root.values
        isDarkTheme: root.isDarkTheme
        shaderUrl: root.plateShaderUrl
    }

    // Optional Scene: Top-docked Dashboard LivingGlassPlate (with 6px top shoulders)
    LivingGlassPlate {
        id: dashboardPlate
        visible: root.scene === "dashboard-glass"
        active: visible
        x: root.drawerRect.x - 6
        y: root.drawerRect.y
        width: root.drawerRect.width + 12
        height: root.drawerRect.height
        textureHub: sharedHub
        viewSize: Qt.size(root.width, root.height)
        surfaceOrigin: Qt.point(x, y)
        dockEdge: "top"
        shoulderWidth: 6
        preset: root.preset
        values: root.values
        isDarkTheme: root.isDarkTheme
        shaderUrl: root.plateShaderUrl
    }

    // Top bar foreground specimen (hidden when showOverlay == false for bare glass WCAG sampling)
    Item {
        visible: root.showOverlay && shelf.active
        width: root.width
        height: root.barHeight

        Row {
            anchors.left: parent.left
            anchors.leftMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10

            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    width: index === 0 ? 18 : 7
                    height: 7
                    radius: 3.5
                    anchors.verticalCenter: parent.verticalCenter
                    color: index === 0 ? root.accentInk : root.variantInk
                    opacity: index === 0 ? 1.0 : 0.65
                }
            }

            Text {
                text: "sitka-shell  ·  " + (root.isDarkTheme ? "Osaka Jade" : "Rose Vellum")
                font.family: Config.appearance.font.family.mono
                font.pixelSize: 13
                font.weight: Font.DemiBold
                color: root.primaryInk
            }
        }

        Text {
            anchors.centerIn: parent
            text: "WED 25 DEC   00:34"
            font.family: Config.appearance.font.family.mono
            font.pixelSize: 13
            font.weight: Font.DemiBold
            color: root.primaryInk
        }

        Row {
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 14

            Text {
                text: "CPU 18%   MEM 42%   VOL 68%"
                font.family: Config.appearance.font.family.mono
                font.pixelSize: 12
                font.weight: Font.Medium
                color: root.variantInk
            }
        }
    }

    // Attached drawer foreground specimen for shelf / dashboard-glass
    Item {
        visible: root.showOverlay && (root.scene === "shelf" || root.scene === "dashboard-glass")
        x: root.drawerRect.x
        y: root.drawerRect.y
        width: root.drawerRect.width
        height: root.drawerRect.height

        Column {
            anchors.fill: parent
            anchors.margins: 24
            spacing: 14

            Text {
                text: root.titleLabel !== "" ? root.titleLabel
                    : (root.isDarkTheme ? "Osaka Jade · " + root.preset : "Rose Vellum · light glass (" + root.preset + ")")
                font.family: Config.appearance.font.family.mono
                font.pixelSize: 20
                font.weight: Font.Bold
                color: root.primaryInk
            }

            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: "Backdrop: " + root.backdropLabel + "   |   Primary ink " + root.primaryInk + "   ·   Variant ink " + root.variantInk
                font.family: Config.appearance.font.family.mono
                font.pixelSize: 13
                font.weight: Font.Medium
                color: root.variantInk
            }

            Rectangle {
                width: parent.width
                height: 1
                color: root.hairlineInk
            }

            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: "Single-pass Living Glass blurs and refracts the live or static output wallpaper, "
                    + "tapering optics cleanly across the bar contact seam while holding WCAG AA contrast."
                font.family: Config.appearance.font.family.mono
                font.pixelSize: 14
                lineHeight: 1.35
                color: root.primaryInk
            }

            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: "optics: opacity=" + root.resolvedGlass.barTint[3].toFixed(2)
                    + "  drawerAlpha=" + root.resolvedGlass.drawerTint[3].toFixed(2)
                    + "  frost=" + root.resolvedGlass.frost.toFixed(2)
                    + "  refractionPx=" + root.resolvedGlass.optics[1].toFixed(1)
                    + "  rim=" + root.resolvedGlass.optics[2].toFixed(2)
                font.family: Config.appearance.font.family.mono
                font.pixelSize: 12
                color: root.variantInk
            }

            Row {
                spacing: 12
                Repeater {
                    model: [
                        { label: "PRIMARY INK", sample: "Aa 0123 · Sharp Readout", col: root.primaryInk },
                        { label: "VARIANT INK", sample: "Secondary telemetry caption", col: root.variantInk }
                    ]
                    Rectangle {
                        id: specimenCard
                        required property var modelData
                        width: 278
                        height: 68
                        radius: 5
                        color: "transparent"
                        border.width: 1
                        border.color: root.hairlineInk

                        Column {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 4
                            Text {
                                text: specimenCard.modelData.label
                                font.family: Config.appearance.font.family.mono
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                color: root.variantInk
                            }
                            Text {
                                text: specimenCard.modelData.sample
                                font.family: Config.appearance.font.family.mono
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                                color: specimenCard.modelData.col
                            }
                        }
                    }
                }
            }
        }
    }

    // Bottom-docked launcher foreground specimen
    Item {
        visible: root.showOverlay && root.scene === "launcher-glass"
        x: root.launcherRect.x
        y: root.launcherRect.y
        width: root.launcherRect.width
        height: root.launcherRect.height

        Column {
            anchors.fill: parent
            anchors.margins: 22
            spacing: 12
            Text {
                text: "Iris Launcher Plate · chamfered bottom-dock Living Glass"
                font.family: Config.appearance.font.family.mono
                font.pixelSize: 16
                font.weight: Font.Bold
                color: root.primaryInk
            }
            Repeater {
                model: [">  kitty — Terminal Emulator", "   firefox — Web Browser", "   obsidian — Knowledge Base", "   wpctl — Audio Controls"]
                Text {
                    required property string modelData
                    text: modelData
                    font.family: Config.appearance.font.family.mono
                    font.pixelSize: 14
                    color: modelData.startsWith(">") ? root.primaryInk : root.variantInk
                }
            }
        }
    }

    // Scene 2 & VFD Scene: Real modules/osd/Instrument.qml readouts (normal, muted, low-level)
    Rectangle {
        id: osdCard
        visible: root.scene === "osd-instrument" || root.scene === "vfd-instruments"
        x: root.osdCardRect.x
        y: root.osdCardRect.y
        width: root.osdCardRect.width
        height: root.osdCardRect.height
        radius: 8
        color: Qt.alpha(Colours.palette.m3surface, 0.90)
        border.width: 1
        border.color: Colours.jade || Colours.roseVellumActive
            ? Colours.palette.m3secondaryContainer : Colours.palette.m3outlineVariant

        Text {
            visible: root.showOverlay
            anchors.top: parent.top
            anchors.topMargin: 14
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.scene === "vfd-instruments"
                ? "OSD VFD Instruments  ·  " + Effects.vfdPreset
                : "OSD Instruments  ·  " + (root.isDarkTheme ? "Osaka Jade" : "Rose Vellum")
            font.family: Config.appearance.font.family.mono
            font.pixelSize: 14
            font.weight: Font.Bold
            color: Colours.palette.m3onSurface
        }

        Row {
            id: instrumentRow
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 8
            spacing: 36

            Repeater {
                id: osdRepeater
                model: [
                    { tag: "VOL 68%", label: "Volume", glyph: "volume_up", reading: 0.68, muted: false },
                    { tag: "MUTED", label: "Volume", glyph: "volume_off", reading: 0.42, muted: true },
                    { tag: "LOW <1%", label: "Volume", glyph: "volume_up", reading: 0.004, muted: false },
                    { tag: "BRI 82%", label: "Brightness", glyph: "light_mode", reading: 0.82, muted: false },
                    { tag: "BRI 6%", label: "Brightness", glyph: "light_mode", reading: 0.06, muted: false }
                ]

                Column {
                    id: instCol
                    required property var modelData
                    required property int index
                    spacing: 8

                    Osd.Instrument {
                        objectName: "stageInstrument" + instCol.index
                        anchors.horizontalCenter: parent.horizontalCenter
                        label: instCol.modelData.label
                        glyph: instCol.modelData.glyph
                        reading: instCol.modelData.reading
                        muted: instCol.modelData.muted
                    }

                    Text {
                        visible: root.showOverlay
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: instCol.modelData.tag
                        font.family: Config.appearance.font.family.mono
                        font.pixelSize: 10
                        font.weight: Font.DemiBold
                        color: Colours.palette.m3onSurfaceVariant
                    }
                }
            }
        }
    }

    // Corner badge for standalone gallery PNG identification
    Rectangle {
        visible: root.showOverlay && root.showBadge
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 18
        width: badgeText.implicitWidth + 24
        height: badgeText.implicitHeight + 12
        radius: 5
        color: Qt.rgba(0.05, 0.08, 0.07, 0.82)
        border.width: 1
        border.color: Qt.rgba(0.68, 0.83, 0.73, 0.35)

        Text {
            id: badgeText
            anchors.centerIn: parent
            text: (root.titleLabel !== "" ? root.titleLabel : (root.scene + " · " + root.preset))
                + "  [" + root.backdropLabel + "]"
            font.family: Config.appearance.font.family.mono
            font.pixelSize: 12
            font.weight: Font.DemiBold
            color: "#D6D5BC"
        }
    }
}
