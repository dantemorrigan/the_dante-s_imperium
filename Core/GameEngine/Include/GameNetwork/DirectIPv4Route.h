// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#if !defined(__EMSCRIPTEN__)
#if defined(_WIN32)
#include <winsock2.h>
#else
#include <arpa/inet.h>
#include <sys/socket.h>
#include <unistd.h>
#endif
#include <cstdint>

namespace rts::network {

// This unbound datagram socket asks the kernel which local IPv4 it would
// use without sending a datagram, opening an inbound port, or changing routes.
inline std::uint32_t directIPv4SourceFor(std::uint32_t host, std::uint16_t port)
{
	if (!host || !port)
		return 0;
#if defined(_WIN32)
	WSADATA data{};
	if (WSAStartup(MAKEWORD(2, 2), &data) != 0)
		return 0;
	const SOCKET fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
	int size = sizeof(sockaddr_in);
	const bool socketReady = fd != INVALID_SOCKET;
#else
	const int fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
	socklen_t size = sizeof(sockaddr_in);
	const bool socketReady = fd >= 0;
#endif
	sockaddr_in peer{};
	peer.sin_family = AF_INET;
	peer.sin_addr.s_addr = htonl(host);
	peer.sin_port = htons(port);
	sockaddr_in self{};
	const bool ok = socketReady && connect(fd, reinterpret_cast<const sockaddr*>(&peer), sizeof peer) == 0
		&& getsockname(fd, reinterpret_cast<sockaddr*>(&self), &size) == 0
		&& self.sin_family == AF_INET;
#if defined(_WIN32)
	if (socketReady)
		closesocket(fd);
	WSACleanup();
#else
	if (socketReady)
		close(fd);
#endif
	return ok ? ntohl(self.sin_addr.s_addr) : 0;
}

} // namespace rts::network
#endif
