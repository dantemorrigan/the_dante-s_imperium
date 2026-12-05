extends SceneTree
# Run with Godot's display driver, not --headless, to sample live interpolated motion.
func _initialize() -> void:
 call_deferred("_run")

func _run() -> void:
 var g = load("res://game/main.tscn").instantiate()
 root.add_child(g)
 for i in range(8):
  await process_frame
 g.map_choice.select(0)
 g.make_host(true)
 for i in range(120):
  if not g.loading:
   break
  await create_timer(0.02).timeout
 if g.loading:
  print("FAIL loading")
  quit(1)
  return
 g.sim.s.units.clear()
 var home: Vector2i = g.sim.capitals[0]
 var x := float(home.x)+0.5
 var y := float(home.y)+0.5
 g.sim.spawn(0,"infantry",Vector2(x,y+0.9))
 g.sim.spawn(0,"grenadier",Vector2(x,y+1.65))
 var ids = [g.sim.s.units[0].id,g.sim.s.units[1].id]
 g.selected = ids.duplicate()
 g.view = g.player_view(0)
 g.atlas.zoom = 2.45
 g.atlas.field3d.focus_world(Vector2(x+1.1,y+1.1),true)
 var seen: Dictionary = {}
 var locks := 0
 var max_lock_gap := 0.0
 var folder := ProjectSettings.globalize_path("res://build/infantry-upstream/match")
 var capture := "--capture" in OS.get_cmdline_user_args()
 if capture:
  DirAccess.make_dir_recursive_absolute(folder)
 for i in range(63):
  if i==6:
   g.order("order",home+Vector2i(5,1),"",ids)
  if i==40:
   g.sim.spawn(1,"armor",Vector2(x+6.1,y+1.2))
  await create_timer(0.055).timeout
  var rigs = g.atlas.field3d.pieces
  for id in ids:
   var entry = rigs._entries.get("u%s" % id)
   if not is_instance_valid(entry):
    continue
   var actor = entry.get_node_or_null("Model/InfantryRig")
   if is_instance_valid(actor):
    seen[actor.clip] = int(seen.get(actor.clip,0))+1
    for side in actor._plant:
     var point: Vector2 = actor._plant[side]
     var foot: Vector3 = actor.to_global(actor._local_joint(actor._bones[side+"foot"]))
     max_lock_gap = maxf(max_lock_gap,point.distance_to(Vector2(foot.x,foot.z)))
     locks += 1
  if capture:
   await RenderingServer.frame_post_draw
   var img := root.get_texture().get_image()
   if not img.is_empty():
    img.resize(820,512,Image.INTERPOLATE_LANCZOS)
    img.save_png(folder+"/frame%02d.png" % i)
 var good := seen.has(&"Idle") and seen.has(&"Run") and seen.has(&"Fire") and locks>0 and max_lock_gap<.14
 print("PASS " if good else "FAIL ","live match state samples ",seen,", planted samples ",locks,", max gap ",max_lock_gap)
 g.queue_free()
 for i in range(5):
  await process_frame
 quit(0 if good else 1)
