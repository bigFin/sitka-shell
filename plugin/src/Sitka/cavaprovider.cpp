#include "cavaprovider.hpp"

#include "audiocollector.hpp"
#include "audioprovider.hpp"
#include <algorithm>
#include <cmath>
#include <cstddef>
#include <qdebug.h>

namespace sitka {
namespace {

constexpr int kLowCutoffHz = 50;
constexpr int kHighCutoffHz = 10000;

int clampBars(int bars, uint32_t sampleRate) {
    // With the 10 kHz cutoff, the smallest supported FFT has 2048 samples;
    // cava uses at least 4096 samples above 32500 Hz (44100 Hz by default).
    return std::clamp(bars, 0, sampleRate > 32500 ? 2048 : 1024);
}

} // namespace

CavaProcessor::CavaProcessor(QObject* parent)
    : AudioProcessor(parent)
    , m_plan(nullptr)
    , m_in(new double[static_cast<size_t>(m_chunkSize)])
    , m_out(nullptr)
    , m_bars(0) {};

CavaProcessor::~CavaProcessor() {
    cleanup();
    delete[] m_in;
}

void CavaProcessor::setBars(int bars) {
    if (bars < 0) {
        qWarning() << "CavaProcessor::setBars: bars must be greater than 0. Setting to 0.";
    }
    bars = clampBars(bars, m_sampleRate);

    if (m_bars != bars) {
        m_bars = bars;
        reload();
    }
}

void CavaProcessor::reload() {
    cleanup();
    initCava();
}

void CavaProcessor::cleanup() {
    if (!m_plan) {
        return;
    }

    cava_destroy(m_plan);
    m_plan = nullptr;

    if (m_out) {
        delete[] m_out;
        m_out = nullptr;
    }
}

void CavaProcessor::initCava() {
    if (m_plan || m_bars == 0) {
        return;
    }

    // The installed API makes cava_plan opaque. Invalid arguments can return a
    // non-null error plan that is unsafe to execute or destroy, so validate them here.
    if (m_sampleRate / 2 < kHighCutoffHz || m_sampleRate > 384000) {
        qWarning() << "CavaProcessor::initCava: unsupported sample rate" << m_sampleRate;
        return;
    }
    m_plan = cava_init(m_bars, m_sampleRate, 1, 1, 0.85, kLowCutoffHz, kHighCutoffHz);

    if (!m_plan) {
        qWarning() << "CavaProcessor::initCava: failed to initialise cava plan";
        return;
    }

    m_out = new double[static_cast<size_t>(m_bars)];
}

void CavaProcessor::process() {
    if (!m_plan || m_bars == 0) {
        return;
    }

    const int count = static_cast<int>(AudioCollector::instance()->readChunk(m_in));

    // Process in data via cava
    cava_execute(m_in, count, m_out, m_plan);

    // Apply monstercat filter
    for (int i = 0; i < m_bars; i++) {
        for (int j = i - 1; j >= 0; j--) {
            m_out[j] = std::max(m_out[i] / std::pow(1.5, i - j), m_out[j]);
        }
        for (int j = i + 1; j < m_bars; j++) {
            m_out[j] = std::max(m_out[i] / std::pow(1.5, j - i), m_out[j]);
        }
    }

    // Update values
    QVector<double> values(m_bars);
    std::copy(m_out, m_out + m_bars, values.begin());
    if (values != m_values) {
        m_values = std::move(values);
        emit valuesChanged(m_values);
    }
}

CavaProvider::CavaProvider(QObject* parent)
    : AudioProvider(parent)
    , m_bars(0)
    , m_values(m_bars) {
    m_processor = new CavaProcessor();
    init();

    connect(static_cast<CavaProcessor*>(m_processor), &CavaProcessor::valuesChanged, this, &CavaProvider::updateValues);
}

int CavaProvider::bars() const {
    return m_bars;
}

void CavaProvider::setBars(int bars) {
    if (bars < 0) {
        qWarning() << "CavaProvider::setBars: bars must be greater than 0. Setting to 0.";
    }
    bars = clampBars(bars, AudioCollector::instance()->sampleRate());

    if (m_bars == bars) {
        return;
    }

    m_values.resize(bars);
    m_bars = bars;
    emit barsChanged();
    emit valuesChanged();

    QMetaObject::invokeMethod(m_processor, "setBars", Qt::QueuedConnection, Q_ARG(int, bars));
}

QVector<double> CavaProvider::values() const {
    return m_values;
}

void CavaProvider::updateValues(QVector<double> values) {
    if (values != m_values) {
        m_values = values;
        emit valuesChanged();
    }
}

} // namespace sitka
