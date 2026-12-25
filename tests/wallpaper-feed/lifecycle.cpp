#include "wallpaperfeed.hpp"

#include <QtQuick/QQuickWindow>
#include <QtQuick/QSGTexture>
#include <QtQuick/QSGTextureProvider>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QPointer>
#include <QProcess>
#include <QRunnable>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QThread>

#include <array>
#include <csignal>
#include <cstdio>
#include <fcntl.h>
#include <iostream>
#include <memory>
#include <string_view>
#include <sys/inotify.h>
#include <sys/prctl.h>
#include <time.h>
#include <unistd.h>
#include <vector>

using sitka::WallpaperFeed;
using namespace sitka::wallpaper_feed;

namespace {
// Run in a separate process: F_GETLK ignores locks owned by the reader itself.
int produce(const char* path, bool swapPalette) {
    // Do not leave a locked producer behind if the test process aborts.
    if (::prctl(PR_SET_PDEATHSIG, SIGKILL) != 0 || ::getppid() == 1) return 1;
    const int fd = ::open(path, O_CREAT | O_RDWR | O_CLOEXEC, 0600);
    struct flock lock {};
    lock.l_type = F_WRLCK;
    lock.l_whence = SEEK_SET;
    if (fd < 0 || ::fcntl(fd, F_SETLK, &lock) != 0) return 2;
    uint64_t seq = 0;
    std::cout << "ready" << std::endl;
    for (std::string cmd; std::cin >> cmd;) {
        if (cmd == "cut") {
            off_t size = 0;
            if (!(std::cin >> size) || ::ftruncate(fd, size) != 0) return 3;
        } else if (cmd == "odd") {
            const uint64_t odd = seq + 1;
            if (::pwrite(fd, &odd, sizeof(odd), offsetof(Control, seq)) != sizeof(odd)) return 4;
        } else if (cmd == "publish") {
            uint32_t width = 0, height = 0, side = 0;
            uint64_t gen = 0, frame = 0;
            int deltaMs = 0;
            if (!(std::cin >> width >> height >> gen >> frame >> deltaMs >> side)) return 5;
            const size_t payload = size_t(width) * height * 4;
            if (::ftruncate(fd, off_t(kHeaderBytes + kSides * payload)) != 0) return 6;
            std::vector<std::array<uint8_t, 4>> raster(size_t(width) * height);
            for (size_t i = 0; i < raster.size(); ++i) {
                const bool top = i / width < height / 2;
                raster[i] = top ? (bool(side) != swapPalette ? std::array<uint8_t, 4>{10, 200, 40, 255}
                                                             : std::array<uint8_t, 4>{200, 40, 10, 255})
                                : std::array<uint8_t, 4>{20, 160, 240, 128};
            }
            if (::pwrite(fd, raster.data(), payload, off_t(kHeaderBytes + side * payload)) != ssize_t(payload)) return 7;
            timespec ts {};
            if (::clock_gettime(CLOCK_MONOTONIC, &ts) != 0) return 8;
            const auto stamp = uint64_t(int64_t(ts.tv_sec) * 1'000'000'000 + ts.tv_nsec + int64_t(deltaMs) * 1'000'000);
            const uint64_t odd = seq + 1;
            if (::pwrite(fd, &odd, sizeof(odd), offsetof(Control, seq)) != sizeof(odd)) return 9;
            const Control header { kMagic, kVersion, width, height, width * 4, odd, gen, frame,
                                   stamp, side, 1, ::getpid(), 0 };
            seq += 2;
            if (::pwrite(fd, &header, sizeof(header), 0) != sizeof(header) ||
                ::pwrite(fd, &seq, sizeof(seq), offsetof(Control, seq)) != sizeof(seq)) return 10;
        } else {
            return 11;
        }
        std::cout << "ok" << std::endl;
    }
    ::close(fd);
    return 0;
}

class Producer {
public:
    ~Producer() { stop(); }
    bool start(const QString& path, bool swapPalette = false) {
        child.start(QCoreApplication::applicationFilePath(), {"--producer", path, swapPalette ? "swap" : "normal"});
        return ack("ready\n");
    }
    bool send(const QByteArray& msg) {
        return child.write(msg + '\n') >= 0 && child.waitForBytesWritten(3000) && ack("ok\n");
    }
    bool stop() {
        if (child.state() == QProcess::NotRunning) return true;
        child.kill();
        return child.waitForFinished(3000) && child.exitStatus() == QProcess::CrashExit;
    }
private:
    bool ack(const QByteArray& expected) {
        if (!child.canReadLine() && !child.waitForReadyRead(3000)) return false;
        return child.readLine() == expected;
    }
    QProcess child;
};

struct FeedDir : QTemporaryDir {
    bool makeOutput() const { return isValid() && QDir(path()).mkdir("DP-1"); }
    QString file() const { return filePath("DP-1/feed.shm"); }
    void configure(WallpaperFeed& feed) const {
        feed.setFeedDir(path());
        feed.setOutputName("DP-1");
        feed.setPollIntervalMs(10);
        feed.setMaxAgeMs(5000);
        feed.setSize(QSizeF(64, 64));
    }
};

bool nearColor(const QImage& shot, int y, const QColor& expected) {
    if (shot.isNull()) return false;
    const auto pixel = shot.pixelColor(shot.width() / 2, shot.height() * y / 4);
    return qAbs(pixel.red() - expected.red()) <= 3 && qAbs(pixel.green() - expected.green()) <= 3 &&
           qAbs(pixel.blue() - expected.blue()) <= 3;
}

struct ProviderProbe {
    std::atomic_int result { -1 };
};

void verifyProvider(QQuickWindow& window, WallpaperFeed& feed, bool hasImage) {
    auto probe = std::make_shared<ProviderProbe>();
    window.scheduleRenderJob(QRunnable::create([probe, feed = QPointer(&feed), hasImage] {
        if (!feed) return;
        const bool threaded = QThread::currentThread() != feed->thread();
        const bool expectThreaded = qEnvironmentVariableIntValue("SITKA_EXPECT_THREADED_RENDER");
        const auto* provider = feed->textureProvider();
        const auto* texture = provider ? provider->texture() : nullptr;
        const bool imageMatches = hasImage ? texture && texture->textureSize() == QSize(32, 24) && texture->hasAlphaChannel()
                                          : provider && !texture;
        probe->result = (threaded == expectThreaded && imageMatches) ? 1 : 0;
    }), QQuickWindow::AfterSynchronizingStage);
    window.update();
    QTRY_COMPARE(probe->result.load(), 1);
}
} // namespace

class Lifecycle : public QObject {
    Q_OBJECT
private slots:
    void discoveryAndInactive() {
        FeedDir dir;
        QVERIFY(dir.makeOutput());
        WallpaperFeed feed;
        dir.configure(feed);

        // An incomplete file lets inotify count discovery attempts without timing
        // feed readiness or exposing the implementation's private QTimer.
        { QFile file(dir.file()); QVERIFY(file.open(QIODevice::WriteOnly)); }
        const int observerFd = ::inotify_init1(IN_CLOEXEC | IN_NONBLOCK);
        QVERIFY(observerFd >= 0);
        QFile observer;
        QVERIFY(observer.open(observerFd, QIODevice::ReadOnly | QIODevice::Unbuffered, QFile::AutoCloseHandle));
        QVERIFY(::inotify_add_watch(observerFd, QFile::encodeName(dir.file()).constData(), IN_OPEN) >= 0);
        const auto sampleOpens = [&] {
            size_t count = 0;
            for (int i = 0; i < 14; ++i) {
                QTest::qWait(50);
                char events[1024];
                const auto bytes = ::read(observerFd, events, sizeof(events));
                if (bytes > 0) count += size_t(bytes) / sizeof(inotify_event);
            }
            return count;
        };
        QCOMPARE(sampleOpens(), 0u);
        feed.setActive(true);
        const auto attempts = sampleOpens();
        QVERIFY2(attempts >= 2 && attempts <= 5, qPrintable(QString::number(attempts)));
        QVERIFY(!feed.fresh());

        Producer writer;
        QVERIFY(writer.start(dir.file()));
        QVERIFY(writer.send("publish 32 24 2 1 0 0"));
        QTRY_VERIFY(feed.fresh());
        QCOMPARE(feed.contentGeneration(), 2u);
        feed.setActive(false);
        QVERIFY(!feed.fresh());
        QVERIFY(feed.frameSize().isEmpty());
        QCOMPARE(feed.contentGeneration(), 0u);
        QVERIFY(writer.send("publish 32 24 3 1 0 1"));
        QTest::qWait(300);
        QVERIFY(!feed.fresh());
        feed.setActive(true);
        QVERIFY(feed.fresh());
        QCOMPARE(feed.contentGeneration(), 3u);
    }

