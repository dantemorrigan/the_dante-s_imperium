extends SceneTree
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
 for n in range(8):
  await process_frame
 g.map_choice.select(0)
 g.make_host(true)
 for n in range(120):
  if not g.loading:
   break
  await create_timer(.02).timeout
 g.sim.s.budget[0]=[900.0,900.0,900.0]
 g.view=g.player_view(0)
 g.choose(g.KINDS.find("wall"))
 var a := Vector2i(5,11)
 var b := Vector2i(8,11)
 var start: Vector2 = g.atlas.field3d.project(Vector2(a)+Vector2(.5,.5),0.0)
 var finish: Vector2 = g.atlas.field3d.project(Vector2(b)+Vector2(.5,.5),0.0)
 check(g.atlas.map_accept(start) and g.atlas.map_accept(finish),"wall drag endpoints are in the real 3D viewport")
 var down := InputEventMouseButton.new()
 down.position=start
 down.button_index=MOUSE_BUTTON_LEFT
 down.pressed=true
 g._unhandled_input(down)
 var motion := InputEventMouseMotion.new()
 motion.position=finish
 g._unhandled_input(motion)
 check(g.wall_preview_cells().size()==4 and g.sim.s.build.is_empty(),"hold previews four cells without placing")
 var up := InputEventMouseButton.new()
 up.position=finish
 up.button_index=MOUSE_BUTTON_LEFT
 up.pressed=false
 g._unhandled_input(up)
 check(g.sim.s.build.size()==4 and g.wall_preview_cells().is_empty(),"release places the entire wall once")
 for n in range(6):
  await process_frame
 var left_node = g.atlas.field3d.pieces._entries.get("b%s" % a)
 check(is_instance_valid(left_node),"wall models are visible after placement")
 g.choose(g.KINDS.find("barracks"))
 var pos := Vector2i(8,12)
 var pt: Vector2 = g.atlas.field3d.project(Vector2(pos)+Vector2(.5,.5),0.0)
 down.position=pt
 g._unhandled_input(down)
 check(not g.sim.build_at(pos).is_empty() and g.sim.build_at(pos).kind=="barracks","barracks appears through the construction HUD")
 g.sim.build_at(pos).ready=1.0
 g.view=g.player_view(0)
 var count: int = g.sim.s.units.size()
 down.position=pt
 up.position=pt
 g._unhandled_input(down)
 g._unhandled_input(up)
 check(g.selected_producer==pos and g.selected_producer_data().kind=="barracks","clicking the building opens its exact production context")
 var rect: Rect2 = g.atlas.production_card_rect(0,2)
 check(g.atlas.production_kind_at(rect.get_center())=="infantry","context contains infantry recruitment")
 down.position=rect.get_center()
 g._unhandled_input(down)
 check(g.sim.s.units.size()==count and g.sim.build_at(pos).queue.size()==1,"recruit card queues instead of spawning instantly")
 g.sim._tick_production(3.0)
 check(g.sim.s.units.size()==count+1,"the queued unit appears after the production timer")
 g.queue_free()
 for n in range(4):
  await process_frame
 quit(failures)
