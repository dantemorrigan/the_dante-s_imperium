extends SceneTree
var game
var host := false
var elapsed := 0.0
var ready_at := -1.0
var stages := 0
var target: Vector2i
var second: Vector2i
var fixtures := false
var seen_strike := false
var ending := false

func _initialize() -> void:
 call_deferred("_start")

func _start() -> void:
 host = "server" in OS.get_cmdline_user_args()
 game = load("res://game/main.tscn").instantiate()
 root.add_child(game)
 if host:
  game.map_choice.select(0)
  game.make_host(false)
 else:
  game.ip_edit.text = "127.0.0.1"
  game.join_game()

func _process(dt: float) -> bool:
 if ending or not is_instance_valid(game):
  return false
 elapsed+=dt
 if elapsed>13.0:
  printerr("FAIL LAN combat timeout host=",host," fixtures=",fixtures," stages=",stages," strike=",seen_strike)
  _done(1)
  return false
 if host:
  if not game.running and game.seats.size()==2:
   game.begin()
  if game.running and not game.loading and not fixtures:
   fixtures = true
   var base: Vector2i = game.sim.capitals[1]
   target=base+Vector2i(-3,-1)
   second=base+Vector2i(-3,2)
   game.sim.s.build.append({"p":target,"kind":"factory","f":0,"hp":27.0,"ready":1.0,"cool":0.0})
   game.sim.s.build.append({"p":second,"kind":"market","f":0,"hp":1000.0,"ready":1.0,"cool":0.0})
   game.sim.spawn(1,"air",Vector2(target)+Vector2(1.37,.5))
   game.sim.spawn(1,"infantry",Vector2(second)+Vector2(1.26,.5))
  if fixtures:
   seen_strike = seen_strike or game.sim.s.fx.any(func(e):return e.kind=="air_strike")
   var own: Dictionary = game.sim.build_at(second)
   if seen_strike and not own.is_empty() and own.f==1 and game.sim.build_at(target).is_empty():
    if ready_at<0.0:
     ready_at=elapsed
    if elapsed-ready_at>.30:
     print("PASS LAN host accepted peer strike and capture; restored ownership")
     _done(0)
 else:
  if not game.running or game.loading:
   return false
  var base: Vector2i = game.sim.capitals[game.slot]
  target=base+Vector2i(-3,-1)
  second=base+Vector2i(-3,2)
  if stages==0:
   for u in game.view.get("units",[]):
    if u.f==game.slot and u.kind=="air" and game.view.build.any(func(b):return b.p==target):
     game.order("strike",target,"",[u.id])
     stages=1
     ready_at=elapsed
     break
  elif stages==1 and elapsed-ready_at>.25:
   for u in game.view.get("units",[]):
    if u.f==game.slot and u.kind=="infantry" and Vector2(u.p).distance_to(Vector2(second)+Vector2(.5,.5))<1.10:
     game.order("capture_building",second,"",[u.id])
     stages=2
     break
  elif stages==2 and game.view.build.any(func(b):return b.p==second and b.f==game.slot) and game.view.get("ruins",[]).any(func(r):return r.p==target):
   print("PASS LAN guest received captured building and ruins")
   _done(0)
 return false

func _done(code: int) -> void:
 ending=true
 for i in range(5):
  await process_frame
 if is_instance_valid(game):
  if game.multiplayer.multiplayer_peer != null:
   game.multiplayer.multiplayer_peer.close()
  game.queue_free()
 for i in range(5):
  await process_frame
 quit(code)
