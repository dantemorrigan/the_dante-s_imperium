// SPDX-License-Identifier: GPL-3.0-only
#include "SDL3Device/MacTrackpadCamera.h"

#include <gtest/gtest.h>
#include <limits>

TEST(MacTrackpadCamera, ConvertsReciprocalGesturesToOppositeDeltas)
{
    constexpr float range = 300.0f;
    EXPECT_FLOAT_EQ(MacTrackpadCamera::pinchHeightDelta(1.0f, range), 0.0f);
    const float toward = MacTrackpadCamera::pinchHeightDelta(1.07f, range);
    EXPECT_LT(toward, 0.0f);
    EXPECT_NEAR(toward + MacTrackpadCamera::pinchHeightDelta(1.0f / 1.07f, range), 0.0f, 0.001f);
}

TEST(MacTrackpadCamera, ClampsAndRejectsInvalidGestureInputs)
{
    constexpr float range = 300.0f;
    EXPECT_FLOAT_EQ(MacTrackpadCamera::pinchHeightDelta(5.0f, range), -75.0f);
    EXPECT_FLOAT_EQ(MacTrackpadCamera::pinchHeightDelta(0.1f, range), 75.0f);
    EXPECT_FLOAT_EQ(MacTrackpadCamera::pinchHeightDelta(0.0f, range), 0.0f);
    EXPECT_FLOAT_EQ(MacTrackpadCamera::pinchHeightDelta(-1.0f, range), 0.0f);
    EXPECT_FLOAT_EQ(MacTrackpadCamera::pinchHeightDelta(std::numeric_limits<float>::quiet_NaN(), range), 0.0f);
    EXPECT_FLOAT_EQ(MacTrackpadCamera::pinchHeightDelta(1.1f, std::numeric_limits<float>::infinity()), 0.0f);
    EXPECT_FLOAT_EQ(MacTrackpadCamera::panAxis(1.0f, 1.0f), -MacTrackpadCamera::panAxis(1.0f, -1.0f));
    EXPECT_FLOAT_EQ(MacTrackpadCamera::panAxis(10.0f, 1.0f), MacTrackpadCamera::panAxis(8.0f, 1.0f));
    EXPECT_FLOAT_EQ(MacTrackpadCamera::panAxis(std::numeric_limits<float>::infinity(), 1.0f), 0.0f);
}
