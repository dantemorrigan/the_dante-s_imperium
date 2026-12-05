extends RefCounted
const AirOrders := preload("res://game/air_orders.gd")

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
 "aa":[58,43,12,94], "mg":[48,35,0,95], "silo":[175,100,70,200], "barracks":[40,20,0,84]
}
const ULTIMATE_COST := [150,40,90]
const ULTIMATE_RADIUS := 6.6
const ULTIMATE_COUNTDOWN := 2.3
const HQ_HP := 470.0
const TROOP := {
 "armor":[35,20,5,85,1.65,14,1.9], "air":[55,20,25,53,3.8,12,2.7],
 "infantry":[21,8,0,37,2.38,7,1.55], "grenadier":[32,14,3,42,1.92,12,2.22],
}
const PRODUCER_UNITS := {"barracks":["infantry","grenadier"],"factory":["armor"],"hangar":["air"]}
const PRODUCTION_SECONDS := {"infantry":3.0,"grenadier":4.0,"armor":5.0,"air":6.0}
const PRODUCTION_LIMIT := 5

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
 _next_border_refresh=0.0
 _tick_indexed=false
 s = {"map_id":map_id,"owner":owner,"sites":[],"resource_sites":[],"build":[],"ruins":[],"units":[],"budget":budget,"fx":[],"time":0.0,"winner":-1,"winner_team":-1,"ended":false,"draw":false,"base_counts":[0,0,0,0],"hold":0.0,"leader":-1,"leader_team":-1,"ultimates":[],"pulse":[0.0,0.0,0.0,0.0]}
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
  var story := {"p":p,"f":f,"claim":-1,"claim_team":-1,"prog":0.0,"is_capital":is_capital,"capture_seconds":duration,"unlock_at":NEUTRAL_OPEN if f < 0 and map_id != "classic" else 0.0}
  if is_capital:
   story["hp"] = HQ_HP
   story["home_f"] = i
   story["destroyed"] = false
   s.base_counts[team_for(i)] += 1
  s.sites.append(story)
  s.owner[idx(p)] = f
 for resource in resources:
  s.resource_sites.append({"p":resource.p,"f":-1,"kind":resource.kind,"claim":-1,"claim_team":-1,"prog":0.0,"capture_seconds":3.55,"unlock_at":NEUTRAL_OPEN})
  s.owner[idx(resource.p)] = -1
 return s

const FOOT_RADIUS := 0.205
const ARMOR_RADIUS := 0.29
const AVOID_ANGLES := [0.0,0.40,-0.40,0.74,-0.74,1.10,-1.10,1.49,-1.49,1.94,-1.94]
var body_buckets: Dictionary = {}
var _tick_build_index: Dictionary = {}
var _tick_structure_buckets: Dictionary = {}
var _tick_unit_buckets: Dictionary = {}
var _tick_indexed := false
var _next_border_refresh := 0.0
const TARGET_BUCKET := 4.0

func _foot(kind: String) -> bool:
 return kind=="infantry" or kind=="grenadier"

func _radius(kind: String) -> float:
 if _foot(kind):
  return FOOT_RADIUS
 return ARMOR_RADIUS if kind=="armor" else 0.0

func _body_cell(p: Vector2) -> Vector2i:
 return Vector2i(p.floor())

func _walkable(p: Vector2, f: int) -> bool:
 var at := _body_cell(p)
 if not inside(at) or terrain[idx(at)] == 2:
  return false
 var wall := build_at(at)
 return wall.is_empty() or wall.kind!="wall" or allied(wall.f,f)

func _target_bucket(world_pos: Vector2) -> Vector2i:
 return Vector2i((world_pos/TARGET_BUCKET).floor())

