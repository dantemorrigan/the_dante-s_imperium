extends RefCounted

const MapData = preload("res://game/maps.gd")
const MAP_IDS := ["duel","teams"]
const W := 32
const H := 24
const CAP := [Vector2i(4,4), Vector2i(27,4), Vector2i(27,19), Vector2i(4,19)]
const CITIES := ["Вашингтон","Москва","Пекин","Тегеран","Бостон","Казань","Тяньцзинь","Исфахан","Рубеж","Перевал","Дельта","Форпост"]
const SITES := [Vector2i(4,4),Vector2i(27,4),Vector2i(27,19),Vector2i(4,19),Vector2i(9,8),Vector2i(22,8),Vector2i(22,15),Vector2i(9,15),Vector2i(13,5),Vector2i(18,18),Vector2i(13,18),Vector2i(18,5)]
const NAMES := ["США","Россия","Китай","Иран"]
# Costs and output are fictional board-game values.
const BUILD := {
 "market":[45,15,0,80], "factory":[35,25,0,90], "rig":[40,20,0,75],
 "wall":[10,20,0,130], "hangar":[65,45,10,110],
 "aa":[58,43,12,94], "mg":[48,35,0,95]
}
const TROOP := {
 "armor":[35,20,5,85,1.65,14,1.9], "air":[55,20,25,53,3.8,12,2.7],
 "infantry":[21,8,0,37,2.38,7,1.55], "grenadier":[32,14,3,42,1.92,12,2.22],
}
const GUARDS := {"aa":[4.1,18.0,0.82], "mg":[2.4,8.0,0.42]}
const RESOURCE_YIELD := {"credits":[2.4,0.0,0.0],"alloy":[0.0,1.38,0.0],"fuel":[0.0,0.0,1.23]}
const NEUTRAL_OPEN := 22.0
var map_id := "classic"
var width := W
var height := H
var sites: Array = SITES.duplicate()
var city_names: Array = CITIES.duplicate()
var capitals: Array = CAP.duplicate()
var active_factions: Array = [0,1,2,3]
var victory_target := 3
var roads: Array = [[0,4],[1,5],[2,6],[3,7],[4,8],[5,11],[6,9],[7,10]]
var resources: Array = []
var resource_tiles: Dictionary = {}
var initial_owners: Array = [0,1,2,3,0,1,2,3,-1,-1,-1,-1]
var terrain := PackedByteArray()
var astar := AStarGrid2D.new()
var s: Dictionary
var next_id := 1
var rng := RandomNumberGenerator.new()
var bot_clock := 0.0
var bot_goals: Dictionary = {}

func _init() -> void:
 configure_map("classic")

func configure_map(id: String) -> bool:
 if id != "classic" and id not in MAP_IDS:
  return false
 map_id = id
 if id == "classic":
  width = W
  height = H
  sites = SITES.duplicate()
  city_names = CITIES.duplicate()
  capitals = CAP.duplicate()
  active_factions = [0,1,2,3]
  initial_owners = [0,1,2,3,0,1,2,3,-1,-1,-1,-1]
  roads = [[0,4],[1,5],[2,6],[3,7],[4,8],[5,11],[6,9],[7,10]]
  victory_target = 3
  resources = []
 else:
  var metadata: Dictionary = MapData.DUEL if id == "duel" else MapData.TEAMS
  width = metadata.dimensions.x
  height = metadata.dimensions.y
  sites = metadata.sites.duplicate()
  city_names = metadata.labels.duplicate()
  active_factions = [0,1] if id == "duel" else [0,1,2,3]
  capitals = sites.slice(0,active_factions.size())
  initial_owners = metadata.starts.duplicate()
  roads = metadata.roads.duplicate()
  resources = metadata.resources.duplicate(true)
  victory_target = 2 if id == "duel" else 3
 resource_tiles.clear()
 for resource in resources:
  resource_tiles[resource.p] = true
 terrain.resize(width * height)
 astar.region = Rect2i(0,0,width,height)
 astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
 astar.update()
 for y in range(height):
  for x in range(width):
   var p := Vector2i(x,y)
   var t := MapData.terrain_at(id,p) if id != "classic" else _classic_tile(p)
   if p in sites or resource_tiles.has(p):
    t = 0
   terrain[idx(p)] = t
   astar.set_point_solid(p, t == 2)
 return true

