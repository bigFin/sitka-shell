#pragma once

#include <QDBusMessage>
#include <QObject>
#include <QVariantMap>
#include <qqmlintegration.h>

namespace sitka {

// UPower's QML onBattery is only a bool: its default false isn't evidence of AC.
class ExternalPower : public QObject {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool onAc READ onAc NOTIFY onAcChanged)

public:
    explicit ExternalPower(QObject* parent = nullptr);
    bool onAc() const { return mOnAc; }

signals:
    void onAcChanged();

private slots:
    void propertiesChanged(const QString& interface, const QVariantMap& changed,
                           const QStringList& invalidated, const QDBusMessage& message);

private:
    void watchOwner(const QString& owner);
    void readProperty();
    void update(const QVariant& onBattery = {});
    QString mOwner;
    quint64 mRevision = 0;
    bool mOnAc = false;
};

} // namespace sitka