func _index_tick_targets() -> void:
 _tick_build_index.clear()
 _tick_structure_buckets.clear()
 _tick_unit_buckets.clear()
 for b in s.build:
  _tick_build_index[b.p]=b
 for b in s.build+_hq_targets():
  var key := _target_bucket(Vector2(b.p)+Vector2(.5,.5))
  if not _tick_structure_buckets.has(key):
   _tick_structure_buckets[key]=[]
  _tick_structure_buckets[key].append(b)
 for u in s.units:
  var key := _target_bucket(u.p)
  if not _tick_unit_buckets.has(key):
   _tick_unit_buckets[key]=[]
  _tick_unit_buckets[key].append(u)
 _tick_indexed=true

func _near_targets(bucket: Dictionary, p: Vector2, radius: float) -> Array:
 var lo := _target_bucket(p-Vector2.ONE*radius)
 var hi := _target_bucket(p+Vector2.ONE*radius)
 var nearby: Array = []
 for y in range(lo.y,hi.y+1):
  for x in range(lo.x,hi.x+1):
   var at := Vector2i(x,y)
   if bucket.has(at):
    nearby.append_array(bucket[at])
 return nearby

func _crowd_index() -> void:
 body_buckets.clear()
 for u in s.units:
  if u.hp > 0 and _radius(u.kind)>0.0:
   var cell := _body_cell(u.p)
   if not body_buckets.has(cell):
    body_buckets[cell] = []
   body_buckets[cell].append(u)

func _close_bodies(u: Dictionary, start: Vector2, travel: float) -> PackedVector4Array:
 var cell := _body_cell(start)
 var neighbors := PackedVector4Array()
 var mine := _radius(u.kind)
 var on_foot := _foot(u.kind)
 for dz in range(-1,2):
  for dx in range(-1,2):
   for other in body_buckets.get(cell+Vector2i(dx,dz),[]):
    if other.id==u.id or other.hp<=0 or (not on_foot and not _foot(other.kind)):
     continue
    var required := mine+_radius(other.kind)
    var p: Vector2 = other.p
    var old_gap := start.distance_squared_to(p)
    var reach := required+travel
    if old_gap<=reach*reach+0.000002:
     neighbors.append(Vector4(p.x,p.y,required*required,old_gap))
 return neighbors

func _occupied(start: Vector2, end: Vector2, nearby: PackedVector4Array) -> bool:
 var move := end-start
 var travel_sq := move.length_squared()
 for other in nearby:
  var obstacle := Vector2(other.x,other.y)
  var gap := end.distance_squared_to(obstacle)
  var stop_at: float = other.z
  var old_gap: float = other.w
  if gap<stop_at-0.000002 and gap<=old_gap+0.000001:
   return true
  if old_gap>=stop_at and travel_sq>0.00000001:
   var along := clampf((obstacle-start).dot(move)/travel_sq,0.0,1.0)
   if (start+move*along).distance_squared_to(obstacle)<stop_at-0.000002:
    return true
 return false

func _step_crowd(u: Dictionary, goal: Vector2, max_step: float) -> void:
 var old: Vector2 = u.p
 var diff := goal-old
 if diff.length_squared()<0.00000001:
  return
 var delta := diff.limit_length(minf(max_step,0.22))
 var close := _close_bodies(u,old,delta.length())
 var best := old
 var best_cost := INF
 for angle: float in AVOID_ANGLES:
  var direction := delta.rotated(angle)
  var next := old+direction
  if not _walkable(next,int(u.f)) or _occupied(old,next,close):
   continue
  if angle == 0.0:
   best = next
   break
  var cost := next.distance_squared_to(goal)+absf(angle)*0.004
  if cost<best_cost:
   best_cost = cost
   best = next
 var cell := _body_cell(old)
 var next_cell := _body_cell(best)
 if cell!=next_cell:
  if body_buckets.has(cell):
   body_buckets[cell].erase(u)
  if not body_buckets.has(next_cell):
   body_buckets[next_cell] = []
  body_buckets[next_cell].append(u)
 u.p = best

func _direct_ground(a: Vector2, b: Vector2, f: int) -> bool:
 var count := maxi(1,ceili(a.distance_to(b)*5.0))
 for i in range(1,count+1):
  if not _walkable(a.lerp(b,float(i)/float(count)),f):
   return false
 return true

