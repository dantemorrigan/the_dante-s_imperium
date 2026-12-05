extends SceneTree
const Models := preload("res://game/world_units_3d.gd")
const COUNT := 72
const SAMPLES := 180
func _initialize() -> void:
 call_deferred("_run")

func _run() -> void:
 var camera := Camera3D.new()
 root.add_child(camera)
 camera.position = Vector3(11,14,25)
 camera.look_at(Vector3(11,0,10))
 camera.current = true
 var sun := DirectionalLight3D.new()
 sun.rotation_degrees = Vector3(-50,-40,0)
 sun.shadow_enabled = true
 root.add_child(sun)
 var models := Models.new()
 root.add_child(models)
 var frame := {"units":[],"fx":[]}
 for i in COUNT:
  frame.units.append({"id":i+1,"kind":"grenadier" if i%4==0 else "infantry","f":i%2,"p":Vector2(7.5+i%12*.60,7.0+i/12*.75)})
 models.sync(frame,null,1.0/60.0)
 var sample: Array[int] = []
 var frames: Array[int] = []
 var previous := Time.get_ticks_usec()
 var samples := SAMPLES if DisplayServer.get_name()=="headless" else 45
 var warmup := 24 if samples==SAMPLES else 10
 for n in range(samples+warmup):
  for i in COUNT:
   frame.units[i].p.x = 7.5+i%12*.60+sin(n*.045+i*.039)*1.5
  var start := Time.get_ticks_usec()
  models.sync(frame,null,1.0/60.0)
  if n>=warmup:
   sample.append(Time.get_ticks_usec()-start)
   frames.append(start-previous)
  previous = start
  await process_frame
 sample.sort()
 frames.sort()
 print("Crowd benchmark %d actors, median sync %.2f ms, p95 %.2f ms; backend %s" % [COUNT,sample[samples/2]/1000.0,sample[int(samples*.95)]/1000.0,DisplayServer.get_name()])
 print("Main loop median %.2f ms, p95 %.2f ms; frame draw calls %d" % [frames[samples/2]/1000.0,frames[int(samples*.95)]/1000.0,int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))])
 models.queue_free()
 await process_frame
 quit()
