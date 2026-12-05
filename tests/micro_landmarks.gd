extends SceneTree
const Terrain = preload("res://game/terrain_3d.gd")
const Sim = preload("res://game/sim.gd")
const Maps = preload("res://game/maps.gd")
var failures := 0

func _initialize() -> void:
 call_deferred("_run")

func check(ok: bool, label: String) -> void:
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:
  failures += 1

func _run() -> void:
 var terrain := Terrain.new()
 root.add_child(terrain)
 var sim := Sim.new()
 for map in ["duel","teams"]:
  sim.configure_map(map)
  var state := sim.start()
  var terrain_before := sim.terrain.duplicate()
  terrain.sync(state,sim)
  var plan: Dictionary = terrain.micro_landmarks.cells.duplicate(true)
  var group := terrain.static_root.get_node_or_null("LandAndWater/MicroLandmarks")
  check(group != null,map+" cosmetic landmark group exists")
  if group == null:
   continue
  var count := 0
  var distinct := {}
  for batch in group.get_children():
   var multimesh: MultiMesh = batch.multimesh
   count += multimesh.instance_count
   distinct[batch.name] = true
   check(multimesh.mesh.get_surface_count()<=12 and multimesh.mesh.get_aabb().size.y>0.20,map+" "+batch.name+" is a compact live 3D batch")
  check(count==plan.size() and count==(8 if map=="duel" else 18),map+" all authored landmarks mounted (%d)"%count)
  check(distinct.size()==4 and group.get_child_count()==4,map+" four distinct types in four batches")
  var resources: Array = (Maps.DUEL if map=="duel" else Maps.TEAMS).resources
  var legal := true
  for cell: Vector2i in plan:
   if not sim.inside(cell) or sim.terrain[sim.idx(cell)]!=0 or cell in sim.sites:
    legal = false
   for resource in resources:
    if resource.p==cell:
     legal = false
  check(legal and sim.terrain==terrain_before,map+" no strategic tile, water or path was changed")
  var tile: Vector2i = plan.keys()[0]
  var artificial := state.duplicate(true)
  artificial.build = [{"p":tile}]
  terrain.sync(artificial,sim)
  check(terrain.micro_landmarks.blocked_cells.has(tile),map+" player building takes precedence over decor")
  terrain.sync(state,sim)
  check(terrain.micro_landmarks.blocked_cells.is_empty() and plan==terrain.micro_landmarks.cells,map+" removing a structure restores the same deterministic plan")
 if failures==0 and "--capture" in OS.get_cmdline_user_args():
  await _capture(terrain)
 terrain.queue_free()
 await process_frame
 quit(failures)


func _capture(terrain: Node3D) -> void:
 var camera := Camera3D.new()
 root.add_child(camera)
 camera.current = true
 camera.projection = Camera3D.PROJECTION_ORTHOGONAL
 camera.size = 1.90
 var world_environment := WorldEnvironment.new()
 var environment := Environment.new()
 environment.background_mode = Environment.BG_COLOR
 environment.background_color = Color("#283132")
 environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
 environment.ambient_light_color = Color("#bdc4c6")
 environment.ambient_light_energy = 0.79
 world_environment.environment = environment
 root.add_child(world_environment)
 var sun := DirectionalLight3D.new()
 sun.light_color = Color("#e0d9c0")
 sun.light_energy = 0.94
 sun.rotation_degrees = Vector3(-55,-26,0)
 root.add_child(sun)
 terrain.overlay.hide()
 terrain.border.hide()
 var seen := {}
 for cell: Vector2i in terrain.micro_landmarks.cells:
  var entry: Dictionary = terrain.micro_landmarks.cells[cell]
  if seen.has(entry.design):
   continue
  seen[entry.design] = true
  var xform: Transform3D = entry.xform
  var facing := xform.basis.z.normalized()
  camera.position = xform.origin+facing*2.35+xform.basis.x.normalized()*1.14+Vector3.UP*2.2
  camera.look_at(xform.origin+Vector3.UP*.15)
  await process_frame
  await RenderingServer.frame_post_draw
  var image := root.get_texture().get_image()
  if not image.is_empty():
   image.save_png("res://build/poi/godot_"+entry.design+".png")
 camera.queue_free()
 sun.queue_free()
 world_environment.queue_free()