func _spawn_slot(f: int, kind: String, p: Vector2) -> Vector2:
 if _radius(kind)<=0.0:
  return p
 for ring in range(0,9):
  var count := maxi(1,ring*8)
  for i in count:
   var offset := Vector2.RIGHT.rotated(TAU*float(i)/count)*float(ring)*0.47
   var point := p+offset
   if not _walkable(point,f) or not build_at(_body_cell(point)).is_empty():
    continue
   var free := true
   for other in s.units:
    var radius := _radius(other.kind)
    if other.hp>0 and radius>0.0 and (_foot(kind) or _foot(other.kind)) and point.distance_to(other.p)<_radius(kind)+radius+0.02:
     free = false
     break
   if free:
    return point
 return Vector2.INF

func spawn(f: int, kind: String, p: Vector2) -> void:
 if f not in active_factions or not TROOP.has(kind):
  return
 var at := _spawn_slot(f,kind,p)
 if not at.is_finite():
  return
 var unit := {"id":next_id,"f":f,"kind":kind,"p":at,"hp":TROOP[kind][3],"path":[],"cool":0.0}
 if kind=="air":
  unit["heading"] = Vector2.RIGHT if f%2==0 else Vector2.LEFT
  unit["altitude"] = AirOrders.CRUISE_HEIGHT
  AirOrders.relocate(unit,at)
 s.units.append(unit)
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
 if _tick_indexed:
  return _tick_build_index.get(p,{})
 for b in s.build:
  if b.p == p:
   return b
 return {}

func route(u: Dictionary, p: Vector2i, end: Vector2 = Vector2.INF) -> void:
 if u.kind == "air":
  AirOrders.relocate(u,Vector2(p)+Vector2(0.5,0.5))
  return
 var from := _body_cell(u.p)
 if not inside(from) or not inside(p) or terrain[idx(p)] == 2:
  return
 u.erase("arrival")
 u.path = Array(astar.get_id_path(from,p))
 if u.path.size() > 0:
  u.path.pop_front()
  if _foot(u.kind) and end.is_finite():
   u.arrival = end
   if u.path.is_empty() and u.p.distance_squared_to(end)>0.0004:
    u.path = [p]

func _formation(center: Vector2, f: int, needed: int, reserve_center: bool) -> Array[Vector2]:
 var slots: Array[Vector2] = []
 for ring in range(1 if reserve_center else 0,10):
  var count := maxi(1,ring*6)
  for i in count:
   var p := center+Vector2.RIGHT.rotated(TAU*(float(i)/count+float(ring%2)*0.0625))*float(ring)*0.54
   if _walkable(p,f):
    slots.append(p)
   if slots.size()>=needed:
    return slots
 return slots

const WALL_LINE_LIMIT := 32

static func wall_line_cells(start: Vector2i, finish: Vector2i) -> Array[Vector2i]:
 var cells: Array[Vector2i] = [start]
 var span := (finish-start).abs()
 var sign_x := signi(finish.x-start.x)
 var sign_y := signi(finish.y-start.y)
 var used := Vector2i.ZERO
 var p := start
 while p!=finish and cells.size()<WALL_LINE_LIMIT:
  if used.x<span.x and (used.y>=span.y or (2*used.x+1)*span.y<=(2*used.y+1)*span.x):
   p.x+=sign_x
   used.x+=1
  else:
   p.y+=sign_y
   used.y+=1
  cells.append(p)
 return cells

func _build_wall_line(f: int, start: Vector2i, finish: Vector2i) -> bool:
 if not inside(finish):
  return false
 var placed := false
 for p in wall_line_cells(start,finish):
  var present := build_at(p)
  if not present.is_empty() and present.kind=="wall" and present.f==f and present.hp>0:
   continue
  if not command(f,"build",p,"wall",[]):
   break
  placed=true
 return placed

