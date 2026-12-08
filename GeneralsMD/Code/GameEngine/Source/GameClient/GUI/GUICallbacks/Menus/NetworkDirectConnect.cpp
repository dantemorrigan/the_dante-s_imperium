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
//																																						//
//  (c) 2001-2003 Electronic Arts Inc.																				//
//																																						//
////////////////////////////////////////////////////////////////////////////////

///////////////////////////////////////////////////////////////////////////////////////
// FILE: NetworkDirectConnect.cpp
// Author: Bryan Cleveland, November 2001
// Description: Lan Lobby Menu
///////////////////////////////////////////////////////////////////////////////////////

// INCLUDES ///////////////////////////////////////////////////////////////////////////////////////
#include "PreRTS.h"	// This must go first in EVERY cpp file in the GameEngine

#include "Common/QuotedPrintable.h"
#include "Common/OptionPreferences.h"
#include "GameClient/AnimateWindowManager.h"
#include "GameClient/WindowLayout.h"
#include "GameClient/Gadget.h"
#include "GameClient/GameText.h"
#include "GameClient/GameWindowManager.h"
#include "GameClient/GadgetComboBox.h"
#include "GameClient/GadgetTextEntry.h"
#include "GameClient/GadgetStaticText.h"
#include "GameClient/Shell.h"
#include "GameClient/GameWindowTransitions.h"

#include "GameNetwork/IPEnumeration.h"
#include "GameClient/DirectInviteMenu.h"
#include "GameNetwork/DirectIPv4.h"
#include "GameClient/MessageBox.h"
#include "GameNetwork/LANAPI.h"
#include "GameNetwork/LANAPICallbacks.h"

#include <algorithm>
#include <vector>


// window ids ------------------------------------------------------------------------------

// Window Pointers ------------------------------------------------------------------------

// PRIVATE DATA ///////////////////////////////////////////////////////////////////////////////////

extern Bool LANbuttonPushed;
extern Bool LANisShuttingDown;

static Bool isShuttingDown = false;
static Bool buttonPushed = false;

static NameKeyType buttonBackID = NAMEKEY_INVALID;
static NameKeyType buttonHostID = NAMEKEY_INVALID;
static NameKeyType buttonJoinID = NAMEKEY_INVALID;
static NameKeyType editPlayerNameID = NAMEKEY_INVALID;
static NameKeyType comboboxRemoteIPID = NAMEKEY_INVALID;
static NameKeyType staticLocalIPID = NAMEKEY_INVALID;

static GameWindow *buttonBack = nullptr;
static GameWindow *buttonHost = nullptr;
static GameWindow *buttonJoin = nullptr;
static GameWindow *editPlayerName = nullptr;
static GameWindow *comboboxRemoteIP = nullptr;
static GameWindow *staticLocalIP = nullptr;

#if defined(IMPERIUM_HAVE_MINIUPNPC)
static rts::network::DirectInviteMenu directInviteMenu;
static void BeginDirectInvite()
{
    if (TheLAN)
        directInviteMenu.start(TheLAN->GetLocalIP());
}

static void CancelDirectInvite() { directInviteMenu.cancel(); }
#endif


// GeneralsX @bugfix Codex 07/12/2026 Keep history labels out of the IPv4 editor.
static std::vector<UnsignedInt> LoadDirectRemoteIPs(const LANPreferences& prefs, Int count)
{
	std::vector<UnsignedInt> addresses;
	for (Int i = 0; i < count; ++i)
	{
		AsciiString key;
		key.format("RemoteIP%d", i);
		const auto entry = prefs.find(key);
		UnsignedInt ip = 0;
		if (entry != prefs.end() && rts::network::parseSavedDirectIPv4(entry->second.str(), ip)
			&& std::find(addresses.begin(), addresses.end(), ip) == addresses.end())
			addresses.push_back(ip);
	}
	return addresses;
}

static void PopulateRemoteIPComboBox(const std::vector<UnsignedInt>& addresses)
{
	GadgetComboBoxReset(comboboxRemoteIP);
	const Color white = GameMakeColor(255, 255, 255, 255);
	for (const auto ip : addresses)
	{
		UnicodeString text;
		text.translate(rts::network::formatDirectIPv4(ip).data());
		GadgetComboBoxAddEntry(comboboxRemoteIP, text, white);
	}
	if (!addresses.empty())
	{
		GadgetComboBoxSetSelectedPos(comboboxRemoteIP, 0, TRUE);
		UnicodeString text;
		text.translate(rts::network::formatDirectIPv4(addresses.front()).data());
		GadgetComboBoxSetText(comboboxRemoteIP, text);
	}
}

