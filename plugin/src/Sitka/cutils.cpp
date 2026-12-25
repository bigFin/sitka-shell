#include "cutils.hpp"

#include <QtQuick/qquickitemgrabresult.h>
#include <QtQuick/qquickwindow.h>
#include <cmath>
#include <qdir.h>
#include <qfileinfo.h>
#include <qjsengine.h>
#include <qqmlengine.h>
#include <qthreadpool.h>
#include <unordered_map>
#include <utility>

namespace sitka {

namespace {

QJSEngine* resolveJsEngine(const QObject* object) {
    if (auto* engine = qmlEngine(object)) {
        return engine;
    }
    return qjsEngine(object);
}

} // namespace

CUtils::CUtils(QObject* parent)
    : QObject(parent)
    , m_guard(std::make_shared<LifetimeGuard>()) {
    m_guard->owner = this;
}

CUtils::~CUtils() {
    {
        std::lock_guard lock(m_guard->mutex);
        m_guard->owner = nullptr;
    }
    m_pendingCallbacks.clear();
}

uint64_t CUtils::registerCallbacks(QJSValue primary, QJSValue secondary) {
    const uint64_t requestId = m_nextRequestId++;
    m_pendingCallbacks.insert(requestId, PendingCallbacks{ std::move(primary), std::move(secondary) });
    return requestId;
}

CUtils::PendingCallbacks CUtils::takeCallbacks(uint64_t requestId) {
    return m_pendingCallbacks.take(requestId);
}

void CUtils::postToOwner(const std::shared_ptr<LifetimeGuard>& guard, std::function<void(CUtils*)> fn) {
    std::lock_guard lock(guard->mutex);
    if (guard->owner == nullptr) {
        return;
    }
    QMetaObject::invokeMethod(
        guard->owner,
        [guard, fn = std::move(fn)]() {
            CUtils* owner = nullptr;
            {
                std::lock_guard innerLock(guard->mutex);
                owner = guard->owner;
            }
            if (owner != nullptr) {
                fn(owner);
            }
        },
        Qt::QueuedConnection);
}

void CUtils::saveItem(QQuickItem* target, const QUrl& path) {
    this->saveItem(target, path, QRect(), QJSValue(), QJSValue());
}

void CUtils::saveItem(QQuickItem* target, const QUrl& path, const QRect& rect) {
    this->saveItem(target, path, rect, QJSValue(), QJSValue());
}

void CUtils::saveItem(QQuickItem* target, const QUrl& path, QJSValue onSaved) {
    this->saveItem(target, path, QRect(), std::move(onSaved), QJSValue());
}

void CUtils::saveItem(QQuickItem* target, const QUrl& path, QJSValue onSaved, QJSValue onFailed) {
    this->saveItem(target, path, QRect(), std::move(onSaved), std::move(onFailed));
}

void CUtils::saveItem(QQuickItem* target, const QUrl& path, const QRect& rect, QJSValue onSaved) {
    this->saveItem(target, path, rect, std::move(onSaved), QJSValue());
}

void CUtils::saveItem(QQuickItem* target, const QUrl& path, const QRect& rect, QJSValue onSaved, QJSValue onFailed) {
    if (!target) {
        qWarning() << "CUtils::saveItem: a target is required";
        return;
    }

    if (!path.isLocalFile()) {
        qWarning() << "CUtils::saveItem:" << path << "is not a local file";
        return;
    }

    if (!target->window()) {
        qWarning() << "CUtils::saveItem: unable to save target" << target << "without a window";
        return;
    }

    auto scaledRect = rect;
    const qreal scale = target->window()->devicePixelRatio();
    if (rect.isValid() && !qFuzzyCompare(scale, 1.0)) {
        scaledRect =
            QRectF(rect.left() * scale, rect.top() * scale, rect.width() * scale, rect.height() * scale).toRect();
    }

    const QSharedPointer<const QQuickItemGrabResult> grabResult = target->grabToImage();
    if (!grabResult) {
        qWarning() << "CUtils::saveItem: failed to grab target" << target;
        if (onFailed.isCallable()) {
            auto* engine = resolveJsEngine(this);
            const QJSValue pathValue =
                engine ? engine->toScriptValue(QVariant::fromValue(path)) : QJSValue(path.toString());
            onFailed.call({ pathValue });
        }
        return;
    }

    QObject::connect(grabResult.data(), &QQuickItemGrabResult::ready, this,
        [grabResult, scaledRect, path, onSaved = std::move(onSaved), onFailed = std::move(onFailed), this]() mutable {
            const QImage grabbedImage = grabResult->image();
            const bool hasCallback = onSaved.isCallable() || onFailed.isCallable();
            const uint64_t requestId = hasCallback ? registerCallbacks(std::move(onSaved), std::move(onFailed)) : 0;
            const auto guard = m_guard;

            QThreadPool::globalInstance()->start([guard, requestId, grabbedImage, scaledRect, path]() {
                QImage image = grabbedImage;

                if (scaledRect.isValid()) {
                    image = image.copy(scaledRect);
                }

                const QString file = path.toLocalFile();
                const QString parent = QFileInfo(file).absolutePath();
                const bool success = QDir().mkpath(parent) && image.save(file);
                if (!success) {
                    qWarning() << "CUtils::saveItem: failed to save" << path;
                }

                if (requestId == 0) {
                    return;
                }

                postToOwner(guard, [requestId, file, path, success](CUtils* self) {
                    auto callbacks = self->takeCallbacks(requestId);
                    auto* engine = resolveJsEngine(self);
                    const QJSValue pathValue =
                        engine ? engine->toScriptValue(QVariant::fromValue(path)) : QJSValue(path.toString());
                    if (success) {
                        if (callbacks.primary.isCallable()) {
                            callbacks.primary.call({ QJSValue(file), pathValue });
                        }
                    } else if (callbacks.secondary.isCallable()) {
                        callbacks.secondary.call({ pathValue });
                    }
                });
            });
        });
}

bool CUtils::copyFile(const QUrl& source, const QUrl& target) const {
    return this->copyFile(source, target, true);
}

bool CUtils::copyFile(const QUrl& source, const QUrl& target, bool overwrite) const {
    if (!source.isLocalFile()) {
        qWarning() << "CUtils::copyFile: source" << source << "is not a local file";
        return false;
    }
    if (!target.isLocalFile()) {
        qWarning() << "CUtils::copyFile: target" << target << "is not a local file";
        return false;
    }

    if (overwrite) {
        QFile::remove(target.toLocalFile());
    }

    return QFile::copy(source.toLocalFile(), target.toLocalFile());
}

void CUtils::getDominantColour(QQuickItem* item, QJSValue callback) {
    this->getDominantColour(item, 128, std::move(callback));
}

void CUtils::getDominantColour(QQuickItem* item, int rescaleSize, QJSValue callback) {
    if (!item) {
        qWarning() << "CUtils::getDominantColour: an item is required";
        return;
    }

    if (!item->window() || !callback.isCallable()) {
        return;
    }

    const QSharedPointer<const QQuickItemGrabResult> grabResult = item->grabToImage();
    if (!grabResult) {
        return;
    }

    QObject::connect(grabResult.data(), &QQuickItemGrabResult::ready, this,
        [grabResult, rescaleSize, callback = std::move(callback), this]() mutable {
            const QImage image = grabResult->image();
            const uint64_t requestId = registerCallbacks(std::move(callback));
            const auto guard = m_guard;

            QThreadPool::globalInstance()->start([guard, requestId, image, rescaleSize]() {
                const QColor color = CUtils::findDominantColour(image, rescaleSize);

                postToOwner(guard, [requestId, color](CUtils* self) {
                    auto callbacks = self->takeCallbacks(requestId);
                    if (!callbacks.primary.isCallable()) {
                        return;
                    }
                    if (auto* engine = resolveJsEngine(self)) {
                        callbacks.primary.call({ engine->toScriptValue(QVariant::fromValue(color)) });
                    } else {
                        callbacks.primary.call({ QJSValue(color.name(QColor::HexArgb)) });
                    }
                });
            });
        });
}

void CUtils::getDominantColour(const QString& path, QJSValue callback) {
    this->getDominantColour(path, 128, std::move(callback));
}

void CUtils::getDominantColour(const QString& path, int rescaleSize, QJSValue callback) {
    if (path.isEmpty()) {
        qWarning() << "CUtils::getDominantColour: given path is empty";
        return;
    }

    if (!callback.isCallable()) {
        return;
    }

    const uint64_t requestId = registerCallbacks(std::move(callback));
    const auto guard = m_guard;

    QThreadPool::globalInstance()->start([guard, requestId, path, rescaleSize]() {
        const QImage image(path);

        if (image.isNull()) {
            qWarning() << "CUtils::getDominantColour: failed to load image" << path;
            postToOwner(guard, [requestId](CUtils* self) {
                self->takeCallbacks(requestId);
            });
            return;
        }

        const QColor color = CUtils::findDominantColour(image, rescaleSize);

        postToOwner(guard, [requestId, color](CUtils* self) {
            auto callbacks = self->takeCallbacks(requestId);
            if (!callbacks.primary.isCallable()) {
                return;
            }
            if (auto* engine = resolveJsEngine(self)) {
                callbacks.primary.call({ engine->toScriptValue(QVariant::fromValue(color)) });
            } else {
                callbacks.primary.call({ QJSValue(color.name(QColor::HexArgb)) });
            }
        });
    });
}

QColor CUtils::findDominantColour(const QImage& image, int rescaleSize) {
    if (image.isNull()) {
        qWarning() << "CUtils::findDominantColour: image is null";
        return QColor();
    }

    QImage img = image;

    if (rescaleSize > 0 && (img.width() > rescaleSize || img.height() > rescaleSize)) {
        img = img.scaled(rescaleSize, rescaleSize, Qt::KeepAspectRatio, Qt::FastTransformation);
    }

    if (img.format() != QImage::Format_ARGB32) {
        img = img.convertToFormat(QImage::Format_ARGB32);
    }

    std::unordered_map<uint32_t, int> colours;
    const int width = img.width();
    const int height = img.height();

    for (int y = 0; y < height; ++y) {
        const auto* line = reinterpret_cast<const QRgb*>(img.constScanLine(y));
        for (int x = 0; x < width; ++x) {
            const QRgb pixel = line[x];

            if (qAlpha(pixel) == 0) {
                continue;
            }

            const uint32_t r = static_cast<uint32_t>(qRed(pixel) & 0xF8);
            const uint32_t g = static_cast<uint32_t>(qGreen(pixel) & 0xF8);
            const uint32_t b = static_cast<uint32_t>(qBlue(pixel) & 0xF8);

            const uint32_t colour = (r << 16) | (g << 8) | b;
            ++colours[colour];
        }
    }

    uint32_t dominantColour = 0;
    int maxCount = 0;
    for (const auto& [colour, count] : colours) {
        if (count > maxCount) {
            dominantColour = colour;
            maxCount = count;
        }
    }

    return QColor::fromRgba((0xFFu << 24) | dominantColour);
}

void CUtils::getAverageLuminance(QQuickItem* item, QJSValue callback) {
    this->getAverageLuminance(item, 128, std::move(callback));
}

void CUtils::getAverageLuminance(QQuickItem* item, int rescaleSize, QJSValue callback) {
    if (!item) {
        qWarning() << "CUtils::getAverageLuminance: an item is required";
        return;
    }

    if (!item->window() || !callback.isCallable()) {
        return;
    }

    const QSharedPointer<const QQuickItemGrabResult> grabResult = item->grabToImage();
    if (!grabResult) {
        return;
    }

    QObject::connect(grabResult.data(), &QQuickItemGrabResult::ready, this,
        [grabResult, rescaleSize, callback = std::move(callback), this]() mutable {
            const QImage image = grabResult->image();
            const uint64_t requestId = registerCallbacks(std::move(callback));
            const auto guard = m_guard;

            QThreadPool::globalInstance()->start([guard, requestId, image, rescaleSize]() {
                const qreal luminance = CUtils::findAverageLuminance(image, rescaleSize);

                postToOwner(guard, [requestId, luminance](CUtils* self) {
                    auto callbacks = self->takeCallbacks(requestId);
                    if (callbacks.primary.isCallable()) {
                        callbacks.primary.call({ QJSValue(luminance) });
                    }
                });
            });
        });
}

void CUtils::getAverageLuminance(const QString& path, QJSValue callback) {
    this->getAverageLuminance(path, 128, std::move(callback));
}

void CUtils::getAverageLuminance(const QString& path, int rescaleSize, QJSValue callback) {
    if (path.isEmpty()) {
        qWarning() << "CUtils::getAverageLuminance: given path is empty";
        return;
    }

    if (!callback.isCallable()) {
        return;
    }

    const uint64_t requestId = registerCallbacks(std::move(callback));
    const auto guard = m_guard;

    QThreadPool::globalInstance()->start([guard, requestId, path, rescaleSize]() {
        const QImage image(path);

        if (image.isNull()) {
            qWarning() << "CUtils::getAverageLuminance: failed to load image" << path;
            postToOwner(guard, [requestId](CUtils* self) {
                self->takeCallbacks(requestId);
            });
            return;
        }

        const qreal luminance = CUtils::findAverageLuminance(image, rescaleSize);

        postToOwner(guard, [requestId, luminance](CUtils* self) {
            auto callbacks = self->takeCallbacks(requestId);
            if (callbacks.primary.isCallable()) {
                callbacks.primary.call({ QJSValue(luminance) });
            }
        });
    });
}

qreal CUtils::findAverageLuminance(const QImage& image, int rescaleSize) {
    if (image.isNull()) {
        qWarning() << "CUtils::findAverageLuminance: image is null";
        return 0.0;
    }

    QImage img = image;

    if (rescaleSize > 0 && (img.width() > rescaleSize || img.height() > rescaleSize)) {
        img = img.scaled(rescaleSize, rescaleSize, Qt::KeepAspectRatio, Qt::FastTransformation);
    }

    if (img.format() != QImage::Format_ARGB32) {
        img = img.convertToFormat(QImage::Format_ARGB32);
    }

    const int width = img.width();
    const int height = img.height();

    qreal totalLuminance = 0.0;
    int count = 0;

    for (int y = 0; y < height; ++y) {
        const auto* line = reinterpret_cast<const QRgb*>(img.constScanLine(y));
        for (int x = 0; x < width; ++x) {
            const QRgb pixel = line[x];

            if (qAlpha(pixel) == 0) {
                continue;
            }

            const qreal r = qRed(pixel) / 255.0;
            const qreal g = qGreen(pixel) / 255.0;
            const qreal b = qBlue(pixel) / 255.0;

            totalLuminance += std::sqrt(0.299 * r * r + 0.587 * g * g + 0.114 * b * b);
            ++count;
        }
    }

    return count == 0 ? 0.0 : totalLuminance / count;
}

QString CUtils::toLocalFile(const QUrl& url) const {
    if (!url.isLocalFile()) {
        qWarning() << "CUtils::toLocalFile: given url is not a local file" << url;
        return QString();
    }

    return url.toLocalFile();
}

} // namespace sitka