func command(f: int, action: String, where: Vector2i, choice: String, ids: Array) -> bool:
 if f not in active_factions or not inside(where) or s.get("ended",false) or s.winner >= 0:
  return false
 match action:
  "strike","capture_building":
   var object := attack_object_at(where) if action=="strike" else build_at(where)
   if object.is_empty() or object.hp<=0 or allied(object.f,f) or ids.size()>96:
    return false
   if action=="capture_building" and (object.kind=="wall" or object.ready<1.0):
    return false
   var affected := 0
   for u in s.units:
    if u.f!=f or u.id not in ids or u.hp<=0:
     continue
    if action=="capture_building" and not _foot(u.kind):
     continue
    if u.kind=="air":
     AirOrders.strike(u,where,affected)
    else:
     _set_objective(u,where,action,affected)
    affected += 1
   return affected>0
  "order":
   if ids.size() > 96:
    return false
   var group: Array = []
   var feet := 0
   var heavy := false
   for u in s.units:
    if u.f == f and u.id in ids:
     group.append(u)
     if _foot(u.kind):
      feet += 1
     elif _radius(u.kind)>0.0:
      heavy = true
   var marks: Array = _formation(Vector2(where)+Vector2(0.5,0.5),f,feet,heavy) if group.size()>1 and feet>0 and terrain[idx(where)]!=2 else []
   var wing := 0
   for u in group:
    u.erase("building_order")
    u.erase("building_cell")
    if u.kind=="air":
     var offset := Vector2.from_angle(float(wing)*2.39996)*0.45*sqrt(float(wing))
     AirOrders.relocate(u,Vector2(where)+Vector2(0.5,0.5)+offset,wing)
     wing += 1
     continue
    if not _foot(u.kind) or marks.is_empty():
     route(u,where)
     continue
    var nearest := 0
    var gap := INF
    for i in marks.size():
     var d: float = u.p.distance_squared_to(marks[i])
     if d<gap:
      gap = d
      nearest = i
    var position: Vector2 = marks.pop_at(nearest)
    route(u,_body_cell(position),position)
   return not group.is_empty()
  "wall_line":
   if ids.size()!=2 or typeof(ids[0])!=TYPE_INT or typeof(ids[1])!=TYPE_INT:
    return false
   if ids[0]<0 or ids[0]>=width or ids[1]<0 or ids[1]>=height:
    return false
   return _build_wall_line(f,where,Vector2i(ids[0],ids[1]))
  "build":
   if not BUILD.has(choice) or terrain[idx(where)] == 2 or s.owner[idx(where)] != f or where in sites or resource_tiles.has(where) or not build_at(where).is_empty() or s.build.size() >= 160:
    return false
   if choice=="silo" and s.build.any(func(b):return b.f==f and b.kind=="silo" and b.hp>0):
    return false
   if not pay(f, BUILD[choice]):
    return false
   s.ruins = s.ruins.filter(func(r): return r.p!=where)
   s.build.append({"p":where,"kind":choice,"f":f,"hp":BUILD[choice][3],"ready":0.0,"cool":0.0})
   return true
  "train":
   return _enqueue_unit(f,where,choice)
  "pulse":
   var center := launch_center(f)
   if center.is_empty() or s.pulse[f]>0.0 or s.ultimates.any(func(e):return e.f==f) or not pay(f,ULTIMATE_COST):
    return false
   var point := Vector2(where)+Vector2(0.5,0.5)
   var execute: float = s.time+ULTIMATE_COUNTDOWN
   var warning := {"a":point,"b":point,"life":ULTIMATE_COUNTDOWN,"duration":ULTIMATE_COUNTDOWN,"f":f,"kind":"nuke_warning","radius":ULTIMATE_RADIUS}
   s.ultimates.append({"p":point,"f":f,"source":center.p,"time":execute,"warning":warning})
   s.fx.append(warning)
   return true
 return false

