#pragma once

#if defined(__ANDROID__)
#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>

inline void traceAndroidMatch(const char* format, ...)
{
    const char* path = std::getenv("IMPERIUM_MATCH_TRACE");
    if (!path) return;
    if (FILE* f = std::fopen(path, "a")) {
        va_list args;
        va_start(args, format);
        std::vfprintf(f, format, args);
        va_end(args);
        std::fputc('\n', f);
        std::fclose(f);
    }
}

enum class AndroidMatchStage : std::uint8_t
{
    Idle, Events, FocusLost, FocusGained, Audio, AudioListener, AudioRequests,
    AudioLoad, AudioRelease, AudioPlaying, AudioFading, AudioStopped,
    Client, Draw, Messages, Network, Logic, Pacing
};

inline constexpr const char* androidMatchStageName(AndroidMatchStage stage)
{
    switch (stage) {
    case AndroidMatchStage::Events: return "sdl-events";
    case AndroidMatchStage::FocusLost: return "focus-lost-handler";
    case AndroidMatchStage::FocusGained: return "focus-gained-handler";
    case AndroidMatchStage::Audio: return "audio-update";
    case AndroidMatchStage::AudioListener: return "audio-listener";
    case AndroidMatchStage::AudioRequests: return "audio-requests";
    case AndroidMatchStage::AudioLoad: return "audio-sound-load";
    case AndroidMatchStage::AudioRelease: return "audio-sound-release";
    case AndroidMatchStage::AudioPlaying: return "audio-playing";
    case AndroidMatchStage::AudioFading: return "audio-fading";
    case AndroidMatchStage::AudioStopped: return "audio-stopped";
    case AndroidMatchStage::Client: return "client-update";
    case AndroidMatchStage::Draw: return "draw-present";
    case AndroidMatchStage::Messages: return "input-message-dispatch";
    case AndroidMatchStage::Network: return "network-update";
    case AndroidMatchStage::Logic: return "simulation";
    case AndroidMatchStage::Pacing: return "frame-pacer";
    default: return "idle";
    }
}

inline std::uint64_t androidMatchMonotonicMs()
{
    using namespace std::chrono;
    return duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count();
}

inline std::atomic<std::uint64_t> androidMatchStageStamp{0};
inline std::atomic<std::uint32_t> androidMatchLogicFrame{0};

inline void androidMatchObserveFrame(bool lanActive, std::uint32_t frame)
{
    androidMatchLogicFrame.store(frame, std::memory_order_relaxed);
    androidMatchStageStamp.store(lanActive ?
        (androidMatchMonotonicMs() << 8) | static_cast<std::uint8_t>(AndroidMatchStage::Events) : 0,
        std::memory_order_release);
}

inline void androidMatchObserveStage(AndroidMatchStage stage)
{
    if (androidMatchStageStamp.load(std::memory_order_relaxed) != 0)
        androidMatchStageStamp.store((androidMatchMonotonicMs() << 8) | static_cast<std::uint8_t>(stage),
            std::memory_order_release);
}
#endif
