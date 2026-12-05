extends SceneTree
const Sim = preload("res://game/sim.gd")
var failures := 0

func _initialize() -> void:
 call_deferred("_run")

func check(ok: bool, label: String) -> void:
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:
  failures += 1

func min_gap(s) -> float:
 var best := INF
 for i in s.s.units.size():
  for j in range(i+1,s.s.units.size()):
   best = minf(best,s.s.units[i].p.distance_to(s.s.units[j].p))
 return best

func _run() -> void:
 var s := Sim.new()
 s.configure_map("duel")
 s.start()
 s.s.units.clear()
 for i in range(6):
  s.spawn(0,"grenadier" if i%2 else "infantry",Vector2(7.5,12.5))
 check(s.s.units.size()==6 and min_gap(s)>=.408,"six recruits spawn in free spaces")
 var ids: Array = s.s.units.map(func(u): return u.id)
 check(s.command(0,"order",Vector2i(12,13),"",ids),"group order accepted")
 var goals := {}
 for u in s.s.units:
  goals[u.get("arrival",Vector2.INF)] = true
 check(goals.size()==6,"six separate formation slots")
 var smallest := INF
 for i in range(200):
  s.tick(.05,[])
  smallest = minf(smallest,min_gap(s))
 check(smallest>=.408,"formation never penetrates (min gap %.3f)" % smallest)
 var reached: int = s.s.units.filter(func(u):return u.p.distance_to(u.arrival)<.12).size()
 check(reached>=5,"crowd settles instead of jamming (%d/6)" % reached)
 s.s.units.clear()
 s.spawn(0,"infantry",Vector2(7.5,13.5))
 s.spawn(0,"grenadier",Vector2(11.5,13.5))
 s.command(0,"order",Vector2i(11,13),"",[s.s.units[0].id])
 s.command(0,"order",Vector2i(7,13),"",[s.s.units[1].id])
 smallest = INF
 for i in range(100):
  s.tick(.05,[])
  smallest = minf(smallest,min_gap(s))
 check(smallest>=.408,"head-on crossing cannot tunnel (min gap %.3f)" % smallest)
 check(s.s.units[0].p.x>11.2 and s.s.units[1].p.x<7.8,"both units walk around each other")
 quit(failures)
