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
import QtQuick
import QtQuick.Effects
import "../../utils/scripts/drawerState.js" as DrawerState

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

            mask: Region {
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

                    Item {
                        id: opaqueDrawerSurface
                        anchors.fill: parent
                        anchors.margins: Config.border.thickness
                        anchors.leftMargin: bar.implicitWidth
                        anchors.topMargin: bar.topInset

                        Launcher.Background {
                            wrapper: panels.launcher
                            x: (opaqueDrawerSurface.width - wrapper.width) / 2
                            y: opaqueDrawerSurface.height - wrapper.height
                            width: wrapper.width
                            height: wrapper.height
                        }

                        Dashboard.Background {
                            wrapper: panels.dashboard
                            x: (opaqueDrawerSurface.width - wrapper.width) / 2
                            y: 0
                            width: wrapper.width
                            height: wrapper.height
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
                        }
                    }

                    // Content (Bar, Panels, Interactions)
                    Interactions {
                        screen: scope.modelData
                        popouts: panels.popouts
                        visibilities: visibilities
                        panels: panels
                        bar: bar

                        Panels {
                            id: panels
                            trayAnchor: topBarLoader.item?.trayAnchor ?? 0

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
                            screen: scope.modelData
                            visibilities: scope.visibilities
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
                property string keyboardDrawer: ""
                property bool changingDrawer: false
                readonly property var enabledDrawers: ({ launcher: Config.launcher.enabled, session: Config.session.enabled, dashboard: Config.dashboard.enabled, utilities: true, trayOverflow: !!topBarLoader.item?.trayAvailable })
                readonly property string keyboardOwner: DrawerState.keyboardOwner(this, enabledDrawers)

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
                onTrayOverflowChanged: DrawerState.changed(this, enabledDrawers, "trayOverflow", Visibilities.claimKeyboard)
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
                        bar = savedOpen;
                }

                onBarPinnedChanged: {
                    Visibilities.setBarPinned(scope.modelData.name, barPinned);
                }

                onBarChanged: {
                    Visibilities.setBarOpen(scope.modelData.name, bar);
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
            active: Config.general.utilitiesCorner
            Utilities.CornerTrigger {
                targetScreen: scope.modelData
                visibilities: scope.visibilities
            }
        }
    }
}