func _classic_tile(p: Vector2i) -> int:
 var x := p.x
 var y := p.y
 var dx := x - (15 + int(2.0 * sin(y * 0.34)))
 if x > 0 and x < W-1 and (y < 3 or y > 20) and absi(dx) < 3:
  return 2
 if absi(dx) < 2 and y > 3 and y < 20 and y not in [5,6,11,12,17,18]:
  return 2
 return 1 if ((x * 37 + y * 61 + x * y * 17) % 29) < 5 else 0

func team_for(f: int) -> int:
 if f not in active_factions:
  return -1
 if map_id == "teams":
  return 0 if f == 0 or f == 3 else 1
 return f

func allied(first: int, second: int) -> bool:
 var team := team_for(first)
 return team >= 0 and team == team_for(second)

func idx(p: Vector2i) -> int:
 return p.y * width + p.x

func inside(p: Vector2i) -> bool:
 return p.x >= 0 and p.x < width and p.y >= 0 and p.y < height

func start() -> Dictionary:
 rng.seed = 3077
 next_id = 1
 bot_clock = 0.0
 bot_goals.clear()
 var owner := PackedInt32Array()
 owner.resize(width * height)
 owner.fill(-1)
 var budget: Array = [[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0]]
 s = {"map_id":map_id,"owner":owner,"sites":[],"resource_sites":[],"build":[],"units":[],"budget":budget,"fx":[],"time":0.0,"winner":-1,"winner_team":-1,"hold":0.0,"leader":-1,"leader_team":-1,"pulse":[0.0,0.0,0.0,0.0]}
 for i: int in active_factions:
  budget[i] = [105.0,75.0,50.0]
  var home: Vector2i = capitals[i]
  for yy in range(-2,3):
   for xx in range(-3,4):
    var at := home + Vector2i(xx,yy)
    if inside(at) and terrain[idx(at)] != 2:
     owner[idx(at)] = i
  var towards := -1 if map_id == "teams" and home.y > height/2.0 else 1
  for k in range(3):
   var kind := "infantry" if k == 1 and map_id != "classic" else "armor"
   spawn(i,kind,Vector2(home+Vector2i(k-1,towards))+Vector2(0.5,0.5))
 s.owner = owner
 for i in range(sites.size()):
  var f: int = initial_owners[i]
  var p: Vector2i = sites[i]
  var is_capital := i < capitals.size()
  var duration := (5.0 if is_capital else 2.5) if map_id == "classic" else (6.0 if is_capital else 4.0)
  s.sites.append({"p":p,"f":f,"claim":-1,"claim_team":-1,"prog":0.0,"is_capital":is_capital,"capture_seconds":duration,"unlock_at":NEUTRAL_OPEN if f < 0 and map_id != "classic" else 0.0})
  s.owner[idx(p)] = f
 for resource in resources:
  s.resource_sites.append({"p":resource.p,"f":-1,"kind":resource.kind,"claim":-1,"claim_team":-1,"prog":0.0,"capture_seconds":3.55,"unlock_at":NEUTRAL_OPEN})
  s.owner[idx(resource.p)] = -1
 return s

func spawn(f: int, kind: String, p: Vector2) -> void:
 if f not in active_factions or not TROOP.has(kind):
  return
 s.units.append({"id":next_id,"f":f,"kind":kind,"p":p,"hp":TROOP[kind][3],"path":[],"cool":0.0})
 next_id += 1

func pay(f: int, cost: Array) -> bool:
 var b: Array = s.budget[f]
 for i in range(3):
  if b[i] < cost[i]:
   return false
 for i in range(3):
  b[i] -= cost[i]
 return true

func build_at(p: Vector2i) -> Dictionary:
 for b in s.build:
  if b.p == p:
   return b
 return {}

func route(u: Dictionary, p: Vector2i) -> void:
 if u.kind == "air":
  u.path = [p]
  return
 var from := Vector2i(u.p)
 if not inside(from) or not inside(p) or terrain[idx(p)] == 2:
  return
 u.path = Array(astar.get_id_path(from,p))
 if u.path.size() > 0:
  u.path.pop_front()

