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

#include "PreRTS.h"
#include "GameLogic/Pathfinder/PathfindCell.h"
#include "GameLogic/Pathfinder/PathfindCellList.h"
#include "GameLogic/Pathfinder/PathfindConstants.h"

namespace {
inline Bool heapLess(const PathfindCell* a, const PathfindCell* b)
{
	const UnsignedShort costA = a->getTotalCost();
	const UnsignedShort costB = b->getTotalCost();
	if (costA != costB)
		return costA < costB;
	return a->getOpenSeq() < b->getOpenSeq();
}
} // namespace

#if RETAIL_COMPATIBLE_PATHFINDING
void PathfindCellList::reset(PathfindCell* newHead)
{
	m_heap.clear();
	m_nextSeq = 0;
	m_head = newHead;
	m_tail = newHead;
	if (newHead && newHead->m_info)
	{
		newHead->m_info->m_heapIndex = 0;
		newHead->m_info->m_openSeq = m_nextSeq++;
		m_heap.push_back(newHead);
	}
}
#else
void PathfindCellList::reset()
{
	m_heap.clear();
	m_nextSeq = 0;
	m_head = nullptr;
	m_tail = nullptr;
}
#endif

void PathfindCellList::heapSiftUp(std::size_t idx)
{
	PathfindCell* cell = m_heap[idx];
	while (idx > 0)
	{
		const std::size_t parent = (idx - 1) >> 1;
		PathfindCell* parentCell = m_heap[parent];
		if (!heapLess(cell, parentCell))
			break;
		m_heap[idx] = parentCell;
		parentCell->m_info->m_heapIndex = static_cast<Int>(idx);
		idx = parent;
	}
	m_heap[idx] = cell;
	cell->m_info->m_heapIndex = static_cast<Int>(idx);
}

void PathfindCellList::heapSiftDown(std::size_t idx)
{
	const std::size_t size = m_heap.size();
	PathfindCell* cell = m_heap[idx];
	for (;;)
	{
		std::size_t left = (idx << 1) + 1;
		if (left >= size)
			break;
		std::size_t smallest = left;
		const std::size_t right = left + 1;
		if (right < size && heapLess(m_heap[right], m_heap[left]))
			smallest = right;
		if (!heapLess(m_heap[smallest], cell))
			break;
		m_heap[idx] = m_heap[smallest];
		m_heap[idx]->m_info->m_heapIndex = static_cast<Int>(idx);
		idx = smallest;
	}
	m_heap[idx] = cell;
	cell->m_info->m_heapIndex = static_cast<Int>(idx);
}

void PathfindCellList::heapPush(PathfindCell* cell)
{
	if (m_heap.empty())
		m_heap.reserve(512);
	const std::size_t idx = m_heap.size();
	cell->m_info->m_openSeq = m_nextSeq++;
	cell->m_info->m_heapIndex = static_cast<Int>(idx);
	m_heap.push_back(cell);
	heapSiftUp(idx);
	m_head = m_heap[0];
	m_tail = m_heap.back();
}

void PathfindCellList::heapRemove(PathfindCell* cell)
{
	const Int rawIdx = cell->m_info->m_heapIndex;
	if (rawIdx < 0 || static_cast<std::size_t>(rawIdx) >= m_heap.size() || m_heap[static_cast<std::size_t>(rawIdx)] != cell)
	{
		m_head = m_heap.empty() ? nullptr : m_heap[0];
		return;
	}
	const std::size_t idx = static_cast<std::size_t>(rawIdx);
	cell->m_info->m_heapIndex = -1;
	const std::size_t last = m_heap.size() - 1;
	if (idx != last)
	{
		PathfindCell* moved = m_heap[last];
		m_heap[idx] = moved;
		moved->m_info->m_heapIndex = static_cast<Int>(idx);
		m_heap.pop_back();
		if (idx > 0 && heapLess(moved, m_heap[(idx - 1) >> 1]))
			heapSiftUp(idx);
		else
			heapSiftDown(idx);
	}
	else
	{
		m_heap.pop_back();
	}
	m_head = m_heap.empty() ? nullptr : m_heap[0];
	m_tail = m_heap.empty() ? nullptr : m_heap.back();
}

Int PathfindCellList::heapReleaseAll()
{
	const Int count = static_cast<Int>(m_heap.size());
	for (PathfindCell* cur : m_heap)
	{
		if (cur && cur->m_info)
		{
			cur->m_info->m_nextOpen = nullptr;
			cur->m_info->m_prevOpen = nullptr;
			cur->m_info->m_heapIndex = -1;
			cur->m_info->m_open = FALSE;
			cur->releaseInfo();
		}
	}
	m_heap.clear();
	m_nextSeq = 0;
	m_head = nullptr;
	m_tail = nullptr;
	return count;
}

Bool PathfindCellList::canReverseSort(PathfindCell& currentCell) const
{
	if (m_head && m_tail)
		return m_head->getTotalCostDifference(currentCell) > m_tail->getTotalCostDifference(currentCell);

	return false;
}
