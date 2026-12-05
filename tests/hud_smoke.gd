extends SceneTree
var failures := 0

func _initialize() -> void:
 call_deferred("run")

func check(ok: bool, label: String) -> void:
 print("PASS " if ok else "FAIL ",label)
 if not ok:
  failures += 1

func frame_image(path: String) -> void:
 await process_frame
 await RenderingServer.frame_post_draw
 var image := root.get_texture().get_image()
 if image == null or image.is_empty() or image.save_png(path) != OK:
  failures += 1

func run() -> void:
 var g = load("res://game/main.tscn").instantiate()
 root.add_child(g)
 for tick in range(25):
  await process_frame
 var mobile: bool = g.mobile
 var suffix := "-Mobile" if mobile else ""
 g.ip_edit.clear()
 await frame_image("res://build/Imperium-Menu"+suffix+".png")
 g.map_choice.select(1)
 g.make_host(true)
 while g.loading:
  await process_frame
 var a = g.atlas
 check(g.running and g.sim.map_id == "teams" and g.sim.active_factions.size() == 4,"2v2 starts from lobby")
 check(a.board.size == root.get_visible_rect().size and a.hud.position.y > a.board.size.y*0.63,"full-screen map behind lower HUD")
 check(a.command_area.size.x > 500 and a.button_rect(9).end.x < a.preview_area.position.x,"visible construction cards before preview")
 check(not a.map_accept(a.mini_rect().get_center()) and not a.map_accept(a.top_bar.get_center()),"HUD does not send map commands")
 check(a.field3d.active and a.field3d.stage.find_children("*","MeshInstance3D",true,false).size() > 0,"real 3D scene is active")
 check(a.cell(a.world(Vector2(g.sim.capitals[0])+Vector2.ONE*0.5)) == g.sim.capitals[0],"3D screen ray maps to the city tile")
 check(a.unit_art.size() == 3 and a.models.size() == 3,"six model previews load")
 var focus: Vector2 = a.camera_cell()
 a.jump_minimap(a.mini_rect().position+a.mini_rect().size*0.43)
 check(a.camera_cell().distance_to(focus) > 5.0,"radar click moves the camera")
 a.reset_camera()
 a.focus_start(g.slot)
 var base: Vector2i = g.sim.capitals[0]
 var spot := base+Vector2i(-1,0)
 g.choose(1)
 check(a.placement_valid(spot,"factory"),"owned sector has valid building preview")
 g.place_action(spot)
 check(g.view.build.any(func(b): return b.kind == "factory"),"building command works")
 for i in g.sim.active_factions:
  var c: Vector2i = g.sim.capitals[i]
  g.sim.s.budget[i] = [230.0,170.0,90.0]
  g.sim.command(i,"build",c+Vector2i(1,0),"hangar",[])
  g.sim.spawn(i,"air",Vector2(c)+Vector2(1.7,-0.5))
 for i in range(77):
  g.sim.tick(0.1,[1,2,3])
 g.choose(4)
 await frame_image("res://build/Imperium-HUD"+suffix+".png")
 g.fail("Смоук")
 g.map_choice.select(0)
 g.make_host(true)
 check(g.running and g.sim.map_id == "duel" and g.sim.active_factions.size() == 2,"1v1 starts with two factions")
 g.queue_free()
 for tick in range(10):
  await process_frame
 quit(0 if failures == 0 else 1)
