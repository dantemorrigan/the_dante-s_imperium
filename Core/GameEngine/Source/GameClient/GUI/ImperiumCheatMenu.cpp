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

// GeneralsX @feature Antigravity 09/12/2026 Desktop-only singleplayer/skirmish cheat menu (F8).

#include "PreRTS.h"	// This must go first in EVERY cpp file in the GameEngine

#include "GameClient/ImperiumCheatMenu.h"

#if !defined(__ANDROID__) && !defined(__EMSCRIPTEN__)

#include "Common/GlobalData.h"
#include "Common/ImperiumLanguagePack.h"
#include "Common/Money.h"
#include "Common/Player.h"
#include "Common/PlayerList.h"
#include "Common/Recorder.h"
#include "Common/Science.h"
#include "Common/ThingFactory.h"
#include "Common/ThingTemplate.h"
#include "GameClient/ControlBar.h"
#include "GameClient/Display.h"
#include "GameClient/Drawable.h"
#include "GameClient/Gadget.h"
#include "GameClient/GadgetListBox.h"
#include "GameClient/GadgetPushButton.h"
#include "GameClient/GadgetStaticText.h"
#include "GameClient/GameFont.h"
#include "GameClient/GameWindow.h"
#include "GameClient/GameWindowManager.h"
#include "GameClient/GlobalLanguage.h"
#include "GameClient/InGameUI.h"
#include "GameClient/Shell.h"
#include "GameClient/View.h"
#include "GameLogic/AI.h"
#include "GameLogic/AIPathfind.h"
#include "GameLogic/ExperienceTracker.h"
#include "GameLogic/GameLogic.h"
#include "GameLogic/Module/BehaviorModule.h"
#include "GameLogic/Module/BodyModule.h"
#include "GameLogic/Module/SpecialPowerModule.h"
#include "GameLogic/Object.h"
#include "GameLogic/PartitionManager.h"
#include "GameLogic/TerrainLogic.h"
#include "GameNetwork/NetworkInterface.h"

#include <algorithm>
#include <cstring>
#include <vector>

namespace ImperiumCheatMenu
{
namespace
{
	enum SpawnerTab
	{
		TAB_TOP = 0,
		TAB_USA,
		TAB_CHINA,
		TAB_GLA,
		TAB_BUILDINGS,
		TAB_COUNT
	};

	struct CheatMenuState
	{
		GameWindow* root = nullptr;
		GameWindow* closeBtn = nullptr;
		GameWindow* statusText = nullptr;

		// General & Stars
		GameWindow* unlockAllPowersBtn = nullptr;
		GameWindow* addPointsRankBtn = nullptr;
		GameWindow* resetCooldownsBtn = nullptr;

		// Economy & Building
		GameWindow* addCash50kBtn = nullptr;
		GameWindow* addCash500kBtn = nullptr;
		GameWindow* instantBuildBtn = nullptr;
		GameWindow* freeBuildBtn = nullptr;
		GameWindow* ignorePrereqsBtn = nullptr;

		// Map & Units
		GameWindow* revealMapBtn = nullptr;
		GameWindow* healSelectedBtn = nullptr;
		GameWindow* promoteSelectedBtn = nullptr;
		GameWindow* destroyEnemyBtn = nullptr;

		// Spawner
		GameWindow* tabBtns[TAB_COUNT] = { nullptr, nullptr, nullptr, nullptr, nullptr };
		GameWindow* unitList = nullptr;
		GameWindow* spawn1Btn = nullptr;
		GameWindow* spawn5Btn = nullptr;
		GameWindow* spawnHeroBtn = nullptr;

		SpawnerTab activeTab = TAB_TOP;
		std::vector<const ThingTemplate*> listedTemplates;
	};

	CheatMenuState s_ui;

	// Palette: Deep Tactical Obsidian + Imperium Gold + Emerald Active
	Color colPanelBg()        { return GameMakeColor( 12, 18, 28, 238 ); }
	Color colHeaderBg()       { return GameMakeColor( 20, 32, 52, 248 ); }
	Color colStatusBg()       { return GameMakeColor( 15, 23, 36, 245 ); }
	Color colGoldBorder()     { return GameMakeColor( 218, 168, 52, 245 ); }
	Color colSubBorder()      { return GameMakeColor( 72, 96, 130, 210 ); }
	Color colBtnBg()          { return GameMakeColor( 26, 39, 60, 235 ); }
	Color colBtnHover()       { return GameMakeColor( 44, 66, 98, 248 ); }
	Color colBtnPressed()     { return GameMakeColor( 66, 94, 134, 255 ); }
	Color colGoldBtnBg()      { return GameMakeColor( 118, 86, 20, 240 ); }
	Color colGoldBtnHover()   { return GameMakeColor( 168, 124, 30, 255 ); }
	Color colGoldBtnPress()   { return GameMakeColor( 205, 155, 42, 255 ); }
	Color colActiveBg()       { return GameMakeColor( 22, 108, 62, 245 ); }
	Color colActiveHover()    { return GameMakeColor( 30, 142, 82, 255 ); }
	Color colActiveBorder()   { return GameMakeColor( 74, 222, 128, 255 ); }
	Color colDangerBg()       { return GameMakeColor( 128, 30, 36, 238 ); }
	Color colDangerHover()    { return GameMakeColor( 176, 42, 50, 255 ); }
	Color colDangerBorder()   { return GameMakeColor( 235, 92, 92, 245 ); }
	Color colListBg()         { return GameMakeColor( 14, 22, 35, 242 ); }
	Color colListSelBg()      { return GameMakeColor( 142, 102, 22, 235 ); }
	Color colTextWhite()      { return GameMakeColor( 238, 244, 252, 255 ); }
	Color colTextGold()       { return GameMakeColor( 252, 206, 84, 255 ); }
	Color colTextCyan()       { return GameMakeColor( 110, 218, 255, 255 ); }
	Color colTextMuted()      { return GameMakeColor( 160, 178, 204, 255 ); }
	Color colTextShadow()     { return GameMakeColor( 0, 0, 0, 220 ); }

