// SPDX-License-Identifier: GPL-3.0-only
#include "GameNetwork/GeneralsOnline/NetworkRoomSubscription.h"

#include <cassert>
#include <cstdint>
#include <vector>

int main()
{
    NGMP::NetworkRoomSubscription subscription;
    bool connected = false;
    std::vector<std::int16_t> attempted;
    const auto send = [&](std::int16_t room) {
        attempted.push_back(room);
        return connected;
    };

    subscription.requestIfNeeded(0, send);
    connected = true;
    subscription.requestIfNeeded(0, send);
    subscription.requestIfNeeded(0, send);
    assert((attempted == std::vector<std::int16_t>{0, 0}));

    subscription.reset();
    subscription.requestIfNeeded(0, send);
    subscription.requestIfNeeded(0, send);
    assert((attempted == std::vector<std::int16_t>{0, 0, 0}));

    subscription.requestIfNeeded(-1, send);
    subscription.requestIfNeeded(-1, send);
    subscription.requestIfNeeded(0, send);
    assert((attempted == std::vector<std::int16_t>{0, 0, 0, -1, 0}));
}
