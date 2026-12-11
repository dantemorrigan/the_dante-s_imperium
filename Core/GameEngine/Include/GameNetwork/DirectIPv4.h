#pragma once

#include <array>
#include <cstdint>
#include <cstdio>
#include <string_view>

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

constexpr bool shouldRetryDirectDiscovery(std::uint32_t now, std::uint32_t lastProbe, std::uint32_t expires)
{
    const auto remaining = expires - now;
    return remaining != 0 && remaining < 0x80000000u && now - lastProbe >= 500;
}

// Keep discovery on the IPv4 source selected by the operating system.
// In particular, never fall back to another adapter to get around a VPN.
template<typename Bind>
bool prepareDirectDiscoverySource(std::uint32_t routed, std::uint32_t current,
    bool alreadyDirect, Bind bind)
{
    return routed != 0 && ((alreadyDirect && routed == current) || bind(routed));
}

// GeneralsX @bugfix Gemini 09/12/2026 Bounded retry helper for unacknowledged Direct Connect lobby Accept packets.
constexpr bool shouldRetryDirectAccept(std::uint32_t now, std::uint32_t lastSent, std::uint8_t retriesLeft)
{
    return retriesLeft > 0 && now - lastSent >= 500;
}

constexpr bool matchesDirectHost(std::uint32_t expectedAddress, std::uint16_t expectedPort,
    std::uint32_t senderAddress, std::uint16_t senderPort)
{
    return expectedAddress != 0 && expectedPort != 0
        && senderAddress == expectedAddress && senderPort == expectedPort;
}

constexpr bool acceptsDirectGuestPort(std::uint16_t remembered, std::uint16_t sender,
    bool isHandshake)
{
    return sender != 0 && (remembered != 0 ? sender == remembered : isHandshake);
}

constexpr bool matchesDirectRoom(std::uint32_t advertisedHost, std::uint32_t replyGameIP,
    bool roomNameMatches)
{
    return advertisedHost != 0 && replyGameIP == advertisedHost && roomNameMatches;
}

constexpr bool parseDirectIPv4(std::string_view input, std::uint32_t& result)
{
    while (!input.empty() && (input.front() == ' ' || input.front() == '\t'))
        input.remove_prefix(1);
    while (!input.empty() && (input.back() == ' ' || input.back() == '\t'))
        input.remove_suffix(1);

    // GeneralsX @bugfix Codex 07/12/2026 Read addresses from older decorated entries.
    if (const auto decoration = input.find_first_of("(["); decoration != std::string_view::npos) {
        const char closing = input[decoration] == '(' ? ')' : ']';
        if (input.back() != closing)
            return false;
        if (decoration == 0) {
            input.remove_prefix(1);
            input.remove_suffix(1);
        } else {
            input = input.substr(0, decoration);
            while (!input.empty() && (input.back() == ' ' || input.back() == '\t'))
                input.remove_suffix(1);
        }
    }

    std::uint32_t address = 0;
    for (unsigned part = 0; part < 4; ++part) {
        unsigned value = 0;
        unsigned digits = 0;
        while (!input.empty() && input.front() >= '0' && input.front() <= '9') {
            if (++digits > 3)
                return false;
            value = value * 10 + unsigned(input.front() - '0');
            input.remove_prefix(1);
        }
        // Reject unspecified and multicast/reserved destinations.
        if (digits == 0 || value > 255 || (part == 0 && (value == 0 || value >= 224)))
            return false;
        address = (address << 8) | value;
        if (part != 3) {
            if (input.empty() || input.front() != '.')
                return false;
            input.remove_prefix(1);
        }
    }

    if (!input.empty())
        return false;
    result = address;
    return true;
}

// Old preferences also used "address:quoted player name".
constexpr bool parseSavedDirectIPv4(std::string_view input, std::uint32_t& result)
{
    if (parseDirectIPv4(input, result))
        return true;
    const auto separator = input.find(':');
    return separator != std::string_view::npos && parseDirectIPv4(input.substr(0, separator), result);
}

inline std::array<char, 16> formatDirectIPv4(std::uint32_t address)
{
    std::array<char, 16> text{};
    std::snprintf(text.data(), text.size(), "%u.%u.%u.%u",
        unsigned(address >> 24), unsigned((address >> 16) & 255),
        unsigned((address >> 8) & 255), unsigned(address & 255));
    return text;
}

} // namespace rts::network
