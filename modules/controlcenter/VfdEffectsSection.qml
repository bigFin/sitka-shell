import qs.components
import qs.components.effects
import qs.services
import "../../config"
import "../../utils/scripts/effectsDraft.mjs" as EffectsDraft
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Column {
    id: root

    required property bool compact
    property var preview: ({ preset: "off", values: {}, enabled: false })
    property bool advancedExpanded: false
    readonly property var catalog: EffectsDraft.EFFECT_CATALOG.vfd
    readonly property bool canReset: preview.enabled && catalog.parameters.some(param =>
        Math.abs(preview.values[param.key] - EffectsDraft.VFD_PRESETS[preview.preset].defaults[param.key]) > 1e-6)

    signal focused(Item item)
    signal presetSelected(string preset)
    signal parameterAdjusted(string key, real value)
    signal resetRequested()

    function focusSelectedPreset(): void {
        presetButtons.itemAt(catalog.presets.indexOf(preview.preset))?.forceActiveFocus();
    }

    spacing: Config.appearance.spacing.normal

    StyledText {
        text: qsTr("VFD Instruments")
        font.bold: true
        font.pointSize: Config.appearance.font.size.large
    }

    StyledText {
        width: parent.width
        wrapMode: Text.Wrap
        text: qsTr("Give instrument readouts a smoked-glass well and glowing phosphor ink.")
        color: Colours.palette.m3onSurfaceVariant
    }

    GridLayout {
        width: parent.width
        columns: root.compact ? 2 : 4
        rowSpacing: Config.appearance.spacing.small
        columnSpacing: Config.appearance.spacing.small
        Repeater {
            id: presetButtons
            model: root.catalog.presets
            EffectsPaneButton {
                required property string modelData
                objectName: "vfdPreset:" + modelData
                Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 1; Layout.minimumWidth: 0
                compact: root.compact
                label: qsTr(EffectsDraft.VFD_PRESETS[modelData].label)
                accessibleName: qsTr("VFD preset: %1").arg(label)
                radio: true
                selected: root.preview.preset === modelData
                onActivated: root.presetSelected(modelData)
                onFocused: item => root.focused(item)
            }
        }
    }

    Rectangle {
        id: stage
        objectName: "vfdPreviewStage"
        width: parent.width; height: 100
        radius: Config.appearance.rounding.normal
        color: Colours.palette.m3surfaceContainerLow
        border.color: Colours.palette.m3outlineVariant
        readonly property color ink: root.preview.enabled ? well.phosphorColor : Colours.palette.m3onSurface
        Accessible.role: Accessible.StaticText
        Accessible.name: qsTr("Example readouts: 09:41, CPU 37 percent, volume 62 percent")

        VfdWell {
            id: well
            objectName: "vfdPreviewWell"
            anchors.fill: parent
            radius: stage.radius
            active: root.preview.enabled
            preset: root.preview.preset
            values: root.preview.values
            activity: 0.62
        }

        Column {
            anchors.centerIn: parent
            width: Math.max(0, Math.min(220, stage.width - 20))
            spacing: Config.appearance.spacing.small

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "09:41"; color: stage.ink
                font.family: Config.appearance.font.family.mono; font.pointSize: 19; font.bold: true
                Accessible.ignored: true
            }

            RowLayout {
                width: parent.width
                Repeater {
                    model: [qsTr("CPU 37%"), qsTr("VOL 62%")]
                    StyledText {
                        required property string modelData
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                        text: modelData; color: stage.ink
                        font.family: Config.appearance.font.family.mono
                        Accessible.ignored: true
                    }
                }
            }

            RowLayout {
                width: parent.width; spacing: 3
                Repeater {
                    model: 10
                    Rectangle {
                        required property int index
                        Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.minimumWidth: 0; Layout.preferredHeight: 6
                        radius: 1
                        color: index < 6 ? (root.preview.enabled && index === 5 ? well.accentColor : stage.ink)
                            : root.preview.enabled ? well.ghostColor : Colours.palette.m3outlineVariant
                    }
                }
            }
        }
    }

    EffectsPaneButton {
        id: advancedToggle
        objectName: "vfdAdvancedToggle"
        width: root.width; height: implicitHeight
        compact: root.compact
        label: root.advancedExpanded ? qsTr("▾ Advanced") : qsTr("▸ Advanced")
        accessibleName: qsTr("VFD advanced settings")
        Accessible.checkable: true; Accessible.checked: root.advancedExpanded
        onActivated: root.advancedExpanded = !root.advancedExpanded
        onFocused: item => root.focused(item)
    }

    Column {
        width: root.width
        visible: root.advancedExpanded
        spacing: Config.appearance.spacing.small
        Repeater {
            model: root.catalog.parameters
            Column {
                id: parameter
                required property var modelData
                width: root.width
                RowLayout {
                    width: parent.width
                    StyledText {
                        Layout.fillWidth: true; Layout.minimumWidth: 0; wrapMode: Text.Wrap
                        text: qsTr(parameter.modelData.label)
                    }
                    StyledText {
                        text: Math.round(slider.value * 100) + "%"
                        font.family: Config.appearance.font.family.mono
                    }
                }
                Slider {
                    id: slider
                    objectName: "vfdSlider:" + parameter.modelData.key
                    width: parent.width
                    from: parameter.modelData.min; to: parameter.modelData.max; stepSize: parameter.modelData.step
                    snapMode: Slider.SnapAlways
                    enabled: root.preview.enabled; opacity: enabled ? 1 : 0.45
                    value: root.preview.values[parameter.modelData.key] ?? parameter.modelData.default
                    activeFocusOnTab: enabled
                    Accessible.name: qsTr(parameter.modelData.label)
                    onMoved: root.parameterAdjusted(parameter.modelData.key, value)
                    onActiveFocusChanged: if (activeFocus) root.focused(parameter)
                }
            }
        }
        EffectsPaneButton {
            objectName: "vfdResetButton"
            width: root.width; height: implicitHeight
            compact: root.compact
            label: qsTr("Reset VFD settings")
            actionEnabled: root.canReset
            onActivated: {
                const hadFocus = activeFocus;
                root.resetRequested();
                if (hadFocus) advancedToggle.forceActiveFocus();
            }
            onFocused: item => root.focused(item)
        }
    }
}
