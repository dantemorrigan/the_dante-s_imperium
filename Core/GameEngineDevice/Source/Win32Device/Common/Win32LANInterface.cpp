/*
**	Command & Conquer Generals Zero Hour(tm)
**	Copyright 2025 Electronic Arts Inc.
**
**	This program is free software: you can redistribute it and/or modify
**	it under the terms of the GNU General Public License as published by
**	the Free Software Foundation, either version 3 of the License, or
**	(at your option) any later version.
**
**	This program is distributed in the hope that it will be useful,
**	but WITHOUT ANY WARRANTY; without even the implied warranty of
**	MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
**	GNU General Public License for more details.
**
**	You should have received a copy of the GNU General Public License
**	along with this program.  If not, see <http://www.gnu.org/licenses/>.
*/

////////////////////////////////////////////////////////////////////////////////
//                                                                            //
//  (c) 2001-2003 Electronic Arts Inc.                                        //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

// Win32LANInterface.cpp ///////////////////////////////////////////////////////
// Windows implementation of local network interface operations
////////////////////////////////////////////////////////////////////////////////

#include "Win32Device/Common/Win32LANInterface.h"

#include <winsock2.h>
#include <iphlpapi.h>
#include <ipifcons.h>
#include <vector>

// The usual Windows LAN path predates virtual adapters. For the explicit
// adapter menu, query active unicast addresses even if DNS omits the adapter.
static Int GetDirectHostAddresses(UnsignedInt *outAddrs, Int maxAddrs)
{
	if (!outAddrs || maxAddrs <= 0)
		return 0;

	const ULONG flags = GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER;
	ULONG bytes = 15 * 1024;
	std::vector<IP_ADAPTER_ADDRESSES> storage;
	ULONG result = ERROR_BUFFER_OVERFLOW;
	for (int attempt = 0; attempt < 3 && result == ERROR_BUFFER_OVERFLOW; ++attempt)
	{
		storage.resize((bytes + sizeof(IP_ADAPTER_ADDRESSES) - 1) / sizeof(IP_ADAPTER_ADDRESSES));
		bytes = static_cast<ULONG>(storage.size() * sizeof(IP_ADAPTER_ADDRESSES));
		result = GetAdaptersAddresses(AF_INET, flags, nullptr, storage.data(), &bytes);
	}
	if (result != NO_ERROR)
		return 0;

	Int count = 0;
	for (auto* adapter = storage.data(); adapter && count < maxAddrs; adapter = adapter->Next)
	{
		if (adapter->OperStatus != IfOperStatusUp || adapter->IfType == IF_TYPE_SOFTWARE_LOOPBACK)
			continue;

		for (auto* entry = adapter->FirstUnicastAddress; entry && count < maxAddrs; entry = entry->Next)
		{
			const auto& address = entry->Address;
			if (!address.lpSockaddr || address.iSockaddrLength < static_cast<int>(sizeof(sockaddr_in))
				|| address.lpSockaddr->sa_family != AF_INET)
				continue;
			const auto ip = ntohl(reinterpret_cast<const sockaddr_in*>(address.lpSockaddr)->sin_addr.s_addr);
			if (ip == 0 || (ip >> 24) == 127)
				continue;

			bool duplicate = false;
			for (Int i = 0; i < count; ++i)
				duplicate |= outAddrs[i] == ip;
			if (!duplicate)
				outAddrs[count++] = ip;
		}
	}
	return count;
}

// GeneralsX @feature Mr. Meesseeks 17/09/2026 Windows fallback implementation of LAN interface device operations.
// Preserves existing Windows behavior (IPEnumeration relies on gethostname/gethostbyname, LANAPI falls back to m_broadcastAddr).
Int Win32LANInterface::getLocalHostAddresses(UnsignedInt *outAddrs, Int maxAddrs)
{
	(void)outAddrs;
	(void)maxAddrs;
	return 0;
}

Int Win32LANInterface::getSubnetBroadcastAddresses(UnsignedInt localIP, UnsignedInt *outAddrs, Int maxAddrs)
{
	(void)localIP;
	(void)outAddrs;
	(void)maxAddrs;
	return 0;
}

// GeneralsX @bugfix Mr. Meesseeks 29/09/2026 Windows fallback for real local adapter matching (excluding loopback).
Bool Win32LANInterface::isRealLocalInterfaceAddress(UnsignedInt ip)
{
	if (ip == 0 || (ip >> 24) == 127)
	{
		return FALSE;
	}
#ifdef _WIN32
	UnsignedInt addrs[16];
	Int count = getLocalHostAddresses(addrs, ARRAY_SIZE(addrs));
	for (Int i = 0; i < count; ++i)
	{
		if (addrs[i] == ip)
		{
			return TRUE;
		}
	}
#endif
	return FALSE;
}

// GeneralsX @bugfix Mr. Meesseeks 29/09/2026 Windows fallback test for local host IPv4 address.
Bool Win32LANInterface::isLocalHostAddress(UnsignedInt ip)
{
	if (ip == 0)
	{
		return FALSE;
	}
	// 127.0.0.0/8 loopback range
	if ((ip >> 24) == 127)
	{
		return TRUE;
	}
	return isRealLocalInterfaceAddress(ip);
}

Int LANInterfaceDevice::getLocalHostAddresses(UnsignedInt *outAddrs, Int maxAddrs, Bool includeTunnels)
{
	if (includeTunnels)
		return GetDirectHostAddresses(outAddrs, maxAddrs);
	return Win32LANInterface::getLocalHostAddresses(outAddrs, maxAddrs);
}

Int LANInterfaceDevice::getSubnetBroadcastAddresses(UnsignedInt localIP, UnsignedInt *outAddrs, Int maxAddrs)
{
	return Win32LANInterface::getSubnetBroadcastAddresses(localIP, outAddrs, maxAddrs);
}

Bool LANInterfaceDevice::isLocalHostAddress(UnsignedInt ip)
{
	return Win32LANInterface::isLocalHostAddress(ip);
}

Bool LANInterfaceDevice::isRealLocalInterfaceAddress(UnsignedInt ip)
{
	return Win32LANInterface::isRealLocalInterfaceAddress(ip);
}
