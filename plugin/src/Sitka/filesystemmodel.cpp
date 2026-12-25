#include "filesystemmodel.hpp"

#include <algorithm>
#include <functional>
#include <optional>
#include <qdiriterator.h>
#include <qfuturewatcher.h>
#include <qpointer.h>
#include <qtconcurrentrun.h>

namespace sitka {

FileSystemModel::~FileSystemModel() {
    m_watcher.disconnect(this);
    ++m_generation;
    cancelAndWaitAllFutures();
}

void FileSystemModel::cancelAndWaitAllFutures() {
    auto entryFutures = std::move(m_futures);
    auto watchFutures = std::move(m_watchFutures);
    m_futures.clear();
    m_latestScanForDir.clear();
    m_watchFutures.clear();

    for (auto& future : entryFutures) {
        future.cancel();
    }
    for (auto& future : watchFutures) {
        future.cancel();
    }
    for (auto& future : entryFutures) {
        future.waitForFinished();
    }
    for (auto& future : watchFutures) {
        future.waitForFinished();
    }
}

int FileSystemModel::rowCount(const QModelIndex& parent) const {
    if (parent != QModelIndex()) {
        return 0;
    }
    return static_cast<int>(m_entries.size());
}

QVariant FileSystemModel::data(const QModelIndex& index, int role) const {
    if (role != Qt::UserRole || !index.isValid() || index.row() < 0 || index.row() >= m_entries.size()) {
        return QVariant();
    }
    return QVariant::fromValue(m_entries.at(index.row()));
}

QHash<int, QByteArray> FileSystemModel::roleNames() const {
    return { { Qt::UserRole, "modelData" } };
}

QString FileSystemModel::path() const {
    return m_path;
}

void FileSystemModel::setPath(const QString& path) {
    if (m_path == path) {
        return;
    }

    m_path = path;
    emit pathChanged();

    m_dir.setPath(m_path);
    update();
}

bool FileSystemModel::recursive() const {
    return m_recursive;
}

void FileSystemModel::setRecursive(bool recursive) {
    if (m_recursive == recursive) {
        return;
    }

    m_recursive = recursive;
    emit recursiveChanged();

    update();
}

bool FileSystemModel::watchChanges() const {
    return m_watchChanges;
}

void FileSystemModel::setWatchChanges(bool watchChanges) {
    if (m_watchChanges == watchChanges) {
        return;
    }

    m_watchChanges = watchChanges;
    emit watchChangesChanged();

    update();
}

bool FileSystemModel::showHidden() const {
    return m_showHidden;
}

void FileSystemModel::setShowHidden(bool showHidden) {
    if (m_showHidden == showHidden) {
        return;
    }

    m_showHidden = showHidden;
    emit showHiddenChanged();

    update();
}

FileSystemModel::Filter FileSystemModel::filter() const {
    return m_filter;
}

void FileSystemModel::setFilter(Filter filter) {
    if (m_filter == filter) {
        return;
    }

    m_filter = filter;
    emit filterChanged();

    update();
}

QList<FileSystemEntry*> FileSystemModel::entries() const {
    return m_entries;
}

void FileSystemModel::watchDirIfRecursive(const QString& path) {
    if (!m_recursive || !m_watchChanges || path.isEmpty()) {
        return;
    }

    const auto currentDir = m_dir;
    const bool showHidden = m_showHidden;
    const quint64 generation = m_generation;
    const quint64 watchId = m_nextWatchId++;

    const auto future = QtConcurrent::run([showHidden, path](QPromise<QStringList>& promise) {
        QDir::Filters filters = QDir::Dirs | QDir::NoDotAndDotDot;
        if (showHidden) {
            filters |= QDir::Hidden;
        }

        QDirIterator iter(path, filters, QDirIterator::Subdirectories);
        QStringList dirs;
        while (iter.hasNext()) {
            if (promise.isCanceled()) {
                return;
            }
            dirs << iter.next();
        }
        if (!promise.isCanceled()) {
            promise.addResult(dirs);
        }
    });

    m_watchFutures.insert(watchId, future);

    const auto watcher = new QFutureWatcher<QStringList>(this);
    QPointer<FileSystemModel> self(this);
    connect(watcher, &QFutureWatcher<QStringList>::finished, this,
        [self, currentDir, showHidden, generation, watchId, watcher]() {
            watcher->deleteLater();
            if (!self) {
                return;
            }
            self->m_watchFutures.remove(watchId);
            if (generation != self->m_generation || !watcher->future().isResultReadyAt(0)) {
                return;
            }
            const auto paths = watcher->result();
            if (currentDir == self->m_dir && showHidden == self->m_showHidden && self->m_recursive
                && self->m_watchChanges && !paths.isEmpty()) {
                self->m_watcher.addPaths(paths);
            }
        });
    watcher->setFuture(future);
}

void FileSystemModel::update() {
    ++m_generation;
    updateWatcher();
    updateEntries();
}

void FileSystemModel::updateWatcher() {
    for (auto& future : m_watchFutures) {
        future.cancel();
    }

    if (!m_watcher.directories().isEmpty()) {
        m_watcher.removePaths(m_watcher.directories());
    }

    if (!m_watchChanges || m_path.isEmpty()) {
        return;
    }

    m_watcher.addPath(m_path);
    watchDirIfRecursive(m_path);
}

void FileSystemModel::updateEntries() {
    for (auto& future : m_futures) {
        future.cancel();
    }
    m_latestScanForDir.clear();

    if (m_path.isEmpty()) {
        if (!m_entries.isEmpty()) {
            beginResetModel();
            qDeleteAll(m_entries);
            m_entries.clear();
            endResetModel();
            emit entriesChanged();
        }

        return;
    }

    updateEntriesForDir(m_path);
}

void FileSystemModel::updateEntriesForDir(const QString& dir) {
    if (m_path.isEmpty() || dir.isEmpty()) {
        return;
    }

    const bool recursive = m_recursive;
    const bool showHidden = m_showHidden;
    const auto filter = m_filter;
    const quint64 generation = m_generation;
    const quint64 scanId = m_nextScanId++;

    const QString cleanDir = QDir::cleanPath(dir);
    const QString cleanRoot = QDir::cleanPath(m_path);
    const bool isRoot = (cleanDir == cleanRoot);
    const QString dirPrefix = cleanDir.endsWith(QLatin1Char('/')) ? cleanDir : cleanDir + QLatin1Char('/');

    // Snapshot entry paths by value on the GUI thread so the worker never
    // touches FileSystemEntry* pointers that may be deleted concurrently.
    QSet<QString> oldPaths;
    oldPaths.reserve(m_entries.size());
    for (const auto* entry : m_entries) {
        const QString entryPath = entry->path();
        if (isRoot || QDir::cleanPath(entryPath).startsWith(dirPrefix)) {
            oldPaths.insert(entryPath);
        }
    }

    if (const auto prevIt = m_latestScanForDir.constFind(cleanDir); prevIt != m_latestScanForDir.constEnd()) {
        if (auto futIt = m_futures.find(prevIt.value()); futIt != m_futures.end()) {
            futIt.value().cancel();
        }
    }
    m_latestScanForDir.insert(cleanDir, scanId);

    const auto future = QtConcurrent::run([dir, recursive, showHidden, filter, oldPaths](
                                              QPromise<QPair<QSet<QString>, QSet<QString>>>& promise) {
        const auto flags = recursive ? QDirIterator::Subdirectories : QDirIterator::NoIteratorFlags;

        std::optional<QDirIterator> iter;

        if (filter == Images) {
            QStringList nameFilters;
            for (const auto& format : QImageReader::supportedImageFormats()) {
                nameFilters << "*." + format;
            }

            QDir::Filters filters = QDir::Files;
            if (showHidden) {
                filters |= QDir::Hidden;
            }

            iter.emplace(dir, nameFilters, filters, flags);
        } else {
            QDir::Filters filters;

            if (filter == Files) {
                filters = QDir::Files;
            } else if (filter == Dirs) {
                filters = QDir::Dirs | QDir::NoDotAndDotDot;
            } else {
                filters = QDir::Dirs | QDir::Files | QDir::NoDotAndDotDot;
            }

            if (showHidden) {
                filters |= QDir::Hidden;
            }

            iter.emplace(dir, filters, flags);
        }

        QSet<QString> newPaths;
        while (iter->hasNext()) {
            if (promise.isCanceled()) {
                return;
            }

            const QString path = iter->next();

            if (filter == Images) {
                QImageReader reader(path);
                if (!reader.canRead()) {
                    continue;
                }
            }

            newPaths.insert(path);
        }

        if (promise.isCanceled() || newPaths == oldPaths) {
            return;
        }

        promise.addResult(qMakePair(oldPaths - newPaths, newPaths - oldPaths));
    });

    m_futures.insert(scanId, future);

    const auto watcher = new QFutureWatcher<QPair<QSet<QString>, QSet<QString>>>(this);
    QPointer<FileSystemModel> self(this);

    connect(watcher, &QFutureWatcher<QPair<QSet<QString>, QSet<QString>>>::finished, this,
        [self, cleanDir, generation, scanId, watcher]() {
            watcher->deleteLater();
            if (!self) {
                return;
            }

            self->m_futures.remove(scanId);
            const auto latestIt = self->m_latestScanForDir.constFind(cleanDir);
            const bool isLatest = (latestIt != self->m_latestScanForDir.constEnd() && latestIt.value() == scanId);
            if (isLatest) {
                self->m_latestScanForDir.remove(cleanDir);
            }

            if (generation != self->m_generation || !isLatest || !watcher->future().isResultReadyAt(0)) {
                return;
            }

            const auto result = watcher->result();
            self->applyChanges(result.first, result.second);
        });

    watcher->setFuture(future);
}

void FileSystemModel::applyChanges(const QSet<QString>& removedPaths, const QSet<QString>& addedPaths) {
    bool changed = false;

    QList<int> removedIndices;
    for (int i = 0; i < m_entries.size(); ++i) {
        if (removedPaths.contains(m_entries[i]->path())) {
            removedIndices << i;
        }
    }
    std::sort(removedIndices.begin(), removedIndices.end(), std::greater<int>());

    const auto flushRemovals = [this, &changed](int endIdx, int startIdx) {
        beginRemoveRows(QModelIndex(), endIdx, startIdx);
        for (int i = startIdx; i >= endIdx; --i) {
            const QString removedPath = m_entries[i]->path();
            delete m_entries.takeAt(i);
            emit removed(removedPath);
        }
        endRemoveRows();
        changed = true;
    };

    int start = -1;
    int end = -1;
    for (int idx : removedIndices) {
        if (start == -1) {
            start = idx;
            end = idx;
        } else if (idx == end - 1) {
            end = idx;
        } else {
            flushRemovals(end, start);
            start = idx;
            end = idx;
        }
    }
    if (start != -1) {
        flushRemovals(end, start);
    }

    QSet<QString> existingPaths;
    existingPaths.reserve(m_entries.size());
    for (const auto* entry : m_entries) {
        existingPaths.insert(entry->path());
    }

    QList<FileSystemEntry*> newEntries;
    newEntries.reserve(addedPaths.size());
    for (const auto& path : addedPaths) {
        if (!existingPaths.contains(path)) {
            newEntries << new FileSystemEntry(path, m_dir.relativeFilePath(path), this);
        }
    }
    std::sort(newEntries.begin(), newEntries.end(), &FileSystemModel::compareEntries);

    const auto flushInsertions = [this, &changed](int insertRow, const QList<FileSystemEntry*>& batch) {
        beginInsertRows(QModelIndex(), insertRow, insertRow + static_cast<int>(batch.size()) - 1);
        for (int i = 0; i < batch.size(); ++i) {
            m_entries.insert(insertRow + i, batch[i]);
        }
        endInsertRows();
        for (FileSystemEntry* item : batch) {
            emit added(item);
        }
        changed = true;
    };

    int insertStart = -1;
    QList<FileSystemEntry*> batchItems;
    for (FileSystemEntry* entry : newEntries) {
        const auto it = std::lower_bound(m_entries.begin(), m_entries.end(), entry, &FileSystemModel::compareEntries);
        const int row = static_cast<int>(it - m_entries.begin());

        if (insertStart == -1) {
            insertStart = row;
            batchItems << entry;
        } else if (row == insertStart) {
            batchItems << entry;
        } else {
            flushInsertions(insertStart, batchItems);
            const auto nextIt =
                std::lower_bound(m_entries.begin(), m_entries.end(), entry, &FileSystemModel::compareEntries);
            insertStart = static_cast<int>(nextIt - m_entries.begin());
            batchItems.clear();
            batchItems << entry;
        }
    }
    if (!batchItems.isEmpty()) {
        flushInsertions(insertStart, batchItems);
    }

    if (changed) {
        emit entriesChanged();
    }
}

bool FileSystemModel::compareEntries(const FileSystemEntry* a, const FileSystemEntry* b) {
    if (a->isDir() != b->isDir()) {
        return a->isDir();
    }
    return a->relativePath().localeAwareCompare(b->relativePath()) < 0;
}

} // namespace sitka
