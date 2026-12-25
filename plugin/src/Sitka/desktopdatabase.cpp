#include "desktopdatabase.hpp"

#include <QDir>
#include <QDirIterator>
#include <QMetaObject>
#include <QPointer>
#include <QProcess>
#include <QRegularExpression>
#include <QSet>
#include <QSettings>
#include <QStandardPaths>
#include <QThreadPool>

namespace sitka {

DesktopDatabase::DesktopDatabase(QObject* parent) : QObject(parent) {
    // Run scan in background to avoid blocking startup
    startScan();
}

DesktopDatabase::~DesktopDatabase() {
    m_scanGeneration.fetch_add(1, std::memory_order_acq_rel);
    qDeleteAll(m_apps);
    m_apps.clear();
}

QList<QObject*> DesktopDatabase::applications() const {
    return m_apps;
}

void DesktopDatabase::reload() {
    startScan();
}

void DesktopDatabase::startScan() {
    const quint64 generation = m_scanGeneration.fetch_add(1, std::memory_order_acq_rel) + 1;
    QPointer<DesktopDatabase> self(this);

    QThreadPool::globalInstance()->start([self, generation] {
        QList<DesktopEntryData> entries = scanEntries();

        if (!self) {
            return;
        }

        QMetaObject::invokeMethod(
            self,
            [self, generation, entries = std::move(entries)]() {
                if (!self || self->m_scanGeneration.load(std::memory_order_acquire) != generation) {
                    return;
                }

                QList<QObject*> newApps;
                newApps.reserve(entries.size());
                for (const DesktopEntryData& data : entries) {
                    newApps.append(new DesktopEntryWrapper(data, self));
                }

                qDeleteAll(self->m_apps);
                self->m_apps = std::move(newApps);
                emit self->applicationsChanged();
            },
            Qt::QueuedConnection);
    });
}

QList<DesktopEntryData> DesktopDatabase::scanEntries() {
    QList<DesktopEntryData> entries;
    const QStringList dirs = QStandardPaths::standardLocations(QStandardPaths::ApplicationsLocation);
    static const QRegularExpression fieldCodeRegex(QStringLiteral("%[fFuUick]"));

    QSet<QString> seenIds;

    for (const QString& dirPath : dirs) {
        if (!QDir(dirPath).exists()) continue;

        QDirIterator it(dirPath, QStringList() << "*.desktop", QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            const QString path = it.next();

            // Calculate ID based on XDG spec (relative path, slash to dash)
            QString relPath = QDir(dirPath).relativeFilePath(path);
            QString id = relPath.replace("/", "-");

            if (seenIds.contains(id)) continue;
            seenIds.insert(id);

            QSettings settings(path, QSettings::IniFormat);
            settings.beginGroup("Desktop Entry");

            if (settings.value("Hidden", false).toBool() || settings.value("NoDisplay", false).toBool()) {
                continue;
            }

            // Type must be Application
            if (settings.value("Type").toString() != "Application") {
                continue;
            }

            DesktopEntryData data;
            data.id = id;
            data.name = settings.value("Name").toString();
            data.comment = settings.value("Comment").toString();
            data.execString = settings.value("Exec").toString();
            data.startupClass = settings.value("StartupWMClass").toString();
            data.genericName = settings.value("GenericName").toString();
            data.categories = settings.value("Categories").toString().split(";", Qt::SkipEmptyParts);
            data.keywords = settings.value("Keywords").toString().split(";", Qt::SkipEmptyParts);
            data.workingDirectory = settings.value("Path").toString();
            data.runInTerminal = settings.value("Terminal", false).toBool();

            QString iconStr = settings.value("Icon").toString();
            if (iconStr.startsWith("/")) {
                data.icon = QUrl::fromLocalFile(iconStr);
            } else if (!iconStr.isEmpty()) {
                data.icon = QUrl(iconStr); // Theme icon name
            }

            // Parse Exec command
            QString exec = data.execString;
            if (exec.isEmpty()) continue;

            // Remove field codes like %f, %u, %i, %c, %k
            exec.remove(fieldCodeRegex);

            QStringList args = QProcess::splitCommand(exec);
            if (!args.isEmpty()) {
                data.command = args;
                entries.append(std::move(data));
            }
        }
    }

    return entries;
}

} // namespace sitka
