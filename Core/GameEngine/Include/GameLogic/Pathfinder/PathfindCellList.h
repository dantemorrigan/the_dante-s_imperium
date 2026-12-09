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

#pragma once

#include <vector>

class PathfindCell;

// TheSuperHackers @info The PathfindCellList class acts as a new management class for the pathfindcell open and closed lists
class PathfindCellList
{
	friend class PathfindCell;

public:
	PathfindCellList() : m_head(nullptr), m_tail(nullptr), m_nextSeq(0) {}

#if RETAIL_COMPATIBLE_PATHFINDING
	void reset(PathfindCell* newHead = nullptr);
#else
	void reset();
#endif

	PathfindCell* getHead() const { return m_head; }

	Bool empty() const { return m_head == nullptr; }

	Bool canReverseSort(PathfindCell& currentCell) const;

private:
	// GeneralsX @performance Antigravity 09/12/2026 Indexed binary min-heap with FIFO tie-breaking for O(log N) A* open list.
	void heapPush(PathfindCell* cell);
	void heapRemove(PathfindCell* cell);
	Int heapReleaseAll();
	void heapSiftUp(std::size_t idx);
	void heapSiftDown(std::size_t idx);

	PathfindCell* m_head;
	PathfindCell* m_tail;
	std::vector<PathfindCell*> m_heap;
	UnsignedInt m_nextSeq;
};
