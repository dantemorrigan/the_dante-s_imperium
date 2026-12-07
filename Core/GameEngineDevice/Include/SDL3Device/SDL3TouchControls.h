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

inline void cancel() { recognizer().cancel(); }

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

inline bool insidePicture(TouchGestures::Point p, int w, int h)
{
	if (!std::isfinite(p.x) || !std::isfinite(p.y) || p.x < 0 || p.y < 0 || p.x >= w || p.y >= h)
		return false;
	int x, y, viewportW, viewportH;
	if (!TheDisplay || !TheDisplay->getViewportRect(x, y, viewportW, viewportH) ||
		TheDisplay->getWidth() <= 0 || TheDisplay->getHeight() <= 0)
		return true;
	// Same aspect-fit in logical points as SDL3Mouse::scaleMouseCoordinates.
	const float aspect = float(TheDisplay->getWidth()) / float(TheDisplay->getHeight());
	const float fitW = std::min(float(w), h * aspect);
	const float fitH = std::min(float(h), w / aspect);
	return std::abs(p.x - w * .5f) < fitW * .5f && std::abs(p.y - h * .5f) < fitH * .5f;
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

inline void handle(SDL_Window *window, const SDL_TouchFingerEvent &event)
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
		if (visible)
			recognizer().begin(key, p, event.timestamp, insideTactical(id, p),
				std::max(4.0f, std::min(width, height) * .012f));
		return;
	}

	// Avoid truncating a selection into the HUD or an action from a black bar.
	const bool up = event.type == SDL_EVENT_FINGER_UP;
	const Result r = up ? recognizer().end(key, p, event.timestamp) : recognizer().motion(key, p);
	if (!visible)
		return;

	if (r.action == Action::Camera) {
		if (!cameraAllowed() || TheInGameUI->isSelecting())
			return;
		const float longEdge = float(std::max(width, height));
		const Coord2D pan{
			std::clamp(-r.pan.x * 450.f / longEdge, -6.f, 6.f),
			std::clamp(-r.pan.y * 450.f / longEdge, -6.f, 6.f)};
		const float heightRange = TheTacticalView->getMaxHeightAboveGround() - TheTacticalView->getMinHeightAboveGround();
		if (pan.x || pan.y)
			TheTacticalView->userScrollBy(&pan);
		if (heightRange > 0 && r.scale != 1)
			TheTacticalView->userZoom(-std::clamp(std::log2(r.scale), -.15f, .15f) * heightRange);
		return;
	}
	if (r.action == Action::None)
		return;
	auto *mouse = dynamic_cast<SDL3Mouse *>(TheMouse);
	if (!mouse)
		return;
	const bool selection = r.action == Action::SelectBox;
	if ((selection || r.action == Action::Context) && !insideTactical(id, r.position))
		return;
	const Point press = selection ? r.start : r.position;
	const Uint8 button = r.action == Action::Context ? SDL_BUTTON_RIGHT : SDL_BUTTON_LEFT;
	emitMotion(*mouse, id, event.timestamp, press, {}, false);
	emitButton(*mouse, id, event.timestamp, press, button, true);
	if (selection)
		emitMotion(*mouse, id, event.timestamp, r.position, difference(r.position, press), true);
	emitButton(*mouse, id, event.timestamp, r.position, button, false);
}
}
