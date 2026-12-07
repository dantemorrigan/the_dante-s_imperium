// SPDX-License-Identifier: GPL-3.0-only
// Run with: c++ -std=c++17 -ICore/GameEngineDevice/Include \
// scripts/qa/smoke/android-touch-gestures.cpp -o /tmp/gx-touch-check
#include "SDL3Device/TouchGestures.h"
#include <cassert>
#include <limits>

using namespace TouchGestures;
int main()
{
	Recognizer input;
	const FingerKey one{1, 1}, two{1, 2}, otherDevice{2, 1}, three{1, 3};
	input.begin(one, {100, 100}, 10000, false, 5);
	assert(input.end(one, {101, 100}, 500000000).action == Action::Tap); // long menu tap stays primary
	input.begin(one, {100, 100}, 10000, true, 5);
	assert(input.end(one, {101, 100}, 500000000).action == Action::Context);
	input.begin(one, {100, 100}, 10000, true, 5);
	input.motion(one, {111, 111});
	const auto box = input.end(one, {120, 115}, 100000000);
	assert(box.action == Action::SelectBox && box.start.x == 100 && box.position.x == 120);
	input.begin(one, {100, 100}, 0, true, 10);
	input.motion(one, {125, 100});
	assert(input.end(one, {100, 100}, 100000).action == Action::None); // drag returned to start
	input.begin(one, {100, 100}, 0, false, 5);
	assert(input.end(one, {110, 100}, 100000).action == Action::None); // menu drag never activates
	input.begin(one, {50, 100}, 0, true, 5);
	input.begin(two, {150, 100}, 0, true, 5);
	const auto pinch = input.motion(two, {170, 100});
	assert(pinch.action == Action::Camera && pinch.scale > 1 && pinch.pan.x == 10);
	assert(input.end(two, {170, 100}, 100).action == Action::None);
	assert(input.end(one, {50, 100}, 110).action == Action::None);
	input.begin(one, {50, 100}, 0, true, 5);
	input.begin(two, {50, 100}, 0, true, 5);
	assert(input.motion(two, {51, 101}).scale == 1); // coincident contact
	input.begin(three, {80, 100}, 0, true, 5);
	assert(input.motion(one, {49, 100}).action == Action::None);
	input.end(three, {80, 100}, 50);
	assert(input.motion(one, {48, 100}).action == Action::None); // third contact suppresses until drained
	input.cancel();
	assert(input.end(one, {48, 100}, 100).action == Action::None);
	input.begin(one, {50, 100}, 0, true, 5);
	input.begin(otherDevice, {80, 100}, 0, false, 5);
	assert(input.motion(one, {49, 100}).action == Action::None); // second contact on HUD blocks camera
	assert(input.end(otherDevice, {80, 100}, 100).action == Action::None);
	assert(input.end(one, {49, 100}, 110).action == Action::None);
	input.begin(one, {std::numeric_limits<float>::quiet_NaN(), 100}, 0, true, 5);
	assert(input.end(one, {49, 100}, 110).action == Action::None);
	input.begin(one, {49, 100}, 0, true, 5);
	assert(input.end(one, {49, 100}, 110).action == Action::Tap);
}
