// SPDX-License-Identifier: GPL-3.0-only
#include "GameClient/MobileMenuMetrics.h"

#include <array>
#include <cassert>

using namespace MobileMenu;
int main()
{
	// 16:9 phone, asymmetric safe area, tablet, and 4:3 logical viewport.
	const std::array<Box, 4> screens{{{0, 0, 1280, 720}, {93, 12, 2080, 1000},
		{0, 0, 2560, 1600}, {0, 0, 640, 480}}};
	for (const Box screen : screens) {
		const int edge = screen.h / 20, gap = std::max(6, screen.h / 50);
		const Box pane{screen.x + screen.w * 45 / 100, screen.y + edge * 2,
			screen.w * 55 / 100 - edge, screen.h - edge * 4};
		assert(inside(pane, screen));
		for (int count = 1; count <= 8; ++count) {
			auto grid = tiles(pane, count, 2, gap, gap / 2);
			assert(grid.size() == static_cast<unsigned>(count));
			for (unsigned i = 0; i < grid.size(); ++i) {
				assert(inside(grid[i], pane));
				assert(grid[i].h >= screen.h / 7);
				for (unsigned j = 0; j < i; ++j)
					assert(overlap(grid[i], grid[j]) == 0);
			}
		}

		const Box field{screen.x + 52, screen.y + 40, 35, 18};
		const Box label{field.x, field.y - 20, 50, 20};
		const Box right{field.x + field.w + 8, field.y, 30, 30};
		const Box enlarged = expand(field, screen, 80, 52, {label, right});
		assert(inside(enlarged, screen));
		assert(inside(field, enlarged));
		assert(enlarged.h > field.h);
		assert(overlap(enlarged, label) == 0);
		assert(overlap(enlarged, right) == 0);

		const Box outside{screen.x - 4, screen.y, 8, 8};
		const Box unchanged = expand(outside, screen, 20, 20, {});
		assert(unchanged.x == outside.x && unchanged.w == outside.w);
	}
	assert(tiles({0, 0, 8, 8}, 8, 2, 8, 0).empty());
	return 0;
}
