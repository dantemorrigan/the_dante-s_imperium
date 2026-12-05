# Imperium micro landmarks

Four original, cosmetic models for scale and orientation along map crossings and resource routes: signal relay, pump house, freight weigh station, and loading depot. Each includes its own weathered pad and low-contrast matte kit. The designs were authored in Forma with no downloaded geometry or textures.

From repository root, `python3 art/poi/make_models.py` regenerates the source, then `forma-3d eval --scene --out game/assets/poi/<name>.glb art/poi/<name>.forma` exports each game model. Placement is deterministic and excludes live objectives, roads, water and base entrances. The objects don't change movement, ownership, or network state; player-built structures hide obstructing decoration while they exist.
