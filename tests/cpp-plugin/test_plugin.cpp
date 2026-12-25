#include "audiocollector.hpp"
#include "audioprovider.hpp"
#include "cachingimagemanager.hpp"
#include "cavaprovider.hpp"
#include "cutils.hpp"
#include "desktopdatabase.hpp"
#include "filesystemmodel.hpp"
#include "service.hpp"
#include "wallpaperfeed.hpp"

#include <QColor>
#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QGuiApplication>
#include <QImage>
#include <QImageReader>
#include <QJSEngine>
#include <QJSValue>
#include <QProcess>
#include <QQmlEngine>
#include <QQuickItem>
#include <QRegularExpression>
#include <QSet>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QThread>
#include <QThreadPool>

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstdint>
#include <cstring>
#include <fcntl.h>
#include <limits>
#include <memory>
#include <semaphore>
#include <thread>
#include <time.h>
#include <unistd.h>
#include <utility>
#include <vector>

using sitka::AudioCollector;
using sitka::CachingImageManager;
using sitka::CUtils;
using sitka::DesktopDatabase;
using sitka::FileSystemModel;

namespace {

bool writeSolidPng(const QString& path, const QColor& color, int width = 32, int height = 32) {
    QImage img(width, height, QImage::Format_ARGB32);
    img.fill(color);
    return img.save(path, "PNG");
}

void populateDir(const QString& dirPath, const QString& prefix, int count) {
    QDir dir(dirPath);
    for (int i = 0; i < count; ++i) {
        QFile file(dir.filePath(QStringLiteral("%1_%2.txt").arg(prefix).arg(i, 3, 10, QLatin1Char('0'))));
        if (file.open(QIODevice::WriteOnly)) {
            file.write("sitka-test");
        }
    }
}

class CallbackProbe : public QObject {
    Q_OBJECT

public:
    explicit CallbackProbe(QThread* expectedThread, QObject* parent = nullptr)
        : QObject(parent)
        , m_expectedThread(expectedThread) {}

    Q_INVOKABLE void recordColor(const QVariant& value) {
        ++colorCalls;
        allOnGuiThread = allOnGuiThread && (QThread::currentThread() == m_expectedThread);
        lastColor = value.canConvert<QColor>() ? value.value<QColor>() : QColor(value.toString());
    }

    Q_INVOKABLE void recordLuminance(double value) {
        ++luminanceCalls;
        allOnGuiThread = allOnGuiThread && (QThread::currentThread() == m_expectedThread);
        lastLuminance = value;
    }

    int colorCalls = 0;
    int luminanceCalls = 0;
    bool allOnGuiThread = true;
    QColor lastColor;
    double lastLuminance = -1.0;

private:
    QThread* m_expectedThread;
};

class ServiceProbe : public sitka::Service {
public:
    bool running = false;
    int stops = 0;

private:
    void start() override { running = true; }
    void stop() override { running = false; ++stops; }
};

struct AudioProbeState {
    std::atomic<bool> processed{false};
    bool destroyedOnWorker = false;
};

class AudioProcessorProbe : public sitka::AudioProcessor {
public:
    explicit AudioProcessorProbe(AudioProbeState& state) : m_state(state) {}

    ~AudioProcessorProbe() override {
        m_state.destroyedOnWorker = QThread::currentThread() == thread() &&
            QThread::currentThread() != QCoreApplication::instance()->thread();
    }

private:
    AudioProbeState& m_state;
    void process() override { m_state.processed = true; }
};

class AudioProviderProbe : public sitka::AudioProvider {
public:
    explicit AudioProviderProbe(AudioProbeState& state) {
        m_processor = new AudioProcessorProbe(state);
        init();
    }
};

// F_GETLK only reports other processes' locks. Let the fixture write frames
// while this process holds the producer lock until its stdin is closed.
int lockWallpaperFeed(const char* path) {
    const int fd = ::open(path, O_RDWR | O_CLOEXEC);
    struct flock lock {};
    lock.l_type = F_WRLCK;
    lock.l_whence = SEEK_SET;
    if (fd < 0 || ::fcntl(fd, F_SETLK, &lock) != 0) return 1;
    std::puts("ready");
    std::fflush(stdout);
    char unused;
    const auto result = ::read(STDIN_FILENO, &unused, sizeof(unused));
    ::close(fd);
    return result == 0 ? 0 : 2;
}

class WallpaperLockProcess : public QProcess {
public:
    ~WallpaperLockProcess() override {
        if (state() == NotRunning) return;
        closeWriteChannel();
        if (!waitForFinished(1000)) {
            kill();
            waitForFinished(1000);
        }
    }
};

} // namespace

