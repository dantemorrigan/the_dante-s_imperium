#include "GameNetwork/DirectLobbyRoutes.h"
#include "GameNetwork/DirectIPv4.h"
#include "GameNetwork/DirectIPv4Route.h"
#include <cassert>

int main()
{
    using rts::network::acceptsDirectGuestPort;
    using rts::network::matchesDirectHost;
    using rts::network::matchesDirectRoom;
    using rts::network::parseDirectIPv4;
    using rts::network::shouldRetryDirectAccept;
    using rts::network::shouldRetryDirectDiscovery;
    static_assert(!shouldRetryDirectDiscovery(1499, 1000, 2000));
    static_assert(shouldRetryDirectDiscovery(1500, 1000, 2000));
    static_assert(!shouldRetryDirectDiscovery(2000, 1500, 2000));
    static_assert(!shouldRetryDirectDiscovery(2001, 1500, 2000));
    static_assert(shouldRetryDirectDiscovery(100, 0xfffffe70u, 400));
    static_assert(!shouldRetryDirectAccept(1499, 1000, 2));
    static_assert(shouldRetryDirectAccept(1500, 1000, 2));
    static_assert(!shouldRetryDirectAccept(1500, 1000, 0));
    static_assert(shouldRetryDirectAccept(100, 0xfffffe70u, 1));
    constexpr std::uint32_t publicHost = 0xcb007135; // 203.0.113.53
    rts::network::DirectLobbyRoutes<8> routes;
    const auto first = routes.joinId(publicHost, 41001, 1);
    assert(first == publicHost && routes.remember({first, publicHost, 41001}));
    const auto second = routes.joinId(publicHost, 41002, 1);
    assert(second && second != first && routes.remember({second, publicHost, 41002}));
    assert(routes.joinId(publicHost, 41002, 1) == second);
    assert(routes.identify(publicHost, 41003) == 0);
    assert(!routes.remember({first, publicHost, 41002}));
    assert(routes.remember({second, publicHost, 41003}));
    assert(routes.identify(publicHost, 41002) == 0);
    assert(routes.identify(publicHost, 41003) == second);
    assert(routes.byId(second).address == publicHost && routes.byId(first).port == 41001);
    routes.peers[0] = {};
    assert(routes.remember({first, publicHost, 41004}));
    assert(routes.identify(publicHost, 41001) == 0);
    assert(routes.identify(publicHost, 41003) == second);
    assert(!routes.joinId(publicHost, 0, 1));
    constexpr std::uint32_t advertisedHost = 0xc0a80303; // 192.168.3.3
    static_assert(matchesDirectHost(publicHost, 8086, publicHost, 8086));
    static_assert(!matchesDirectHost(publicHost, 8086, advertisedHost, 8086));
    static_assert(!matchesDirectHost(publicHost, 8086, publicHost, 8088));
    static_assert(!matchesDirectHost(0, 8086, 0, 8086));
    static_assert(matchesDirectRoom(advertisedHost, advertisedHost, true));
    static_assert(!matchesDirectRoom(advertisedHost, advertisedHost, false));
    static_assert(!matchesDirectRoom(advertisedHost, publicHost, true));
    static_assert(!matchesDirectRoom(0, 0, true));
    constexpr std::uint16_t translated = 49172;
    static_assert(acceptsDirectGuestPort(0, translated, true));
    static_assert(!acceptsDirectGuestPort(0, translated, false));
    static_assert(acceptsDirectGuestPort(translated, translated, false));
    static_assert(!acceptsDirectGuestPort(translated, 8086, false));
    static_assert(!acceptsDirectGuestPort(translated, 8086, true));
    static_assert(!acceptsDirectGuestPort(0, 0, true));
    using rts::network::prepareDirectDiscoverySource;
    constexpr std::uint32_t previousSource = 0xc0a80304;
    constexpr std::uint32_t vpnSource = 0x0a000002;
    unsigned binds = 0;
    auto bind = [&](std::uint32_t source) { ++binds; return source == vpnSource; };
    assert(!prepareDirectDiscoverySource(0, previousSource, true, bind) && binds == 0);
    assert(prepareDirectDiscoverySource(previousSource, previousSource, true, bind) && binds == 0);
    assert(prepareDirectDiscoverySource(vpnSource, previousSource, true, bind) && binds == 1);
    assert(prepareDirectDiscoverySource(vpnSource, vpnSource, false, bind) && binds == 2);
    assert(!prepareDirectDiscoverySource(previousSource, vpnSource, true, bind) && binds == 3);
#if !defined(_WIN32) && !defined(__EMSCRIPTEN__)
    assert(rts::network::directIPv4SourceFor(0x7f000001, 8086) == 0x7f000001);
    assert(rts::network::directIPv4SourceFor(0, 8086) == 0);
    assert(rts::network::directIPv4SourceFor(0x7f000001, 0) == 0);
#endif
    std::uint32_t ip = 0;
    assert(parseDirectIPv4("192.168.3.3", ip) && ip == 0xc0a80303);
    assert(parseDirectIPv4(" 203.0.113.53 (host) ", ip) && ip == 0xcb007135);
    assert(parseDirectIPv4("10.0.0.1", ip) && ip == 0x0a000001);
    assert(parseDirectIPv4("192.0.2.1(saved host)", ip) && ip == 0xc0000201);
    constexpr std::uint32_t savedAddress = 0xc000020a;
    for (auto saved : {"192.0.2.10:Old=20Room", "[192.0.2.10]", "(192.0.2.10)",
                       "192.0.2.10 (Old Room)", "192.0.2.10 [Old Room]"}) {
        assert(rts::network::parseSavedDirectIPv4(saved, ip) && ip == savedAddress);
        const auto firstJoin = rts::network::formatDirectIPv4(ip);
        assert(std::string_view(firstJoin.data()) == "192.0.2.10");
        assert(parseDirectIPv4(firstJoin.data(), ip) && ip == savedAddress);
        const auto repeatJoin = rts::network::formatDirectIPv4(ip);
        assert(repeatJoin == firstJoin);
    }
    assert(!rts::network::parseSavedDirectIPv4("[256.0.2.10]", ip) && ip == savedAddress);
    assert(!parseDirectIPv4("[192.0.2.10]:8086", ip) && ip == savedAddress);
    for (auto bad : {"", "1.2.3", "1.2.3.4.5", "1.2.3.-1", "256.0.0.1",
                      "0.0.0.0", "224.1.1.1", "255.255.255.255", "1.2.3.4:8086",
                      "1.2.3.4 xyz", "1.2.3.4 (host", "0012.34.56.78"}) {
        const auto previous = ip;
        assert(!parseDirectIPv4(bad, ip) && ip == previous);
    }
}
