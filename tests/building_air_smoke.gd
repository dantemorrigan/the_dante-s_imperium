extends SceneTree
const Sim = preload("res://game/sim.gd")
const Vision = preload("res://game/vision.gd")
var failures := 0

func _initialize() -> void:
 call_deferred("_run")

func check(ok: bool, label: String) -> void:
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:
  failures += 1

func site(s, p: Vector2i, kind: String = "factory") -> Dictionary:
 var row := {"p":p,"kind":kind,"f":1,"hp":Sim.BUILD[kind][3],"ready":1.0,"cool":0.0}
 s.s.build.append(row)
 return row

func _run() -> void:
 var s := Sim.new()
 s.configure_map("duel")
 s.start()
 s.s.units.clear()
 var loc := Vector2i(12,13)
 var target := site(s,loc)
 s.spawn(0,"air",Vector2(7.5,12.5))
 s.spawn(0,"air",Vector2(7.5,14.5))
 var crew: Array = s.s.units.map(func(u): return u.id)
 check(s.command(0,"order",Vector2i(10,13),"",crew),"flight group accepts a new waypoint")
 check(s.s.units[0].air_anchor!=s.s.units[1].air_anchor,"flight group gets separate lanes")
 check(s.command(0,"strike",loc,"",crew),"air group accepts structure strike")
 var flying := false
 var run := false
 var visible_fx := false
 for i in range(120):
  s.tick(.05,[])
  flying = flying or s.s.units[0].p.x>8.5
  run = run or s.s.units[0].air_phase=="egress"
  visible_fx = visible_fx or s.s.fx.any(func(e): return e.kind=="air_strike")
  if not s.s.ruins.is_empty():
   break
 check(flying and run and visible_fx and target.hp<Sim.BUILD.factory[3],"aircraft moves, attacks the building and exits pass")
 check(not s.s.ruins.is_empty() and s.build_at(loc).is_empty(),"air damage removes building and leaves debris")
 var v := Vision.new()
 check(not v.frame(s,0).get("ruins",[]).is_empty(),"visible rubble is sent to player")
 s.s.ruins.append({"p":Vector2i(35,25),"kind":"market"})
 check(not v.frame(s,0).ruins.any(func(r):return r.p==Vector2i(35,25)),"unseen rubble does not appear through fog")
 s.s.units.clear()
 var capture := site(s,loc,"market")
 s.spawn(0,"infantry",Vector2(11.6,13.5))
 var id: int = s.s.units[0].id
 s.spawn(1,"infantry",Vector2(12.9,13.5))
 check(s.command(0,"capture_building",loc,"",[id]),"infantry accepts capture rather than attack")
 for i in range(8):
  s.tick(.05,[])
 check(capture.f==1 and capture.get("claim_progress",0.0)<.01,"nearby defenders contest building capture")
 s.s.units = s.s.units.filter(func(u):return u.f==0)
 # Relocate the test soldier so this stage exercises approach and takeover, not only overlap.
 s.s.units[0].p=Vector2(10.3,13.5)
 s.command(0,"capture_building",loc,"",[id])
 for i in range(150):
  s.tick(.05,[])
 check(capture.f==0 and capture.hp>0,"undefended intact building changes faction under infantry")
 s.s.units.clear()
 loc = Vector2i(15,13)
 var factory := site(s,loc)
 s.spawn(0,"armor",Vector2(12.7,13.5))
 check(not s.command(0,"capture_building",loc,"",[s.s.units[0].id]),"armor cannot capture a building")
 check(s.command(0,"strike",loc,"",[s.s.units[0].id]),"tank accepts focused building attack")
 for i in range(145):
  s.tick(.05,[])
 check(factory.hp<=0 and s.s.ruins.any(func(r):return r.p==loc),"tank demolishes structure into debris")
 quit(failures)