class SitkaPluginTests : public QObject {
    Q_OBJECT

private slots:
    void fileSystemModelRapidSwitchAndEmpty();
    void fileSystemModelDestructionInFlight();
    void fileSystemModelRecursiveSubdirIsolation();
    void cutilsColorsLuminanceAndGuiThread();
    void cutilsNullEngineSafety();
    void cutilsDestructionInFlight();
    void audioCollectorChunkTailZeroing();
    void audioCollectorSpaBufferBoundsAndOffset();
    void audioCollectorConcurrentReadWrite();
    void audioCollectorStartStopRestartNoDeadlock();
    void serviceRefCountHandoff();
    void audioProviderTeardown();
    void cavaOversizedBarsAndRecovery();
    void wallpaperFrameOrientationAndBounds();
    void desktopDatabaseDestructionInFlightAndThreadAffinity();
    void cachingImageManagerMissingFileAndDestroyedItem();
};

void SitkaPluginTests::fileSystemModelRapidSwitchAndEmpty() {
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    const QString dirA = temp.filePath(QStringLiteral("dirA"));
    const QString dirB = temp.filePath(QStringLiteral("dirB"));
    QVERIFY(QDir().mkpath(dirA) && QDir().mkpath(dirB));
    populateDir(dirA, QStringLiteral("alpha"), 80);
    populateDir(dirB, QStringLiteral("beta"), 60);

    FileSystemModel model;
    model.setWatchChanges(false);

    // Rapidly switch paths and clear while previous scans are still in flight.
    for (int i = 0; i < 15; ++i) {
        model.setPath(dirA);
        model.setPath(dirB);
        model.setPath(QString());
        model.setPath(dirA);
        model.setPath(dirB);
    }

    QTRY_COMPARE_WITH_TIMEOUT(model.rowCount(), 60, 5000);
    QThreadPool::globalInstance()->waitForDone(5000);
    QCoreApplication::processEvents();
    QCOMPARE(model.rowCount(), 60);

    QSet<QString> seen;
    for (int i = 0; i < model.rowCount(); ++i) {
        const auto* entry = model.entries().at(i);
        QVERIFY(entry != nullptr);
        QVERIFY2(entry->name().startsWith(QStringLiteral("beta_")), qPrintable(entry->name()));
        QVERIFY(!seen.contains(entry->path()));
        seen.insert(entry->path());
        if (i > 0) {
            QVERIFY(model.entries().at(i - 1)->relativePath().localeAwareCompare(entry->relativePath()) < 0);
        }
    }

    // Clearing path while a scan is in flight must stay empty.
    model.setPath(dirA);
    model.setPath(QString());
    QThreadPool::globalInstance()->waitForDone(5000);
    QCoreApplication::processEvents();
    QCOMPARE(model.rowCount(), 0);
    QVERIFY(model.entries().isEmpty());
}

void SitkaPluginTests::fileSystemModelDestructionInFlight() {
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    const QString sub1 = temp.filePath(QStringLiteral("nested/one"));
    const QString sub2 = temp.filePath(QStringLiteral("nested/two"));
    QVERIFY(QDir().mkpath(sub1) && QDir().mkpath(sub2));
    populateDir(sub1, QStringLiteral("f1"), 60);
    populateDir(sub2, QStringLiteral("f2"), 60);

    for (int i = 0; i < 12; ++i) {
        auto model = std::make_unique<FileSystemModel>();
        model->setRecursive(true);
        model->setWatchChanges(true);
        model->setPath(temp.path());
        model->setFilter(FileSystemModel::Files);
        model->setPath(sub1);
        model->setPath(temp.path());
        // Destroy immediately while QtConcurrent scans and watch crawls are in flight.
        model.reset();
        QCoreApplication::processEvents();
    }

    QVERIFY(QThreadPool::globalInstance()->waitForDone(5000));
    QCoreApplication::processEvents();
}

