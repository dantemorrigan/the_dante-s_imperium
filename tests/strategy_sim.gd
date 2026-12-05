extends SceneTree
const Sim = preload("res://game/sim.gd")
var failures := 0

func _initialize() -> void:
 call_deferred("_run")

func check(ok: bool, label: String) -> void:
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:
  failures += 1

func _run() -> void:
 var sim := Sim.new()
 for id in Sim.MAP_IDS:
  sim.configure_map(id)
  var state := sim.start()
  var count := 6 if id == "duel" else 10
  check(state.resource_sites.size()==count,id+": every resource slot spawned")
  var reachable: bool = sim.capitals.all(func(home):
   return state.resource_sites.all(func(target): return not sim.astar.get_id_path(home,target.p).is_empty())
  )
  check(reachable,id+": all resource sites are reachable from every capital")
  var first := -1.0
  var moved := false
  var first_shot := -1.0
  var capture_targets: Array = state.resource_sites + state.sites.filter(func(c): return c.unlock_at>0.0)
  for i in range(950):
   sim.tick(0.1,sim.active_factions)
   if not moved and state.time < 11.0:
    moved = state.units.any(func(u): return not u.path.is_empty())
   if first < 0 and capture_targets.any(func(site): return site.f >= 0):
    first = state.time
   if first_shot < 0 and state.fx.any(func(event): return event.kind in ["armor","air","infantry","grenadier","aa","mg"]):
    first_shot = state.time
  print("TIMING ",id," first strategic capture=", snappedf(first,0.1), " first fire=",snappedf(first_shot,0.1))
  check(not moved,id+": bots hold movement during first 11 seconds")
  check(first>=25.0 and first<80.0,id+": bots take meaningful ground after setup")
  check(first_shot>=25.0 and first_shot<95.0,id+": ranged contact happens without a rush or stalemate")
 sim.configure_map("duel")
 var state := sim.start()
 var home: Vector2i = sim.capitals[0]
 check(not sim.command(0,"train",home,"infantry",[]),"town cannot train units without a production building")
 var yard := home+Vector2i(-1,0)
 check(sim.command(0,"build",yard,"barracks",[]),"buildable barracks")
 sim.build_at(yard).ready=1.0
 check(sim.command(0,"train",yard,"infantry",[]),"barracks queues infantry")
 check(sim.command(0,"train",yard,"grenadier",[]),"barracks queues grenadier")
 state.build.clear()
 state.units.clear()
 var resource: Dictionary = state.resource_sites[0]
 var point := Vector2(resource.p)+Vector2(0.5,0.5)
 sim.spawn(0,"infantry",point)
 state.time = 18.0
 for i in range(39):
  sim.tick(0.1,[])
 check(resource.f == -1 and resource.prog == 0.0,"holding point before unlock cannot capture it")
 for i in range(45):
  sim.tick(0.1,[])
 check(resource.f == 0 and state.owner[sim.idx(resource.p)] == 0,"infantry captures strategic resource")
 var money: float = state.budget[0][0]
 sim.tick(1.0,[])
 check(state.budget[0][0] > money+5.9,"a secured credit cache increases its owner's economy")
 check(not sim.command(0,"build",resource.p,"market",[]),"resource site cannot be covered by construction")
 var tile := home+Vector2i(-2,0)
 state.budget[0] = [500,500,500]
 state.units.clear()
 var pos := Vector2(tile)+Vector2(0.5,0.5)
 check(sim.command(0,"build",tile,"aa",[]),"buildable AA class")
 state.build[0].ready = 1.0
 sim.spawn(1,"air",pos+Vector2(2.0,0.0))
 sim.spawn(1,"infantry",pos+Vector2(1.1,0.0))
 sim.tick(0.1,[])
 check(state.units[0].hp < 53 and state.units[1].hp == 37,"AA damages only airborne enemies")
 state.build.clear()
 var other_tile := home+Vector2i(1,0)
 var at := Vector2(other_tile)+Vector2(0.5,0.5)
 state.units.clear()
 check(sim.command(0,"build",other_tile,"mg",[]),"buildable MG class")
 state.build[0].ready = 1.0
 sim.spawn(1,"air",at+Vector2(2.0,0.0))
 sim.spawn(1,"infantry",at+Vector2(1.1,0.0))
 sim.tick(0.1,[])
 check(state.units[1].hp < 37 and state.units[0].hp == 53,"MG damages only ground enemies")
 quit(0 if failures == 0 else 1)
