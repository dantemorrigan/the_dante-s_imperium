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
 for tick in range(24):
  await process_frame
 check(OS.get_name() == "macOS" and ProjectSettings.get_setting_with_override("display/window/size/mode") == 3,"Mac project starts fullscreen")
 check(root.mode == Window.MODE_FULLSCREEN and not g.embedded_run(),"game uses separate native macOS fullscreen window")
 g.make_host(true)
 while g.loading:
  await process_frame
 var a = g.atlas
 var cursor: Vector2 = a.play_frame.get_center()
 var zoom := InputEventMagnifyGesture.new()
 zoom.position = cursor
 zoom.factor = 1.26
 g._unhandled_input(zoom)
 check(a.zoom > 1.2,"pinch zooms map")
 var pan := InputEventPanGesture.new()
 pan.position = cursor
 pan.delta = Vector2(0.9,-0.5)
 var before: Vector2 = a.field3d._focus
 g._unhandled_input(pan)
 check(not a.field3d._focus.is_equal_approx(before),"two-finger pan shifts camera")
 var yaw: float = a.field3d.yaw
 pan.alt_pressed = true
 g._unhandled_input(pan)
 check(not is_equal_approx(a.field3d.yaw,yaw),"option-swipe rotates genuine 3D camera")
 pan.position = a.hud.get_center()
 yaw = a.field3d.yaw
 g._unhandled_input(pan)
 check(is_equal_approx(a.field3d.yaw,yaw),"gestures over HUD do not affect map")
 a.reset_camera()
 a.focus_start(g.slot)
 g.select_all()
 var p: Vector2i = g.sim.capitals[0]+Vector2i(2,2)
 var click := InputEventMouseButton.new()
 click.position = a.world(Vector2(p)+Vector2(0.5,0.5))
 click.button_index = MOUSE_BUTTON_LEFT
 click.pressed = true
 click.ctrl_pressed = true
 g._unhandled_input(click)
 check(g.sim.s.units.any(func(u): return u.f == 0 and not u.path.is_empty()),"Ctrl-click issues an order")
 g.window_mode = 0
 g.apply_display()
 for tick in range(36):
  await process_frame
 check(root.mode == Window.MODE_WINDOWED,"manual windowed mode remains available")
 g.queue_free()
 for tick in range(12):
  await process_frame
 quit(1 if failed else 0)