void SitkaPluginTests::fileSystemModelRecursiveSubdirIsolation() {
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    const QString subA = temp.filePath(QStringLiteral("a"));
    const QString subB = temp.filePath(QStringLiteral("b"));
    QVERIFY(QDir().mkpath(subA) && QDir().mkpath(subB));
    populateDir(subA, QStringLiteral("afile"), 3);
    populateDir(subB, QStringLiteral("bfile"), 3);

    FileSystemModel model;
    model.setRecursive(true);
    model.setFilter(FileSystemModel::Files);
    model.setWatchChanges(true);
    model.setPath(temp.path());
    QTRY_COMPARE_WITH_TIMEOUT(model.rowCount(), 6, 5000);
    QThreadPool::globalInstance()->waitForDone(5000);
    QCoreApplication::processEvents();

    // Adding a file in subA must preserve entries in sibling subB.
    QFile addedFile(QDir(subA).filePath(QStringLiteral("afile_new.txt")));
    QVERIFY(addedFile.open(QIODevice::WriteOnly));
    addedFile.write("added");
    addedFile.close();

    QTRY_COMPARE_WITH_TIMEOUT(model.rowCount(), 7, 5000);
    int countB = 0;
    for (const auto* entry : model.entries()) {
        if (entry->name().startsWith(QStringLiteral("bfile_"))) {
            ++countB;
        }
    }
    QCOMPARE(countB, 3);
}

void SitkaPluginTests::cutilsColorsLuminanceAndGuiThread() {
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    const QString redPath = temp.filePath(QStringLiteral("red.png"));
    const QString bluePath = temp.filePath(QStringLiteral("blue.png"));
    const QString grayPath = temp.filePath(QStringLiteral("gray.png"));
    QVERIFY(writeSolidPng(redPath, QColor(255, 0, 0)));
    QVERIFY(writeSolidPng(bluePath, QColor(0, 0, 255)));
    QVERIFY(writeSolidPng(grayPath, QColor(128, 128, 128)));

    QQmlEngine engine;
    CUtils utils;
    QQmlEngine::setObjectOwnership(&utils, QQmlEngine::CppOwnership);
    engine.globalObject().setProperty(QStringLiteral("cutils"), engine.newQObject(&utils));

    CallbackProbe probe(QCoreApplication::instance()->thread());
    QQmlEngine::setObjectOwnership(&probe, QQmlEngine::CppOwnership);
    engine.globalObject().setProperty(QStringLiteral("probe"), engine.newQObject(&probe));

    QJSValue colorCb = engine.evaluate(QStringLiteral("(function(c) { probe.recordColor(c); })"));
    QJSValue lumCb = engine.evaluate(QStringLiteral("(function(l) { probe.recordLuminance(l); })"));
    QVERIFY(colorCb.isCallable() && lumCb.isCallable());

    // Pure red: must be red (not blue) and luminance ~= sqrt(0.299) ~= 0.5468.
    utils.getDominantColour(redPath, colorCb);
    utils.getAverageLuminance(redPath, lumCb);
    QTRY_COMPARE_WITH_TIMEOUT(probe.colorCalls, 1, 5000);
    QTRY_COMPARE_WITH_TIMEOUT(probe.luminanceCalls, 1, 5000);
    QVERIFY(probe.allOnGuiThread);
    QVERIFY2(probe.lastColor.red() >= 248 && probe.lastColor.green() == 0 && probe.lastColor.blue() == 0,
        qPrintable(probe.lastColor.name()));
    const double redLum = probe.lastLuminance;
    QVERIFY(std::abs(redLum - std::sqrt(0.299)) < 0.01);

    // Pure blue: must be blue (not red) and luminance ~= sqrt(0.114) ~= 0.3376.
    utils.getDominantColour(bluePath, colorCb);
    utils.getAverageLuminance(bluePath, lumCb);
    QTRY_COMPARE_WITH_TIMEOUT(probe.colorCalls, 2, 5000);
    QTRY_COMPARE_WITH_TIMEOUT(probe.luminanceCalls, 2, 5000);
    QVERIFY(probe.allOnGuiThread);
    QVERIFY2(probe.lastColor.blue() >= 248 && probe.lastColor.red() == 0 && probe.lastColor.green() == 0,
        qPrintable(probe.lastColor.name()));
    const double blueLum = probe.lastLuminance;
    QVERIFY(std::abs(blueLum - std::sqrt(0.114)) < 0.01);
    QVERIFY(redLum > blueLum);

    // Mid-gray (#808080): dominant color (128, 128, 128), luminance 128/255 ~= 0.5020.
    utils.getDominantColour(grayPath, colorCb);
    utils.getAverageLuminance(grayPath, lumCb);
    QTRY_COMPARE_WITH_TIMEOUT(probe.colorCalls, 3, 5000);
    QTRY_COMPARE_WITH_TIMEOUT(probe.luminanceCalls, 3, 5000);
    QVERIFY(probe.allOnGuiThread);
    QCOMPARE(probe.lastColor, QColor(128, 128, 128));
    QVERIFY(std::abs(probe.lastLuminance - (128.0 / 255.0)) < 0.01);
}