func _enqueue_unit(f: int, cell: Vector2i, kind: String) -> bool:
 if not PRODUCTION_SECONDS.has(kind):
  return false
 var producer := build_at(cell)
 if producer.is_empty() or producer.f!=f or producer.hp<=0 or producer.ready<1.0 or kind not in PRODUCER_UNITS.get(producer.kind,[]):
  return false
 var queue: Array = producer.get("queue",[])
 if queue.size()>=PRODUCTION_LIMIT or not pay(f,TROOP[kind]):
  return false
 var duration: float = PRODUCTION_SECONDS[kind]
 queue.append({"kind":kind,"left":duration,"duration":duration})
 producer["queue"]=queue
 return true

func _tick_production(dt: float) -> void:
 for producer in s.build:
  var queue: Array = producer.get("queue",[])
  if queue.is_empty() or producer.hp<=0 or producer.ready<1.0:
   continue
  var job: Dictionary = queue[0]
  job.left=maxf(0.0,float(job.left)-dt)
  if job.left>0.00001 or s.units.size()>=96:
   continue
  var at := Vector2(producer.p)+Vector2(.5,.5)
  var count: int = s.units.size()
  spawn(producer.f,job.kind,at)
  if s.units.size()>count:
   queue.pop_front()

func _bot_producer(f: int, kind: String) -> Dictionary:
 for b in s.build:
  if b.f==f and b.kind==kind and b.hp>0:
   return b
 return {}

func _bot_try_producer(f: int, home: Vector2i, kind: String) -> void:
 if not _bot_producer(f,kind).is_empty():
  return
 for dx in [-1,1,-2,2,0]:
  for dy in [0,-1,1,-2,2]:
   if command(f,"build",home+Vector2i(dx,dy),kind,[]):
    return

func launch_center(f: int) -> Dictionary:
 for b in s.build:
  if b.f==f and b.kind=="silo" and b.ready>=1.0 and b.hp>=BUILD.silo[3]:
   return b
 return {}

func _resolve_ultimates() -> void:
 var pending: Array = []
 for event in s.ultimates:
  var f: int = event.f
  var b := build_at(event.source)
  if b.is_empty() or b.f!=f or b.kind!="silo" or b.ready<1.0 or b.hp<BUILD.silo[3]:
   event.warning.life = 0.0
   earn(f,ULTIMATE_COST[0],ULTIMATE_COST[1],ULTIMATE_COST[2])
   continue
  if s.time<event.time:
   pending.append(event)
   continue
  var point: Vector2 = event.p
  s.pulse[f] = 100.0
  for u in s.units:
   if not allied(f,u.f) and u.p.distance_squared_to(point) <= ULTIMATE_RADIUS*ULTIMATE_RADIUS:
    u.hp -= 260.0
  for structure in s.build:
   var p := Vector2(structure.p)+Vector2(.5,.5)
   if not allied(f,structure.f) and p.distance_squared_to(point)<=ULTIMATE_RADIUS*ULTIMATE_RADIUS:
    structure.hp -= 320.0
  for base in _hq_targets():
   var location := Vector2(base.p)+Vector2(.5,.5)
   if not allied(f,base.f) and location.distance_squared_to(point)<=ULTIMATE_RADIUS*ULTIMATE_RADIUS:
    base.hp -= 230.0
  s.fx.append({"a":point,"b":point,"life":3.2,"duration":3.2,"f":f,"kind":"nuke","radius":ULTIMATE_RADIUS})
 s.ultimates = pending

func attack_object_at(at: Vector2i) -> Dictionary:
 var building := build_at(at)
 if not building.is_empty():
  return building
 for base in s.sites:
  if base.get("is_capital",false) and not base.get("destroyed",false) and base.p==at:
   return base
 return {}

func _hq_targets() -> Array:
 return s.sites.filter(func(b):return b.get("is_capital",false) and not b.get("destroyed",false) and float(b.get("hp",0.0))>0.0)

