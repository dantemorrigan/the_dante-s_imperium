// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <cstdint>

namespace NGMP
{
enum class MatchmakingRequestStatus
{
    Accepted,
    ConnectionFailed,
    Rejected
};

constexpr MatchmakingRequestStatus classifyMatchmakingRequest(bool transportSucceeded, long httpStatus)
{
    if (!transportSucceeded)
        return MatchmakingRequestStatus::ConnectionFailed;
    if (httpStatus == 200 || httpStatus == 201 || httpStatus == 204)
        return MatchmakingRequestStatus::Accepted;
    return MatchmakingRequestStatus::Rejected;
}

constexpr bool isCurrentMatchmakingRequest(std::uint64_t activeAttempt, std::uint64_t completedAttempt)
{
    return activeAttempt != 0 && activeAttempt == completedAttempt;
}
} // namespace NGMP
