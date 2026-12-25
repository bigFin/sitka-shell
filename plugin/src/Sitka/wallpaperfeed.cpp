#include "wallpaperfeed.hpp"
#include <QtQuick/qquickwindow.h>
#include <QtQuick/qsgsimpletexturenode.h>
#include <QtQuick/qsgtexture.h>
#include <QtQuick/qsgtextureprovider.h>
#include <qfile.h>
#include <qrunnable.h>
#include <qthread.h>
#include <algorithm>
#include <cerrno>
#include <fcntl.h>
#include <memory>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <utility>

namespace sitka {
using namespace wallpaper_feed;
namespace {

constexpr int kDiscoveryIntervalMs = 250;

uint64_t monotonicNowNs() {
    struct timespec ts {};
    return (::clock_gettime(CLOCK_MONOTONIC, &ts) == 0)
        ? static_cast<uint64_t>(ts.tv_sec) * 1'000'000'000ULL + static_cast<uint64_t>(ts.tv_nsec)
        : 0;
}

bool isSafeOutputName(const QString& name) {
    if (name.isEmpty() || name.size() > 128 || name.startsWith(u'.') || name.contains(u"..")) return false;
    for (const QChar ch : name) {
        const ushort c = ch.unicode();
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') ||
              c == '-' || c == '_' || c == '.' || c == ':')) return false;
    }
    return true;
}

// A writer may truncate even while a read is in flight. Unlike an mmap access,
// pread returns a short read (not SIGBUS) when it encounters the new end of file.
bool readAt(int fd, void* dst, size_t bytes, off_t offset) {
    ssize_t count;
    do { count = ::pread(fd, dst, bytes, offset); } while (count < 0 && errno == EINTR);
    return count == static_cast<ssize_t>(bytes);
}

off_t currentFeedSize(int fd, const QByteArray& path) {
    struct stat opened {}, named {};
    if (fd < 0 || ::fstat(fd, &opened) != 0 || ::lstat(path.constData(), &named) != 0 ||
        !S_ISREG(named.st_mode) || opened.st_dev != named.st_dev || opened.st_ino != named.st_ino)
        return 0;
    return opened.st_size;
}

pid_t writerPid(int fd) {
    struct flock lock {};
    lock.l_type = F_RDLCK; // Only a competing write lock proves a producer is present.
    lock.l_whence = SEEK_SET;
    return ::fcntl(fd, F_GETLK, &lock) == 0 && lock.l_type == F_WRLCK ? lock.l_pid : 0;
}

bool validLayout(const Control& frame) {
    const auto shortEdge = std::min(frame.width, frame.height);
    const auto longEdge = std::max(frame.width, frame.height);
    return frame.magic == kMagic && frame.version == kVersion &&
           shortEdge >= kMinDim && shortEdge <= kMaxShortEdge && longEdge <= kMaxLongEdge &&
           frame.stride == frame.width * 4u;
}

bool stampIsFresh(uint64_t stamp, int maxAgeMs) {
    const uint64_t now = monotonicNowNs();
    return stamp != 0 && stamp <= now && now - stamp <= static_cast<uint64_t>(maxAgeMs) * 1'000'000ULL;
}

class FeedNode : public QSGSimpleTextureNode {
public:
    void setFrame(const std::shared_ptr<QSGTexture>& texture) {
        setTexture(texture.get());
        m_frame = texture;
    }
private:
    // The renderer can still visit a previously painted node during sync,
    // including when a now-invisible item has not had its paint node updated.
    std::shared_ptr<QSGTexture> m_frame;
};

} // namespace

class WallpaperFeed::TextureProvider : public QSGTextureProvider {
public:
    [[nodiscard]] QSGTexture* texture() const override { return m_texture.get(); }
    [[nodiscard]] const std::shared_ptr<QSGTexture>& frame() const { return m_texture; }
    void setTexture(std::shared_ptr<QSGTexture> tex, QQuickWindow* window) {
        if (m_texture == tex) return;
        auto previous = std::exchange(m_texture, std::move(tex));
        // A ShaderEffect can still refer to the old provider texture until its
        // own node is synchronized in response to textureChanged.
        if (previous)
            window->scheduleRenderJob(QRunnable::create([previous = std::move(previous)]() mutable { previous.reset(); }),
                                      QQuickWindow::AfterSynchronizingStage);
        emit textureChanged();
    }
private:
    std::shared_ptr<QSGTexture> m_texture;
};

WallpaperFeed::WallpaperFeed(QQuickItem* parent) : QQuickItem(parent) {
    setFlag(ItemHasContents, true);
    connect(&m_timer, &QTimer::timeout, this, &WallpaperFeed::poll);
    if (window()) itemChange(ItemSceneChange, ItemChangeData(window()));
}