func _ruin_base(b: Dictionary) -> void:
 b["destroyed"]=true
 b.f=-1
 b.hp=0.0
 if s.ruins.size()>=128:
  s.ruins.pop_front()
 s.ruins.append({"p":b.p,"kind":"capital"})
 var center := Vector2(b.p)+Vector2(.5,.5)
 s.fx.append({"a":center,"b":center,"life":1.1,"f":int(b.get("home_f",-1)),"kind":"boom"})

func _check_base_victory() -> void:
 var alive := {}
 var counts := [0,0,0,0]
 for base in _hq_targets():
  var team := team_for(int(base.get("home_f",base.f)))
  if team>=0:
   alive[team]=true
   counts[team]+=1
 s.base_counts=counts
 if alive.size()<=1:
  var surviving: Array = alive.keys()
  s.ended=true
  s.draw=surviving.is_empty()
  s.winner_team=-1 if surviving.is_empty() else int(surviving[0])
  s.winner=s.winner_team

func _set_objective(u: Dictionary, where: Vector2i, mode: String, lane: int) -> void:
 u["building_order"] = mode
 u["building_cell"] = where
 u.path = []
 u.erase("arrival")
 var center := Vector2(where)+Vector2(.5,.5)
 var distance: float = center.distance_to(u.p)
 var band: float = .89 if mode=="capture_building" else maxf(.62,float(TROOP[u.kind][6])*.77)
 if distance<=band:
  return
 var approach: Vector2 = center.direction_to(u.p)
 if approach.is_zero_approx():
  approach = Vector2.RIGHT
 var lanes := [0.0,.38,-.38,.75,-.75,1.09,-1.09,1.50,-1.50,PI]
 for i in lanes.size():
  var angle: float = lanes[(i+lane)%lanes.size()]
  var aim := center+approach.rotated(angle)*band
  if not _walkable(aim,u.f):
   continue
  route(u,_body_cell(aim),aim if _foot(u.kind) else Vector2.INF)
  if not u.path.is_empty():
   return

func _resolve_building_captures(dt: float) -> void:
 var targets := {}
 for u in s.units:
  if u.hp>0 and _foot(u.kind) and u.get("building_order","")=="capture_building":
   targets[u.get("building_cell",Vector2i(-1,-1))]=true
 for b in s.build:
  if b.hp<=0 or b.ready<1.0 or b.kind=="wall":
   continue
  if not targets.has(b.p):
   if float(b.get("claim_progress",0.0))>0.0:
    b.claim_progress=maxf(0.0,float(b.claim_progress)-dt*1.25)
   continue
  var center := Vector2(b.p)+Vector2(.5,.5)
  var mask := 0
  var denied := false
  for u in s.units:
   if u.hp<=0 or u.kind=="air" or u.p.distance_squared_to(center)>1.64:
    continue
   if allied(u.f,b.f):
    denied = true
   elif _foot(u.kind) and u.get("building_order","")=="capture_building" and u.get("building_cell",Vector2i(-1,-1))==b.p:
    mask |= 1<<u.f
  var flag := _sole_team(mask)
  var progress: float = float(b.get("claim_progress",0.0))
  if denied or flag<0:
   b["claim_progress"] = maxf(0.0,progress-dt*1.25)
   continue
  if int(b.get("claim_team",-1))!=flag:
   progress = 0.0
  var faction: int = _faction_at(mask,int(b.get("claim_f",-1)))
  b["claim_team"] = flag
  b["claim_f"] = faction
  b["claim_progress"] = progress+dt
  if b.claim_progress >= 4.2:
   b.f = faction
   b["claim_progress"] = 0.0
   b["claim_team"] = -1
   b["claim_f"] = -1
   b.cool = .6
   b.erase("queue")
   s.owner[idx(b.p)] = faction
   s.fx.append({"a":center,"b":center,"life":0.9,"f":faction,"kind":"capture"})

