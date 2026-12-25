import QtQuick
import "../../utils/scripts/effectsDraft.mjs" as EffectsDraft

// Only the plate's bounds are shaded; both textures are owned by the output hub.
Item {
    id: root

    enabled: false

    property bool active: false
    property var textureHub: null
    property size viewSize: textureHub?.viewSize ?? Qt.size(width, height)
    property point surfaceOrigin: Qt.point(x, y)
    property string dockEdge: "none"
    property real cornerRadius: uniforms.cornerRadius
    property real topRightChamfer: 0
    property real shoulderWidth: 0 // Top dock only; included in the plate's bounds.
    property string preset: "off"
    property var values: ({})
    property bool isDarkTheme: true
    property url shaderUrl: "qrc:/sitka/shaders/living-glass-plate.frag.qsb"

    readonly property var uniforms: EffectsDraft.resolveLivingGlassUniforms(preset, values, { isDarkTheme: isDarkTheme })
    readonly property real effectiveRadius: Math.max(0, Math.min(cornerRadius,
        dockEdge === "right" ? width : (width - (dockEdge === "top" ? 2 * shoulderWidth : 0)) / 2,
        dockEdge === "none" || dockEdge === "right" ? height / 2 : height))
    readonly property bool rendering: shaderLoader.item !== null && shaderLoader.item.status !== ShaderEffect.Error

    Loader {
        id: shaderLoader
        anchors.fill: parent
        active: root.active && root.visible && root.opacity > 0 && root.width > 0 && root.height > 0
            && root.uniforms.enabled && String(root.shaderUrl).length > 0
            && Boolean(root.textureHub?.rendererSupported && root.textureHub?.sourceReady)

        sourceComponent: ShaderEffect {
            enabled: false
            visible: status !== ShaderEffect.Error

            readonly property var wallpaper: root.textureHub?.activeWallpaperTexture ?? null
            readonly property real hasUnderlay: root.textureHub?.liveFeedReady && root.textureHub?.staticWallpaperReady ? 1 : 0
            readonly property var underlay: hasUnderlay ? root.textureHub.staticTexture : wallpaper
            readonly property vector2d effectSize: Qt.vector2d(width, height)
            readonly property vector2d viewSize: Qt.vector2d(root.viewSize.width, root.viewSize.height)
            readonly property vector2d surfaceOrigin: Qt.vector2d(root.surfaceOrigin.x, root.surfaceOrigin.y)
            readonly property vector2d edgeShape: Qt.vector2d(
                root.dockEdge === "top" ? 1 : root.dockEdge === "bottom" ? -1 : root.dockEdge === "right" ? 2 : 0,
                root.dockEdge === "top" ? root.shoulderWidth : root.dockEdge === "right" ? 0 : root.topRightChamfer)
            readonly property vector4d barTint: root.vector(root.uniforms.barTint)
            readonly property vector4d drawerTint: root.vector(root.uniforms.drawerTint)
            readonly property vector4d optics: root.vector(root.uniforms.optics)
            readonly property vector4d glassParams: Qt.vector4d(root.uniforms.frost, root.effectiveRadius,
                Math.max(1, root.Window.window?.devicePixelRatio ?? 1), root.uniforms.inkLimitStrength)
            readonly property vector4d rimAndLift: Qt.vector4d(root.uniforms.rimRgb[0], root.uniforms.rimRgb[1],
                root.uniforms.rimRgb[2], root.uniforms.inkLiftStrength)

            fragmentShader: root.shaderUrl
            onStatusChanged: {
                if (status === ShaderEffect.Error)
                    console.warn("LivingGlassPlate shader error:", log);
            }
        }
    }

    function vector(values: var): vector4d {
        return Qt.vector4d(values[0], values[1], values[2], values[3]);
    }
}
