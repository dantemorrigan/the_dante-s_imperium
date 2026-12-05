extends RefCounted
## Server-side team vision. Pass only frame() results to a player or LAN peer.

const UNKNOWN := 0
const EXPLORED := 1
const VISIBLE := 2

var explored: Dictionary = {}
var remembered_owner: Dictionary = {}
var remembered_resources: Dictionary = {}
var map_id := ""
var dimensions := Vector2i.ZERO

func reset() -> void:
 explored.clear()
 remembered_owner.clear()
 remembered_resources.clear()
 map_id = ""
 dimensions = Vector2i.ZERO

func frame(sim, faction: int) -> Dictionary:
 var state: Dictionary = sim.replica()
 var size := Vector2i(sim.width,sim.height)
 var id: String = sim.map_id
 if map_id != id or dimensions != size:
  reset()
  map_id = id
  dimensions = size
 var team: int = sim.team_for(faction)
 var count := size.x * size.y
 var vis := PackedByteArray()
 vis.resize(count)

 if team >= 0:
  for i in range(count):
   if sim.allied(faction,int(state.owner[i])):
    vis[i] = VISIBLE
  for c: Dictionary in state.sites:
   if sim.allied(faction,int(c.f)):
    _reveal(vis,Vector2(c.p)+Vector2(0.5,0.5),4.8 if c.get("is_capital",false) else 3.8)
  for b: Dictionary in state.build:
   if sim.allied(faction,int(b.f)) and float(b.get("ready",1.0)) >= 1.0:
    _reveal(vis,Vector2(b.p)+Vector2(0.5,0.5),4.1 if b.kind == "hangar" else 2.65)
  for u: Dictionary in state.units:
   if sim.allied(faction,int(u.f)):
    _reveal(vis,u.p,6.6 if u.kind in ["air","helicopter"] else 4.65)

 var visited := _history(explored,team,count)
 var past_owner := _history_owner(team,count)
 var masked_owner := PackedInt32Array()
 masked_owner.resize(count)
 for i in range(count):
  if vis[i] == VISIBLE:
   visited[i] = EXPLORED
   past_owner[i] = int(state.owner[i])
  elif visited[i] != UNKNOWN:
   vis[i] = EXPLORED
  masked_owner[i] = past_owner[i] if vis[i] > UNKNOWN else -1
 explored[team] = visited
 remembered_owner[team] = past_owner
 state.owner = masked_owner
 state.visibility = vis

 var clean_sites: Array = []
 for city: Dictionary in state.sites:
  var c := city.duplicate(true)
  var ours: bool = city.get("is_capital",false) and sim.allied(faction,int(city.get("home_f",-1)))
  if not ours and not _is_visible(vis,Vector2(city.p)+Vector2(0.5,0.5)):
   var at := Vector2i(city.p)
   c["f"] = masked_owner[at.y*size.x+at.x] if _inside(at) else -1
   c["claim"] = -1
   c["claim_team"] = -1
   c["prog"] = 0.0
   if c.get("is_capital",false):
    c["hp"] = sim.HQ_HP
    c["destroyed"] = false
  clean_sites.append(c)
 state.sites = clean_sites
 state.build = state.build.filter(func(b): return sim.allied(faction,int(b.f)) or _is_visible(vis,Vector2(b.p)+Vector2(0.5,0.5))).duplicate(true)
 for b in state.build:
  if not sim.allied(faction,int(b.f)):
   b.erase("queue")
 state.ruins = state.get("ruins",[]).filter(func(r): return _is_visible(vis,Vector2(r.p)+Vector2(.5,.5))).duplicate(true)
 state.units = state.units.filter(func(u): return sim.allied(faction,int(u.f)) or _is_visible(vis,u.p)).duplicate(true)
 for u in state.units:
  if not sim.allied(faction,int(u.f)):
   for key in ["path","arrival","building_order","building_cell","air_target","air_anchor","wing","air_hold","egress_until","exit_heading"]:
    u.erase(key)
 # A firing line carries two positions. If either endpoint is hidden, the event is omitted.
 state.fx = state.fx.filter(func(fx):
  if fx.kind in ["nuke_warning","nuke"]:
   if sim.allied(faction,int(fx.f)) or _is_visible(vis,fx.b):
    return true
   var radius: float = float(fx.get("radius",0.0))
   return state.units.any(func(u):return sim.allied(faction,int(u.f)) and Vector2(u.p).distance_to(fx.b)<=radius) or state.build.any(func(b):return sim.allied(faction,int(b.f)) and (Vector2(b.p)+Vector2(.5,.5)).distance_to(fx.b)<=radius)
  return _is_visible(vis,fx.a) and _is_visible(vis,fx.b)
 ).duplicate(true)
 if state.has("resource_sites"):
  state.resource_sites = _filter_resources(state.resource_sites,vis,team)

 state.ultimates = state.get("ultimates",[]).filter(func(e):return sim.allied(faction,int(e.f))).map(func(e): return {"f":e.f,"time":e.time})
 var masked_budget: Array = []
 var masked_pulse: Array = []
 for f in range(state.budget.size()):
  masked_budget.append(state.budget[f].duplicate() if sim.allied(faction,f) else [0.0,0.0,0.0])
  masked_pulse.append(state.pulse[f] if sim.allied(faction,f) else 0.0)
 state.budget = masked_budget
 state.pulse = masked_pulse
 return state

