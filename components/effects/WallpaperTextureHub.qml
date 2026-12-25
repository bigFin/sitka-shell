import QtQuick

// One wallpaper provider per output, shared by all of that output's glass.
Item {
    id: root

    enabled: false
    visible: false

    property bool active: false
    property size viewSize: Qt.size(0, 0)
    property url wallpaperSource: ""
    property var feedItem: null
    property bool allowSoftwareRenderer: false

    readonly property bool rendererSupported: allowSoftwareRenderer
        || (GraphicsInfo.api !== GraphicsInfo.Software
            && GraphicsInfo.api !== GraphicsInfo.Unknown
            && GraphicsInfo.api !== GraphicsInfo.Null)
    readonly property bool liveFeedReady: active && rendererSupported && Boolean(feedItem && feedItem.fresh)
    readonly property bool staticWallpaperReady: staticSourceLoader.item?.ready ?? false
    readonly property var staticTexture: staticSourceLoader.item?.textureProvider ?? null
    readonly property var activeWallpaperTexture: liveFeedReady ? feedItem : (staticWallpaperReady ? staticTexture : null)
    readonly property bool sourceReady: liveFeedReady || staticWallpaperReady

    Loader {
        id: staticSourceLoader
        // Even a fresh live feed may have transparent pixels, so retain the underlay.
        active: root.active && root.rendererSupported && String(root.wallpaperSource).length > 0
        width: Math.max(1, root.viewSize.width)
        height: Math.max(1, root.viewSize.height)

        sourceComponent: Item {
            id: holder

            readonly property bool ready: wallpaper.status === Image.Ready
            readonly property alias textureProvider: texture
            readonly property size cappedSize: {
                const w = Math.max(1, root.viewSize.width);
                const h = Math.max(1, root.viewSize.height);
                const portrait = h > w;
                const scale = Math.min(1, (portrait ? 1080 : 1920) / w, (portrait ? 1920 : 1080) / h);
                return Qt.size(Math.max(1, Math.round(w * scale)), Math.max(1, Math.round(h * scale)));
            }

            function refreshTexture(): void {
                if (ready)
                    texture.scheduleUpdate();
            }

            Image {
                id: wallpaper
                anchors.fill: parent
                source: root.wallpaperSource
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                smooth: true
                sourceSize: holder.cappedSize

                onStatusChanged: holder.refreshTexture()
                onSourceChanged: holder.refreshTexture()
                onWidthChanged: holder.refreshTexture()
                onHeightChanged: holder.refreshTexture()
            }

            ShaderEffectSource {
                id: texture
                anchors.fill: parent
                sourceItem: wallpaper
                hideSource: true
                live: false
                smooth: true
                visible: false
                textureSize: holder.cappedSize

                Component.onCompleted: holder.refreshTexture()
                onTextureSizeChanged: holder.refreshTexture()
            }
        }
    }
}
