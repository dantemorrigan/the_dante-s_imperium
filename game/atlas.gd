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

func _ready() -> void:
 font = ThemeDB.fallback_font

func layout() -> void:
 var v := get_viewport_rect().size
 var aside := clampf(v.x*0.25,232,345)
 tile = minf((v.x-aside-64.0)/Sim.W,(v.y-166.0)/Sim.H)
 tile = maxf(8,tile)
 board = Rect2(Vector2(28,92),Vector2(Sim.W,Sim.H)*tile)
 hud = Rect2(Vector2(board.end.x+20,92),Vector2(v.x-board.end.x-47,board.size.y))

func world(p: Vector2) -> Vector2:
 return board.position+p*tile

func cell(p: Vector2) -> Vector2i:
 return Vector2i(((p-board.position)/tile).floor())

func faction(i: int) -> Color:
 return Color("#8ba6b7") if i < 0 else game.SHADE[i]

func line_text(at: Vector2, value: String, size: int = 15, col: Color = INK) -> void:
 draw_string(font,at,value,HORIZONTAL_ALIGNMENT_LEFT,-1,size,col)

func box(rect: Rect2, fill: Color, outline: Color = EDGE) -> void:
 draw_rect(rect,fill)
 draw_rect(rect,outline,false,1)

func _draw() -> void:
 if game == null or font == null:
  return
 layout()
 var v := get_viewport_rect().size
 draw_rect(Rect2(Vector2.ZERO,v),Color("#07101b"))
 for y in range(0,int(v.y),5):
  draw_line(Vector2(0,y),Vector2(v.x,y),Color(0.2,0.44,0.6,0.045))
 line_text(Vector2(28,42),"THE DANTE’S IMPERIUM",32)
 line_text(Vector2(30,67),"01   /   ОПЕРАТИВНЫЙ АТЛАС   /   ВЫМЫШЛЕННЫЙ ТЕАТР",13,DIM)
 if not game.running:
  positions.clear()
  background()
  return
 map_layer()
 right_panel()
 if game.drag_from.x >= 0:
  var sel := Rect2(game.drag_from,get_global_mouse_position()-game.drag_from).abs()
  draw_rect(sel,Color(0.36,0.76,1,0.14))
  draw_rect(sel,Color("#80d9ff"),false,1)
 var mouse := get_global_mouse_position()
 if board.has_point(mouse):
  var at := world(Vector2(cell(mouse)))
  draw_rect(Rect2(at,Vector2.ONE*tile),Color("#c1e3ff"),false,1)
 if game.view.winner >= 0:
  var f: int = game.view.winner
  var banner := Rect2(v*0.5-Vector2(235,50),Vector2(470,100))
  box(banner,PANEL,faction(f))
  line_text(banner.position+Vector2(23,43),"ПОБЕДА: "+Sim.NAMES[f],33,faction(f))
  line_text(banner.position+Vector2(24,73),"Три столицы удержаны. Esc открывает меню.",15)

func background() -> void:
 for y in range(Sim.H):
  for x in range(Sim.W):
   var p := Vector2i(x,y)
   var t: int = game.sim.terrain[game.sim.idx(p)]
   var b := Rect2(world(Vector2(p)),Vector2.ONE*(tile-0.8))
   var c := Color("#101e2b").lightened(float((x*13+y*31)%12)*0.004)
   if t == 2:
    c = Color("#132a3c")
   draw_rect(b,c)
   if (x+y)%8 == 0:
    draw_arc(b.get_center(),tile*1.35,0,TAU,32,Color(0.3,0.5,0.7,0.12),1,true)

