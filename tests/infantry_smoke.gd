extends SceneTree
const Actor = preload("res://game/infantry_actor.gd")
const Models = preload("res://game/world_units_3d.gd")
const Sim = preload("res://game/sim.gd")
var failures := 0

func _initialize() -> void:
 call_deferred("_run")

func check(ok: bool, label: String) -> void:
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:
  failures += 1

func _run() -> void:
 var models := Models.new()
 root.add_child(models)
 var frame := {"units":[{"id":11,"f":0,"kind":"infantry","p":Vector2(2,2)},
                       {"id":25,"f":1,"kind":"grenadier","p":Vector2(3,3)}],
              "fx":[]}
 models.sync(frame,null,0.016)
 var infantry = models._entries.u11.get_node("Model/InfantryRig")
 var grenadier = models._entries.u25.get_node("Model/InfantryRig")
 for actor in [infantry,grenadier]:
  check(actor.skeleton != null and actor.skeleton.get_bone_count()>20,"skinned humanoid")
  check(actor.player != null and actor.player.has_animation(&"Idle") and actor.player.has_animation(&"Run") and actor.player.has_animation(&"Fire"),"three clips are present")
  check(actor.clip == &"Idle","standing uses Idle")
  check(actor.get_node_or_null("HeldProp") != null,"prop follows hands")
  if actor.player == null:
   quit(failures+1)
   return
 check(infantry.get_node("Character").scene_file_path != grenadier.get_node("Character").scene_file_path,"classes use different source meshes")
 frame.units[0].p.x += .90
 models.sync(frame,null,0.02)
 check(infantry.clip == &"Run" and grenadier.clip == &"Idle","movement drives only the moving unit's Run")
 var rig: Skeleton3D = infantry.skeleton
 var ankle := -1
 for b in rig.get_bone_count():
  if rig.get_bone_name(b).to_lower().ends_with("leftfoot"):
   ankle = b
 check(ankle >= 0,"foot exists")
 if ankle >= 0:
  infantry.player.advance(.12)
  var before := rig.get_bone_global_pose(ankle).origin
  infantry.player.advance(.24)
  check(before.distance_to(rig.get_bone_global_pose(ankle).origin)>0.015,"Run actually articulates legs")
  infantry.player.stop()
  infantry.clip = &""
  infantry._play(&"Run",0.0)
  infantry.player.advance(0.0)
  infantry.player.seek(.0001,true)
  rig.force_update_all_bone_transforms()
  var seam: Vector3 = infantry._local_joint(ankle)
  infantry.player.seek(infantry.player.get_animation(&"Run").length-.0001,true)
  rig.force_update_all_bone_transforms()
  check(seam.distance_to(infantry._local_joint(ankle))<.006,"Run loop closes without an ankle jump")
 frame.fx = [{"a":frame.units[0].p,"b":Vector2(4,4),"kind":"infantry","unit_id":11,"shot_at":1.0}]
 models.sync(frame,null,0.016)
 check(infantry.clip==&"Fire" and grenadier.clip!=&"Fire","visible effect plays Fire on the source unit only")
 var hold: float = infantry._fire_for
 models.sync(frame,null,0.075)
 check(infantry._fire_for < hold,"repeated snapshot does not retrigger Fire")
 models.sync(frame,null,0.40)
 check(infantry.clip != &"Fire","Fire ends instead of looping")
 var sim := Sim.new()
 sim.configure_map("duel")
 sim.start()
 sim.s.units.clear()
 sim.spawn(0,"infantry",Vector2(8.5,8.5))
 sim.spawn(1,"grenadier",Vector2(9.4,8.5))
 sim.tick(.05,[])
 var tagged := 0
 for fx in sim.s.fx:
  if fx.has("unit_id") and fx.has("shot_at"):
   tagged+=1
 check(tagged>=2,"real simulation labels the two shot sources")
 for node in models.get_children():
  node.hide()
 if "--capture" in OS.get_cmdline_user_args() and failures==0:
  await _capture()
 quit(failures)

func _capture() -> void:
 var world := Node3D.new()
 root.add_child(world)
 var camera := Camera3D.new()
 world.add_child(camera)
 camera.position = Vector3(0.35,0.96,2.7)
 camera.look_at(Vector3(0,0.34,0))
 camera.projection = Camera3D.PROJECTION_ORTHOGONAL
 camera.size = 1.43
 camera.current = true
 var env_node := WorldEnvironment.new()
 var env := Environment.new()
 env.background_mode = Environment.BG_COLOR
 env.background_color = Color("#283135")
 env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
 env.ambient_light_color = Color("#d6dbdd")
 env.ambient_light_energy = .83
 env_node.environment = env
 world.add_child(env_node)
 var light := DirectionalLight3D.new()
 light.rotation_degrees = Vector3(-53,-29,0)
 light.light_color = Color("#efe6d4")
 light.light_energy = .88
 light.shadow_enabled = true
 world.add_child(light)
 var ground := MeshInstance3D.new()
 ground.mesh = PlaneMesh.new()
 var mat := StandardMaterial3D.new()
 mat.albedo_color = Color("#535850")
 mat.roughness = 1
 ground.material_override = mat
 world.add_child(ground)
 var cast: Array[Node3D] = []
 for i in range(2):
  var actor := Actor.new()
  world.add_child(actor)
  actor.position = Vector3(float(i)*.78-.39,.008,0)
  actor.rotation.y = -0.14
  actor.configure("infantry" if i==0 else "grenadier",i)
  actor.player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
  cast.append(actor)
 var directory := ProjectSettings.globalize_path("res://build/infantry-upstream/frames")
 DirAccess.make_dir_recursive_absolute(directory)
 for angle in range(2):
  camera.position = Vector3(0.35,0.96,2.7) if angle==0 else Vector3(1.67,1.04,2.2)
  camera.look_at(Vector3(0,0.34,0))
  for index in range(45):
   for actor in cast:
    var mode: StringName = &"Idle" if index<9 else (&"Run" if index<34 else &"Fire")
    if actor.clip != mode:
     actor.clip = &""
     actor._play(mode,0.0)
     actor.player.seek(0,true)
     if mode==&"Fire":
      actor._fire_age = 0.0
      actor._flash_for = 0.075
    actor._fire_age += 0.055
    actor.player.advance(0.055)
    actor.update_pose(0.055)
   await process_frame
   await RenderingServer.frame_post_draw
   var img := root.get_texture().get_image()
   if not img.is_empty():
    img.resize(760,475,Image.INTERPOLATE_LANCZOS)
    img.save_png(directory+"/angle%d-%02d.png" % [angle,index])
