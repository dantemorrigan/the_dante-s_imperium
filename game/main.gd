extends Node2D

const Sim = preload("res://game/sim.gd")
const Atlas = preload("res://game/atlas.gd")
const PORT := 26431
const PROTO := 2
const CHUNK := 960
const MAX_STATE := 160000
const FIXED := 0.1
const SHADE := [Color("#49bcff"),Color("#e96268"),Color("#ffcc70"),Color("#66edab")]
const LABELS := {"market":"Торговый центр","factory":"Завод","rig":"Топливный узел","wall":"Стена","hangar":"Аэродром","armor":"Бронегруппа","air":"Авиация","pulse":"Импульс"}
const HOT := [KEY_Q,KEY_W,KEY_E,KEY_R,KEY_T,KEY_A,KEY_F,KEY_X]
const KINDS := ["market","factory","rig","wall","hangar","armor","air","pulse"]
var sim = Sim.new()
var view: Dictionary = {}
var seats: Dictionary = {}
var rate: Dictionary = {}
var selected: Array = []
var slot := -1
var running := false
var joining := false
var host := false
var offline := false
var sim_acc := 0.0
var seq := 0
var last_seq := -1
var chunk_seq := -1
var chunks: Dictionary = {}
var action := ""
var drag_from := Vector2(-1,-1)
var note := "Подключитесь к хосту или создайте матч."
var menu: PanelContainer
var headline: Label
var roster: Label
var status: Label
var ip_edit: LineEdit
var launch_btn: Button
var host_btn: Button
var join_btn: Button
var solo_btn: Button
var reset_btn: Button
var test_mode := ""
var test_time := 0.0
var test_actions := false
var test_reported := false
var test_departed := false
var atlas: Node2D

func _ready() -> void:
 multiplayer.peer_connected.connect(on_peer)
 multiplayer.peer_disconnected.connect(on_leave)
 multiplayer.connected_to_server.connect(on_connected)
 multiplayer.connection_failed.connect(func(): fail("Не удалось подключиться. Проверьте адрес хоста и UDP 26431."))
 multiplayer.server_disconnected.connect(func(): fail("Хост завершил матч или отключился."))
 atlas = Atlas.new()
 atlas.game = self
 add_child(atlas)
 make_menu()
 for arg in OS.get_cmdline_user_args():
  if arg.begins_with("--smoke="):
   test_mode = arg.trim_prefix("--smoke=")
 if test_mode == "host":
  make_host(false)
 elif test_mode.begins_with("client") or test_mode == "late":
  ip_edit.text = "127.0.0.1"
  join_game()

func make_menu() -> void:
 var layer := CanvasLayer.new()
 add_child(layer)
 menu = PanelContainer.new()
 menu.set_anchors_preset(Control.PRESET_CENTER)
 menu.offset_left = -265
 menu.offset_right = 265
 menu.offset_top = -175
 menu.offset_bottom = 175
 layer.add_child(menu)
 var panel := StyleBoxFlat.new()
 panel.bg_color = Color("#0d1925")
 panel.border_color = Color("#345675")
 panel.set_border_width_all(1)
 panel.set_corner_radius_all(14)
 panel.content_margin_left = 24
 panel.content_margin_right = 24
 panel.content_margin_top = 18
 panel.content_margin_bottom = 18
 menu.add_theme_stylebox_override("panel",panel)
 var col := VBoxContainer.new()
 col.add_theme_constant_override("separation",10)
 menu.add_child(col)
 headline = Label.new()
 headline.text = "THE DANTE’S IMPERIUM"
 headline.add_theme_font_size_override("font_size",29)
 headline.modulate = Color("#d4efff")
 col.add_child(headline)
 var tagline := Label.new()
 tagline.text = "ОПЕРАТИВНЫЙ АТЛАС   /   LAN RTS   /   ПРОТОТИП 01"
 tagline.modulate = Color("#83a8bc")
 col.add_child(tagline)
 roster = Label.new()
 roster.add_theme_font_size_override("font_size",15)
 col.add_child(roster)
 var row := HBoxContainer.new()
 col.add_child(row)
 ip_edit = LineEdit.new()
 ip_edit.placeholder_text = "IP хоста (например, 192.168.1.12)"
 ip_edit.max_length = 254
 ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 ip_edit.text_submitted.connect(func(_value): join_game())
 row.add_child(ip_edit)
 join_btn = button(row,"Подключиться",join_game)
 row = HBoxContainer.new()
 col.add_child(row)
 host_btn = button(row,"Создать LAN",func(): make_host(false))
 solo_btn = button(row,"Сыграть с ботами",func(): make_host(true))
 launch_btn = button(row,"Начать матч",begin)
 reset_btn = button(row,"Сбросить",func(): fail("Подключитесь к хосту или создайте матч."))
 status = Label.new()
 status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
 status.custom_minimum_size = Vector2(480,44)
 col.add_child(status)
 refresh_menu()

