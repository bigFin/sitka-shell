#include "audioprovider.hpp"

#include "audiocollector.hpp"
#include "service.hpp"
#include <qdebug.h>
#include <qthread.h>

namespace sitka {

AudioProcessor::AudioProcessor(QObject* parent)
    : QObject(parent)
    , m_sampleRate(AudioCollector::instance()->sampleRate())
    , m_chunkSize(AudioCollector::instance()->chunkSize())
    , m_timer(nullptr)
    , m_running(false) {}

AudioProcessor::~AudioProcessor() {
    stop();
}

void AudioProcessor::init() {
    m_timer = new QTimer(this);
    m_timer->setInterval(static_cast<int>(m_chunkSize * 1000.0 / m_sampleRate));
    connect(m_timer, &QTimer::timeout, this, &AudioProcessor::process);
    if (m_running) {
        m_timer->start();
    }
}

void AudioProcessor::start() {
    if (m_running) {
        return;
    }

    AudioCollector::instance()->ref();
    if (m_timer) {
        m_timer->start();
    }
    m_running = true;
}

void AudioProcessor::stop() {
    if (!m_running) {
        return;
    }

    if (m_timer) {
        m_timer->stop();
    }
    AudioCollector::instance()->unref();
    m_running = false;
}

AudioProvider::AudioProvider(QObject* parent)
    : Service(parent)
    , m_processor(nullptr)
    , m_thread(nullptr) {}

AudioProvider::~AudioProvider() {
    if (m_thread) {
        // The processor destructor stops its timer. Let deferred deletion run
        // on the worker, and only then tell the worker event loop to exit.
        connect(m_processor, &QObject::destroyed, m_thread, &QThread::quit, Qt::DirectConnection);
        m_processor->deleteLater();
        m_thread->wait();
    } else {
        delete m_processor;
    }
}

void AudioProvider::init() {
    if (!m_processor) {
        qWarning() << "AudioProvider::init: attempted to init with no processor set";
        return;
    }

    m_thread = new QThread(this);
    m_processor->moveToThread(m_thread);

    connect(m_thread, &QThread::started, m_processor, &AudioProcessor::init);

    m_thread->start();
}

void AudioProvider::start() {
    if (m_processor) {
        QMetaObject::invokeMethod(m_processor, "start", Qt::QueuedConnection);
    }
}

void AudioProvider::stop() {
    if (m_processor) {
        QMetaObject::invokeMethod(m_processor, "stop", Qt::QueuedConnection);
    }
}

} // namespace sitka
