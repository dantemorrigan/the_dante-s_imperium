// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include "SDL3Device/TouchGestures.h"

#include "Common/AndroidMatchTrace.h"
#include "Common/GameUtility.h"
#include "Common/Radar.h"
#include "GameClient/Display.h"
#include "GameClient/GUICallbacks.h"
#include "GameClient/GameWindow.h"
#include "GameClient/GameWindowManager.h"
#include "GameClient/InGameUI.h"
#include "GameClient/View.h"
#include "GameLogic/GameLogic.h"
#include "SDL3Device/GameClient/SDL3Mouse.h"
#include "W3DDevice/GameClient/W3DView.h"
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

inline bool inMatch()
{
	return TheGameLogic && TheGameLogic->isInGame() && !TheGameLogic->isInShellGame() &&
		!TheGameLogic->isLoadingMap() && !TheGameLogic->isLoadingSave();
}

inline const char *cameraBlocked(SDL_Window *window)
{
	if (!inMatch() || !TheTacticalView || !TheInGameUI)
		return "not-in-match";
	if (!TheInGameUI->getInputEnabled() || TheInGameUI->isQuitMenuVisible())
		return "game-input-disabled";
	if (SDL_ScreenKeyboardShown(window))
		return "screen-keyboard";
	if (TheWindowManager && (TheWindowManager->hasModalWindow() || TheWindowManager->winGetCapture()
		|| TheWindowManager->winGetGrabWindow()))
		return "window-capture";
	return nullptr;
}

inline bool windowClaimsPointer(TouchGestures::Point pos, const SDL_WindowID id)
{
	if (!TheWindowManager)
		return false;
	int x = 0, y = 0;
	SDL3Mouse::scaleMouseCoordinates(pos.x, pos.y, id, x, y);
	auto *overlay = TheWindowManager->getWindowUnderCursor(x, y);
	if (!overlay || BitIsSet(overlay->winGetStatus(), WIN_STATUS_NO_INPUT))
		return false;
	const auto defaultInput = TheWindowManager->getDefaultInput();
	for (; overlay; overlay = overlay->winGetParent()) {
		const auto callback = overlay->winGetInputFunc();
		// ControlBarInput is an intentionally passive full-screen parent.
		// Real gadget handlers and the radar still own the gesture.
		if (!BitIsSet(overlay->winGetStatus(), WIN_STATUS_NO_INPUT) && callback
			&& callback != defaultInput && callback != ControlBarInput)
			return true;
	}
	return false;
}

