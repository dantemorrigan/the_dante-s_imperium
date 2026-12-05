extends SceneTree
var game
var args: PackedStringArray
var elapsed := 0.0
var made_order := false
var made_wall := false
var finishing := false
var host_saw_at := -1.0
var loopback_port := 17777

func _initialize() -> void:
 call_deferred("start")

func start() -> void:
 args = OS.get_cmdline_user_args()
 for arg in args:
  if arg.begins_with("--port="):
   loopback_port = int(arg.trim_prefix("--port="))
 game = load("res://game/main.tscn").instantiate()
 root.add_child(game)
 if "server" in args:
  game.host_port_edit.value=loopback_port
  game.map_choice.select(0 if "duel" in args else 1)
  game.make_host(false)
 else:
  game.faction_choice.select(3 if "duel" in args else 2)
  game.ip_edit.text = "127.0.0.1:%d" % loopback_port
  game.join_game()

func _process(dt: float) -> bool:
 if finishing or not is_instance_valid(game):
  return false
 elapsed += dt
 if elapsed > 9:
  printerr("FAIL LAN: timed out ", args)
  finish(2)
  return false
 var expected: String = "duel" if "duel" in args else "teams"
 if "server" in args:
  if not game.running and game.seats.size() == 2:
   game.begin()
  if game.running and game.sim.s.build.any(func(b): return b.kind == "market"):
   var right_faction := 1 if expected == "duel" else 3
   var walls: int = game.sim.s.build.filter(func(b):return b.kind=="wall" and b.f==right_faction).size()
   if walls>=2 and host_saw_at<0.0:
    host_saw_at=elapsed
    print("LAN HOST ",expected," accepted peer construction and one two-cell wall order")
  if host_saw_at>=0.0 and game.seats.size()==1:
   finish(0)
 else:
  if game.running and not game.loading and not made_order:
   if game.sim.map_id != expected or game.faction_name(game.slot) != ("Иран" if expected == "duel" else "Китай") or not game.view.has("visibility"):
    printerr("FAIL LAN map, faction or fog")
    finish(3)
    return false
   made_order = true
   var p: Vector2i = game.sim.capitals[game.slot]+Vector2i(-1,0)
   game.order("build",p,"market",[])
   print("LAN GUEST ",game.sim.map_id," slot=",game.slot," sent first construction")
  if game.running and made_order and not made_wall and game.view.build.any(func(b):return b.f==game.slot and b.kind=="market"):
   var start: Vector2i = game.sim.capitals[game.slot]+Vector2i(0,-1)
   game.order("wall_line",start,"wall",[start.x+1,start.y])
   made_wall=true
  if game.running and made_wall and game.view.build.filter(func(b):return b.f==game.slot and b.kind=="wall").size()>=2:
   print("LAN GUEST ",expected," verified authoritative snapshots for building and wall")
   finish(0)
 return false


func finish(code: int) -> void:
 finishing = true
 await process_frame
 await process_frame
 if is_instance_valid(game):
  if game.multiplayer.multiplayer_peer != null:
   game.multiplayer.multiplayer_peer.close()
  game.queue_free()
 for tick in range(10):
  await process_frame
 quit(code)
