extends SceneTree
var failed := false

func _initialize() -> void:
 call_deferred("run")

func check(ok: bool, label: String) -> void:
 print("PASS " if ok else "FAIL ",label)
 failed = failed or not ok

func run() -> void:
 var g = load("res://game/main.tscn").instantiate()
 root.add_child(g)
 for tick in range(10):
  await process_frame
 check(g.quit_btn.visible and not g.reset_btn.visible,"main menu has Quit Game")
 g.faction_choice.select(2)
 g.map_choice.select(1)
 g.make_host(true)
 check(g.loading and g.loading_plate.visible and g.view.time == 0.0,"loading cover appears before simulation")
 check(g.faction_name(0) == "Китай" and g.sim.width >= 60 and g.sim.height >= 40,"large team map and chosen faction")
 var elapsed := Time.get_ticks_msec()
 while g.loading and Time.get_ticks_msec()-elapsed < 2500:
  await process_frame
 check(not g.loading,"loading cover clears")
 var a = g.atlas
 check(a.field3d.active and a.field3d.camera.projection == Camera3D.PROJECTION_PERSPECTIVE,"active perspective 3D")
 var our_base: Vector2 = Vector2(g.sim.capitals[0])+Vector2.ONE*0.5
 check(a.camera_cell().distance_to(our_base)<3.0,"camera starts at player's own city")
 check(g.view.visibility.size() == g.sim.width*g.sim.height and g.view.units.all(func(u): return g.sim.allied(0,u.f)),"unseen host-state enemies excluded")
 check(g.view.resource_sites.size()>4 and a.mini_at(a.mini_rect().get_center()),"resource bases and clickable minimap")
 if "--capture" in OS.get_cmdline_user_args():
  await process_frame
  await RenderingServer.frame_post_draw
  var frame := root.get_texture().get_image()
  if not frame.is_empty():
   frame.save_png("res://build/Imperium-Frontline.png")
 g.hud_group = 1
 check(a.button_rect(7).size.x > 40 and a.button_rect(10).size.x == 0 and a.button_rect(1).size.x == 0,"army tab keeps the strike but no recruitment cards")
 a.jump_minimap(a.mini_rect().position+a.mini_rect().size*0.5)
 await process_frame
 check(a.camera_cell().distance_to(our_base)>5.0,"mini map changes the camera target")
 g.toggle_pause()
 check(g.menu.visible and g.quit_btn.visible and g.reset_btn.text == "Выйти из матча","separate leave-match and quit buttons")
 g.ask_exit("match")
 check(g.exit_confirm.dialog_text.to_lower().contains("главное меню"),"leave-match confirmation")
 g.exit_confirm.hide()
 g.on_exit_confirmed()
 check(not g.running and g.menu.visible,"leaving match returns to menu")
 g.queue_free()
 for tick in range(10):
  await process_frame
 quit(1 if failed else 0)