    void restartAndReplacement() {
        FeedDir dir;
        QVERIFY(dir.makeOutput());
        WallpaperFeed feed;
        dir.configure(feed);
        Producer first, second;
        QVERIFY(first.start(dir.file()));
        QVERIFY(first.send("publish 32 24 1 1 0 1"));
        feed.setActive(true);
        QVERIFY(feed.fresh());
        QCOMPARE(feed.frameSize(), QSize(32, 24));

        // Replacement is authoritative even while the original inode is locked.
        const auto next = dir.file() + ".next";
        QVERIFY(second.start(next));
        QVERIFY(second.send("publish 48 32 2 1 0 1"));
        QCOMPARE(::rename(QFile::encodeName(next).constData(), QFile::encodeName(dir.file()).constData()), 0);
        QTRY_COMPARE_WITH_TIMEOUT(feed.frameSize(), QSize(48, 32), 2000);
        QCOMPARE(feed.contentGeneration(), 2u);
        QVERIFY(first.stop());

        QVERIFY(second.stop()); // SIGKILL leaves producer_alive and the timestamp unchanged.
        QTRY_VERIFY_WITH_TIMEOUT(!feed.fresh(), 1500);
        QVERIFY(first.start(dir.file())); // A write lock alone must not bless the dead writer's frame.
        QTest::qWait(400);
        QVERIFY(!feed.fresh());
        QVERIFY(first.send("publish 16 16 2 1 0 1"));
        QTRY_VERIFY(feed.fresh());
        QVERIFY(QFile::remove(dir.file()));
        QTRY_VERIFY_WITH_TIMEOUT(!feed.fresh(), 1500);
    }

