#include "externalpower.hpp"

#include <QDBusConnectionInterface>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>

namespace sitka {
namespace {
const QString upower = QStringLiteral("org.freedesktop.UPower");
const QString path = QStringLiteral("/org/freedesktop/UPower");
const QString properties = QStringLiteral("org.freedesktop.DBus.Properties");
const QString onBatteryKey = QStringLiteral("OnBattery");
}

ExternalPower::ExternalPower(QObject* parent) : QObject(parent) {
    const auto bus = QDBusConnection::systemBus();
    auto* daemon = bus.interface();
    if (!daemon) return;
    auto* watcher = new QDBusServiceWatcher(upower, bus, QDBusServiceWatcher::WatchForOwnerChange, this);
    connect(watcher, &QDBusServiceWatcher::serviceOwnerChanged, this,
            [this](const QString&, const QString&, const QString& owner) { watchOwner(owner); });
    const auto owner = daemon->serviceOwner(upower);
    if (owner.isValid()) watchOwner(owner.value());
    else daemon->asyncCall(QStringLiteral("StartServiceByName"), upower, uint(0));
}

void ExternalPower::watchOwner(const QString& owner) {
    if (mOwner == owner) return;
    auto bus = QDBusConnection::systemBus();
    const auto slot = SLOT(propertiesChanged(QString,QVariantMap,QStringList,QDBusMessage));
    if (!mOwner.isEmpty()) bus.disconnect(mOwner, path, properties, QStringLiteral("PropertiesChanged"), this, slot);
    mOwner = owner;
    ++mRevision;
    update();
    if (owner.isEmpty()) return;
    bus.connect(owner, path, properties, QStringLiteral("PropertiesChanged"), this, slot);
    readProperty();
}

void ExternalPower::readProperty() {
    auto get = QDBusMessage::createMethodCall(mOwner, path, properties, QStringLiteral("Get"));
    get << upower << onBatteryKey;
    auto* call = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(get), this);
    connect(call, &QDBusPendingCallWatcher::finished, this, [this, revision = mRevision](QDBusPendingCallWatcher* call) {
        const QDBusPendingReply<QDBusVariant> reply = *call;
        if (revision == mRevision && reply.isValid()) update(reply.value().variant());
        call->deleteLater();
    });
}

void ExternalPower::propertiesChanged(const QString& interface, const QVariantMap& changed,
                                      const QStringList& invalidated, const QDBusMessage& message) {
    if (interface != upower || message.service() != mOwner) return;
    if (changed.contains(onBatteryKey)) {
        ++mRevision;
        update(changed.value(onBatteryKey));
    } else if (invalidated.contains(onBatteryKey)) {
        ++mRevision;
        update();
        readProperty();
    }
}

void ExternalPower::update(const QVariant& onBattery) {
    const bool ac = onBattery.metaType().id() == QMetaType::Bool && !onBattery.toBool();
    if (ac == mOnAc) return;
    mOnAc = ac;
    emit onAcChanged();
}

} // namespace sitka
