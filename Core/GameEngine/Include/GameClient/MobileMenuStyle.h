// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#if defined(__ANDROID__)
#include "GameClient/MobileMenuMetrics.h"
#include "GameClient/Display.h"
#include "GameClient/DisplayString.h"
#include "GameClient/GameFont.h"
#include "GameClient/GameWindowManager.h"
#include "GameClient/Gadget.h"

namespace MobileMenu {
inline Box bounds(GameWindow *window)
{
	Box box{};
	window->winGetScreenPosition(&box.x, &box.y);
	window->winGetSize(&box.w, &box.h);
	return box;
}

inline void place(GameWindow *window, Box box)
{
	Box old = bounds(window);
	Box parent{};
	if (window->winGetParent()) parent = bounds(window->winGetParent());
	if (old.x != box.x || old.y != box.y)
		window->winSetPosition(box.x - parent.x, box.y - parent.y);
	if (old.w != box.w || old.h != box.h)
		window->winSetSize(box.w, box.h);
}

inline void enlargeText(GameWindow *window, int desired)
{
	const auto *font = window->winGetFont();
	if (!font || !TheWindowManager || desired <= font->pointSize) return;
	if (auto *larger = TheWindowManager->winFindFont(font->nameString, desired, font->bold))
		window->winSetFont(larger);
}

inline void drawAction(GameWindow *window, WinInstanceData *data)
{
	if (!TheDisplay || !data) return;
	const Box b = bounds(window);
	if (b.w < 3 || b.h < 3) return;
	const bool enabled = window->winGetEnabled();
	const bool pressed = enabled && BitIsSet(data->getState(), WIN_STATE_SELECTED);
	const bool focused = enabled && BitIsSet(data->getState(), WIN_STATE_HILITED);
	const int edge = std::max(1, b.h / 24);
	const Color fill = !enabled ? GameMakeColor(29, 34, 36, 245)
		: pressed ? GameMakeColor(129, 83, 33, 255)
		: focused ? GameMakeColor(64, 77, 75, 255)
		: GameMakeColor(39, 51, 53, 252);
	const Color stroke = !enabled ? GameMakeColor(67, 76, 76, 255)
		: pressed || focused ? GameMakeColor(231, 173, 86, 255)
		: GameMakeColor(106, 125, 121, 255);
	TheDisplay->drawFillRect(b.x, b.y, b.w, b.h, fill);
	TheDisplay->drawOpenRect(b.x, b.y, b.w, b.h, edge, stroke);
	TheDisplay->drawFillRect(b.x + edge, b.y + edge, edge, b.h - 2 * edge, stroke);
	auto *text = data->getTextDisplayString();
	if (!text || !text->getTextLength()) return;
	if (text->getFont() != window->winGetFont())
		text->setFont(window->winGetFont());
	text->setWordWrap(std::max(1, b.w - 8 * edge));
	text->setWordWrapCentered(TRUE);
	Int w = 0, h = 0;
	text->getSize(&w, &h);
	text->draw(b.x + std::max(edge, (b.w - w) / 2), b.y + std::max(0, (b.h - h) / 2),
		enabled ? GameMakeColor(243, 244, 227, 255) : GameMakeColor(161, 168, 164, 255),
		GameMakeColor(11, 20, 20, 255));
}

inline void styleAction(GameWindow *window, bool titleTile = false)
{
	if (!window || !BitIsSet(window->winGetStyle(), GWS_PUSH_BUTTON)) return;
	const Box b = bounds(window);
	if (b.w < 3 || b.h < 3) return;
	window->winClearStatus(WIN_STATUS_BORDER);
	window->winSetDrawFunc(drawAction);
	if (!titleTile) {
		enlargeText(window, std::clamp(b.h / 3, 12, 27));
		return;
	}
	// The title's more spacious action tiles deserve a distinct, heavier
	// type scale. Keep long localized labels readable over at most two lines,
	// reducing only the uncommon label that does not fit its own tile.
	auto *text = window->winGetInstanceData()->getTextDisplayString();
	const auto *font = window->winGetFont();
	if (!text || !font || !TheDisplay || !TheWindowManager) return;
	const auto fontName = font->nameString;
	const int edge = std::max(1, b.h / 24);
	const int wrapWidth = std::max(1, b.w - 8 * edge);
	const int desired = std::clamp(static_cast<int>(TheDisplay->getHeight()) / 23, 24, 42);
	for (int points = desired; points >= 18; points -= 2) {
		auto *candidate = TheWindowManager->winFindFont(fontName, points, TRUE);
		if (!candidate) continue;
		text->setFont(candidate);
		text->setWordWrap(wrapWidth);
		text->setWordWrapCentered(TRUE);
		Int width = 0, height = 0;
		text->getSize(&width, &height);
		if (width <= wrapWidth && height <= b.h - 4 * edge && height <= 2 * candidate->height + 4) {
			window->winSetFont(candidate);
			return;
		}
	}
	text->setFont(window->winGetFont());
}

inline void panelDraw(GameWindow *window, WinInstanceData *)
{
	if (!TheDisplay) return;
	const Box b = bounds(window);
	if (b.w < 4 || b.h < 4) return;
	const int trim = std::max(2, b.h / 95);
	TheDisplay->drawFillRect(b.x, b.y, b.w, b.h, GameMakeColor(17, 26, 28, 246));
	TheDisplay->drawOpenRect(b.x, b.y, b.w, b.h, trim, GameMakeColor(103, 119, 111, 255));
	TheDisplay->drawFillRect(b.x + trim, b.y + trim, b.w - 2 * trim, trim, GameMakeColor(219, 154, 68, 255));
}

} // namespace MobileMenu
#endif