inline const char *tacticalBlocked(SDL_Window *window, SDL_WindowID id, TouchGestures::Point pos)
{
	if (const auto *reason = cameraBlocked(window))
		return reason;
	Int x = 0, y = 0;
	TheTacticalView->getOrigin(&x, &y);
	int gameX = 0, gameY = 0;
	SDL3Mouse::scaleMouseCoordinates(pos.x, pos.y, id, gameX, gameY);
	if (gameX < x || gameY < y || gameX >= x + TheTacticalView->getWidth()
		|| gameY >= y + TheTacticalView->getHeight())
		return "outside-tactical-view";
	return windowClaimsPointer(pos, id) ? "interactive-hud" : nullptr;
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

inline bool radarPoint(SDL_WindowID id, TouchGestures::Point pos, Coord3D &world)
{
	if (!TheWindowManager || !TheRadar || !rts::localPlayerHasRadar())
		return false;
	int x = 0, y = 0;
	SDL3Mouse::scaleMouseCoordinates(pos.x, pos.y, id, x, y);
	for (auto *window = TheWindowManager->getWindowUnderCursor(x, y); window;
		window = window->winGetParent()) {
		if (!TheRadar->isRadarWindow(window))
			continue;
		int left = 0, top = 0;
		window->winGetScreenPosition(&left, &top);
		const ICoord2D local{x - left, y - top};
		ICoord2D radar{};
		return TheRadar->localPixelToRadar(&local, &radar) && TheRadar->radarToWorld(&radar, &world);
	}
	return false;
}

inline bool panCamera(SDL_WindowID id, const TouchGestures::Result &gesture, const SDL_FRect &fit)
{
	using namespace TouchGestures;
	auto *view = dynamic_cast<W3DView *>(TheTacticalView);
	if (!view || !TheDisplay || (!gesture.pan.x && !gesture.pan.y))
		return false;

	Int originX = 0, originY = 0;
	view->getOrigin(&originX, &originY);
	const Int width = view->getWidth(), height = view->getHeight();
	if (width < 2 || height < 2)
		return false;
	const auto screen = [&](Point p) {
		int x = 0, y = 0;
		SDL3Mouse::scaleMouseCoordinates(p.x, p.y, id, x, y);
		return ICoord2D{std::clamp(x, originX, originX + width - 1),
			std::clamp(y, originY, originY + height - 1)};
	};
	auto previous = screen(difference(gesture.position, gesture.pan));
	auto current = screen(gesture.position);
	if (previous.x == current.x && previous.y == current.y)
		return false;

	Coord3D previousWorld{}, currentWorld{};
	const auto project = [&](const ICoord2D &from, const ICoord2D &to) {
		const float z = view->getPosition().z;
		return view->screenToWorldAtZ(&from, &previousWorld, z) == PlaneClass::INSIDE_SEGMENT &&
			view->screenToWorldAtZ(&to, &currentWorld, z) == PlaneClass::INSIDE_SEGMENT;
	};
	if (!project(previous, current)) {
		// When the sampled ray is above the horizon, use the same screen
		// displacement at the center of the view instead.
		const ICoord2D center{originX + width / 2, originY + height / 2};
		const ICoord2D shifted{std::clamp(center.x + current.x - previous.x, originX, originX + width - 1),
			std::clamp(center.y + current.y - previous.y, originY, originY + height - 1)};
		if (!project(center, shifted)) {
			const auto d = cameraScrollDelta(gesture.pan, fit.w, fit.h,
				TheDisplay->getWidth(), TheDisplay->getHeight());
			const Coord2D scroll{d.x, d.y};
			return (d.x || d.y) && view->userScrollBy(&scroll);
		}
	}

	const float maxStep = std::max(32.f, 2.f * view->getHeightAboveGround()) *
		std::clamp(std::hypot(gesture.pan.x / fit.w, gesture.pan.y / fit.h), .02f, 1.f);
	const auto delta = groundPanDelta({previousWorld.x, previousWorld.y}, {currentWorld.x, currentWorld.y}, maxStep);
	if (!delta.x && !delta.y)
		return false;
	return view->userPanByWorld({delta.x, delta.y});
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
	const Point p{event.x * (width - 1), event.y * (height - 1)};
	const bool visible = insidePicture(p, width, height);
	if (event.type == SDL_EVENT_FINGER_DOWN) {
		clearPreview();
		// Track even contacts that start on a letterbox bar so they can never
		// promote an existing tactical gesture into a fresh tap.
		const auto *blocked = visible ? tacticalBlocked(window, id, p) : "outside-picture";
		Coord3D radarWorld{};
		// A normal finger tap or drag on the minimap moves the camera,
		// even with units selected. Preserve explicitly armed GUI commands.
		const bool radar = visible && !cameraBlocked(window)
			&& !TheInGameUI->getGUICommand() && radarPoint(id, p, radarWorld);
		recognizer().begin(key, p, event.timestamp, !blocked,
			dragSlop(std::min(width, height), !blocked || radar), radar);
#if defined(__ANDROID__)
		static unsigned samples = 0;
		if (inMatch() && samples < 12) {
			++samples;
			traceAndroidMatch("touch: down %s (surface %dx%d)", radar ? "minimap" : (blocked ? blocked : "on-map"), width, height);
		}
#endif
		// A short tap still activates on release. Show the real widget hover
		// immediately, without queueing a premature click.
		if (visible && blocked && !radar && windowClaimsPointer(p, id))
			if (auto *mouse = dynamic_cast<SDL3Mouse *>(TheMouse))
				emitMotion(*mouse, id, event.timestamp, p, {}, false);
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

	if (r.action == Action::Radar) {
		Coord3D world{};
		if (!cameraBlocked(window) && !TheInGameUI->getGUICommand() && radarPoint(id, r.position, world))
			TheTacticalView->userLookAt(&world);
		return; // never emit a unit command from this gesture
	}

	if (r.action == Action::PreviewBox) {
		if (!tacticalBlocked(window, id, r.start) && !tacticalBlocked(window, id, r.position)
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
		if (cameraBlocked(window))
			return;
		const auto fit = pictureRect(width, height);
		const float heightRange = TheTacticalView->getMaxHeightAboveGround() - TheTacticalView->getMinHeightAboveGround();
		const bool panned = panCamera(id, r, fit);
#if defined(__ANDROID__)
		static unsigned samples = 0;
		if ((r.pan.x || r.pan.y) && samples < 12) {
			++samples;
			traceAndroidMatch("touch: pan %s (delta %.1f,%.1f)", panned ? "applied" : "not-applied", r.pan.x, r.pan.y);
		}
#else
		(void)panned;
#endif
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
	const bool startedOnMap = !tacticalBlocked(window, id, r.start);
	const bool endedOnMap = !tacticalBlocked(window, id, r.position);
	const bool guiTap = r.action == Action::Tap && !startedOnMap;
	if ((!guiTap && startedOnMap != endedOnMap)
		|| ((selection || r.action == Action::Context) && !endedOnMap))
		return;
	if (selection) {
		const auto region = selectionRegion(id, r.start, r.position);
		if (TheInGameUI->getGUICommand() || TheInGameUI->getPendingPlaceSourceObjectID() != INVALID_ID
			|| (region.hi.x - region.lo.x <= mouse->m_dragTolerance
				&& region.hi.y - region.lo.y <= mouse->m_dragTolerance))
			return;
	}
	const Point press = (selection || guiTap) ? r.start : r.position;
	const Uint8 button = r.action == Action::Context ? SDL_BUTTON_RIGHT : SDL_BUTTON_LEFT;
	emitMotion(*mouse, id, event.timestamp, press, {}, false);
	emitButton(*mouse, id, event.timestamp, press, button, true);
	if (selection)
		emitMotion(*mouse, id, event.timestamp, r.position, difference(r.position, press), true);
	emitButton(*mouse, id, event.timestamp, guiTap ? press : r.position, button, false);
}
}
