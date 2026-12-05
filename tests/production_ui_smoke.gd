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
 for tick in range(5):
  await process_frame
 g.make_host(true)
 var until := Time.get_ticks_msec()+6500
 while g.loading and Time.get_ticks_msec()<until:
  await process_frame
 if g.loading:
  printerr("FAIL game is still loading at the production test deadline")
  quit(1)
  return
 var a = g.atlas
 var capital: Vector2i = g.sim.capitals[g.slot]
 var cells := [capital+Vector2i(-1,0),capital+Vector2i(1,0),capital+Vector2i(0,1)]
 var kinds := ["barracks","factory","hangar"]
 var recruits := ["infantry","armor","air"]
 g.sim.s.budget[g.slot] = [999.0,999.0,999.0]
 for i in range(kinds.size()):
  g.sim.s.build.append({"p":cells[i],"kind":kinds[i],"f":g.slot,"ready":1.0,"hp":72.0,"queue":[]})
 g.view=g.player_view(g.slot)
 g.close_producer()
 g.hud_group=1
 check(a.button_rect(10).size==Vector2.ZERO and a.production_kind_at(a.command_area.get_center())=="","Army has no global recruitment")
 for i in range(kinds.size()):
  var screen: Vector2 = a.field3d.project(Vector2(cells[i])+Vector2(.5,.5),.40)
  check(g.select_producer_at(screen) and g.selected_producer==cells[i],"displayed %s opens its own context" % kinds[i])
  var count: int = g.PRODUCER_UNITS[kinds[i]].size()
  var card: Vector2 = a.production_card_rect(0,count).get_center()
  check(a.production_kind_at(card)==recruits[i] and a.button_at(card)==-1,"%s shows only its production deck" % kinds[i])
  if i==0:
   check(a.production_kind_at(a.production_card_rect(1,count).get_center())=="grenadier","barracks shows grenadiers separately")
  check(g.ui_press(card),"%s recruit tap is consumed" % kinds[i])
  var b: Dictionary = g.sim.build_at(cells[i])
  check(b.queue.size()==1 and b.queue[0].kind==recruits[i] and float(b.queue[0].duration)>0.0,"%s queues on the exact building" % kinds[i])
  if i==0 and "--capture" in OS.get_cmdline_user_args():
   await process_frame
   await RenderingServer.frame_post_draw
   var frame:=root.get_texture().get_image()
   if not frame.is_empty():
    DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build"))
    frame.save_png("res://build/Imperium-Production-HUD.png")
 g.queue_free()
 for i in range(5):
  await process_frame
 quit(failures)
