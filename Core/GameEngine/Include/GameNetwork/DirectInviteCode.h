#pragma once

#include <array>
#include <cstdint>
#include <string_view>

namespace rts::network {

namespace directInviteDetail {

inline constexpr std::string_view alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

constexpr bool validAddress(std::uint32_t address)
{
    // Match DirectIPv4's unicast syntax. Reachability is a separate host-side check.
    return (address >> 24) > 0 && (address >> 24) < 224;
}

constexpr bool whitespace(char c)
{
    return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f' || c == '\v';
}

// CRC-5 (polynomial x^5 + x^2 + 1), computed over 32 address bits, most significant first.
constexpr unsigned checksum(std::uint32_t address)
{
    unsigned remainder = 0;
    for (unsigned i = 0; i < 32; ++i) {
        const auto top = (remainder >> 4) ^ (address >> 31);
        remainder = (remainder << 1) & 31u;
        if (top)
            remainder ^= 5u;
        address <<= 1;
    }
    return remainder;
}

} // namespace directInviteDetail

// Seven Base32 address symbols (three high padding bits are zero), then one CRC symbol.
// The code is a reversible address, not a password. Ports remain those of Direct Connect.
constexpr std::array<char, 9> formatDirectInviteCode(std::uint32_t address)
{
    using namespace directInviteDetail;
    std::array<char, 9> code{};
    if (!validAddress(address))
        return code;

    for (unsigned i = 0; i < 7; ++i)
        code[i] = alphabet[(address >> (30u - 5u * i)) & 31u];
    code[7] = alphabet[checksum(address)];
    return code;
}

constexpr bool parseDirectInviteCode(std::string_view input, std::uint32_t& result)
{
    using namespace directInviteDetail;
    while (!input.empty() && whitespace(input.front()))
        input.remove_prefix(1);
    while (!input.empty() && whitespace(input.back()))
        input.remove_suffix(1);
    if (input.size() != 8)
        return false;

    std::uint32_t address = 0;
    for (unsigned i = 0; i < 8; ++i) {
        char c = input[i];
        if (c >= 'a' && c <= 'z')
            c = static_cast<char>(c - 'a' + 'A');
        const auto digit = alphabet.find(c);
        if (digit == std::string_view::npos || (i == 0 && digit > 3))
            return false;
        if (i == 7) {
            if (digit != checksum(address))
                return false;
        } else {
            address = (address << 5) | static_cast<std::uint32_t>(digit);
        }
    }

    if (!validAddress(address))
        return false;
    result = address;
    return true;
}

} // namespace rts::network