	Bool isRussian()
	{
		return ImperiumLanguagePack::isMounted() ? TRUE : FALSE;
	}

	UnicodeString tr( const WideChar* ru, const WideChar* en )
	{
		return UnicodeString( isRussian() ? ru : en );
	}

	GameFont* pickFont( Int size, Bool bold )
	{
		if (!TheFontLibrary)
			return nullptr;

		GameFont* font = nullptr;
		if (TheGlobalLanguageData && !TheGlobalLanguageData->m_militaryCaptionFont.name.isEmpty())
		{
			font = TheFontLibrary->getFont( TheGlobalLanguageData->m_militaryCaptionFont.name, size, bold );
		}
		if (!font)
			font = TheFontLibrary->getFont( "Arial Unicode MS", size, bold );
		if (!font)
			font = TheFontLibrary->getFont( "Arial", size, bold );
		return font;
	}

	void setStatus( const UnicodeString& msg )
	{
		if (s_ui.statusText)
			GadgetStaticTextSetText( s_ui.statusText, msg );
		if (TheInGameUI)
			TheInGameUI->messageNoFormat( msg );
	}

	void styleButton( GameWindow* btn, Color bg, Color hover, Color press, Color border, Color textCol, GameFont* font )
	{
		if (!btn)
			return;
		if (font)
			btn->winSetFont( font );
		GadgetButtonSetEnabledColor( btn, bg );
		GadgetButtonSetEnabledBorderColor( btn, border );
		GadgetButtonSetEnabledSelectedColor( btn, press );
		GadgetButtonSetEnabledSelectedBorderColor( btn, colGoldBorder() );
		GadgetButtonSetHiliteColor( btn, hover );
		GadgetButtonSetHiliteBorderColor( btn, colGoldBorder() );
		GadgetButtonSetHiliteSelectedColor( btn, press );
		GadgetButtonSetHiliteSelectedBorderColor( btn, colGoldBorder() );
		btn->winSetEnabledTextColors( textCol, colTextShadow() );
		btn->winSetHiliteTextColors( colTextWhite(), colTextShadow() );
		btn->winSetDisabledTextColors( colTextMuted(), colTextShadow() );
	}

	GameWindow* makeLabel( GameWindow* parent, Int x, Int y, Int w, Int h, const UnicodeString& text, Color textCol, GameFont* font, Bool centered = FALSE, Color bg = WIN_COLOR_UNDEFINED )
	{
		WinInstanceData instData;
		instData.init();
		instData.m_style = GWS_STATIC_TEXT;
		TextData textData;
		textData.centered = centered ? 1 : 0;

		UnsignedInt status = WIN_STATUS_ENABLED | WIN_STATUS_NO_INPUT;
		GameWindow* wnd = TheWindowManager->gogoGadgetStaticText( parent, status, x, y, w, h, &instData, &textData, nullptr, TRUE );
		if (!wnd)
			return nullptr;
		if (font)
			GadgetStaticTextSetFont( wnd, font );
		GadgetStaticTextSetText( wnd, text );
		GadgetStaticTextSetEnabledColor( wnd, bg );
		GadgetStaticTextSetEnabledBorderColor( wnd, WIN_COLOR_UNDEFINED );
		wnd->winSetEnabledTextColors( textCol, colTextShadow() );
		return wnd;
	}

	GameWindow* makeButton( GameWindow* parent, Int x, Int y, Int w, Int h, const UnicodeString& text, Color bg, Color hover, Color press, Color border, Color textCol, GameFont* font )
	{
		WinInstanceData instData;
		instData.init();
		instData.m_style = GWS_PUSH_BUTTON | GWS_MOUSE_TRACK;

		GameWindow* btn = TheWindowManager->gogoGadgetPushButton( parent, WIN_STATUS_ENABLED | WIN_STATUS_BORDER, x, y, w, h, &instData, nullptr, TRUE );
		if (!btn)
			return nullptr;
		GadgetButtonSetText( btn, text );
		styleButton( btn, bg, hover, press, border, textCol, font );
		return btn;
	}

	void refreshToggleButtons()
	{
		Player* player = ThePlayerList ? ThePlayerList->getLocalPlayer() : nullptr;
		if (!player)
			return;

		GameFont* btnFont = pickFont( 10, FALSE );

		auto updateToggle = [&]( GameWindow* btn, Bool on, const WideChar* ruOn, const WideChar* ruOff, const WideChar* enOn, const WideChar* enOff )
		{
			if (!btn)
				return;
			GadgetButtonSetText( btn, on ? tr( ruOn, enOn ) : tr( ruOff, enOff ) );
			if (on)
				styleButton( btn, colActiveBg(), colActiveHover(), colActiveHover(), colActiveBorder(), colTextWhite(), btnFont );
			else
				styleButton( btn, colBtnBg(), colBtnHover(), colBtnPressed(), colSubBorder(), colTextWhite(), btnFont );
		};

		updateToggle( s_ui.instantBuildBtn, player->buildsInstantly(),
			L"Мгновенная стройка: ВКЛ", L"Мгновенная стройка: ВЫКЛ",
			L"Instant Build: ON", L"Instant Build: OFF" );

		updateToggle( s_ui.freeBuildBtn, player->buildsForFree(),
			L"Бесплатная стройка: ВКЛ", L"Бесплатная стройка: ВЫКЛ",
			L"Free Build: ON", L"Free Build: OFF" );

		updateToggle( s_ui.ignorePrereqsBtn, player->ignoresPrereqs(),
			L"Без требований тех.: ВКЛ", L"Без требований тех.: ВЫКЛ",
			L"Ignore Prereqs: ON", L"Ignore Prereqs: OFF" );
	}

	void refreshTabStyles()
	{
		GameFont* tabFont = pickFont( 10, TRUE );
		for (Int i = 0; i < TAB_COUNT; ++i)
		{
			if (!s_ui.tabBtns[i])
				continue;
			if (i == static_cast<Int>( s_ui.activeTab ))
				styleButton( s_ui.tabBtns[i], colGoldBtnBg(), colGoldBtnHover(), colGoldBtnPress(), colGoldBorder(), colTextWhite(), tabFont );
			else
				styleButton( s_ui.tabBtns[i], colBtnBg(), colBtnHover(), colBtnPressed(), colSubBorder(), colTextMuted(), tabFont );
		}
	}

