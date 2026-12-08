// GeneralsX @feature Codex 08/12/2026 Exercise populated bases and simultaneous fights in offline QA.
#pragma once

#include "Common/GameType.h"

class Object;

bool imperiumQaLateGameRequested();
void resetImperiumQaLateGame();
bool startImperiumQaLateGame();
void updateImperiumQaLateGame(UnsignedInt tick);
void reportImperiumQaLateGameDamage(const Object& victim, ObjectID sourceId);
void reportImperiumQaLateGameDestruction(const Object& victim, ObjectID sourceId);
