#include "PreRTS.h"

#include "Common/BuildAssistant.h"
#include "Common/CommandLine.h"
#include "Common/GameEngine.h"
#include "Common/GameUtility.h"
#include "Common/NameKeyGenerator.h"
#include "Common/Player.h"
#include "Common/PlayerList.h"
#include "Common/PlayerTemplate.h"
#include "Common/ThingFactory.h"
#include "Common/ThingTemplate.h"
#include "GameClient/ControlBar.h"
#include "GameClient/View.h"
#include "GameLogic/AI.h"
#include "GameLogic/GameLogic.h"
#include "GameLogic/ImperiumQaLateGame.h"
#include "GameLogic/Module/AIUpdate.h"
#include "GameLogic/Object.h"
#include "GameLogic/PartitionManager.h"
#include "GameLogic/TerrainLogic.h"
#include "GameLogic/Weapon.h"
#include "GameNetwork/GameInfo.h"

#include <algorithm>
#include <array>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <vector>

namespace
{
constexpr unsigned SecondsPerView = 25;
constexpr unsigned Duration = SecondsPerView * 3;
constexpr unsigned TickRate = LOGICFRAMES_PER_SECOND;
constexpr int TroopsPerArmy = 128;

struct Army
{
	Player* player = nullptr;
	Coord3D base{};
	Coord3D front{};
	int enemy = -1;
	unsigned hits = 0;
	unsigned baseHits = 0;
	unsigned destroyed = 0;
	std::vector<ObjectID> buildings;
	std::vector<ObjectID> troops;
	std::vector<ObjectID> assault;
};

std::array<Army, MAX_SLOTS> armies;
bool active = false;
UnsignedInt startedOn = 0;
Region3D mapExtent;

const ThingTemplate* findTemplate(const char* name)
{
	return TheThingFactory->findTemplate(name, FALSE);
}

std::vector<const ThingTemplate*> constructionMenu(const PlayerTemplate& faction)
{
	std::vector<const ThingTemplate*> types;
	for (Int i = 0; i < MAX_MP_STARTING_UNITS; ++i)
	{
		const AsciiString name = faction.getStartingUnit(i);
		if (name.isEmpty())
			continue;
		const ThingTemplate* builder = findTemplate(name.str());
		const CommandSet* set = builder ? TheControlBar->findCommandSet(builder->friend_getCommandSetString()) : nullptr;
		if (!set)
			continue;
		for (Int button = 0; button < MAX_COMMANDS_PER_SET; ++button)
		{
			const CommandButton* command = set->getCommandButton(button);
			if (!command || command->getCommandType() != GUI_COMMAND_DOZER_CONSTRUCT)
				continue;
			const ThingTemplate* type = command->getThingTemplate();
			if (type && type->isKindOf(KINDOF_STRUCTURE) && type->getBuildable() != BSTATUS_NO
				&& std::find(types.begin(), types.end(), type) == types.end())
				types.push_back(type);
		}
	}
	return types;
}

std::vector<ObjectID> place(const ThingTemplate& type, Player& player, Coord3D anchor, int count)
{
	std::vector<ObjectID> placed;
	const bool structure = type.isKindOf(KINDOF_STRUCTURE);
	const Real spacing = std::max(28.0f, 2.0f * type.getTemplateGeometryInfo().getBoundingCircleRadius() + 8.0f);
	const auto rules = BuildAssistant::TERRAIN_RESTRICTIONS | BuildAssistant::NO_OBJECT_OVERLAP;
	ThePartitionManager->update();

	for (int ring = 1; ring <= 22 && static_cast<int>(placed.size()) < count; ++ring)
	{
		for (int y = -ring; y <= ring && static_cast<int>(placed.size()) < count; ++y)
		{
			for (int x = -ring; x <= ring && static_cast<int>(placed.size()) < count; ++x)
			{
				if (x != -ring && x != ring && y != -ring && y != ring)
					continue;
				Coord3D pos = anchor;
				pos.x += x * spacing;
				pos.y += y * spacing;
				if (!mapExtent.containsWithin(pos.asCoord2D()))
					continue;
				pos.z = TheTerrainLogic->getGroundHeight(pos.x, pos.y);
				if (TheBuildAssistant->isLocationLegalToBuild(&pos, &type, 0.0f, rules, nullptr, &player) != LBC_OK)
					continue;

				Object* object = TheBuildAssistant->buildObjectNow(nullptr, &type, &pos, 0.0f, &player);
				if (!object)
					continue;
				if (structure)
				{
					object->clearStatus(MAKE_OBJECT_STATUS_MASK2(OBJECT_STATUS_UNDER_CONSTRUCTION, OBJECT_STATUS_RECONSTRUCTING));
					object->clearModelConditionFlags(MAKE_MODELCONDITION_MASK3(MODELCONDITION_AWAITING_CONSTRUCTION,
						MODELCONDITION_PARTIALLY_CONSTRUCTED, MODELCONDITION_ACTIVELY_BEING_CONSTRUCTED));
					object->setConstructionPercent(CONSTRUCTION_COMPLETE);
					object->updateUpgradeModules();
				}
				placed.push_back(object->getID());
			}
		}
	}
	return placed;
}

struct Roster
{
	const char* side;
	const char* tank;
	const char* infantry;
	const char* artillery;
};

constexpr Roster rosters[] = {
	{"China", "ChinaTankBattleMaster", "ChinaInfantryRedguard", "ChinaVehicleInfernoCannon"},
	{"America", "AmericaTankCrusader", "AmericaInfantryRanger", "AmericaVehicleTomahawk"},
	{"GLA", "GLATankScorpion", "GLAInfantryRebel", "GLAVehicleRocketBuggy"}
};

bool completeBase(Army& army, int slot)
{
	const PlayerTemplate& faction = *army.player->getPlayerTemplate();
	auto buildings = constructionMenu(faction);
	const ThingTemplate* commandCenter = findTemplate(faction.getStartingBuilding().str());
	if (commandCenter && std::find(buildings.begin(), buildings.end(), commandCenter) == buildings.end())
		buildings.push_back(commandCenter);
	if (buildings.size() < 6)
	{
		std::fprintf(stderr, "[ImperiumLate] ERROR slot=%d construction_menu=%zu\n", slot, buildings.size());
		return false;
	}

	for (const ThingTemplate* type : buildings)
	{
		if (Object* existing = army.player->findAnyExistingObjectWithThingTemplate(type))
			army.buildings.push_back(existing->getID());
		else
		{
			const auto added = place(*type, *army.player, army.base, 1);
			army.buildings.insert(army.buildings.end(), added.begin(), added.end());
			if (added.empty())
				std::fprintf(stderr, "[ImperiumLate] ERROR slot=%d building=%s placement_failed\n", slot, type->getName().str());
		}
		std::fprintf(stderr, "[ImperiumLateBuilding] slot=%d template=%s\n", slot, type->getName().str());
	}
	return army.buildings.size() == buildings.size();
}

bool deploy(Army& army, const Coord3D& assaultPosition, int slot)
{
	const AsciiString side = army.player->getSide();
	const auto roster = std::find_if(std::begin(rosters), std::end(rosters), [&](const Roster& choice)
	{
		return side == choice.side;
	});
	if (roster == std::end(rosters))
		return false;

	const char* types[] = {roster->tank, roster->infantry, roster->artillery};
	const int home[] = {24, 12, 4};
	const int attack[] = {56, 20, 12};
	for (int i = 0; i < 3; ++i)
	{
		const ThingTemplate* type = findTemplate(types[i]);
		if (!type)
		{
			std::fprintf(stderr, "[ImperiumLate] ERROR slot=%d unit=%s missing_template\n", slot, types[i]);
			return false;
		}
		const auto reserve = place(*type, *army.player, army.base, home[i]);
		const auto assault = place(*type, *army.player, assaultPosition, attack[i]);
		army.troops.insert(army.troops.end(), reserve.begin(), reserve.end());
		army.troops.insert(army.troops.end(), assault.begin(), assault.end());
		army.assault.insert(army.assault.end(), assault.begin(), assault.end());
		std::fprintf(stderr, "[ImperiumLateTroops] slot=%d template=%s home=%zu/%d assault=%zu/%d\n",
			slot, types[i], reserve.size(), home[i], assault.size(), attack[i]);
	}
	return army.troops.size() == TroopsPerArmy;
}

unsigned countAlive(const std::vector<ObjectID>& objects)
{
	return static_cast<unsigned>(std::count_if(objects.begin(), objects.end(), [](ObjectID id)
	{
		const Object* object = TheGameLogic->findObjectByID(id);
		return object && !object->isEffectivelyDead();
	}));
}

void chooseCamera(unsigned view)
{
	unsigned pair = 0;
	for (int slot = 0; slot < MAX_SLOTS; ++slot)
	{
		if (slot > armies[slot].enemy)
			continue;
		if (pair++ != view)
			continue;
		TheTacticalView->lookAt(&armies[slot].front);
		const Coord3D& camera = TheTacticalView->getPosition();
		std::fprintf(stderr, "[ImperiumLateCamera] view=%u slot=%d x=%.2f y=%.2f\n", view, slot, camera.x, camera.y);
		return;
	}
}
} // namespace

