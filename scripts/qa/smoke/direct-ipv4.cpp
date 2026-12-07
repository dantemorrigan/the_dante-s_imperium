#include "GameNetwork/DirectIPv4.h"
#include <cassert>

int main()
{
    using rts::network::parseDirectIPv4;
    std::uint32_t ip = 0;
    assert(parseDirectIPv4("192.168.3.3", ip) && ip == 0xc0a80303);
    assert(parseDirectIPv4(" 203.0.113.53 (host) ", ip) && ip == 0xcb007135);
    assert(parseDirectIPv4("10.0.0.1", ip) && ip == 0x0a000001);
    assert(parseDirectIPv4("192.0.2.1(saved host)", ip) && ip == 0xc0000201);
    for (auto bad : {"", "1.2.3", "1.2.3.4.5", "1.2.3.-1", "256.0.0.1",
                      "0.0.0.0", "224.1.1.1", "255.255.255.255", "1.2.3.4:8086",
                      "1.2.3.4 xyz", "1.2.3.4 (host", "0012.34.56.78"}) {
        const auto previous = ip;
        assert(!parseDirectIPv4(bad, ip) && ip == previous);
    }
}