func _history(store: Dictionary, team: int, count: int) -> PackedByteArray:
 if store.has(team):
  return store[team]
 var result := PackedByteArray()
 result.resize(count)
 return result

func _history_owner(team: int, count: int) -> PackedInt32Array:
 if remembered_owner.has(team):
  return remembered_owner[team]
 var result := PackedInt32Array()
 result.resize(count)
 result.fill(-1)
 return result

func _inside(p: Vector2i) -> bool:
 return p.x >= 0 and p.x < dimensions.x and p.y >= 0 and p.y < dimensions.y

func _is_visible(vis: PackedByteArray, pos: Vector2) -> bool:
 var p := Vector2i(pos.floor())
 return _inside(p) and vis[p.y*dimensions.x+p.x] == VISIBLE

func _reveal(vis: PackedByteArray, center: Vector2, radius: float) -> void:
 var x0 := maxi(0,floori(center.x-radius))
 var x1 := mini(dimensions.x-1,floori(center.x+radius))
 var y0 := maxi(0,floori(center.y-radius))
 var y1 := mini(dimensions.y-1,floori(center.y+radius))
 var squared := radius * radius
 for y in range(y0,y1+1):
  for x in range(x0,x1+1):
   if center.distance_squared_to(Vector2(x+0.5,y+0.5)) <= squared:
    vis[y*dimensions.x+x] = VISIBLE

func _filter_resources(sites: Array, vis: PackedByteArray, team: int) -> Array:
 var memory: Dictionary = remembered_resources.get(team,{})
 var copy: Array = []
 for i in range(sites.size()):
  var original: Dictionary = sites[i]
  var at := Vector2(original.get("p",Vector2i(-1,-1)))
  if _is_visible(vis,at+Vector2(0.5,0.5)):
   memory[i] = original.duplicate(true)
   copy.append(memory[i].duplicate(true))
   continue
  var previous: Dictionary = memory.get(i,{})
  # Static coordinates/type are part of the unchanging public map. Captures/production are not.
  var clean: Dictionary = {}
  for key in ["p","kind","type","name","id","resource","label","amount","yield","icon","capture_seconds","unlock_at"]:
   if original.has(key):
    clean[key] = original[key]
  for key in ["f","owner","team","owner_team"]:
   if original.has(key):
    clean[key] = previous.get(key,-1)
  for key in ["claim","claim_team"]:
   if original.has(key):
    clean[key] = -1
  for key in ["prog","progress","capture","stock","remaining"]:
   if original.has(key):
    clean[key] = 0.0
  if original.has("contested"):
   clean.contested = false
  copy.append(clean)
 remembered_resources[team] = memory
 return copy
