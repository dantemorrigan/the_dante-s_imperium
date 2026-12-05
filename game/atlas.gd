extends Node2D

const Sim = preload("res://game/sim.gd")
const Battlefield = preload("res://game/battlefield.gd")
const INK := Color("#d6e8f4")
const DIM := Color("#86a4b8")
const PANEL := Color("#0c1723")
const EDGE := Color("#284052")
var game
var field3d
var fog3d
var mini_vis := PackedByteArray()
var board := Rect2()
var hud := Rect2()
var play_frame := Rect2()
var command_area := Rect2()
var mini_area := Rect2()
var preview_area := Rect2()
var top_bar := Rect2()
var tools_area := Rect2()
var step_size := Vector2(25,25)
var base_step := Vector2(25,25)
var hud_canvas: Node2D
var strong_font: Font
var unit_art: Dictionary = {}
var mini_texture: ImageTexture
var mini_owners := PackedInt32Array()
var mini_map_id := ""
const EFFECT := Color("#e6bc76")
const CARDS := {
 "market":["Торговля","Доход кредитов"],
 "factory":["Завод","Производство сплава"],
 "barracks":["Казарма","Точка набора пехоты"],
 "rig":["Топливный","Производство топлива"],
 "wall":["Стена","Защита рубежа"],
 "hangar":["Аэродром","База для авиации"],
 "armor":["Броня","Захватывает клетки"],
 "air":["Авиация","Поддержка с воздуха"],
 "pulse":["Ядр. удар","Удар по области"],
 "aa":["ПВО","Защита от авиации"],
 "mg":["Пулемёт","Защита от наземных отрядов"],
 "infantry":["Пехота","Набор: город, штаб или казарма"],
 "grenadier":["Гранатомёт","Набор: город, штаб или казарма"],
 "silo":["Ядр. центр","Запуск требует полного здоровья"],
}

var tile := 25.0
var font: Font
var positions: Dictionary = {}
var clip: Control
var map_canvas: Node2D
var paint: CanvasItem
var zoom := 1.0
var map_shift := Vector2.ZERO
var origin := Vector2.ZERO
var fit := 25.0
var drag_end := Vector2.ZERO
const TOOLS := ["Все","Рамка","+","−","Меню"]
const BUILDING_PATHS := {
 "capital":"res://game/assets/field/command_center_icon.png",
 "factory":"res://game/assets/field/industrial_factory_icon.png",
 "hangar":"res://game/assets/field/industrial_hangar_icon.png",
 "market":"res://game/assets/field/container_icon.png",
 "rig":"res://game/assets/field/fuel_tank_icon.png",
 "wall":"res://game/assets/field/barrier_icon.png",
 "silo":"res://game/assets/field/strategic_center_icon.png",
 "barracks":"res://game/assets/field/infantry_barracks_icon.png"
}
var models: Dictionary = {}

func _ready() -> void:
 font = game.ui_font
 strong_font = game.ui_bold
 for kind in ["armor","air","helicopter"]:
  var path: String = "res://game/assets/units/"+kind+".png"
  if ResourceLoader.exists(path):
   unit_art[kind] = load(path)
 for kind in BUILDING_PATHS:
  if not ResourceLoader.exists(BUILDING_PATHS[kind],"Texture2D"):
   continue
  var tex := ResourceLoader.load(BUILDING_PATHS[kind],"Texture2D")
  if tex is Texture2D:
   models[kind] = tex
 field3d = Battlefield.new()
 add_child(field3d)
 field3d.setup(self)
 if ResourceLoader.exists("res://game/fog_3d.gd"):
  fog3d = load("res://game/fog_3d.gd").new()
  field3d.stage.add_child(fog3d)
 clip = Control.new()
 clip.clip_contents = true
 clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
 add_child(clip)
 map_canvas = Node2D.new()
 map_canvas.z_index = 1
 clip.add_child(map_canvas)
 map_canvas.draw.connect(draw_map_inside)
 hud_canvas = Node2D.new()
 hud_canvas.z_index = 2
 add_child(hud_canvas)
 hud_canvas.draw.connect(draw_interface)

func layout() -> void:
 var v := get_viewport_rect().size
 board = Rect2(Vector2.ZERO,v)
 var margin := clampf(v.x*0.012,13,22)
 var safe := safe_insets(v)
 var dock_height := clampf(v.y*0.245,190,224)
 hud = Rect2(Vector2(margin+safe.x,v.y-dock_height-margin-safe.w),Vector2(v.x-2*margin-safe.x-safe.z,dock_height))
 var mini_w := clampf(hud.size.x*0.15,136,208)
 var preview_w := clampf(hud.size.x*0.19,200,270)
 var y := hud.position.y+50.0
 var panel_h := hud.size.y-63.0
 mini_area = Rect2(Vector2(hud.position.x+12,y),Vector2(mini_w,panel_h))
 preview_area = Rect2(Vector2(hud.end.x-preview_w-12,y),Vector2(preview_w,panel_h))
 command_area = Rect2(Vector2(mini_area.end.x+10,y),Vector2(preview_area.position.x-mini_area.end.x-20,panel_h))
 tools_area = Rect2(Vector2(hud.end.x-345,hud.position.y+7),Vector2(333,38))
 top_bar = Rect2(Vector2(margin+safe.x,margin+safe.y),Vector2(v.x-2*margin-safe.x-safe.z,52))
 var sky_gap := top_bar.end.y+12.0
 play_frame = Rect2(Vector2(12,sky_gap),Vector2(v.x-24,maxf(180,hud.position.y-sky_gap-12.0)))
 base_step = play_frame.size/Vector2(game.sim.width,game.sim.height)
 step_size = base_step*zoom
 tile = minf(step_size.x,step_size.y)
 limit_pan()
 clip.position = board.position
 clip.size = board.size
 map_canvas.position = -board.position
 update_camera()

func safe_insets(v: Vector2) -> Vector4:
 if not OS.has_feature("mobile"):
  return Vector4.ZERO
 var size := Vector2(DisplayServer.window_get_size())
 var safe := Rect2(DisplayServer.get_display_safe_area())
 if size.x < 1 or size.y < 1 or safe.size.x < 1 or safe.size.y < 1:
  return Vector4.ZERO
 var ratio := v/size
 return Vector4(clampf(safe.position.x*ratio.x,0,68),clampf(safe.position.y*ratio.y,0,45),clampf((size.x-safe.end.x)*ratio.x,0,68),clampf((size.y-safe.end.y)*ratio.y,0,45))

func limit_pan() -> void:
 var span := Vector2(game.sim.width,game.sim.height)*step_size
 var limits := ((span-play_frame.size)*0.5).max(Vector2.ZERO)
 if game.mac_trackpad:
  limits += Vector2(56,44)
 map_shift = map_shift.clamp(-limits,limits)
 origin = play_frame.get_center()-span/2.0+map_shift

func update_camera() -> void:
 if is_instance_valid(field3d):
  field3d.frame_camera(game.sim,board.size,play_frame,zoom,map_shift)

func rotate_map(direction: int) -> void:
 rotate_map_smooth(direction*PI/12)

func rotate_map_smooth(angle: float) -> void:
 if is_instance_valid(field3d) and field3d.active:
  field3d.rotate_by(angle)
  update_camera()

func pan(by: Vector2) -> void:
 if field3d.active:
  field3d.pan_screen(by)
 else:
  map_shift += by
  limit_pan()
 update_camera()

