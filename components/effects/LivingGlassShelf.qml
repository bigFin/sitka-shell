import QtQuick
import "../../utils/scripts/effectsDraft.mjs" as EffectsDraft

// Single-pass Living Glass surface for the top bar and attached drawer.
// Purely visual: never accepts input and allocates no textures while inactive.
Item {
    id: root

    enabled: false

    property bool active: false
    property size viewSize: Qt.size(width, height)
    property real barHeight: 32
    property rect drawerRect: Qt.rect(0, 0, 0, 0)
    property string preset: "off"
    property var values: ({})
    property bool isDarkTheme: true
    property url wallpaperSource: ""
    property var feedItem: null
    property var textureHub: null
    property url shaderUrl: "qrc:/sitka/shaders/living-glass-shelf.frag.qsb"
    property bool allowSoftwareRenderer: false

    readonly property var uniforms: EffectsDraft.resolveLivingGlassUniforms(
        preset,
        values,
        { isDarkTheme: isDarkTheme }
    )
    readonly property bool rendererSupported: textureHub ? textureHub.rendererSupported : (allowSoftwareRenderer
        || (GraphicsInfo.api !== GraphicsInfo.Software
            && GraphicsInfo.api !== GraphicsInfo.Unknown
            && GraphicsInfo.api !== GraphicsInfo.Null))
    readonly property bool liveFeedReady: textureHub ? textureHub.liveFeedReady : Boolean(feedItem && feedItem.fresh)
    readonly property bool wantsStaticWallpaper: !textureHub && active && uniforms.enabled && rendererSupported
        && String(wallpaperSource).length > 0
    readonly property bool staticWallpaperReady: textureHub ? textureHub.staticWallpaperReady
        : staticSourceLoader.item !== null && staticSourceLoader.item.ready
    readonly property var staticTexture: textureHub ? textureHub.staticTexture : (staticSourceLoader.item?.textureProvider ?? null)
    readonly property bool sourceReady: liveFeedReady || staticWallpaperReady
    readonly property var activeWallpaperTexture: textureHub ? textureHub.activeWallpaperTexture
        : (liveFeedReady ? feedItem : (staticWallpaperReady ? staticTexture : null))

    readonly property bool drawerOpen: drawerRect.height > 0 && drawerRect.width > 0
    readonly property vector4d shelfBounds: drawerOpen
        ? Qt.vector4d(
              Math.max(0, barHeight),
              drawerRect.x,
              drawerRect.x + drawerRect.width,
              Math.max(Math.max(0, barHeight), drawerRect.y + drawerRect.height)
          )
        : Qt.vector4d(Math.max(0, barHeight), 0, 0, Math.max(0, barHeight))

    readonly property bool shaderActive: active && visible && opacity > 0 && width > 2 && height > 2
        && uniforms.enabled && rendererSupported && sourceReady && activeWallpaperTexture !== null
        && String(shaderUrl).length > 0
    readonly property bool rendering: shaderActive
        && shaderLoader.item !== null
        && shaderLoader.item.status !== ShaderEffect.Error

    Loader {
        id: staticSourceLoader
        active: root.wantsStaticWallpaper
        width: Math.max(1, root.viewSize.width)
        height: Math.max(1, root.viewSize.height)

        sourceComponent: Item {
            id: staticHolder
            anchors.fill: parent

            readonly property bool ready: staticWallpaper.status === Image.Ready
            readonly property alias textureProvider: staticTexture
            readonly property size cappedSize: {
                const w = Math.max(1, root.viewSize.width);
                const h = Math.max(1, root.viewSize.height);
                const portrait = h > w;
                const scale = Math.min(1, (portrait ? 1080 : 1920) / w, (portrait ? 1920 : 1080) / h);
                return Qt.size(Math.max(1, Math.round(w * scale)), Math.max(1, Math.round(h * scale)));
            }

            function refreshTexture(): void {
                if (staticWallpaper.status === Image.Ready)
                    staticTexture.scheduleUpdate();
            }

            Image {
                id: staticWallpaper
                anchors.fill: parent
                source: root.wallpaperSource
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                smooth: true
                sourceSize: staticHolder.cappedSize

                onStatusChanged: staticHolder.refreshTexture()
                onSourceChanged: staticHolder.refreshTexture()
                onWidthChanged: staticHolder.refreshTexture()
                onHeightChanged: staticHolder.refreshTexture()
            }

            ShaderEffectSource {
                id: staticTexture
                anchors.fill: parent
                sourceItem: staticWallpaper
                hideSource: true
                live: false
                smooth: true
                visible: false
                textureSize: staticHolder.cappedSize

                Component.onCompleted: staticHolder.refreshTexture()
                onTextureSizeChanged: staticHolder.refreshTexture()
            }
        }
    }

    Loader {
        id: shaderLoader
        anchors.fill: parent
        active: root.shaderActive

        sourceComponent: ShaderEffect {
            id: shelfShader
            enabled: false
            visible: status !== ShaderEffect.Error

            readonly property var wallpaper: root.activeWallpaperTexture
            readonly property real hasUnderlay: root.liveFeedReady && root.staticWallpaperReady ? 1 : 0
            readonly property var underlay: hasUnderlay ? root.staticTexture : wallpaper
            readonly property vector2d effectSize: Qt.vector2d(width, height)
            readonly property vector2d viewSize: Qt.vector2d(
                Math.max(1, root.viewSize.width),
                Math.max(1, root.viewSize.height)
            )
            readonly property vector4d bounds: root.shelfBounds
            readonly property vector4d barTint: Qt.vector4d(
                root.uniforms.barTint[0],
                root.uniforms.barTint[1],
                root.uniforms.barTint[2],
                root.uniforms.barTint[3]
            )
            readonly property vector4d drawerTint: Qt.vector4d(
                root.uniforms.drawerTint[0],
                root.uniforms.drawerTint[1],
                root.uniforms.drawerTint[2],
                root.uniforms.drawerTint[3]
            )
            readonly property vector4d optics: Qt.vector4d(
                root.uniforms.optics[0],
                root.uniforms.optics[1],
                root.uniforms.optics[2],
                root.uniforms.optics[3]
            )
            readonly property vector4d glassParams: Qt.vector4d(
                root.uniforms.frost,
                root.uniforms.cornerRadius,
                Math.max(1, root.Window.window?.devicePixelRatio ?? 1),
                root.uniforms.inkLimitStrength
            )
            readonly property vector4d rimAndLift: Qt.vector4d(
                root.uniforms.rimRgb[0],
                root.uniforms.rimRgb[1],
                root.uniforms.rimRgb[2],
                root.uniforms.inkLiftStrength
            )

            fragmentShader: root.shaderUrl
            onStatusChanged: {
                if (status === ShaderEffect.Error)
                    console.warn("LivingGlassShelf shader error:", log);
            }
        }
    }
}
