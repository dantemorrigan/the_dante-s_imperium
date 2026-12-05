extends SceneTree
var game
var host := false
var clock := 0.0
var fixture_at := -1.0
var armed := false
var saw_countdown := false
var guest_step := 0
var finished := false
var site: Vector2i
var center_cell: Vector2i

func _initialize() -> void:
 call_deferred("_begin")

func _begin() -> void:
 host = "server" in OS.get_cmdline_user_args()
 game = load("res://game/main.tscn").instantiate()
 root.add_child(game)
 if host:
  game.map_choice.select(0)
  game.host_port_edit.value=17776
  game.make_host(false)
 else:
  game.ip_edit.text="127.0.0.1:17776"
  game.join_game()

func _process(dt: float) -> bool:
 if finished or not is_instance_valid(game):
  return false
 clock += dt
 if clock>14.0:
  printerr("FAIL ultimate timeout ",host," ",guest_step," ",saw_countdown)
  _end(1)
  return false
 if host:
  if not game.running and game.seats.size()==2:
   game.begin()
  if not game.running or game.loading:
   return false
  var base: Vector2i = game.sim.capitals[1]
  center_cell=base+Vector2i(1,-2)
  site=base+Vector2i(-4,-2)
  if fixture_at<0.0:
   fixture_at=clock
   game.sim.s.budget[1]=[999.0,999.0,999.0]
   game.sim.s.build.append({"p":center_cell,"kind":"silo","f":1,"hp":199.0,"ready":1.0,"cool":0.0})
   game.sim.s.build.append({"p":site,"kind":"factory","f":0,"hp":90.0,"ready":1.0,"cool":0.0})
  if not armed:
   if not game.sim.s.ultimates.is_empty():
    printerr("FAIL damaged center accepted peer order")
    _end(2)
   elif clock-fixture_at>1.8:
    game.sim.build_at(center_cell).hp=200.0
    armed=true
  else:
   saw_countdown=saw_countdown or not game.sim.s.ultimates.is_empty()
   if saw_countdown and game.sim.build_at(site).is_empty():
    if guest_step==0:
     guest_step=1
     fixture_at=clock
    if clock-fixture_at>.4:
     print("PASS host rejected damaged center and executed healthy remote ultimate")
     _end(0)
 else:
  if not game.running or game.loading:
   return false
  var base: Vector2i = game.sim.capitals[game.slot]
  center_cell=base+Vector2i(1,-2)
  site=base+Vector2i(-4,-2)
  for b in game.view.build:
   if b.p!=center_cell or b.f!=game.slot:
    continue
   if guest_step==0 and b.hp<200:
    game.order("pulse",site,"",[])
    guest_step=1
   elif guest_step==1 and b.hp>=200:
    game.order("pulse",site,"",[])
    guest_step=2
  if guest_step==2 and game.view.fx.any(func(e):return e.kind=="nuke"):
   print("PASS guest received impact only after center was healthy")
   _end(0)
 return false

func _end(status: int) -> void:
 finished=true
 await process_frame
 if is_instance_valid(game):
  if game.multiplayer.multiplayer_peer != null:
   game.multiplayer.multiplayer_peer.close()
  game.queue_free()
 for i in range(5):
  await process_frame
 quit(status)
