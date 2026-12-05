extends SceneTree

func _initialize() -> void:
 call_deferred("run")

func run() -> void:
 var g = load("res://game/main.tscn").instantiate()
 root.add_child(g)
 await process_frame
 g.open_settings()
 var modal_ok: bool = g.settings.visible and not g.menu.visible
 g.window_size_index = 0
 g.window_mode = 0
 g.quality = 0
 g.apply_display()
 for i in range(10):
  await process_frame
 var area := DisplayServer.screen_get_usable_rect(root.current_screen)
 var expected := Vector2i(1280,720).min(area.size)
 var ok := root.size == expected and Engine.max_fps == 30
 print("DISPLAY actual=",root.size," expected=",expected," profile_fps=",Engine.max_fps," modal=",modal_ok)
 g.close_settings()
 quit(0 if ok and modal_ok and not g.settings.visible else 1)
