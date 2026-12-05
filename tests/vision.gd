extends SceneTree

const Sim := preload("res://game/sim.gd")
const Vision := preload("res://game/vision.gd")
const Fog := preload("res://game/fog_3d.gd")
var failures := 0

func _initialize() -> void:
 call_deferred("_run")

func check(ok: bool, label: String) -> void:
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:
  failures += 1

func _run() -> void:
 var sim := Sim.new()
 sim.configure_map("teams")
 var s: Dictionary = sim.start()
 var vision := Vision.new()
 var enemy_cap: Vector2i = sim.capitals[1]
 var allied_cap: Vector2i = sim.capitals[3]
 var enemy_pos := Vector2(enemy_cap)+Vector2(0.5,0.5)
 var own_pos := Vector2(sim.capitals[0])+Vector2(0.5,0.5)
 var enemy_id: int = s.units.filter(func(u): return u.f == 1)[0].id
 s.build.append({"p":enemy_cap+Vector2i(-1,0),"f":1,"kind":"hangar","ready":1.0})
 s.fx.append({"a":enemy_pos,"b":own_pos,"f":1,"kind":"air","life":0.1})
 var view := vision.frame(sim,0)
 var ally_view := vision.frame(sim,3)
 check(view.visibility.size() == sim.width*sim.height and view.visibility[sim.idx(allied_cap)] == Vision.VISIBLE,"allies share a visible starting area")
 check(view.visibility == ally_view.visibility,"synchronized allies receive same terrain visibility")
 check(view.visibility[sim.idx(enemy_cap)] == Vision.UNKNOWN and view.owner[sim.idx(enemy_cap)] == -1,"unknown enemy ownership is masked")
 check(view.sites.size() == s.sites.size() and view.sites[1].p == enemy_cap and view.sites[1].f == -1,"public city locations preserved, hidden ownership omitted")
 check(view.units.all(func(u): return u.f in [0,3]) and view.build.is_empty() and view.fx.is_empty(),"no hidden units, buildings or cross-fog event endpoints are replicated")
 check(view.budget[1] == [0.0,0.0,0.0] and view.budget[0] == s.budget[0],"own budget available, enemy budget masked")
 if s.has("resource_sites") and not s.resource_sites.is_empty():
  s.resource_sites[0].f = 1
  var r: Dictionary = s.resource_sites[0]
  view = vision.frame(sim,0)
  check(view.resource_sites.size() == s.resource_sites.size() and view.resource_sites[0].p == r.p and view.resource_sites[0].kind == r.kind and view.resource_sites[0].f == -1,"resource ordering/location retained, hidden owner omitted")
 sim.spawn(0,"air",enemy_pos)
 view = vision.frame(sim,0)
 check(view.visibility[sim.idx(enemy_cap)] == Vision.VISIBLE and view.owner[sim.idx(enemy_cap)] == 1,"air scout lifts fog")
 check(view.units.any(func(u): return u.id == enemy_id) and view.build.size() == 1 and view.fx.size() == 1,"visible enemies and fully visible effects appear")
 view.build[0].f = 0
 check(s.build[0].f == 1,"editing snapshot cannot mutate authoritative buildings")
 s.units.pop_back()
 s.owner[sim.idx(enemy_cap)] = 2
 s.sites[1].f = 2
 view = vision.frame(sim,0)
 check(view.visibility[sim.idx(enemy_cap)] == Vision.EXPLORED and view.sites[1].f == 1 and view.owner[sim.idx(enemy_cap)] == 1,"explored map retains last observation, not hidden changes")
 check(view.units.all(func(u): return u.f in [0,3]) and view.build.is_empty(),"enemies vanish once vision is lost")
 vision.reset()
 view = vision.frame(sim,0)
 check(view.visibility[sim.idx(enemy_cap)] == Vision.UNKNOWN,"reset clears exploration history")
 var fog := Fog.new()
 root.add_child(fog)
 fog.sync(view,sim)
 check(fog.overlay.visible and fog.overlay.mesh.size == Vector2(sim.width,sim.height),"3D fog sizes to cell coordinates")
 var mask := fog.mask.get_image()
 check(mask.get_pixel(enemy_cap.x,enemy_cap.y).r > 0.6 and mask.get_pixel(allied_cap.x,allied_cap.y).r < 0.01,"3D texture correctly encodes visibility")
 fog.sync({},sim)
 check(not fog.overlay.visible,"fog hides outside a match")
 if "--render" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
  await _check_depth(view,sim,allied_cap)
 quit(0 if failures == 0 else 1)

func _check_depth(view: Dictionary, sim, clear: Vector2i) -> void:
 var viewport := SubViewport.new()
 viewport.size = Vector2i(640,480)
 viewport.own_world_3d = true
 viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
 root.add_child(viewport)
 var stage := Node3D.new()
 viewport.add_child(stage)
 var camera := Camera3D.new()
 camera.projection = Camera3D.PROJECTION_ORTHOGONAL
 camera.size = sim.height+4.0
 stage.add_child(camera)
 camera.current = true
 camera.position = Vector3(sim.width/2.0,65.0,sim.height/2.0)
 camera.look_at(Vector3(sim.width/2.0,0.0,sim.height/2.0),Vector3.FORWARD)
 var floor := PlaneMesh.new()
 floor.size = Vector2(sim.width,sim.height)
 var land := MeshInstance3D.new()
 land.mesh = floor
 var earth := StandardMaterial3D.new()
 earth.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
 earth.albedo_color = Color("#d4a976")
 land.material_override = earth
 land.position = Vector3(sim.width/2.0,0,sim.height/2.0)
 stage.add_child(land)
 var fog := Fog.new()
 stage.add_child(fog)
 fog.sync(view,sim)
 var distant: Vector2i = sim.capitals[1]
 var obstacle := MeshInstance3D.new()
 var cube := BoxMesh.new()
 cube.size = Vector3(0.82,0.32,0.82)
 obstacle.mesh = cube
 obstacle.position = Vector3(distant.x+1.5,0.43,distant.y+0.5)
 var marker := StandardMaterial3D.new()
 marker.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
 marker.albedo_color = Color("#3cff24")
 obstacle.material_override = marker
 stage.add_child(obstacle)
 await process_frame
 await RenderingServer.frame_post_draw
 var image := viewport.get_texture().get_image()
 if image == null or image.is_empty():
  check(false,"3D frame available")
  return
 var clear_pixel := Vector2i(camera.unproject_position(Vector3(clear.x+0.5,0.0,clear.y+0.5)))
 var hidden_pixel := Vector2i(camera.unproject_position(Vector3(distant.x+0.5,0.0,distant.y+0.5)))
 var marker_pixel := Vector2i(camera.unproject_position(obstacle.position))
 var ground_visible := image.get_pixelv(clear_pixel)
 var ground_hidden := image.get_pixelv(hidden_pixel)
 var upper_object := image.get_pixelv(marker_pixel)
 check(ground_visible.r > ground_hidden.r+0.3,"visible terrain stays bright; hidden terrain is dimmed")
 check(upper_object.g > 0.75 and upper_object.g > upper_object.r+0.25,"fog mesh respects depth of nearer objects")
 viewport.queue_free()
