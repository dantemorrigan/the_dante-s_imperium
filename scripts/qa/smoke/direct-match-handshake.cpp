// SPDX-License-Identifier: GPL-3.0-only
#include "GameNetwork/DirectMatchHandshake.h"
#include <cassert>
#if !defined(_WIN32)
#include <arpa/inet.h>
#include <sys/socket.h>
#include <unistd.h>
#endif

#if !defined(_WIN32)
namespace {
struct LocalSocket
{
	int fd = socket(AF_INET, SOCK_DGRAM, 0);
	sockaddr_in address{};

	LocalSocket()
	{
		assert(fd >= 0);
		address.sin_family = AF_INET;
		address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
		assert(bind(fd, reinterpret_cast<sockaddr*>(&address), sizeof address) == 0);
		socklen_t size = sizeof address;
		assert(getsockname(fd, reinterpret_cast<sockaddr*>(&address), &size) == 0);
		const timeval limit{1, 0};
		assert(setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, sizeof limit) == 0);
	}
	~LocalSocket() { close(fd); }
	LocalSocket(const LocalSocket&) = delete;
	std::uint16_t port() const { return ntohs(address.sin_port); }
};

void localUdpExercise(const rts::network::DirectMatchToken& token)
{
	using namespace rts::network;
	LocalSocket host, guestLobby, guestGame;
	assert(guestLobby.port() != guestGame.port());
	DirectMatchHandshake hostHandshake(INADDR_LOOPBACK, 0, token, true);
	DirectMatchHandshake guestHandshake(INADDR_LOOPBACK, host.port(), token, false);
	const auto probe = guestHandshake.probe();
	assert(sendto(guestGame.fd, probe.data(), probe.size(), 0,
		reinterpret_cast<const sockaddr*>(&host.address), sizeof host.address) == static_cast<ssize_t>(probe.size()));
	DirectMatchWire payload{};
	sockaddr_in from{};
	socklen_t len = sizeof from;
	assert(recvfrom(host.fd, payload.data(), payload.size(), 0,
		reinterpret_cast<sockaddr*>(&from), &len) == static_cast<ssize_t>(payload.size()));
	assert(ntohs(from.sin_port) == guestGame.port());
	assert(hostHandshake.receive(ntohl(from.sin_addr.s_addr), ntohs(from.sin_port),
		payload.data(), payload.size()) == DirectMatchPacket::SendAck);
	assert(hostHandshake.port() == guestGame.port());
	const auto ack = hostHandshake.ack();
	assert(sendto(host.fd, ack.data(), ack.size(), 0, reinterpret_cast<const sockaddr*>(&from),
		sizeof from) == static_cast<ssize_t>(ack.size()));
	len = sizeof from;
	assert(recvfrom(guestGame.fd, payload.data(), payload.size(), 0,
		reinterpret_cast<sockaddr*>(&from), &len) == static_cast<ssize_t>(payload.size()));
	assert(guestHandshake.receive(ntohl(from.sin_addr.s_addr), ntohs(from.sin_port),
		payload.data(), payload.size()) == DirectMatchPacket::Ready);
}
}
#endif

int main()
{
	using namespace rts::network;
	constexpr std::uint32_t hostIp = 0xcb007102, guestIp = 0xc6336405;
	constexpr std::uint16_t hostPort = 8088, guestLobbyPort = 49172, guestGamePort = 49211;
	const DirectMatchToken match{17,12,23,34,41,98,28,2,7,9,10,112,64,5,81,3};
	const std::uint8_t game[]{1, 2, 3};
	DirectMatchHandshake host(guestIp, 0, match, true);
	DirectMatchHandshake guest(hostIp, hostPort, match, false);
	const auto probe = guest.probe();
	const auto ack = host.ack();
	auto otherMatch = match;
	otherMatch[0]++;
	const auto stale = directMatchFrame(DirectMatchFrame::Probe, otherMatch);

	assert(host.receive(guestIp, guestGamePort, game, sizeof game) == DirectMatchPacket::Drop);
	assert(host.receive(hostIp, guestGamePort, probe.data(), probe.size()) == DirectMatchPacket::Drop);
	assert(host.receive(guestIp, guestGamePort, probe.data(), probe.size() - 1) == DirectMatchPacket::Drop);
	assert(host.receive(guestIp, guestGamePort, stale.data(), stale.size()) == DirectMatchPacket::Drop);
	assert(host.receive(guestIp, guestGamePort, ack.data(), ack.size()) == DirectMatchPacket::Drop);
	assert(!host.ready() && !guest.ready());

	assert(host.receive(guestIp, guestGamePort, probe.data(), probe.size()) == DirectMatchPacket::SendAck);
	assert(host.ready() && host.port() == guestGamePort);
	assert(host.receive(guestIp, guestLobbyPort, probe.data(), probe.size()) == DirectMatchPacket::Drop);
	assert(host.receive(guestIp, guestGamePort, probe.data(), probe.size()) == DirectMatchPacket::SendAck);
	assert(guest.receive(hostIp, guestGamePort, ack.data(), ack.size()) == DirectMatchPacket::Drop);
	assert(guest.receive(hostIp, hostPort, ack.data(), ack.size()) == DirectMatchPacket::Ready);
	assert(guest.ready() && guest.port() == hostPort);
	assert(guest.receive(hostIp, hostPort, ack.data(), ack.size()) == DirectMatchPacket::Drop);
	assert(guest.receive(hostIp, hostPort, game, sizeof game) == DirectMatchPacket::Game);
	assert(host.receive(guestIp, guestGamePort, game, sizeof game) == DirectMatchPacket::Game);
	assert(host.receive(guestIp, guestLobbyPort, game, sizeof game) == DirectMatchPacket::Drop);
	assert(host.receive(hostIp, guestGamePort, game, sizeof game) == DirectMatchPacket::Drop);
#if !defined(_WIN32)
	localUdpExercise(match);
#endif
}