	Bool isSpawnableUnit( const ThingTemplate* tmpl )
	{
		if (!tmpl)
			return FALSE;
		if (tmpl->getDisplayName().isEmpty())
			return FALSE;
		if (tmpl->isKindOf( KINDOF_PROJECTILE ) || tmpl->isKindOf( KINDOF_INERT ) || tmpl->isKindOf( KINDOF_SHRUBBERY ))
			return FALSE;
		if (tmpl->isKindOf( KINDOF_VEHICLE ) || tmpl->isKindOf( KINDOF_INFANTRY ) || tmpl->isKindOf( KINDOF_AIRCRAFT ))
		{
			// Filter out campaign/prop variants with 0 build cost
			return tmpl->isBuildableItem();
		}
		return FALSE;
	}

	Bool isSpawnableStructure( const ThingTemplate* tmpl )
	{
		if (!tmpl)
			return FALSE;
		if (tmpl->getDisplayName().isEmpty())
			return FALSE;
		if (!tmpl->isKindOf( KINDOF_STRUCTURE ))
			return FALSE;
		if (tmpl->isKindOf( KINDOF_TECH_BUILDING ) || tmpl->isKindOf( KINDOF_INERT ))
			return FALSE;
		return tmpl->isBuildableItem();
	}

	Bool sideMatches( const AsciiString& side, const char* prefix )
	{
		if (side.isEmpty() || !prefix)
			return FALSE;
		const size_t len = std::strlen( prefix );
		if (side.getLength() < static_cast<Int>( len ))
			return FALSE;
		return std::strncmp( side.str(), prefix, len ) == 0;
	}

	void populateUnitList( SpawnerTab tab )
	{
		s_ui.activeTab = tab;
		refreshTabStyles();

		if (!s_ui.unitList || !TheThingFactory)
			return;

		GadgetListBoxReset( s_ui.unitList );
		s_ui.listedTemplates.clear();

		if (tab == TAB_TOP)
		{
			// Curated iconic units across USA, China, GLA, and Zero Hour Generals
			static const char* const kTopUnits[] =
			{
				"ChinaTankOverlord",
				"Nuke_ChinaTankOverlord",
				"Tank_ChinaTankEmperor",
				"ChinaVehicleHelix",
				"ChinaVehicleNukeLauncher",
				"ChinaVehicleInfernoCannon",
				"ChinaTankDragon",
				"ChinaTankBattleMaster",
				"ChinaJetMIG",
				"ChinaInfantryBlackLotus",
				"AmericaTankPaladin",
				"AmericaTankCrusader",
				"AmericaVehicleTomahawk",
				"AmericaVehicleHumvee",
				"AmericaVehicleMicrowave",
				"AmericaJetComanche",
				"AmericaJetAurora",
				"SupW_AmericaJetAurora",
				"AmericaJetRaptor",
				"AirF_AmericaJetRaptor",
				"AmericaInfantryColonelBurton",
				"GLATankMarauder",
				"GLATankScorpion",
				"GLAVehicleQuadCannon",
				"GLAVehicleRocketBuggy",
				"GLAVehicleScudLauncher",
				"GLAVehicleBattleBus",
				"GLAVehicleBombTruck",
				"GLAInfantryJarmenKell",
				"GLAInfantryAngryMobNexus",
				"AmericaVehicleDozer",
				"ChinaVehicleDozer",
				"GLAInfantryWorker"
			};

			for (const char* name : kTopUnits)
			{
				const ThingTemplate* tmpl = TheThingFactory->findTemplate( AsciiString( name ) );
				if (tmpl && !tmpl->getDisplayName().isEmpty())
					s_ui.listedTemplates.push_back( tmpl );
			}
		}
		else
		{
			for (const ThingTemplate* tmpl = TheThingFactory->firstTemplate(); tmpl != nullptr; tmpl = tmpl->friend_getNextTemplate())
			{
				const AsciiString& side = tmpl->getDefaultOwningSide();
				Bool match = FALSE;
				switch (tab)
				{
					case TAB_USA:
						match = isSpawnableUnit( tmpl ) && sideMatches( side, "America" );
						break;
					case TAB_CHINA:
						match = isSpawnableUnit( tmpl ) && sideMatches( side, "China" );
						break;
					case TAB_GLA:
						match = isSpawnableUnit( tmpl ) && sideMatches( side, "GLA" );
						break;
					case TAB_BUILDINGS:
						match = isSpawnableStructure( tmpl ) &&
							(sideMatches( side, "America" ) || sideMatches( side, "China" ) || sideMatches( side, "GLA" ));
						break;
					default:
						break;
				}
				if (match)
					s_ui.listedTemplates.push_back( tmpl );
			}

			std::sort( s_ui.listedTemplates.begin(), s_ui.listedTemplates.end(),
				[]( const ThingTemplate* a, const ThingTemplate* b )
				{
					return a->getDisplayName().compareNoCase( b->getDisplayName() ) < 0;
				} );
		}

		// Ensure list capacity fits all entries
		const Int count = static_cast<Int>( s_ui.listedTemplates.size() );
		GadgetListBoxSetListLength( s_ui.unitList, count > 16 ? count + 4 : 20 );

		Player* localPlayer = ThePlayerList ? ThePlayerList->getLocalPlayer() : nullptr;
		for (Int i = 0; i < count; ++i)
		{
			const ThingTemplate* tmpl = s_ui.listedTemplates[i];
			const Int cost = localPlayer ? tmpl->calcCostToBuild( localPlayer ) : 0;
			UnicodeString line;
			if (cost > 0)
				line.format( L"%ls  ($%d)", tmpl->getDisplayName().str(), cost );
			else
				line = tmpl->getDisplayName();

			Color rowCol = colTextWhite();
			if (tmpl->isKindOf( KINDOF_HERO ))
				rowCol = colTextGold();
			else if (tmpl->isKindOf( KINDOF_FS_SUPERWEAPON ))
				rowCol = colTextCyan();

			GadgetListBoxAddEntryText( s_ui.unitList, line, rowCol, i, 0 );
		}

		if (count > 0)
			GadgetListBoxSetSelected( s_ui.unitList, 0 );
	}