func reset_camera() -> void:
 zoom = 1.0
 map_shift = Vector2.ZERO
 if is_instance_valid(field3d) and field3d.has_method("reset_camera"):
  field3d.reset_camera()
 layout()

func focus_start(slot: int) -> void:
 var caps: Array = game.sim.capitals
 if slot < 0 or slot >= caps.size():
  return
 var base := Vector2(caps[slot])+Vector2.ONE*0.5
 if field3d.has_method("focus_world"):
  field3d.focus_world(base,true)
 update_camera()

func change_zoom(factor: float, focus: Vector2) -> void:
 var pos := (focus-origin)/step_size
 zoom = clampf(zoom*factor,0.72,2.85)
 if field3d.active:
  field3d.zoom_about(zoom,focus)
 else:
  step_size = base_step*maxf(zoom,1)
  tile = minf(step_size.x,step_size.y)
  var center := play_frame.get_center()-Vector2(game.sim.width,game.sim.height)*step_size/2.0
  map_shift = focus-pos*step_size-center
  limit_pan()
 update_camera()

func world(p: Vector2) -> Vector2:
 if field3d.active:
  return field3d.project(p)
 return origin+p*step_size

func unit_point(u: Dictionary) -> Vector2:
 if field3d.active:
  return field3d.project_visual(field3d.pieces.visual_position(int(u.id),Vector2(u.p))+Vector3.UP*0.18)
 return world(u.p)

func cell(p: Vector2) -> Vector2i:
 if field3d.active:
  return Vector2i(field3d.ground(p).floor())
 return Vector2i(((p-origin)/step_size).floor())

func camera_cell() -> Vector2:
 if field3d.active:
  return field3d.ground(play_frame.get_center())
 return (play_frame.get_center()-origin)/step_size

func map_accept(p: Vector2) -> bool:
 return board.has_point(p) and p.y < hud.position.y and not top_bar.has_point(p)

func mini_rect() -> Rect2:
 return mini_area.grow(-8.0)

func mini_at(p: Vector2) -> bool:
 return mini_rect().has_point(p)

func jump_minimap(p: Vector2) -> void:
 if not mini_at(p):
  return
 var r := mini_rect()
 var sector := (p-r.position)/r.size*Vector2(game.sim.width,game.sim.height)
 if field3d.active:
  field3d.focus_world(sector,true)
  update_camera()
 else:
  if zoom <= 1.01:
   change_zoom(1.48,play_frame.get_center())
  map_shift = (Vector2(game.sim.width,game.sim.height)/2.0-sector)*step_size
  limit_pan()

func faction(i: int) -> Color:
 return Color("#8ba6b7") if i < 0 else game.SHADE[i]

func line_text(at: Vector2, value: String, size: int = 15, col: Color = INK) -> void:
 paint.draw_string(font,at,value,HORIZONTAL_ALIGNMENT_LEFT,-1,size,col)

func box(rect: Rect2, fill: Color, outline: Color = EDGE) -> void:
 paint.draw_rect(rect,fill)
 paint.draw_rect(rect,outline,false,1)

func _draw() -> void:
 if game == null or font == null:
  return
 paint = self
 field3d.set_active(game.running)
 layout()
 if game.running:
  if field3d.active:
   field3d.pieces.set_selected(game.selected)
  field3d.sync(game.view,game.sim,get_process_delta_time())
  if is_instance_valid(fog3d):
   fog3d.sync(game.view,game.sim)
 elif is_instance_valid(fog3d):
  fog3d.sync({},game.sim)
 map_canvas.queue_redraw()
 var v := get_viewport_rect().size
 paint.draw_rect(Rect2(Vector2.ZERO,v),Color("#07101b"))
 for y in range(0,int(v.y),5):
  paint.draw_line(Vector2(0,y),Vector2(v.x,y),Color(0.2,0.44,0.6,0.045))
 if not game.running:
  positions.clear()
  return
 hud_canvas.queue_redraw()

func draw_interface() -> void:
 if not game.running or game.loading:
  return
 paint = hud_canvas
 draw_top()
 draw_dock()
 if game.view.get("ended",false):
  var banner := Rect2(Vector2(board.get_center().x-230,hud.position.y-58),Vector2(460,47))
  var winner: int = int(game.view.get("winner_team",-1))
  var color := Color("#aabbbb") if winner<0 else faction(winner)
  plate(banner,Color("#172334"),color)
  var won: bool = winner>=0 and game.sim.team_for(game.slot)==winner
  var result := "НИЧЬЯ" if winner<0 else (("ПОБЕДА" if won else "ПОРАЖЕНИЕ")+"  /  "+team_label(winner))
  letter(banner.position+Vector2(17,31),result,24,color,true)

func draw_map_inside() -> void:
 if not is_instance_valid(clip):
  return
 paint = map_canvas
 if not game.running:
  background()
  return
 if game.loading:
  return
 if field3d.active:
  world_overlay()
 else:
  map_layer()
 if game.drag_from.x >= 0:
  var dest: Vector2 = drag_end if game.mobile else get_global_mouse_position()
  var sel := Rect2(game.drag_from,dest-game.drag_from).abs()
  paint.draw_rect(sel,Color(0.36,0.76,1,0.14))
  paint.draw_rect(sel,Color("#80d9ff"),false,1)
 var wall: Array[Vector2i] = game.wall_preview_cells()
 if not wall.is_empty():
  var balance: Array = game.view.budget[game.slot]
  var possible := mini(int(balance[0]/Sim.BUILD.wall[0]),int(balance[1]/Sim.BUILD.wall[1]))
  var blocked := false
  for p in wall:
   var existing: bool = game.view.build.any(func(b):return b.p==p and b.f==game.slot and b.kind=="wall")
   if existing and not blocked:
    draw_cell_outline(p,Color("#8cc9ec"),0.12)
    continue
   blocked = blocked or possible<=0 or not placement_valid(p,"wall")
   draw_cell_outline(p,Color("#ff8b79") if blocked else Color("#63e2ac"),0.16)
   possible-=1
  return
 var mouse := get_global_mouse_position()
 var pointer: Vector2 = game.touch_cursor if game.mobile else mouse
 if map_accept(pointer) and game.sim.inside(cell(pointer)):
  if field3d.active:
   var p := training_target(cell(pointer),pointer,game.action)
   var color := Color(0.82,0.93,0.98,0.58)
   var fill := 0.0
   if game.action != "":
    color = Color("#63e2ac") if placement_valid(p,game.action) else Color("#ff8b79")
    fill = 0.16
   draw_cell_outline(p,color,fill)
   return
  var at := world(Vector2(cell(pointer)))
  var ghost: Color = Color("#d0efff")
  if game.action != "":
   ghost = Color("#63e2ac") if placement_valid(cell(pointer),game.action) else Color("#ff8b79")
   paint.draw_rect(Rect2(at,step_size),Color(ghost,0.22))
   paint.draw_rect(Rect2(at,step_size).grow(-2),ghost,false,2.4)
   if game.action in models:
    draw_building(at+step_size/2.0,game.action,ghost,tile*0.75,0.64)
  elif not game.mobile:
   paint.draw_rect(Rect2(at,step_size).grow(-1),Color(ghost,0.45),false,1)
