// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "SDL3Device/TouchGestures.h"

#include "GameClient/Display.h"
#include "GameClient/GameWindow.h"
#include "GameClient/GameWindowManager.h"
#include "GameClient/InGameUI.h"
#include "GameClient/Shell.h"
#include "GameClient/View.h"
#include "GameLogic/GameLogic.h"
#include "SDL3Device/GameClient/SDL3Mouse.h"
#include <SDL3/SDL.h>

namespace SDL3TouchControls
{
inline TouchGestures::Recognizer &recognizer()
{
	static TouchGestures::Recognizer state;
	return state;
}

inline bool &previewActive()
{
	static bool active = false;
	return active;
}

inline void clearPreview()
{
	if (previewActive() && TheInGameUI)
		TheInGameUI->endAreaSelectHint(nullptr);
	previewActive() = false;
}

inline void cancel()
{
	clearPreview();
	recognizer().cancel();
}

// Keep SDL's accessory mouse input, but do not deliver its touchscreen emulation
// in addition to the gestures below (including already queued mouse events).
inline bool isEmulatedMouse(const SDL_Event &event)
{
	switch (event.type) {
	case SDL_EVENT_MOUSE_MOTION: return event.motion.which == SDL_TOUCH_MOUSEID;
	case SDL_EVENT_MOUSE_BUTTON_DOWN:
	case SDL_EVENT_MOUSE_BUTTON_UP: return event.button.which == SDL_TOUCH_MOUSEID;
	case SDL_EVENT_MOUSE_WHEEL: return event.wheel.which == SDL_TOUCH_MOUSEID;
	default: return false;
	}
}

inline bool cameraAllowed()
{
	auto *focus = TheWindowManager ? TheWindowManager->winGetFocus() : nullptr;
	return TheGameLogic && TheGameLogic->isInGame() && !TheGameLogic->isLoadingMap() &&
		TheTacticalView && TheInGameUI && TheInGameUI->getInputEnabled() &&
		!(TheShell && TheShell->isShellActive()) &&
		!(focus && BitIsSet(focus->winGetStyle(), GWS_ENTRY_FIELD)) &&
		!(TheWindowManager && (TheWindowManager->winGetCapture() || TheWindowManager->winGetGrabWindow()));
}

inline bool insideTactical(SDL_WindowID id, TouchGestures::Point pos)
{
	if (!cameraAllowed())
		return false;
	Int x = 0, y = 0;
	TheTacticalView->getOrigin(&x, &y);
	int gameX = 0, gameY = 0;
	SDL3Mouse::scaleMouseCoordinates(pos.x, pos.y, id, gameX, gameY);
	// Respect the same HUD/modal occlusion rule as picking and box-selection.
	auto *overlay = TheWindowManager ? TheWindowManager->getWindowUnderCursor(gameX, gameY) : nullptr;
	for (; overlay; overlay = overlay->winGetParent()) {
		if (!BitIsSet(overlay->winGetStatus(), WIN_STATUS_SEE_THRU))
			return false;
	}
	return gameX >= x && gameY >= y &&
		gameX < x + TheTacticalView->getWidth() && gameY < y + TheTacticalView->getHeight();
}

inline SDL_FRect pictureRect(int w, int h)
{
	int x, y, viewportW, viewportH;
	if (!TheDisplay || !TheDisplay->getViewportRect(x, y, viewportW, viewportH) ||
		viewportW <= 0 || viewportH <= 0 || TheDisplay->getWidth() <= 0 || TheDisplay->getHeight() <= 0)
		return {0.f, 0.f, float(w), float(h)};
#if defined(SDL_PLATFORM_ANDROID)
	return {float(x), float(y), float(viewportW), float(viewportH)};
#else
	// Same aspect-fit in logical points as SDL3Mouse::scaleMouseCoordinates.
	const float aspect = float(TheDisplay->getWidth()) / float(TheDisplay->getHeight());
	const float fittedWidth = std::min(float(w), h * aspect);
	const float fittedHeight = std::min(float(h), w / aspect);
	return {(w - fittedWidth) * .5f, (h - fittedHeight) * .5f, fittedWidth, fittedHeight};
#endif
}

inline bool insidePicture(TouchGestures::Point p, int w, int h)
{
	if (!std::isfinite(p.x) || !std::isfinite(p.y) || p.x < 0 || p.y < 0 || p.x >= w || p.y >= h)
		return false;
	const auto fit = pictureRect(w, h);
	return p.x >= fit.x && p.x < fit.x + fit.w && p.y >= fit.y && p.y < fit.y + fit.h;
}

inline void emitMotion(SDL3Mouse &mouse, SDL_WindowID id, Uint64 timestamp,
	TouchGestures::Point p, TouchGestures::Point delta, bool selecting)
{
	SDL_MouseMotionEvent motion{};
	motion.type = SDL_EVENT_MOUSE_MOTION;
	motion.timestamp = timestamp;
	motion.windowID = id;
	motion.which = SDL_TOUCH_MOUSEID;
	motion.state = selecting ? SDL_BUTTON_LMASK : 0;
	motion.x = p.x;
	motion.y = p.y;
	motion.xrel = delta.x;
	motion.yrel = delta.y;
	mouse.addSDL3MouseMotionEvent(motion);
}

inline void emitButton(SDL3Mouse &mouse, SDL_WindowID id, Uint64 timestamp,
	TouchGestures::Point p, Uint8 button, bool down)
{
	SDL_MouseButtonEvent click{};
	click.type = down ? SDL_EVENT_MOUSE_BUTTON_DOWN : SDL_EVENT_MOUSE_BUTTON_UP;
	click.timestamp = timestamp;
	click.windowID = id;
	click.which = SDL_TOUCH_MOUSEID;
	click.button = button;
	click.down = down;
	click.clicks = 1;
	click.x = p.x;
	click.y = p.y;
	mouse.addSDL3MouseButtonEvent(click);
}

inline IRegion2D selectionRegion(SDL_WindowID id, TouchGestures::Point from, TouchGestures::Point to)
{
	int x0, y0, x1, y1;
	SDL3Mouse::scaleMouseCoordinates(from.x, from.y, id, x0, y0);
	SDL3Mouse::scaleMouseCoordinates(to.x, to.y, id, x1, y1);
	return {{std::min(x0, x1), std::min(y0, y1)}, {std::max(x0, x1), std::max(y0, y1)}};
}

inline void handle(SDL_Window *window, const SDL_TouchFingerEvent &event, bool (*interceptTap)() = nullptr)
{
	using namespace TouchGestures;
	if (!window || event.touchID == SDL_MOUSE_TOUCHID)
		return;
	const SDL_WindowID id = SDL_GetWindowID(window);
	if (event.windowID && event.windowID != id)
		return;
	if (event.type == SDL_EVENT_FINGER_CANCELED) {
		cancel();
		return;
	}
	int width = 0, height = 0;
	if (!SDL_GetWindowSize(window, &width, &height) || width <= 0 || height <= 0) {
		cancel();
		return;
	}
	const FingerKey key{event.touchID, event.fingerID};
	const Point p{event.x * width, event.y * height};
	const bool visible = insidePicture(p, width, height);
	if (event.type == SDL_EVENT_FINGER_DOWN) {
		clearPreview();
		// Track even contacts that start on a letterbox bar so they can never
		// promote an existing tactical gesture into a fresh tap.
		recognizer().begin(key, p, event.timestamp, visible && insideTactical(id, p),
			std::max(4.0f, std::min(width, height) * .006f));
		return;
	}

	// Avoid truncating a selection into the HUD or an action from a black bar.
	const bool up = event.type == SDL_EVENT_FINGER_UP;
	const Result r = up ? recognizer().end(key, p, event.timestamp)
		: recognizer().motion(key, p, event.timestamp);
	if (up || !visible)
		clearPreview();
	// A gesture that began on playable terrain may keep panning while
	// crossing the HUD or letterbox, but it must never deliver a tap there.
	if (!visible && r.action != Action::Camera)
		return;

	if (r.action == Action::PreviewBox) {
		if (insideTactical(id, r.start) && insideTactical(id, r.position)
			&& !TheInGameUI->isSelecting() && !TheInGameUI->getGUICommand()
			&& TheInGameUI->getPendingPlaceSourceObjectID() == INVALID_ID) {
			TheInGameUI->previewAreaSelect(selectionRegion(id, r.start, r.position));
			previewActive() = true;
		} else {
			clearPreview();
		}
		return;
	}

	if (r.action == Action::Camera) {
		if (!cameraAllowed() || !TheDisplay || TheInGameUI->isSelecting())
			return;
		const auto fit = pictureRect(width, height);
		// W3DView::scrollBy consumes game-pixel offsets in 250-pixel units.
		// Convert logical touch points on each axis before passing the delta.
		const Coord2D pan{
			-r.pan.x * TheDisplay->getWidth() / (fit.w * 250.f),
			-r.pan.y * TheDisplay->getHeight() / (fit.h * 250.f)};
		const float heightRange = TheTacticalView->getMaxHeightAboveGround() - TheTacticalView->getMinHeightAboveGround();
		if (pan.x || pan.y)
			TheTacticalView->userScrollBy(&pan);
		if (heightRange > 0 && r.scale != 1)
			TheTacticalView->userZoom(-std::clamp(std::log2(r.scale), -.15f, .15f) * heightRange);
		return;
	}
	if (r.action == Action::None || !insidePicture(r.start, width, height))
		return;
	if (r.action == Action::Tap && interceptTap && interceptTap())
		return;
	auto *mouse = dynamic_cast<SDL3Mouse *>(TheMouse);
	if (!mouse)
		return;
	const bool selection = r.action == Action::SelectBox;
	const bool startedOnMap = insideTactical(id, r.start);
	const bool endedOnMap = insideTactical(id, r.position);
	if (startedOnMap != endedOnMap
		|| ((selection || r.action == Action::Context) && !endedOnMap))
		return;
	if (selection) {
		const auto region = selectionRegion(id, r.start, r.position);
		if (TheInGameUI->getGUICommand() || TheInGameUI->getPendingPlaceSourceObjectID() != INVALID_ID
			|| (region.hi.x - region.lo.x <= mouse->m_dragTolerance
				&& region.hi.y - region.lo.y <= mouse->m_dragTolerance))
			return;
	}
	const Point press = selection ? r.start : r.position;
	const Uint8 button = r.action == Action::Context ? SDL_BUTTON_RIGHT : SDL_BUTTON_LEFT;
	emitMotion(*mouse, id, event.timestamp, press, {}, false);
	emitButton(*mouse, id, event.timestamp, press, button, true);
	if (selection)
		emitMotion(*mouse, id, event.timestamp, r.position, difference(r.position, press), true);
	emitButton(*mouse, id, event.timestamp, r.position, button, false);
}
}
