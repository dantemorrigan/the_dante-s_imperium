extends SceneTree
var errors := 0

func _initialize() -> void:
 call_deferred("run")

func assert_that(good: bool, label: String) -> void:
 if not good:
  errors += 1
 print("PASS " if good else "FAIL ",label)

func event(p: Vector2, pressed: bool, index: int = 0) -> InputEventScreenTouch:
 var e := InputEventScreenTouch.new()
 e.index = index
 e.position = p
 e.pressed = pressed
 return e

func tap(g, p: Vector2) -> void:
 g.touch(event(p,true))
 g.touch(event(p,false))

func run() -> void:
 var g = load("res://game/main.tscn").instantiate()
 root.add_child(g)
 await process_frame
 g.mobile = true
 g.make_host(true)
 while g.loading:
  await process_frame
 g.atlas.layout()
 var atlas = g.atlas
 var home: Vector2i = g.sim.capitals[0]
 var p: Vector2i = home+Vector2i(-1,0)
 var at: Vector2 = atlas.world(Vector2(p)+Vector2.ONE*0.5)
 tap(g,atlas.button_rect(0).get_center())
 assert_that(g.action == "market","touch selects building")
 tap(g,at)
 assert_that(g.sim.s.build.size() == 1,"tap places building in verified game state")
 tap(g,atlas.tool_rect(0).get_center())
 assert_that(g.selected.size() == 3,"one button selects the whole army")
 tap(g,atlas.world(Vector2(home+Vector2i(3,3))+Vector2.ONE*0.5))
 assert_that(not g.sim.s.units[0].path.is_empty(),"tap issues movement")
 tap(g,atlas.tool_rect(2).get_center())
 assert_that(atlas.zoom > 1.0,"plus button zooms")
 var center: Vector2 = atlas.play_frame.get_center()
 var before: float = atlas.zoom
 g.touch(event(center-Vector2(45,0),true,1))
 g.touch(event(center+Vector2(45,0),true,2))
 var drag := InputEventScreenDrag.new()
 drag.index = 2
 drag.position = center+Vector2(105,0)
 g.touch(drag)
 g.touch(event(drag.position,false,2))
 g.touch(event(center-Vector2(45,0),false,1))
 assert_that(atlas.zoom > before,"pinch zoom changes world projection")
 tap(g,atlas.tool_rect(4).get_center())
 assert_that(g.menu.visible,"menu touch opens pause overlay")
 g.toggle_pause()
 assert_that(not g.menu.visible,"resume closes overlay")
 g.queue_free()
 for tick in range(10):
  await process_frame
 quit(0 if errors == 0 else 1)