    void truncateWhileLocked() {
        FeedDir dir;
        QVERIFY(dir.makeOutput());
        WallpaperFeed feed;
        dir.configure(feed);
        Producer writer;
        QVERIFY(writer.start(dir.file()));
        QVERIFY(writer.send("publish 48 32 2 1 0 1"));
        feed.setActive(true);
        QVERIFY(feed.fresh());
        // A mapped header access after this cut would SIGBUS.
        QVERIFY(writer.send("cut 0"));
        QTRY_VERIFY_WITH_TIMEOUT(!feed.fresh(), 1500);
        QVERIFY(writer.send("publish 16 16 2 1 0 1"));
        QTRY_VERIFY(feed.fresh());
        QCOMPARE(feed.frameSize(), QSize(16, 16));
        // Shrinking with a live lock invalidates the payload even if its header survives.
        QVERIFY(writer.send("cut 4096"));
        QTRY_VERIFY_WITH_TIMEOUT(!feed.fresh(), 1500);
        QVERIFY(writer.send("publish 32 24 2 1 0 0"));
        QTRY_VERIFY(feed.fresh());
        QCOMPARE(feed.frameSize(), QSize(32, 24));
    }

    void timestampsAndOddSequence() {
        FeedDir dir;
        QVERIFY(dir.makeOutput());
        WallpaperFeed feed;
        dir.configure(feed);
        feed.setMaxAgeMs(500);
        Producer writer;
        QVERIFY(writer.start(dir.file()));
        QVERIFY(writer.send("publish 32 24 1 1 30000 0"));
        feed.setActive(true);
        QVERIFY(!feed.fresh());
        QVERIFY(writer.send("publish 32 24 1 1 -30000 0"));
        QTest::qWait(60);
        QVERIFY(!feed.fresh());
        QVERIFY(writer.send("publish 32 24 1 1 0 0"));
        QTRY_VERIFY(feed.fresh());
        QVERIFY(writer.send("odd"));
        QTRY_VERIFY_WITH_TIMEOUT(!feed.fresh(), 1500);
        QVERIFY(writer.send("publish 32 24 1 1 0 0"));
        QTRY_VERIFY(feed.fresh());
        QTRY_VERIFY_WITH_TIMEOUT(!feed.fresh(), 1500);
    }

