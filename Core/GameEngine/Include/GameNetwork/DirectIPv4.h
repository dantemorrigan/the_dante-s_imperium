#pragma once

#include <cstdint>
#include <string_view>

namespace rts::network {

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

    // Saved entries are displayed as "address (player name)".
    if (const auto label = input.find('('); label != std::string_view::npos) {
        if (input.back() != ')')
            return false;
        input = input.substr(0, label);
        while (!input.empty() && input.back() == ' ')
            input.remove_suffix(1);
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

} // namespace rts::network