func button(row: HBoxContainer, label: String, fn: Callable) -> Button:
 var b := Button.new()
 b.text = label
 b.pressed.connect(fn)
 row.add_child(b)
 return b

func refresh_menu() -> void:
 if not is_instance_valid(roster):
  return
 var lines := PackedStringArray()
 for i in range(4):
  var entry := "Бот"
  for peer in seats:
   if seats[peer] == i:
    entry = "Вы" if i == slot else "Игрок"
  lines.append("%s  •  %s" % [Sim.NAMES[i],entry])
 roster.text = "\n".join(lines)
 status.text = note
 launch_btn.visible = host and not offline
 reset_btn.visible = host or joining or slot >= 0
 host_btn.disabled = host or joining
 solo_btn.disabled = host or joining
 join_btn.disabled = host or joining
 ip_edit.editable = not (host or joining)

func local_ip() -> String:
 var addresses := PackedStringArray()
 for address in IP.get_local_addresses():
  if address.begins_with("192.168.") or address.begins_with("10.") or address.begins_with("172."):
   addresses.append(address)
 return ", ".join(addresses) if addresses.size() else "адрес в настройках Wi-Fi"

func make_host(solo: bool) -> void:
 if host or joining:
  return
 if not solo:
  var link := ENetMultiplayerPeer.new()
  var err := link.create_server(PORT,3)
  if err != OK:
   fail("Не удалось открыть UDP %s: %s" % [PORT,error_string(err)])
   return
  multiplayer.multiplayer_peer = link
 host = true
 offline = solo
 slot = 0
 seats = {1:0}
 note = "Хост: %s   •   UDP %d. Свободные места займут боты." % [local_ip(),PORT]
 refresh_menu()
 if solo:
  begin()

func join_game() -> void:
 if joining or host or ip_edit.text.strip_edges().is_empty():
  return
 var link := ENetMultiplayerPeer.new()
 var err := link.create_client(ip_edit.text.strip_edges(),PORT)
 if err != OK:
  fail("Адрес недоступен: "+error_string(err))
  return
 multiplayer.multiplayer_peer = link
 joining = true
 note = "Подключение…"
 refresh_menu()

func fail(reason: String) -> void:
 if multiplayer.multiplayer_peer != null:
  multiplayer.multiplayer_peer.close()
 multiplayer.multiplayer_peer = null
 host = false
 offline = false
 joining = false
 running = false
 slot = -1
 seq = 0
 last_seq = -1
 chunk_seq = -1
 chunks.clear()
 sim_acc = 0
 seats.clear()
 rate.clear()
 selected.clear()
 view.clear()
 action = ""
 note = reason
 menu.show()
 refresh_menu()

func on_connected() -> void:
 if not host:
  hello.rpc_id(1,PROTO)

func on_peer(_peer: int) -> void:
 pass # No seat until the client's protocol version is accepted.

func on_leave(peer: int) -> void:
 if host and seats.has(peer):
  seats.erase(peer)
  rate.erase(peer)
  publish_lobby()

@rpc("any_peer","call_remote","reliable",0)
func hello(version: int) -> void:
 if not host:
  return
 var peer := multiplayer.get_remote_sender_id()
 if peer <= 1 or seats.has(peer):
  return
 if version != PROTO:
  rejected.rpc_id(peer,"Версии прототипа не совпадают.")
  return
 for index in range(1,4):
  if index not in seats.values():
   seats[peer] = index
   break
 if not seats.has(peer):
  rejected.rpc_id(peer,"Все места заняты.")
  return
 publish_lobby()
 if running:
  start_packet.rpc_id(peer,seq,sim.replica())