	// Cheat actions ----------------------------------------------------------

	void actionUnlockAllGeneralPowers()
	{
		if (!isAllowed())
			return;
		Player* player = ThePlayerList->getLocalPlayer();
		if (!player || !TheScienceStore)
			return;

		// Max general rank (5 stars) + generous science purchase points
		player->setRankLevel( 5 );
		if (player->getSciencePurchasePoints() < 50)
			player->addSciencePurchasePoints( 50 );

		Int unlockedCount = 0;
		// Iterate multiple passes so chained multi-tier sciences (Lvl 1 -> 2 -> 3) unlock in one click
		for (Int pass = 0; pass < 6; ++pass)
		{
			ScienceVec purchasable;
			ScienceVec potentiallyPurchasable;
			TheScienceStore->getPurchasableSciences( player, purchasable, potentiallyPurchasable );

			Bool unlockedAny = FALSE;
			for (ScienceType st : purchasable)
			{
				if (!player->hasScience( st ) && player->grantScience( st ))
				{
					++unlockedCount;
					unlockedAny = TRUE;
				}
			}
			if (!unlockedAny)
				break;
		}

		if (TheControlBar)
		{
			TheControlBar->markUIDirty();
			TheControlBar->updatePurchaseScience();
		}

		UnicodeString msg;
		if (isRussian())
			msg.format( L"Звание 5*! Открыто способностей генерала: %d", unlockedCount );
		else
			msg.format( L"Rank 5! Unlocked %d General Powers", unlockedCount );
		setStatus( msg );
	}

	void actionAddGeneralPointsAndRank()
	{
		if (!isAllowed())
			return;
		Player* player = ThePlayerList->getLocalPlayer();
		if (!player)
			return;

		player->setRankLevel( 5 );
		player->addSciencePurchasePoints( 50 );

		if (TheControlBar)
		{
			TheControlBar->markUIDirty();
			TheControlBar->updatePurchaseScience();
		}

		UnicodeString msg;
		if (isRussian())
			msg.format( L"Звание 5* и +50 очков генерала (всего: %d)", player->getSciencePurchasePoints() );
		else
			msg.format( L"Rank 5 & +50 General Points (total: %d)", player->getSciencePurchasePoints() );
		setStatus( msg );
	}

	struct ResetCooldownContext
	{
		Player* player;
		UnsignedInt now;
		Int resetCount;
	};

	void resetObjectCooldownsCallback( Object* obj, void* userData )
	{
		if (!obj || !userData)
			return;
		ResetCooldownContext* ctx = static_cast<ResetCooldownContext*>( userData );
		for (BehaviorModule** m = obj->getBehaviorModules(); *m; ++m)
		{
			SpecialPowerModuleInterface* sp = (*m)->getSpecialPower();
			if (!sp)
				continue;
			sp->setReadyFrame( ctx->now );
			if (sp->getSpecialPowerTemplate())
				ctx->player->expressSpecialPowerReadyFrame( sp->getSpecialPowerTemplate(), ctx->now );
			++ctx->resetCount;
		}
	}

	void actionResetAllCooldowns()
	{
		if (!isAllowed())
			return;
		Player* player = ThePlayerList->getLocalPlayer();
		if (!player)
			return;

		ResetCooldownContext ctx;
		ctx.player = player;
		ctx.now = TheGameLogic->getFrame();
		ctx.resetCount = 0;

		player->iterateObjects( resetObjectCooldownsCallback, &ctx );
		if (TheControlBar)
			TheControlBar->markUIDirty();

		UnicodeString msg;
		if (isRussian())
			msg.format( L"Сброшено таймеров супероружия и абилок: %d", ctx.resetCount );
		else
			msg.format( L"Reset %d Superweapon & Power cooldowns", ctx.resetCount );
		setStatus( msg );
	}

	void actionAddCash( UnsignedInt amount )
	{
		if (!isAllowed())
			return;
		Player* player = ThePlayerList->getLocalPlayer();
		if (!player || !player->getMoney())
			return;

		player->getMoney()->deposit( amount );

		UnicodeString msg;
		if (isRussian())
			msg.format( L"Добавлено +$%u (баланс: $%u)", amount, player->getMoney()->countMoney() );
		else
			msg.format( L"Added +$%u (balance: $%u)", amount, player->getMoney()->countMoney() );
		setStatus( msg );
	}

	void actionRevealMap()
	{
		if (!isAllowed())
			return;
		Player* player = ThePlayerList->getLocalPlayer();
		if (!player || !ThePartitionManager)
			return;

		ThePartitionManager->revealMapForPlayerPermanently( player->getPlayerIndex() );
		setStatus( tr( L"Вся карта открыта (туман войны убран)", L"Entire map permanently revealed" ) );
	}

	void actionHealSelected()
	{
		if (!isAllowed() || !TheInGameUI)
			return;
		const DrawableList* selected = TheInGameUI->getAllSelectedDrawables();
		if (!selected || selected->empty())
		{
			setStatus( tr( L"Сначала выделите юниты или здания", L"Select units or buildings first" ) );
			return;
		}

		Int healed = 0;
		for (Drawable* draw : *selected)
		{
			Object* obj = draw ? draw->getObject() : nullptr;
			if (!obj || obj->isEffectivelyDead())
				continue;
			BodyModuleInterface* body = obj->getBodyModule();
			if (body)
			{
				Real maxHp = body->getMaxHealth();
				if (maxHp > 0.0f)
				{
					obj->attemptHealing( maxHp, nullptr );
					++healed;
				}
			}
		}

		UnicodeString msg;
		if (isRussian())
			msg.format( L"Вылечено объектов до 100%% HP: %d", healed );
		else
			msg.format( L"Healed %d selected objects to 100%% HP", healed );
		setStatus( msg );
	}

