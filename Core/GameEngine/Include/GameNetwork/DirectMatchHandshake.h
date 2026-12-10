// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <algorithm>
#include <array>
#include <cstddef>
#include <cstdint>

namespace rts::network {

using DirectMatchToken = std::array<std::uint8_t, 16>;
inline constexpr std::uint32_t directMatchStartVersion = 0x31434d49; // IMC1

inline bool validDirectMatchToken(const DirectMatchToken& token)
{
	return std::any_of(token.begin(), token.end(), [](auto byte) { return byte != 0; });
}

inline constexpr std::uint32_t directMatchGroupStartVersion = 0x32434d49; // IMC2
// Use a reserved transport magic range instead of adding bytes to game packets.
inline constexpr std::uint16_t directRelayBase = 0xdce0;
inline constexpr int directRelaySlotCount = 8;
inline constexpr std::uint16_t directRelayTag(int slot)
{
	return slot >= 0 && slot < directRelaySlotCount ? directRelayBase + slot : 0;
}
inline constexpr int directRelaySlot(std::uint16_t tag)
{
	return tag >= directRelayBase && tag < directRelayBase + directRelaySlotCount ? tag - directRelayBase : -1;
}
inline constexpr bool canRelayBetween(int source, int target)
{
	return source > 0 && source < directRelaySlotCount
		&& target > 0 && target < directRelaySlotCount && source != target;
}

// This control frame is distinct from the existing game's packet body. Both
// kinds travel through the game's normal UDP transport and CRC wrapper.
inline constexpr std::array<std::uint8_t, 7> directMatchMagic{'I','M','P','D','C','0','1'};
inline constexpr std::size_t directMatchTokenOffset = directMatchMagic.size() + 1;
enum class DirectMatchFrame : std::uint8_t { Probe = 1, Ack = 2 };
using DirectMatchWire = std::array<std::uint8_t, directMatchTokenOffset + DirectMatchToken{}.size()>;

inline DirectMatchWire directMatchFrame(DirectMatchFrame frame, const DirectMatchToken& token)
{
	DirectMatchWire wire{};
	std::copy(directMatchMagic.begin(), directMatchMagic.end(), wire.begin());
	wire[directMatchMagic.size()] = static_cast<std::uint8_t>(frame);
	std::copy(token.begin(), token.end(), wire.begin() + directMatchTokenOffset);
	return wire;
}

enum class DirectMatchPacket { Drop, SendAck, Ready, Game };

class DirectMatchHandshake
{
public:
	DirectMatchHandshake() = default;
	DirectMatchHandshake(std::uint32_t peer, std::uint16_t initialPort, DirectMatchToken token, bool host)
		: m_peer(peer), m_port(initialPort), m_token(token), m_host(host) {}

	bool ready() const { return m_ready; }
	bool matchesEndpoint(std::uint32_t ip, std::uint16_t port) const
	{
		return m_ready && ip == m_peer && port == m_port;
	}
	std::uint32_t peer() const { return m_peer; }
	std::uint16_t port() const { return m_port; }
	DirectMatchWire probe() const { return directMatchFrame(DirectMatchFrame::Probe, m_token); }
	DirectMatchWire ack() const { return directMatchFrame(DirectMatchFrame::Ack, m_token); }

	DirectMatchPacket receive(std::uint32_t ip, std::uint16_t port, const std::uint8_t* data, std::size_t size)
	{
		if (!data || !m_peer || !ip || !port || !validDirectMatchToken(m_token))
			return DirectMatchPacket::Drop;

		const bool control = size >= directMatchMagic.size()
			&& std::equal(directMatchMagic.begin(), directMatchMagic.end(), data);
		if (!control)
			return matchesEndpoint(ip, port) ? DirectMatchPacket::Game : DirectMatchPacket::Drop;
		if (size != DirectMatchWire{}.size()
			|| !std::equal(m_token.begin(), m_token.end(), data + directMatchTokenOffset))
			return DirectMatchPacket::Drop;

		const auto frame = static_cast<DirectMatchFrame>(data[directMatchMagic.size()]);
		// GeneralsX @bugfix Gemini 09/12/2026 Allow pooled CGNAT IP migration on the host's initial authenticated Probe.
		if (m_host && frame == DirectMatchFrame::Probe && (!m_ready || (ip == m_peer && port == m_port)))
		{
			m_peer = ip;
			m_port = port;
			m_ready = true;
			return DirectMatchPacket::SendAck;
		}
		if (!m_host && frame == DirectMatchFrame::Ack && !m_ready && ip == m_peer && port == m_port)
		{
			m_ready = true;
			return DirectMatchPacket::Ready;
		}
		return DirectMatchPacket::Drop;
	}

private:
	std::uint32_t m_peer = 0;
	std::uint16_t m_port = 0;
	DirectMatchToken m_token{};
	bool m_host = false;
	bool m_ready = false;
};

// The host resolves the origin from the admitted match endpoints, not from
// untrusted wire data. Only live guest slots can send or receive forwarded data.
template<class Active>
int directRelayOrigin(const std::array<DirectMatchHandshake, directRelaySlotCount>& links,
	int destination, std::uint32_t ip, std::uint16_t port, Active active)
{
	if (destination <= 0 || destination >= directRelaySlotCount
		|| !active(destination) || !links[destination].ready())
		return -1;
	int result = -1;
	for (int source = 1; source < directRelaySlotCount; ++source)
	{
		if (!active(source) || !links[source].matchesEndpoint(ip, port))
			continue;
		if (result != -1)
			return -1; // Never guess if an endpoint matches two slots.
		result = source;
	}
	return canRelayBetween(result, destination) ? result : -1;
}

} // namespace rts::network