func draw_cell_outline(tile_at: Vector2i, color: Color, fill: float) -> void:
 if not field3d.active:
  var rect := Rect2(world(Vector2(tile_at)),step_size)
  if fill>0.0:
   paint.draw_rect(rect,Color(color,fill))
  paint.draw_rect(rect,color,false,2)
  return
 var outline: PackedVector2Array = field3d.ground_outline(tile_at)
 if outline.size()!=4:
  return
 var max_side := get_viewport_rect().size.length()*.34
 for i in range(4):
  if not outline[i].is_finite() or outline[i].distance_to(outline[(i+1)%4])>max_side:
   return
 if fill>0.0:
  paint.draw_colored_polygon(outline,Color(color,fill))
 outline.append(outline[0])
 paint.draw_polyline(outline,color,2.1,true)

func background() -> void:
 var seconds: float = 0.0 if game.reduced_motion else float(Time.get_ticks_msec())/1000.0
 var field := board
 var shades := [Color("#396c86"),Color("#825268"),Color("#88754e"),Color("#3e7e74")]
 var step: Vector2 = field.size / Vector2(game.sim.width,game.sim.height)
 for y in range(game.sim.height):
  for x in range(game.sim.width):
   var p := Vector2i(x,y)
   var t: int = game.sim.terrain[game.sim.idx(p)]
   var b := Rect2(field.position+Vector2(x,y)*step,step-Vector2.ONE)
   var c := Color("#11243a").lightened(float((x*13+y*31)%12)*0.004)
   if t == 2:
    c = Color("#0d1d30")
   var f: int = (0 if x < game.sim.width/2.0 else 1)+(0 if y < game.sim.height/2.0 else 2)
   var band := float((x*23+y*13)%7)*0.019
   if x < game.sim.width*0.28 or x > game.sim.width*0.72:
    c = c.lerp(shades[f],0.2+band)
   paint.draw_rect(b,c)
   if game.quality > 0 and (x+y)%11 == 0:
    paint.draw_arc(b.get_center(),step.x*1.35,0,TAU,24,Color(0.3,0.55,0.78,0.13),1,true)
 for i in range(game.sim.capitals.size()):
  var loc: Vector2i = game.sim.capitals[i]
  var at := field.position+(Vector2(loc)+Vector2.ONE*0.5)*step
  var r := 22.0+fposmod(seconds*19+i*12,39.0)
  paint.draw_arc(at,r,0,TAU,30,Color(shades[i],0.44),1.2,true)
  paint.draw_circle(at,3.8,shades[i].lightened(0.36))
  line_text(at+Vector2(10,-10),game.sim.city_names[game.sim.sites.find(loc)].to_upper(),13,shades[i].lightened(0.34))
 if not game.reduced_motion:
  var y := field.position.y+fposmod(seconds*42,field.size.y)
  for i in range(12):
   var at := y-i*2.0
   paint.draw_line(Vector2(field.position.x,at),Vector2(field.end.x,at),Color(0.35,0.72,0.92,0.16*(1.0-float(i)/12.0)),1.0)