func map_layer() -> void:
 var s: Dictionary = game.view
 draw_rect(board.grow(2),EDGE)
 for y in range(Sim.H):
  for x in range(Sim.W):
   var p := Vector2i(x,y)
   var k: int = game.sim.idx(p)
   var t: int = game.sim.terrain[k]
   var f: int = s.owner[k]
   var at := world(Vector2(p))
   var c := Color("#172d34") if t == 0 else (Color("#203937") if t == 1 else Color("#0b2338"))
   var grit := float((x*13+y*29+x*y*3)%17)*0.0026
   draw_rect(Rect2(at,Vector2.ONE*tile),c.lightened(grit).lerp(faction(f),0.17 if f >= 0 else 0.0))
   draw_rect(Rect2(at,Vector2.ONE*tile),Color(0.56,0.73,0.76,0.09),false,1)
   if t == 1:
    var offset := float((x*23+y*19)%7)*0.04
    for j in range(3):
     var pos := at+tile*Vector2(0.22+0.22*j,0.58-offset+0.06*(j%2))
     poly([pos+Vector2(-4,4),pos+Vector2(0,-6),pos+Vector2(4,4)],Color("#456254"))
   elif t == 2:
    draw_line(at+tile*Vector2(0.2,0.47),at+tile*Vector2(0.7,0.47),Color("#224057"))
   if f < 0:
    continue
   for d in [Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT]:
    var n: Vector2i = p+d
    if game.sim.inside(n) and s.owner[game.sim.idx(n)] == f:
     continue
    var u := Vector2(d)
    var tangent := u.orthogonal()
    var mid := at + Vector2.ONE*tile*0.5 + u*(tile/2.0-1.6)
    draw_line(mid-tangent*tile/2.0,mid+tangent*tile/2.0,Color(faction(f),0.15),5.5,true)
    draw_line(mid-tangent*tile/2.0,mid+tangent*tile/2.0,Color(faction(f),0.78),1.5,true)
 for road in [[0,4],[1,5],[2,6],[3,7],[4,8],[5,11],[6,9],[7,10]]:
  draw_dashed_line(world(Vector2(Sim.SITES[road[0]])+Vector2.ONE*0.5),world(Vector2(Sim.SITES[road[1]])+Vector2.ONE*0.5),Color(0.72,0.81,0.76,0.24),1.0,4.0)
 for i in range(s.sites.size()):
  var city: Dictionary = s.sites[i]
  var at := world(Vector2(city.p)+Vector2.ONE*0.5)
  var c := faction(city.f)
  draw_circle(at,tile*(0.78 if i < 4 else 0.50),Color(c,0.14))
  draw_arc(at,tile*(0.72 if i < 4 else 0.46),0,TAU,30,Color(c,0.65),1.6,true)
  tower(at+Vector2(-tile*0.13,0),"city",c,tile*(0.85 if i < 4 else 0.61))
  if city.prog > 0.0:
   draw_arc(at,tile*0.83,-PI/2,-PI/2+TAU*(city.prog/(5.0 if i < 4 else 2.5)),24,faction(city.claim),3,true)
  var city_name: String = Sim.CITIES[i]
  var width := font.get_string_size(city_name,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x
  var label_offset := tile*(-1.78 if i < 4 else 0.65)
  draw_rect(Rect2(at+Vector2(-width/2-4,label_offset),Vector2(width+8,18)),Color(0.024,0.052,0.076,0.9))
  line_text(at+Vector2(-width/2,label_offset+13),city_name,13,c.lightened(0.24))
 for b in s.build:
  var at := world(Vector2(b.p)+Vector2.ONE*0.5)
  tower(at,b.kind,faction(b.f),tile*0.75)
  if b.ready < 1:
   draw_line(at+Vector2(-9,8),at+Vector2(-9+18*b.ready,8),Color("#ffd489"),2)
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
    draw_circle(a,maxf(1,radius),Color(col,ttl*0.18))
    draw_arc(a,maxf(1,radius),0,TAU,28,Color(col,minf(1,ttl)),2.3,true)
    if fx.kind == "boom":
     for j in range(6):
      var d := Vector2.from_angle(j*TAU/6.0+ttl*0.8)
      draw_line(a+d*radius*0.63,a+d*radius,Color(col,ttl),2,true)
   _:
    var col := Color("#9aeaff") if fx.kind == "air" else Color("#ffc66b")
    draw_line(a,b,Color(col,ttl*1.5),3.0,true)
    draw_circle(b,2+ttl*13,Color(col,ttl*2.7))

func poly(points: Array, col: Color) -> void:
 draw_colored_polygon(PackedVector2Array(points),col)

func tower(at: Vector2, kind: String, col: Color, scale: float) -> void:
 if kind == "wall":
  var r := Rect2(at+Vector2(-0.63,-0.28)*scale,Vector2(1.26,0.57)*scale)
  box(r,Color("#324759"),col.darkened(0.21))
  for j in range(4):
   draw_rect(Rect2(r.position+Vector2(j*0.31,-0.11)*scale,Vector2(0.20,0.15)*scale),col.darkened(0.22))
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
  draw_circle(w,1.15,Color("#eaf5d6"))
 match kind:
  "market":
   draw_line(back+shift+Vector2(0,-scale*.25),back+shift,col,2)
  "factory":
   for j in range(2):
    draw_rect(Rect2(back+shift+Vector2(-0.3+j*0.3,-0.27)*scale,Vector2(0.16,0.30)*scale),col.darkened(0.15))
  "rig":
   draw_circle(back+shift,scale*0.18,Color("#efc485"))
  "hangar":
   draw_dashed_line(left+shift,right+shift,Color("#dce7ea"),1,3)
  "city":
   draw_line(back+shift,back+shift+Vector2(0,-scale*.43),col,1.4)
   draw_circle(back+shift+Vector2(0,-scale*.43),2,Color("#faf1bc"))

func unit(at: Vector2, u: Dictionary) -> void:
 var c := faction(u.f)
 var k := tile*0.34
 if u.id in game.selected:
  draw_arc(at,k*1.4,0,TAU,24,Color("#e5f7ff"),1.5,true)
 if u.kind == "air":
  draw_circle(at+Vector2(2,k*.69),k*.63,Color(0.02,0.04,0.1,0.65))
  poly([at+Vector2(k,0),at+Vector2(-k*.64,-k*.68),at+Vector2(-k*.24,0),at+Vector2(-k*.64,k*.68)],c.lightened(0.16))
 else:
  box(Rect2(at+Vector2(-k,-k*.58),Vector2(k*2,k*1.16)),Color("#111725"),c.darkened(0.3))
  draw_rect(Rect2(at+Vector2(-k*.7,-k*.37),Vector2(k*1.4,k*.74)),c.darkened(0.22))
  draw_line(at,at+Vector2(k*.83,-k*.29),c.lightened(0.36),2.6,true)
 if u.hp < Sim.TROOP[u.kind][3]:
  draw_line(at+Vector2(-k,-k),at+Vector2(k,-k),Color("#111725"),2)
  draw_line(at+Vector2(-k,-k),at+Vector2(-k+2*k*u.hp/Sim.TROOP[u.kind][3],-k),c,2)

func button_rect(i: int) -> Rect2:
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
