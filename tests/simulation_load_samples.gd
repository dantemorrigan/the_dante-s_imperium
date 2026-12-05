extends SceneTree
# Diagnostic, not an FPS assertion. Static fixture prevents deaths/tools changing the workload.
const Sim = preload("res://game/sim.gd")

func _initialize() -> void:
 call_deferred("_run")

func _run() -> void:
 var sim := Sim.new()
 sim.configure_map("teams")
 sim.start()
 sim.s.units.clear()
 for f in [0,1]:
  var home:=Vector2(sim.capitals[f])
  for i in range(48):
   sim.spawn(f,"infantry",home+Vector2(float(i%8)*.7-2.0,float(i/8)*.7+1.0))
   if sim.s.units.size()>0:
    var u: Dictionary=sim.s.units.back()
    u.path=[Vector2i(home)+Vector2i(-3 if f==1 else 3,8)]
  for dx in range(-4,5):
   for dy in range(-2,3):
    var at:=Vector2i(home)+Vector2i(dx,dy)
    if sim.inside(at) and at not in sim.sites:
     sim.s.build.append({"p":at,"f":f,"kind":"factory","hp":90.0,"ready":1.0,"cool":0.0})
 var values: Array[float]=[]
 for j in range(50):
  var start:=Time.get_ticks_usec()
  sim.tick(.10,[])
  values.append(float(Time.get_ticks_usec()-start)/1000.0)
 values.sort()
 print("SIM_LOAD units=",sim.s.units.size()," buildings=",sim.s.build.size()," median_ms=",values[25]," p95_ms=",values[47])
 quit()
