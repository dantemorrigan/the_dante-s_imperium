// SPDX-License-Identifier: GPL-3.0-only
#include "GameNetwork/DirectIPv4.h"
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

void sendLocal(int fd, const rts::network::DirectMatchWire& payload, const sockaddr_in& destination)
{
	assert(sendto(fd, payload.data(), payload.size(), 0, reinterpret_cast<const sockaddr*>(&destination),
		sizeof destination) == static_cast<ssize_t>(payload.size()));
}

sockaddr_in receiveLocal(int fd, rts::network::DirectMatchWire& payload)
{
	sockaddr_in from{};
	socklen_t size = sizeof from;
	assert(recvfrom(fd, payload.data(), payload.size(), 0, reinterpret_cast<sockaddr*>(&from), &size)
		== static_cast<ssize_t>(payload.size()));
	return from;
}

void localUdpExercise(const rts::network::DirectMatchToken& token)
{
	using namespace rts::network;
	LocalSocket hostLobby, hostGame, guestLobby, guestGame;
	assert(hostLobby.port() != hostGame.port() && guestLobby.port() != guestGame.port());

	const DirectMatchWire lobbyRequest{1};
	const DirectMatchWire lobbyReply{2};
	DirectMatchWire payload{};
	sendLocal(guestLobby.fd, lobbyRequest, hostLobby.address);
	const auto lobbySender = receiveLocal(hostLobby.fd, payload);
	assert(payload == lobbyRequest);
	const auto observedLobbyPort = ntohs(lobbySender.sin_port);
	assert(observedLobbyPort == guestLobby.port());
	assert(acceptsDirectGuestPort(0, observedLobbyPort, true));

	sendLocal(hostLobby.fd, lobbyReply, lobbySender);
	const auto lobbyResponder = receiveLocal(guestLobby.fd, payload);
	assert(payload == lobbyReply);
	assert(matchesDirectHost(INADDR_LOOPBACK, hostLobby.port(),
		ntohl(lobbyResponder.sin_addr.s_addr), ntohs(lobbyResponder.sin_port)));

	DirectMatchHandshake hostHandshake(ntohl(lobbySender.sin_addr.s_addr), 0, token, true);
	DirectMatchHandshake guestHandshake(INADDR_LOOPBACK, hostGame.port(), token, false);
	sendLocal(guestGame.fd, guestHandshake.probe(), hostGame.address);
	const auto gameSender = receiveLocal(hostGame.fd, payload);
	assert(ntohs(gameSender.sin_port) == guestGame.port());
	assert(hostHandshake.receive(ntohl(gameSender.sin_addr.s_addr), ntohs(gameSender.sin_port),
		payload.data(), payload.size()) == DirectMatchPacket::SendAck);
	assert(hostHandshake.port() == guestGame.port());
	assert(hostHandshake.port() != observedLobbyPort);

	sendLocal(hostGame.fd, hostHandshake.ack(), gameSender);
	const auto gameResponder = receiveLocal(guestGame.fd, payload);
	assert(guestHandshake.receive(ntohl(gameResponder.sin_addr.s_addr), ntohs(gameResponder.sin_port),
		payload.data(), payload.size()) == DirectMatchPacket::Ready);

	const DirectMatchWire command{3};
	sendLocal(hostGame.fd, command, gameSender);
	const auto commandSender = receiveLocal(guestGame.fd, payload);
	assert(payload == command);
	assert(guestHandshake.receive(ntohl(commandSender.sin_addr.s_addr), ntohs(commandSender.sin_port),
		payload.data(), payload.size()) == DirectMatchPacket::Game);
}
// Three actual loopback sockets: both guests send from independent ports and
// only the host forwards, just as when guests are behind independent NATs.
void localGroupExercise(const rts::network::DirectMatchToken& first)
{
	using namespace rts::network;
	LocalSocket host, guestA, guestB;
	constexpr int slotA = 1, slotB = 4;
	auto second = first;
	second[0] ^= 0x80;
	std::array<DirectMatchHandshake, directRelaySlotCount> links{};
	std::array<bool, directRelaySlotCount> active{};
	const auto isActive = [&](int slot) { return active[slot]; };
	links[slotA] = {INADDR_LOOPBACK, 0, first, true};
	links[slotB] = {0xf0000001u, 0, second, true}; // Shared IP lobby alias, resolved by the authenticated probe.
	DirectMatchHandshake fromA(INADDR_LOOPBACK, host.port(), first, false);
	DirectMatchHandshake fromB(INADDR_LOOPBACK, host.port(), second, false);

	const auto connect = [&](int slot, int other, LocalSocket& socket, DirectMatchHandshake& link) {
		DirectMatchWire payload{};
		sendLocal(socket.fd, link.probe(), host.address);
		const auto source = receiveLocal(host.fd, payload);
		const auto ip = ntohl(source.sin_addr.s_addr);
		const auto port = ntohs(source.sin_port);
		assert(links[other].receive(ip, port, payload.data(), payload.size()) == DirectMatchPacket::Drop);
		assert(links[slot].receive(ip, port, payload.data(), payload.size()) == DirectMatchPacket::SendAck);
		sendLocal(host.fd, links[slot].ack(), source);
		const auto reply = receiveLocal(socket.fd, payload);
		assert(link.receive(ntohl(reply.sin_addr.s_addr), ntohs(reply.sin_port),
			payload.data(), payload.size()) == DirectMatchPacket::Ready);
		active[slot] = true;
	};

	connect(slotA, slotB, guestA, fromA);
	assert(directRelayOrigin(links, slotB, INADDR_LOOPBACK, guestA.port(), isActive) < 0);
	connect(slotB, slotA, guestB, fromB);

	const auto sendThroughHost = [&](LocalSocket& from, LocalSocket& to, int sourceSlot, int targetSlot,
		const DirectMatchHandshake& receiver, std::uint8_t command) {
		const auto outgoingTag = directRelayTag(targetSlot);
		const DirectMatchWire message{command};
		DirectMatchWire payload{};
		sendLocal(from.fd, message, host.address);
		const auto packet = receiveLocal(host.fd, payload);
		const auto source = directRelayOrigin(links, directRelaySlot(outgoingTag),
			ntohl(packet.sin_addr.s_addr), ntohs(packet.sin_port), isActive);
		assert(source == sourceSlot);
		const auto relayTag = directRelayTag(source);
		assert(directRelaySlot(relayTag) == sourceSlot);
		sendLocal(host.fd, payload, to.address);
		const auto forwarded = receiveLocal(to.fd, payload);
		assert(receiver.matchesEndpoint(ntohl(forwarded.sin_addr.s_addr), ntohs(forwarded.sin_port)));
		assert(payload == message);
	};
	sendThroughHost(guestA, guestB, slotA, slotB, fromB, 11);
	sendThroughHost(guestB, guestA, slotB, slotA, fromA, 22);
	assert(directRelaySlot(0xf00d) < 0);
	assert(directRelayTag(-1) == 0 && directRelayTag(8) == 0);
	assert(directRelayOrigin(links, slotA, INADDR_LOOPBACK, guestA.port(), isActive) < 0);
	assert(directRelayOrigin(links, 0, INADDR_LOOPBACK, guestA.port(), isActive) < 0);
	assert(directRelayOrigin(links, 8, INADDR_LOOPBACK, guestA.port(), isActive) < 0);
	assert(directRelayOrigin(links, slotB, INADDR_LOOPBACK, host.port(), isActive) < 0);
	active[slotB] = false;
	assert(directRelayOrigin(links, slotB, INADDR_LOOPBACK, guestA.port(), isActive) < 0);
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
	assert(host.receive(hostIp, guestGamePort, stale.data(), stale.size()) == DirectMatchPacket::Drop);
	assert(host.receive(guestIp, guestGamePort, probe.data(), probe.size() - 1) == DirectMatchPacket::Drop);
	assert(host.receive(guestIp, guestGamePort, stale.data(), stale.size()) == DirectMatchPacket::Drop);
	assert(host.receive(guestIp, guestGamePort, ack.data(), ack.size()) == DirectMatchPacket::Drop);
	assert(!host.ready() && !guest.ready());

	assert(host.receive(guestIp, guestGamePort, probe.data(), probe.size()) == DirectMatchPacket::SendAck);
	assert(host.ready() && host.peer() == guestIp && host.port() == guestGamePort);
	assert(host.receive(guestIp, guestLobbyPort, probe.data(), probe.size()) == DirectMatchPacket::Drop);
	assert(host.receive(hostIp, guestGamePort, probe.data(), probe.size()) == DirectMatchPacket::Drop);
	assert(host.receive(guestIp, guestGamePort, probe.data(), probe.size()) == DirectMatchPacket::SendAck);
	assert(guest.receive(hostIp, guestGamePort, ack.data(), ack.size()) == DirectMatchPacket::Drop);
	assert(guest.receive(guestIp, hostPort, ack.data(), ack.size()) == DirectMatchPacket::Drop);
	assert(guest.receive(hostIp, hostPort, ack.data(), ack.size()) == DirectMatchPacket::Ready);
	assert(guest.ready() && guest.port() == hostPort);
	assert(guest.receive(hostIp, hostPort, ack.data(), ack.size()) == DirectMatchPacket::Drop);
	assert(guest.receive(hostIp, hostPort, game, sizeof game) == DirectMatchPacket::Game);
	assert(host.receive(guestIp, guestGamePort, game, sizeof game) == DirectMatchPacket::Game);
	assert(host.receive(guestIp, guestLobbyPort, game, sizeof game) == DirectMatchPacket::Drop);
	assert(host.receive(hostIp, guestGamePort, game, sizeof game) == DirectMatchPacket::Drop);

	// Pooled CGNAT: host accepts initial authenticated Probe from a different carrier IP, then locks onto it.
	constexpr std::uint32_t pooledGuestIp = 0xc6336409;
	DirectMatchHandshake pooledHost(guestIp, 0, match, true);
	assert(pooledHost.receive(pooledGuestIp, guestGamePort, stale.data(), stale.size()) == DirectMatchPacket::Drop);
	assert(pooledHost.receive(pooledGuestIp, guestGamePort, probe.data(), probe.size()) == DirectMatchPacket::SendAck);
	assert(pooledHost.ready() && pooledHost.peer() == pooledGuestIp && pooledHost.port() == guestGamePort);
	assert(pooledHost.receive(guestIp, guestGamePort, probe.data(), probe.size()) == DirectMatchPacket::Drop);
	assert(pooledHost.receive(pooledGuestIp, guestGamePort, game, sizeof game) == DirectMatchPacket::Game);
	assert(pooledHost.receive(guestIp, guestGamePort, game, sizeof game) == DirectMatchPacket::Drop);
#if !defined(_WIN32)
	localUdpExercise(match);
	localGroupExercise(match);
#endif
}
