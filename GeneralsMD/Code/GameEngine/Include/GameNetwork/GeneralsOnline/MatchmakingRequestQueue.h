// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <condition_variable>
#include <functional>
#include <mutex>
#include <queue>
#include <thread>
#include <utility>

namespace NGMP
{
// The main thread submits and drains actions; a single worker completes them
// in order so a cancellation cannot overtake the search that it cancels.
class MatchmakingRequestQueue
{
public:
    ~MatchmakingRequestQueue() { drain(); }

    void submit(std::function<void()> action)
    {
        {
            std::lock_guard<std::mutex> lock(m_mutex);
            if (!m_worker.joinable()) {
                m_stopping = false;
                m_worker = std::thread([this] { run(); });
            }
            m_pending.push(std::move(action));
        }
        m_ready.notify_one();
    }

    void drain()
    {
        if (!m_worker.joinable())
            return;
        {
            std::lock_guard<std::mutex> lock(m_mutex);
            m_stopping = true;
        }
        m_ready.notify_one();
        m_worker.join();
    }

private:
    void run()
    {
        std::unique_lock<std::mutex> lock(m_mutex);
        for (;;) {
            m_ready.wait(lock, [this] { return m_stopping || !m_pending.empty(); });
            if (m_pending.empty())
                return;

            auto action = std::move(m_pending.front());
            m_pending.pop();
            lock.unlock();
            action();
            lock.lock();
        }
    }

    std::mutex m_mutex;
    std::condition_variable m_ready;
    std::queue<std::function<void()>> m_pending;
    std::thread m_worker;
    bool m_stopping = false;
};
} // namespace NGMP