	void actionPromoteSelected()
	{
		if (!isAllowed() || !TheInGameUI)
			return;
		const DrawableList* selected = TheInGameUI->getAllSelectedDrawables();
		if (!selected || selected->empty())
		{
			setStatus( tr( L"Сначала выделите юниты для повышения", L"Select units to promote first" ) );
			return;
		}

		Int promoted = 0;
		for (Drawable* draw : *selected)
		{
			Object* obj = draw ? draw->getObject() : nullptr;
			if (!obj || obj->isEffectivelyDead())
				continue;
			ExperienceTracker* exp = obj->getExperienceTracker();
			if (exp && exp->isTrainable())
			{
				exp->setVeterancyLevel( LEVEL_HEROIC, TRUE );
				++promoted;
			}
		}

		UnicodeString msg;
		if (isRussian())
			msg.format( L"Повышено до звания Героя (***): %d", promoted );
		else
			msg.format( L"Promoted %d selected units to Heroic", promoted );
		setStatus( msg );
	}

	void actionDestroySelectedEnemies()
	{
		if (!isAllowed() || !TheInGameUI)
			return;
		Player* localPlayer = ThePlayerList->getLocalPlayer();
		const DrawableList* selected = TheInGameUI->getAllSelectedDrawables();
		if (!localPlayer || !selected || selected->empty())
		{
			setStatus( tr( L"Выделите вражеский юнит или здание", L"Select an enemy unit or building first" ) );
			return;
		}

		// Copy list first because kill() modifies selection
		std::vector<Object*> targets;
		for (Drawable* draw : *selected)
		{
			Object* obj = draw ? draw->getObject() : nullptr;
			if (obj && !obj->isEffectivelyDead() && obj->getControllingPlayer() != localPlayer)
				targets.push_back( obj );
		}

		if (targets.empty())
		{
			setStatus( tr( L"Среди выделенных нет врагов (свои юниты защищены)", L"No enemy objects selected (friendly units protected)" ) );
			return;
		}

		for (Object* obj : targets)
			obj->kill();

		UnicodeString msg;
		if (isRussian())
			msg.format( L"Уничтожено вражеских объектов: %d", static_cast<Int>( targets.size() ) );
		else
			msg.format( L"Destroyed %d selected enemy objects", static_cast<Int>( targets.size() ) );
		setStatus( msg );
	}

	void actionSpawnSelected( Int count, Bool heroic )
	{
		if (!isAllowed() || !s_ui.unitList || !TheThingFactory || !TheTacticalView)
			return;

		Int selectedIndex = -1;
		GadgetListBoxGetSelected( s_ui.unitList, &selectedIndex );
		if (selectedIndex < 0 || selectedIndex >= static_cast<Int>( s_ui.listedTemplates.size() ))
		{
			setStatus( tr( L"Выберите юнит или здание из списка справа", L"Select a unit or building from the list" ) );
			return;
		}

		const ThingTemplate* tmpl = s_ui.listedTemplates[selectedIndex];
		Player* player = ThePlayerList->getLocalPlayer();
		if (!tmpl || !player || !player->getDefaultTeam())
			return;

		Coord3D center = TheTacticalView->getPosition();

		Int spawned = 0;
		for (Int i = 0; i < count; ++i)
		{
			Coord3D spawnPos = center;
			if (ThePartitionManager)
			{
				FindPositionOptions options;
				options.minRadius = (i == 0) ? 0.0f : 25.0f;
				options.maxRadius = 180.0f;
				options.flags = FPF_NONE;
				Coord3D found;
				if (ThePartitionManager->findPositionAround( &center, &options, &found ))
					spawnPos = found;
			}

			if (TheTerrainLogic)
				spawnPos.z = TheTerrainLogic->getGroundHeight( spawnPos.x, spawnPos.y );

			Object* obj = TheThingFactory->newObject( tmpl, player->getDefaultTeam() );
			if (!obj)
				continue;

			obj->setPosition( &spawnPos );
			obj->setOrientation( 0.0f );

			if (obj->isKindOf( KINDOF_STRUCTURE ) && TheAI && TheAI->pathfinder())
				TheAI->pathfinder()->addObjectToPathfindMap( obj );

			if (heroic)
			{
				ExperienceTracker* exp = obj->getExperienceTracker();
				if (exp && exp->isTrainable())
					exp->setVeterancyLevel( LEVEL_HEROIC, FALSE );
			}

			++spawned;
		}

		UnicodeString msg;
		if (isRussian())
		{
			if (heroic)
				msg.format( L"Заспавнено: %ls x%d (Герой)", tmpl->getDisplayName().str(), spawned );
			else
				msg.format( L"Заспавнено: %ls x%d", tmpl->getDisplayName().str(), spawned );
		}
		else
		{
			if (heroic)
				msg.format( L"Spawned: %ls x%d (Heroic)", tmpl->getDisplayName().str(), spawned );
			else
				msg.format( L"Spawned: %ls x%d", tmpl->getDisplayName().str(), spawned );
		}
		setStatus( msg );
	}

