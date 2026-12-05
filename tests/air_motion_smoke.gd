extends SceneTree
const Sim = preload("res://game/sim.gd")
func _initialize() -> void:
 call_deferred("_run")

func _run() -> void:
 var s := Sim.new()
 s.configure_map("duel")
 s.start()
 s.s.units.clear()
 s.spawn(0,"air",Vector2(5.5,12.5))
 var u: Dictionary = s.s.units[0]
 var worst_turn := 0.0
 var min_step := INF
 var closest := INF
 for i in range(500):
  if i%100==0:
   var target: Vector2i = [Vector2i(s.width-1,12),Vector2i(s.width-1,0),Vector2i(1,1),Vector2i(3,s.height-1),Vector2i(12,10)][i/100]
   s.command(0,"order",target,"",[u.id])
  var from: Vector2 = u.p
  var heading: Vector2 = u.heading
  s.tick(.05,[])
  var displacement: float = from.distance_to(u.p)
  var turn := absf(heading.angle_to(u.heading))
  worst_turn = maxf(worst_turn,turn)
  min_step = minf(min_step,displacement)
  closest = minf(closest,u.p.x)
 var ok := min_step>.135 and worst_turn<.16 and closest<6.0
 print("PASS " if ok else "FAIL ","aircraft keeps moving through boundary turns and waypoint holds: min step %.3f; max angle step %.3f" % [min_step,worst_turn])
 quit(0 if ok else 1)