static void SaveDirectRemoteIPs(LANPreferences& prefs, const std::vector<UnsignedInt>& addresses)
{
	Int index = 0;
	for (const auto ip : addresses)
	{
		AsciiString key;
		key.format("RemoteIP%d", index++);
		prefs[key].set(rts::network::formatDirectIPv4(ip).data());
	}
	prefs.setInt("NumRemoteIPs", index);
}

void HostDirectConnectGame()
{
	// Init LAN API Singleton
	DEBUG_ASSERTCRASH(TheLAN != nullptr, ("TheLAN is null!"));
	if (!TheLAN)
	{
		TheLAN = NEW LANAPI();
	}

	UnsignedInt localIP = TheLAN->GetLocalIP();
	UnicodeString localIPString;
	localIPString.format(L"%d.%d.%d.%d", PRINTF_IP_AS_4_INTS(localIP));

	UnicodeString name;
	name = GadgetTextEntryGetText(editPlayerName);

	LANPreferences prefs;
	prefs["UserName"] = UnicodeStringToQuotedPrintable(name);
	prefs.write();

	name.truncateTo(g_lanPlayerNameLength);
	TheLAN->RequestSetName(name);
	TheLAN->RequestGameCreate(localIPString, TRUE);
}

#if defined(IMPERIUM_HAVE_MINIUPNPC)
static void CopyDirectInviteAndHost() { directInviteMenu.accept(HostDirectConnectGame); }
#endif

void JoinDirectConnectGame()
{
	// Init LAN API Singleton

	if (!TheLAN)
	{
		TheLAN = NEW LANAPI();
	}

	UnsignedInt ipaddress = 0;
	UnicodeString ipunistring = GadgetComboBoxGetText(comboboxRemoteIP);
	AsciiString asciientry;
	asciientry.translate(ipunistring);

    if (!rts::network::parseDirectIPv4(asciientry.str(), ipaddress)
        && !rts::network::parseDirectInviteCode(asciientry.str(), ipaddress))
    {
        MessageBoxOk(TheGameText->fetch("GUI:Error"),
            UnicodeString(L"Enter an IPv4 address or an 8-character invite code."), nullptr);
        return;
    }

	UnicodeString name;
	name = GadgetTextEntryGetText(editPlayerName);

	LANPreferences prefs;
	prefs["UserName"] = UnicodeStringToQuotedPrintable(name);
	auto addresses = LoadDirectRemoteIPs(prefs, prefs.getNumRemoteIPs());
	addresses.erase(std::remove(addresses.begin(), addresses.end(), ipaddress), addresses.end());
	addresses.insert(addresses.begin(), ipaddress);
	SaveDirectRemoteIPs(prefs, addresses);
	prefs.write();
	PopulateRemoteIPComboBox(addresses);

	name.truncateTo(g_lanPlayerNameLength);
	TheLAN->RequestSetName(name);

	TheLAN->RequestGameJoinDirectConnect(ipaddress);
}

