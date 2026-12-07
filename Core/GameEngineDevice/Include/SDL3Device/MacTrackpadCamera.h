// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <algorithm>
#include <cmath>

namespace MacTrackpadCamera
{
// One octave of magnification traverses the configured height range.
// Log scaling makes equal inward/outward gestures symmetric.
inline float pinchHeightDelta(float scale, float heightRange)
{
    if (!std::isfinite(scale) || scale <= 0.0f ||
        !std::isfinite(heightRange) || heightRange <= 0.0f)
        return 0.0f;

    return -std::clamp(std::log2(scale), -0.25f, 0.25f) * heightRange;
}

inline float panAxis(float wheelDelta, float direction)
{
    if (!std::isfinite(wheelDelta))
        return 0.0f;

    return std::clamp(wheelDelta, -8.0f, 8.0f) * direction * 0.45f;
}
}
