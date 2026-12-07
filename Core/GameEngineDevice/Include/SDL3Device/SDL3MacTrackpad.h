// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <SDL3/SDL.h>

#if defined(SDL_PLATFORM_MACOS) && SDL_VERSION_ATLEAST(3, 4, 0)
#include "GameClient/GameWindow.h"
#include "GameClient/GameWindowManager.h"
#include "GameClient/InGameUI.h"
#include "GameClient/Mouse.h"
#include "GameClient/Shell.h"
#include "GameClient/View.h"
#include "GameLogic/GameLogic.h"
#include "SDL3Device/MacTrackpadCamera.h"

namespace SDL3MacTrackpad
{
inline bool canMoveCamera(SDL_Window *window, SDL_WindowID eventWindow)
{
    // SDL's Cocoa pinch events can have no window ID. Require focus even then.
    if (!window || (eventWindow && eventWindow != SDL_GetWindowID(window)) ||
        SDL_GetKeyboardFocus() != window || SDL_GetMouseFocus() != window ||
        SDL_GetMouseState(nullptr, nullptr) != 0 ||
        !TheGameLogic || !TheGameLogic->isInGame() || TheGameLogic->isLoadingMap() ||
        !TheTacticalView || !TheMouse || !TheInGameUI || !TheInGameUI->getInputEnabled() ||
        TheInGameUI->isSelecting() || (TheShell && TheShell->isShellActive()))
        return false;

    if (TheWindowManager)
    {
        GameWindow *focus = TheWindowManager->winGetFocus();
        if (TheWindowManager->winGetCapture() || TheWindowManager->winGetGrabWindow() ||
            (focus && BitIsSet(focus->winGetStyle(), GWS_ENTRY_FIELD)))
            return false;
    }

    // MouseIO already uses the same internal coordinates as the tactical view.
    const ICoord2D &mouse = TheMouse->getMouseStatus()->pos;
    Int x = 0, y = 0;
    TheTacticalView->getOrigin(&x, &y);
    return mouse.x >= x && mouse.y >= y &&
        mouse.x < x + TheTacticalView->getWidth() &&
        mouse.y < y + TheTacticalView->getHeight();
}

inline void pinch(SDL_Window *window, const SDL_PinchFingerEvent &event)
{
    if (!canMoveCamera(window, event.windowID))
        return;
    const float range = TheTacticalView->getMaxHeightAboveGround() -
        TheTacticalView->getMinHeightAboveGround();
    const float delta = MacTrackpadCamera::pinchHeightDelta(event.scale, range);
    if (delta != 0.0f)
        TheTacticalView->userZoom(delta);
}

inline bool panWithModifier(SDL_Window *window, const SDL_MouseWheelEvent &event)
{
    // SDL wheel events do not identify a trackpad. Keep unmodified wheel
    // behavior intact for an external mouse; Option explicitly selects pan.
    if ((SDL_GetModState() & SDL_KMOD_ALT) == 0 || !canMoveCamera(window, event.windowID))
        return false;

    const float sign = event.direction == SDL_MOUSEWHEEL_FLIPPED ? -1.0f : 1.0f;
    const Coord2D delta = {
        MacTrackpadCamera::panAxis(event.x, sign),
        MacTrackpadCamera::panAxis(event.y, -sign)
    };
    if (delta.x != 0.0f || delta.y != 0.0f)
        TheTacticalView->userScrollBy(&delta);
    return true;
}
}
#endif
