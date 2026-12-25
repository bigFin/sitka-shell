#pragma once

#include "service.hpp"
#include <atomic>
#include <cstdint>
#include <mutex>
#include <pipewire/pipewire.h>
#include <spa/param/audio/format-utils.h>
#include <stop_token>
#include <thread>
#include <vector>

namespace sitka {

class AudioCollector;

class PipeWireWorker {
public:
    explicit PipeWireWorker(std::stop_token token, AudioCollector* collector);

private:
    pw_main_loop* m_loop;
    pw_stream* m_stream;
    spa_source* m_timer;
    spa_source* m_stopEvent;
    bool m_idle;
    uint64_t m_idleTicks;

    std::stop_token m_token;
    AudioCollector* m_collector;

    void cleanup();

    static void handleTimeout(void* data, uint64_t expirations);
    static void handleStopEvent(void* data, uint64_t count);
    void streamStateChanged(pw_stream_state state);
    void processStream();

    [[nodiscard]] static unsigned int nextPowerOf2(unsigned int n);
};

class AudioCollector : public Service {
    Q_OBJECT

public:
    explicit AudioCollector(uint32_t sampleRate = 44100, uint32_t chunkSize = 512, QObject* parent = nullptr);
    ~AudioCollector() override;

    static AudioCollector* instance();

    [[nodiscard]] uint32_t sampleRate() const;
    [[nodiscard]] uint32_t chunkSize() const;

    void clearBuffer();
    void loadChunk(const int16_t* samples, uint32_t count);
    bool loadSpaBuffer(const spa_buffer* buf);
    uint32_t readChunk(float* out, uint32_t count = 0);
    uint32_t readChunk(double* out, uint32_t count = 0);

private:
    inline static AudioCollector* s_instance = nullptr;
    inline static std::mutex s_mutex;

    std::jthread m_thread;
    std::atomic<bool> m_running{ false };
    std::vector<float> m_frontBuffer;
    std::vector<float> m_backBuffer;
    std::mutex m_bufferMutex;

    const uint32_t m_sampleRate;
    const uint32_t m_chunkSize;

    void start() override;
    void stop() override;
};

} // namespace sitka
