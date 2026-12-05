extends SceneTree
const Models := preload("res://game/world_units_3d.gd")

func _initialize() -> void:
 call_deferred("_run")

var _failed := false

func check(passed: bool, label: String) -> void:
 if not passed:
  _failed = true
  push_error("FAIL "+label)

func _run() -> void:
 var models := Models.new()
 root.add_child(models)
 var frame := {"units":[{"id":2,"f":0,"kind":"air","p":Vector2(3,3)}],"fx":[]}
 models.sync(frame,null,0.02)
 var aircraft: Node3D = models._entries.u2
 var model := aircraft.get_node("Model") as Node3D
 check(is_equal_approx(aircraft.position.y,1.08),"legacy snapshot height")
 frame.units[0].altitude = 2.0
 frame.units[0].heading = Vector2.DOWN
 frame.units[0].air_phase = "egress"
 frame.fx = [{"a":Vector2(3,3),"b":Vector2(4,4),"life":0.55,"f":0,"kind":"air_strike"}]
 models.sync(frame,null,0.02)
 check(aircraft.position.y>1.08 and aircraft.position.y<2.0,"interpolated altitude")
 check(absf(model.rotation.x)>0.01 and absf(model.rotation.y)>0.01,"banked turn")
 check(absf(aircraft.position.y+aircraft.get_node("Team").position.y-0.10)<0.001,"ring remains on the ground")
 var air_fx := models.get_node("AirEffects")
 check(air_fx.get_child_count()==1 and air_fx.get_child(0).get_node("Transit").visible,"one visible transit cue")
 frame.fx[0].life=0.35
 models.sync(frame,null,0.02)
 check(air_fx.get_child_count()==1 and air_fx.get_child(0).get_node("Flash").visible,"strike progresses without duplicate FX")
 frame.ruins = [{"p":Vector2i(1,2),"kind":"factory"}]
 models.sync(frame,null,0.02)
 var ruin := models._entries["debris1:2:0"] as Node3D
 check(ruin.get_node_or_null("Team")==null and models._entries.has("debris1:2:2"),"bare visible building debris")
 models.sync({},null,0.02)
 check(not models._entries.has("debris1:2:0"),"filtered ruin snapshot clears debris")
 check(air_fx.get_child_count()==0,"strike does not linger after a filtered snapshot")
 models.queue_free()
 await process_frame
 if not _failed:
  print("PASS aircraft snapshot, banking, anchored markers, visible rubble and air-strike phases")
 quit(1 if _failed else 0)
