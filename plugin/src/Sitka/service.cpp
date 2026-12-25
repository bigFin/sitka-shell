#include "service.hpp"

#include <qdebug.h>

namespace sitka {

Service::Service(QObject* parent)
    : QObject(parent)
    , m_refCount(0) {}

int Service::refCount() {
    QMutexLocker locker(&m_mutex);
    return m_refCount;
}

void Service::ref() {
    bool crossedZero;

    {
        QMutexLocker locker(&m_mutex);
        crossedZero = m_refCount == 0;
        m_refCount++;
    }
    emit refCountChanged();

    if (crossedZero) {
        QMetaObject::invokeMethod(this, &Service::reconcileRunningState, Qt::QueuedConnection);
    }
}

void Service::unref() {
    bool crossedZero;

    {
        QMutexLocker locker(&m_mutex);
        if (m_refCount == 0) {
            qWarning() << "ServiceRef::unref: attempted to unref service with no active refs";
            return;
        }
        crossedZero = --m_refCount == 0;
    }
    emit refCountChanged();

    if (crossedZero) {
        QMetaObject::invokeMethod(this, &Service::reconcileRunningState, Qt::QueuedConnection);
    }
}

void Service::reconcileRunningState() {
    // Different callers can post their zero-crossing updates out of order.
    // On the service thread, act on the current count, not the original transition.
    if (refCount() > 0) {
        start();
    } else {
        stop();
    }
}

} // namespace sitka