bool imperiumQaLateGameRequested()
{
	return CommandLine::isImperiumQaRequested() && std::getenv("IMPERIUM_QA_LATE_GAME") != nullptr;
}

void resetImperiumQaLateGame()
{
	active = false;
	armies = {};
}

bool startImperiumQaLateGame()
{
	resetImperiumQaLateGame();
	TheTerrainLogic->getMaximumPathfindExtent(&mapExtent);
	for (int slot = 0; slot < MAX_SLOTS; ++slot)
	{
		Army& army = armies[slot];
		army.player = ThePlayerList->getPlayerFromSlotIndex(slot);
		if (!army.player || army.player->getPlayerType() != PLAYER_COMPUTER
			|| army.player->getPlayerDifficulty() != DIFFICULTY_HARD || !army.player->getDefaultTeam())
		{
			std::fprintf(stderr, "[ImperiumLate] ERROR slot=%d missing_brutal_ai\n", slot);
			return false;
		}
		Object* commandCenter = army.player->findNaturalCommandCenter();
		if (!commandCenter)
		{
			std::fprintf(stderr, "[ImperiumLate] ERROR slot=%d missing_command_center\n", slot);
			return false;
		}
		army.base = *commandCenter->getPosition();
		army.front = army.base;
	}

	// Pair the closest unpaired enemy bases for distinct simultaneous fights.
	for (int slot = 0; slot < MAX_SLOTS; ++slot)
	{
		if (armies[slot].enemy >= 0)
			continue;
		int opponent = -1;
		Real distance = 0.0f;
		for (int other = slot + 1; other < MAX_SLOTS; ++other)
		{
			const Real dx = armies[slot].base.x - armies[other].base.x;
			const Real dy = armies[slot].base.y - armies[other].base.y;
			const Real squared = dx * dx + dy * dy;
			if (armies[other].enemy < 0 && (opponent < 0 || squared < distance))
			{
				opponent = other;
				distance = squared;
			}
		}
		if (opponent < 0)
			return false;
		armies[slot].enemy = opponent;
		armies[opponent].enemy = slot;
	}

	for (int slot = 0; slot < MAX_SLOTS; ++slot)
		if (!completeBase(armies[slot], slot))
			return false;
	for (int slot = 0; slot < MAX_SLOTS; ++slot)
	{
		Army& army = armies[slot];
		const Coord3D& enemy = armies[army.enemy].base;
		Coord3D staging = enemy;
		staging.x += (army.base.x - enemy.x) * 0.27f;
		staging.y += (army.base.y - enemy.y) * 0.27f;
		if (!deploy(army, staging, slot))
			return false;
	}
	ThePartitionManager->update();

	for (int slot = 0; slot < MAX_SLOTS; ++slot)
	{
		const Army& army = armies[slot];
		const Army& enemy = armies[army.enemy];
		unsigned orders = 0;
		for (ObjectID id : army.assault)
		{
			Object* object = TheGameLogic->findObjectByID(id);
			auto* ai = object ? object->getAIUpdateInterface() : nullptr;
			if (!ai)
				continue;
			Coord3D target = enemy.base;
			target.x += (static_cast<int>(orders % 9) - 4) * 18.0f;
			target.y += (static_cast<int>((orders / 9) % 9) - 4) * 18.0f;
			target.z = TheTerrainLogic->getGroundHeight(target.x, target.y);
			ai->aiAttackMoveToPosition(&target, NO_MAX_SHOTS_LIMIT, CMD_FROM_SCRIPT);
			++orders;
		}
		std::fprintf(stderr, "[ImperiumLateArmy] slot=%d difficulty=brutal side=%s buildings=%zu troops=%zu orders=%u opponent=%d\n",
			slot, army.player->getSide().str(), army.buildings.size(), army.troops.size(), orders, army.enemy);
	}
	if (Player* observer = ThePlayerList->findPlayerWithNameKey(TheNameKeyGenerator->nameToKey("ReplayObserver")))
		rts::changeLocalPlayer(observer);
	startedOn = TheGameLogic->getFrame();
	TheTacticalView->lockUserControlUntilFrame(startedOn + Duration * TickRate + 1);
	chooseCamera(0);
	active = true;
	return true;
}