void SitkaPluginTests::cutilsNullEngineSafety() {
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    const QString redPath = temp.filePath(QStringLiteral("red.png"));
    QVERIFY(writeSolidPng(redPath, QColor(255, 0, 0)));

    QJSEngine engine;
    CallbackProbe probe(QCoreApplication::instance()->thread());
    QJSEngine::setObjectOwnership(&probe, QJSEngine::CppOwnership);
    engine.globalObject().setProperty(QStringLiteral("probe"), engine.newQObject(&probe));
    QJSValue colorCb = engine.evaluate(QStringLiteral("(function(c) { probe.recordColor(c); })"));

    // Intentionally NOT exposed to engine: qmlEngine/qjsEngine(&utils) are nullptr.
    CUtils utils;
    utils.getDominantColour(redPath, colorCb);
    QTRY_COMPARE_WITH_TIMEOUT(probe.colorCalls, 1, 5000);
    QVERIFY(probe.allOnGuiThread);
    QVERIFY2(probe.lastColor.red() >= 248 && probe.lastColor.blue() == 0, qPrintable(probe.lastColor.name()));
}

void SitkaPluginTests::cutilsDestructionInFlight() {
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    const QString imgPath = temp.filePath(QStringLiteral("big.png"));
    QVERIFY(writeSolidPng(imgPath, QColor(200, 100, 50), 256, 256));
    const QString missingPath = temp.filePath(QStringLiteral("does-not-exist.png"));

    QQmlEngine engine;
    CallbackProbe probe(QCoreApplication::instance()->thread());
    QQmlEngine::setObjectOwnership(&probe, QQmlEngine::CppOwnership);
    engine.globalObject().setProperty(QStringLiteral("probe"), engine.newQObject(&probe));
    QJSValue colorCb = engine.evaluate(QStringLiteral("(function(c) { probe.recordColor(c); })"));
    QJSValue lumCb = engine.evaluate(QStringLiteral("(function(l) { probe.recordLuminance(l); })"));

    for (int round = 0; round < 10; ++round) {
        auto utils = std::make_unique<CUtils>();
        QQmlEngine::setObjectOwnership(utils.get(), QQmlEngine::CppOwnership);
        engine.newQObject(utils.get());
        for (int i = 0; i < 6; ++i) {
            utils->getDominantColour(imgPath, 64, colorCb);
            utils->getAverageLuminance(imgPath, 64, lumCb);
            utils->getDominantColour(missingPath, 64, colorCb);
            utils->getAverageLuminance(missingPath, 64, lumCb);
        }
        utils.reset();
        QCoreApplication::processEvents();
    }

    QVERIFY(QThreadPool::globalInstance()->waitForDone(5000));
    QCoreApplication::processEvents();
    QVERIFY(probe.allOnGuiThread);
}

void SitkaPluginTests::audioCollectorChunkTailZeroing() {
    constexpr uint32_t chunkSize = 16;
    AudioCollector collector(48000, chunkSize);

    std::array<int16_t, chunkSize> fullA{};
    fullA.fill(16384);
    std::array<int16_t, chunkSize> fullB{};
    fullB.fill(-16384);

    // Populate both front and back buffers with non-zero values.
    collector.loadChunk(fullA.data(), chunkSize);
    collector.loadChunk(fullB.data(), chunkSize);

    std::array<float, chunkSize> out{};
    QCOMPARE(collector.readChunk(out.data()), chunkSize);
    for (float v : out) {
        QVERIFY(std::abs(v - (-0.5f)) < 1e-5f);
    }

    // Short chunk must zero trailing samples instead of retaining stale values.
    const std::array<int16_t, 4> partial = { 8192, 8192, 8192, 8192 };
    collector.loadChunk(partial.data(), static_cast<uint32_t>(partial.size()));
    QCOMPARE(collector.readChunk(out.data()), chunkSize);
    for (uint32_t i = 0; i < 4; ++i) {
        QVERIFY(std::abs(out[i] - 0.25f) < 1e-5f);
    }
    for (uint32_t i = 4; i < chunkSize; ++i) {
        QCOMPARE(out[i], 0.0f);
    }

    // Oversized input clamps cleanly; null input zeroes buffer.
    std::array<int16_t, chunkSize * 2> oversized{};
    oversized.fill(16384);
    collector.loadChunk(oversized.data(), static_cast<uint32_t>(oversized.size()));
    std::array<double, chunkSize> outDouble{};
    QCOMPARE(collector.readChunk(outDouble.data()), chunkSize);
    for (double v : outDouble) {
        QVERIFY(std::abs(v - 0.5) < 1e-5);
    }

    collector.loadChunk(nullptr, 8);
    QCOMPARE(collector.readChunk(out.data()), chunkSize);
    for (float v : out) {
        QCOMPARE(v, 0.0f);
    }
    QCOMPARE(collector.readChunk(static_cast<float*>(nullptr)), 0u);
    QCOMPARE(collector.readChunk(static_cast<double*>(nullptr)), 0u);
}