func tick(dt: float, bots: Array) -> void:
 if s.get("ended",false) or s.winner >= 0:
  return
 s.time += dt
 _index_tick_targets()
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
 _crowd_index()
 var structures: Array = s.build+_hq_targets() if dt>.25 else []
 for u in s.units:
  if u.hp <= 0:
   continue
  u.cool = maxf(0,u.cool-dt)
  var spec: Array = TROOP[u.kind]
  if u.kind=="air":
   AirOrders.step(self,u,dt,spec[4])
   continue
  var target := {}
  var impact := Vector2.ZERO
  var dist: float = spec[6]
  var mode: String = u.get("building_order","")
  var cell: Vector2i = u.get("building_cell",Vector2i(-1,-1))
  var focus: Dictionary = attack_object_at(cell) if mode=="strike" else (build_at(cell) if mode=="capture_building" else {})
  if not focus.is_empty() and (focus.hp<=0 or allied(u.f,focus.f)):
   focus = {}
  if focus.is_empty() and mode!="":
   u.erase("building_order")
   u.erase("building_cell")
   mode = ""
  elif mode=="strike":
   var fp := Vector2(cell)+Vector2(.5,.5)
   if u.p.distance_to(fp)<=dist:
    target = focus
    impact = fp
    dist = 0.0
  var enemies: Array = s.units if dt>.25 else _near_targets(_tick_unit_buckets,u.p,dist+1.15)
  for e in enemies:
   if allied(e.f,u.f) or e.hp <= 0 or (e.kind == "air" and _foot(u.kind)):
    continue
   var d: float = u.p.distance_to(e.p)
   if d < dist:
    target = e
    impact = e.p
    dist = d
  var nearby_structures: Array = structures if dt>.25 else _near_targets(_tick_structure_buckets,u.p,dist)
  for b in nearby_structures:
   if allied(b.f,u.f) or b.hp <= 0 or (mode=="capture_building" and b.p==cell):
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
    damage *= 1.65 if target.get("kind") == "armor" or target.has("ready") or target.get("is_capital",false) else 0.85
   elif u.kind == "armor" and (target.has("ready") or target.get("is_capital",false)):
    damage *= 1.55
   elif u.kind == "infantry" and target.get("kind") == "armor":
    damage *= 0.54
   target.hp -= damage
   var effect := {"a":u.p,"b":impact,"life":0.26,"f":u.f,"kind":u.kind}
   if u.kind in ["infantry","grenadier"]:
    effect["unit_id"] = int(u.id)
    effect["shot_at"] = float(s.time)
   s.fx.append(effect)
  var executing: bool = mode=="capture_building" or (mode=="strike" and not focus.is_empty() and u.p.distance_squared_to(Vector2(cell)+Vector2(.5,.5))>float(spec[6])*float(spec[6]))
  if not u.path.is_empty() and (target.is_empty() or executing):
   if _foot(u.kind) and u.has("arrival") and u.path.size()>1 and u.p.distance_squared_to(u.arrival)<6.25 and _direct_ground(u.p,u.arrival,u.f):
    u.path = [_body_cell(u.arrival)]
   var p: Vector2i = u.path[0]
   var center: Vector2 = u.get("arrival",Vector2(p)+Vector2(0.5,0.5)) if u.path.size()==1 else Vector2(p)+Vector2(0.5,0.5)
   var wall := build_at(p)
   if u.kind == "air" or wall.is_empty() or wall.kind != "wall" or allied(wall.f,u.f):
    if _radius(u.kind)>0.0:
     _step_crowd(u,center,spec[4]*dt)
    else:
     u.p = u.p.move_toward(center, spec[4]*dt)
    var reach := 0.24 if u.path.size()>1 and _radius(u.kind)>0.0 else 0.025
    if u.p.distance_to(center) < reach:
     u.path.pop_front()
 for u in s.units:
  if u.hp <= 0:
   s.fx.append({"a":u.p,"b":u.p,"life":0.65,"f":u.f,"kind":"boom"})
 _resolve_building_captures(dt)
 _resolve_ultimates()
 _tick_production(dt)
 for base in s.sites:
  if base.get("is_capital",false) and not base.get("destroyed",false) and float(base.get("hp",0.0))<=0.0:
   _ruin_base(base)
 for b in s.build:
  if b.hp <= 0:
   if s.ruins.size()>=128:
    s.ruins.pop_front()
   s.ruins.append({"p":b.p,"kind":b.kind})
   var p := Vector2(b.p)+Vector2(0.5,0.5)
   s.fx.append({"a":p,"b":p,"life":0.75,"f":b.f,"kind":"boom"})
 s.units = s.units.filter(func(u): return u.hp > 0)
 s.build = s.build.filter(func(b): return b.hp > 0)
 _tick_indexed=false
 var grow: bool = s.time>=_next_border_refresh
 if grow:
  _next_border_refresh=s.time+.40
 influence(dt,grow)
 _check_base_victory()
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

