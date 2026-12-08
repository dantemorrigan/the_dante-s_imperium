// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <cstdint>
#include <optional>

namespace NGMP
{
// Tracks room-change requests sent on the current WebSocket.
class NetworkRoomSubscription
{
public:
    void reset() { m_requestedRoom.reset(); }

    template<typename Send>
    void requestIfNeeded(std::int16_t room, Send send)
    {
        if (m_requestedRoom != room && send(room))
            m_requestedRoom = room;
    }

private:
    std::optional<std::int16_t> m_requestedRoom;
};
} // namespace NGMP