void SitkaPluginTests::audioCollectorSpaBufferBoundsAndOffset() {
    constexpr uint32_t chunkSize = 8;
    AudioCollector collector(48000, chunkSize);

    QVERIFY(!collector.loadSpaBuffer(nullptr));
    spa_buffer emptyBuf{};
    emptyBuf.n_datas = 0;
    QVERIFY(!collector.loadSpaBuffer(&emptyBuf));

    std::array<uint8_t, 64> raw{};
    spa_chunk chunk{};
    spa_data data{};
    data.data = raw.data();
    data.maxsize = static_cast<uint32_t>(raw.size());
    data.chunk = nullptr;

    spa_buffer buf{};
    buf.n_datas = 1;
    buf.datas = &data;

    QVERIFY(!collector.loadSpaBuffer(&buf)); // null chunk rejected

    data.chunk = &chunk;
    chunk.offset = 65;
    chunk.size = 4;
    QVERIFY(!collector.loadSpaBuffer(&buf)); // offset > maxsize

    chunk.offset = 60;
    chunk.size = 8;
    QVERIFY(!collector.loadSpaBuffer(&buf)); // offset + size > maxsize

    chunk.offset = std::numeric_limits<uint32_t>::max() - 2;
    chunk.size = 16;
    QVERIFY(!collector.loadSpaBuffer(&buf)); // uint32 overflow

    // Valid non-zero aligned offset (6 bytes).
    const std::array<int16_t, 3> samples = { 16384, -16384, 8192 };
    std::memcpy(raw.data() + 6, samples.data(), samples.size() * sizeof(int16_t));
    chunk.offset = 6;
    chunk.size = static_cast<uint32_t>(samples.size() * sizeof(int16_t));
    QVERIFY(collector.loadSpaBuffer(&buf));

    std::array<float, chunkSize> out{};
    QCOMPARE(collector.readChunk(out.data()), chunkSize);
    QVERIFY(std::abs(out[0] - 0.5f) < 1e-5f);
    QVERIFY(std::abs(out[1] - (-0.5f)) < 1e-5f);
    QVERIFY(std::abs(out[2] - 0.25f) < 1e-5f);
    for (uint32_t i = 3; i < chunkSize; ++i) {
        QCOMPARE(out[i], 0.0f);
    }

    // Valid odd unaligned offset (5 bytes).
    const std::array<int16_t, 2> oddSamples = { -8192, 16384 };
    std::memcpy(raw.data() + 5, oddSamples.data(), oddSamples.size() * sizeof(int16_t));
    chunk.offset = 5;
    chunk.size = static_cast<uint32_t>(oddSamples.size() * sizeof(int16_t));
    QVERIFY(collector.loadSpaBuffer(&buf));
    QCOMPARE(collector.readChunk(out.data()), chunkSize);
    QVERIFY(std::abs(out[0] - (-0.25f)) < 1e-5f);
    QVERIFY(std::abs(out[1] - 0.5f) < 1e-5f);
    for (uint32_t i = 2; i < chunkSize; ++i) {
        QCOMPARE(out[i], 0.0f);
    }
}

