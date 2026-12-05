extends Node2D

const Sim = preload("res://game/sim.gd")
const INK := Color("#d6e8f4")
const DIM := Color("#86a4b8")
const PANEL := Color("#0c1723")
const EDGE := Color("#284052")
var game
var board := Rect2()
var hud := Rect2()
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
const SHORT := ["Торговля","Завод","Топливо","Стена","Аэродром","Броня","Авиация","Импульс"]
const TOOLS := ["Все","Рамка","+","−","Меню"]
const BUILDING_PATHS := {
 "capital":"res://game/assets/buildings/capital.png",
 "factory":"res://game/assets/buildings/factory.png",
 "hangar":"res://game/assets/buildings/hangar.png"
}
var models: Dictionary = {}

func _ready() -> void:
 font = ThemeDB.fallback_font
 for kind in BUILDING_PATHS:
  if not ResourceLoader.exists(BUILDING_PATHS[kind],"Texture2D"):
   continue
  var tex := ResourceLoader.load(BUILDING_PATHS[kind],"Texture2D")
  if tex is Texture2D:
   models[kind] = tex
 clip = Control.new()
 clip.clip_contents = true
 clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
 add_child(clip)
 map_canvas = Node2D.new()
 clip.add_child(map_canvas)
 map_canvas.draw.connect(draw_map_inside)

func layout() -> void:
 var v := get_viewport_rect().size
 if game.mobile:
  var side := clampf(v.x*0.275,318,370)
  var board_w := v.x-side-47.0
  board = Rect2(Vector2(17,70),Vector2(board_w,v.y-128))
  hud = Rect2(Vector2(board.end.x+12,70),Vector2(side,board.size.y))
  fit = minf(board.size.x/Sim.W,board.size.y/Sim.H)
 else:
  var aside := clampf(v.x*0.25,232,345)
  fit = maxf(8,minf((v.x-aside-64.0)/Sim.W,(v.y-166.0)/Sim.H))
  board = Rect2(Vector2(28,92),Vector2(Sim.W,Sim.H)*fit)
  hud = Rect2(Vector2(board.end.x+20,92),Vector2(v.x-board.end.x-47,board.size.y))
 tile = fit*zoom
 limit_pan()
 clip.position = board.position
 clip.size = board.size
 map_canvas.position = -board.position

func limit_pan() -> void:
 var span := Vector2(Sim.W,Sim.H)*tile
 var limits := ((span-board.size)*0.5).max(Vector2.ZERO)
 map_shift = map_shift.clamp(-limits,limits)
 origin = board.get_center()-span/2.0+map_shift

func pan(by: Vector2) -> void:
 map_shift += by
 limit_pan()

func change_zoom(factor: float, focus: Vector2) -> void:
 var pos := (focus-origin)/tile
 zoom = clampf(zoom*factor,1.0,2.85)
 tile = fit*zoom
 var center := board.get_center()-Vector2(Sim.W,Sim.H)*tile/2.0
 map_shift = focus-pos*tile-center
 limit_pan()

func world(p: Vector2) -> Vector2:
 return origin+p*tile

func cell(p: Vector2) -> Vector2i:
 return Vector2i(((p-origin)/tile).floor())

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
 layout()
 map_canvas.queue_redraw()
 var v := get_viewport_rect().size
 paint.draw_rect(Rect2(Vector2.ZERO,v),Color("#07101b"))
 for y in range(0,int(v.y),5):
  paint.draw_line(Vector2(0,y),Vector2(v.x,y),Color(0.2,0.44,0.6,0.045))
 line_text(Vector2(24,36 if game.mobile else 42),"THE DANTE’S IMPERIUM",28 if game.mobile else 32)
 line_text(Vector2(25,57 if game.mobile else 67),"02   /   ОПЕРАТИВНЫЙ АТЛАС   /   ВЫМЫШЛЕННЫЙ ТЕАТР",13,DIM)
 if not game.running:
  positions.clear()
  var low := v.y-28
  line_text(Vector2(24,low),"IMPERIUM  /  ТАКТИЧЕСКАЯ СЕТЬ",14,Color("#96c2d8"))
  line_text(Vector2(v.x-220,low),"LAN   •   4 ИГРОКА",14,Color("#96c2d8"))
  return
 if game.mobile:
  mobile_panel()
 else:
  right_panel()
 if game.view.winner >= 0:
  var f: int = game.view.winner
  var banner := Rect2(Vector2(board.position.x,board.end.y+8),Vector2(minf(board.size.x,440),39))
  box(banner,PANEL,faction(f))
  line_text(banner.position+Vector2(12,26),"ПОБЕДА: "+Sim.NAMES[f],24,faction(f))

