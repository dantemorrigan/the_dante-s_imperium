extends SceneTree

func _initialize() -> void:
 call_deferred("run")

func run() -> void:
 var n = load("res://game/main.tscn").instantiate()
 root.add_child(n)
 await process_frame
 n.make_host(true)
 for f in range(4):
  var loc: Vector2i = n.Sim.CAP[f]
  n.sim.s.budget[f] = [230.0,170.0,80.0]
  n.sim.command(f,"build",loc+Vector2i(-1,0),"market",[])
  n.sim.command(f,"build",loc+Vector2i(1,0),"factory",[])
  n.sim.command(f,"build",loc+Vector2i(0,-1),"rig",[])
  n.sim.command(f,"build",loc+Vector2i(2,0),"hangar",[])
 var squad: Array = n.sim.s.units.filter(func(u): return u.f == 0).map(func(u): return u.id)
 n.sim.command(0,"order",Vector2i(14,11),"",squad)
 for i in range(167):
  n.sim.tick(0.1,[1,2,3])
 await process_frame
 await RenderingServer.frame_post_draw
 var image := root.get_texture().get_image()
 if image == null or image.is_empty():
  printerr("Could not read runtime frame")
  quit(1)
  return
 var result := image.save_png("/tmp/imperium-gameplay.png")
 print("VISUAL ",image.get_size()," png result=",result," building_textures=",n.atlas.models.keys())
 quit(result if n.atlas.models.size() == 3 else 3)
