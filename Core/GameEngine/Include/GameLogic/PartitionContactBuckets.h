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

#include <array>
#include <cstddef>
#include <cstdint>
#include <vector>

// This index only deduplicates unordered candidate pairs. The collision pass
// must still iterate the original linked list, NOT the bucket order.
template<class Node>
class PartitionContactBuckets
{
public:
    static std::uint32_t hashPair(std::uint32_t a, std::uint32_t b)
    {
        // All 32 bits of each ObjectID contribute; unsigned arithmetic avoids
        // the old signed left shift of high IDs in long matches.
        const std::uint32_t lo = a < b ? a : b;
        const std::uint32_t hi = a < b ? b : a;
        return lo * 0x9e3779b9u + hi;
    }

    Node*& bucket(std::uint32_t hash)
    {
        if (m_dense.empty())
            return m_base[hash % m_base.size()];
        return m_dense[hash % static_cast<std::uint32_t>(m_dense.size())];
    }

    void add(Node* node, Node* list)
    {
        ++m_count;
        // Dense cells can produce much more than 5,381 distinct pairs. Grow
        // only then; typical frames still avoid a heap allocation for buckets.
        const auto capacity = m_dense.empty() ? m_base.size() : m_dense.size();
        if (m_count > capacity * 2 && m_growth < GROWTH_SIZES.size())
        {
            const auto newCapacity = GROWTH_SIZES[m_growth++];
            m_dense.assign(newCapacity, nullptr);
            // Include the new node, already at the head of list. Stored hashes
            // mean nodes invalidated by an object removal needn't be dereferenced.
            for (Node* current = list; current; current = current->m_next)
            {
                Node*& head = m_dense[current->m_hashValue % newCapacity];
                current->m_nextHash = head;
                head = current;
            }
        }
        else
        {
            Node*& head = bucket(node->m_hashValue);
            node->m_nextHash = head;
            head = node;
        }
    }

private:
    static constexpr std::array<std::uint32_t, 4> GROWTH_SIZES{21523, 86093, 344399, 1377599};
    std::array<Node*, 5381> m_base{};
    std::vector<Node*> m_dense;
    std::size_t m_growth = 0;
    std::size_t m_count = 0;
};