	WindowMsgHandledType cheatMenuSystemCallback( GameWindow* window, UnsignedInt msg, WindowMsgData mData1, WindowMsgData mData2 )
	{
		(void)window;
		(void)mData2;

		if (msg == GLM_DOUBLE_CLICKED)
		{
			GameWindow* control = reinterpret_cast<GameWindow*>( mData1 );
			if (control == s_ui.unitList)
			{
				actionSpawnSelected( 1, FALSE );
				return MSG_HANDLED;
			}
		}

		if (msg != GBM_SELECTED)
			return MSG_IGNORED;

		GameWindow* control = reinterpret_cast<GameWindow*>( mData1 );
		if (!control)
			return MSG_IGNORED;

		if (control == s_ui.closeBtn)
		{
			close();
			return MSG_HANDLED;
		}

		if (!isAllowed())
		{
			close();
			return MSG_HANDLED;
		}

		Player* player = ThePlayerList->getLocalPlayer();
		if (!player)
			return MSG_HANDLED;

		if (control == s_ui.unlockAllPowersBtn)
			actionUnlockAllGeneralPowers();
		else if (control == s_ui.addPointsRankBtn)
			actionAddGeneralPointsAndRank();
		else if (control == s_ui.resetCooldownsBtn)
			actionResetAllCooldowns();
		else if (control == s_ui.addCash50kBtn)
			actionAddCash( 50000 );
		else if (control == s_ui.addCash500kBtn)
			actionAddCash( 500000 );
		else if (control == s_ui.instantBuildBtn)
		{
			player->toggleInstantBuild();
			refreshToggleButtons();
			setStatus( player->buildsInstantly()
				? tr( L"Мгновенная стройка: ВКЛЮЧЕНА", L"Instant Build: ENABLED" )
				: tr( L"Мгновенная стройка: ВЫКЛЮЧЕНА", L"Instant Build: DISABLED" ) );
		}
		else if (control == s_ui.freeBuildBtn)
		{
			player->toggleFreeBuild();
			refreshToggleButtons();
			setStatus( player->buildsForFree()
				? tr( L"Бесплатная стройка: ВКЛЮЧЕНА", L"Free Build: ENABLED" )
				: tr( L"Бесплатная стройка: ВЫКЛЮЧЕНА", L"Free Build: DISABLED" ) );
		}
		else if (control == s_ui.ignorePrereqsBtn)
		{
			player->toggleIgnorePrereqs();
			refreshToggleButtons();
			if (TheControlBar)
				TheControlBar->markUIDirty();
			setStatus( player->ignoresPrereqs()
				? tr( L"Игнорирование требований: ВКЛЮЧЕНО", L"Ignore Prereqs: ENABLED" )
				: tr( L"Игнорирование требований: ВЫКЛЮЧЕНО", L"Ignore Prereqs: DISABLED" ) );
		}
		else if (control == s_ui.revealMapBtn)
			actionRevealMap();
		else if (control == s_ui.healSelectedBtn)
			actionHealSelected();
		else if (control == s_ui.promoteSelectedBtn)
			actionPromoteSelected();
		else if (control == s_ui.destroyEnemyBtn)
			actionDestroySelectedEnemies();
		else if (control == s_ui.spawn1Btn)
			actionSpawnSelected( 1, FALSE );
		else if (control == s_ui.spawn5Btn)
			actionSpawnSelected( 5, FALSE );
		else if (control == s_ui.spawnHeroBtn)
			actionSpawnSelected( 1, TRUE );
		else
		{
			for (Int i = 0; i < TAB_COUNT; ++i)
			{
				if (control == s_ui.tabBtns[i])
				{
					populateUnitList( static_cast<SpawnerTab>( i ) );
					return MSG_HANDLED;
				}
			}
		}

		return MSG_HANDLED;
	}

