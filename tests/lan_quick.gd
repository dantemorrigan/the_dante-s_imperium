extends SceneTree
var game
var args: PackedStringArray
var elapsed := 0.0
var made_order := false

func _initialize() -> void:
 call_deferred("start")

func start() -> void:
 args = OS.get_cmdline_user_args()
 game = load("res://game/main.tscn").instantiate()
 root.add_child(game)
 if "server" in args:
  game.map_choice.select(0 if "duel" in args else 1)
  game.make_host(false)
 else:
  game.ip_edit.text = "127.0.0.1"
  game.join_game()

func _process(dt: float) -> bool:
 if not is_instance_valid(game):
  return false
 elapsed += dt
 if elapsed > 9:
  printerr("FAIL LAN: timed out ", args)
  quit(2)
  return false
 var expected: String = "duel" if "duel" in args else "teams"
 if "server" in args:
  if not game.running and game.seats.size() == 2:
   game.begin()
  if game.running and game.view.build.any(func(b): return b.kind == "market"):
   var right_faction := 1 if expected == "duel" else 3
   var passed: bool = game.view.build.any(func(b): return b.f == right_faction and b.kind == "market")
   print("LAN HOST ",expected," command accepted as slot ",right_faction,": ",passed)
   quit(0 if passed else 1)
 else:
  if game.running and not made_order:
   if game.sim.map_id != expected:
    quit(3)
    return false
   made_order = true
   var p: Vector2i = game.sim.capitals[game.slot]+Vector2i(-1,0)
   game.order("build",p,"market",[])
   print("LAN GUEST ",game.sim.map_id," slot=",game.slot," sent first construction")
   quit(0)
 return false
