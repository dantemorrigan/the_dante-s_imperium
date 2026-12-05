extends SceneTree
# Accelerated matches from normal map spawns; only the commands available to a player are used.
const Sim = preload("res://game/sim.gd")
var failures := 0

func _initialize() -> void:
 call_deferred("_run")

func check(ok: bool, label: String) -> void:
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:
  failures += 1

func _run() -> void:
 for map in ["duel","teams"]:
  var sim := Sim.new()
  sim.configure_map(map)
  sim.start()
  var team: Array = [0] if map=="duel" else [0,3]
  var enemies: Array = [1] if map=="duel" else [1,2]
  var spawn_ok: bool = sim.s.units.size()==sim.active_factions.size()*3
  for u in sim.s.units:
   spawn_ok = spawn_ok and sim.inside(Vector2i(u.p.floor())) and sim.terrain[sim.idx(Vector2i(u.p.floor()))]!=2
   spawn_ok = spawn_ok and u.p.distance_to(Vector2(sim.capitals[u.f])+Vector2(.5,.5))<2.0
  check(spawn_ok,map+": every faction spawns near its own capital")
  var orders := 0
  var recruit := 0
  for i in range(4300):
   if i%18==0:
    for f in team:
     var own: Array = sim.s.sites.filter(func(c):return c.f==f)
     var mine: Array = sim.s.units.filter(func(u):return u.f==f)
     var objective: Vector2i = sim.capitals[1 if f==0 else 2]
     if sim.s.sites[1 if f==0 else 2].get("destroyed",false):
      for e in enemies:
       if not sim.s.sites[e].get("destroyed",false):
        objective=sim.capitals[e]
        break
     if own.size()>0 and mine.size()<25:
      var base: Vector2i = own[0].p
      for building_kind in ["barracks","factory"]:
       if not sim.s.build.any(func(b):return b.f==f and b.kind==building_kind):
        for off in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i(0,-2),Vector2i(2,0)]:
         if sim.command(f,"build",base+off,building_kind,[]):
          break
      for producer in sim.s.build:
       if producer.f!=f or producer.ready<1.0 or producer.get("queue",[]).size()>1:
        continue
       if producer.kind=="factory" and sim.command(f,"train",producer.p,"armor",[]):
        recruit+=1
       if producer.kind=="barracks" and sim.command(f,"train",producer.p,"grenadier" if i%36==0 else "infantry",[]):
        recruit+=1
     if mine.size()>0 and (mine.size()>=4 or i>950):
      var wave: Array = mine.filter(func(u):return u.get("building_cell",Vector2i(-1,-1))!=objective)
      if not wave.is_empty() and sim.command(f,"strike",objective,"",wave.map(func(u):return u.id)):
       orders += 1
   sim.tick(.10,enemies)
   if sim.s.winner>=0:
    break
  check(orders>0 and recruit>0,map+": ordinary orders and recruitment work")
  check(sim.s.winner>=0,map+": reaches victory through gameplay in %.1f in-game seconds" % sim.s.time)
  if sim.s.winner>=0:
   var won: int = sim.s.winner
   check(sim.s.sites.filter(func(c):return c.is_capital and sim.team_for(c.home_f)!=won and not c.destroyed).is_empty(),map+": every enemy HQ destroyed without a capture timer")
   var end: float = sim.s.time
   sim.tick(.10,enemies)
   check(sim.s.time==end and not sim.command(0,"order",sim.capitals[0],"",[]),map+": completed state is frozen")
 quit(failures)
