// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <algorithm>

namespace MobileHudLayout
{
struct Rect
{
	int x = 0, y = 0, w = 0, h = 0;
};

inline Rect intersection(Rect a, Rect b)
{
	const int x = std::max(a.x, b.x), y = std::max(a.y, b.y);
	return {x, y, std::max(0, std::min(a.x + a.w, b.x + b.w) - x),
		std::max(0, std::min(a.y + a.h, b.y + b.h) - y)};
}

inline Rect dockBase(Rect host, int height)
{
	const int dockHeight = std::min(host.h, std::max(1, height / 5));
	return {host.x, host.y + host.h - dockHeight, host.w, dockHeight};
}

inline bool equals(Rect a, Rect b)
{
	return a.x == b.x && a.y == b.y && a.w == b.w && a.h == b.h;
}

struct Grid
{
	Rect bounds;
	int columns = 0, count = 0, tile = 0, gap = 0;
	bool rightAligned = false;

	Rect button(int index) const
	{
		if (!columns || index < 0 || index >= count)
			return {};
		const int stride = tile + gap;
		const int remaining = count - (index / columns) * columns;
		const int trailing = rightAligned ? columns - std::min(columns, remaining) : 0;
		return {bounds.x + gap + (trailing + index % columns) * stride,
			bounds.y + gap + (index / columns) * stride, tile, tile};
	}
};

// GeneralsX @feature OpenAI 09/12/2026 Prefer a wide, compact strip when
// tiles are equally large; never crop slots or create overlapping hitboxes.
inline Grid commandGrid(Rect region, int count, int displayHeight, bool rightAligned = false)
{
	Grid best;
	if (region.w <= 0 || region.h <= 0 || count <= 0 || count > 18 || displayHeight <= 0)
		return best;
	const int gap = std::max(2, displayHeight / 112);
	const int desired = displayHeight / 7;
	if (desired < 1)
		return best;
	for (int columns = count; columns >= 1; --columns) {
		const int rows = (count + columns - 1) / columns;
		if (rows > 3 || region.w < gap * (columns + 1) || region.h < gap * (rows + 1))
			continue;
		const int tile = std::min({desired, (region.w - gap * (columns + 1)) / columns,
			(region.h - gap * (rows + 1)) / rows});
		if (tile <= best.tile)
			continue;
		const int width = columns * tile + gap * (columns + 1);
		const int height = rows * tile + gap * (rows + 1);
		best = {{region.x + (rightAligned ? region.w - width : (region.w - width) / 2),
			region.y + region.h - height, width, height}, columns, count, tile, gap, rightAligned};
	}
	return best;
}
}
