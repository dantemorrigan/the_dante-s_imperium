extends SceneTree
var game
var host := false
var clock := 0.0
var fixture := false
var requested := false
var queued_at := -1.0
var verified_at := -1.0
var done := false
const PORT := 17885

func _initialize() -> void:
 call_deferred("_start")

func _start() -> void:
 host="server" in OS.get_cmdline_user_args()
 game=load("res://game/main.tscn").instantiate()
 root.add_child(game)
 if host:
  game.map_choice.select(0)
  game.host_port_edit.value=PORT
  game.make_host(false)
 else:
  game.ip_edit.text="127.0.0.1:%d" % PORT
  game.join_game()

func _process(dt: float) -> bool:
 if done or not is_instance_valid(game):
  return false
 clock+=dt
 if clock>14:
  printerr("FAIL LAN production timed out: host=",host)
  finish(1)
  return false
 if host:
  if not game.running and game.seats.size()==2:
   game.begin()
  if not game.running or game.loading:
   return false
  var cell: Vector2i=game.sim.capitals[1]+Vector2i(-1,0)
  if not fixture:
   fixture=true
   game.sim.s.build.append({"p":cell,"kind":"barracks","f":1,"hp":84.0,"ready":1.0,"cool":0.0})
  var building: Dictionary=game.sim.build_at(cell)
  if queued_at<0 and not building.get("queue",[]).is_empty():
   queued_at=float(game.sim.s.time)
  var count: int=game.sim.s.units.filter(func(u):return u.f==1 and u.kind=="infantry").size()
  if count>=2 and queued_at>=0.0:
   if float(game.sim.s.time)-queued_at<2.8:
    print("FAIL LAN unit appeared before production timer")
    finish(1)
   elif verified_at<0:
    verified_at=clock
    print("PASS LAN host observed a delayed infantry spawn from guest barracks")
  if verified_at>=0.0 and (game.seats.size()==1 or clock-verified_at>1.8):
   finish(0)
 elif game.running and not game.loading:
  if not requested:
   for b in game.view.build:
    if b.f==game.slot and b.kind=="barracks":
     requested=true
     game.order("train",b.p,"infantry",[])
     break
  var count: int=game.view.units.filter(func(u):return u.f==game.slot and u.kind=="infantry").size()
  if requested and count>=2:
   print("PASS LAN guest received completed infantry from its building")
   finish(0)
 return false

func finish(code: int) -> void:
 done=true
 for n in range(5):
  await process_frame
 if is_instance_valid(game):
  if game.multiplayer.multiplayer_peer!=null:
   game.multiplayer.multiplayer_peer.close()
  game.queue_free()
 for n in range(5):
  await process_frame
 quit(code)
