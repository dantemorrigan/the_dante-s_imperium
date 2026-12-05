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
  if pos.distance_to(anchor)<0.80:
   u["air_hold"] = true
  if bool(u.get("air_hold",true)):
   var arm := pos-anchor
   if arm.length_squared()<.04:
    arm = -heading
   goal = anchor+arm.normalized().rotated((1.0 if wing%2==0 else -1.0)*.63)*(1.12+float(wing%4)*0.22)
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
 goal = goal.clamp(lo,hi)
 if pos.x<.66 or pos.y<.66 or pos.x>hi.x-.23 or pos.y>hi.y-.23:
  goal = goal.clamp(Vector2(1.0,1.0),hi-Vector2(.58,.58))
 var direction := pos.direction_to(goal)
 if direction.length_squared()>0.01:
  heading = Vector2.from_angle(lerp_angle(heading.angle(),direction.angle(),clampf(dt*(7.1 if phase=="strike" else 5.3),0.0,1.0)))
 u.p = (pos+heading*speed*dt*(1.12 if phase=="egress" else 1.0)).clamp(lo,hi)
 u["heading"] = heading
 u["altitude"] = lerpf(float(u.get("altitude",CRUISE_HEIGHT)),alt,minf(1.0,dt*4.5))
 u["air_phase"] = phase