func draw_map_inside() -> void:
 if not is_instance_valid(clip):
  return
 paint = map_canvas
 if not game.running:
  background()
  return
 map_layer()
 if game.drag_from.x >= 0:
  var dest: Vector2 = drag_end if game.mobile else get_global_mouse_position()
  var sel := Rect2(game.drag_from,dest-game.drag_from).abs()
  paint.draw_rect(sel,Color(0.36,0.76,1,0.14))
  paint.draw_rect(sel,Color("#80d9ff"),false,1)
 var mouse := get_global_mouse_position()
 if not game.mobile and board.has_point(mouse) and game.sim.inside(cell(mouse)):
  var at := world(Vector2(cell(mouse)))
  paint.draw_rect(Rect2(at,Vector2.ONE*tile),Color("#c1e3ff"),false,1)
func background() -> void:
 var seconds: float = 0.0 if game.reduced_motion else float(Time.get_ticks_msec())/1000.0
 var field := board
 var shades := [Color("#396c86"),Color("#825268"),Color("#88754e"),Color("#3e7e74")]
 var step: Vector2 = field.size / Vector2(Sim.W,Sim.H)
 for y in range(Sim.H):
  for x in range(Sim.W):
   var p := Vector2i(x,y)
   var t: int = game.sim.terrain[game.sim.idx(p)]
   var b := Rect2(field.position+Vector2(x,y)*step,step-Vector2.ONE)
   var c := Color("#11243a").lightened(float((x*13+y*31)%12)*0.004)
   if t == 2:
    c = Color("#0d1d30")
   var f := (0 if x < 16 else 1)+(0 if y < 12 else 2)
   var band := float((x*23+y*13)%7)*0.019
   if x < 9 or x > 23:
    c = c.lerp(shades[f],0.2+band)
   paint.draw_rect(b,c)
   if game.quality > 0 and (x+y)%11 == 0:
    paint.draw_arc(b.get_center(),step.x*1.35,0,TAU,24,Color(0.3,0.55,0.78,0.13),1,true)
 for i in range(4):
  var loc: Vector2i = Sim.CAP[i]
  var at := field.position+(Vector2(loc)+Vector2.ONE*0.5)*step
  var r := 22.0+fposmod(seconds*19+i*12,39.0)
  paint.draw_arc(at,r,0,TAU,30,Color(shades[i],0.44),1.2,true)
  paint.draw_circle(at,3.8,shades[i].lightened(0.36))
  line_text(at+Vector2(10,-10),Sim.CITIES[i].to_upper(),13,shades[i].lightened(0.34))
 if not game.reduced_motion:
  var y := field.position.y+fposmod(seconds*42,field.size.y)
  for i in range(12):
   var at := y-i*2.0
   paint.draw_line(Vector2(field.position.x,at),Vector2(field.end.x,at),Color(0.35,0.72,0.92,0.16*(1.0-float(i)/12.0)),1.0)

