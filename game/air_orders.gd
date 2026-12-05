extends RefCounted
## Arcade RTS flight. The host owns movement and damage; height and phase are view data.
const CRUISE_HEIGHT := 1.33
const PASS_HEIGHT := 0.94

static func relocate(u: Dictionary, target: Vector2, wing: int = 0) -> void:
 u["air_anchor"] = target
 u["air_phase"] = "cruise"
 u["wing"] = wing
 u["air_hold"] = false
 u.erase("air_target")
 u.erase("egress_until")
 u.path = []

static func strike(u: Dictionary, cell: Vector2i, wing: int = 0) -> void:
 u["air_target"] = cell
 u["air_phase"] = "strike"
 u["wing"] = wing
 u.erase("egress_until")
 u.path = []

static func step(sim, u: Dictionary, dt: float, speed: float) -> void:
 var pos: Vector2 = u.p
 var heading: Vector2 = u.get("heading",Vector2.RIGHT)
 var phase: String = u.get("air_phase","cruise")
 var wing: int = u.get("wing",0)
 var valid_target := {}
 var target_cell: Vector2i = u.get("air_target",Vector2i(-1,-1))
 if sim.inside(target_cell):
  var obj: Dictionary = sim.attack_object_at(target_cell)
  if not obj.is_empty() and obj.hp > 0 and not sim.allied(u.f,obj.f):
   valid_target = obj
 var attack_pos := Vector2(target_cell)+Vector2(0.5,0.5)
 if phase == "egress" and sim.s.time >= float(u.get("egress_until",0.0)):
  phase = "cruise" if valid_target.is_empty() else "strike"
 if phase == "strike" and valid_target.is_empty():
  phase = "cruise"
  u.erase("air_target")
  u["air_anchor"] = pos+heading*1.1
  u["air_hold"] = false
 var goal: Vector2
 var alt := CRUISE_HEIGHT+float(wing%3)*0.065
 if phase == "strike":
  goal = attack_pos
  alt = PASS_HEIGHT
  if pos.distance_to(attack_pos)<1.07 and u.cool<=0.0:
   valid_target.hp -= 42.0
   u.cool = 2.45
   sim.s.fx.append({"a":pos,"b":attack_pos,"life":0.65,"duration":0.65,"altitude":u.get("altitude",alt),"f":u.f,"kind":"air_strike"})
   phase = "egress"
   u["egress_until"] = sim.s.time+1.05
   u["exit_heading"] = heading
 elif phase == "egress":
  goal = pos+Vector2(u.get("exit_heading",heading))*4.3
 else:
  var anchor: Vector2 = u.get("air_anchor",pos+heading*.7)
  # Hold as a forward-moving racetrack. Aim toward its tangent and correct
  # distance gradually so reaching a waypoint never asks for a U-turn in place.
  var orbit := 1.67+float(wing%4)*0.20
  anchor = anchor.clamp(Vector2(orbit+.56,orbit+.56),Vector2(sim.width,sim.height)-Vector2(orbit+.56,orbit+.56))
  var gap := pos.distance_to(anchor)
  if gap<orbit+0.12:
   u["air_hold"] = true
  if bool(u.get("air_hold",true)):
   var radial := pos-anchor
   if radial.length_squared()<.04:
    radial = heading.orthogonal()
   var sign := 1.0 if wing%2==0 else -1.0
   var tangent := radial.normalized().orthogonal()*sign
   var correction := clampf((gap-orbit)*0.69,-0.83,0.83)
   goal = pos+(tangent-radial.normalized()*correction).normalized()*3.2
  else:
   goal = anchor
 # An aircraft travelling without a structure order still engages close enemy units.
 if phase=="cruise" and u.cool<=0.0:
  var closest: float = 1.65
  var opponent: Dictionary = {}
  for other in sim.s.units:
   if other.hp<=0 or sim.allied(u.f,other.f):
    continue
   var distance: float = pos.distance_to(other.p)
   if distance<closest:
    closest=distance
    opponent=other
  if not opponent.is_empty():
   opponent.hp-=9.5
   u.cool=0.9
   sim.s.fx.append({"a":pos,"b":opponent.p,"life":0.26,"f":u.f,"kind":"air"})
 var lo := Vector2(.42,.42)
 var hi := Vector2(sim.width,sim.height)-lo
 var direction := pos.direction_to(goal)
 if direction.length_squared()<0.01:
  direction = heading
 # Anticipate the boundary over the next part of the arc, rather than sticking
 # to a clamp until the nose happens to swing back inside.
 var rate := 3.04 if phase=="strike" else 2.81
 var pace := speed*(1.12 if phase=="egress" else 1.0)
 var lookahead := pace/rate+.52
 var ahead := pos+heading*lookahead
 var inner := Vector2(.51,.51)
 var inner_high := Vector2(sim.width,sim.height)-inner
 var turning_in := bool(u.get("edge_curve",false))
 if ahead.x<inner.x or ahead.y<inner.y or ahead.x>inner_high.x or ahead.y>inner_high.y:
  turning_in = true
 elif turning_in:
  var clear := pos+heading*(lookahead+.38)
  turning_in = not Rect2(inner,inner_high-inner).has_point(clear)
 if turning_in:
  var recovery := pos.clamp(Vector2(3.1,3.1),Vector2(sim.width,sim.height)-Vector2(3.1,3.1))
  if recovery.distance_squared_to(pos)>.0001:
   direction = pos.direction_to(recovery)
 u["edge_curve"] = turning_in
 var delta := wrapf(direction.angle()-heading.angle(),-PI,PI)
 heading = heading.rotated(clampf(delta,-rate*dt,rate*dt)).normalized()
 u.p = (pos+heading*pace*dt).clamp(lo,hi)
 u["heading"] = heading
 u["altitude"] = lerpf(float(u.get("altitude",CRUISE_HEIGHT)),alt,minf(1.0,dt*4.5))
 u["air_phase"] = phase
