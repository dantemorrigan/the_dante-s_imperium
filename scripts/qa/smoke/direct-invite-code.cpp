#include "GameNetwork/DirectInviteCode.h"

#include <cassert>
#include <string>
#include <utility>

int main()
{
    using rts::network::formatDirectInviteCode;
    using rts::network::parseDirectInviteCode;
    constexpr std::uint32_t host = 0xcb007135; // RFC 5737 documentation address.
    constexpr auto encoded = formatDirectInviteCode(host);
    static_assert(encoded[8] == '\0');
    static_assert(std::string_view(encoded.data()) == "35G0W9NW");
    static_assert(formatDirectInviteCode(0)[0] == '\0');
    static_assert(formatDirectInviteCode(0xe0000000u)[0] == '\0');

    constexpr std::string_view alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
    std::uint32_t decoded = 0;
    for (auto ip : {0x01000000u, 0x7fffffffu, 0x80000000u, host, 0xdfffffffu}) {
        auto code = formatDirectInviteCode(ip);
        assert(parseDirectInviteCode(code.data(), decoded) && decoded == ip);
        for (auto& c : code) {
            if (c >= 'A' && c <= 'Z')
                c = static_cast<char>(c - 'A' + 'a');
        }
        assert(parseDirectInviteCode(" \t" + std::string(code.data()) + "\r\n", decoded) && decoded == ip);

        const auto canonical = formatDirectInviteCode(ip);
        for (unsigned i = 0; i < 8; ++i) {
            for (char c : alphabet) {
                if (c == canonical[i])
                    continue;
                auto typo = canonical;
                typo[i] = c;
                assert(!parseDirectInviteCode(typo.data(), decoded) && decoded == ip);
            }
            if (i < 7 && canonical[i] != canonical[i + 1]) {
                auto typo = canonical;
                std::swap(typo[i], typo[i + 1]);
                assert(!parseDirectInviteCode(typo.data(), decoded) && decoded == ip);
            }
        }
    }
    for (const auto invalid : {"", "35G0W9N", "35G0W9NW7", "35G0 W9NW", "35G0W9NU",
                               "00000000", "45G0W9NW", "255.255.255.255"}) {
        const auto previous = decoded;
        assert(!parseDirectInviteCode(invalid, decoded) && decoded == previous);
    }
    // A repeatable spread of address bits across all accepted first octets.
    std::uint32_t value = 0x41b3602u;
    for (unsigned i = 0; i < 10000; ++i) {
        value = value * 1664525u + 1013904223u;
        const auto ip = ((1u + (value >> 24) % 223u) << 24) | (value & 0x00ffffffu);
        assert(parseDirectInviteCode(formatDirectInviteCode(ip).data(), decoded) && decoded == ip);
    }
}
