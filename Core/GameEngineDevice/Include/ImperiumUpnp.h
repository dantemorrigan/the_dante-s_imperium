#pragma once

// GeneralsX @feature Dot 08/12/2026 Lease only the two Direct Connect UDP ports on an opt-in host.
#include <array>
#include <charconv>
#include <cstdint>
#include <memory>
#include <random>
#include <string>
#include <string_view>
#include <utility>

#ifdef IMPERIUM_HAVE_MINIUPNPC
#include <miniupnpc.h>
#include <upnpcommands.h>
#endif

namespace ImperiumUpnp
{
inline constexpr std::array<unsigned, 2> Ports{8086, 8088};
inline constexpr unsigned LeaseSeconds = 1800;
inline constexpr unsigned RenewAfterSeconds = 600;
inline constexpr int NoEntry = 714;

enum class Status
{
	Ready,
	Unavailable,
	InvalidInterface,
	NoGateway,
	NonPublicAddress,
	PortInUse,
	RouterError,
	LeaseNotVerified,
	AddressChanged,
};

struct Result
{
	Status status = Status::Unavailable;
	std::string externalIpv4;
	int routerError = 0;
};

inline bool parseIpv4(std::string_view input, std::array<unsigned, 4>& octets)
{
	for (unsigned i = 0; i != octets.size(); ++i)
	{
		const auto end = input.find('.');
		const auto octet = input.substr(0, end);
		if (octet.empty() || octet.size() > 3 || (octet.size() > 1 && octet.front() == '0') ||
		    ((end == std::string_view::npos) != (i == octets.size() - 1)))
			return false;
		const auto value = std::from_chars(octet.data(), octet.data() + octet.size(), octets[i]);
		if (value.ec != std::errc{} || value.ptr != octet.data() + octet.size() || octets[i] > 255)
			return false;
		if (end != std::string_view::npos)
			input.remove_prefix(end + 1);
	}
	return true;
}

inline bool isPublicIpv4(std::string_view address)
{
	std::array<unsigned, 4> a{};
	if (!parseIpv4(address, a))
		return false;
	// Reject private, shared, loopback, link-local, multicast, documentation and reserved space.
	return a[0] != 0 && a[0] != 10 && a[0] != 127 && a[0] < 224 &&
		!(a[0] == 100 && a[1] >= 64 && a[1] <= 127) &&
		!(a[0] == 169 && a[1] == 254) &&
		!(a[0] == 172 && a[1] >= 16 && a[1] <= 31) &&
		!(a[0] == 192 && ((a[1] == 0 && (a[2] == 0 || a[2] == 2)) ||
			a[1] == 168 || (a[1] == 88 && a[2] == 99))) &&
		!(a[0] == 198 && (a[1] == 18 || a[1] == 19 || (a[1] == 51 && a[2] == 100))) &&
		!(a[0] == 203 && a[1] == 0 && a[2] == 113);
}

// Do not send HTTP/SOAP to arbitrary locations advertised by SSDP or a router XML.
inline std::string_view localRouterUrlHost(std::string_view url, std::string_view local)
{
    constexpr std::string_view http = "http://";
    if (url.substr(0, http.size()) != http || url.find_first_of("\r\n\t #@\\") != std::string_view::npos)
        return {};
    url.remove_prefix(http.size());
    const auto authority = url.substr(0, url.find('/'));
    const auto colon = authority.find(':');
    const auto host = authority.substr(0, colon);
    if (colon != std::string_view::npos) {
        const auto text = authority.substr(colon + 1);
        unsigned port = 0;
        const auto parsed = std::from_chars(text.data(), text.data() + text.size(), port);
        if (parsed.ec != std::errc{} || parsed.ptr != text.data() + text.size() || port == 0 || port > 65535)
            return {};
    }
    std::array<unsigned, 4> address{}, lanAddress{};
    if (!parseIpv4(host, address) || !parseIpv4(local, lanAddress) || address == lanAddress ||
        address[0] != lanAddress[0] || address[1] != lanAddress[1] || address[2] != lanAddress[2])
        return {};
    const bool privateLan = address[0] == 10 ||
        (address[0] == 172 && address[1] >= 16 && address[1] <= 31) ||
        (address[0] == 192 && address[1] == 168);
    return privateLan && address[3] != 0 && address[3] != 255 ? host : std::string_view{};
}

struct Mapping
{
	std::string client;
	unsigned port = 0;
	std::string description;
	bool enabled = false;
	unsigned leaseSeconds = 0;
};

class Router
{
public:
	virtual ~Router() = default;
	virtual Status discover(const std::string& localIpv4, int& error) = 0;
	virtual int externalAddress(std::string& address) = 0;
	virtual int read(unsigned port, Mapping& mapping) = 0;
	virtual int add(unsigned port, const std::string& address, const std::string& description,
		unsigned leaseSeconds) = 0;
	virtual int remove(unsigned port) = 0;
	virtual void reset() = 0;
};

#ifdef IMPERIUM_HAVE_MINIUPNPC
class MiniupnpcRouter final : public Router
{
public:
	~MiniupnpcRouter() override { reset(); }

