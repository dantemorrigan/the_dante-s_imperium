extends RefCounted

const W := 32
const H := 24
const CAP := [Vector2i(4,4), Vector2i(27,4), Vector2i(27,19), Vector2i(4,19)]
const CITIES := ["Вашингтон","Москва","Пекин","Тегеран","Бостон","Казань","Тяньцзинь","Исфахан","Рубеж","Перевал","Дельта","Форпост"]
const SITES := [Vector2i(4,4),Vector2i(27,4),Vector2i(27,19),Vector2i(4,19),Vector2i(9,8),Vector2i(22,8),Vector2i(22,15),Vector2i(9,15),Vector2i(13,5),Vector2i(18,18),Vector2i(13,18),Vector2i(18,5)]
const NAMES := ["США","Россия","Китай","Иран"]
# Costs and output are fictional board-game values.
const BUILD := {
 "market":[45,15,0,80], "factory":[35,25,0,90], "rig":[40,20,0,75],
 "wall":[10,20,0,130], "hangar":[65,45,10,110]
}
const TROOP := {"armor":[35,20,5,85,2.1,14,1.9], "air":[55,20,25,53,4.0,12,2.7]}
var terrain := PackedByteArray()
var astar := AStarGrid2D.new()
var s: Dictionary
var next_id := 1
var rng := RandomNumberGenerator.new()
var bot_clock := 0.0

func _init() -> void:
 terrain.resize(W * H)
 astar.region = Rect2i(0,0,W,H)
 astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
 astar.update()
 for y in range(H):
  for x in range(W):
   var p := Vector2i(x,y)
   var dx := x - (15 + int(2.0 * sin(y * 0.34)))
   var t := 0
   if x > 0 and x < W - 1 and (y < 3 or y > 20) and absi(dx) < 3:
    t = 2
   elif absi(dx) < 2 and y > 3 and y < 20 and y not in [5,6,11,12,17,18]:
    t = 2
   elif ((x * 37 + y * 61 + x * y * 17) % 29) < 5:
    t = 1
   if p in SITES or p in CAP:
    t = 0
   terrain[idx(p)] = t
   astar.set_point_solid(p, t == 2)

func idx(p: Vector2i) -> int:
 return p.y * W + p.x

func inside(p: Vector2i) -> bool:
 return p.x >= 0 and p.x < W and p.y >= 0 and p.y < H

func start() -> Dictionary:
 rng.seed = 3077
 next_id = 1
 bot_clock = 0.0
 var owner := PackedInt32Array()
 owner.resize(W * H)
 owner.fill(-1)
 var budget: Array = []
 s = {"owner":owner,"sites":[],"build":[],"units":[],"budget":budget,"fx":[],"time":0.0,"winner":-1,"hold":0.0,"leader":-1,"pulse":[0.0,0.0,0.0,0.0]}
 for i in range(4):
  budget.append([105.0,75.0,50.0])
  for yy in range(-2,3):
   for xx in range(-3,4):
    var at: Vector2i = CAP[i] + Vector2i(xx,yy)
    if inside(at) and terrain[idx(at)] != 2:
     owner[idx(at)] = i
  for k in range(3):
   spawn(i,"armor",Vector2(CAP[i] + Vector2i(k-1,1)) + Vector2(0.5,0.5))
 s.owner = owner
 for i in range(SITES.size()):
  var f := i if i < 4 else (-1 if i >= 8 else i-4)
  var p: Vector2i = SITES[i]
  s.sites.append({"p":p,"f":f,"claim":-1,"prog":0.0})
  s.owner[idx(p)] = f
 return s

func spawn(f: int, kind: String, p: Vector2) -> void:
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
 if f < 0 or f > 3 or not inside(where) or s.winner >= 0:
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
   if not BUILD.has(choice) or terrain[idx(where)] == 2 or s.owner[idx(where)] != f or where in SITES or not build_at(where).is_empty() or s.build.size() >= 160:
    return false
   if not pay(f, BUILD[choice]):
    return false
   s.build.append({"p":where,"kind":choice,"f":f,"hp":BUILD[choice][3],"ready":0.0})
   return true
  "train":
   if not TROOP.has(choice) or s.units.size() >= 96:
    return false
   var anchor := false
   if choice == "armor":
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
    if u.p.distance_to(point) < 2.45:
     u.hp -= 65
   for b in s.build:
    if (Vector2(b.p)+Vector2(0.5,0.5)).distance_to(point) < 2.45:
     b.hp -= 85
   s.fx.append({"a":point,"b":point,"life":1.5,"f":f,"kind":"pulse"})
   return true
 return false

