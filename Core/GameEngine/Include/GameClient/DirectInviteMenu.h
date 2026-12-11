#pragma once

// Shared adapters for the original retail Direct Connect window; no modified BIG asset required.
#include "GameClient/GadgetPushButton.h"
#include "GameClient/GameWindowManager.h"
#include "GameClient/MessageBox.h"
#include "GameNetwork/DirectInviteCode.h"
#include "GameNetwork/DirectInviteHost.h"
#include "GameNetwork/DirectIPv4.h"

#include <algorithm>
#include <array>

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
            spaceActions(dialog);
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
        spaceActions(dialog);
    }

    static void offer(GameWinMsgBoxFunc automatic, GameWinMsgBoxFunc manual)
    {
        auto* dialog = MessageBoxYesNoCancel(UnicodeString(L"Host Direct Connect"),
            UnicodeString(L"Create an internet invite? The game will ask your router to forward UDP 8086 and 8088 temporarily."),
            automatic, manual, nullptr);
        label(dialog, "MessageBox.wnd:ButtonYes", L"Internet invite");
        label(dialog, "MessageBox.wnd:ButtonNo", L"Manual");
        spaceActions(dialog);
    }

private:
    // The retail dialog reserves room for Yes/No, not full action names.
    // Use all three slots in the chooser and the full row in the two-action dialogs.
    static void spaceActions(GameWindow* dialog)
    {
        if (!dialog)
            return;
        auto* panel = TheWindowManager->winGetWindowFromId(dialog,
            TheNameKeyGenerator->nameToKey("MessageBox.wnd:MessageBoxParent"));
        if (!panel)
            return;

        std::array<GameWindow*, 3> buttons{};
        Int count = 0;
        for (const char* name : {"MessageBox.wnd:ButtonYes", "MessageBox.wnd:ButtonNo",
                                 "MessageBox.wnd:ButtonCancel"}) {
            auto* button = TheWindowManager->winGetWindowFromId(panel, TheNameKeyGenerator->nameToKey(name));
            if (button && !button->winIsHidden())
                buttons[count++] = button;
        }
        if (count < 2)
            return;

        Int panelWidth = 0, panelHeight = 0;
        panel->winGetSize(&panelWidth, &panelHeight);
        // A wider modal keeps the actions readable instead of relying on smaller text.
        // Leave the height and row position unchanged, and scale the title/body insets.
        Int dialogWidth = 0, dialogHeight = 0;
        dialog->winGetSize(&dialogWidth, &dialogHeight);
        const Int expanded = std::min<Int>(panelWidth + panelWidth * 2 / 5, dialogWidth * 9 / 10);
        if (panelWidth > 0 && expanded > panelWidth) {
            Int x = 0, y = 0;
            panel->winGetPosition(&x, &y);
            panel->winSetPosition(x - (expanded - panelWidth) / 2, y);
            panel->winSetSize(expanded, panelHeight);
            for (const char* name : {"MessageBox.wnd:StaticTextTitle", "MessageBox.wnd:StaticTextMessage"}) {
                if (auto* text = TheWindowManager->winGetWindowFromId(panel, TheNameKeyGenerator->nameToKey(name))) {
                    Int tx = 0, ty = 0, tw = 0, th = 0;
                    text->winGetPosition(&tx, &ty);
                    text->winGetSize(&tw, &th);
                    text->winSetPosition(tx * expanded / panelWidth, ty);
                    text->winSetSize(tw * expanded / panelWidth, th);
                }
            }
            panelWidth = expanded;
        }

        const Int edge = std::max<Int>(2, panelWidth / 20);
        const Int gap = std::max<Int>(2, panelWidth / 32);
        const Int usable = panelWidth - 2 * edge - (count - 1) * gap;
        if (usable < count)
            return;

        for (Int i = 0; i < count; ++i) {
            Int x = 0, y = 0, width = 0, height = 0;
            buttons[i]->winGetPosition(&x, &y);
            buttons[i]->winGetSize(&width, &height);
            const Int left = i * usable / count;
            const Int right = (i + 1) * usable / count;
            buttons[i]->winSetPosition(edge + i * gap + left, y);
            buttons[i]->winSetSize(right - left, height);
        }
    }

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
