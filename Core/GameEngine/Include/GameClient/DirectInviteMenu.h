#pragma once

// Shared adapters for the original retail Direct Connect window; no modified BIG asset required.
#include "GameClient/GadgetPushButton.h"
#include "GameClient/GameWindowManager.h"
#include "GameClient/MessageBox.h"
#include "GameNetwork/DirectInviteCode.h"
#include "GameNetwork/DirectInviteHost.h"
#include "GameNetwork/DirectIPv4.h"

#if defined(IMPERIUM_HAVE_MINIUPNPC)
#include <SDL3/SDL_clipboard.h>
#endif

namespace rts::network {

#if defined(IMPERIUM_HAVE_MINIUPNPC)
class DirectInviteMenu {
public:
    bool waiting() const { return m_waiting; }

    void start(std::uint32_t localAddress)
    {
        m_waiting = startDirectInviteHost(localAddress);
        if (!m_waiting)
            MessageBoxOk(UnicodeString(L"Internet invite"),
                UnicodeString(L"No usable local address. You can still host manually."), nullptr);
    }

    void cancel()
    {
        m_waiting = false;
        m_code = {};
        stopDirectInviteHost();
    }

    void accept(GameWinMsgBoxFunc host)
    {
        if (m_code[0] == '\0')
            return;
        const bool copied = SDL_SetClipboardText(m_code.data());
        m_code = {};
        if (copied)
            host();
        else {
            stopDirectInviteHost();
            MessageBoxOk(UnicodeString(L"Internet invite"),
                UnicodeString(L"Could not copy the code. You can retry or host manually."), nullptr);
        }
    }

    void poll(GameWinMsgBoxFunc accept, GameWinMsgBoxFunc cancel, GameWinMsgBoxFunc manual)
    {
        if (!m_waiting)
            return;
        const auto result = pollDirectInviteHost();
        if (!result)
            return;
        m_waiting = false;
        if (result->status == DirectInviteHostStatus::Ready) {
            m_code = formatDirectInviteCode(result->publicAddress);
            UnicodeString code;
            code.translate(m_code.data());
            UnicodeString body;
            body.format(L"Invite code: %ls\nGive it to your friend. They enter it instead of an IP address.", code.str());
            auto* dialog = MessageBoxYesNo(UnicodeString(L"Internet invite"), body, accept, cancel);
            label(dialog, "MessageBox.wnd:ButtonYes", L"Copy & host");
            label(dialog, "MessageBox.wnd:ButtonNo", L"Cancel");
            return;
        }

        const wchar_t* reason = L"The router did not confirm both port rules. Host manually?";
        switch (result->status) {
            case DirectInviteHostStatus::NoGateway:
                reason = L"No UPnP router found on the selected network. Host manually?";
                break;
            case DirectInviteHostStatus::InvalidInterface:
                reason = L"The selected IP is not on the router's network. Host manually?";
                break;
            case DirectInviteHostStatus::NonPublicAddress:
                reason = L"The router has no public IPv4. A code cannot bypass CGNAT or a second router. Host manually?";
                break;
            case DirectInviteHostStatus::PortInUse:
                reason = L"UDP 8086 or 8088 already has a conflicting rule. Host manually?";
                break;
            default: break;
        }
        stopDirectInviteHost();
        auto* dialog = MessageBoxYesNo(UnicodeString(L"Internet invite unavailable"),
            UnicodeString(reason), manual, cancel);
        label(dialog, "MessageBox.wnd:ButtonYes", L"Host manually");
        label(dialog, "MessageBox.wnd:ButtonNo", L"Cancel");
    }

    static void offer(GameWinMsgBoxFunc automatic, GameWinMsgBoxFunc manual)
    {
        auto* dialog = MessageBoxYesNoCancel(UnicodeString(L"Host Direct Connect"),
            UnicodeString(L"Create an internet invite? The game will ask your router to forward UDP 8086 and 8088 temporarily."),
            automatic, manual, nullptr);
        label(dialog, "MessageBox.wnd:ButtonYes", L"Internet invite");
        label(dialog, "MessageBox.wnd:ButtonNo", L"Manual");
    }

private:
    static void label(GameWindow* dialog, const char* name, const wchar_t* text)
    {
        if (dialog) {
            if (auto* button = TheWindowManager->winGetWindowFromId(dialog, TheNameKeyGenerator->nameToKey(name)))
                GadgetButtonSetText(button, UnicodeString(text));
        }
    }

    bool m_waiting = false;
    std::array<char, 9> m_code{};
};
#endif

} // namespace rts::network
