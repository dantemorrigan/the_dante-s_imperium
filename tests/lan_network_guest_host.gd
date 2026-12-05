extends SceneTree
# Headless app-level smoke for lan_network_proxy.py; only the transport endpoints are injected.
var game
var role := ""
var expected_address := ""
var elapsed := 0.0
var confirmed_at := -1.0
var ordered := false
var finishing := false

func _initialize() -> void:
 call_deferred("_start")

func _start() -> void:
 var args := OS.get_cmdline_user_args()
 if args.size()!=3:
  quit(2)
  return
 role=args[0]
 var port := int(args[1])
 expected_address=args[2]
 game=load("res://game/main.tscn").instantiate()
 root.add_child(game)
 var link := ENetMultiplayerPeer.new()
 if role=="host":
  # Bind only the test loopback listener. No public/network interfaces are opened.
  link.set_bind_ip("127.0.0.1")
  if link.create_server(port,1)!=OK or not game.sim.configure_map("duel"):
   _finish(3)
   return
  game.map_choice.select(0)
  game.host=true
  game.slot=0
  game.seats={1:0}
  game.faction_claims={0:0}
  game.rebuild_factions()
  game.multiplayer.multiplayer_peer=link
  print("NET_PROXY_HOST_READY")
 elif role=="guest":
  # Exercise the game's real IP:port input and connection callback.
  game.faction_choice.select(3)
  game.ip_edit.text="127.0.0.1:%d" % port
  game.join_game()
  if not game.joining or not game.multiplayer.multiplayer_peer is ENetMultiplayerPeer:
   _finish(4)
   return
  # The smoke has its own timeout; do not persist a test-only loopback endpoint.
  game.joining=false
 else:
  _finish(2)

func _process(dt: float) -> bool:
 if finishing or not is_instance_valid(game):
  return false
 elapsed+=dt
 if elapsed>14:
  printerr("FAIL proxy timeout ",role," note=",game.note)
  _finish(1)
  return false
 if role=="host":
  if not game.running and game.seats.size()==2:
   var remote_id: int = game.seats.keys().filter(func(k): return k!=1)[0]
   var peer: ENetPacketPeer = game.multiplayer.multiplayer_peer.get_peer(remote_id)
   var address := peer.get_remote_address()
   if address!=expected_address:
    printerr("FAIL apparent peer source: ",address," expected ",expected_address)
    _finish(1)
    return false
   print("PASS host sees relayed source ",address)
   game.begin()
  if game.running and game.sim.s.build.any(func(b): return b.kind=="market" and b.f==1):
   if confirmed_at<0.0:
    confirmed_at=elapsed
    print("PASS host applied remote construction")
   if elapsed-confirmed_at>1.0:
    _finish(0)
 elif game.running and not game.loading:
  if not ordered:
   if game.slot!=1 or game.faction_name(1)!="Иран" or not game.view.has("visibility"):
    printerr("FAIL guest lobby/match identity")
    _finish(1)
    return false
   ordered=true
   var at: Vector2i = game.sim.capitals[1]+Vector2i(-1,0)
   game.order("build",at,"market",[])
  elif game.view.build.any(func(b): return b.kind=="market" and b.f==1):
   print("PASS guest received its construction in authoritative snapshot")
   _finish(0)
 return false

func _finish(code: int) -> void:
 finishing=true
 if is_instance_valid(game) and game.multiplayer.multiplayer_peer is ENetMultiplayerPeer:
  game.multiplayer.multiplayer_peer.close()
  game.multiplayer.multiplayer_peer=null
 if is_instance_valid(game):
  game.queue_free()
 for i in range(5):
  await process_frame
 quit(code)