void SitkaPluginTests::audioCollectorConcurrentReadWrite() {
    constexpr uint32_t chunkSize = 64;
    AudioCollector collector(48000, chunkSize);

    std::atomic<bool> done{ false };
    std::thread writer([&]() {
        std::array<int16_t, chunkSize> buf{};
        for (uint32_t iter = 0; iter < 4000; ++iter) {
            buf.fill(static_cast<int16_t>((iter % 2 == 0) ? 16384 : -16384));
            collector.loadChunk(buf.data(), (iter % chunkSize) + 1);
            if (iter % 17 == 0) {
                collector.clearBuffer();
            }
        }
        done.store(true, std::memory_order_release);
    });

    std::array<float, chunkSize> readBuf{};
    while (!done.load(std::memory_order_acquire)) {
        const uint32_t n = collector.readChunk(readBuf.data());
        QCOMPARE(n, chunkSize);
        for (float v : readBuf) {
            QVERIFY(std::isfinite(v));
            QVERIFY(v >= -1.0f && v <= 1.0f);
        }
    }
    writer.join();
}

void SitkaPluginTests::audioCollectorStartStopRestartNoDeadlock() {
    for (int cycle = 0; cycle < 3; ++cycle) {
        AudioCollector collector(44100, 128);
        collector.ref();
        QCoreApplication::processEvents();
        QTest::qWait(80);

        QElapsedTimer timer;
        timer.start();
        collector.unref();
        QCoreApplication::processEvents();
        QVERIFY2(timer.elapsed() < 3000, "AudioCollector::stop() timed out / deadlocked");

        // Second start/stop cycle on the same instance verifies clean restart.
        collector.ref();
        QCoreApplication::processEvents();
        QTest::qWait(40);

        timer.restart();
        collector.unref();
        QCoreApplication::processEvents();
        QVERIFY2(timer.elapsed() < 3000, "AudioCollector restart stop() timed out / deadlocked");
    }

    QElapsedTimer destroyTimer;
    destroyTimer.start();
    {
        AudioCollector collector(44100, 128);
        collector.ref();
        QCoreApplication::processEvents();
        QTest::qWait(50);
    }
    QVERIFY2(destroyTimer.elapsed() < 3000, "AudioCollector destructor timed out / deadlocked");
}

void SitkaPluginTests::serviceRefCountHandoff() {
    ServiceProbe service;
    service.ref();
    QCoreApplication::processEvents();
    QVERIFY(service.running);

    std::binary_semaphore reachedZero(0);
    std::binary_semaphore resumeUnref(0);
    const auto connection = connect(&service, &sitka::Service::refCountChanged, &service, [&] {
        if (service.refCount() == 0) {
            reachedZero.release();
            resumeUnref.acquire();
        }
    }, Qt::DirectConnection);

    // Pause the release after it decrements the count but before it posts its
    // callback. The new owner posts first, reproducing the stale stop order.
    std::thread release([&] { service.unref(); });
    reachedZero.acquire();
    std::thread acquire([&] { service.ref(); });
    acquire.join();
    resumeUnref.release();
    release.join();
    disconnect(connection);

    QCoreApplication::processEvents();
    QCOMPARE(service.refCount(), 1);
    QVERIFY(service.running);
    QCOMPARE(service.stops, 0);

    service.unref();
    QCoreApplication::processEvents();
    QCOMPARE(service.refCount(), 0);
    QVERIFY(!service.running);
    QCOMPARE(service.stops, 1);

    service.ref();
    QCoreApplication::processEvents();
    QVERIFY(service.running);
    service.unref();
    QCoreApplication::processEvents();
    QVERIFY(!service.running);
}

void SitkaPluginTests::audioProviderTeardown() {
    QTest::failOnWarning(QRegularExpression(QStringLiteral("QObject::(killTimer|startTimer)|QObject::~QObject: Timers")));
    auto* collector = AudioCollector::instance();
    QCOMPARE(collector->refCount(), 0);

    AudioProbeState idle;
    { AudioProviderProbe provider(idle); }
    QVERIFY(idle.destroyedOnWorker);
    QVERIFY(!idle.processed.load());
    QCOMPARE(collector->refCount(), 0);

    AudioProbeState active;
    {
        AudioProviderProbe provider(active);
        provider.ref();
        QTRY_VERIFY(active.processed.load());
        QCOMPARE(collector->refCount(), 1);
        // No unref from the caller: the active timer and collector ref must
        // both be released by the processor destructor on the worker.
    }
    QVERIFY(active.destroyedOnWorker);
    QCOMPARE(collector->refCount(), 0);
    QCoreApplication::processEvents();
}

