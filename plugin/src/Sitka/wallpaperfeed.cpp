#include "wallpaperfeed.hpp"
#include <QtQuick/qquickwindow.h>
#include <QtQuick/qsgsimpletexturenode.h>
#include <QtQuick/qsgtexture.h>
#include <QtQuick/qsgtextureprovider.h>
#include <qfile.h>
#include <qrunnable.h>
#include <algorithm>
#include <cstring>
#include <fcntl.h>
#include <memory>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <utility>

namespace sitka {
using namespace wallpaper_feed;
namespace {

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

bool readHeaderSeqlock(const Control* ctrl, Control& out, uint64_t& seqOut, int maxAttempts) {
    for (int i = 0; i < maxAttempts; ++i) {
        const uint64_t seq1 = __atomic_load_n(&ctrl->seq, __ATOMIC_ACQUIRE);
        if ((seq1 & 1ULL) != 0) continue;
        std::memcpy(&out, ctrl, sizeof(Control));
        __atomic_thread_fence(__ATOMIC_ACQUIRE);
        if (__atomic_load_n(&ctrl->seq, __ATOMIC_ACQUIRE) == seq1) { seqOut = seq1; return true; }
    }
    return false;
}

} // namespace

class WallpaperFeed::TextureProvider : public QSGTextureProvider {
public:
    [[nodiscard]] QSGTexture* texture() const override { return m_texture.get(); }
    void setTexture(std::unique_ptr<QSGTexture> tex) {
        if (m_texture.get() == tex.get()) return;
        m_texture = std::move(tex);
        emit textureChanged();
    }
private:
    std::unique_ptr<QSGTexture> m_texture;
};

WallpaperFeed::WallpaperFeed(QQuickItem* parent) : QQuickItem(parent) {
    setFlag(ItemHasContents, true);
    m_timer.setInterval(m_pollIntervalMs);
    connect(&m_timer, &QTimer::timeout, this, &WallpaperFeed::poll);
}

WallpaperFeed::~WallpaperFeed() {
    disconnect(m_invalidatedConn); disconnect(m_beforeSyncConn);
    m_timer.stop(); unmapShm(); releaseResources();
}
void WallpaperFeed::setActive(bool active) {
    if (m_active == active) return;
    m_active = active; emit activeChanged();
    if (m_active) { m_timer.start(m_pollIntervalMs); poll(); return; }
    m_timer.stop(); unmapShm(); markNotFresh(true);
    if (!m_frameSize.isEmpty()) { m_frameSize = QSize(); emit frameSizeChanged(); }
    if (m_contentGeneration != 0) { m_contentGeneration = 0; emit contentGenerationChanged(); }
}

void WallpaperFeed::resetSource() { unmapShm(); markNotFresh(false); if (m_active) poll(); }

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
    m_pollIntervalMs = clamped; m_timer.setInterval(m_pollIntervalMs); emit pollIntervalMsChanged();
}
void WallpaperFeed::setMaxAgeMs(int maxAgeMs) {
    const int clamped = std::max(1, maxAgeMs);
    if (m_maxAgeMs == clamped) return;
    m_maxAgeMs = clamped; emit maxAgeMsChanged();
}
QSGTextureProvider* WallpaperFeed::textureProvider() const {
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

bool WallpaperFeed::ensureMapped() {
    if (m_arena != nullptr) return true;
    const QByteArray path = resolveFeedPath();
    const int fd = path.isEmpty() ? -1 : ::open(path.constData(), O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    struct stat st {};
    if (fd < 0 || ::fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size < static_cast<off_t>(kHeaderBytes)) {
        if (fd >= 0) ::close(fd);
        markNotFresh();
        return false;
    }

    const auto fileSize = static_cast<size_t>(st.st_size);
    void* arena = ::mmap(nullptr, fileSize, PROT_READ, MAP_SHARED, fd, 0);
    if (arena == MAP_FAILED) { ::close(fd); markNotFresh(); return false; }

    Control snap {};
    uint64_t seq = 0;
    const bool got = readHeaderSeqlock(static_cast<const Control*>(arena), snap, seq, 8);
    const bool valid = got && snap.magic == kMagic && snap.version == kVersion &&
                       snap.width >= kMinDim && snap.width <= kMaxWidth &&
                       snap.height >= kMinDim && snap.height <= kMaxHeight && snap.stride == snap.width * 4u;
    const size_t payloadBytes = valid ? size_t(snap.stride) * size_t(snap.height) : 0;
    if (!valid || fileSize < kHeaderBytes + kSides * payloadBytes) {
        ::munmap(arena, fileSize); ::close(fd); markNotFresh(); return false;
    }

    m_fd = fd; m_arena = arena; m_arenaSize = fileSize;
    m_width = snap.width; m_height = snap.height; m_stride = snap.stride;
    m_dev = st.st_dev; m_ino = st.st_ino;
    return true;
}

void WallpaperFeed::unmapShm() {
    if (m_arena != nullptr) { ::munmap(m_arena, m_arenaSize); m_arena = nullptr; m_arenaSize = 0; }
    if (m_fd >= 0) { ::close(m_fd); m_fd = -1; }
    m_width = m_height = m_stride = 0; m_dev = 0; m_ino = 0; m_hasLastFrame = false;
}

void WallpaperFeed::markNotFresh(bool forceSceneClear) {
    const bool wasFresh = m_fresh;
    m_hasLastFrame = false;
    {
        QMutexLocker lock(&m_mutex);
        m_pendingImage = QImage(); m_dirty = false;
        if (wasFresh || forceSceneClear) m_clearTexture = true;
    }
    if (wasFresh) { m_fresh = false; emit freshChanged(); }
    if (wasFresh || forceSceneClear) requestSceneUpdate();
}

void WallpaperFeed::requestSceneUpdate() {
    update();
    if (!isVisible()) { if (QQuickWindow* w = window()) w->update(); }
}

void WallpaperFeed::poll() {
    if (!m_active || !ensureMapped()) return;

    struct flock fl {};
    fl.l_type = F_WRLCK;
    fl.l_whence = SEEK_SET;
    if (::fcntl(m_fd, F_GETLK, &fl) != 0 || fl.l_type == F_UNLCK) {
        markNotFresh();
        const QByteArray path = resolveFeedPath();
        struct stat st {};
        if (path.isEmpty() || ::stat(path.constData(), &st) != 0 ||
            st.st_dev != m_dev || st.st_ino != m_ino || static_cast<size_t>(st.st_size) != m_arenaSize)
            unmapShm();
        return;
    }

    const auto* ctrl = static_cast<const Control*>(m_arena);
    const size_t payloadBytes = size_t(m_stride) * size_t(m_height);
    const uint64_t maxAgeNs = static_cast<uint64_t>(m_maxAgeMs) * 1'000'000ULL;

    for (int attempt = 0; attempt < 4; ++attempt) {
        Control snap {};
        uint64_t seq1 = 0;
        if (!readHeaderSeqlock(ctrl, snap, seq1, 1)) continue;
        if (snap.magic != kMagic || snap.version != kVersion ||
            snap.width != m_width || snap.height != m_height || snap.stride != m_stride) {
            unmapShm(); markNotFresh(); return;
        }
        if (snap.producer_alive == 0 || snap.frame_index == 0 ||
            snap.stamp_ns == 0 || snap.published_side >= kSides) { markNotFresh(); return; }
        const uint64_t nowNs = monotonicNowNs();
        if (nowNs > snap.stamp_ns && (nowNs - snap.stamp_ns) > maxAgeNs) { markNotFresh(); return; }
        if (m_hasLastFrame && m_fresh &&
            snap.frame_index == m_lastFrameIndex && snap.content_gen == m_lastContentGen) return;

        QImage image(static_cast<int>(m_width), static_cast<int>(m_height), QImage::Format_RGBA8888);
        if (image.isNull()) return;
        const auto* src = static_cast<const uint8_t*>(m_arena) + kHeaderBytes + size_t(snap.published_side) * payloadBytes;
        if (static_cast<uint32_t>(image.bytesPerLine()) == m_stride) {
            std::memcpy(image.bits(), src, payloadBytes);
        } else {
            for (uint32_t y = 0; y < m_height; ++y)
                std::memcpy(image.scanLine(static_cast<int>(y)), src + size_t(y) * m_stride, m_stride);
        }
        __atomic_thread_fence(__ATOMIC_ACQUIRE);
        if (__atomic_load_n(&ctrl->seq, __ATOMIC_ACQUIRE) != seq1) continue;

        { QMutexLocker lock(&m_mutex); m_pendingImage = std::move(image); m_dirty = true; m_clearTexture = false; }
        m_lastFrameIndex = snap.frame_index; m_lastContentGen = snap.content_gen; m_hasLastFrame = true;

        const QSize nextSize(static_cast<int>(m_width), static_cast<int>(m_height));
        if (m_frameSize != nextSize) { m_frameSize = nextSize; emit frameSizeChanged(); }
        if (m_contentGeneration != snap.content_gen) { m_contentGeneration = snap.content_gen; emit contentGenerationChanged(); }
        if (!m_fresh) { m_fresh = true; emit freshChanged(); }
        requestSceneUpdate();
        return;
    }
}

void WallpaperFeed::syncTexture() {
    QQuickWindow* w = window();
    if (!w) return;
    QImage upload;
    bool shouldClear = false;
    {
        QMutexLocker lock(&m_mutex);
        if (m_clearTexture) { shouldClear = true; m_clearTexture = false; m_dirty = false; }
        else if (m_dirty) { upload = m_pendingImage; m_dirty = false; }
    }
    if (shouldClear) { if (m_provider) m_provider->setTexture(nullptr); return; }
    if (upload.isNull()) return;

    std::unique_ptr<QSGTexture> tex(w->createTextureFromImage(upload, QQuickWindow::TextureHasAlphaChannel));
    if (tex) {
        tex->setFiltering(QSGTexture::Linear);
        tex->setHorizontalWrapMode(QSGTexture::ClampToEdge);
        tex->setVerticalWrapMode(QSGTexture::ClampToEdge);
    }
    static_cast<TextureProvider*>(textureProvider())->setTexture(std::move(tex));
}
QSGNode* WallpaperFeed::updatePaintNode(QSGNode* oldNode, UpdatePaintNodeData*) {
    syncTexture();
    QSGTexture* tex = m_provider ? m_provider->texture() : nullptr;
    if (!tex || width() <= 0.0 || height() <= 0.0) { delete oldNode; return nullptr; }
    auto* node = static_cast<QSGSimpleTextureNode*>(oldNode);
    if (!node) { node = new QSGSimpleTextureNode(); node->setOwnsTexture(false); node->setFiltering(QSGTexture::Linear); }
    node->setTexture(tex); node->setRect(boundingRect());
    return node;
}

void WallpaperFeed::releaseResources() {
    if (!m_provider) return;
    TextureProvider* provider = std::exchange(m_provider, nullptr);
    if (QQuickWindow* w = window())
        w->scheduleRenderJob(QRunnable::create([provider] { delete provider; }), QQuickWindow::BeforeSynchronizingStage);
    else
        delete provider;
}

void WallpaperFeed::itemChange(ItemChange change, const ItemChangeData& value) {
    QQuickItem::itemChange(change, value);
    if (change != ItemSceneChange) return;
    disconnect(m_invalidatedConn); disconnect(m_beforeSyncConn);
    if (!value.window) return;
    m_invalidatedConn = connect(value.window, &QQuickWindow::sceneGraphInvalidated, this,
                                [this] { delete std::exchange(m_provider, nullptr); }, Qt::DirectConnection);
    m_beforeSyncConn = connect(value.window, &QQuickWindow::beforeSynchronizing, this,
                               [this] { if (!isVisible()) syncTexture(); }, Qt::DirectConnection);
    if (m_active && m_fresh) {
        { QMutexLocker lock(&m_mutex); if (!m_pendingImage.isNull()) m_dirty = true; }
        requestSceneUpdate();
    }
}
} // namespace sitka