	Status discover(const std::string& localIpv4, int& error) override
	{
		reset();
        constexpr const char* targets[] = {
            "urn:schemas-upnp-org:device:InternetGatewayDevice:2",
            "urn:schemas-upnp-org:device:InternetGatewayDevice:1", nullptr
        };
        std::unique_ptr<UPNPDev, decltype(&freeUPNPDevlist)> devices(
            upnpDiscoverDevices(targets, 1400, localIpv4.c_str(), nullptr, UPNP_LOCAL_PORT_ANY, 0, 1, &error, 0),
            freeUPNPDevlist);
        if (!devices)
            return error == UPNPDISCOVER_SUCCESS ? Status::NoGateway : Status::RouterError;
        unsigned tried = 0;
        for (auto* device = devices.get(); device && tried < 3; device = device->pNext) {
            if (!device->descURL)
                continue;
            const auto host = localRouterUrlHost(device->descURL, localIpv4);
            if (host.empty())
                continue;
            ++tried;
            char actualLocal[40]{};
            if (UPNP_GetIGDFromUrl(device->descURL, &m_urls, &m_data, actualLocal, sizeof(actualLocal)) != 1)
                continue;
            const std::string_view serviceType = service();
            const bool wanService = serviceType.rfind("urn:schemas-upnp-org:service:WANIPConnection:", 0) == 0 ||
                serviceType.rfind("urn:schemas-upnp-org:service:WANPPPConnection:", 0) == 0;
            if (m_urls.controlURL && wanService && localIpv4 == actualLocal &&
                localRouterUrlHost(m_urls.controlURL, localIpv4) == host)
                return Status::Ready;
            reset();
        }
        return Status::NoGateway;
	}

	int externalAddress(std::string& address) override
	{
		char buffer[16]{};
		const int result = UPNP_GetExternalIPAddress(m_urls.controlURL, service(), buffer);
		if (result == 0)
			address = buffer;
		return result;
	}

	int read(unsigned port, Mapping& mapping) override
	{
		char client[16]{}, internal[6]{}, description[80]{}, enabled[4]{}, lease[16]{};
		const auto value = std::to_string(port);
		const int result = UPNP_GetSpecificPortMappingEntry(m_urls.controlURL, service(), value.c_str(), "UDP",
			nullptr, client, internal, description, enabled, lease);
		if (result == 0)
			mapping = {client, number(internal), description, std::string_view(enabled) == "1", number(lease)};
		return result;
	}

	int add(unsigned port, const std::string& address, const std::string& description, unsigned lease) override
	{
		const auto value = std::to_string(port);
		const auto duration = std::to_string(lease);
		return UPNP_AddPortMapping(m_urls.controlURL, service(), value.c_str(), value.c_str(),
			address.c_str(), description.c_str(), "UDP", nullptr, duration.c_str());
	}

	int remove(unsigned port) override
	{
		const auto value = std::to_string(port);
		return UPNP_DeletePortMapping(m_urls.controlURL, service(), value.c_str(), "UDP", nullptr);
	}

	void reset() override { FreeUPNPUrls(&m_urls); }

private:
	static unsigned number(std::string_view value)
	{
		unsigned number = 0;
		const auto result = std::from_chars(value.data(), value.data() + value.size(), number);
		return result.ec == std::errc{} && result.ptr == value.data() + value.size() ? number : 0;
	}

	const char* service() { return m_data.first.servicetype; }

	UPNPUrls m_urls{};
	IGDdatas m_data{};
};
#endif

// Only use a single session at a time, on a serialized worker. No network operations run until open().
// close() and destruction do best-effort cleanup; the finite lease is the crash/timeout fallback.
class Session
{
public:
	Session() : Session(
#ifdef IMPERIUM_HAVE_MINIUPNPC
		std::make_unique<MiniupnpcRouter>()
#else
		nullptr
#endif
	) {}

	explicit Session(std::unique_ptr<Router> router) : m_router(std::move(router)) {}
	~Session() { close(); }
	Session(const Session&) = delete;
	Session& operator=(const Session&) = delete;

