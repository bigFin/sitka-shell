#pragma once

#include <QtQuick/qquickitem.h>
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <qhash.h>
#include <qjsvalue.h>
#include <qobject.h>
#include <qqmlintegration.h>

namespace sitka {

class CUtils : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit CUtils(QObject* parent = nullptr);
    ~CUtils() override;

    // clang-format off
    Q_INVOKABLE void saveItem(QQuickItem* target, const QUrl& path);
    Q_INVOKABLE void saveItem(QQuickItem* target, const QUrl& path, const QRect& rect);
    Q_INVOKABLE void saveItem(QQuickItem* target, const QUrl& path, QJSValue onSaved);
    Q_INVOKABLE void saveItem(QQuickItem* target, const QUrl& path, QJSValue onSaved, QJSValue onFailed);
    Q_INVOKABLE void saveItem(QQuickItem* target, const QUrl& path, const QRect& rect, QJSValue onSaved);
    Q_INVOKABLE void saveItem(QQuickItem* target, const QUrl& path, const QRect& rect, QJSValue onSaved, QJSValue onFailed);
    // clang-format on

    Q_INVOKABLE bool copyFile(const QUrl& source, const QUrl& target) const;
    Q_INVOKABLE bool copyFile(const QUrl& source, const QUrl& target, bool overwrite) const;

    Q_INVOKABLE void getDominantColour(QQuickItem* item, QJSValue callback);
    Q_INVOKABLE void getDominantColour(QQuickItem* item, int rescaleSize, QJSValue callback);
    Q_INVOKABLE void getDominantColour(const QString& path, QJSValue callback);
    Q_INVOKABLE void getDominantColour(const QString& path, int rescaleSize, QJSValue callback);

    Q_INVOKABLE void getAverageLuminance(QQuickItem* item, QJSValue callback);
    Q_INVOKABLE void getAverageLuminance(QQuickItem* item, int rescaleSize, QJSValue callback);
    Q_INVOKABLE void getAverageLuminance(const QString& path, QJSValue callback);
    Q_INVOKABLE void getAverageLuminance(const QString& path, int rescaleSize, QJSValue callback);

    Q_INVOKABLE QString toLocalFile(const QUrl& url) const;

private:
    struct LifetimeGuard {
        std::mutex mutex;
        CUtils* owner = nullptr;
    };

    struct PendingCallbacks {
        QJSValue primary;
        QJSValue secondary;
    };

    std::shared_ptr<LifetimeGuard> m_guard;
    QHash<uint64_t, PendingCallbacks> m_pendingCallbacks;
    uint64_t m_nextRequestId = 1;

    uint64_t registerCallbacks(QJSValue primary, QJSValue secondary = QJSValue());
    PendingCallbacks takeCallbacks(uint64_t requestId);
    static void postToOwner(const std::shared_ptr<LifetimeGuard>& guard, std::function<void(CUtils*)> fn);

    static QColor findDominantColour(const QImage& image, int rescaleSize);
    static qreal findAverageLuminance(const QImage& image, int rescaleSize);
};

} // namespace sitka
