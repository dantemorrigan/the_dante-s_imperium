// SPDX-License-Identifier: GPL-3.0-only
// Compile with C++17 and add Core/GameEngineDevice/Include to the include path.
#include "SDL3Device/TouchGestures.h"
#include <cassert>
#include <limits>

using namespace TouchGestures;
int main()
{
	const float mapSlop = dragSlop(1272, true), guiSlop = dragSlop(1272, false);
	assert(mapSlop < 10 && guiSlop > 25);
	const auto panGround = groundPanDelta({55, 80}, {40, 100}, 100);
	assert(panGround.x == 15 && panGround.y == -20); // ground follows finger on both axes
	const auto nearHorizon = groundPanDelta({60, 80}, {0, 0}, 25);
	assert(nearHorizon.x == 15 && nearHorizon.y == 20); // bounded even for very distant projection
	assert(groundPanDelta({std::numeric_limits<float>::infinity(), 0}, {}, 100).x == 0);

	Recognizer input;
	const FingerKey one{1, 1}, two{1, 2}, otherDevice{2, 1}, three{1, 3};
	const auto fallback = cameraScrollDelta({100, -50}, 1000, 500, 1000, 500);
	assert(fallback.x == -.4f && fallback.y == .2f);
	assert(cameraScrollDelta({100, -50}, 0, 500, 1000, 500).x == 0);

	// Minimap taps/drags never become world taps, unit commands, boxes or pinches.
	input.begin(one, {100, 100}, 0, false, mapSlop, true);
	assert(input.end(one, {100, 100}, 75'000'000).action == Action::Radar);
	input.begin(one, {100, 100}, 0, false, mapSlop, true);
	assert(input.motion(one, {102, 101}, 30'000'000).action == Action::None);
	assert(input.motion(one, {120, 110}, 275'000'000).action == Action::Radar);
	assert(input.end(one, {121, 112}, 350'000'000).action == Action::Radar);
	input.begin(one, {100, 100}, 0, false, mapSlop, true);
	input.begin(two, {120, 120}, 0, true, mapSlop);
	assert(input.motion(one, {130, 130}, 30'000'000).action == Action::None);
	assert(input.end(two, {120, 120}, 50'000'000).action == Action::None);
	assert(input.end(one, {130, 130}, 70'000'000).action == Action::None);

	input.begin(one, {100, 100}, 0, false, guiSlop);
	assert(input.motion(one, {113, 109}, 30'000'000).action == Action::None);
	assert(input.end(one, {113, 109}, 60'000'000).action == Action::Tap); // mobile button jitter
	input.begin(one, {100, 100}, 0, false, guiSlop);
	assert(input.end(one, {127, 100}, 60'000'000).action == Action::None); // intentional UI swipe
	input.begin(one, {100, 100}, 10000, false, 5);
	assert(input.end(one, {101, 100}, 500000000).action == Action::Tap); // long menu tap stays primary
	input.begin(one, {100, 100}, 10000, true, 5);
	assert(input.end(one, {101, 100}, 500000000).action == Action::Context);
	input.begin(one, {100, 100}, 10000, true, 5);
	const auto preview = input.motion(one, {111, 111}, 270000000);
	assert(preview.action == Action::PreviewBox && preview.start.x == 100 && preview.position.y == 111);
	const auto nextPreview = input.motion(one, {115, 113}, 280000000);
	assert(nextPreview.action == Action::PreviewBox && nextPreview.start.x == 100 && nextPreview.position.y == 113);
	const auto box = input.end(one, {120, 115}, 290000000);
	assert(box.action == Action::SelectBox && box.start.x == 100 && box.position.x == 120);
	input.begin(one, {100, 100}, 0, true, 10);
	auto pan = input.motion(one, {125, 80}, 1000);
	assert(pan.action == Action::Camera && pan.pan.x == 25 && pan.pan.y == -20 && pan.scale == 1);
	pan = input.motion(one, {97, 104}, 280000000);
	assert(pan.action == Action::Camera && pan.pan.x == -28 && pan.pan.y == 24);
	pan = input.end(one, {100, 100}, 300000000);
	assert(pan.action == Action::Camera && pan.pan.x == 3 && pan.pan.y == -4); // no tap on release
	input.begin(one, {100, 100}, 0, true, 10);
	assert(input.motion(one, {125, 100}, 260000000).action == Action::PreviewBox);
	assert(input.end(one, {100, 100}, 300000000).action == Action::None); // box collapsed
	input.begin(one, {100, 100}, 0, true, 10);
	assert(input.end(one, {103, 101}, 100000000).action == Action::Tap);
	input.begin(one, {100, 100}, 0, false, 5);
	assert(input.end(one, {110, 100}, 100000).action == Action::None); // menu drag never activates
	input.begin(one, {50, 100}, 0, true, 5);
	input.begin(two, {150, 100}, 0, true, 5);
	const auto pinch = input.motion(two, {170, 100}, 150000000);
	assert(pinch.action == Action::Camera && pinch.scale > 1 && pinch.pan.x == 10 && pinch.start.x == 100 && pinch.position.x == 110);
	const auto shrink = input.motion(two, {145, 94}, 160000000);
	assert(shrink.action == Action::Camera && shrink.scale < 1 && shrink.pan.x < 0 && shrink.pan.y < 0);
	assert(input.end(two, {145, 94}, 170000000).action == Action::None);
	const auto following = input.motion(one, {53, 105}, 180000000);
	assert(following.action == Action::Camera && following.pan.x == 3 && following.pan.y == 5);
	assert(input.end(one, {53, 105}, 190000000).action == Action::None); // no tap after pinch
	input.begin(one, {100, 100}, 0, true, 10);
	assert(input.motion(one, {106, 100}, 100000000).action == Action::None);
	assert(input.motion(one, {112, 100}, 260000000).action == Action::Camera); // slow swipe stays pan
	assert(input.end(one, {112, 100}, 270000000).action == Action::None);
	input.begin(one, {100, 100}, 0, true, 10);
	assert(input.end(one, {124, 80}, 100000000).action == Action::Camera); // coalesced quick swipe
	input.begin(one, {50, 100}, 0, true, 5);
	input.begin(two, {50, 100}, 0, true, 5);
	assert(input.motion(two, {51, 101}, 150000000).scale == 1); // coincident contact
	input.begin(three, {80, 100}, 0, true, 5);
	assert(input.motion(one, {49, 100}, 150000000).action == Action::None);
	input.end(three, {80, 100}, 50);
	assert(input.motion(one, {48, 100}, 150000000).action == Action::None); // third contact suppresses until drained
	input.cancel();
	assert(input.end(one, {48, 100}, 100).action == Action::None);
	input.begin(one, {50, 100}, 0, true, 5);
	input.begin(otherDevice, {80, 100}, 0, false, 5);
	assert(input.motion(one, {49, 100}, 150000000).action == Action::None); // second contact on HUD blocks camera
	assert(input.end(otherDevice, {80, 100}, 100).action == Action::None);
	assert(input.end(one, {49, 100}, 110).action == Action::None);
	input.begin(one, {std::numeric_limits<float>::quiet_NaN(), 100}, 0, true, 5);
	assert(input.end(one, {49, 100}, 110).action == Action::None);
	input.begin(one, {49, 100}, 0, true, 5);
	assert(input.end(one, {49, 100}, 110).action == Action::Tap);
}
