extends SceneTree
# Runs against the actual 3D viewport because the index error only occurred while drawing a preview.
var failures := 0

func _initialize() -> void:
 call_deferred("_run")

func check(ok: bool, label: String) -> void:
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:
  failures+=1

func _run() -> void:
 var g = load("res://game/main.tscn").instantiate()
 root.add_child(g)
 for i in range(8):
  await process_frame
 g.make_host(true)
 for i in range(140):
  if not g.loading:
   break
  await create_timer(.02).timeout
 check(g.running and not g.loading,"actual match starts with construction HUD")
 if not g.running or g.loading:
  quit(1)
  return
 check(g.HOT.size()==g.KINDS.size() and not KEY_A in g.HOT and not KEY_W in g.HOT,"WASD cannot fire construction shortcuts")
 for i in range(g.KINDS.size()):
  var kind: String = g.KINDS[i]
  g.hud_group = 0 if i in g.HUD_GROUPS[0] else 1
  g.action = kind
  g.atlas.queue_redraw()
  await process_frame
  await RenderingServer.frame_post_draw
  check(g.atlas.CARDS.has(kind),"preview has metadata for "+kind)
 g.action=""
 g.atlas.focus_start(g.slot)
 await process_frame
 var before: Vector2 = g.atlas.camera_cell()
 for i in range(20):
  var direction: Vector2 = g.camera_direction_keyboard_or_edge(Vector2(1.0,-1.0),Vector2(-1,-1),Vector2(1024,640))
  g.camera_push(.016,direction)
  await process_frame
 check(g.atlas.camera_cell().distance_to(before)>0.25,"keyboard pans in an active real viewport even if pointer is outside")
 check(g.camera_direction_keyboard_or_edge(Vector2(-1,-1),Vector2(100,100),Vector2(1024,640)).length()<1.001,"diagonal camera speed is normalized")
 g.queue_free()
 for i in range(5):
  await process_frame
 quit(failures)
