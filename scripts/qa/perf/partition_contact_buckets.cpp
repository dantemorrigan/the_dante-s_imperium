// Standalone differential test and timings, using synthetic IDs (no game data).
// c++ -O2 -std=c++17 -ICore/GameEngine/Include scripts/qa/perf/partition_contact_buckets.cpp -o /tmp/contact-buckets
#include "GameLogic/PartitionContactBuckets.h"

#include <algorithm>
#include <cassert>
#include <chrono>
#include <cstdio>
#include <utility>
#include <vector>

using Id = std::uint32_t;
using Pair = std::pair<Id, Id>;
struct Node
{
    Node* m_next = nullptr;
    Node* m_nextHash = nullptr;
    std::uint32_t m_hashValue = 0;
    Pair pair;
};

struct LegacyBuckets
{
    static Id hashPair(Id a, Id b) { return (std::min(a,b) << 16) + std::max(a,b); }
    Node*& bucket(Id hash) { return entries[hash % entries.size()]; }
    void add(Node* node, Node*)
    {
        Node*& head = bucket(node->m_hashValue);
        node->m_nextHash = head;
        head = node;
    }
    std::array<Node*, 5381> entries{};
};

template<class Buckets>
std::vector<Pair> run(const std::vector<Pair>& candidates, std::size_t invalidateAt, long long& micros)
{
    const auto begin = std::chrono::steady_clock::now();
    Buckets index;
    std::vector<Node> storage;
    storage.reserve(candidates.size());
    Node* list = nullptr;
    for (std::size_t i = 0; i < candidates.size(); ++i)
    {
        if (i == invalidateAt)
        {
            // Same object-removal model as the engine: clear matching pair data
            // without unlinking or recomputing the hash.
            for (Node* n = list; n; n = n->m_next)
                if (n->pair.first == candidates[0].first || n->pair.second == candidates[0].first)
                    n->pair = {0,0};
        }
        const auto& pair = candidates[i];
        auto hash = index.hashPair(pair.first, pair.second);
        Node* hit = index.bucket(hash);
        while (hit && hit->pair != pair && hit->pair != Pair{pair.second, pair.first})
            hit = hit->m_nextHash;
        if (!hit)
        {
            storage.push_back({list, nullptr, hash, pair});
            list = &storage.back();
            index.add(list, list);
        }
    }
    auto elapsed = std::chrono::steady_clock::now() - begin;
    micros = std::chrono::duration_cast<std::chrono::microseconds>(elapsed).count();
    std::vector<Pair> result;
    for (Node* node = list; node; node = node->m_next)
        if (node->pair.first != 0)
            result.push_back(node->pair);
    return result;
}

int main()
{
    for (unsigned group : {8u, 32u, 128u, 256u})
    {
        std::vector<Pair> candidates;
        constexpr Id high = 0xfffe0000u;
        for (Id start = 0; start < 1024; start += group)
            for (Id i = start; i < start + group; ++i)
                for (Id j = i + 1; j < start + group; ++j)
                {
                    const Pair direct{high+i, high+j};
                    candidates.push_back(direct);
                    candidates.push_back({direct.second, direct.first});
                    candidates.push_back(direct);
                }
        const auto invalidation = group >= 32 ? candidates.size()/3 : candidates.size();
        long long oldMicros = 0, newMicros = 0;
        auto old = run<LegacyBuckets>(candidates, invalidation, oldMicros);
        auto current = run<PartitionContactBuckets<Node>>(candidates, invalidation, newMicros);
        assert(current == old);
        std::printf("group %u, %zu candidates, %zu live pairs, old %lld us, new %lld us\n",
            group, candidates.size(), current.size(), oldMicros, newMicros);
    }
}
