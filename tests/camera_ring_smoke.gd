extends SceneTree

const Battlefield = preload("res://game/battlefield.gd")
const WorldPieces = preload("res://game/world_units_3d.gd")

class BoardSizer:
 var width := 40
 var height := 28

func _initialize() -> void:
 call_deferred("_exercise")

func _exercise() -> void:
 var holder := Node2D.new()
 root.add_child(holder)
 var board := Battlefield.new()
 holder.add_child(board)
 board.setup(holder)
 var world := WorldPieces.new()
 board.stage.add_child(world)
 board.active = true
 var sim := BoardSizer.new()
 var screen := Vector2(1440,900)
 var display := Rect2(12,62,1416,620)
 var focus := Vector2(6.5,9.5)
 board.focus_world(focus,true)
 board.frame_camera(sim,screen,display,1.0,Vector2.ZERO)
 await process_frame
 board.frame_camera(sim,screen,display,1.0,Vector2.ZERO)
 var expected := display.get_center()
 var center_error := expected.distance_to(board.project(focus,0.0))
 var target_error := board.ground(board.project(Vector2(8.5,10.5),0.0)).distance_to(Vector2(8.5,10.5))
 var off := expected+Vector2(97,64)
 var initial := board.ground(off)
 board.zoom_about(1.34,off)
 for i in range(5):
  await process_frame
  board.frame_camera(sim,screen,display,1.34,Vector2.ZERO)
 var anchor_error := initial.distance_to(board.ground(off))
 var state := {"units":[{"id":23,"kind":"infantry","p":focus,"f":0}], "sites":[], "build":[], "resource_sites":[{"p":Vector2i(12,14),"kind":"fuel"}]}
 world.set_selected([23])
 world.sync(state,sim,0.016)
 var entry: Node3D = world._entries["u23"]
 var marker: MeshInstance3D = entry.get_node("Selected")
 var previous := marker.global_position
 state.units[0].p += Vector2(2,0)
 world.sync(state,sim,0.016)
 var rings_ok := marker.visible and marker.global_position.x>previous.x and marker.global_position.x<focus.x+2.0 and is_equal_approx(marker.global_position.x,world.visual_position(23,Vector2.ZERO).x)
 world.set_selected([])
 rings_ok = rings_ok and not marker.visible and world._entries.has("r12.50:14.50")
 print("camera center error=",center_error," ground roundtrip=",target_error," zoom anchor=",anchor_error," selection=",rings_ok)
 var ok: bool = board.camera.projection==Camera3D.PROJECTION_PERSPECTIVE and center_error<1.5 and target_error<0.08 and anchor_error<0.12 and rings_ok
 quit(0 if ok else 1)
