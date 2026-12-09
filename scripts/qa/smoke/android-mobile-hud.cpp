// SPDX-License-Identifier: GPL-3.0-only
#include "GameClient/MobileHudLayout.h"

#include <cassert>

using namespace MobileHudLayout;

static bool contains(Rect container, Rect item)
{
	const auto overlap = intersection(container, item);
	return overlap.w == item.w && overlap.h == item.h;
}

static void checkLandscape(int width, int height, int leftInset, int rightInset, int slots)
{
	// The real client fits the back buffer to SDL's safe viewport first.
	// Here sweep both centred and asymmetric layout hosts inside that space.
	const Rect usable{leftInset, height / 3, width - leftInset - rightInset, height / 3};
	const auto layout = commandGrid(usable, slots, height);
	assert(layout.count == slots && layout.tile >= (height * 9) / 100);
	assert(contains(usable, layout.bounds));
	assert(layout.bounds.y + layout.bounds.h == usable.y + usable.h);
	assert(layout.button(-1).w == 0 && layout.button(slots).w == 0);
	for (int slot = 0; slot < slots; ++slot) {
		const auto tile = layout.button(slot);
		assert(tile.w == layout.tile && tile.h == layout.tile);
		assert(contains(layout.bounds, tile));
		for (int other = 0; other < slot; ++other) {
			const auto overlap = intersection(tile, layout.button(other));
			assert(!overlap.w || !overlap.h);
		}
	}
}

int main()
{
	for (int slots = 1; slots <= 18; ++slots) {
		checkLandscape(640, 480, 12, 12, slots);
		checkLandscape(1280, 720, 26, 26, slots);
		checkLandscape(2400, 1080, 90, 35, slots);
		checkLandscape(2560, 1600, 48, 48, slots);
	}
	assert(!commandGrid({0, 0, 100, 0}, 14, 720).tile);
	assert(!commandGrid({0, 0, 200, 150}, 19, 720).tile);
	assert(!commandGrid({0, 0, 200, 150}, 0, 720).tile);
	assert(!commandGrid({0, 0, 6, 6}, 14, 720).tile);
	assert(!commandGrid({0, 0, 200, 150}, 14, 0).tile);
}
