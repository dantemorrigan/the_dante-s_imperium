// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <array>
#include <cstddef>
#include <cstdint>

namespace rts::network {

// GeneralsX @bugfix Codex 11/12/2026 Keep legacy lobby IDs separate from UDP routes.
struct DirectLobbyPeer
{
    std::uint32_t id = 0;
    std::uint32_t address = 0;
    std::uint16_t port = 0;
};

template<std::size_t N>
struct DirectLobbyRoutes
{
    std::array<DirectLobbyPeer, N> peers{};

    DirectLobbyPeer byId(std::uint32_t id) const
    {
        for (const auto& peer : peers)
            if (peer.id == id)
                return peer;
        return {};
    }

    std::uint32_t identify(std::uint32_t ip, std::uint16_t port) const
    {
        for (const auto& peer : peers)
            if (peer.address == ip && peer.port == port)
                return peer.id;
        return 0;
    }

    // Only the host allocates IDs. Preserve the observed IP when unique.
    // Reserved IDs survive slot moves and never become UDP destinations.
    std::uint32_t joinId(std::uint32_t ip, std::uint16_t port, std::uint32_t host) const
    {
        if (!ip || !port)
            return 0;
        if (const auto known = identify(ip, port))
            return known;
        if (ip != host && !byId(ip).id)
            return ip;
        for (std::uint32_t i = 1; i <= N + 1; ++i)
        {
            const auto candidate = 0xf0000000u + i;
            if (candidate != host && !byId(candidate).id)
                return candidate;
        }
        return 0;
    }

    bool remember(DirectLobbyPeer route)
    {
        const auto owner = identify(route.address, route.port);
        if (!route.id || !route.address || !route.port || (owner && owner != route.id))
            return false;
        const auto previous = byId(route.id);
        if (previous.id && previous.address != route.address)
            return false;
        for (auto& peer : peers)
            if (peer.id == previous.id)
            {
                peer = route;
                return true;
            }
        return false;
    }
};

} // namespace rts::network
