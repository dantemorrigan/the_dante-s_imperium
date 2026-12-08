#include "PreRTS.h"

#include "GameNetwork/DirectInviteHost.h"

#if defined(IMPERIUM_HAVE_MINIUPNPC)
#include "GameNetwork/DirectIPv4.h"
#include "ImperiumUpnp.h"

#include <chrono>
#include <condition_variable>
#include <mutex>
#include <thread>

namespace {

using rts::network::DirectInviteHostResult;
using rts::network::DirectInviteHostStatus;

DirectInviteHostResult convert(const ImperiumUpnp::Result& result)
{
    using S = ImperiumUpnp::Status;
    DirectInviteHostResult output;
    switch (result.status) {
        case S::Ready:
            output.status = rts::network::parseDirectIPv4(result.externalIpv4, output.publicAddress)
                ? DirectInviteHostStatus::Ready : DirectInviteHostStatus::RouterError;
            break;
        case S::Unavailable: output.status = DirectInviteHostStatus::Unavailable; break;
        case S::InvalidInterface: output.status = DirectInviteHostStatus::InvalidInterface; break;
        case S::NoGateway: output.status = DirectInviteHostStatus::NoGateway; break;
        case S::NonPublicAddress: output.status = DirectInviteHostStatus::NonPublicAddress; break;
        case S::PortInUse: output.status = DirectInviteHostStatus::PortInUse; break;
        default: output.status = DirectInviteHostStatus::RouterError; break;
    }
    return output;
}

class HostWorker {
public:
    ~HostWorker()
    {
        {
            std::lock_guard lock(m_mutex);
            m_exit = true;
        }
        m_change.notify_one();
        if (m_worker.joinable())
            m_worker.join();
    }

    bool start(std::uint32_t address)
    {
        std::lock_guard lock(m_mutex);
        if (!address)
            return false;
        if (!m_worker.joinable()) {
            try { m_worker = std::thread([this] { run(); }); }
            catch (...) { return false; }
        }
        m_requested = address;
        ++m_generation;
        m_result.reset();
        m_change.notify_one();
        return true;
    }

    std::optional<DirectInviteHostResult> take()
    {
        std::lock_guard lock(m_mutex);
        auto result = m_result;
        m_result.reset();
        return result;
    }

    void stop()
    {
        std::lock_guard lock(m_mutex);
        if (!m_requested)
            return;
        m_requested = 0;
        ++m_generation;
        m_result.reset();
        m_change.notify_one();
    }

private:
    void run()
    {
        ImperiumUpnp::Session session;
        std::unique_lock lock(m_mutex);
        unsigned seen = 0;
        while (!m_exit) {
            m_change.wait(lock, [&] { return m_exit || m_generation != seen; });
            if (m_exit)
                break;
            seen = m_generation;
            const auto address = m_requested;
            lock.unlock();
            session.close();
            DirectInviteHostResult result;
            if (address) {
                try { result = convert(session.open(rts::network::formatDirectIPv4(address).data())); }
                catch (...) { result.status = DirectInviteHostStatus::RouterError; }
            }
            lock.lock();
            if (m_exit || m_generation != seen || !address)
                continue;
            m_result = result;
            while (result.status == DirectInviteHostStatus::Ready &&
                !m_change.wait_for(lock, std::chrono::seconds(ImperiumUpnp::RenewAfterSeconds),
                    [&] { return m_exit || m_generation != seen; })) {
                lock.unlock();
                try { result = convert(session.renew()); }
                catch (...) { result.status = DirectInviteHostStatus::RouterError; }
                lock.lock();
            }
        }
        lock.unlock();
        session.close();
    }

    std::mutex m_mutex;
    std::condition_variable m_change;
    std::thread m_worker;
    std::optional<DirectInviteHostResult> m_result;
    std::uint32_t m_requested = 0;
    unsigned m_generation = 0;
    bool m_exit = false;
};

HostWorker& worker()
{
    static HostWorker instance;
    return instance;
}

} // namespace
#endif

namespace rts::network {

bool startDirectInviteHost(std::uint32_t address)
{
#if defined(IMPERIUM_HAVE_MINIUPNPC)
    return worker().start(address);
#else
    (void)address;
    return false;
#endif
}

std::optional<DirectInviteHostResult> pollDirectInviteHost()
{
#if defined(IMPERIUM_HAVE_MINIUPNPC)
    return worker().take();
#else
    return std::nullopt;
#endif
}

void stopDirectInviteHost()
{
#if defined(IMPERIUM_HAVE_MINIUPNPC)
    worker().stop();
#endif
}

} // namespace rts::network
