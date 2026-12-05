extends SceneTree

var failures := 0

func _initialize() -> void:
 call_deferred("_run")

func check(ok: bool, label: String) -> void:
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:
  failures += 1

func _run() -> void:
 var g = load("res://game/main.tscn").instantiate()
 root.add_child(g)
 await process_frame
 g.reduced_motion = true
 if is_instance_valid(g.menu_tween):
  g.menu_tween.kill()
 # The hover should take one route. Replaying a quick pointer traverse must not
 # schedule tint tweens on top of the theme's hover style.
 g.reduced_motion = false
 var hover_probe: Button = g.menu_nav_solo
 hover_probe.mouse_entered.emit()
 await create_timer(0.06).timeout
 hover_probe.mouse_exited.emit()
 hover_probe.mouse_entered.emit()
 await create_timer(0.06).timeout
 check(hover_probe.self_modulate.is_equal_approx(Color.WHITE),"rapid hover uses native theme without competing tint")
 check(hover_probe.get_theme_stylebox("normal").get_minimum_size().is_equal_approx(hover_probe.get_theme_stylebox("hover").get_minimum_size()),"hover keeps layout and hit target stable")
 hover_probe.mouse_exited.emit()
 g.reduced_motion = true
 check(g.menu_page=="home" and g.menu_nav_solo.is_visible_in_tree() and g.menu_nav_multi.is_visible_in_tree(),"home separates solo and multiplayer")
 check(g.settings_btn.is_visible_in_tree() and g.quit_btn.is_visible_in_tree() and not g.ip_edit.is_visible_in_tree(),"home contains settings and quit, not network forms")
 g.menu_nav_solo.pressed.emit()
 check(g.menu_page=="solo" and g.solo_btn.is_visible_in_tree() and g.map_row.is_visible_in_tree() and not g.ip_edit.is_visible_in_tree(),"solo shows map and faction with play button")
 g.menu_back.pressed.emit()
 g.menu_nav_multi.pressed.emit()
 check(g.menu_page=="multi" and g.menu_nav_lan.is_visible_in_tree() and g.menu_nav_internet.is_visible_in_tree(),"multiplayer presents LAN and Internet")
 g.menu_nav_lan.pressed.emit()
 check(g.menu_page=="lan" and g.host_btn.is_visible_in_tree() and g.join_btn.is_visible_in_tree() and g.ip_edit.placeholder_text.begins_with("Локальный"),"LAN shows create, direct IP join")
 g.menu_back.pressed.emit()
 g.menu_nav_internet.pressed.emit()
 check(g.menu_page=="internet" and g.host_port_edit.is_visible_in_tree() and g.ip_edit.placeholder_text.begins_with("Публичный"),"Internet shows public IP and configurable port")
 check(g.host_port_edit.value==7777 and g.status.text.contains("входящий доступ"),"Internet explains UDP reachability")
 g.menu_back.pressed.emit()
 g.menu_back.pressed.emit()
 g.settings_btn.pressed.emit()
 check(g.settings.is_visible_in_tree() and not g.menu.is_visible_in_tree(),"settings still opens")
 g.close_settings()
 check(g.menu.is_visible_in_tree() and g.menu_page=="home","settings closes back to home")
 g.running = true
 g.refresh_menu()
 check(g.resume_btn.is_visible_in_tree() and g.quit_btn.is_visible_in_tree() and g.reset_btn.text=="Выйти из матча","pause has continue, exit match and quit")
 g.running = false
 g.queue_free()
 for i in range(5):
  await process_frame
 quit(failures)
