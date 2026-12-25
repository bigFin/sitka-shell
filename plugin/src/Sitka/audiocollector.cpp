#include "audiocollector.hpp"

#include "service.hpp"
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstring>
#include <mutex>
#include <pipewire/pipewire.h>
#include <qdebug.h>
#include <spa/param/audio/format-utils.h>
#include <spa/param/latency-utils.h>
#include <stop_token>
#include <vector>

namespace sitka {

PipeWireWorker::PipeWireWorker(std::stop_token token, AudioCollector* collector)
    : m_loop(nullptr)
    , m_stream(nullptr)
    , m_timer(nullptr)
    , m_stopEvent(nullptr)
    , m_idle(true)
    , m_idleTicks(0)
    , m_token(std::move(token))
    , m_collector(collector) {
    static std::once_flag pwInitFlag;
    std::call_once(pwInitFlag, []() {
        pw_init(nullptr, nullptr);
    });

    qInfo() << "PipeWireWorker: Starting audio collection thread";

    m_loop = pw_main_loop_new(nullptr);
    if (!m_loop) {
        qWarning() << "PipeWireWorker: failed to create PipeWire main loop";
        return;
    }

    pw_loop* loop = pw_main_loop_get_loop(m_loop);
    m_timer = pw_loop_add_timer(loop, handleTimeout, this);
    m_stopEvent = pw_loop_add_event(loop, handleStopEvent, this);
    if (!m_timer || !m_stopEvent) {
        qWarning() << "PipeWireWorker: failed to create PipeWire loop sources";
        cleanup();
        return;
    }

    if (m_token.stop_requested()) {
        cleanup();
        return;
    }

    auto* props = pw_properties_new(
        PW_KEY_MEDIA_TYPE, "Audio", PW_KEY_MEDIA_CATEGORY, "Capture", PW_KEY_MEDIA_ROLE, "Music", nullptr);
    pw_properties_set(props, PW_KEY_STREAM_CAPTURE_SINK, "true");
    pw_properties_setf(props, PW_KEY_NODE_LATENCY, "%u/%u", nextPowerOf2(512 * collector->sampleRate() / 48000),
        collector->sampleRate());
    pw_properties_set(props, PW_KEY_NODE_PASSIVE, "true");
    pw_properties_set(props, PW_KEY_NODE_VIRTUAL, "true");
    pw_properties_set(props, PW_KEY_STREAM_DONT_REMIX, "false");
    pw_properties_set(props, "channelmix.upmix", "true");

    std::array<uint8_t, 1024> buffer{};
    spa_pod_builder b{};
    spa_pod_builder_init(&b, buffer.data(), static_cast<uint32_t>(buffer.size()));

    spa_audio_info_raw info{};
    info.format = SPA_AUDIO_FORMAT_S16;
    info.rate = collector->sampleRate();
    info.channels = 1;

    const spa_pod* params[1];
    params[0] = spa_format_audio_raw_build(&b, SPA_PARAM_EnumFormat, &info);

    pw_stream_events events{};
    events.version = PW_VERSION_STREAM_EVENTS;
    events.state_changed = [](void* data, pw_stream_state, pw_stream_state state, const char*) {
        auto* self = static_cast<PipeWireWorker*>(data);
        self->streamStateChanged(state);
    };
    events.process = [](void* data) {
        auto* self = static_cast<PipeWireWorker*>(data);
        self->processStream();
    };

    m_stream = pw_stream_new_simple(loop, "sitka-shell", props, &events, this);
    if (!m_stream) {
        qWarning() << "PipeWireWorker: failed to create PipeWire stream";
        cleanup();
        return;
    }

    // Run process callbacks on the PipeWire main-loop thread (without
    // PW_STREAM_FLAG_RT_PROCESS) so stream processing, timer callbacks, and
    // pw_main_loop_quit stay serialized on one thread and never take mutexes
    // on PipeWire's real-time audio thread.
    if (pw_stream_connect(m_stream, PW_DIRECTION_INPUT, PW_ID_ANY,
            static_cast<pw_stream_flags>(PW_STREAM_FLAG_AUTOCONNECT | PW_STREAM_FLAG_MAP_BUFFERS), params, 1) < 0) {
        qWarning() << "PipeWireWorker: failed to connect PipeWire stream";
        cleanup();
        return;
    }

    {
        // stop_callback's destructor blocks until any concurrent invocation
        // completes, guaranteeing m_loop and m_stopEvent remain valid while
        // AudioCollector::stop() signals the wakeup event from another thread.
        std::stop_callback stopCallback(m_token, [this]() {
            pw_loop_signal_event(pw_main_loop_get_loop(m_loop), m_stopEvent);
        });

        if (!m_token.stop_requested()) {
            pw_main_loop_run(m_loop);
        }
    }

    qInfo() << "PipeWireWorker: Stopping audio collection thread";

    cleanup();
}

void PipeWireWorker::cleanup() {
    if (m_stream != nullptr) {
        pw_stream_destroy(m_stream);
        m_stream = nullptr;
    }

    if (m_loop != nullptr) {
        pw_loop* loop = pw_main_loop_get_loop(m_loop);
        if (m_timer != nullptr) {
            pw_loop_destroy_source(loop, m_timer);
            m_timer = nullptr;
        }
        if (m_stopEvent != nullptr) {
            pw_loop_destroy_source(loop, m_stopEvent);
            m_stopEvent = nullptr;
        }
        pw_main_loop_destroy(m_loop);
        m_loop = nullptr;
    }
}

void PipeWireWorker::handleStopEvent(void* data, uint64_t) {
    auto* self = static_cast<PipeWireWorker*>(data);
    pw_main_loop_quit(self->m_loop);
}

void PipeWireWorker::handleTimeout(void* data, uint64_t expirations) {
    auto* self = static_cast<PipeWireWorker*>(data);

    if (self->m_token.stop_requested()) {
        pw_main_loop_quit(self->m_loop);
        return;
    }

    if (!self->m_idle) {
        self->m_idleTicks += expirations;
        self->m_collector->clearBuffer();
        if (self->m_idleTicks >= 10) {
            self->m_idle = true;
            pw_loop_update_timer(pw_main_loop_get_loop(self->m_loop), self->m_timer, nullptr, nullptr, false);
        }
    }
}

void PipeWireWorker::streamStateChanged(pw_stream_state state) {
    pw_loop* loop = pw_main_loop_get_loop(m_loop);
    switch (state) {
    case PW_STREAM_STATE_PAUSED: {
        m_idle = false;
        m_idleTicks = 0;
        timespec timeout = { 0, 10 * SPA_NSEC_PER_MSEC };
        pw_loop_update_timer(loop, m_timer, &timeout, &timeout, false);
        break;
    }
    case PW_STREAM_STATE_STREAMING:
        m_idle = false;
        m_idleTicks = 0;
        pw_loop_update_timer(loop, m_timer, nullptr, nullptr, false);
        break;
    case PW_STREAM_STATE_UNCONNECTED:
        m_idle = true;
        m_idleTicks = 0;
        pw_loop_update_timer(loop, m_timer, nullptr, nullptr, false);
        m_collector->clearBuffer();
        break;
    case PW_STREAM_STATE_ERROR:
        m_idle = true;
        m_idleTicks = 0;
        pw_loop_update_timer(loop, m_timer, nullptr, nullptr, false);
        qWarning() << "PipeWireWorker: Stream error, quitting loop";
        pw_main_loop_quit(m_loop);
        break;
    case PW_STREAM_STATE_CONNECTING:
        break;
    }
}

void PipeWireWorker::processStream() {
    if (m_token.stop_requested()) {
        pw_main_loop_quit(m_loop);
        return;
    }

    pw_buffer* buffer = pw_stream_dequeue_buffer(m_stream);
    if (buffer == nullptr) {
        return;
    }

    m_idle = false;
    m_idleTicks = 0;
    m_collector->loadSpaBuffer(buffer->buffer);

    pw_stream_queue_buffer(m_stream, buffer);
}

unsigned int PipeWireWorker::nextPowerOf2(unsigned int n) {
    if (n == 0) {
        return 1;
    }

    n--;
    n |= n >> 1;
    n |= n >> 2;
    n |= n >> 4;
    n |= n >> 8;
    n |= n >> 16;
    n++;

    return n;
}

AudioCollector::AudioCollector(uint32_t sampleRate, uint32_t chunkSize, QObject* parent)
    : Service(parent)
    , m_frontBuffer(chunkSize)
    , m_backBuffer(chunkSize)
    , m_sampleRate(sampleRate)
    , m_chunkSize(chunkSize) {}

AudioCollector::~AudioCollector() {
    stop();
}

AudioCollector* AudioCollector::instance() {
    std::lock_guard<std::mutex> lock(s_mutex);
    if (s_instance == nullptr) {
        s_instance = new AudioCollector();
    }
    return s_instance;
}

uint32_t AudioCollector::sampleRate() const {
    return m_sampleRate;
}

uint32_t AudioCollector::chunkSize() const {
    return m_chunkSize;
}

void AudioCollector::clearBuffer() {
    std::lock_guard lock(m_bufferMutex);
    std::fill(m_frontBuffer.begin(), m_frontBuffer.end(), 0.0f);
    std::fill(m_backBuffer.begin(), m_backBuffer.end(), 0.0f);
}

void AudioCollector::loadChunk(const int16_t* samples, uint32_t count) {
    if (m_chunkSize == 0) {
        return;
    }

    if (samples == nullptr) {
        count = 0;
    } else if (count > m_chunkSize) {
        count = m_chunkSize;
    }

    std::lock_guard lock(m_bufferMutex);
    for (uint32_t i = 0; i < count; ++i) {
        m_backBuffer[i] = static_cast<float>(samples[i]) / 32768.0f;
    }
    if (count < m_chunkSize) {
        std::fill(m_backBuffer.begin() + static_cast<std::ptrdiff_t>(count), m_backBuffer.end(), 0.0f);
    }
    std::swap(m_frontBuffer, m_backBuffer);
}

bool AudioCollector::loadSpaBuffer(const spa_buffer* buf) {
    if (buf == nullptr || buf->n_datas == 0) {
        return false;
    }

    const spa_data& data = buf->datas[0];
    if (data.data == nullptr || data.chunk == nullptr) {
        return false;
    }

    const uint32_t offset = data.chunk->offset;
    const uint32_t size = data.chunk->size;
    if (offset > data.maxsize || size > data.maxsize - offset) {
        return false;
    }

    const uint32_t count = size / static_cast<uint32_t>(sizeof(int16_t));
    if (count == 0) {
        loadChunk(nullptr, 0);
        return true;
    }

    const auto* rawBytes = static_cast<const uint8_t*>(data.data) + offset;
    if (reinterpret_cast<std::uintptr_t>(rawBytes) % alignof(int16_t) == 0) {
        loadChunk(reinterpret_cast<const int16_t*>(rawBytes), count);
    } else {
        const uint32_t clamped = std::min(count, m_chunkSize);
        std::vector<int16_t> aligned(clamped);
        std::memcpy(aligned.data(), rawBytes, static_cast<size_t>(clamped) * sizeof(int16_t));
        loadChunk(aligned.data(), clamped);
    }

    return true;
}

uint32_t AudioCollector::readChunk(float* out, uint32_t count) {
    if (out == nullptr || m_chunkSize == 0) {
        return 0;
    }
    if (count == 0 || count > m_chunkSize) {
        count = m_chunkSize;
    }

    std::lock_guard lock(m_bufferMutex);
    std::memcpy(out, m_frontBuffer.data(), static_cast<size_t>(count) * sizeof(float));

    return count;
}

uint32_t AudioCollector::readChunk(double* out, uint32_t count) {
    if (out == nullptr || m_chunkSize == 0) {
        return 0;
    }
    if (count == 0 || count > m_chunkSize) {
        count = m_chunkSize;
    }

    std::lock_guard lock(m_bufferMutex);
    std::transform(m_frontBuffer.begin(), m_frontBuffer.begin() + static_cast<std::ptrdiff_t>(count), out,
        [](float sample) {
            return static_cast<double>(sample);
        });

    return count;
}

void AudioCollector::start() {
    if (m_running.load(std::memory_order_acquire)) {
        return;
    }
    if (m_thread.joinable()) {
        m_thread.join();
    }

    clearBuffer();
    m_running.store(true, std::memory_order_release);

    m_thread = std::jthread([this](std::stop_token token) {
        struct RunningGuard {
            std::atomic<bool>& flag;
            ~RunningGuard() {
                flag.store(false, std::memory_order_release);
            }
        } guard{ m_running };

        PipeWireWorker worker(std::move(token), this);
    });
}

void AudioCollector::stop() {
    if (m_thread.joinable()) {
        m_thread.request_stop();
        m_thread.join();
    }
    m_running.store(false, std::memory_order_release);
}

} // namespace sitka
