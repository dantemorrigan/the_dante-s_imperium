// SPDX-License-Identifier: GPL-3.0-only
#include "GameNetwork/GeneralsOnline/MatchmakingRequestStatus.h"
#include "GameNetwork/GeneralsOnline/MatchmakingRequestQueue.h"
#include <cassert>
#include <future>
#include <vector>

using NGMP::MatchmakingRequestStatus;
using NGMP::classifyMatchmakingRequest;
using NGMP::isCurrentMatchmakingRequest;

static_assert(classifyMatchmakingRequest(true, 200) == MatchmakingRequestStatus::Accepted);
static_assert(classifyMatchmakingRequest(true, 201) == MatchmakingRequestStatus::Accepted);
static_assert(classifyMatchmakingRequest(true, 204) == MatchmakingRequestStatus::Accepted);
static_assert(classifyMatchmakingRequest(false, 0) == MatchmakingRequestStatus::ConnectionFailed);
static_assert(classifyMatchmakingRequest(false, 200) == MatchmakingRequestStatus::ConnectionFailed);
static_assert(classifyMatchmakingRequest(true, 401) == MatchmakingRequestStatus::Rejected);
static_assert(classifyMatchmakingRequest(true, 403) == MatchmakingRequestStatus::Rejected);
static_assert(classifyMatchmakingRequest(true, 429) == MatchmakingRequestStatus::Rejected);
static_assert(classifyMatchmakingRequest(true, 503) == MatchmakingRequestStatus::Rejected);
static_assert(isCurrentMatchmakingRequest(3, 3));
static_assert(!isCurrentMatchmakingRequest(4, 3));
static_assert(!isCurrentMatchmakingRequest(0, 3));
static_assert(!isCurrentMatchmakingRequest(0, 0));

int main()
{
    NGMP::MatchmakingRequestQueue queue;
    std::vector<int> order;
    std::promise<void> allowFirstRequestToFinish;
    std::future<void> firstRequest = allowFirstRequestToFinish.get_future();

    queue.submit([&] {
        firstRequest.wait();
        order.push_back(1);
    });
    queue.submit([&] { order.push_back(2); });
    queue.submit([&] { order.push_back(3); });
    queue.submit([&] { order.push_back(4); });

    allowFirstRequestToFinish.set_value();
    queue.drain();
    assert((order == std::vector<int>{1, 2, 3, 4}));
    queue.drain();

    queue.submit([&] { order.push_back(5); });
    queue.drain();
    assert((order == std::vector<int>{1, 2, 3, 4, 5}));
}