func command(f: int, action: String, where: Vector2i, choice: String, ids: Array) -> bool:
 if f not in active_factions or not inside(where) or s.winner >= 0:
  return false
 match action:
  "order":
   if ids.size() > 96:
    return false
   var any := false
   for u in s.units:
    if u.f == f and u.id in ids:
     route(u,where)
     any = true
   return any
  "build":
   if not BUILD.has(choice) or terrain[idx(where)] == 2 or s.owner[idx(where)] != f or where in sites or resource_tiles.has(where) or not build_at(where).is_empty() or s.build.size() >= 160:
    return false
   if not pay(f, BUILD[choice]):
    return false
   s.build.append({"p":where,"kind":choice,"f":f,"hp":BUILD[choice][3],"ready":0.0,"cool":0.0})
   return true
  "train":
   if not TROOP.has(choice) or s.units.size() >= 96:
    return false
   var anchor := false
   if choice != "air":
    for city in s.sites:
     if city.p == where and city.f == f:
      anchor = true
   else:
    var b := build_at(where)
    anchor = not b.is_empty() and b.kind == "hangar" and b.f == f and b.ready >= 1.0 and s.owner[idx(where)] == f
   if not anchor or not pay(f,TROOP[choice]):
    return false
   spawn(f,choice,Vector2(where)+Vector2(0.5,0.5))
   return true
  "pulse":
   if s.pulse[f] > 0.0 or not pay(f,[150,40,90]):
    return false
   s.pulse[f] = 100.0
   var point := Vector2(where)+Vector2(0.5,0.5)
   for u in s.units:
    if u.p.distance_to(point) < 2.45 and (map_id == "classic" or not allied(f,u.f)):
     u.hp -= 65
   for b in s.build:
    if (Vector2(b.p)+Vector2(0.5,0.5)).distance_to(point) < 2.45 and (map_id == "classic" or not allied(f,b.f)):
     b.hp -= 85
   s.fx.append({"a":point,"b":point,"life":1.5,"f":f,"kind":"pulse"})
   return true
 return false

func tick(dt: float, bots: Array) -> void:
 if s.winner >= 0:
  return
 s.time += dt
 for f: int in active_factions:
  s.pulse[f] = maxf(0.0,s.pulse[f]-dt)
  earn(f,0.9*dt,0.35*dt,0.25*dt)
 for site in s.sites:
  if site.f >= 0:
   earn(site.f,dt*(1.9 if site.is_capital else 0.9),dt*0.25,dt*0.15)
 for resource in s.resource_sites:
  if resource.f >= 0:
   var flow: Array = RESOURCE_YIELD[resource.kind]
   earn(resource.f,flow[0]*dt,flow[1]*dt,flow[2]*dt)
 for b in s.build:
  if b.hp <= 0:
   continue
  b.ready = minf(1.0,b.ready+dt/4.0)
  if b.ready < 1.0 or s.owner[idx(b.p)] != b.f:
   continue
  match b.kind:
   "market": earn(b.f,dt*2.7,0,0)
   "factory": earn(b.f,0,dt*1.35,0)
   "rig": earn(b.f,0,0,dt*1.6)
   "aa","mg": _defend(b,dt)
 for u in s.units:
  if u.hp <= 0:
   continue
  u.cool = maxf(0,u.cool-dt)
  var spec: Array = TROOP[u.kind]
  var target := {}
  var impact := Vector2.ZERO
  var dist: float = spec[6]
  for e in s.units:
   if allied(e.f,u.f) or e.hp <= 0 or (e.kind == "air" and u.kind in ["infantry","grenadier"]):
    continue
   var d: float = u.p.distance_to(e.p)
   if d < dist:
    target = e
    impact = e.p
    dist = d
  for b in s.build:
   if allied(b.f,u.f) or b.hp <= 0:
    continue
   var bp := Vector2(b.p)+Vector2(0.5,0.5)
   var d: float = u.p.distance_to(bp)
   if d < dist:
    target = b
    impact = bp
    dist = d
  if not target.is_empty() and u.cool <= 0:
   u.cool = 0.75
   var damage: float = spec[5]
   if u.kind == "grenadier":
    damage *= 1.65 if target.get("kind") == "armor" or target.has("ready") else 0.85
   elif u.kind == "infantry" and target.get("kind") == "armor":
    damage *= 0.54
   target.hp -= damage
   s.fx.append({"a":u.p,"b":impact,"life":0.26,"f":u.f,"kind":u.kind})
  if not u.path.is_empty() and (target.is_empty() or u.kind == "air"):
   var p: Vector2i = u.path[0]
   var center := Vector2(p) + Vector2(0.5,0.5)
   var wall := build_at(p)
   if u.kind == "air" or wall.is_empty() or wall.kind != "wall" or allied(wall.f,u.f):
    u.p = u.p.move_toward(center, spec[4]*dt)
    if u.p.distance_to(center) < 0.02:
     u.path.pop_front()
 for u in s.units:
  if u.hp <= 0:
   s.fx.append({"a":u.p,"b":u.p,"life":0.65,"f":u.f,"kind":"boom"})
 for b in s.build:
  if b.hp <= 0:
   var p := Vector2(b.p)+Vector2(0.5,0.5)
   s.fx.append({"a":p,"b":p,"life":0.75,"f":b.f,"kind":"boom"})
 s.units = s.units.filter(func(u): return u.hp > 0)
 s.build = s.build.filter(func(b): return b.hp > 0)
 influence(dt)
 for event in s.fx:
  event.life -= dt
 s.fx = s.fx.filter(func(e): return e.life > 0)
 if s.fx.size() > 160:
  s.fx = s.fx.slice(-160)
 bot_clock += dt
 if bot_clock >= 2.4:
  bot_clock = 0.0
  for f in bots:
   if f in active_factions:
    bot(f)

