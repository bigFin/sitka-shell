pragma ComponentBehavior: Bound

import qs.components
import qs.components.containers
import qs.components.effects
import qs.services
import "../../config"
import qs.modules.bar
import qs.modules.launcher as Launcher
import qs.modules.dashboard as Dashboard
import qs.modules.utilities as Utilities
import Quickshell
import Quickshell.Wayland
import Sitka
import QtQuick
import QtQuick.Effects
import "../../utils/scripts/drawerState.js" as DrawerState
import "../../utils/scripts/wallpaperUrl.mjs" as WallpaperUrl

Variants {
    model: Quickshell.screens

    Scope {
        id: scope

        required property ShellScreen modelData
        property string screenName: modelData.name
        Component.onCompleted: screenName = modelData.name

        // Aliases for components defined in StyledWindow, needed by sibling components
        property alias visibilities: visibilities
        property alias bar: bar

        Exclusions {
            screen: scope.modelData
            bar: scope.bar
        }

        StyledWindow {
            id: win

            screen: scope.modelData
            name: "drawers"
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            WlrLayershell.keyboardFocus: visibilities.keyboardOwner !== "" ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            // A keyboard handoff can leave the old drawer visually unchanged.
            // Schedule a frame on this surface to apply its pending layer state.
            WlrLayershell.onKeyboardFocusChanged: win.contentItem.Window.window?.update()

            // A keyboard-opened dashboard dismisses on an outside press. A
            // pinned dashboard instead lets the application receive that press.
            readonly property bool dashboardModal: bar.topLayout && visibilities.keyboardOwner === "dashboard"
            mask: dashboardModal ? outsideRegion : drawerRegion
            Region { id: outsideRegion; width: win.width; height: win.height }
            Region {
                id: drawerRegion
                x: panels.x
                y: panels.y
                width: panels.width
                height: panels.height
                intersection: Intersection.Xor

                regions: regions.instances
            }

            anchors.top: true
            anchors.bottom: true
            anchors.left: true
            anchors.right: true

            Variants {
                id: regions

                model: panels.children

                Region {
                    required property Item modelData

                    x: modelData.x + panels.x
                    y: modelData.y + panels.y
                    width: modelData.width
                    height: modelData.height
                    intersection: Intersection.Subtract
                }
            }


            StyledRect {
                anchors.fill: parent
                dithered: false // A dimming scrim, not a themed surface.
                opacity: visibilities.session && Config.session.enabled ? 1 : 0
                color: Qt.alpha(Colours.palette.m3scrim, Colours.transparency.scrim)

                Behavior on opacity {
                    Anim {}
                }
            }

            // Global Shader Wrapper
            Item {
                id: globalShaderWrapper
                anchors.fill: parent
                readonly property bool shaderOverlayActive: Config.appearance.shaders.enabled && Config.appearance.shaders.customShader !== "" && Config.appearance.shaders.performanceMode === "dynamic"

                Loader {
                    id: shellShaderLoader
                    anchors.fill: parent
                    active: globalShaderWrapper.shaderOverlayActive
                    asynchronous: true

                    sourceComponent: ShellShader {
                        anchors.fill: parent
                        visible: shaderActive && resolvedShaderPath !== ""
                        source: shaderSource
                    }
                }

                ShaderEffectSource {
                    id: shaderSource
                    anchors.fill: parent
                    sourceItem: globalShaderWrapper.shaderOverlayActive ? uiContent : null
                    hideSource: shellShaderLoader.item?.visible ?? false
                    live: shellShaderLoader.item?.visible ?? false
                    visible: false
                }

                // The Actual UI Content
                Item {
                    id: uiContent
                    anchors.fill: parent

                    // Paint behind every drawer, outside the panel-derived input mask.
                    BarCast {
                        visible: Colours.sunTopDrawer && !livingGlassShelf.rendering
                        y: bar.topInset
                        width: parent.width
                        dockEdges: topBarLoader.item?.dockEdges ?? Qt.point(width, width)
                    }

                    Item {
                        id: opaqueDrawerSurface
                        anchors.fill: parent
                        anchors.margins: Config.border.thickness
                        anchors.leftMargin: bar.implicitWidth
                        anchors.topMargin: bar.topInset

                        Launcher.Background {
                            id: launcherBg
                            wrapper: panels.launcher
                            x: (opaqueDrawerSurface.width - wrapper.width) / 2
                            y: opaqueDrawerSurface.height - wrapper.height
                            width: wrapper.width
                            height: wrapper.height
                            textureHub: wallpaperHub
                            viewSize: wallpaperHub.viewSize
                            surfaceOrigin: Qt.point(opaqueDrawerSurface.x + x, opaqueDrawerSurface.y + y)
                            glassActive: Effects.livingGlassEnabled
                            glassPreset: Effects.livingGlassPreset
                            glassValues: Effects.livingGlassValues
                            isDarkTheme: !Colours.light
                        }
                    }

                    // The top bar supplies its own material. Keep the dock's shadow
                    // and hidden-frame bridge below it, including at partial height.
                    Item {
                        anchors.fill: parent
                        anchors.topMargin: bar.topInset
                        clip: bar.topLayout

                        Dashboard.Background {
                            id: dashboardPlate
                            wrapper: panels.dashboard
                            x: opaqueDrawerSurface.x + (opaqueDrawerSurface.width - wrapper.width) / 2
                            width: wrapper.width
                            height: wrapper.height
                            textureHub: wallpaperHub
                            viewSize: wallpaperHub.viewSize
                            surfaceOrigin: Qt.point(x, bar.topInset + y)
                            glassActive: bar.topLayout && Effects.livingGlassEnabled
                            glassPreset: Effects.livingGlassPreset
                            glassValues: Effects.livingGlassValues
                            isDarkTheme: !Colours.light
                        }
                    }

                    Border {
                        bar: bar
                    }

                    // Backgrounds
                    Item {
                        anchors.fill: parent

                        Backgrounds {
                            panels: panels
                            bar: bar
                            textureHub: wallpaperHub
                            viewSize: wallpaperHub.viewSize
                            glassActive: Effects.livingGlassEnabled
                            glassPreset: Effects.livingGlassPreset
                            glassValues: Effects.livingGlassValues
                            isDarkTheme: !Colours.light
                        }
                    }

                    WallpaperFeed {
                        id: wallpaperFeed
                        visible: false
                        // An external wallpaper manager can own the feed even when
                        // Sitka's built-in renderer is off.
                        active: wallpaperHub.active && wallpaperHub.rendererSupported
                        feedDir: Papertoy.runtimeFeedDir
                        outputName: scope.screenName
                    }

                    WallpaperTextureHub {
                        id: wallpaperHub
                        active: (livingGlassShelf.active && livingGlassShelf.visible && livingGlassShelf.height > 2)
                            || launcherBg.glassDemand || dashboardPlate.glassDemand
                            || (Effects.livingGlassEnabled && (visibilities.audio || visibilities.trayOverflow
                                || visibilities.osd || (panels.osd.visible && panels.osd.width > 0)
                                || Notifs.popups.length > 0 || panels.notifications.visible))
                        viewSize: Qt.size(uiContent.width, uiContent.height)
                        wallpaperSource: WallpaperUrl.wallpaperUrl(Wallpapers.current)
                        feedItem: wallpaperFeed
                    }

                    LivingGlassShelf {
                        id: livingGlassShelf
                        readonly property bool attachedDrawer: panels.utilitiesTop && panels.utilities.height > 0
                        x: 0
                        y: 0
                        width: uiContent.width
                        height: bar.topInset + (attachedDrawer ? panels.utilities.height : 0)
                        active: bar.topLayout && Effects.livingGlassEnabled
                        viewSize: wallpaperHub.viewSize
                        barHeight: bar.topInset
                        drawerRect: attachedDrawer
                            ? Qt.rect(panels.x + panels.utilities.x, bar.topInset, panels.utilities.width, panels.utilities.height)
                            // Only the utilities extend the shelf's paint bounds. The separate
                            // dashboard plate just masks the bar's lip across its top contact.
                            : dashboardPlate.glassRendering
                            ? Qt.rect(dashboardPlate.x - dashboardPlate.shoulderSize, bar.topInset,
                                dashboardPlate.width + 2 * dashboardPlate.shoulderSize, dashboardPlate.height)
                            : Qt.rect(0, 0, 0, 0)
                        preset: Effects.livingGlassPreset
                        values: Effects.livingGlassValues
                        isDarkTheme: !Colours.light
                        textureHub: wallpaperHub
                    }

                    // Content (Bar, Panels, Interactions)
                    Interactions {
                        screen: scope.modelData
                        popouts: panels.popouts
                        visibilities: visibilities
                        panels: panels
                        bar: bar

                        MouseArea {
                            id: outsidePress
                            anchors.fill: parent
                            enabled: win.dashboardModal
                            onPressed: event => {
                                const panel = panels.dashboard;
                                if (!panel.contains(panel.mapFromItem(outsidePress, event.x, event.y)))
                                    panel.setPointerOpen(false);
                            }
                        }

                        Panels {
                            id: panels
                            trayAnchor: topBarLoader.item?.trayAnchor ?? 0
                            trayListItems: topBarLoader.item?.trayListItems ?? []
                            inlineMenuItem: topBarLoader.item?.menuItem ?? null

                            audioAnchor: topBarLoader.item?.audioAnchor ?? 0
                            settingsAnchor: topBarLoader.item?.settingsAnchor ?? width
                            utilitiesTop: topBarLoader.item?.settingsEntryVisible ?? false
                            dashboardHandleActive: topBarLoader.item?.dashboardHandleActive ?? false
                            glassSurface: livingGlassShelf.rendering
                            launcherGlassSurface: launcherBg.glassRendering
                            dashboardGlassSurface: dashboardPlate.glassRendering
                            textureHub: wallpaperHub
                            viewSize: wallpaperHub.viewSize
                            glassActive: Effects.livingGlassEnabled
                            glassPreset: Effects.livingGlassPreset
                            glassValues: Effects.livingGlassValues
                            isDarkTheme: !Colours.light

                            screen: scope.modelData
                            visibilities: visibilities
                            bar: bar
                        }

                        BarWrapper {
                            id: bar

                            anchors.top: parent.top
                            anchors.bottom: parent.bottom

                            screen: scope.modelData
                            visibilities: visibilities
                            popouts: panels.popouts

                            Component.onCompleted: Visibilities.registerBar(scope.modelData, this)
                            Component.onDestruction: Visibilities.unregisterBar(this)
                        }
                    }

                    Loader {
                        id: topBarLoader
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: bar.topInset
                        active: bar.topLayout
                        sourceComponent: TopBar {
                            id: topBar
                            screen: scope.modelData
                            visibilities: scope.visibilities
                            glassSurface: livingGlassShelf.rendering
                            onBackgroundPressed: if (win.dashboardModal) panels.dashboard.setPointerOpen(false)
                            Dashboard.PullHandle {
                                id: handle
                                readonly property real room: topBar.dashboardGap.y - topBar.dashboardGap.x
                                width: Math.max(0, Math.min(72, room))
                                height: parent.height
                                x: Math.max(topBar.dashboardGap.x, Math.min((parent.width - width) / 2, topBar.dashboardGap.y - width))
                                visible: Config.dashboard.enabled && width >= 28
                                threshold: Config.dashboard.dragThreshold
                                description: scope.visibilities.dashboard ? qsTr("Hide dashboard") : qsTr("Show dashboard")
                                onTapped: panels.dashboard.setPointerOpen(!scope.visibilities.dashboard)
                                onPulled: down => panels.dashboard.setPointerOpen(down)
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: Math.min(24, parent.width); height: 3; radius: 1.5
                                    color: handle.containsMouse || scope.visibilities.dashboard ? Colours.palette.m3onSurface : Colours.palette.m3outline
                                }
                            }
                            readonly property bool dashboardHandleActive: handle.containsMouse || handle.pressed
                            // Restore the outline once the retracting plate no longer paints a pixel.
                            dockEdges: Math.round(dashboardPlate.height * (Window.window?.devicePixelRatio ?? 1)) > 0
                                ? Qt.point(dashboardPlate.x - dashboardPlate.dockOverhang, dashboardPlate.x + dashboardPlate.width + dashboardPlate.dockOverhang)
                                : Qt.point(width, width)
                        }
                    }
                }
            }

            PersistentProperties {
                id: visibilities

                property bool barPinned: Config.bar.persistent
                property bool barShowOnHover: Config.bar.showOnHover
                property int barHoverThreshold: Config.bar.hoverThreshold
                property bool bar
                property bool osd
                property bool session
                property bool launcher
                property bool dashboard
                property bool utilities
                property bool trayOverflow
                readonly property bool usageSelected: dashboard && panels.dashboard.expanded && panels.dashboard.state.currentTab === panels.dashboard.usageTab
                property bool audio
                property string keyboardDrawer: ""
                property bool changingDrawer: false
                readonly property var enabledDrawers: ({ launcher: Config.launcher.enabled, session: Config.session.enabled, dashboard: Config.dashboard.enabled, utilities: true, trayOverflow: !!topBarLoader.item?.trayAvailable, audio: !!topBarLoader.item && Config.bar.status.showAudio })
                readonly property string keyboardOwner: DrawerState.keyboardOwner(this, enabledDrawers)

                function toggleTrayApps(): void { topBarLoader.item?.toggleTrayList(false); }
                function toggleUsage(): void { panels.dashboard.toggleUsage(); }

                function setDrawer(drawer: string, open: bool, intent: string): void {
                    DrawerState.setDrawer(this, enabledDrawers, drawer, open, intent, Visibilities.claimKeyboard);
                }

                onEnabledDrawersChanged: {
                    for (const drawer of DrawerState.focusDrawers) {
                        if (!enabledDrawers[drawer])
                            setDrawer(drawer, false, "explicit");
                    }
                }

                onLauncherChanged: DrawerState.changed(this, enabledDrawers, "launcher", Visibilities.claimKeyboard)
                onSessionChanged: DrawerState.changed(this, enabledDrawers, "session", Visibilities.claimKeyboard)
                onDashboardChanged: DrawerState.changed(this, enabledDrawers, "dashboard", Visibilities.claimKeyboard)
                onUtilitiesChanged: DrawerState.changed(this, enabledDrawers, "utilities", Visibilities.claimKeyboard)
                onTrayOverflowChanged: {
                    if (!trayOverflow && topBarLoader.item) topBarLoader.item.menuItem = null;
                    DrawerState.changed(this, enabledDrawers, "trayOverflow", Visibilities.claimKeyboard);
                }

                onAudioChanged: DrawerState.changed(this, enabledDrawers, "audio", Visibilities.claimKeyboard)
                Component.onDestruction: Visibilities.unload(scope.screenName, this)

                Component.onCompleted: {
                    // Reloaded visibility is not a new explicit input request.
                    keyboardDrawer = "";
                    changingDrawer = false;
                    Visibilities.load(scope.modelData, this);

                    const savedPinned = Visibilities.getBarPinned(scope.modelData.name);
                    if (savedPinned !== null)
                        barPinned = savedPinned;

                    const savedOpen = Visibilities.getBarOpen(scope.modelData.name);
                    if (savedOpen !== null)
                        visibilities.bar = savedOpen;

                    panels.dashboard.restorePin();
                }

                onBarPinnedChanged: {
                    Visibilities.setBarPinned(scope.screenName, barPinned);
                }

                onBarChanged: {
                    Visibilities.setBarOpen(scope.screenName, visibilities.bar);
                }
            }
        }
        // Corner trigger for "corner" reveal mode - separate layer-shell surface
        CornerTrigger {
            targetScreen: scope.modelData
            visibilities: scope.visibilities
            barVisible: scope.bar.topLayout || scope.bar.shouldBeVisible
        }

        // Bottom-right corner trigger for utilities panel
        LazyLoader {
            active: Config.general.utilitiesCorner && !panels.utilitiesTop
            Utilities.CornerTrigger {
                targetScreen: scope.modelData
                visibilities: scope.visibilities
            }
        }
    }
}
