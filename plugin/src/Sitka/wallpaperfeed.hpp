#pragma once

#include <QtQuick/qquickitem.h>
#include <qimage.h>
#include <qqmlintegration.h>
#include <qsize.h>
#include <qstring.h>
#include <qtimer.h>

#include <atomic>
#include <cstddef>
#include <cstdint>

namespace sitka {

namespace wallpaper_feed {

inline constexpr uint64_t kMagic = 0x5349544B46454544ULL; // "SITKFEED"
inline constexpr uint32_t kVersion = 1;
// Two packed, top-down RGBA8 frames follow the header. Alpha is not premultiplied.
inline constexpr size_t kHeaderBytes = 4096;
inline constexpr size_t kSides = 2;
inline constexpr uint32_t kMinDim = 16;
inline constexpr uint32_t kMaxLongEdge = 1920;
inline constexpr uint32_t kMaxShortEdge = 1080;

struct Control {
    uint64_t magic;
    uint32_t version;
    uint32_t width;
    uint32_t height;
    uint32_t stride;
    uint64_t seq;
    uint64_t content_gen;
    uint64_t frame_index;
    uint64_t stamp_ns;
    uint32_t published_side;
    uint32_t producer_alive;
    int32_t producer_pid;
    uint32_t flags;
};

static_assert(offsetof(Control, magic) == 0);
static_assert(offsetof(Control, version) == 8);
static_assert(offsetof(Control, width) == 12);
static_assert(offsetof(Control, height) == 16);
static_assert(offsetof(Control, stride) == 20);
static_assert(offsetof(Control, seq) == 24);
static_assert(offsetof(Control, content_gen) == 32);
static_assert(offsetof(Control, frame_index) == 40);
static_assert(offsetof(Control, stamp_ns) == 48);
static_assert(offsetof(Control, published_side) == 56);
static_assert(offsetof(Control, producer_alive) == 60);
static_assert(offsetof(Control, producer_pid) == 64);
static_assert(offsetof(Control, flags) == 68);
static_assert(sizeof(Control) == 72);
static_assert(sizeof(Control) <= kHeaderBytes);

} // namespace wallpaper_feed

class WallpaperFeed : public QQuickItem {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(QString outputName READ outputName WRITE setOutputName NOTIFY outputNameChanged)
    Q_PROPERTY(QString feedDir READ feedDir WRITE setFeedDir NOTIFY feedDirChanged)
    Q_PROPERTY(int pollIntervalMs READ pollIntervalMs WRITE setPollIntervalMs NOTIFY pollIntervalMsChanged)
    Q_PROPERTY(int maxAgeMs READ maxAgeMs WRITE setMaxAgeMs NOTIFY maxAgeMsChanged)
    Q_PROPERTY(bool fresh READ fresh NOTIFY freshChanged)
    Q_PROPERTY(QSize frameSize READ frameSize NOTIFY frameSizeChanged)
    Q_PROPERTY(quint64 contentGeneration READ contentGeneration NOTIFY contentGenerationChanged)

public:
    explicit WallpaperFeed(QQuickItem* parent = nullptr);
    ~WallpaperFeed() override;

    [[nodiscard]] bool active() const { return m_active; }
    void setActive(bool active);

    [[nodiscard]] QString outputName() const { return m_outputName; }
    void setOutputName(const QString& outputName);

    [[nodiscard]] QString feedDir() const { return m_feedDir; }
    void setFeedDir(const QString& feedDir);

    [[nodiscard]] int pollIntervalMs() const { return m_pollIntervalMs; }
    void setPollIntervalMs(int intervalMs);

    [[nodiscard]] int maxAgeMs() const { return m_maxAgeMs; }
    void setMaxAgeMs(int maxAgeMs);

    [[nodiscard]] bool fresh() const { return m_fresh; }
    [[nodiscard]] QSize frameSize() const { return m_frameSize; }
    [[nodiscard]] quint64 contentGeneration() const { return m_contentGeneration; }

    [[nodiscard]] bool isTextureProvider() const override { return true; }
    [[nodiscard]] QSGTextureProvider* textureProvider() const override;

signals:
    void activeChanged();
    void outputNameChanged();
    void feedDirChanged();
    void pollIntervalMsChanged();
    void maxAgeMsChanged();
    void freshChanged();
    void frameSizeChanged();
    void contentGenerationChanged();

protected:
    QSGNode* updatePaintNode(QSGNode* oldNode, UpdatePaintNodeData* data) override;
    void releaseResources() override;
    void itemChange(ItemChange change, const ItemChangeData& value) override;

private slots:
    // Called by Qt on the render thread with the GUI thread blocked.
    void invalidateSceneGraph();

private:
    class TextureProvider;

    void poll();
    [[nodiscard]] QByteArray resolveFeedPath() const;
    [[nodiscard]] bool openFeed();
    void closeFeed();
    void updatePollInterval();
    void resetSource();
    void markNotFresh(bool forceSceneClear = false);
    void requestSceneUpdate();
    void syncTexture();

    QTimer m_timer;
    bool m_active = false;
    QString m_outputName;
    QString m_feedDir;
    int m_pollIntervalMs = 33;
    int m_maxAgeMs = 1000;

    bool m_fresh = false;
    QSize m_frameSize;
    quint64 m_contentGeneration = 0;

    int m_fd = -1;
    QByteArray m_feedPath;
    bool m_discovering = true;
    wallpaper_feed::Control m_lastFrame {};

    // Shared with the render thread only during Qt's synchronization phase.
    QImage m_pendingImage;
    bool m_dirty = true;

    std::atomic<QThread*> m_renderThread { nullptr };
    mutable TextureProvider* m_provider = nullptr;
    QMetaObject::Connection m_beforeSyncConn;
};

} // namespace sitka
