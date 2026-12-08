#pragma once

#include <cstdint>
#include <optional>

namespace rts::network {

enum class DirectInviteHostStatus {
    Ready, Unavailable, InvalidInterface, NoGateway, NonPublicAddress, PortInUse, RouterError
};

struct DirectInviteHostResult {
    DirectInviteHostStatus status = DirectInviteHostStatus::Unavailable;
    std::uint32_t publicAddress = 0;
};

// Main thread API. Router I/O and retries are handled by a single worker.
bool startDirectInviteHost(std::uint32_t localAddress);
std::optional<DirectInviteHostResult> pollDirectInviteHost();
void stopDirectInviteHost();

} // namespace rts::network
