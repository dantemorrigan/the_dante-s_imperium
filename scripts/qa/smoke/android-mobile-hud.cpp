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

// A stock 800x600 HUD uses x224..606 between the communications strip
// and queue/portrait. On phones the height, not screen width, caps the size.
static void checkDock(Rect room, int screenHeight, int slots)
{
	const auto grid = commandGrid(room, slots, screenHeight, true);
	assert(grid.count == slots && grid.tile > 0);
	assert(contains(room, grid.bounds));
	assert(grid.bounds.x + grid.bounds.w == room.x + room.w);
	assert(grid.bounds.y + grid.bounds.h == room.y + room.h);

	for (int slot = 0; slot < slots; ++slot) {
		const auto button = grid.button(slot);
		assert(button.w == button.h && contains(room, button));
		if (slot == slots - 1 || (slot + 1) % grid.columns == 0) {
			// A partial row must not leave blank placeholders after its
			// last command, far from the player's right thumb.
			assert(button.x + button.w + grid.gap == room.x + room.w);
		} else {
			const auto next = grid.button(slot + 1);
			assert(next.y == button.y && next.x == button.x + button.w + grid.gap);
		}
	}
}

static void checkMeasuredPhone()
{
	// OnePlus capture normalized to a 1050x477 preview. HUD is bounded by the
	// real main control-bar window, not the thin stock command slot parent.
	const Rect host{53, 322, 995, 142};
	const auto dock = dockBase(host, 477);
	assert(equals(dock, {53, 369, 995, 95}));
	const int padding = 477 / 100;
	const Rect room{host.x + host.w * 34 / 100 + padding, dock.y + padding,
		host.w * 70 / 100 - host.w * 34 / 100 - padding * 2, dock.h - padding * 2};
	const auto common = commandGrid(room, 4, 477 * 9 / 10);
	const auto builder = commandGrid(room, 14, 477 * 9 / 10);
	assert(common.tile >= 48 && common.tile <= 64 && common.columns == 4);
	assert(builder.tile >= 39 && contains(room, builder.bounds));
	assert(room.x + room.w < host.x + host.w * 78 / 100);
}

int main()
{
	checkMeasuredPhone();
	for (int slots = 1; slots <= 18; ++slots) {
		checkLandscape(640, 480, 12, 12, slots);
		checkLandscape(1280, 720, 26, 26, slots);
		checkLandscape(2400, 1080, 90, 35, slots);
		checkLandscape(2560, 1600, 48, 48, slots);
		checkDock({228, 484, 373, 111}, 600, slots);
		checkDock({640, 886, 952, 184}, 1080, slots);
	}
	assert(!commandGrid({0, 0, 100, 0}, 14, 720).tile);
	assert(!commandGrid({0, 0, 200, 150}, 19, 720).tile);
	assert(!commandGrid({0, 0, 200, 150}, 0, 720).tile);
	assert(!commandGrid({0, 0, 6, 6}, 14, 720).tile);
	assert(!commandGrid({0, 0, 200, 150}, 14, 0).tile);
}