void SitkaPluginTests::cavaOversizedBarsAndRecovery() {
    constexpr int maxBars = 2048; // AudioCollector supplies 44100 Hz.
    constexpr int oversized = std::numeric_limits<int>::max();
    {
        sitka::CavaProvider provider;
        provider.setBars(oversized);
        QCOMPARE(provider.bars(), maxBars);
        QCOMPARE(provider.values().size(), maxBars);
    }

    // Drive the processor via its timer connection without needing PipeWire.
    auto* collector = AudioCollector::instance();
    const std::array<int16_t, 1> impulse{16384};
    collector->loadChunk(impulse.data(), static_cast<uint32_t>(impulse.size()));
    sitka::CavaProcessor processor;
    processor.init();
    auto* timer = processor.findChild<QTimer*>();
    QVERIFY(timer != nullptr);
    QSignalSpy values(&processor, &sitka::CavaProcessor::valuesChanged);

    for (const auto& [requested, expected] : std::array{std::pair{oversized, maxBars}, std::pair{0, 0}, std::pair{45, 45}}) {
        QVERIFY(QMetaObject::invokeMethod(&processor, "setBars", Qt::DirectConnection, Q_ARG(int, requested)));
        QVERIFY(QMetaObject::invokeMethod(timer, "timeout", Qt::DirectConnection));
        QCOMPARE(values.size(), expected == 0 ? 0 : 1);
        if (expected == 0) continue;
        const auto output = values.takeFirst().at(0).value<QVector<double>>();
        QCOMPARE(output.size(), expected);
        QVERIFY(std::all_of(output.cbegin(), output.cend(), [](double bar) { return std::isfinite(bar); }));
        QVERIFY(std::any_of(output.cbegin(), output.cend(), [](double bar) { return bar > 0; }));
    }
    collector->clearBuffer();
}

void SitkaPluginTests::wallpaperFrameOrientationAndBounds() {
    using namespace sitka::wallpaper_feed;

    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    QVERIFY(QDir(temp.path()).mkdir(QStringLiteral("DP-1")));
    QFile file(temp.filePath(QStringLiteral("DP-1/feed.shm")));
    QVERIFY(file.open(QIODevice::ReadWrite));

    WallpaperLockProcess writer;
    writer.start(QCoreApplication::applicationFilePath(), {QStringLiteral("--wallpaper-feed-lock"), file.fileName()});
    QVERIFY(writer.canReadLine() || writer.waitForReadyRead(3000));
    QCOMPARE(writer.readLine(), QByteArray("ready\n"));
    QVERIFY(writer.processId() > 0);

    uint64_t frame = 0;
    const auto publish = [&](uint32_t width, uint32_t height) {
        timespec now {};
        if (::clock_gettime(CLOCK_MONOTONIC, &now) != 0) return false;
        const uint64_t stamp = static_cast<uint64_t>(now.tv_sec) * 1'000'000'000ULL + static_cast<uint64_t>(now.tv_nsec);
        ++frame;
        const Control header{kMagic, kVersion, width, height, width * 4u, frame * 2, frame, frame,
            stamp, 0, 1, static_cast<int32_t>(writer.processId()), 0};
        const auto bytes = static_cast<qint64>(kHeaderBytes + kSides * size_t(header.stride) * height);
        return file.resize(bytes) && file.seek(0) && file.write(reinterpret_cast<const char*>(&header), sizeof(header)) == sizeof(header)
            && file.flush();
    };

    sitka::WallpaperFeed feed;
    feed.setFeedDir(temp.path());
    feed.setOutputName(QStringLiteral("DP-1"));
    feed.setMaxAgeMs(10000);
    QVERIFY(publish(1080, 1920));
    feed.setActive(true);
    QVERIFY(feed.fresh());
    QCOMPARE(feed.frameSize(), QSize(1080, 1920));
    QCOMPARE(feed.contentGeneration(), frame);

    // Both invalid layouts fit the byte budget; the individual edge limits
    // must still be enforced. Each rejection must allow a valid recovery.
    QVERIFY(publish(16, 1921));
    QTRY_VERIFY(!feed.fresh());
    QCOMPARE(feed.contentGeneration(), frame - 1);
    QVERIFY(publish(1920, 1080));
    QTRY_VERIFY(feed.fresh());
    QCOMPARE(feed.frameSize(), QSize(1920, 1080));

    QVERIFY(publish(1081, 1081));
    QTRY_VERIFY(!feed.fresh());
    QCOMPARE(feed.contentGeneration(), frame - 1);
    QVERIFY(publish(1080, 1920));
    QTRY_VERIFY(feed.fresh());
    QCOMPARE(feed.frameSize(), QSize(1080, 1920));
    QCOMPARE(feed.contentGeneration(), frame);

    writer.closeWriteChannel();
    QVERIFY(writer.waitForFinished(3000));
    QCOMPARE(writer.exitCode(), 0);
    QTRY_VERIFY(!feed.fresh());
}

