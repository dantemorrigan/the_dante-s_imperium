/*
**	Command & Conquer Generals Zero Hour(tm)
**	Copyright 2025 Electronic Arts Inc.
**
**	This program is free software: you can redistribute it and/or modify
**	it under the terms of the GNU General Public License as published by
**	the Free Software Foundation, either version 3 of the License, or
**	(at your option) any later version.
**
**	This program is distributed in the hope that it will be useful,
**	but WITHOUT ANY WARRANTY; without even the implied warranty of
**	MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
**	GNU General Public License for more details.
**
**	You should have received a copy of the GNU General Public License
**	along with this program.  If not, see <http://www.gnu.org/licenses/>.
*/

// GeneralsX @feature Antigravity 09/12/2026 Desktop-only singleplayer/skirmish cheat menu (F8).
#pragma once

#include "Lib/BaseType.h"

namespace ImperiumCheatMenu
{
#if !defined(__ANDROID__) && !defined(__EMSCRIPTEN__)
	Bool isAllowed();
	Bool isOpen();
	void open();
	void close();
	void toggle();
	void destroy();
#else
	inline Bool isAllowed() { return FALSE; }
	inline Bool isOpen() { return FALSE; }
	inline void open() {}
	inline void close() {}
	inline void toggle() {}
	inline void destroy() {}
#endif
}
