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

func _run() -> void:
 var s := Sim.new()
 s.configure_map("duel")
 s.start()
 s.s.units.clear()
 s.s.budget[0]=[900.0,900.0,900.0]
 var target := Vector2i(12,13)
 var at := Vector2i(7,12)
 check(not s.command(0,"pulse",target,"",[]),"without launch center no launch")
 var center := {"p":at,"f":0,"kind":"silo","hp":Sim.BUILD.silo[3],"ready":.90,"cool":0.0}
 s.s.build.append(center)
 check(not s.command(0,"pulse",target,"",[]),"unfinished center blocks launch")
 center.ready=1.0
 center.hp-=1.0
 check(not s.command(0,"pulse",target,"",[]) and s.s.budget[0][0]==900.0,"even minor damage disables launch before charging resources")
 center.hp=Sim.BUILD.silo[3]
 check(s.command(0,"pulse",target,"",[]) and s.s.fx.any(func(e):return e.kind=="nuke_warning"),"healthy center starts visible countdown")
 center.hp-=1.0
 s.tick(.10,[])
 check(s.s.ultimates.is_empty() and not s.s.fx.any(func(e):return e.kind=="nuke") and s.s.budget[0][0]>=900.0,"damage during countdown cancels and refunds")
 center.hp=Sim.BUILD.silo[3]
 check(s.command(0,"pulse",target,"",[]),"restored center can accept a fresh order")
 center.hp=0.0
 s.tick(.10,[])
 check(s.s.ultimates.is_empty() and not s.command(0,"pulse",target,"",[]),"destruction cancels and prevents launch")
 center.hp=Sim.BUILD.silo[3]
 s.s.build.append(center)
 var edge := {"p":target+Vector2i(6,0),"f":1,"kind":"factory","hp":90.0,"ready":1.0,"cool":0.0}
 var outside := {"p":target+Vector2i(7,0),"f":1,"kind":"factory","hp":90.0,"ready":1.0,"cool":0.0}
 s.s.build.append(edge)
 s.s.build.append(outside)
 var home_hp: float = float(center.hp)
 check(s.command(0,"pulse",target,"",[]),"full-health center enables ultimate")
 check(not s.command(0,"pulse",target,"",[]),"one charge at a time")
 var warning: bool = Vision.new().frame(s,1).fx.any(func(e):return e.kind=="nuke_warning")
 check(warning,"defender within area gets warning")
 for i in range(26):
  s.tick(.1,[])
 check(s.s.fx.any(func(e):return e.kind=="nuke" and e.radius>6.0),"radius and visual event follow successful countdown")
 check(edge.hp<=0 and outside.hp==90.0 and center.hp==home_hp,"large area demolishes enemy structures only inside radius")
 check(s.s.pulse[0]>90.0 and not s.command(0,"pulse",target,"",[]),"successful strike starts cooldown")
 quit(failures)