@rpc("authority","call_remote","reliable",0)
func rejected(reason: String) -> void:
 fail(reason)

func can_send(peer: int) -> bool:
 if peer == 1 or offline or not multiplayer.multiplayer_peer is ENetMultiplayerPeer:
  return false
 var transport: ENetMultiplayerPeer = multiplayer.multiplayer_peer
 var endpoint := transport.get_peer(peer)
 return endpoint != null and endpoint.get_state() == ENetPacketPeer.STATE_CONNECTED

func publish_lobby() -> void:
 if host and not offline:
  for peer in seats:
   if can_send(peer):
    lobby_packet.rpc_id(peer,seats[peer],seats)
 refresh_menu()

@rpc("authority","call_remote","reliable",0)
func lobby_packet(my_slot: int, all_seats: Dictionary) -> void:
 slot = my_slot
 seats = all_seats
 joining = false
 note = "Вы играете за %s. Ждём запуска от хоста." % Sim.NAMES[slot]
 refresh_menu()

func begin() -> void:
 if not host or running:
  return
 view = sim.start()
 note = ""
 running = true
 menu.hide()
 if not offline:
  for peer in seats:
   if can_send(peer):
    start_packet.rpc_id(peer,seq,sim.replica())

@rpc("authority","call_remote","reliable",0)
func start_packet(stamp: int, state: Dictionary) -> void:
 if slot < 0:
  return
 if stamp >= last_seq:
  last_seq = stamp
  view = state
 running = true
 note = ""
 menu.hide()

@rpc("authority","call_remote","unreliable",1)
func snapshot(stamp: int, size: int, total: int, index: int, part: PackedByteArray) -> void:
 if not running or stamp <= last_seq or stamp < chunk_seq or size <= 0 or size > MAX_STATE or total < 1 or total > 64 or index < 0 or index >= total or part.size() > CHUNK:
  return
 if stamp > chunk_seq:
  chunk_seq = stamp
  chunks.clear()
 chunks[index] = part
 if chunks.size() != total:
  return
 var zipped := PackedByteArray()
 for i in range(total):
  zipped.append_array(chunks[i])
 chunks.clear()
 var data := zipped.decompress(size,FileAccess.COMPRESSION_DEFLATE)
 if data.size() != size:
  return
 var state: Variant = bytes_to_var(data)
 if state is Dictionary:
  last_seq = stamp
  view = state

func broadcast_state() -> void:
 var raw := var_to_bytes(sim.replica())
 if raw.size() > MAX_STATE:
  return
 var zipped := raw.compress(FileAccess.COMPRESSION_DEFLATE)
 var count := ceili(float(zipped.size()) / CHUNK)
 for i in range(count):
  var part := zipped.slice(i*CHUNK,(i+1)*CHUNK)
  for peer in seats:
   if can_send(peer):
    snapshot.rpc_id(peer,seq,raw.size(),count,i,part)

@rpc("any_peer","call_remote","reliable",0)
func request(verb: String, where: Vector2i, kind: String, ids: Array) -> void:
 if not host or not running or offline:
  return
 var peer := multiplayer.get_remote_sender_id()
 if not seats.has(peer) or ids.size() > 96 or verb.length() > 10 or kind.length() > 12:
  return
 var now := Time.get_ticks_msec()
 if now - int(rate.get(peer,-100)) < 45:
  return
 rate[peer] = now
 var accepted: bool = sim.command(seats[peer],verb,where,kind,ids)
 if not accepted and can_send(peer):
  denied.rpc_id(peer,"Приказ отклонён: проверьте ресурсы, контроль сектора и тип объекта.")

@rpc("authority","call_remote","reliable",0)
func denied(reason: String) -> void:
 note = reason

func order(verb: String, where: Vector2i, kind: String, ids: Array) -> void:
 if slot < 0 or not running:
  return
 note = ""
 if host:
  if not sim.command(slot,verb,where,kind,ids):
   note = "Приказ отклонён: проверьте ресурсы, контроль сектора и тип объекта."
 else:
  request.rpc_id(1,verb,where,kind,ids)