void updateImperiumQaLateGame(UnsignedInt tick)
{
	if (!active || (tick - startedOn) % TickRate != 0)
		return;

	const unsigned elapsed = (tick - startedOn) / TickRate;
	if (elapsed > 0 && elapsed < Duration && elapsed % SecondsPerView == 0)
		chooseCamera(elapsed / SecondsPerView);
	const double wall = std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
	const Coord3D& camera = TheTacticalView->getPosition();
	const unsigned view = std::min(2u, elapsed / SecondsPerView);
	std::fprintf(stderr, "[ImperiumLateCombat] elapsed=%u tick=%u wall=%.6f view=%u x=%.2f y=%.2f",
		elapsed, tick, wall, view, camera.x, camera.y);
	for (Army& army : armies)
	{
		std::fprintf(stderr, " %u/%u/%u/%u/%u", army.hits, army.baseHits,
			countAlive(army.buildings), countAlive(army.troops), army.destroyed);
		army.hits = 0;
		army.baseHits = 0;
	}
	std::fputc('\n', stderr);
	if (elapsed >= Duration)
		TheGameEngine->setQuitting(TRUE);
}

void reportImperiumQaLateGameDamage(const Object& victim, ObjectID sourceId)
{
	if (!active)
		return;
	const Object* source = TheGameLogic->findObjectByID(sourceId);
	if (!source || victim.getRelationship(source) != ENEMIES)
		return;
	const Player* owner = victim.getControllingPlayer();
	for (Army& army : armies)
	{
		if (owner == army.player)
		{
			++army.hits;
			const Coord3D& position = *victim.getPosition();
			const Real dx = position.x - army.base.x;
			const Real dy = position.y - army.base.y;
			if (dx * dx + dy * dy < 550.0f * 550.0f)
				++army.baseHits;
			return;
		}
	}
}

void reportImperiumQaLateGameDestruction(const Object& victim, ObjectID sourceId)
{
	if (!active || !victim.isKindOf(KINDOF_STRUCTURE))
		return;
	const Object* source = TheGameLogic->findObjectByID(sourceId);
	if (!source || victim.getRelationship(source) != ENEMIES)
		return;
	for (int slot = 0; slot < MAX_SLOTS; ++slot)
	{
		Army& army = armies[slot];
		if (victim.getControllingPlayer() == army.player)
		{
			++army.destroyed;
			std::fprintf(stderr, "[ImperiumLateDestroyed] tick=%u slot=%d template=%s\n",
				TheGameLogic->getFrame(), slot, victim.getTemplate()->getName().str());
			return;
		}
	}
}
