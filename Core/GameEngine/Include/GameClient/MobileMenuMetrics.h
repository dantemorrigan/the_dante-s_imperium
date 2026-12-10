// SPDX-License-Identifier: GPL-3.0-only
#pragma once

// Pure Android menu metrics in logical game pixels (the renderer maps these
// to the same viewport for touch). Keep both the chrome and hitbox on one rect.
#include <algorithm>
#include <vector>

namespace MobileMenu {
struct Box { int x, y, w, h; };
inline int overlap(Box a, Box b)
{
	const int w = std::min(a.x + a.w, b.x + b.w) - std::max(a.x, b.x);
	const int h = std::min(a.y + a.h, b.y + b.h) - std::max(a.y, b.y);
	return w > 0 && h > 0 ? w * h : 0;
}
inline bool inside(Box a, Box b)
{
	return a.x >= b.x && a.y >= b.y && a.w > 0 && a.h > 0 &&
		a.x + a.w <= b.x + b.w && a.y + a.h <= b.y + b.h;
}
inline Box intersect(Box a, Box b)
{
	const int x = std::max(a.x, b.x), y = std::max(a.y, b.y);
	return {x, y, std::max(0, std::min(a.x + a.w, b.x + b.w) - x),
		std::max(0, std::min(a.y + a.h, b.y + b.h) - y)};
}
inline Box expand(Box a, Box available, int minWidth, int minHeight,
	const std::vector<Box>& obstacles)
{
	if (!inside(a, available))
		return a;

	// Prefer a taller target, then widen it. Existing intentional overlap
	// (e.g. transparent list labels) is not increased.
	auto grow = [&](bool vertical, int target) {
		const int initial = vertical ? a.h : a.w;
		target = std::min(target, vertical ? available.h : available.w);
		const Box original = a;
		for (int extent = target; extent > initial; --extent) {
			const int delta = extent - initial;
			const int first = vertical ? available.y : available.x;
			const int last = first + (vertical ? available.h : available.w);
			const int start = vertical ? original.y : original.x;
			const int offsets[] = {delta / 2, delta, 0};
			for (int offset : offsets) {
				const int lo = std::clamp(start - offset, first, last - extent);
				Box b = original;
				if (vertical) { b.y = lo; b.h = extent; }
				else { b.x = lo; b.w = extent; }
				bool conflict = false;
				for (const Box obstacle : obstacles)
					if (overlap(b, obstacle) > overlap(original, obstacle)) {
						conflict = true;
						break;
					}
				if (!conflict) { a = b; return; }
			}
		}
	};
	grow(true, minHeight);
	grow(false, minWidth);
	return a;
}

inline std::vector<Box> tiles(Box panel, int count, int columns, int gap, int top)
{
	std::vector<Box> out;
	if (count < 1 || columns < 1 || gap < 0 || top < 0) return out;
	columns = std::min(columns, count);
	const int rows = (count + columns - 1) / columns;
	const int w = (panel.w - (columns + 1) * gap) / columns;
	const int h = (panel.h - top - (rows + 1) * gap) / rows;
	if (w <= 0 || h <= 0) return out;
	for (int i = 0; i < count; ++i)
		out.push_back({panel.x + gap + i % columns * (w + gap),
			panel.y + top + gap + i / columns * (h + gap), w, h});
	return out;
}
} // namespace MobileMenu