func _defend(b: Dictionary, dt: float) -> void:
 b.cool = maxf(0.0,b.get("cool",0.0)-dt)
 if b.cool > 0.0:
  return
 var spec: Array = GUARDS[b.kind]
 var center := Vector2(b.p)+Vector2(0.5,0.5)
 var target := {}
 var closest: float = spec[0]
 var airborne: bool = b.kind == "aa"
 for u in s.units:
  if u.hp <= 0.0 or allied(b.f,u.f) or airborne != (u.kind == "air"):
   continue
  var distance: float = center.distance_to(u.p)
  if distance < closest:
   closest = distance
   target = u
 if target.is_empty():
  return
 b.cool = spec[2]
 var factor := 0.55 if b.kind == "mg" and target.kind == "armor" else 1.0
 target.hp -= spec[1]*factor
 s.fx.append({"a":center,"b":target.p,"life":0.25,"f":b.f,"kind":b.kind})

func earn(f: int, a: float, b: float, c: float) -> void:
 var bank: Array = s.budget[f]
 bank[0] = minf(999,bank[0]+a)
 bank[1] = minf(999,bank[1]+b)
 bank[2] = minf(999,bank[2]+c)

func _sole_team(mask: int) -> int:
 if mask == 0:
  return -1
 if map_id == "teams":
  if mask & 0b1001 and mask & 0b0110:
   return -1
  return 0 if mask & 0b1001 else 1
 if mask & (mask-1):
  return -1
 return [1,2,4,8].find(mask)

func _faction_at(mask: int, previous: int) -> int:
 if previous >= 0 and mask & (1 << previous):
  return previous
 for f: int in active_factions:
  if mask & (1 << f):
   return f
 return -1

func influence(dt: float) -> void:
 var control := PackedInt32Array()
 control.resize(width*height)
 for u in s.units:
  if u.kind == "air":
   continue
  var at := Vector2i(u.p)
  for dy in range(-1,2):
   for dx in range(-1,2):
    if absi(dx)+absi(dy)>1:
     continue
    var p := at+Vector2i(dx,dy)
    if inside(p) and terrain[idx(p)] != 2:
     control[idx(p)] |= 1 << u.f
 for j in range(control.size()):
  var mask: int = control[j]
  if mask == 0:
   continue
  var team := _sole_team(mask)
  var land_owner: int = s.owner[j]
  if team >= 0 and (land_owner < 0 or team_for(land_owner) != team):
   s.owner[j] = _faction_at(mask,land_owner)
 var counts := [0,0,0,0]
 for site in s.sites:
  _capture(site,control[idx(site.p)],dt)
  if site.is_capital and site.f >= 0:
   counts[team_for(site.f)] += 1
 for resource in s.resource_sites:
  _capture(resource,control[idx(resource.p)],dt)
 var leader_team := -1
 for team in range(counts.size()):
  if counts[team] >= victory_target:
   leader_team = team
   break
 if leader_team != s.leader_team or leader_team < 0:
  s.hold = 0.0
 s.leader_team = leader_team
 s.leader = leader_team
 if leader_team >= 0:
  s.hold += dt
  if s.hold >= 45:
   s.winner_team = leader_team
   s.winner = leader_team