WallpaperFeed::~WallpaperFeed() {
    m_timer.stop(); closeFeed(); releaseResources();
}
void WallpaperFeed::setActive(bool active) {
    if (m_active == active) return;
    m_active = active; emit activeChanged();
    if (m_active) {
        resetSource();
        if (m_active) { updatePollInterval(); m_timer.start(); }
        return;
    }
    m_timer.stop(); closeFeed(); markNotFresh(true);
    if (!m_frameSize.isEmpty()) { m_frameSize = QSize(); emit frameSizeChanged(); }
    if (m_contentGeneration != 0) { m_contentGeneration = 0; emit contentGenerationChanged(); }
}

void WallpaperFeed::resetSource() {
    closeFeed();
    m_feedPath = resolveFeedPath();
    markNotFresh();
    if (m_active) poll();
}

void WallpaperFeed::setOutputName(const QString& outputName) {
    if (m_outputName == outputName) return;
    m_outputName = outputName; emit outputNameChanged(); resetSource();
}
void WallpaperFeed::setFeedDir(const QString& feedDir) {
    if (m_feedDir == feedDir) return;
    m_feedDir = feedDir; emit feedDirChanged(); resetSource();
}
void WallpaperFeed::setPollIntervalMs(int intervalMs) {
    const int clamped = std::max(1, intervalMs);
    if (m_pollIntervalMs == clamped) return;
    m_pollIntervalMs = clamped; updatePollInterval(); emit pollIntervalMsChanged();
}
void WallpaperFeed::setMaxAgeMs(int maxAgeMs) {
    const int clamped = std::max(1, maxAgeMs);
    if (m_maxAgeMs == clamped) return;
    m_maxAgeMs = clamped; emit maxAgeMsChanged();
}
QSGTextureProvider* WallpaperFeed::textureProvider() const {
    if (QThread::currentThread() != m_renderThread.load()) return nullptr;
    if (!m_provider) m_provider = new TextureProvider();
    return m_provider;
}

QByteArray WallpaperFeed::resolveFeedPath() const {
    if (!isSafeOutputName(m_outputName)) return {};
    QString base = m_feedDir;
    if (base.isEmpty()) {
        const QString runtimeDir = qEnvironmentVariable("XDG_RUNTIME_DIR");
        if (runtimeDir.isEmpty()) return {};
        base = runtimeDir + QStringLiteral("/sitka-feed");
    }
    while (base.size() > 1 && base.endsWith(u'/')) base.chop(1);
    return QFile::encodeName(base + u'/' + m_outputName + QStringLiteral("/feed.shm"));
}

