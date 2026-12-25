import qs.components
import qs.components.containers
import qs.components.effects
import qs.services
import "../../config"
import "../../utils/scripts/effectsDraft.mjs" as EffectsDraft
import "../../utils/scripts/keyboardActivation.js" as KeyboardActivation
import "../../utils/scripts/wallpaperUrl.mjs" as WallpaperUrl
import "../utilities/glassInk.mjs" as GlassInk
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root
    anchors.fill: parent

    property url shaderUrl: "qrc:/sitka/shaders/living-glass-shelf.frag.qsb"
    property bool allowSoftwareRenderer: false
    property bool advancedExpanded: false
    property string previewBackdrop: "desktop"
    property var draft: EffectsDraft.createEffectsDraft(Effects.appliedState)
    property string previewPreset: "off"
    property var previewValues: ({})
    property bool previewEnabled: false
    property bool dirty: false
    property bool canReset: false

    readonly property var presetIds: EffectsDraft.EFFECT_CATALOG.livingGlass.presets
    readonly property var parameters: EffectsDraft.EFFECT_CATALOG.livingGlass.parameters
    readonly property url wallpaperUrl: WallpaperUrl.wallpaperUrl(Wallpapers.current)
    readonly property bool usingDesktopImage: previewBackdrop === "desktop" && desktopWallpaperImage.status === Image.Ready
    readonly property var shelfInk: GlassInk.exposedInk(previewGlass.rendering, Colours.light)

    signal draftSynced()

    function ensureVisible(item: Item): void {
        scroll.cancelFlick();
        const top = item.mapToItem(scroll.contentItem, 0, 0).y;
        const target = top < scroll.contentY ? top : Math.max(scroll.contentY, Math.min(top, top + item.height - scroll.height));
        scroll.contentY = Math.max(0, Math.min(target, scroll.contentHeight - scroll.height));
    }

    function valuesDifferFromDefaults(presetId: string, vals: var): bool {
        const preset = EffectsDraft.LIVING_GLASS_PRESETS[presetId];
        if (!preset || !preset.enabled || !vals) return false;
        for (let i = 0; i < parameters.length; ++i) {
            const k = parameters[i].key;
            if (Math.abs((vals[k] ?? preset.defaults[k]) - preset.defaults[k]) > 1e-6) return true;
        }
        return false;
    }

    function syncFromDraft(): void {
        const p = draft.preview();
        previewPreset = p.preset;
        previewEnabled = p.enabled;
        previewValues = p.values;
        dirty = draft.isDirty();
        canReset = p.enabled && valuesDifferFromDefaults(p.preset, p.values);
        draftSynced();
    }

    function selectPreset(id: string): void { if (draft.selectPreset(id)) syncFromDraft(); }
    function adjustParam(key: string, value: real): void { if (draft.adjust(key, value)) syncFromDraft(); }
    function focusSelectedPreset(): void {
        const button = presetButtons.itemAt(presetIds.indexOf(previewPreset));
        if (button) button.forceActiveFocus();
    }

    function resetDraft(): void {
        if (!canReset || !draft.reset()) return;
        const hadFocus = resetButton.activeFocus;
        syncFromDraft();
        if (hadFocus) advancedToggle.forceActiveFocus();
    }

    function cancelDraft(): void {
        if (!dirty) return;
        const focused = root.Window.window?.activeFocusItem;
        draft = EffectsDraft.createEffectsDraft(Effects.appliedState);
        syncFromDraft();
        if (focused && !focused.enabled) focusSelectedPreset();
    }

    function applyDraft(): void {
        if (!dirty) return;
        const hadFocus = applyButton.activeFocus;
        const snapshot = draft.apply();
        syncFromDraft();
        Effects.apply(snapshot);
        if (hadFocus) focusSelectedPreset();
    }

    Keys.onEscapePressed: event => {
        // Leave a clean pane's Escape to the surrounding shell. A held key
        // that just canceled a draft must not also dismiss the window.
        event.accepted = root.dirty || event.isAutoRepeat;
        if (root.dirty) KeyboardActivation.invoke(event, root.cancelDraft);
    }

    Component.onCompleted: syncFromDraft()
    Connections {
        target: Effects
        function onAppliedStateChanged(): void {
            if (!root.dirty) {
                root.draft = EffectsDraft.createEffectsDraft(Effects.appliedState);
                root.syncFromDraft();
            }
        }
    }

    component PaneButton: StyledRect {
        id: btn
        required property string label
        property string accessibleName: label
        property bool radio: false
        property bool selected: false
        property bool prominent: false
        property bool actionEnabled: true
        signal activated()

        implicitHeight: Math.max(36, btnText.implicitHeight + 8)
        radius: Config.appearance.rounding.normal
        color: prominent && actionEnabled ? Colours.palette.m3primary
            : selected ? Colours.palette.m3primaryContainer : Colours.tPalette.m3surfaceContainerHigh
        opacity: actionEnabled ? 1.0 : 0.45; enabled: actionEnabled; enableFillets: false
        border.width: activeFocus ? 2 : 0
        border.color: prominent && actionEnabled ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
        activeFocusOnTab: actionEnabled
        Accessible.role: radio ? Accessible.RadioButton : Accessible.Button
        Accessible.name: accessibleName; Accessible.checkable: radio; Accessible.checked: radio && selected
        Accessible.onPressAction: fire()
        Keys.onReturnPressed: event => KeyboardActivation.invoke(event, fire)
        Keys.onEnterPressed: event => KeyboardActivation.invoke(event, fire)
        Keys.onSpacePressed: event => KeyboardActivation.invoke(event, fire)
        onActiveFocusChanged: if (activeFocus) root.ensureVisible(btn)
        function fire(): void { if (actionEnabled) activated(); }
        StyledText {
            objectName: "buttonLabel"
            id: btnText; anchors.centerIn: parent; width: Math.max(0, parent.width - 6)
            horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
            text: btn.label; font.bold: btn.selected || btn.prominent
            font.pointSize: contentCol.compact ? Config.appearance.font.size.small : Config.appearance.font.size.smaller
            color: btn.prominent && btn.actionEnabled ? Colours.palette.m3onPrimary
                : btn.selected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
        }
        StateLayer {
            disabled: !btn.actionEnabled; radius: btn.radius
            function onClicked(): void {
                btn.forceActiveFocus(Qt.MouseFocusReason);
                btn.fire();
            }
        }
    }

    StyledFlickable {
        id: scroll
        objectName: "effectsScroll"
        anchors.fill: parent; contentWidth: width; contentHeight: contentCol.height; clip: true
        flickableDirection: Flickable.VerticalFlick

        Column {
            id: contentCol
            width: parent.width; spacing: Config.appearance.spacing.normal; padding: Config.appearance.padding.large
            readonly property real innerWidth: Math.max(0, width - 2 * padding)
            readonly property bool compact: innerWidth < 260

            StyledText {
                text: qsTr("Living Glass"); font.bold: true
                color: Colours.palette.m3onSurface; font.pointSize: Config.appearance.font.size.large
            }
            StyledText {
                width: contentCol.innerWidth; wrapMode: Text.Wrap; color: Colours.palette.m3onSurfaceVariant
                text: qsTr("Frost and refract the wallpaper behind the top bar and Quick Settings.")
            }

            RowLayout {
                id: presetRow
                width: contentCol.innerWidth; spacing: Config.appearance.spacing.small
                Repeater {
                    id: presetButtons
                    model: root.presetIds
                    delegate: PaneButton {
                        required property string modelData
                        readonly property string presetLabel: EffectsDraft.LIVING_GLASS_PRESETS[modelData].label
                        objectName: "preset:" + modelData
                        Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1; Layout.minimumWidth: 0
                        radio: true; label: qsTr(presetLabel)
                        accessibleName: qsTr("Living Glass preset: %1").arg(label)
                        selected: root.previewPreset === modelData
                        onActivated: root.selectPreset(modelData)
                    }
                }
            }

            RowLayout {
                width: contentCol.innerWidth; spacing: Config.appearance.spacing.small
                StyledText {
                    visible: !contentCol.compact
                    Layout.fillWidth: true; Layout.minimumWidth: 0; wrapMode: Text.Wrap; text: qsTr("Preview"); font.bold: true
                    color: Colours.palette.m3onSurface
                    font.pointSize: Config.appearance.font.size.normal
                }
                Repeater {
                    model: [{ id: "desktop", label: qsTr("Desktop") }, { id: "bright", label: qsTr("Bright") }]
                    delegate: PaneButton {
                        required property var modelData
                        objectName: "backdrop:" + modelData.id
                        Layout.fillWidth: contentCol.compact
                        Layout.preferredWidth: 88
                        Layout.minimumWidth: 0; Layout.fillHeight: true
                        radio: true; label: modelData.label
                        accessibleName: qsTr("Preview backdrop: %1").arg(label)
                        selected: root.previewBackdrop === modelData.id
                        onActivated: root.previewBackdrop = modelData.id
                    }
                }
            }

            Rectangle {
                id: previewStage; objectName: "previewStage"
                width: contentCol.innerWidth
                height: Math.max(148, Math.min(220, Math.round(width * 0.57), Math.round(scroll.height * 0.46)))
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
                                x: (index - 2) * (previewStage.width / 7); y: -28
                                width: index % 3 === 0 ? 5 : 1; height: previewStage.height * 2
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
                        width: parent.width; height: previewStage.barHeight; color: Colours.tPalette.m3surface
                        Rectangle { anchors.left: parent.left; anchors.bottom: parent.bottom; width: parent.width - previewStage.drawerWidth; height: 1; color: Colours.palette.m3outlineVariant }
                    }
                    Rectangle {
                        x: parent.width - previewStage.drawerWidth; y: previewStage.barHeight
                        width: previewStage.drawerWidth; height: previewStage.drawerHeight
                        color: Colours.tPalette.m3surfaceContainer; border.width: 1; border.color: Colours.palette.m3outlineVariant
                    }
                }

                LivingGlassShelf {
                    id: previewGlass; objectName: "previewGlass"; anchors.fill: parent
                    active: root.previewEnabled; viewSize: Qt.size(previewStage.width, previewStage.height)
                    barHeight: previewStage.barHeight
                    drawerRect: Qt.rect(previewStage.width - previewStage.drawerWidth, previewStage.barHeight, previewStage.drawerWidth, previewStage.drawerHeight)
                    preset: root.previewPreset; values: root.previewValues; isDarkTheme: !(Colours.light ?? false)
                    feedItem: previewFeedLoader.item; shaderUrl: root.shaderUrl; allowSoftwareRenderer: root.allowSoftwareRenderer
                }

                Item {
                    objectName: "previewBarInk"
                    width: parent.width; height: previewStage.barHeight
                    Row {
                        anchors.left: parent.left; anchors.leftMargin: Config.appearance.padding.normal
                        anchors.verticalCenter: parent.verticalCenter; spacing: Config.appearance.spacing.small
                        Repeater {
                            model: previewStage.width < 260 ? ["1", "2"] : ["1", "2", "3", "4"]
                            StyledText { required property string modelData; text: modelData; Accessible.ignored: true; font.family: Config.appearance.font.family.mono; font.pointSize: Config.appearance.font.size.small; font.bold: modelData === "1"; color: root.shelfInk?.primary ?? (modelData === "1" ? Colours.interactionInk : Colours.palette.m3onSurface) }
                        }
                    }
                    StyledText { objectName: "previewClock"; anchors.centerIn: parent; text: "09:41"; Accessible.ignored: true; font.family: Config.appearance.font.family.mono; font.pointSize: Config.appearance.font.size.small; font.bold: true; color: root.shelfInk?.primary ?? Colours.palette.m3onSurface }
                    MaterialIcon { anchors.right: parent.right; anchors.rightMargin: Config.appearance.padding.normal; anchors.verticalCenter: parent.verticalCenter; text: "tune"; Accessible.ignored: true; color: root.shelfInk?.primary ?? Colours.palette.m3onSurface; font.pointSize: Config.appearance.font.size.normal }
                }

                Column {
                    objectName: "previewDrawerInk"
                    x: previewStage.width - previewStage.drawerWidth + Config.appearance.padding.normal
                    y: previewStage.barHeight + Config.appearance.padding.normal
                    width: Math.max(0, previewStage.drawerWidth - Config.appearance.padding.normal * 2)
                    spacing: Config.appearance.spacing.small
                    StyledText { objectName: "previewSettings"; width: parent.width; elide: Text.ElideRight; text: contentCol.compact ? qsTr("Settings") : qsTr("Quick Settings"); Accessible.ignored: true; font.pointSize: Config.appearance.font.size.small; font.bold: true; color: root.shelfInk?.secondary ?? Colours.palette.m3onSurface }
                    StyledText { width: parent.width; elide: Text.ElideRight; text: qsTr("Volume 62%"); Accessible.ignored: true; font.family: Config.appearance.font.family.mono; font.pointSize: Config.appearance.font.size.small; color: root.shelfInk?.primary ?? Colours.palette.m3onSurface }
                    Rectangle { width: parent.width; height: 4; color: Colours.palette.m3outlineVariant; Rectangle { width: parent.width * 0.62; height: parent.height; color: root.shelfInk?.primary ?? Colours.interactionInk } }
                    StyledText { visible: previewStage.drawerHeight >= 105; width: parent.width; elide: Text.ElideRight; text: qsTr("Wi-Fi connected"); Accessible.ignored: true; font.pointSize: Config.appearance.font.size.small; color: root.shelfInk?.secondary ?? Colours.palette.m3onSurfaceVariant }
                }

                Rectangle {
                    anchors.fill: parent; color: "transparent"
                    border.width: 1; border.color: Colours.palette.m3outlineVariant
                }
            }

            StyledText {
                objectName: "previewSourceLabel"
                width: contentCol.innerWidth; wrapMode: Text.Wrap
                font.pointSize: Config.appearance.font.size.small; color: Colours.palette.m3onSurfaceVariant
                text: root.previewBackdrop === "bright" ? qsTr("Bright sample")
                    : root.usingDesktopImage ? qsTr("Desktop wallpaper")
                    : desktopWallpaperImage.status === Image.Loading ? qsTr("Showing sample while wallpaper loads")
                    : qsTr("Desktop unavailable. Showing sample.")
            }

            StyledText {
                objectName: "previewRendererLabel"
                visible: root.previewEnabled && !previewGlass.rendering
                width: contentCol.innerWidth; wrapMode: Text.Wrap
                font.pointSize: Config.appearance.font.size.small; color: Colours.palette.m3onSurfaceVariant
                text: qsTr("Glass preview unavailable. Showing standard surfaces.")
            }

            StyledText {
                visible: root.dirty
                width: contentCol.innerWidth; wrapMode: Text.Wrap
                font.pointSize: Config.appearance.font.size.small; color: Colours.palette.m3onSurfaceVariant
                text: qsTr("Unapplied changes. Press Esc to cancel.")
            }

            StyledRect {
                id: advancedToggle; objectName: "advancedToggle"
                width: contentCol.innerWidth; height: 40; radius: Config.appearance.rounding.normal
                color: Colours.tPalette.m3surfaceContainerHigh; enableFillets: false
                border.width: activeFocus ? 2 : 0; border.color: Colours.palette.m3onSurface; activeFocusOnTab: true
                Accessible.role: Accessible.Button; Accessible.name: qsTr("Advanced")
                Accessible.checkable: true; Accessible.checked: root.advancedExpanded; Accessible.onPressAction: toggleAdvanced()
                Keys.onReturnPressed: event => KeyboardActivation.invoke(event, toggleAdvanced)
                Keys.onEnterPressed: event => KeyboardActivation.invoke(event, toggleAdvanced)
                Keys.onSpacePressed: event => KeyboardActivation.invoke(event, toggleAdvanced)
                onActiveFocusChanged: if (activeFocus) root.ensureVisible(advancedToggle)
                function toggleAdvanced(): void { root.advancedExpanded = !root.advancedExpanded; }

                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: Config.appearance.padding.normal; anchors.rightMargin: Config.appearance.padding.normal; spacing: Config.appearance.spacing.small
                    MaterialIcon { text: root.advancedExpanded ? "expand_more" : "chevron_right"; color: Colours.palette.m3onSurface; font.pointSize: Config.appearance.font.size.large }
                    StyledText { Layout.fillWidth: true; Layout.minimumWidth: 0; elide: Text.ElideRight; text: qsTr("Advanced"); font.bold: true; color: Colours.palette.m3onSurface }
                    StyledText { visible: !contentCol.compact; text: !root.previewEnabled ? qsTr("Off") : (root.canReset ? qsTr("Modified") : qsTr("Preset defaults")); font.pointSize: Config.appearance.font.size.small; color: Colours.palette.m3onSurfaceVariant }
                }
                StateLayer { radius: advancedToggle.radius; function onClicked(): void { advancedToggle.toggleAdvanced(); } }
            }

            StyledRect {
                id: advancedPanel; objectName: "advancedPanel"
                width: contentCol.innerWidth; visible: root.advancedExpanded
                height: visible ? slidersCol.implicitHeight + Config.appearance.padding.normal * 2 : 0
                radius: Config.appearance.rounding.normal; color: Colours.tPalette.m3surfaceContainerLow

                Column {
                    id: slidersCol
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                    anchors.margins: Config.appearance.padding.normal; spacing: Config.appearance.spacing.normal
                    Repeater {
                        model: root.parameters
                        delegate: Column {
                            id: paramRow; required property var modelData
                            width: slidersCol.width; spacing: Config.appearance.spacing.small / 2
                            function syncSlider(): void {
                                const target = root.previewEnabled && root.previewValues[modelData.key] !== undefined ? root.previewValues[modelData.key] : modelData.default;
                                if (Math.abs(paramSlider.value - target) > 1e-6) paramSlider.value = target;
                            }
                            Component.onCompleted: syncSlider()
                            Connections { target: root; function onDraftSynced(): void { paramRow.syncSlider(); } }
                            RowLayout {
                                width: parent.width
                                StyledText { Layout.fillWidth: true; Layout.minimumWidth: 0; wrapMode: Text.Wrap; text: qsTr(paramRow.modelData.label); color: root.previewEnabled ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant }
                                StyledText { objectName: "value:" + paramRow.modelData.key; text: Math.round(paramSlider.value * 100) + "%"; font.family: Config.appearance.font.family.mono; color: root.previewEnabled ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant }
                            }
                            Slider {
                                id: paramSlider; objectName: "slider:" + paramRow.modelData.key
                                width: parent.width; from: paramRow.modelData.min; to: paramRow.modelData.max
                                stepSize: paramRow.modelData.step; snapMode: Slider.SnapAlways
                                enabled: root.previewEnabled; opacity: enabled ? 1.0 : 0.45
                                activeFocusOnTab: enabled; Accessible.name: qsTr(paramRow.modelData.label)
                                onActiveFocusChanged: if (activeFocus) root.ensureVisible(paramRow)
                                onMoved: root.adjustParam(paramRow.modelData.key, value)
                            }
                        }
                    }
                }
            }

            RowLayout {
                width: contentCol.innerWidth; spacing: Config.appearance.spacing.small
                readonly property real buttonWidth: Math.max(0, Math.min(96, (width - 3 * spacing) / 3))
                PaneButton { id: resetButton; objectName: "resetButton"; Layout.fillHeight: true; Layout.preferredWidth: parent.buttonWidth; Layout.minimumWidth: 0; label: qsTr("Reset"); actionEnabled: root.canReset; onActivated: root.resetDraft() }
                Item { Layout.fillWidth: true }
                PaneButton { objectName: "cancelButton"; Layout.fillHeight: true; Layout.preferredWidth: parent.buttonWidth; Layout.minimumWidth: 0; label: qsTr("Cancel"); actionEnabled: root.dirty; onActivated: root.cancelDraft() }
                PaneButton { id: applyButton; objectName: "applyButton"; Layout.fillHeight: true; Layout.preferredWidth: parent.buttonWidth; Layout.minimumWidth: 0; label: qsTr("Apply"); prominent: true; actionEnabled: root.dirty; onActivated: root.applyDraft() }
            }
        }
    }
}