    void renderLifecycle() {
        FeedDir dir;
        QVERIFY(dir.makeOutput());
        Producer writer;
        QVERIFY(writer.start(dir.file()));
        QVERIFY(writer.send("publish 32 24 1 1 0 0"));
        QQuickWindow first, second;
        for (auto* w : {&first, &second}) {
            w->setGeometry(0, 0, 64, 64);
            w->setColor(Qt::black);
            w->setPersistentGraphics(false);
            w->setPersistentSceneGraph(false);
        }
        auto feed = std::make_unique<WallpaperFeed>(first.contentItem());
        dir.configure(*feed);
        feed->setMaxAgeMs(30000);
        feed->setActive(true);
        first.show();
        QVERIFY(QTest::qWaitForWindowExposed(&first));
        verifyProvider(first, *feed, true);
        auto shot = first.grabWindow();
        QVERIFY2(nearColor(shot, 1, QColor(200, 40, 10)), "top row RGBA channels");
        QVERIFY2(nearColor(shot, 3, QColor(10, 80, 120)), "bottom row and alpha over black");

        // Do not pump GUI events between death and restart. The new writer can
        // reuse the same inode, frame index, generation, side, and sequence.
        QVERIFY(writer.stop());
        QVERIFY(writer.start(dir.file(), true));
        QVERIFY(writer.send("publish 32 24 1 1 0 0"));
        QTRY_VERIFY(nearColor(first.grabWindow(), 1, QColor(10, 200, 40)));

        feed->setVisible(false); // Real drawer source: provider updates without a visible paint node.
        QVERIFY(writer.send("publish 32 24 2 2 0 1"));
        QTRY_COMPARE(feed->contentGeneration(), 2u);
        verifyProvider(first, *feed, true);
        QSignalSpy invalidated(&first, &QQuickWindow::sceneGraphInvalidated);
        first.hide();
        first.releaseResources();
        // Qt's basic software loop can hold a shared render context across hides.
        if (qEnvironmentVariableIntValue("SITKA_EXPECT_THREADED_RENDER"))
            QTRY_VERIFY(!invalidated.isEmpty());
        first.show();
        QVERIFY(QTest::qWaitForWindowExposed(&first));
        verifyProvider(first, *feed, true); // No new frame published since scene graph loss.

        second.show();
        QVERIFY(QTest::qWaitForWindowExposed(&second));
        feed->setParentItem(second.contentItem());
        verifyProvider(second, *feed, true);
        feed->setVisible(true);
        shot = second.grabWindow();
        QVERIFY(nearColor(shot, 1, QColor(200, 40, 10)));
        feed->setVisible(false);
        feed->setActive(false);
        verifyProvider(second, *feed, false);
        feed.reset();
        second.grabWindow();
    }
};

int main(int argc, char** argv) {
    if (argc == 4 && std::string_view(argv[1]) == "--producer") return produce(argv[2], std::string_view(argv[3]) == "swap");
    QGuiApplication app(argc, argv);
    Lifecycle tests;
    return QTest::qExec(&tests, argc, argv);
}

#include "lifecycle.moc"
