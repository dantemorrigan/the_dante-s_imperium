extends SceneTree
const Sim = preload("res://game/sim.gd")
var failures := 0

func _initialize() -> void:
 call_deferred("_run")

func check(ok: bool, label: String) -> void:
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:
  failures+=1

func _run() -> void:
 var sim := Sim.new()
 sim.configure_map("duel")
 sim.start()
 var s: Dictionary=sim.s
 s.units.clear()
 s.budget[0]=[950.0,950.0,950.0]
 var h: Vector2i=sim.capitals[0]
 var barracks := h+Vector2i(-1,0)
 var factory := h+Vector2i(1,0)
 var field := h+Vector2i(0,-2)
 for data in [[barracks,"barracks"],[factory,"factory"],[field,"hangar"]]:
  check(sim.command(0,"build",data[0],data[1],[]),"built "+str(data[1]))
 check(not sim.command(0,"train",barracks,"infantry",[]),"unfinished building cannot queue")
 for b in s.build:
  b.ready=1.0
 check(not sim.command(0,"train",h,"infantry",[]),"HQ has no fallback production")
 check(not sim.command(0,"train",barracks,"armor",[]),"wrong building cannot queue the unit")
 check(not sim.command(1,"train",barracks,"infantry",[]),"cannot queue at an enemy building")
 var credits: float=s.budget[0][0]
 check(sim.command(0,"train",barracks,"infantry",[]) and sim.command(0,"train",barracks,"grenadier",[]),"two orders enter one barracks queue")
 check(sim.command(0,"train",factory,"armor",[]) and sim.command(0,"train",field,"air",[]),"factory and airfield accept parallel orders")
 check(s.units.is_empty() and s.budget[0][0]==credits-143.0,"no instant units and costs charged at enqueue")
 for n in range(29):
  sim.tick(.10,[])
 check(s.units.is_empty(),"no unit appears before production time")
 sim.tick(.1,[])
 check(s.units.size()==1 and s.units[0].kind=="infantry" and sim.build_at(barracks).queue[0].kind=="grenadier","first barracks order spawns; second starts")
 for n in range(20):
  sim.tick(.1,[])
 check(s.units.any(func(u):return u.kind=="armor") and not s.units.any(func(u):return u.kind=="grenadier"),"factory finishes independently while barracks continues")
 for n in range(10):
  sim.tick(.1,[])
 check(s.units.any(func(u):return u.kind=="air"),"aircraft appears after six seconds")
 for n in range(10):
  sim.tick(.1,[])
 check(s.units.any(func(u):return u.kind=="grenadier"),"second barracks unit appears after the first")
 for n in range(5):
  check(sim.command(0,"train",factory,"armor",[]),"factory can fill job slot "+str(n))
 check(not sim.command(0,"train",factory,"armor",[]),"queue has a five-unit limit")
 sim.build_at(factory).hp=0
 var count: int=s.units.size()
 for n in range(65):
  sim.tick(.1,[])
 check(s.units.size()==count and sim.build_at(factory).is_empty(),"destroyed building cannot complete queued jobs")
 quit(failures)