bool WallpaperFeed::openFeed() {
    if (m_feedPath.isEmpty()) return false;
    m_fd = ::open(m_feedPath.constData(), O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    return m_fd >= 0;
}

void WallpaperFeed::closeFeed() {
    if (m_fd >= 0) ::close(std::exchange(m_fd, -1));
    m_discovering = true;
}

void WallpaperFeed::updatePollInterval() {
    const int interval = m_discovering ? std::max(kDiscoveryIntervalMs, m_pollIntervalMs) : m_pollIntervalMs;
    if (m_timer.interval() != interval) m_timer.setInterval(interval);
}

void WallpaperFeed::markNotFresh(bool forceSceneClear) {
    m_lastFrame = {};
    const bool wasFresh = std::exchange(m_fresh, false);
    if (wasFresh || forceSceneClear) {
        m_pendingImage = {};
        m_dirty = true;
        requestSceneUpdate();
    }
    if (wasFresh) emit freshChanged();
}

void WallpaperFeed::requestSceneUpdate() {
    update();
    if (!isVisible()) { if (QQuickWindow* w = window()) w->update(); }
}

void WallpaperFeed::poll() {
    if (!m_active) return;
    const auto unavailable = [this] {
        closeFeed();
        updatePollInterval();
        markNotFresh();
    };
    off_t size = currentFeedSize(m_fd, m_feedPath);
    if (size == 0) {
        closeFeed();
        markNotFresh();
        if (!m_active || !openFeed()) return unavailable();
        size = currentFeedSize(m_fd, m_feedPath);
    }
    const pid_t pid = writerPid(m_fd);
    if (size < static_cast<off_t>(kHeaderBytes) || pid <= 0) return unavailable();

    for (int attempt = 0; attempt < 4; ++attempt) {
        uint64_t seq = 0;
        constexpr off_t seqOffset = offsetof(Control, seq);
        Control snap {};
        if (!readAt(m_fd, &seq, sizeof(seq), seqOffset) || (seq & 1) != 0 ||
            !readAt(m_fd, &snap, sizeof(snap), 0) || snap.seq != seq) continue;

        const size_t payload = validLayout(snap) ? size_t(snap.stride) * snap.height : 0;
        const auto required = static_cast<off_t>(kHeaderBytes + kSides * payload);
        const bool ready = payload != 0 && size >= required && snap.producer_pid == pid &&
                           snap.producer_alive != 0 && snap.frame_index != 0 && snap.published_side < kSides;
        const bool duplicate = m_fresh && snap.producer_pid == m_lastFrame.producer_pid &&
                               snap.frame_index == m_lastFrame.frame_index && snap.content_gen == m_lastFrame.content_gen &&
                               snap.width == m_lastFrame.width && snap.height == m_lastFrame.height &&
                               snap.published_side == m_lastFrame.published_side && seq >= m_lastFrame.seq;
        QImage image;
        if (ready && !duplicate && stampIsFresh(snap.stamp_ns, m_maxAgeMs)) {
            // v1 frames are packed RGBA bytes, already in top-to-bottom row order.
            image = QImage(static_cast<int>(snap.width), static_cast<int>(snap.height), QImage::Format_RGBA8888);
            const auto offset = static_cast<off_t>(kHeaderBytes + size_t(snap.published_side) * payload);
            if (!image.isNull() && !readAt(m_fd, image.bits(), payload, offset)) continue;
        }
        uint64_t after = 0;
        if (!readAt(m_fd, &after, sizeof(after), seqOffset) || after != seq) continue;
        if (!ready || writerPid(m_fd) != pid || currentFeedSize(m_fd, m_feedPath) < required) return unavailable();

        m_discovering = false;
        updatePollInterval();
        if (!stampIsFresh(snap.stamp_ns, m_maxAgeMs)) return markNotFresh();
        if (duplicate) { m_lastFrame = snap; return; }
        if (image.isNull()) break;

        const QSize nextSize = image.size();
        m_pendingImage = std::move(image);
        m_dirty = true;
        m_lastFrame = snap;
        if (m_frameSize != nextSize) { m_frameSize = nextSize; emit frameSizeChanged(); }
        if (m_contentGeneration != snap.content_gen) { m_contentGeneration = snap.content_gen; emit contentGenerationChanged(); }
        if (!m_fresh) { m_fresh = true; emit freshChanged(); }
        requestSceneUpdate();
        return;
    }
    // A busy or wedged writer can leave the sequence odd without releasing its lock.
    if (writerPid(m_fd) != pid || currentFeedSize(m_fd, m_feedPath) != size) return unavailable();
    if (m_lastFrame.producer_pid != pid || !stampIsFresh(m_lastFrame.stamp_ns, m_maxAgeMs)) markNotFresh();
}

void WallpaperFeed::syncTexture() {
    m_renderThread.store(QThread::currentThread());
    if (!m_dirty) return;
    m_dirty = false;
    auto* w = window();
    if (m_pendingImage.isNull()) {
        if (m_provider) m_provider->setTexture(nullptr, w);
        return;
    }

    std::shared_ptr<QSGTexture> tex(w->createTextureFromImage(m_pendingImage, QQuickWindow::TextureHasAlphaChannel));
    if (tex) {
        tex->setFiltering(QSGTexture::Linear);
        tex->setHorizontalWrapMode(QSGTexture::ClampToEdge);
        tex->setVerticalWrapMode(QSGTexture::ClampToEdge);
    }
    static_cast<TextureProvider*>(textureProvider())->setTexture(std::move(tex), w);
}
QSGNode* WallpaperFeed::updatePaintNode(QSGNode* oldNode, UpdatePaintNodeData*) {
    if (!m_provider || !m_provider->frame() || width() <= 0.0 || height() <= 0.0) { delete oldNode; return nullptr; }
    auto* node = static_cast<FeedNode*>(oldNode);
    if (!node) { node = new FeedNode(); node->setFiltering(QSGTexture::Linear); }
    node->setFrame(m_provider->frame()); node->setRect(boundingRect());
    return node;
}

void WallpaperFeed::invalidateSceneGraph() {
    m_renderThread.store(nullptr);
    delete std::exchange(m_provider, nullptr);
    m_dirty = true; // The current CPU image must be uploaded to the new scene graph.
}

void WallpaperFeed::releaseResources() {
    disconnect(m_beforeSyncConn);
    m_renderThread.store(nullptr);
    m_dirty = true;
    if (auto* provider = std::exchange(m_provider, nullptr)) {
        // Qt calls releaseResources before detaching the item from its old window.
        QQuickWindow* w = window();
        Q_ASSERT(w);
        w->scheduleRenderJob(QRunnable::create([provider] { delete provider; }), QQuickWindow::AfterSynchronizingStage);
        w->update();
    }
}

void WallpaperFeed::itemChange(ItemChange change, const ItemChangeData& value) {
    QQuickItem::itemChange(change, value);
    if (change != ItemSceneChange) return;
    disconnect(m_beforeSyncConn);
    if (!value.window) return;
    // The caller is normally invisible and will not get updatePaintNode().
    m_beforeSyncConn = connect(value.window, &QQuickWindow::beforeSynchronizing,
                               this, &WallpaperFeed::syncTexture, Qt::DirectConnection);
    if (m_fresh) requestSceneUpdate();
}
} // namespace sitka