	void buildWindow()
	{
		if (s_ui.root || !TheWindowManager || !TheDisplay)
			return;

		const Int screenW = static_cast<Int>( TheDisplay->getWidth() );
		const Int screenH = static_cast<Int>( TheDisplay->getHeight() );

		const Int panelW = (screenW >= 780) ? 740 : (screenW - 24);
		const Int panelH = (screenH >= 580) ? 548 : (screenH - 24);
		const Int panelX = (screenW - panelW) / 2;
		const Int panelY = (screenH - panelH) / 2;

		GameFont* titleFont = pickFont( 13, TRUE );
		GameFont* sectionFont = pickFont( 10, TRUE );
		GameFont* btnFont = pickFont( 10, FALSE );
		GameFont* btnBoldFont = pickFont( 10, TRUE );
		GameFont* listFont = pickFont( 10, FALSE );

		// Root panel
		s_ui.root = TheWindowManager->winCreate(
			nullptr,
			WIN_STATUS_ENABLED | WIN_STATUS_DRAGGABLE | WIN_STATUS_BORDER | WIN_STATUS_ABOVE,
			panelX, panelY, panelW, panelH,
			cheatMenuSystemCallback, nullptr );
		if (!s_ui.root)
			return;

		s_ui.root->winSetEnabledColor( 0, colPanelBg() );
		s_ui.root->winSetEnabledBorderColor( 0, colGoldBorder() );

		// Header bar
		const Int headerH = 38;
		GameWindow* header = TheWindowManager->winCreate(
			s_ui.root,
			WIN_STATUS_ENABLED | WIN_STATUS_NO_INPUT | WIN_STATUS_BORDER,
			1, 1, panelW - 2, headerH,
			nullptr, nullptr );
		if (header)
		{
			header->winSetEnabledColor( 0, colHeaderBg() );
			header->winSetEnabledBorderColor( 0, colGoldBorder() );
		}

		makeLabel( s_ui.root, 14, 7, panelW - 60, 26,
			tr( L"IMPERIUM  //  ЧИТ-МЕНЮ  (СКИРМИШ / ОДИНОЧНАЯ)", L"IMPERIUM  //  CHEAT MENU  (SKIRMISH / SINGLEPLAYER)" ),
			colTextGold(), titleFont, FALSE );

		s_ui.closeBtn = makeButton( s_ui.root, panelW - 36, 6, 28, 26,
			UnicodeString( L"X" ), colDangerBg(), colDangerHover(), colDangerHover(), colDangerBorder(), colTextWhite(), btnBoldFont );

		// Layout metrics
		const Int pad = 14;
		const Int colGap = 14;
		const Int leftW = (panelW - pad * 2 - colGap) * 47 / 100;
		const Int rightX = pad + leftW + colGap;
		const Int rightW = panelW - pad - rightX;
		const Int btnH = 29;
		const Int btnGap = 6;
		const Int secH = 20;

		// =====================================================================
		// LEFT COLUMN: GENERAL & STARS, ECONOMY & BUILDING, MAP & UNITS
		// =====================================================================
		Int y = headerH + 10;

		// Section 1: General & Stars
		makeLabel( s_ui.root, pad, y, leftW, secH,
			tr( L"[ ГЕНЕРАЛ И МЕНЮ ЗВЁЗДОЧЕК ]", L"[ GENERAL & STARS MENU ]" ),
			colTextGold(), sectionFont, FALSE );
		y += secH + 4;

		s_ui.unlockAllPowersBtn = makeButton( s_ui.root, pad, y, leftW, btnH + 3,
			tr( L"* Открыть ВСЕ способности и 5*", L"* Unlock ALL Powers & Rank 5" ),
			colGoldBtnBg(), colGoldBtnHover(), colGoldBtnPress(), colGoldBorder(), colTextWhite(), btnBoldFont );
		y += (btnH + 3) + btnGap;

		s_ui.addPointsRankBtn = makeButton( s_ui.root, pad, y, leftW, btnH,
			tr( L"+50 очков генерала и звание 5*", L"+50 General Points & Rank 5" ),
			colBtnBg(), colBtnHover(), colBtnPressed(), colSubBorder(), colTextWhite(), btnFont );
		y += btnH + btnGap;

		s_ui.resetCooldownsBtn = makeButton( s_ui.root, pad, y, leftW, btnH,
			tr( L"Сбросить КД супероружия и абилок", L"Reset Superweapon & Power CDs" ),
			colBtnBg(), colBtnHover(), colBtnPressed(), colSubBorder(), colTextCyan(), btnFont );
		y += btnH + 12;

		// Section 2: Economy & Building
		makeLabel( s_ui.root, pad, y, leftW, secH,
			tr( L"[ РЕСУРСЫ И СТРОИТЕЛЬСТВО ]", L"[ ECONOMY & BUILDING ]" ),
			colTextGold(), sectionFont, FALSE );
		y += secH + 4;

		const Int halfW = (leftW - btnGap) / 2;
		s_ui.addCash50kBtn = makeButton( s_ui.root, pad, y, halfW, btnH,
			UnicodeString( L"+$50 000" ),
			colBtnBg(), colBtnHover(), colBtnPressed(), colGoldBorder(), colTextGold(), btnBoldFont );
		s_ui.addCash500kBtn = makeButton( s_ui.root, pad + halfW + btnGap, y, leftW - halfW - btnGap, btnH,
			UnicodeString( L"+$500 000" ),
			colBtnBg(), colBtnHover(), colBtnPressed(), colGoldBorder(), colTextGold(), btnBoldFont );
		y += btnH + btnGap;

		s_ui.instantBuildBtn = makeButton( s_ui.root, pad, y, leftW, btnH,
			tr( L"Мгновенная стройка: ВЫКЛ", L"Instant Build: OFF" ),
			colBtnBg(), colBtnHover(), colBtnPressed(), colSubBorder(), colTextWhite(), btnFont );
		y += btnH + btnGap;

		s_ui.freeBuildBtn = makeButton( s_ui.root, pad, y, leftW, btnH,
			tr( L"Бесплатная стройка: ВЫКЛ", L"Free Build: OFF" ),
			colBtnBg(), colBtnHover(), colBtnPressed(), colSubBorder(), colTextWhite(), btnFont );
		y += btnH + btnGap;

		s_ui.ignorePrereqsBtn = makeButton( s_ui.root, pad, y, leftW, btnH,
			tr( L"Без требований тех.: ВЫКЛ", L"Ignore Prereqs: OFF" ),
			colBtnBg(), colBtnHover(), colBtnPressed(), colSubBorder(), colTextWhite(), btnFont );
		y += btnH + 12;

		// Section 3: Map & Selected Units
		makeLabel( s_ui.root, pad, y, leftW, secH,
			tr( L"[ КАРТА И ВЫДЕЛЕННЫЕ ЮНИТЫ ]", L"[ MAP & SELECTED UNITS ]" ),
			colTextGold(), sectionFont, FALSE );
		y += secH + 4;

		s_ui.revealMapBtn = makeButton( s_ui.root, pad, y, leftW, btnH,
			tr( L"Открыть всю карту (без тумана)", L"Reveal Entire Map (No Shroud)" ),
			colBtnBg(), colBtnHover(), colBtnPressed(), colSubBorder(), colTextWhite(), btnFont );
		y += btnH + btnGap;

		s_ui.healSelectedBtn = makeButton( s_ui.root, pad, y, leftW, btnH,
			tr( L"Вылечить выделенных (100% HP)", L"Heal Selected (100% HP)" ),
			colBtnBg(), colBtnHover(), colBtnPressed(), colSubBorder(), colTextWhite(), btnFont );
		y += btnH + btnGap;

		s_ui.promoteSelectedBtn = makeButton( s_ui.root, pad, y, leftW, btnH,
			tr( L"Повысить выделенных до Героя", L"Promote Selected to Heroic" ),
			colBtnBg(), colBtnHover(), colBtnPressed(), colSubBorder(), colTextGold(), btnFont );
		y += btnH + btnGap;

		s_ui.destroyEnemyBtn = makeButton( s_ui.root, pad, y, leftW, btnH,
			tr( L"Уничтожить выделенного врага", L"Destroy Selected Enemies" ),
			colDangerBg(), colDangerHover(), colDangerHover(), colDangerBorder(), colTextWhite(), btnFont );

		// =====================================================================
		// RIGHT COLUMN: UNIT & BUILDING SPAWNER
		// =====================================================================
		Int ry = headerH + 10;

		makeLabel( s_ui.root, rightX, ry, rightW, secH,
			tr( L"[ СПАВН В ЦЕНТРЕ КАМЕРЫ ]", L"[ SPAWN AT CAMERA CENTER ]" ),
			colTextGold(), sectionFont, FALSE );
		ry += secH + 4;

		// 5 category tabs
		const WideChar* ruTabs[TAB_COUNT] = { L"Топ", L"США", L"Китай", L"ГЛА", L"Здания" };
		const WideChar* enTabs[TAB_COUNT] = { L"Top", L"USA", L"China", L"GLA", L"Bldgs" };
		const Int tabGap = 4;
		const Int tabW = (rightW - tabGap * (TAB_COUNT - 1)) / TAB_COUNT;
		const Int tabH = 26;
		for (Int i = 0; i < TAB_COUNT; ++i)
		{
			const Int tx = rightX + i * (tabW + tabGap);
			const Int tw = (i == TAB_COUNT - 1) ? (rightX + rightW - tx) : tabW;
			s_ui.tabBtns[i] = makeButton( s_ui.root, tx, ry, tw, tabH,
				tr( ruTabs[i], enTabs[i] ),
				colBtnBg(), colBtnHover(), colBtnPressed(), colSubBorder(), colTextWhite(), sectionFont );
		}
		ry += tabH + 8;

		// Unit ListBox
		const Int statusH = 30;
		const Int spawnBarH = 34;
		const Int listH = panelH - statusH - 12 - spawnBarH - 8 - ry;

		ListboxData listData;
		std::memset( &listData, 0, sizeof( listData ) );
		listData.listLength = 200;
		listData.autoScroll = 0;
		listData.scrollIfAtEnd = FALSE;
		listData.autoPurge = 0;
		listData.scrollBar = 1;
		listData.multiSelect = 0;
		listData.forceSelect = 1;
		listData.columns = 1;
		listData.columnWidth = nullptr;

		WinInstanceData listInst;
		listInst.init();
		listInst.m_style = GWS_SCROLL_LISTBOX | GWS_MOUSE_TRACK;

		s_ui.unitList = TheWindowManager->gogoGadgetListBox(
			s_ui.root,
			WIN_STATUS_ENABLED | WIN_STATUS_BORDER,
			rightX, ry, rightW, listH > 120 ? listH : 120,
			&listInst, &listData, nullptr, TRUE );

		if (s_ui.unitList)
		{
			if (listFont)
				GadgetListBoxSetFont( s_ui.unitList, listFont );
			GadgetListBoxSetColors( s_ui.unitList,
				colListBg(), colSubBorder(),
				colListSelBg(), colGoldBorder(),
				colListBg(), colSubBorder(),
				colListBg(), colSubBorder(),
				colListBg(), colGoldBorder(),
				colListSelBg(), colGoldBorder() );
		}

		// Spawn action buttons below list
		const Int spawnY = ry + (listH > 120 ? listH : 120) + 8;
		const Int sGap = 6;
		const Int sW = (rightW - sGap * 2) / 3;

		s_ui.spawn1Btn = makeButton( s_ui.root, rightX, spawnY, sW, spawnBarH,
			tr( L"Спавн x1", L"Spawn x1" ),
			colGoldBtnBg(), colGoldBtnHover(), colGoldBtnPress(), colGoldBorder(), colTextWhite(), btnBoldFont );

		s_ui.spawn5Btn = makeButton( s_ui.root, rightX + sW + sGap, spawnY, sW, spawnBarH,
			tr( L"Спавн x5", L"Spawn x5" ),
			colGoldBtnBg(), colGoldBtnHover(), colGoldBtnPress(), colGoldBorder(), colTextWhite(), btnBoldFont );

		s_ui.spawnHeroBtn = makeButton( s_ui.root, rightX + (sW + sGap) * 2, spawnY, rightW - (sW + sGap) * 2, spawnBarH,
			tr( L"x1 Герой", L"x1 Heroic" ),
			colActiveBg(), colActiveHover(), colActiveHover(), colActiveBorder(), colTextWhite(), btnBoldFont );

		// =====================================================================
		// BOTTOM STATUS BAR
		// =====================================================================
		const Int statusY = panelH - statusH - 1;
		GameWindow* statusBg = TheWindowManager->winCreate(
			s_ui.root,
			WIN_STATUS_ENABLED | WIN_STATUS_NO_INPUT | WIN_STATUS_BORDER,
			1, statusY, panelW - 2, statusH,
			nullptr, nullptr );
		if (statusBg)
		{
			statusBg->winSetEnabledColor( 0, colStatusBg() );
			statusBg->winSetEnabledBorderColor( 0, colSubBorder() );
		}

		s_ui.statusText = makeLabel( s_ui.root, 12, statusY + 5, panelW - 180, 20,
			tr( L"Готово. Двойной клик по списку = быстрый спавн x1", L"Ready. Double-click list item to quick-spawn x1" ),
			colTextCyan(), btnFont, FALSE );

		makeLabel( s_ui.root, panelW - 165, statusY + 5, 152, 20,
			tr( L"[F8 / Esc] Закрыть", L"[F8 / Esc] Close" ),
			colTextMuted(), btnFont, TRUE );

		refreshToggleButtons();
		populateUnitList( s_ui.activeTab );
		s_ui.root->winBringToTop();
	}
} // anonymous namespace

Bool isAllowed()
{
	if (!TheGameLogic || !ThePlayerList || !TheWindowManager || !TheDisplay)
		return FALSE;
	if (TheShell && TheShell->isShellActive())
		return FALSE;
	if (TheNetwork != nullptr || TheGameLogic->isInMultiplayerGame() ||
		TheGameLogic->isInLanGame() || TheGameLogic->isInInternetGame())
		return FALSE;
	if (!TheGameLogic->isInSinglePlayerGame() && !TheGameLogic->isInSkirmishGame())
		return FALSE;
	if (TheRecorder && TheRecorder->isPlaybackMode())
		return FALSE;
	Player* localPlayer = ThePlayerList->getLocalPlayer();
	if (!localPlayer || !localPlayer->isPlayableSide())
		return FALSE;
	return TRUE;
}

Bool isOpen()
{
	return (s_ui.root != nullptr && !s_ui.root->winIsHidden()) ? TRUE : FALSE;
}

void open()
{
	if (!isAllowed())
		return;

	if (!s_ui.root)
	{
		buildWindow();
	}
	else
	{
		s_ui.root->winHide( FALSE );
		refreshToggleButtons();
		populateUnitList( s_ui.activeTab );
		s_ui.root->winBringToTop();
	}
}

void close()
{
	if (s_ui.root)
		s_ui.root->winHide( TRUE );
}

void toggle()
{
	if (isOpen())
		close();
	else
		open();
}

void destroy()
{
	if (s_ui.root && TheWindowManager)
		TheWindowManager->winDestroy( s_ui.root );

	s_ui = CheatMenuState{};
}

} // namespace ImperiumCheatMenu

#endif // !defined(__ANDROID__) && !defined(__EMSCRIPTEN__)