void SitkaPluginTests::desktopDatabaseDestructionInFlightAndThreadAffinity() {
    // Rapidly construct, reload, and destroy DesktopDatabase while background scans are in flight.
    for (int i = 0; i < 8; ++i) {
        DesktopDatabase db;
        db.reload();
    }
    QVERIFY(QThreadPool::globalInstance()->waitForDone(5000));
    QCoreApplication::processEvents();

    DesktopDatabase db;
    QSignalSpy spy(&db, &DesktopDatabase::applicationsChanged);
    db.reload();
    QVERIFY(QThreadPool::globalInstance()->waitForDone(5000));
    QCoreApplication::processEvents();
    QVERIFY(spy.count() >= 1 || QTest::qWaitFor([&spy]() { return spy.count() >= 1; }, 3000));

    QThread* expectedThread = QCoreApplication::instance()->thread();
    const QList<QObject*> apps = db.applications();
    for (QObject* app : apps) {
        QVERIFY(app != nullptr);
        QCOMPARE(app->thread(), expectedThread);
        QCOMPARE(app->parent(), static_cast<QObject*>(&db));
    }
}

void SitkaPluginTests::cachingImageManagerMissingFileAndDestroyedItem() {
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    const QString cacheDir = temp.filePath(QStringLiteral("cache"));
    QVERIFY(QDir().mkpath(cacheDir));

    QQuickItem item;
    item.setWidth(64);
    item.setHeight(64);
    item.setProperty("fillMode", QStringLiteral("PreserveAspectCrop"));

    CachingImageManager mgr;
    mgr.setCacheDir(QUrl::fromLocalFile(cacheDir));
    mgr.setItem(&item);

    // Missing file must not produce a bogus empty-hash cache entry like "@64x64-crop.png".
    mgr.setPath(temp.filePath(QStringLiteral("does-not-exist.png")));
    QVERIFY(QThreadPool::globalInstance()->waitForDone(5000));
    QCoreApplication::processEvents();
    QVERIFY(mgr.cachePath().isEmpty());
    QVERIFY(QDir(cacheDir).entryList(QDir::Files).isEmpty());

    // Valid PNG produces an atomic, readable cached PNG.
    const QString validPng = temp.filePath(QStringLiteral("valid.png"));
    QVERIFY(writeSolidPng(validPng, QColor(0x2e, 0x8b, 0x67), 96, 96));
    mgr.setPath(validPng);
    QVERIFY(QTest::qWaitFor([&mgr]() { return !mgr.cachePath().isEmpty(); }, 3000));
    QVERIFY(QThreadPool::globalInstance()->waitForDone(5000));
    QCoreApplication::processEvents();
    QVERIFY(mgr.cachePath().isLocalFile());
    QImageReader cachedReader(mgr.cachePath().toLocalFile());
    QVERIFY(cachedReader.canRead());
    QCOMPARE(cachedReader.size(), QSize(64, 64));

    // Destroying the QQuickItem while a hash is in flight must not UAF.
    const QString secondPng = temp.filePath(QStringLiteral("second.png"));
    QVERIFY(writeSolidPng(secondPng, QColor(0x50, 0x60, 0x70), 80, 80));
    {
        auto transient = std::make_unique<QQuickItem>();
        transient->setWidth(48);
        transient->setHeight(48);
        transient->setProperty("fillMode", QStringLiteral("PreserveAspectFit"));
        mgr.setItem(transient.get());
        mgr.setPath(secondPng);
        transient.reset();
    }
    QVERIFY(QThreadPool::globalInstance()->waitForDone(5000));
    QCoreApplication::processEvents();
    QCOMPARE(mgr.item(), nullptr);
}

int main(int argc, char** argv) {
    if (argc == 3 && std::strcmp(argv[1], "--wallpaper-feed-lock") == 0) {
        return lockWallpaperFeed(argv[2]);
    }
    QGuiApplication app(argc, argv);
    SitkaPluginTests tests;
    return QTest::qExec(&tests, argc, argv);
}
#include "test_plugin.moc"