	Result open(const std::string& localIpv4)
	{
		close();
		if (!m_router)
			return {Status::Unavailable, {}, 0};
		std::array<unsigned, 4> local{};
		if (!parseIpv4(localIpv4, local) || local[0] == 0 || local[0] == 127 || local[0] >= 224)
			return {Status::InvalidInterface, {}, 0};
		int error = 0;
		const auto discovery = m_router->discover(localIpv4, error);
		if (discovery != Status::Ready)
			return fail(discovery, error);
		error = m_router->externalAddress(m_external);
		if (error != 0)
			return fail(Status::RouterError, error);
		if (!isPublicIpv4(m_external))
		{
			m_external.clear();
			return fail(Status::NonPublicAddress);
		}
		m_local = localIpv4;
		m_tag = makeTag();
		if (m_tag.empty())
			return fail(Status::RouterError);

		// Preflight both ports before any mutation, including existing mappings not created by this session.
		std::array<bool, Ports.size()> add{};
		for (unsigned i = 0; i != Ports.size(); ++i)
		{
			Mapping mapping;
			error = m_router->read(Ports[i], mapping);
			if (error == NoEntry)
				add[i] = true;
			else if (error != 0)
				return fail(Status::RouterError, error);
			else if (!compatible(Ports[i], mapping))
				return fail(Status::PortInUse);
		}
		for (unsigned i = 0; i != Ports.size(); ++i)
		{
			if (!add[i])
				continue;
			// Recheck immediately before the write. IGD has no atomic compare-and-add operation.
			Mapping mapping;
			error = m_router->read(Ports[i], mapping);
			if (error == 0 && compatible(Ports[i], mapping))
				continue;
			if (error != NoEntry)
				return fail(error == 0 ? Status::PortInUse : Status::RouterError, error);
			// A timeout may happen after a successful router write; rollback checks the unique tag.
			m_maybeOwned[i] = true;
			error = m_router->add(Ports[i], m_local, m_tag, LeaseSeconds);
			if (error != 0)
				return fail(error == 718 ? Status::PortInUse : Status::RouterError, error);
			error = m_router->read(Ports[i], mapping);
			if (error != 0 || !owned(Ports[i], mapping) || !mapping.enabled || !finite(mapping))
				return fail(Status::LeaseNotVerified, error);
		}
		return {Status::Ready, m_external, 0};
	}

	Result renew()
	{
		if (m_local.empty())
			return {Status::Unavailable, {}, 0};
		std::string external;
		int error = m_router->externalAddress(external);
		if (error != 0)
			return fail(Status::RouterError, error);
		if (external != m_external)
		{
			m_external = isPublicIpv4(external) ? external : std::string{};
			return fail(Status::AddressChanged);
		}
		for (unsigned i = 0; i != Ports.size(); ++i)
		{
			Mapping mapping;
			error = m_router->read(Ports[i], mapping);
			if (error != 0 || !compatible(Ports[i], mapping))
				return fail(Status::LeaseNotVerified, error);
			if (!m_maybeOwned[i])
				continue;
			if (!owned(Ports[i], mapping) || !finite(mapping))
				return fail(Status::LeaseNotVerified);
			error = m_router->add(Ports[i], m_local, m_tag, LeaseSeconds);
			if (error != 0)
				return fail(Status::RouterError, error);
			error = m_router->read(Ports[i], mapping);
			if (error != 0 || !owned(Ports[i], mapping) || !mapping.enabled || !finite(mapping))
				return fail(Status::LeaseNotVerified, error);
		}
		return {Status::Ready, m_external, 0};
	}

	bool close()
	{
		bool cleaned = true;
		if (m_router)
		{
			for (unsigned i = 0; i != Ports.size(); ++i)
			{
				if (!m_maybeOwned[i])
					continue;
				m_maybeOwned[i] = false;
				Mapping mapping;
				const int lookup = m_router->read(Ports[i], mapping);
				if (lookup == 0 && owned(Ports[i], mapping))
				{
					const int result = m_router->remove(Ports[i]);
					cleaned &= result == 0 || result == NoEntry;
				}
				else if (lookup != 0 && lookup != NoEntry)
				{
					cleaned = false;
				}
			}
			m_router->reset();
		}
		m_tag.clear();
		m_local.clear();
		m_external.clear();
		return cleaned;
	}

private:
	static std::string makeTag()
	{
		std::string tag = "Imperium-";
		constexpr char hex[] = "0123456789ABCDEF";
		try
		{
			std::random_device random;
			for (unsigned i = 0; i != 4; ++i)
			{
				const auto bits = static_cast<std::uint32_t>(random());
				for (unsigned shift = 0; shift < 32; shift += 4)
					tag += hex[(bits >> shift) & 15];
			}
		}
		catch (...)
		{
			return {};
		}
		return tag;
	}

	bool compatible(unsigned port, const Mapping& mapping) const
	{
		return mapping.enabled && mapping.client == m_local && mapping.port == port;
	}

	bool owned(unsigned port, const Mapping& mapping) const
	{
		return mapping.client == m_local && mapping.port == port && mapping.description == m_tag;
	}

	static bool finite(const Mapping& mapping)
	{
		return mapping.leaseSeconds > 0 && mapping.leaseSeconds <= LeaseSeconds;
	}

	Result fail(Status why, int error = 0)
	{
		Result result{why, m_external, error};
		close();
		return result;
	}

	std::unique_ptr<Router> m_router;
	std::array<bool, Ports.size()> m_maybeOwned{};
	std::string m_local;
	std::string m_external;
	std::string m_tag;
};
}