func map_layer() -> void:
 var s: Dictionary = game.view
 paint.draw_rect(board,Color("#0c1a28"))
 paint.draw_rect(board,EDGE,false,1)
 for y in range(Sim.H):
  for x in range(Sim.W):
   var p := Vector2i(x,y)
   var k: int = game.sim.idx(p)
   var t: int = game.sim.terrain[k]
   var f: int = s.owner[k]
   var at := world(Vector2(p))
   if not board.grow(2).intersects(Rect2(at,Vector2.ONE*tile)):
    continue
   var c := Color("#172d34") if t == 0 else (Color("#203937") if t == 1 else Color("#0b2338"))
   var grit := float((x*13+y*29+x*y*3)%17)*0.0026
   paint.draw_rect(Rect2(at,Vector2.ONE*tile),c.lightened(grit).lerp(faction(f),0.17 if f >= 0 else 0.0))
   paint.draw_rect(Rect2(at,Vector2.ONE*tile),Color(0.56,0.73,0.76,0.09),false,1)
   if t == 1 and game.quality > 0:
    var offset := float((x*23+y*19)%7)*0.04
    for j in range(3):
     var pos := at+tile*Vector2(0.22+0.22*j,0.58-offset+0.06*(j%2))
     poly([pos+Vector2(-4,4),pos+Vector2(0,-6),pos+Vector2(4,4)],Color("#456254"))
   elif t == 2:
    paint.draw_line(at+tile*Vector2(0.2,0.47),at+tile*Vector2(0.7,0.47),Color("#224057"))
   if f < 0:
    continue
   for d in [Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT]:
    var n: Vector2i = p+d
    if game.sim.inside(n) and s.owner[game.sim.idx(n)] == f:
     continue
    var u := Vector2(d)
    var tangent := u.orthogonal()
    var mid := at + Vector2.ONE*tile*0.5 + u*(tile/2.0-1.6)
    paint.draw_line(mid-tangent*tile/2.0,mid+tangent*tile/2.0,Color(faction(f),0.15),5.5,true)
    paint.draw_line(mid-tangent*tile/2.0,mid+tangent*tile/2.0,Color(faction(f),0.78),1.5,true)
 for road in [[0,4],[1,5],[2,6],[3,7],[4,8],[5,11],[6,9],[7,10]]:
  paint.draw_dashed_line(world(Vector2(Sim.SITES[road[0]])+Vector2.ONE*0.5),world(Vector2(Sim.SITES[road[1]])+Vector2.ONE*0.5),Color(0.72,0.81,0.76,0.24),1.0,4.0)
 for i in range(s.sites.size()):
  var city: Dictionary = s.sites[i]
  var at := world(Vector2(city.p)+Vector2.ONE*0.5)
  var c := faction(city.f)
  paint.draw_circle(at,tile*(0.78 if i < 4 else 0.50),Color(c,0.14))
  paint.draw_arc(at,tile*(0.72 if i < 4 else 0.46),0,TAU,30,Color(c,0.65),1.6,true)
  tower(at,"capital" if i < 4 else "city",c,tile*(0.85 if i < 4 else 0.61))
  if city.prog > 0.0:
   paint.draw_arc(at,tile*0.83,-PI/2,-PI/2+TAU*(city.prog/(5.0 if i < 4 else 2.5)),24,faction(city.claim),3,true)
  var city_name: String = Sim.CITIES[i]
  var width := font.get_string_size(city_name,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x
  var label_offset := tile*(-2.05 if i < 4 else 0.65)
  paint.draw_rect(Rect2(at+Vector2(-width/2-4,label_offset),Vector2(width+8,18)),Color(0.024,0.052,0.076,0.9))
  line_text(at+Vector2(-width/2,label_offset+13),city_name,13,c.lightened(0.24))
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
 if u.kind == "air":
  paint.draw_circle(at+Vector2(2,k*.69),k*.63,Color(0.02,0.04,0.1,0.65))
  poly([at+Vector2(k,0),at+Vector2(-k*.64,-k*.68),at+Vector2(-k*.24,0),at+Vector2(-k*.64,k*.68)],c.lightened(0.16))
 else:
  box(Rect2(at+Vector2(-k,-k*.58),Vector2(k*2,k*1.16)),Color("#111725"),c.darkened(0.3))
  paint.draw_rect(Rect2(at+Vector2(-k*.7,-k*.37),Vector2(k*1.4,k*.74)),c.darkened(0.22))
  paint.draw_line(at,at+Vector2(k*.83,-k*.29),c.lightened(0.36),2.6,true)
 if u.hp < Sim.TROOP[u.kind][3]:
  paint.draw_line(at+Vector2(-k,-k),at+Vector2(k,-k),Color("#111725"),2)
  paint.draw_line(at+Vector2(-k,-k),at+Vector2(-k+2*k*u.hp/Sim.TROOP[u.kind][3],-k),c,2)

func button_rect(i: int) -> Rect2:
 if game.mobile:
  var gap := 7.0
  var width := (hud.size.x-26.0-gap)/2.0
  var pitch := (hud.size.y-282.0)/4.0
  return Rect2(hud.position+Vector2(13+(i%2)*(width+gap),168+floorf(float(i)/2)*pitch),Vector2(width,pitch-7.0))
 return Rect2(hud.position+Vector2(13,232+i*36),Vector2(hud.size.x-26,32))

func button_at(mouse: Vector2) -> int:
 for i in range(8):
  if button_rect(i).has_point(mouse):
   return i
 return -1

func right_panel() -> void:
 var s: Dictionary = game.view
 box(hud,PANEL)
 var x := hud.position.x+14
 var y := hud.position.y
 var f: int = game.slot
 var p: Array = s.budget[f]
 line_text(Vector2(x,y+30),"ШТАБ  /  "+Sim.NAMES[f],20,faction(f))
 line_text(Vector2(x,y+57),"%02d:%02d   ·   %s" % [int(s.time/60),int(s.time)%60,"БОТЫ" if game.offline else "LAN"],14,DIM)
 line_text(Vector2(x,y+88),"₡ %d       ▣ %d       ◈ %d" % [int(p[0]),int(p[1]),int(p[2])],19)
 line_text(Vector2(x,y+110),"Кредиты       Сплав       Топливо",13,DIM)
 for i in range(4):
  var cap_count: int = 0
  for site in s.sites.slice(0,4):
   if site.f == i:
    cap_count += 1
  var human: bool = i in game.seats.values()
  line_text(Vector2(x,y+138+i*19),"%s  %s   ·   столиц: %d" % ["●" if human else "○",Sim.NAMES[i],cap_count],14,faction(i))
 for i in range(8):
  var k: String = game.KINDS[i]
  var rect := button_rect(i)
  var active: bool = k == game.action
  box(rect,Color("#193047") if active else Color("#101f2d"),faction(f) if active else EDGE)
  var arr: Array = Sim.BUILD.get(k,Sim.TROOP.get(k,[150,40,90]))
  var label: String = game.LABELS[k]
  if k == "pulse" and s.pulse[f] > 0.0:
   label += "  (%dс)" % ceili(s.pulse[f])
  line_text(rect.position+Vector2(7,21),"%s  %s" % [char(game.HOT[i]),label],14)
  var amount := "%d/%d/%d" % [arr[0],arr[1],arr[2]]
  var width := font.get_string_size(amount,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x
  line_text(Vector2(rect.end.x-width-8,rect.position.y+21),amount,13,DIM)
 line_text(Vector2(x,y+550),"ЦЕЛЬ: 3 столицы / 45 секунд",15,Color("#fde5a4"))
 if s.leader >= 0:
  line_text(Vector2(x,y+572),"%s  ·  %d/45" % [Sim.NAMES[s.leader],int(s.hold)],14,faction(s.leader))
 line_text(Vector2(x,y+600),"ЛКМ/рамка: выбрать  •  ПКМ: приказ",13,DIM)
 line_text(Vector2(x,y+620),"Пробел: все войска   •   Esc: меню",13,DIM)
 var msg: String = game.note
 if msg.is_empty():
  msg = "Выбрано подразделений: %d" % game.selected.size()
 var p0 := Vector2(board.position.x,board.end.y+32)
 line_text(p0,msg,16,Color("#b7d3e6"))

func tool_rect(i: int) -> Rect2:
 var width := (hud.size.x-26-24)/5
 return Rect2(hud.position+Vector2(13+i*(width+6),hud.size.y-61),Vector2(width,47))

func touch_tool(p: Vector2) -> int:
 if game.mobile:
  for i in range(TOOLS.size()):
   if tool_rect(i).has_point(p):
    return i
 return -1

func mobile_panel() -> void:
 var s: Dictionary = game.view
 box(hud,PANEL)
 var x := hud.position.x+13
 var y := hud.position.y
 var f: int = game.slot
 var p: Array = s.budget[f]
 line_text(Vector2(x,y+30),"ШТАБ  /  "+Sim.NAMES[f],23,faction(f))
 line_text(Vector2(x,y+58),"%02d:%02d  ·  %s  ·  3 столицы / 45с" % [int(s.time/60),int(s.time)%60,"БОТЫ" if game.offline else "LAN"],17,DIM)
 line_text(Vector2(x,y+91),"₡ %d      ▣ %d      ◈ %d" % [int(p[0]),int(p[1]),int(p[2])],24)
 line_text(Vector2(x,y+112),"Кредиты       Сплав       Топливо",14,DIM)
 for i in range(4):
  var cap_count: int = 0
  for site in s.sites.slice(0,4):
   if site.f == i:
    cap_count += 1
  var how := "●" if i in game.seats.values() else "○"
  line_text(Vector2(x+(i%2)*148,y+136+floorf(i/2.0)*19),"%s %s  %d" % [how,Sim.NAMES[i],cap_count],15,faction(i))
 for i in range(8):
  var k: String = game.KINDS[i]
  var rect := button_rect(i)
  var active: bool = k == game.action
  box(rect,Color("#1c3c54") if active else Color("#132638"),faction(f) if active else EDGE)
  var cost: Array = Sim.BUILD.get(k,Sim.TROOP.get(k,[150,40,90]))
  var label: String = SHORT[i]
  if k == "pulse" and s.pulse[f] > 0.0:
   label += " %dс" % ceili(s.pulse[f])
  line_text(rect.position+Vector2(8,20),label,19)
  line_text(rect.position+Vector2(8,38),"%d / %d / %d" % [cost[0],cost[1],cost[2]],14,DIM)
 for i in range(TOOLS.size()):
  var rect := tool_rect(i)
  var active: bool = i == 1 and game.box_mode
  box(rect,Color("#1c3c54") if active else Color("#142b3c"),faction(f) if active else EDGE)
  var w := font.get_string_size(TOOLS[i],HORIZONTAL_ALIGNMENT_LEFT,-1,16).x
  line_text(rect.position+Vector2((rect.size.x-w)/2.0,29),TOOLS[i],16)
 if s.leader >= 0:
  line_text(Vector2(x,hud.end.y-76),"%s удерживает столицы: %d/45" % [Sim.NAMES[s.leader],int(s.hold)],15,faction(s.leader))
 var msg: String = game.note
 if msg.is_empty():
  msg = "Выбрано: %d   ·   Тап по карте: приказ   ·   Два пальца: масштаб" % game.selected.size()
 var size := 17 if board.size.x>700 else 15
 line_text(Vector2(board.position.x,board.end.y+30),msg,size,INK)