func tick(dt: float, bots: Array) -> void:
 if s.winner >= 0:
  return
 s.time += dt
 for f in range(4):
  s.pulse[f] = maxf(0.0,s.pulse[f]-dt)
  earn(f,0.9*dt,0.35*dt,0.25*dt)
 for site in s.sites:
  if site.f >= 0:
   earn(site.f,dt*(1.9 if site.p in CAP else 0.9),dt*0.25,dt*0.15)
 for b in s.build:
  b.ready = minf(1.0,b.ready+dt/4.0)
  if b.ready < 1.0 or s.owner[idx(b.p)] != b.f:
   continue
  match b.kind:
   "market": earn(b.f,dt*2.7,0,0)
   "factory": earn(b.f,0,dt*1.35,0)
   "rig": earn(b.f,0,0,dt*1.6)
 for u in s.units:
  if u.hp <= 0:
   continue
  u.cool = maxf(0,u.cool-dt)
  var spec: Array = TROOP[u.kind]
  var target := {}
  var impact := Vector2.ZERO
  var dist: float = spec[6]
  for e in s.units:
   if e.f == u.f or e.hp <= 0:
    continue
   var d: float = u.p.distance_to(e.p)
   if d < dist:
    target = e
    impact = e.p
    dist = d
  for b in s.build:
   if b.f == u.f or b.hp <= 0:
    continue
   var bp := Vector2(b.p)+Vector2(0.5,0.5)
   var d: float = u.p.distance_to(bp)
   if d < dist:
    target = b
    impact = bp
    dist = d
  if not target.is_empty() and u.cool <= 0:
   u.cool = 0.75
   target.hp -= spec[5]
   s.fx.append({"a":u.p,"b":impact,"life":0.26,"f":u.f,"kind":u.kind})
  if not u.path.is_empty() and (target.is_empty() or u.kind == "air"):
   var p: Vector2i = u.path[0]
   var center := Vector2(p) + Vector2(0.5,0.5)
   var wall := build_at(p)
   if u.kind == "air" or wall.is_empty() or wall.kind != "wall" or wall.f == u.f:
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
   bot(f)

func earn(f: int, a: float, b: float, c: float) -> void:
 var bank: Array = s.budget[f]
 bank[0] = minf(999,bank[0]+a)
 bank[1] = minf(999,bank[1]+b)
 bank[2] = minf(999,bank[2]+c)

func influence(dt: float) -> void:
 var control := PackedInt32Array()
 control.resize(W*H)
 for u in s.units:
  if u.kind != "armor":
   continue
  var at := Vector2i(u.p)
  for dy in range(-1,2):
   for dx in range(-1,2):
    if absi(dx)+absi(dy)>1:
     continue
    var p := at+Vector2i(dx,dy)
    if inside(p) and terrain[idx(p)] != 2:
     control[idx(p)] |= 1 << u.f
 for i in range(4):
  for j in range(control.size()):
   if control[j] == (1 << i):
    s.owner[j] = i
 var counts := [0,0,0,0]
 for site in s.sites:
  var p: Vector2i = site.p
  var lead := -1
  for f in range(4):
   if control[idx(p)] == (1 << f):
    lead = f
  if lead < 0 or lead == site.f:
   site.prog = maxf(0.0,site.prog-dt)
  else:
   if site.claim != lead:
    site.claim = lead
    site.prog = 0.0
   site.prog += dt
   if site.prog >= (5.0 if p in CAP else 2.5):
    site.f = lead
    site.prog = 0.0
    var at := Vector2(p)+Vector2(0.5,0.5)
    s.fx.append({"a":at,"b":at,"life":0.9,"f":lead,"kind":"capture"})
  s.owner[idx(p)] = site.f
  if p in CAP and site.f >= 0:
   counts[site.f] += 1
 var leader: int = counts.find(3)
 if 4 in counts:
  leader = counts.find(4)
 if leader != s.leader or leader < 0:
  s.hold = 0.0
 s.leader = leader
 if leader >= 0:
  s.hold += dt
  if s.hold >= 45:
   s.winner = leader

func bot(f: int) -> void:
 var mine: Array = s.units.filter(func(u): return u.f == f)
 var owned: Array = s.sites.filter(func(c): return c.f == f)
 if owned.is_empty():
  return
 var home: Vector2i = owned[0].p
 if mine.size() < 5:
  command(f,"train",home,"armor",[])
 if rng.randf() < 0.48:
  var p := home + Vector2i(rng.randi_range(-2,2),rng.randi_range(-2,2))
  command(f,"build",p,["market","factory","rig","wall","hangar"][rng.randi_range(0,4)],[])
 for b in s.build:
  if b.f == f and b.kind == "hangar" and mine.size() < 7:
   command(f,"train",b.p,"air",[])
   break
 var best := INF
 var goal := home
 for c in s.sites:
  if c.f == f:
   continue
  var weight: float = Vector2(home).distance_to(Vector2(c.p))
  if c.f == -1:
   weight -= 4.0
  elif s.time > 90 and c.p in CAP:
   weight -= 5.0
  if weight < best:
   best = weight
   goal = c.p
 if s.time > 7:
  var group: Array = []
  for u in mine:
   if u.path.is_empty() or rng.randf() < 0.15:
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
