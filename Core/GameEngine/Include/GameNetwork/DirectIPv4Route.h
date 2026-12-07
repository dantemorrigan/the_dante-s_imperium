// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#if !defined(_WIN32) && !defined(__EMSCRIPTEN__)
#include <arpa/inet.h>
#include <sys/socket.h>
#include <unistd.h>
#include <cstdint>

namespace rts::network {

// This unbound datagram socket asks the kernel which local IPv4 it would
// use without sending a datagram, opening an inbound port, or changing routes.
inline std::uint32_t directIPv4SourceFor(std::uint32_t host, std::uint16_t port)
{
	if (!host || !port)
		return 0;
	const int fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
	if (fd < 0)
		return 0;
	sockaddr_in peer{};
	peer.sin_family = AF_INET;
	peer.sin_addr.s_addr = htonl(host);
	peer.sin_port = htons(port);
	sockaddr_in self{};
	socklen_t size = sizeof self;
	const bool ok = connect(fd, reinterpret_cast<const sockaddr*>(&peer), sizeof peer) == 0
		&& getsockname(fd, reinterpret_cast<sockaddr*>(&self), &size) == 0
		&& self.sin_family == AF_INET;
	close(fd);
	return ok ? ntohl(self.sin_addr.s_addr) : 0;
}

} // namespace rts::network
#endif