//-------------------------------------------------------------------------------------------------
/** Initialize the WOL Welcome Menu */
//-------------------------------------------------------------------------------------------------
void NetworkDirectConnectInit( WindowLayout *layout, void *userData )
{
	LANbuttonPushed = false;
	LANisShuttingDown = false;

	if (TheLAN == nullptr)
	{
		TheLAN = NEW LANAPI();
		TheLAN->init();
	}
	TheLAN->reset();

	buttonPushed = false;
	isShuttingDown = false;
	TheShell->showShellMap(TRUE);
	buttonBackID = TheNameKeyGenerator->nameToKey( "NetworkDirectConnect.wnd:ButtonBack" );
	buttonHostID = TheNameKeyGenerator->nameToKey( "NetworkDirectConnect.wnd:ButtonHost" );
	buttonJoinID = TheNameKeyGenerator->nameToKey( "NetworkDirectConnect.wnd:ButtonJoin" );
	editPlayerNameID = TheNameKeyGenerator->nameToKey( "NetworkDirectConnect.wnd:EditPlayerName" );
	comboboxRemoteIPID = TheNameKeyGenerator->nameToKey( "NetworkDirectConnect.wnd:ComboboxRemoteIP" );
	staticLocalIPID = TheNameKeyGenerator->nameToKey( "NetworkDirectConnect.wnd:StaticLocalIP" );

	buttonBack = TheWindowManager->winGetWindowFromId( nullptr,  buttonBackID);
	buttonHost = TheWindowManager->winGetWindowFromId( nullptr,	buttonHostID);
	buttonJoin = TheWindowManager->winGetWindowFromId( nullptr,	buttonJoinID);
	editPlayerName = TheWindowManager->winGetWindowFromId( nullptr,	editPlayerNameID);
	comboboxRemoteIP = TheWindowManager->winGetWindowFromId( nullptr,	comboboxRemoteIPID);
	staticLocalIP = TheWindowManager->winGetWindowFromId( nullptr, staticLocalIPID);

	// GeneralsX @bugfix Codex 08/12/2026 Keep the remote address editable with custom HUD layouts.
	comboboxRemoteIP->winHide(FALSE);
	GadgetComboBoxSetIsEditable(comboboxRemoteIP, TRUE);
	GadgetComboBoxSetLettersAndNumbersOnly(comboboxRemoteIP, FALSE);
	GadgetComboBoxSetAsciiOnly(comboboxRemoteIP, TRUE);

//	// animate controls
//	TheShell->registerWithAnimateManager(buttonBack, WIN_ANIMATION_SLIDE_LEFT, TRUE, 800);
//	TheShell->registerWithAnimateManager(buttonHost, WIN_ANIMATION_SLIDE_LEFT, TRUE, 600);
//	TheShell->registerWithAnimateManager(buttonJoin, WIN_ANIMATION_SLIDE_LEFT, TRUE, 200);
//
	LANPreferences userprefs;
	UnicodeString name;
	name = userprefs.getUserName();

	if (name.isEmpty())
	{
		name = TheGameText->fetch("GUI:Player");
	}

	GadgetTextEntrySetText(editPlayerName, name);

	PopulateRemoteIPComboBox(LoadDirectRemoteIPs(userprefs, userprefs.getNumRemoteIPs()));

	UnicodeString ipstr;

	delete TheLAN;
	TheLAN = nullptr;

	if (TheLAN == nullptr) {
//		DEBUG_ASSERTCRASH(TheLAN != nullptr, ("TheLAN is null initializing the direct connect screen."));
		TheLAN = NEW LANAPI();

        OptionPreferences prefs;
        UnsignedInt ip = prefs.getOnlineIPAddress();
        IPEnumeration interfaces;
        auto* first = interfaces.getAddresses(TRUE);
        bool available = false;
        for (auto* entry = first; entry; entry = entry->getNext()) {
            if (entry->getIP() == ip) {
                available = true;
                break;
            }
        }
        if (!available) {
            IPEnumeration defaults;
            auto* standard = defaults.getAddresses();
            ip = standard ? standard->getIP() : 0;
        }

        TheLAN->init();
        const bool bound = TheLAN->SetDirectLocalIP(ip);
        buttonHost->winEnable(bound);
#if !defined(__EMSCRIPTEN__)
        // Join resolves the guest route independently of the adapter selected for hosting.
        buttonJoin->winEnable(true);
#else
        buttonJoin->winEnable(bound);
#endif
	}

	UnsignedInt ip = TheLAN->GetLocalIP();
	ipstr.format(L"%d.%d.%d.%d", PRINTF_IP_AS_4_INTS(ip));
	GadgetStaticTextSetText(staticLocalIP, ipstr);

	TheLAN->RequestLobbyLeave(true);
	layout->hide(FALSE);
	layout->bringForward();
	TheTransitionHandler->setGroup("NetworkDirectConnectFade");


}

//-------------------------------------------------------------------------------------------------
/** This is called when a shutdown is complete for this menu */
//-------------------------------------------------------------------------------------------------
static void shutdownComplete( WindowLayout *layout )
{

	isShuttingDown = false;

	// hide the layout
	layout->hide( TRUE );

	// our shutdown is complete
	TheShell->shutdownComplete( layout );

}

//-------------------------------------------------------------------------------------------------
/** WOL Welcome Menu shutdown method */
//-------------------------------------------------------------------------------------------------
void NetworkDirectConnectShutdown( WindowLayout *layout, void *userData )
{
#if defined(IMPERIUM_HAVE_MINIUPNPC)
    if (directInviteMenu.waiting())
        directInviteMenu.cancel();
#endif

	isShuttingDown = true;

	// if we are shutting down for an immediate pop, skip the animations
	Bool popImmediate = *(Bool *)userData;
	if( popImmediate )
	{

		shutdownComplete( layout );
		return;

	}

	TheShell->reverseAnimatewindow();

	TheTransitionHandler->reverse("NetworkDirectConnectFade");
}


