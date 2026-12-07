// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <algorithm>
#include <cstdint>

namespace rts::display_sizing {

struct Size { int width; int height; };

// Fit a logical window into the usable desktop area without changing the
// chosen render resolution or its aspect ratio.
inline Size fitInside(Size size, Size bounds)
{
	if (size.width <= 0 || size.height <= 0 || bounds.width <= 0 || bounds.height <= 0)
		return size;
	const auto width = static_cast<std::int64_t>(size.width);
	const auto height = static_cast<std::int64_t>(size.height);
	if (size.width <= bounds.width && size.height <= bounds.height)
		return size;
	if (width * bounds.height > height * bounds.width)
		return { bounds.width, std::max(1, static_cast<int>(height * bounds.width / width)) };
	return { std::max(1, static_cast<int>(width * bounds.height / height)), bounds.height };
}

// Offer lower rendering loads at the monitor's real aspect ratio. Keep
// dimensions even for swapchains and video surfaces; never enlarge a mode.
inline Size scaledDesktop(Size native, int targetHeight)
{
	if (native.width <= 0 || native.height <= 0 || targetHeight <= 0)
		return {};
	if (targetHeight >= native.height)
		return native;
	const auto width = static_cast<std::int64_t>(native.width) * targetHeight / native.height;
	return { static_cast<int>(width) & ~1, targetHeight & ~1 };
}

} // namespace rts::display_sizing