func _capture(site: Dictionary, mask: int, dt: float) -> void:
 var p: Vector2i = site.p
 var team := _sole_team(mask)
 var occupier_team := team_for(site.f)
 if team < 0 or team == occupier_team or s.time < site.unlock_at:
  site.prog = maxf(0.0,site.prog-dt)
 else:
  if site.claim_team != team:
   site.claim_team = team
   site.prog = 0.0
  var lead := _faction_at(mask,site.claim)
  site.claim = lead
  site.prog += dt
  if site.prog >= site.capture_seconds:
   site.f = lead
   site.prog = 0.0
   var at := Vector2(p)+Vector2(0.5,0.5)
   s.fx.append({"a":at,"b":at,"life":0.9,"f":lead,"kind":"capture"})
 s.owner[idx(p)] = site.f

func bot(f: int) -> void:
 var mine: Array = s.units.filter(func(u): return u.f == f)
 var owned: Array = s.sites.filter(func(c): return c.f == f)
 if owned.is_empty() and mine.is_empty():
  return
 var home: Vector2i = owned[0].p if not owned.is_empty() else Vector2i(mine[0].p)
 var bank: Array = s.budget[f]
 if not owned.is_empty():
  # Invest in the base first; then add a small mixed wave on a measured cadence.
  if rng.randf() < (0.65 if s.time < 20.0 else 0.50):
   var p := home + Vector2i(rng.randi_range(-2,2),rng.randi_range(-2,2))
   var options: Array = ["market","factory","rig"] if s.time < 18.0 else ["market","factory","rig","wall","hangar","aa","mg"]
   command(f,"build",p,options[rng.randi_range(0,options.size()-1)],[])
  if s.time >= (0.0 if map_id=="classic" else 7.0) and mine.size() < (6 if map_id == "duel" else 5):
   var k: String = ["infantry","grenadier","armor"][rng.randi_range(0,2)]
   if map_id == "classic":
    k = "armor"
   command(f,"train",home,k,[])
  if s.time > 34.0 and bank[2] >= 34.0:
   for b in s.build:
    if b.f == f and b.kind == "hangar" and mine.size() < 7:
     command(f,"train",b.p,"air",[])
     break
 if s.time < (7.0 if map_id=="classic" else 11.0+f*0.45):
  return
 var forward: Vector2 = Vector2(home)
 var number_ground := 0
 for u in mine:
  if u.kind != "air":
   forward += u.p
   number_ground += 1
 forward /= float(number_ground+1)
 var options: Array = s.sites + s.resource_sites
 var previous: Vector2i = bot_goals.get(f,home)
 var best := INF
 var goal := home
 for c in options:
  if allied(c.f,f):
   continue
  var weight: float = forward.distance_to(Vector2(c.p))
  if c.f < 0:
   weight -= 4.0
  if c.has("kind"):
   var flow: Array = RESOURCE_YIELD[c.kind]
   for i in range(3):
    if flow[i] > 0 and bank[i] < 100:
     weight -= 3.0
  elif s.time > 72.0 and c.is_capital:
   weight -= 7.0
  if c.p == previous:
   weight -= 2.5
  if weight < best:
   best = weight
   goal = c.p
 if goal == home:
  return
 bot_goals[f] = goal
 var group: Array = []
 for u in mine:
  if u.path.is_empty() or u.path.back() != goal:
   group.append(u.id)
 command(f,"order",goal,"",group)

# No private simulation paths/cooldowns in the traffic sent to clients.
func replica() -> Dictionary:
 var copy := s.duplicate()
 var units: Array = []
 for u in s.units:
  units.append({"id":u.id,"f":u.f,"kind":u.kind,"p":u.p,"hp":u.hp})
 copy.units = units
 return copy