//-------------------------------------------------------------------------------------------------
/** WOL Welcome Menu update method */
//-------------------------------------------------------------------------------------------------
void NetworkDirectConnectUpdate( WindowLayout * layout, void *userData)
{
#if defined(IMPERIUM_HAVE_MINIUPNPC)
    if (!isShuttingDown && !LANbuttonPushed)
        directInviteMenu.poll(CopyDirectInviteAndHost, CancelDirectInvite, HostDirectConnectGame);
#endif

	// We'll only be successful if we've requested to
	if(isShuttingDown && TheShell->isAnimFinished() && TheTransitionHandler->isFinished())
		shutdownComplete(layout);
	else if (!isShuttingDown && !LANbuttonPushed && TheLAN && TheShell->isAnimFinished())
		TheLAN->update(); // Direct entry must also work without a visible LAN lobby.
}

//-------------------------------------------------------------------------------------------------
/** WOL Welcome Menu input callback */
//-------------------------------------------------------------------------------------------------
WindowMsgHandledType NetworkDirectConnectInput( GameWindow *window, UnsignedInt msg,
																			 WindowMsgData mData1, WindowMsgData mData2 )
{
	switch( msg )
	{

		// --------------------------------------------------------------------------------------------
		case GWM_CHAR:
		{
			UnsignedByte key = mData1;
			UnsignedByte state = mData2;
			if (buttonPushed)
				break;

			switch( key )
			{

				// ----------------------------------------------------------------------------------------
				case KEY_ESC:
				{

					//
					// send a simulated selected event to the parent window of the
					// back/exit button
					//
					if( BitIsSet( state, KEY_STATE_UP ) )
					{
						TheWindowManager->winSendSystemMsg( window, GBM_SELECTED,
																							(WindowMsgData)buttonBack, buttonBackID );

					}

					// don't let key fall through anywhere else
					return MSG_HANDLED;

				}

			}

		}

	}

	return MSG_IGNORED;
}

//-------------------------------------------------------------------------------------------------
/** WOL Welcome Menu window system callback */
//-------------------------------------------------------------------------------------------------
WindowMsgHandledType NetworkDirectConnectSystem( GameWindow *window, UnsignedInt msg,
														 WindowMsgData mData1, WindowMsgData mData2 )
{
	UnicodeString txtInput;

	switch( msg )
	{


		case GWM_CREATE:
			{

				break;
			}

		case GWM_DESTROY:
			{
				break;
			}

		case GWM_INPUT_FOCUS:
			{
				// if we're givin the opportunity to take the keyboard focus we must say we want it
				if( mData1 == TRUE )
					*(Bool *)mData2 = TRUE;

				return MSG_HANDLED;
			}

		case GBM_SELECTED:
			{
				if (buttonPushed)
					break;

				GameWindow *control = (GameWindow *)mData1;
				Int controlID = control->winGetWindowId();

				if ( controlID == buttonBackID )
				{
					UnicodeString name;
					name = GadgetTextEntryGetText(editPlayerName);

					LANPreferences prefs;
					prefs["UserName"] = UnicodeStringToQuotedPrintable(name);
					prefs.write();

					name.truncateTo(g_lanPlayerNameLength);
					TheLAN->RequestSetName(name);

					buttonPushed = true;
					LANbuttonPushed = true;
					TheShell->pop();
				}
				else if (controlID == buttonHostID)
                {
#if defined(IMPERIUM_HAVE_MINIUPNPC)
                    if (!directInviteMenu.waiting())
                        rts::network::DirectInviteMenu::offer(BeginDirectInvite, HostDirectConnectGame);
#else
                    HostDirectConnectGame();
#endif
				}
				else if (controlID == buttonJoinID)
                {
#if defined(IMPERIUM_HAVE_MINIUPNPC)
                    if (directInviteMenu.waiting())
                        directInviteMenu.cancel();
#endif
                    JoinDirectConnectGame();
				}
				break;
			}

		case GEM_EDIT_DONE:
			{
				break;
			}
		default:
			return MSG_IGNORED;

	}

	return MSG_HANDLED;
}
