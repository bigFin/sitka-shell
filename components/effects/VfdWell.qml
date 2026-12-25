import QtQuick
import qs.services
import "../../utils/scripts/effectsDraft.mjs" as EffectsDraft

// Visual only; readouts and hit targets stay native and draw over the cavity.
Item {
    id: root
    enabled: false
    Accessible.ignored: true

    property bool active: Effects.vfdEnabled
    property string preset: Effects.vfdPreset
    property var values: Effects.vfdValues
    property real activity: 0.75
    property real radius: 2
    property url shaderUrl: "qrc:/sitka/shaders/vfd-display.frag.qsb"
    property bool allowSoftwareRenderer: false

    readonly property var uniforms: EffectsDraft.resolveVfdUniforms(preset, values)
    readonly property color phosphorColor: uniforms.phosphorColor
    readonly property color accentColor: uniforms.accentColor
    readonly property color wellColor: uniforms.wellColor
    readonly property color ghostColor: uniforms.ghostColor
    readonly property color dimColor: Qt.rgba(phosphorColor.r * 0.78 + wellColor.r * 0.22,
        phosphorColor.g * 0.78 + wellColor.g * 0.22, phosphorColor.b * 0.78 + wellColor.b * 0.22, 1)
    readonly property bool rendererSupported: allowSoftwareRenderer
        || (GraphicsInfo.api !== GraphicsInfo.Software && GraphicsInfo.api !== GraphicsInfo.Unknown
            && GraphicsInfo.api !== GraphicsInfo.Null)
    readonly property bool rendering: shaderLoader.active && shaderLoader.item !== null
        && shaderLoader.item.status !== ShaderEffect.Error && GraphicsInfo.api !== GraphicsInfo.Software

    onShaderUrlChanged: {
        // A Qt shader node can retain its compile error after a URL change.
        // Start with a fresh node and leave the fallback available meanwhile.
        if (shaderLoader) {
            shaderLoader.sourceComponent = null;
            shaderLoader.sourceComponent = effect;
        }
    }

    Loader {
        z: 1
        anchors.fill: parent
        active: root.active && root.uniforms.enabled && root.visible && !root.rendering
        sourceComponent: Rectangle {
            objectName: "vfdFallback"
            radius: root.radius
            color: root.wellColor
            border.width: 1
            border.color: "#080b0b"
            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Math.max(0, root.radius - 1)
                color: "transparent"
                border.width: 1
                border.color: Qt.rgba(root.phosphorColor.r, root.phosphorColor.g, root.phosphorColor.b, 0.12)
            }
        }
    }

    Loader {
        id: shaderLoader
        anchors.fill: parent
        active: root.active && root.uniforms.enabled && root.visible && root.opacity > 0
            && width > 2 && height > 2 && root.rendererSupported && String(root.shaderUrl).length > 0
        sourceComponent: effect
    }

    Component {
        id: effect
        ShaderEffect {
            objectName: "vfdShader"
            enabled: false
            visible: status !== ShaderEffect.Error
            readonly property vector4d phosphor: Qt.vector4d(root.uniforms.phosphorRgb[0], root.uniforms.phosphorRgb[1], root.uniforms.phosphorRgb[2], 0)
            readonly property vector4d well: Qt.vector4d(root.uniforms.wellRgb[0], root.uniforms.wellRgb[1], root.uniforms.wellRgb[2], 0)
            readonly property vector4d optics: Qt.vector4d(root.uniforms.glow, root.uniforms.grid, root.uniforms.ghost,
                Number.isFinite(root.activity) ? Math.max(0, Math.min(1, root.activity)) : 0)
            readonly property vector4d geometry: Qt.vector4d(width, height,
                Math.max(1, root.Window.window?.devicePixelRatio ?? Screen.devicePixelRatio), Math.max(0, root.radius))
            fragmentShader: root.shaderUrl
        }
    }
}
