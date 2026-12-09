import qs.components
import qs.components.containers
import qs.components.effects
import qs.services
import "../../config"
import "../../utils/scripts/effectsDraft.mjs" as EffectsDraft
import "../../utils/scripts/keyboardActivation.js" as KeyboardActivation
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
    readonly property bool hasDesktopWallpaper: Boolean(Wallpapers.current && Wallpapers.current.trim().length > 0)
    readonly property url wallpaperUrl: {
        const raw = (Wallpapers.current || "").trim();
        return !raw ? "" : (raw.indexOf("://") >= 0 ? raw : "file://" + raw);
    }

    signal draftSynced()

    function ensureVisible(item: Item): void {
        scroll.cancelFlick();
        const top = item.mapToItem(scroll.contentItem, 0, 0).y;
        if (top < scroll.contentY) scroll.contentY = top;
        else if (top + item.height > scroll.contentY + scroll.height)
            scroll.contentY = Math.min(top, top + item.height - scroll.height);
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
    function resetDraft(): void { if (canReset && draft.reset()) syncFromDraft(); }
    function cancelDraft(): void { if (dirty) { draft.cancel(); syncFromDraft(); } }
    function applyDraft(): void {
        if (!dirty) return;
        const snapshot = draft.apply();
        syncFromDraft();
        Effects.apply(snapshot);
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

        implicitWidth: Math.max(84, btnText.implicitWidth + Config.appearance.padding.large * 2)
        implicitHeight: 38; radius: Config.appearance.rounding.normal
        color: prominent && actionEnabled ? Colours.palette.m3primary
            : selected ? Colours.palette.m3primaryContainer : Colours.tPalette.m3surfaceContainerHigh
        opacity: actionEnabled ? 1.0 : 0.45; enabled: actionEnabled; enableFillets: false
        border.width: activeFocus ? 2 : 0
        border.color: prominent ? Colours.palette.m3onSurface
            : selected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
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
            id: btnText; anchors.centerIn: parent; text: btn.label; font.bold: btn.selected || btn.prominent
            color: btn.prominent && btn.actionEnabled ? Colours.palette.m3onPrimary
                : btn.selected ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
        }
        StateLayer { disabled: !btn.actionEnabled; radius: btn.radius; function onClicked(): void { btn.fire(); } }
    }

    StyledFlickable {
        id: scroll
        anchors.fill: parent; contentHeight: contentCol.height; clip: true

        Column {
            id: contentCol
            width: parent.width; spacing: Config.appearance.spacing.normal; padding: Config.appearance.padding.large
            readonly property real innerWidth: Math.max(200, width - 2 * padding)

            StyledText {
                text: qsTr("Living Glass"); font.bold: true
                color: Colours.palette.m3onSurface; font.pointSize: Config.appearance.font.size.large
            }
            StyledText {
                width: contentCol.innerWidth; wrapMode: Text.WordWrap; color: Colours.palette.m3onSurfaceVariant
                text: qsTr("Refracts and frosts only the desktop wallpaper behind the top bar and Quick Settings. Off by default; leaving it Off keeps stock Osaka Jade untouched.")
            }

            Row {
                id: presetRow
                width: contentCol.innerWidth; spacing: Config.appearance.spacing.small
                Repeater {
                    model: root.presetIds
                    delegate: PaneButton {
                        required property string modelData
                        readonly property string presetLabel: EffectsDraft.LIVING_GLASS_PRESETS[modelData].label
                        objectName: "preset:" + modelData
                        width: (presetRow.width - (root.presetIds.length - 1) * presetRow.spacing) / root.presetIds.length
                        height: 40; radio: true; label: qsTr(presetLabel)
                        accessibleName: qsTr("Living Glass preset: %1").arg(presetLabel)
                        selected: root.previewPreset === modelData
                        onActivated: root.selectPreset(modelData)
                    }
                }
            }

            RowLayout {
                width: contentCol.innerWidth; spacing: Config.appearance.spacing.small
                StyledText {
                    Layout.fillWidth: true; text: qsTr("Preview"); font.bold: true
                    color: Colours.palette.m3onSurface; font.pointSize: Config.appearance.font.size.normal
                }
                Row {
                    spacing: Config.appearance.spacing.small
                    Repeater {
                        model: [{ id: "desktop", label: "Desktop" }, { id: "bright", label: "Bright" }]
                        delegate: PaneButton {
                            required property var modelData
                            objectName: "backdrop:" + modelData.id
                            width: 84; height: 30; radio: true; label: qsTr(modelData.label)
                            accessibleName: qsTr("Preview backdrop: %1").arg(modelData.label)
                            selected: root.previewBackdrop === modelData.id
                            onActivated: root.previewBackdrop = modelData.id
                        }
                    }
                }
            }

            Rectangle {
                id: previewStage; objectName: "previewStage"
                width: contentCol.innerWidth; height: 204
                radius: Config.appearance.rounding.normal; color: "#182926"
                border.width: 1; border.color: Colours.palette.m3outlineVariant; clip: true
                readonly property real barHeight: 32
                readonly property real drawerWidth: Math.min(220, Math.round(width * 0.56))
                readonly property real drawerHeight: 144

                Item {
                    id: previewBackdropLayer; anchors.fill: parent
                    Rectangle {
                        objectName: "desktopFallbackBackdrop"; anchors.fill: parent
                        visible: root.previewBackdrop === "desktop" && (!root.hasDesktopWallpaper || desktopWallpaperImage.status !== Image.Ready)
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: "#152623" }
                            GradientStop { position: 0.5; color: "#284c45" }
                            GradientStop { position: 0.82; color: "#4e7c6d" }
                            GradientStop { position: 1.0; color: "#1d322e" }
                        }
                        Rectangle { x: parent.width * 0.12; y: parent.height * 0.18; width: parent.width * 0.42; height: parent.height * 0.52; radius: width / 2; color: "#7aa896"; opacity: 0.22 }
                    }
                    Image {
                        id: desktopWallpaperImage; objectName: "desktopWallpaperImage"; anchors.fill: parent
                        visible: root.previewBackdrop === "desktop" && root.hasDesktopWallpaper
                        source: root.previewBackdrop === "desktop" ? root.wallpaperUrl : ""
                        fillMode: Image.PreserveAspectCrop; asynchronous: true
                    }
                    Rectangle {
                        objectName: "brightBackdrop"; anchors.fill: parent; visible: root.previewBackdrop === "bright"
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: "#ffffff" }
                            GradientStop { position: 0.55; color: "#edf4f0" }
                            GradientStop { position: 1.0; color: "#dbe8e1" }
                        }
                        Repeater {
                            model: 6
                            Rectangle { required property int index; x: index * (previewStage.width / 6); width: 2; height: previewStage.height; color: "#bfd3ca"; opacity: 0.55 }
                        }
                        Rectangle { x: previewStage.width * 0.54; y: 12; width: previewStage.width * 0.38; height: previewStage.height * 0.72; color: "#ffffff"; opacity: 0.85 }
                    }
                }

                Loader {
                    id: syntheticFeedLoader
                    active: root.previewEnabled && previewGlass.rendererSupported && (root.previewBackdrop === "bright" || !root.hasDesktopWallpaper)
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
                    wallpaperSource: root.previewBackdrop === "desktop" ? root.wallpaperUrl : ""
                    feedItem: syntheticFeedLoader.item; shaderUrl: root.shaderUrl; allowSoftwareRenderer: root.allowSoftwareRenderer
                }

                Item {
                    width: parent.width; height: previewStage.barHeight
                    Row {
                        anchors.left: parent.left; anchors.leftMargin: Config.appearance.padding.normal
                        anchors.verticalCenter: parent.verticalCenter; spacing: Config.appearance.spacing.small
                        Repeater {
                            model: ["1", "2", "3", "4"]
                            StyledText { required property string modelData; text: modelData; font.family: Config.appearance.font.family.mono; font.bold: modelData === "1"; color: modelData === "1" ? Colours.interactionInk : Colours.palette.m3onSurface }
                        }
                    }
                    StyledText { anchors.centerIn: parent; text: "09:41"; font.family: Config.appearance.font.family.mono; font.bold: true; color: Colours.palette.m3onSurface }
                    MaterialIcon { anchors.right: parent.right; anchors.rightMargin: Config.appearance.padding.normal; anchors.verticalCenter: parent.verticalCenter; text: "tune"; color: Colours.palette.m3onSurface; font.pointSize: Config.appearance.font.size.normal }
                }

                Column {
                    x: previewStage.width - previewStage.drawerWidth + Config.appearance.padding.normal
                    y: previewStage.barHeight + Config.appearance.padding.normal
                    width: previewStage.drawerWidth - Config.appearance.padding.normal * 2
                    spacing: Config.appearance.spacing.small
                    StyledText { text: qsTr("Quick Settings"); font.bold: true; color: Colours.palette.m3onSurface }
                    StyledText { text: qsTr("Volume 62%"); font.family: Config.appearance.font.family.mono; font.pointSize: Config.appearance.font.size.small; color: Colours.palette.m3onSurface }
                    Rectangle { width: parent.width; height: 4; color: Colours.palette.m3outlineVariant; Rectangle { width: parent.width * 0.62; height: parent.height; color: Colours.interactionInk } }
                    StyledText { text: qsTr("Wi-Fi · Connected"); font.pointSize: Config.appearance.font.size.small; color: Colours.palette.m3onSurfaceVariant }
                }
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
                    StyledText { Layout.fillWidth: true; text: qsTr("Advanced"); font.bold: true; color: Colours.palette.m3onSurface }
                    StyledText { text: !root.previewEnabled ? qsTr("Off") : (root.canReset ? qsTr("Modified") : qsTr("Preset defaults")); font.pointSize: Config.appearance.font.size.small; color: Colours.palette.m3onSurfaceVariant }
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
                                StyledText { Layout.fillWidth: true; text: qsTr(paramRow.modelData.label); color: root.previewEnabled ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant }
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
                PaneButton { objectName: "resetButton"; label: qsTr("Reset"); actionEnabled: root.canReset; onActivated: root.resetDraft() }
                Item { Layout.fillWidth: true }
                PaneButton { objectName: "cancelButton"; label: qsTr("Cancel"); actionEnabled: root.dirty; onActivated: root.cancelDraft() }
                PaneButton { objectName: "applyButton"; label: qsTr("Apply"); prominent: true; actionEnabled: root.dirty; onActivated: root.applyDraft() }
            }
        }
    }
}
