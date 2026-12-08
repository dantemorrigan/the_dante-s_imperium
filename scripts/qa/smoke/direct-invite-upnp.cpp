// GeneralsX @feature Dot 08/12/2026 Exercise UPnP lease ownership without touching a network.
#include "ImperiumUpnp.h"
#include <cassert>
#include <map>
#include <vector>

using namespace ImperiumUpnp;

struct FakeRouter : Router
{
	std::map<unsigned, Mapping> ports;
	std::vector<unsigned> added;
	std::vector<unsigned> removed;
	std::string external = "8.8.4.4";
	unsigned failsOn = 0;
	unsigned timesOutOn = 0;
	bool forcesPermanent = false;
	int readError = 0;
	int removeError = 0;
	Status discoveryStatus = Status::Ready;
	unsigned discoveries = 0;

	Status discover(const std::string&, int&) override
	{
		++discoveries;
		return discoveryStatus;
	}
	int externalAddress(std::string& value) override { value = external; return 0; }
	int read(unsigned port, Mapping& value) override
	{
		if (readError)
			return readError;
		const auto at = ports.find(port);
		if (at == ports.end())
			return NoEntry;
		value = at->second;
		return 0;
	}
	int add(unsigned port, const std::string& client, const std::string& tag, unsigned lease) override
	{
		assert(port == 8086 || port == 8088);
		assert(lease == LeaseSeconds);
		added.push_back(port);
		if (port == failsOn)
			return 725;
		ports[port] = {client, port, tag, true, forcesPermanent ? 0u : lease};
		if (port == timesOutOn)
			return -3;
		return 0;
	}
	int remove(unsigned port) override
	{
		removed.push_back(port);
		if (removeError)
			return removeError;
		ports.erase(port);
		return 0;
	}
	void reset() override {}
};

int main()
{
    assert(ImperiumUpnp::localRouterUrlHost("http://192.168.3.1:5000/root.xml", "192.168.3.19") == "192.168.3.1");
    assert(ImperiumUpnp::localRouterUrlHost("http://192.168.4.1/xml", "192.168.3.19").empty());
    assert(ImperiumUpnp::localRouterUrlHost("http://203.0.113.1/xml", "192.168.3.19").empty());
    assert(ImperiumUpnp::localRouterUrlHost("http://192.168.3.1@8.8.8.8/xml", "192.168.3.19").empty());
    assert(ImperiumUpnp::localRouterUrlHost("http://192.168.3.19/xml", "192.168.3.19").empty());
    assert(ImperiumUpnp::localRouterUrlHost("http://192.168.3.1:65536/xml", "192.168.3.19").empty());

	const std::string host = "192.168.3.8";
	for (const auto& address : {"100.64.0.1", "192.168.0.1", "0.0.0.0", "127.0.0.1", "224.1.1.1",
		"198.18.0.1", "203.0.113.1", "169.254.1.1", "08.8.8.8", "1.2.3.4.", "+1.2.3.4"})
		assert(!isPublicIpv4(address));
	assert(isPublicIpv4("8.8.8.8"));
	assert(isPublicIpv4("100.128.0.1"));
	assert(isPublicIpv4("172.15.0.1"));
	{
		auto router = std::make_unique<FakeRouter>();
		auto* r = router.get();
		Session session(std::move(router));
		assert(r->discoveries == 0);
		assert(session.open("0.0.0.0").status == Status::InvalidInterface);
		assert(r->discoveries == 0);
		r->external = "100.64.0.1";
		assert(session.open(host).status == Status::NonPublicAddress);
		assert(r->added.empty());
		r->external = "8.8.4.4";
		r->ports[8086] = {host, 8086, "Manual rule", true, 0};
		r->ports[8088] = {host, 8088, "Another manual rule", true, 0};
		assert(session.open(host).status == Status::Ready);
		assert(session.close());
		assert(r->added.empty() && r->removed.empty());
		r->ports.erase(8088);
		const auto result = session.open(host);
		assert(result.status == Status::Ready && result.externalIpv4 == "8.8.4.4");
		assert(r->ports.size() == 2 && r->ports.at(8088).leaseSeconds == LeaseSeconds);
		assert(r->added == std::vector<unsigned>{8088});
		assert(session.renew().status == Status::Ready);
		assert((r->added == std::vector<unsigned>{8088, 8088}));
		assert(session.close());
		assert(r->removed == std::vector<unsigned>{8088});
		assert(r->ports.at(8086).description == "Manual rule");

		r->added.clear();
		r->removed.clear();
		r->ports.clear();
		r->ports[8088] = {"192.168.3.99", 8088, "Different host", true, 0};
		assert(session.open(host).status == Status::PortInUse);
		assert(r->added.empty() && r->removed.empty());
		r->ports.clear();
		r->readError = -3;
		assert(session.open(host).status == Status::RouterError);
		assert(r->added.empty() && r->removed.empty());
		r->readError = 0;
		r->failsOn = 8088;
		const auto failed = session.open(host);
		assert(failed.status == Status::RouterError && failed.routerError == 725);
		assert(failed.externalIpv4 == "8.8.4.4");
		assert(r->removed == std::vector<unsigned>{8086});
		assert(r->ports.empty());

		r->removed.clear();
		r->failsOn = 0;
		r->timesOutOn = 8088;
		assert(session.open(host).status == Status::RouterError);
		assert((r->removed == std::vector<unsigned>{8086, 8088}));
		assert(r->ports.empty());

		r->removed.clear();
		r->timesOutOn = 0;
		r->forcesPermanent = true;
		assert(session.open(host).status == Status::LeaseNotVerified);
		assert(r->removed == std::vector<unsigned>{8086});
		assert(r->ports.empty());

		r->removed.clear();
		r->forcesPermanent = false;
		assert(session.open(host).status == Status::Ready);
		r->ports[8086] = {host, 8086, "Replacement rule", true, 0};
		assert(session.renew().status == Status::LeaseNotVerified);
		assert(r->removed == std::vector<unsigned>{8088});
		assert(r->ports.at(8086).description == "Replacement rule");

		r->removed.clear();
		r->ports.clear();
		assert(session.open(host).status == Status::Ready);
		r->external = "1.1.1.1";
		const auto changed = session.renew();
		assert(changed.status == Status::AddressChanged && changed.externalIpv4 == "1.1.1.1");
		assert(r->ports.empty());

		assert(session.open(host).status == Status::Ready);
		r->removeError = -3;
		assert(!session.close());
		assert(r->ports.at(8086).leaseSeconds == LeaseSeconds);
	}
#ifndef IMPERIUM_HAVE_MINIUPNPC
	assert(Session().open(host).status == Status::Unavailable);
#endif
}