func _process(dt: float) -> void:
 if running and host:
  sim_acc = minf(sim_acc+dt,0.5)
  while sim_acc >= FIXED:
   sim_acc -= FIXED
   var bots: Array = []
   for i in range(4):
    if i not in seats.values():
     bots.append(i)
   sim.tick(FIXED,bots)
   seq += 1
   if not offline and seats.size() > 1:
    broadcast_state()
 if not test_mode.is_empty():
  smoke(dt)
 atlas.queue_redraw()

func select_rect(a: Vector2, b: Vector2) -> void:
 selected.clear()
 var size := (b-a).abs()
 if size.length() < 12:
  var nearest := 19.0
  for u in view.units:
   if u.f != slot:
    continue
   var d: float = atlas.world(u.p).distance_to(b)
   if d < nearest:
    nearest = d
    selected = [u.id]
 else:
  var rectangle := Rect2(a,b-a).abs()
  for u in view.units:
   if u.f == slot and rectangle.has_point(atlas.world(u.p)):
    selected.append(u.id)

func select_all() -> void:
 selected.clear()
 for u in view.units:
  if u.f == slot:
   selected.append(u.id)

func choose(i: int) -> void:
 if i >= 0 and i < KINDS.size():
  var k: String = KINDS[i]
  action = "" if action == k else k
  note = ("Выберите клетку: "+LABELS[k]) if action != "" else ""

func _unhandled_input(e: InputEvent) -> void:
 if not running:
  return
 if e is InputEventKey and e.pressed and not e.echo:
  if e.keycode == KEY_ESCAPE:
   if action != "":
    action = ""
    note = ""
   else:
    menu.visible = not menu.visible
    launch_btn.hide()
    status.text = "Esc: вернуться в игру. Сбросить: выйти в меню."
   get_viewport().set_input_as_handled()
  elif not menu.visible:
   if e.keycode == KEY_SPACE:
    select_all()
   elif e.keycode in HOT:
    choose(HOT.find(e.keycode))
  return
 if menu.visible or not e is InputEventMouseButton:
  return
 var m := get_global_mouse_position()
 var p: Vector2i = atlas.cell(m)
 if e.button_index == MOUSE_BUTTON_LEFT:
  if e.pressed:
   var picked: int = atlas.button_at(m)
   if picked >= 0:
    choose(picked)
   elif sim.inside(p):
    if action != "":
     var verb := "build"
     if action in ["armor","air"]:
      verb = "train"
     elif action == "pulse":
      verb = "pulse"
     order(verb,p,action,[])
     action = ""
    else:
     drag_from = m
  elif drag_from.x >= 0:
   select_rect(drag_from,m)
   drag_from = Vector2(-1,-1)
 elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed and sim.inside(p):
  if action != "":
   action = ""
   note = ""
  elif not selected.is_empty():
   order("order",p,"",selected)

func smoke(dt: float) -> void:
 test_time += dt
 if test_mode == "host":
  if not running and seats.size() == 4:
   print("SMOKE FOUR_SEATS")
   begin()
  if running and not test_reported and sim.s.build.size() >= 3 and sim.s.time > 2.0:
   if sim.s.build.filter(func(b): return b.kind == "market" and b.f != 0).size() == 3:
    print("SMOKE SERVER_ACCEPTED_THREE_CLIENT_COMMANDS")
    test_reported = true
  if running and not test_departed and seats.size() == 3 and test_reported:
   print("SMOKE DISCONNECT_BECOMES_BOT")
   test_departed = true
  if test_time > 19.0:
   get_tree().quit(0 if test_reported and test_departed else 3)
 elif test_mode == "late":
  if running and last_seq > 45 and view.time > 4.5:
   print("SMOKE LATE_JOIN_SYNC slot=",slot," seq=",last_seq)
   get_tree().quit(0)
  if test_time > 9.0:
   get_tree().quit(5)
 else:
  if running and not test_actions:
   test_actions = true
   var p: Vector2i = Sim.CAP[slot] + Vector2i(-1,0)
   order("build",p,"market",[])
  if running and not test_reported and view.time > 3.2 and last_seq > 15:
   if view.build.any(func(b): return b.f == slot and b.kind == "market"):
    print("SMOKE CLIENT_SYNC slot=",slot," seq=",last_seq)
    test_reported = true
    if test_mode == "client1":
     get_tree().quit(0)
  if test_time > 13.0:
   get_tree().quit(0 if test_reported else 4)