func influence(dt: float, grow: bool = true) -> void:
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
 for site in s.sites:
  if site.get("is_capital",false):
   if not site.get("destroyed",false):
    s.owner[idx(site.p)] = site.f
  else:
   _capture(site,control[idx(site.p)],dt)
 for resource in s.resource_sites:
  _capture(resource,control[idx(resource.p)],dt)

 if not grow:
  return
 # Completed infrastructure extends controlled land, not plans, walls or empty space over water.
 for structure in s.build:
  if structure.hp<=0 or structure.ready<1.0 or structure.kind in ["wall","aa","mg"]:
   continue
  var frontier: Array[Vector2i] = [structure.p]
  var visited := {structure.p:true}
  for depth in range(2):
   var next: Array[Vector2i] = []
   for origin in frontier:
    for step in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
     var tile: Vector2i = origin+step
     if not inside(tile) or visited.has(tile):
      continue
     visited[tile]=true
     var j := idx(tile)
     if terrain[j]==2 or tile in sites or resource_tiles.has(tile):
      continue
     if control[j]!=0 and _sole_team(control[j])!=team_for(structure.f):
      continue
     if s.owner[j]<0:
      s.owner[j]=structure.f
     if allied(int(s.owner[j]),structure.f):
      next.append(tile)
   frontier=next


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
  if s.time>=5.0:
   _bot_try_producer(f,home,"barracks")
  if s.time>=18.0:
   _bot_try_producer(f,home,"factory")
  var planned := 0
  for b in s.build:
   if b.f==f:
    planned += b.get("queue",[]).size()
  if s.time>=7.0 and mine.size()+planned<(6 if map_id=="duel" else 5):
   var foot := _bot_producer(f,"barracks")
   var factory := _bot_producer(f,"factory")
   var k: String = ["infantry","grenadier","armor"][rng.randi_range(0,2)]
   if k=="armor" and not factory.is_empty():
    command(f,"train",factory.p,k,[])
   elif not foot.is_empty():
    command(f,"train",foot.p,"infantry" if k=="armor" else k,[])
  if s.time>34.0 and bank[2]>=34.0 and mine.size()+planned<7:
   var field := _bot_producer(f,"hangar")
   if not field.is_empty():
    command(f,"train",field.p,"air",[])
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
  if c.get("destroyed",false) or allied(c.f,f):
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
 if not attack_object_at(goal).is_empty() and not allied(f,attack_object_at(goal).f):
  command(f,"strike",goal,"",group)
 else:
  command(f,"order",goal,"",group)

# No private simulation paths/cooldowns in the traffic sent to clients.
func replica() -> Dictionary:
 var copy := s.duplicate()
 var units: Array = []
 for u in s.units:
  var item := {"id":u.id,"f":u.f,"kind":u.kind,"p":u.p,"hp":u.hp}
  if u.kind=="air":
   item["altitude"] = u.get("altitude",AirOrders.CRUISE_HEIGHT)
   item["heading"] = u.get("heading",Vector2.RIGHT)
   item["air_phase"] = u.get("air_phase","cruise")
  units.append(item)
 copy.units = units
 return copy