func map_layer() -> void:
 var s: Dictionary = game.view
 paint.draw_rect(board,Color("#111c23"))

 for y in range(game.sim.height):
  for x in range(game.sim.width):
   var p := Vector2i(x,y)
   var k: int = game.sim.idx(p)
   var t: int = game.sim.terrain[k]
   var f: int = s.owner[k]
   var at := world(Vector2(p))
   if not board.grow(2).intersects(Rect2(at,step_size)):
    continue
   var c := Color("#33413b") if t == 0 else (Color("#34473e") if t == 1 else Color("#142e42"))
   var grit := float((x*13+y*29+x*y*3)%17)*0.0026
   paint.draw_rect(Rect2(at,step_size),c.lightened(grit).lerp(faction(f),0.17 if f >= 0 else 0.0))
   paint.draw_rect(Rect2(at,step_size),Color(0.59,0.74,0.72,0.065),false,1)
   if t == 1 and game.quality > 0:
    var offset := float((x*23+y*19)%7)*0.04
    for j in range(3):
     var pos := at+step_size*Vector2(0.22+0.22*j,0.58-offset+0.06*(j%2))
     poly([pos+Vector2(-4,4),pos+Vector2(0,-6),pos+Vector2(4,4)],Color("#456254"))
   elif t == 2:
    paint.draw_line(at+step_size*Vector2(0.2,0.47),at+step_size*Vector2(0.7,0.47),Color("#224057"))
   if f < 0:
    continue
   for d in [Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT]:
    var n: Vector2i = p+d
    if game.sim.inside(n) and s.owner[game.sim.idx(n)] == f:
     continue
    var u := Vector2(d)
    var tangent := u.orthogonal()
    var mid := at + step_size*0.5 + u*(step_size/2.0-Vector2.ONE*1.6)
    var edge_length := step_size.y if d.x != 0 else step_size.x
    paint.draw_line(mid-tangent*edge_length/2.0,mid+tangent*edge_length/2.0,Color(faction(f),0.15),5.5,true)
    paint.draw_line(mid-tangent*edge_length/2.0,mid+tangent*edge_length/2.0,Color(faction(f),0.78),1.5,true)
 for road in game.sim.roads:
  paint.draw_dashed_line(world(Vector2(game.sim.sites[road[0]])+Vector2.ONE*0.5),world(Vector2(game.sim.sites[road[1]])+Vector2.ONE*0.5),Color(0.72,0.81,0.76,0.24),1.0,4.0)
 for i in range(s.sites.size()):
  var city: Dictionary = s.sites[i]
  var at := world(Vector2(city.p)+Vector2.ONE*0.5)
  var c := faction(city.f)
  var capital: bool = city.get("is_capital",city.p in game.sim.capitals)
  paint.draw_circle(at,tile*(0.78 if capital else 0.50),Color(c,0.14))
  paint.draw_arc(at,tile*(0.72 if capital else 0.46),0,TAU,30,Color(c,0.65),1.6,true)
  tower(at,"capital" if capital else "city",c,tile*(0.85 if capital else 0.61))
  if city.prog > 0.0:
   paint.draw_arc(at,tile*0.83,-PI/2,-PI/2+TAU*(city.prog/(5.0 if capital else 2.5)),24,faction(city.claim),3,true)
  var city_name: String = game.sim.city_names[i]
  var size := 18 if capital else 15
  var width := strong_font.get_string_size(city_name,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
  var label_offset := tile*(-1.90 if capital else 0.62)
  var sign := Rect2(at+Vector2(-width/2-9,label_offset),Vector2(width+18,size+9))
  plate(sign,Color(0.034,0.059,0.081,0.95),Color(c,0.67))
  if capital:
   paint.draw_rect(Rect2(sign.position,Vector2(3,sign.size.y)),c)
  letter(sign.position+Vector2(9,size+1),city_name,size,INK,true)
 for b in s.build:
  var at := world(Vector2(b.p)+Vector2.ONE*0.5)
  if b.kind in models:
   draw_building(at,b.kind,faction(b.f),tile*0.75,maxf(0.35,b.ready))
  else:
   tower(at,b.kind,faction(b.f),tile*0.75)
  if b.ready < 1:
   paint.draw_line(at+Vector2(-9,8),at+Vector2(-9+18*b.ready,8),Color("#ffd489"),2)
 var new_positions := {}
 for u in s.units:
  var target: Vector2 = u.p
  var old: Vector2 = positions.get(u.id,target)
  var blend: float = minf(1.0,get_process_delta_time()*16.0)
  var at := target if old.distance_to(target)>3 else old.lerp(target,blend)
  new_positions[u.id] = at
  unit(world(at),u)
 positions = new_positions
 for fx in s.fx:
  var a := world(fx.a)
  var b := world(fx.b)
  var ttl: float = fx.life
  match fx.kind:
   "boom","pulse","capture":
    var limit := 1.5 if fx.kind == "pulse" else (0.9 if fx.kind == "capture" else 0.75)
    var radius := tile*(0.18+(1.0-ttl/limit)*(2.6 if fx.kind == "pulse" else 1.1))
    var col := Color("#a3eaff") if fx.kind == "pulse" else (faction(fx.f) if fx.kind == "capture" else Color("#ffb04e"))
    paint.draw_circle(a,maxf(1,radius),Color(col,ttl*0.18))
    paint.draw_arc(a,maxf(1,radius),0,TAU,28,Color(col,minf(1,ttl)),2.3,true)
    if fx.kind == "boom":
     for j in range(6):
      var d := Vector2.from_angle(j*TAU/6.0+ttl*0.8)
      paint.draw_line(a+d*radius*0.63,a+d*radius,Color(col,ttl),2,true)
   _:
    var col := Color("#9aeaff") if fx.kind == "air" else Color("#ffc66b")
    paint.draw_line(a,b,Color(col,ttl*1.5),3.0,true)
    paint.draw_circle(b,2+ttl*13,Color(col,ttl*2.7))

func world_overlay() -> void:
 var s: Dictionary = game.view
 if game.action=="pulse" and ultimate_ready():
  var mouse := get_global_mouse_position()
  var aim := cell(mouse)
  if map_accept(mouse) and game.sim.inside(aim):
   var p := Vector2(aim)+Vector2(.5,.5)
   var vertices := PackedVector2Array()
   for i in range(65):
    vertices.append(field3d.project(p+Vector2.from_angle(float(i)*TAU/64.0)*Sim.ULTIMATE_RADIUS))
   paint.draw_polyline(vertices,Color(1.0,.62,.40,.77),2.0,true)
 for u in s.units:
  if u.hp < Sim.TROOP[u.kind][3]:
   var at: Vector2 = field3d.project_visual(field3d.pieces.visual_position(int(u.id),Vector2(u.p))+Vector3.UP*0.55)
   paint.draw_rect(Rect2(at+Vector2(-13,-12),Vector2(26,3)),Color("#111b24"))
   paint.draw_rect(Rect2(at+Vector2(-13,-12),Vector2(26*u.hp/Sim.TROOP[u.kind][3],3)),faction(u.f))
 for fx in s.fx:
  if fx.kind in ["air_strike","nuke","nuke_warning"]:
   continue
  var a: Vector2 = field3d.project(fx.a,0.42 if fx.kind != "air" else 1.5)
  var b: Vector2 = field3d.project(fx.b,0.35)
  var life: float = fx.life
  if fx.kind in ["armor","air","aa","mg","infantry","grenadier"]:
   paint.draw_line(a,b,Color(1.0,0.78,0.43,clampf(life*3,0,1)),2.1,true)
   paint.draw_circle(b,3+life*11,Color(1.0,0.62,0.26,clampf(life*3,0,1)))
  else:
   var span := 1.5 if fx.kind == "pulse" else (0.9 if fx.kind == "capture" else 0.75)
   var color := Color("#90d9ff") if fx.kind == "pulse" else (faction(fx.f) if fx.kind == "capture" else Color("#ffbb68"))
   var r := tile*(0.14+(1.0-life/span)*(2.38 if fx.kind == "pulse" else 0.97))
   paint.draw_circle(b,maxf(r,2),Color(color,life*0.19))
   paint.draw_arc(b,maxf(r,2),0,TAU,25,Color(color,clampf(life,0,1)),2,true)
 for c in s.build:
  var p := Vector2(c.p)+Vector2.ONE*0.5
  var at: Vector2 = field3d.project(p,0.55)
  var hp := clampf(float(c.hp)/float(Sim.BUILD[c.kind][3]),0.0,1.0)
  var progress: float = float(c.get("claim_progress",0.0))
  if c.ready < 1.0 or hp<.999 or progress>0.0:
   paint.draw_rect(Rect2(at+Vector2(-13,-12),Vector2(26,3)),Color("#111b24"))
   paint.draw_rect(Rect2(at+Vector2(-13,-12),Vector2(26*(float(c.ready) if c.ready<1.0 else hp),3)),EFFECT if c.ready<1.0 else faction(c.f))
  if progress>0.0:
   var base: Vector2 = field3d.project(p)
   paint.draw_arc(base,18.0,-PI/2,-PI/2+TAU*minf(1.0,progress/4.2),24,faction(int(c.get("claim_f",-1))),3,true)
 for i in range(s.sites.size()):
  var city: Dictionary = s.sites[i]
  var p := Vector2(city.p)+Vector2.ONE*0.5
  var cap: bool = city.get("is_capital",false)
  if city.get("destroyed",false) or visibility_at(city.p)==0:
   continue
  var rgb := faction(city.f)
  var base: Vector2 = field3d.project(p)
  if city.prog > 0.0 and not cap:
   paint.draw_arc(base,19.5,-PI/2,-PI/2+TAU*(city.prog/float(city.get("capture_seconds",2.5))),24,faction(city.claim),3,true)
  var at: Vector2 = field3d.project(p,1.53 if cap else 0.87)
  if not map_accept(at):
   continue
  var capital_slot: int = game.sim.capitals.find(city.p)
  var city_name: String = game.capital_name(capital_slot) if cap and capital_slot >= 0 else game.sim.city_names[i]
  var sz := 18 if cap else 14
  var width := strong_font.get_string_size(city_name,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x
  var plaque := Rect2(at+Vector2(-width/2-9,-14),Vector2(width+18,sz+7))
  plate(plaque,Color(0.032,0.057,0.081,0.94),Color(rgb,0.78))
  if cap:
   paint.draw_rect(Rect2(plaque.position,Vector2(3,plaque.size.y)),rgb)
   var fraction := clampf(float(city.get("hp",Sim.HQ_HP))/Sim.HQ_HP,0.0,1.0)
   if fraction<.999 and visibility_at(city.p)==2:
    var health_at := plaque.position+Vector2(1,plaque.size.y+3)
    paint.draw_rect(Rect2(health_at,Vector2(plaque.size.x-2,3)),Color("#111b24"))
    paint.draw_rect(Rect2(health_at,Vector2((plaque.size.x-2)*fraction,3)),rgb)
  letter(plaque.position+Vector2(9,sz),city_name,sz,INK,true)

 for node in s.get("resource_sites",[]):
  if visibility_at(node.p) == 0:
   continue
  var at: Vector2 = field3d.project(Vector2(node.p)+Vector2.ONE*0.5,0.8)
  if not map_accept(at):
   continue
  var color := resource_color(node.kind)
  var label: String = resource_name(node.kind)
  var remaining := ceili(float(node.get("unlock_at",0))-s.time)
  if remaining > 0:
   label += "  %d с" % remaining
  var width := strong_font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x
  var tab := Rect2(at+Vector2(-width/2-9,-16),Vector2(width+18,24))
  plate(tab,Color(0.055,0.085,0.105,0.94),color)
  letter(tab.position+Vector2(9,17),label,15,color,true)

func visibility_at(p: Vector2i) -> int:
 if not game.sim.inside(p):
  return 0
 var mask: PackedByteArray = game.view.get("visibility",PackedByteArray())
 return 2 if mask.is_empty() else mask[game.sim.idx(p)]

func resource_color(kind: String) -> Color:
 return Color("#e8bf70") if kind == "credits" else (Color("#96d2ed") if kind == "alloy" else Color("#81df9d"))

func resource_name(kind: String) -> String:
 return "Кредиты" if kind == "credits" else ("Сплав" if kind == "alloy" else "Топливо")

func poly(points: Array, col: Color) -> void:
 paint.draw_colored_polygon(PackedVector2Array(points),col)

func draw_building(at: Vector2, kind: String, col: Color, scale: float, opacity: float) -> void:
 var art: Texture2D = models[kind]
 var wh := art.get_size()
 var width := scale * (2.12 if kind == "capital" else 1.64)
 var height := width*wh.y/maxf(1,wh.x)
 var max_h := scale*(2.12 if kind == "capital" else 1.64)
 if height > max_h:
  width *= max_h/height
  height = max_h
 var shadow_col := Color(0.019,0.038,0.065,0.56*opacity)
 paint.draw_circle(at+Vector2(0,scale*0.12),width*0.30,shadow_col)
 var color := Color.WHITE.lerp(col.lightened(0.31),0.18)
 color.a = opacity
 paint.draw_texture_rect(art,Rect2(at+Vector2(-width/2,-height*0.723),Vector2(width,height)),false,color)
 paint.draw_line(at+Vector2(-scale*0.31,scale*0.32),at+Vector2(scale*0.31,scale*0.32),Color(col,0.7*opacity),1.6,true)

func tower(at: Vector2, kind: String, col: Color, scale: float) -> void:
 if kind in models:
  draw_building(at,kind,col,scale,1.0)
  return
 if kind == "capital":
  kind = "city"
 if kind == "wall":
  var r := Rect2(at+Vector2(-0.63,-0.28)*scale,Vector2(1.26,0.57)*scale)
  box(r,Color("#324759"),col.darkened(0.21))
  for j in range(4):
   paint.draw_rect(Rect2(r.position+Vector2(j*0.31,-0.11)*scale,Vector2(0.20,0.15)*scale),col.darkened(0.22))
  return
 var delta := -0.5
 if kind == "city":
  delta = -0.95
 elif kind == "hangar":
  delta = -0.23
 var down := Vector2(0,0.4)*scale
 var shift := Vector2(0,delta)*scale
 var left := at+Vector2(-0.58,0)*scale
 var front := at+Vector2(0,0.21)*scale
 var right := at+Vector2(0.58,0)*scale
 var back := at+Vector2(0,-0.21)*scale
 poly([left+down,front+down,right+down,back+down],Color(0,0.02,0.03,0.64))
 poly([left,front,front+shift,left+shift],col.darkened(0.58))
 poly([right,front,front+shift,right+shift],col.darkened(0.36))
 poly([left+shift,front+shift,right+shift,back+shift],col.lightened(0.33))
 for j in range(3):
  var w := front.lerp(right,(j+1)/4.0)+shift*0.46
  paint.draw_circle(w,1.15,Color("#eaf5d6"))
 match kind:
  "market":
   paint.draw_line(back+shift+Vector2(0,-scale*.25),back+shift,col,2)
  "factory":
   for j in range(2):
    paint.draw_rect(Rect2(back+shift+Vector2(-0.3+j*0.3,-0.27)*scale,Vector2(0.16,0.30)*scale),col.darkened(0.15))
  "rig":
   paint.draw_circle(back+shift,scale*0.18,Color("#efc485"))
  "hangar":
   paint.draw_dashed_line(left+shift,right+shift,Color("#dce7ea"),1,3)
  "city":
   paint.draw_line(back+shift,back+shift+Vector2(0,-scale*.43),col,1.4)
   paint.draw_circle(back+shift+Vector2(0,-scale*.43),2,Color("#faf1bc"))

func unit(at: Vector2, u: Dictionary) -> void:
 var c := faction(u.f)
 var k := tile*0.34
 if u.id in game.selected:
  paint.draw_arc(at,k*1.4,0,TAU,24,Color("#e5f7ff"),1.5,true)
 if u.kind in unit_art:
  var art: Texture2D = unit_art[u.kind]
  var width := k*(5.2 if u.kind == "air" else 4.9)
  var center := Vector2(at.x,at.y+(1.0 if u.kind == "air" else 0.0))
  paint.draw_texture_rect(art,Rect2(center+Vector2(-width/2,-width*0.58),Vector2.ONE*width),false,Color.WHITE.lerp(c,0.34))
  paint.draw_line(center+Vector2(-k*.67, k*.65),center+Vector2(k*.67,k*.65),c,2,true)
 elif u.kind == "air":
  paint.draw_circle(at+Vector2(2,k*.69),k*.63,Color(0.02,0.04,0.1,0.65))
  poly([at+Vector2(k,0),at+Vector2(-k*.64,-k*.68),at+Vector2(-k*.24,0),at+Vector2(-k*.64,k*.68)],c.lightened(0.16))
 else:
  box(Rect2(at+Vector2(-k,-k*.58),Vector2(k*2,k*1.16)),Color("#111725"),c.darkened(0.3))
  paint.draw_rect(Rect2(at+Vector2(-k*.7,-k*.37),Vector2(k*1.4,k*.74)),c.darkened(0.22))
  paint.draw_line(at,at+Vector2(k*.83,-k*.29),c.lightened(0.36),2.6,true)
 if u.hp < Sim.TROOP[u.kind][3]:
  paint.draw_line(at+Vector2(-k,-k),at+Vector2(k,-k),Color("#111725"),2)
  paint.draw_line(at+Vector2(-k,-k),at+Vector2(-k+2*k*u.hp/Sim.TROOP[u.kind][3],-k),c,2)

func letter(at: Vector2, value: String, size: int = 16, col: Color = INK, bold: bool = false, max_width: float = -1) -> void:
 paint.draw_string(strong_font if bold else font,at,value,HORIZONTAL_ALIGNMENT_LEFT,max_width,size,col)

func plate(r: Rect2, fill: Color, rim: Color = EDGE) -> void:
 paint.draw_rect(r,fill)
 paint.draw_rect(r,rim,false,1)
 paint.draw_line(r.position+Vector2(1,1),Vector2(r.end.x-1,r.position.y+1),Color(rim.lightened(0.23),0.66),1.0)
 paint.draw_line(Vector2(r.position.x,r.end.y-1),r.end-Vector2.ONE,Color("#070e16"),2.0)

func group_rect(i: int) -> Rect2:
 return Rect2(Vector2(command_area.position.x+i*110,hud.position.y+7),Vector2(104,38))

func group_at(p: Vector2) -> int:
 for i in range(2):
  if group_rect(i).has_point(p):
   return i
 return -1

func button_rect(i: int) -> Rect2:
 var group: Array = game.HUD_GROUPS[game.hud_group]
 var position: int = group.find(i)
 if position < 0:
  return Rect2()
 var gap := 5.0
 var span := (command_area.size.x-gap*(group.size()-1))/group.size()
 return Rect2(command_area.position+Vector2(position*(span+gap),0),Vector2(span,command_area.size.y))

func button_at(p: Vector2) -> int:
 if not game.selected_producer_data().is_empty():
  return -1
 for i in game.HUD_GROUPS[game.hud_group]:
  if button_rect(i).has_point(p):
   return i
 return -1

func production_card_rect(index: int, count: int) -> Rect2:
 var width := clampf((command_area.size.x-148.0-float(count)*6.0)/maxi(1,count),74.0,138.0)
 return Rect2(command_area.position+Vector2(index*(width+6.0),0),Vector2(width,command_area.size.y))

func production_kind_at(m: Vector2) -> String:
 var producer: Dictionary = game.selected_producer_data()
 if producer.is_empty():
  return ""
 var types: Array = game.PRODUCER_UNITS.get(producer.kind,[])
 for j in range(types.size()):
  if production_card_rect(j,types.size()).has_point(m):
   return str(types[j])
 return ""

func tool_rect(i: int) -> Rect2:
 var span := tools_area.size.x/5.0
 return Rect2(tools_area.position+Vector2(i*span,0),Vector2(span-5,tools_area.size.y))

func touch_tool(p: Vector2) -> int:
 for i in range(TOOLS.size()):
  if tool_rect(i).has_point(p):
   return i
 return -1

func cost_of(kind: String) -> Array:
 return Sim.BUILD.get(kind,Sim.TROOP.get(kind,Sim.ULTIMATE_COST))

func affordable(kind: String) -> bool:
 var budget: Array = game.view.budget[game.slot]
 var cost := cost_of(kind)
 return budget[0] >= cost[0] and budget[1] >= cost[1] and budget[2] >= cost[2]

func ultimate_ready() -> bool:
 var faction_id: int = game.slot
 if faction_id<0 or not game.view.has("pulse") or not affordable("pulse"):
  return false
 var state: Dictionary = game.view
 return state.pulse[faction_id]<=0.0 and not state.get("ultimates",[]).any(func(e):return e.f==faction_id) and state.get("build",[]).any(func(b):return b.f==faction_id and b.kind=="silo" and b.ready>=1.0 and b.hp>=Sim.BUILD.silo[3])

func training_target(p: Vector2i, screen: Vector2, kind: String) -> Vector2i:
 if kind not in ["infantry","grenadier","armor","air"] or placement_valid(p,kind) or not field3d.active:
  return p
 var nearest := p
 var distance := 32.0
 for b in game.view.sites+game.view.build:
  if b.f!=game.slot or not placement_valid(b.p,kind):
   continue
  var q: Vector2 = field3d.project(Vector2(b.p)+Vector2(.5,.5),.40)
  if q.distance_to(screen)<distance:
   distance=q.distance_to(screen)
   nearest=b.p
 return nearest

func placement_valid(p: Vector2i, kind: String) -> bool:
 if not game.sim.inside(p) or not affordable(kind):
  return false
 if kind == "pulse":
  return ultimate_ready()
 var slot: int = game.slot
 if kind=="silo" and game.view.build.any(func(b):return b.kind=="silo" and b.f==slot):
  return false
 if Sim.TROOP.has(kind):
  return false # Recruitment is contextual, never a placement card.
 return game.view.owner[game.sim.idx(p)] == slot and game.sim.terrain[game.sim.idx(p)] != 2 and p not in game.sim.sites and not game.view.get("resource_sites",[]).any(func(n): return n.p == p) and not game.view.build.any(func(b): return b.p == p)

func team_label(f: int) -> String:
 if game.sim.map_id == "classic":
  return game.faction_name(f)
 var team: int = game.sim.team_for(f)
 return "КОМАНДА "+("АЛЬФА" if team == 0 else "БРАВО")

func draw_top() -> void:
 var s: Dictionary = game.view
 var f: int = game.slot
 var r := top_bar
 var left_width := clampf(r.size.x*.21,130.0,212.0)
 var right_width := clampf(r.size.x*.25,160.0,260.0)
 var base := Color("#121e28")
 var muted := Color("#293946")
 plate(r,base,muted)
 var x := r.position.x
 var y := r.position.y
 paint.draw_rect(Rect2(Vector2(x,y),Vector2(3,r.size.y)),faction(f))
 var elapsed := int(s.time)
 letter(Vector2(x+13,y+20),game.faction_name(f).to_upper(),17,INK,true,left_width-22)
 letter(Vector2(x+13,y+39),"%02d:%02d  ·  %s" % [elapsed/60,elapsed%60,"СОЛО" if game.offline else "СЕТЬ"],13,DIM,false,left_width-22)
 var resource_width := (r.size.x-left_width-right_width)/3.0
 var bank: Array = s.budget[f]
 var labels := ["КРЕДИТЫ","СПЛАВ","ТОПЛИВО"]
 var colors := [Color("#edc584"),Color("#96d2ed"),Color("#9de0a5")]
 for i in range(3):
  var at := x+left_width+resource_width*i
  paint.draw_line(Vector2(at,y+7),Vector2(at,y+r.size.y-7),muted,1.0)
  letter(Vector2(at+12,y+17),labels[i],11,DIM,true,resource_width-18)
  letter(Vector2(at+12,y+41),str(int(bank[i])),22,colors[i],true,resource_width-18)
 var ours: int = game.sim.team_for(f)
 var remaining := 0
 for i in range(s.get("base_counts",[]).size()):
  if i!=ours:
   remaining+=int(s.base_counts[i])
 var edge := r.end.x-right_width
 paint.draw_line(Vector2(edge,y+7),Vector2(edge,y+r.size.y-7),muted,1.0)
 letter(Vector2(edge+12,y+20),"УНИЧТОЖИТЬ ШТАБЫ",14,EFFECT,true,right_width-20)
 letter(Vector2(edge+12,y+39),"Вражеских осталось: %d" % remaining,13,DIM,false,right_width-20)

func refresh_minimap() -> void:
 var owners: PackedInt32Array = game.view.owner
 var mask: PackedByteArray = game.view.get("visibility",PackedByteArray())
 if mini_texture != null and mini_map_id == game.sim.map_id and mini_owners == owners and mini_vis == mask:
  return
 mini_map_id = game.sim.map_id
 mini_owners = owners.duplicate()
 mini_vis = mask.duplicate()
 var w: int = game.sim.width
 var h: int = game.sim.height
 var rgb := PackedByteArray()
 rgb.resize(w*h*3)
 for i in range(owners.size()):
  var side := owners[i]
  var land: Color = Color("#152f42") if game.sim.terrain[i] == 2 else Color("#30443e")
  var c := land.lerp(faction(side),0.63) if side >= 0 else land
  if not mask.is_empty():
   c = c.darkened(0.78 if mask[i] == 0 else (0.50 if mask[i] == 1 else 0.0))
  rgb[i*3] = int(c.r*255)
  rgb[i*3+1] = int(c.g*255)
  rgb[i*3+2] = int(c.b*255)
 var pixels := Image.create_from_data(w,h,false,Image.FORMAT_RGB8,rgb)
 pixels.resize(w*4,h*4,Image.INTERPOLATE_NEAREST)
 if mini_texture == null or mini_texture.get_width() != w*4 or mini_texture.get_height() != h*4:
  mini_texture = ImageTexture.create_from_image(pixels)
 else:
  mini_texture.update(pixels)

func draw_minimap() -> void:
 plate(mini_area,Color("#101b27"))
 var r := mini_rect()
 refresh_minimap()
 paint.draw_texture_rect(mini_texture,r,false)
 var size := Vector2(game.sim.width,game.sim.height)
 for c in game.view.sites:
  if visibility_at(c.p) == 0:
   continue
  var at := r.position+(Vector2(c.p)+Vector2(0.5,0.5))/size*r.size
  paint.draw_circle(at,3.8 if c.get("is_capital",false) else 2.4,Color("#0a1219"))
  paint.draw_circle(at,2.5 if c.get("is_capital",false) else 1.4,faction(c.f).lightened(0.55))
 for node in game.view.get("resource_sites",[]):
  if visibility_at(node.p) == 0:
   continue
  var at := r.position+(Vector2(node.p)+Vector2.ONE*0.5)/size*r.size
  paint.draw_rect(Rect2(at-Vector2(2.4,2.4),Vector2(4.8,4.8)),resource_color(node.kind))
 for u in game.view.units:
  var at := r.position+Vector2(u.p)/size*r.size
  paint.draw_circle(at,1.3,faction(u.f).lightened(0.30))
 if field3d.active:
  var cam_poly := PackedVector2Array()
  for p in [play_frame.position,Vector2(play_frame.end.x,play_frame.position.y),play_frame.end,Vector2(play_frame.position.x,play_frame.end.y),play_frame.position]:
   var uv: Vector2 = field3d.ground(p)/size
   cam_poly.append(r.position+uv.clamp(Vector2.ZERO,Vector2.ONE)*r.size)
  paint.draw_polyline(cam_poly,Color("#d3f0f8"),1.35,true)
 else:
  var camera := Rect2(r.position+(play_frame.position-origin)/step_size/size*r.size,play_frame.size/step_size/size*r.size)
  paint.draw_rect(camera.intersection(r).grow(-1),Color("#d3f0f8"),false,1.4)

func draw_dock() -> void:
 paint.draw_rect(hud.grow(3),Color(0.026,0.041,0.055,0.84))
 paint.draw_rect(hud,Color("#131f29"))
 paint.draw_line(hud.position,Vector2(hud.end.x,hud.position.y),Color("#49606d"),1.0)
 letter(hud.position+Vector2(14,32),"МИНИ-КАРТА",15,Color("#a8bbc6"),true)
 var producer: Dictionary = game.selected_producer_data()
 for j in range(2):
  var tab := group_rect(j)
  var is_active: bool = j == game.hud_group and producer.is_empty()
  if is_active:
   paint.draw_rect(tab,Color("#233848"))
   paint.draw_rect(Rect2(tab.position+Vector2(12,tab.size.y-3),Vector2(tab.size.x-24,2)),Color("#87c8de"))
  letter(tab.position+Vector2(12,25),"СТРОЙКА" if j == 0 else "АРМИЯ",16,INK if is_active else DIM,true)
 var hint: String = game.note
 if hint.is_empty() and not producer.is_empty():
  hint = "ПРОИЗВОДСТВО  /  "+str(game.LABELS.get(producer.kind,producer.kind))
 if not hint.is_empty():
  var status_color := EFFECT if hint.begins_with("Приказ") or hint.begins_with("Нельзя") else DIM
  var sx := group_rect(1).end.x+10.0
  letter(Vector2(sx,hud.position.y+31),hint,15,status_color,true,maxf(0,tools_area.position.x-sx-8.0))
 for i in range(TOOLS.size()):
  var r := tool_rect(i)
  var engaged: bool = i == 1 and game.box_mode
  var hovered: bool = not game.mobile and r.has_point(get_global_mouse_position())
  paint.draw_rect(r,Color("#2b4a5e") if engaged else (Color("#253b4b") if hovered else Color("#1b2b38")))
  var label: String = TOOLS[i]
  var w := strong_font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x
  letter(r.position+Vector2((r.size.x-w)/2,25),label,17,INK,true)
 draw_minimap()
 if producer.is_empty():
  for i in game.HUD_GROUPS[game.hud_group]:
   draw_command(i)
  draw_preview()
 else:
  draw_production(producer)

func art_icon(kind: String, p: Vector2, dim: float, col: Color) -> void:
 if kind in models or kind in unit_art:
  var art: Texture2D = models.get(kind,unit_art.get(kind))
  paint.draw_texture_rect(art,Rect2(p-Vector2.ONE*dim/2,Vector2.ONE*dim),false,Color.WHITE.lerp(col,0.16))
 elif kind in ["aa","mg","infantry","grenadier"]:
  if kind in ["infantry","grenadier"]:
   for j in range(3):
    var at := p+Vector2(j-1,0)*dim*0.2
    paint.draw_circle(at-Vector2(0,dim*0.16),dim*0.052,col.lightened(0.55))
    paint.draw_rect(Rect2(at+Vector2(-0.049,-0.09)*dim,Vector2(0.098,0.21)*dim),col.lightened(0.28))
   if kind == "grenadier":
    paint.draw_line(p+Vector2(-.18,.05)*dim,p+Vector2(.23,-.19)*dim,Color("#e9bf7e"),3,true)
  else:
   var base := Rect2(p+Vector2(-0.24,-0.04)*dim,Vector2(0.48,0.27)*dim)
   plate(base,Color("#344757"),col)
   paint.draw_circle(p,dim*0.095,col.lightened(0.24))
   paint.draw_line(p,p+Vector2(0.26,-0.23)*dim,col.lightened(0.49),4.3,true)
   if kind == "aa":
    paint.draw_line(p+Vector2(-0.08,-0.07)*dim,p+Vector2(0.18,-0.30)*dim,col.lightened(0.33),4,true)
 elif kind == "pulse":
  paint.draw_circle(p,dim*.23,Color(0.25,0.64,0.83,0.2))
  for j in range(3):
   paint.draw_arc(p,dim*(0.14+j*.055),0,TAU,22,Color(col,0.76-j*.22),2,true)
  paint.draw_circle(p,dim*0.055,INK)
 else:
  tower(p+Vector2(0,dim*0.1),kind,col,dim*0.38)

func draw_command(i: int) -> void:
 var r := button_rect(i)
 var k: String = game.KINDS[i]
 var active: bool = k == game.action
 var mouse := get_global_mouse_position()
 var over: bool = not game.mobile and r.has_point(mouse)
 var budgeted := ultimate_ready() if k=="pulse" else affordable(k)
 var tint := faction(game.slot)
 var fill := Color("#233847") if active else (Color("#253744") if over else Color("#1a2934"))
 paint.draw_rect(r,fill)
 if active:
  paint.draw_rect(Rect2(r.position,Vector2(r.size.x,3)),tint)
 elif over:
  paint.draw_rect(r,Color("#496373"),false,1)
 if not game.mobile:
  letter(r.position+Vector2(8,19),char(game.HOT[i]),13,Color("#819baa"),true)
 var glyph := r.get_center()-Vector2(0,15)
 art_icon(k,glyph,minf(r.size.x*0.91,82),tint)
 var name: String = CARDS.get(k,[str(game.LABELS.get(k,k)),""])[0]
 var px := 14 if r.size.x < 81 else 16
 var w := strong_font.get_string_size(name,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
 letter(Vector2(r.position.x+maxf(3,(r.size.x-w)/2),r.end.y-28),name,px,INK,true,r.size.x-5)
 var cost := cost_of(k)
 var price := "%d / %d / %d" % [cost[0],cost[1],cost[2]] if r.size.x>=88.0 else "%d/%d/%d" % [cost[0],cost[1],cost[2]]
 if k == "pulse" and game.view.pulse[game.slot] > 0.0:
  price = "%d сек." % ceili(game.view.pulse[game.slot])
 elif k=="pulse" and not budgeted:
  price = "Не готов"
 w = font.get_string_size(price,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x
 letter(Vector2(r.position.x+maxf(3,(r.size.x-w)/2),r.end.y-9),price,14,Color("#a0b7c5") if budgeted else Color("#deb198"),false,r.size.x-5)

func draw_production(producer: Dictionary) -> void:
 var types: Array = game.PRODUCER_UNITS.get(producer.kind,[])
 var queue: Array = producer.get("queue",[])
 var operational: bool = float(producer.ready)>=1.0
 var mouse := get_global_mouse_position()
 var tint := faction(game.slot)
 var edge := command_area.position.x
 for j in range(types.size()):
  var k: String = str(types[j])
  var r := production_card_rect(j,types.size())
  edge = r.end.x+6.0
  var over: bool = not game.mobile and r.has_point(mouse)
  var ready: bool = operational and queue.size()<Sim.PRODUCTION_LIMIT and affordable(k)
  paint.draw_rect(r,Color("#263b4b") if over else Color("#1a2934"))
  if over:
   paint.draw_rect(r,Color("#496373"),false,1)
  art_icon(k,r.get_center()-Vector2(0,14),minf(72.0,r.size.x*0.82),tint)
  var label: String = CARDS.get(k,[str(game.LABELS.get(k,k)),""])[0]
  var px := 14 if r.size.x<93.0 else 16
  var w := strong_font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x
  letter(Vector2(r.position.x+maxf(4.0,(r.size.x-w)/2.0),r.end.y-28),label,px,INK,true,r.size.x-8.0)
  var cost := cost_of(k)
  var price := "%d / %d / %d" % [cost[0],cost[1],cost[2]]
  w = font.get_string_size(price,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x
  letter(Vector2(r.position.x+maxf(4.0,(r.size.x-w)/2.0),r.end.y-9),price,14,DIM if ready else Color("#deb198"),false,r.size.x-8.0)
 var line := Rect2(Vector2(edge,command_area.position.y),Vector2(maxf(0.0,command_area.end.x-edge),command_area.size.y))
 if line.size.x>=92.0:
  paint.draw_rect(line,Color("#15242e"))
  letter(line.position+Vector2(11,21),"ОЧЕРЕДЬ  ·  %d" % queue.size(),13,DIM,true,line.size.x-18.0)
  if queue.is_empty():
   letter(line.position+Vector2(11,51),"Нет заказов" if operational else "Строится: %d%%" % int(float(producer.ready)*100.0),15,DIM,false,line.size.x-18.0)
  else:
   var active: Dictionary = queue[0]
   var left: float = float(active.get("left",0.0))
   var duration: float = maxf(0.001,float(active.get("duration",1.0)))
   var job: String = str(active.get("kind",""))
   var label: String = CARDS.get(job,[str(game.LABELS.get(job,job)),""])[0]
   letter(line.position+Vector2(11,49),label,16,INK,true,line.size.x-70.0)
   letter(Vector2(line.end.x-55.0,line.position.y+49.0),"%.1f с" % maxf(0.0,left),14,EFFECT,true,48.0)
   var track := Rect2(line.position+Vector2(11,60),Vector2(line.size.x-22.0,5.0))
   paint.draw_rect(track,Color("#293d4b"))
   paint.draw_rect(Rect2(track.position,Vector2(track.size.x*clampf(1.0-left/duration,0.0,1.0),track.size.y)),tint)
   var hidden := 0
   var cursor := line.position.x+11.0
   for j in range(1,queue.size()):
    var waiting: String = str(queue[j].get("kind",""))
    if cursor+42.0>line.end.x-16.0:
     hidden += 1
     continue
    var stamp := Rect2(Vector2(cursor,line.position.y+78.0),Vector2(36,33))
    paint.draw_rect(stamp,Color("#233543"))
    art_icon(waiting,stamp.get_center(),30.0,tint)
    cursor += 42.0
   if hidden>0:
    letter(Vector2(line.end.x-35,line.end.y-9),"+%d" % hidden,13,DIM,true,30.0)
 var r := preview_area
 var cell := Vector2i(producer.p)
 var building: String = str(game.LABELS.get(producer.kind,producer.kind))
 paint.draw_rect(r,Color("#111d27"))
 paint.draw_line(r.position+Vector2(0,4),Vector2(r.position.x,r.end.y-4),Color("#354a58"),1.0)
 letter(r.position+Vector2(12,21),"ПРОИЗВОДСТВО",12,DIM,true)
 art_icon(str(producer.kind),r.position+Vector2(38,63),60,tint)
 letter(r.position+Vector2(74,49),building,16,INK,true,r.size.x-84.0)
 letter(r.position+Vector2(74,70),"Сектор %d : %d" % [cell.x+1,cell.y+1],14,DIM,false,r.size.x-84.0)
 letter(r.position+Vector2(12,minf(r.size.y-9,118)),"Выберите отряд" if operational else "Дождитесь окончания стройки",14,DIM,false,r.size.x-24.0)

func draw_preview() -> void:
 var r := preview_area
 paint.draw_rect(r,Color("#111d27"))
 paint.draw_line(r.position+Vector2(0,4),Vector2(r.position.x,r.end.y-4),Color("#354a58"),1.0)
 var tint := faction(game.slot)
 var k: String = game.action
 var mouse := get_global_mouse_position()
 if k.is_empty() and not game.mobile:
  var i := button_at(mouse)
  if i >= 0:
   k = game.KINDS[i]
 var own: Array = game.view.units.filter(func(u): return u.id in game.selected and u.f == game.slot)
 var context := "УПРАВЛЕНИЕ"
 var title := "Командный центр"
 var detail := "Выберите команду"
 var hint := "Цена: кредиты / сплав / топливо"
 var kind := "capital"
 if not k.is_empty():
  context = "КОМАНДА"
  kind = k
  title = str(game.LABELS.get(k,k))
  detail = str(CARDS.get(k,[title,""])[1])
  hint = "Выберите клетку" if game.action == k else ""
  if not affordable(k):
   hint = "Не хватает ресурсов"
  elif k=="pulse" and not ultimate_ready():
   hint = "Удар ещё не готов"
 elif own.size() > 0:
  context = "ОТРЯДЫ"
  kind = own[0].kind
  title = "Выбрано: %d" % own.size()
  detail = "Тап: приказ" if game.mobile else ("2 пальца / Ctrl-клик: приказ" if game.mac_trackpad else "ПКМ по карте: приказ")
  hint = ""
 art_icon(kind,r.position+Vector2(40,61),64,tint)
 letter(r.position+Vector2(12,20),context,12,Color("#9ab2c2"),true)
 var text_room := r.size.x-85.0
 var title_size := 17
 while title_size>14 and strong_font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,title_size).x>text_room:
  title_size -= 1
 letter(r.position+Vector2(77,50),title,title_size,INK,true,text_room)
 var line := ""
 var paragraph := PackedStringArray()
 for word in detail.split(" ",false):
  var proposed := word if line.is_empty() else line+" "+word
  if not line.is_empty() and font.get_string_size(proposed,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x>text_room:
   paragraph.append(line)
   line = word
  else:
   line = proposed
 if not line.is_empty():
  paragraph.append(line)
 for j in mini(2,paragraph.size()):
  letter(r.position+Vector2(77,71+17*j),paragraph[j],14,DIM,false,text_room)
 if not hint.is_empty():
  letter(r.position+Vector2(12,minf(r.size.y-9,118)),hint,14,EFFECT if not k.is_empty() else DIM,false,r.size.x-23)
