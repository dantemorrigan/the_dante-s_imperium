extends Node3D
## Presentation of already-visible air events. This layer never reads hidden state.
const AIR_KINDS := ["air","helicopter"]
const BASE_ALTITUDE := 1.08
var _strikes: Dictionary = {}
var _trail: CylinderMesh
var _flare: SphereMesh
var _ring: TorusMesh
var _hot: StandardMaterial3D
var _dust: StandardMaterial3D
var _edge: StandardMaterial3D

static func altitude(unit: Dictionary) -> float:
 return clampf(float(unit.get("altitude",BASE_ALTITUDE)),0.18,5.0)

static func animate(model: Node3D, unit: Dictionary, movement: Vector2, height_error: float, dt: float) -> void:
 var heading: Vector2 = unit.get("heading",movement)
 if not heading.is_finite() or heading.length_squared()<0.0003:
  heading = movement
 var orient := model.rotation
 var phase := str(unit.get("air_phase","cruise"))
 var turning := 0.0
 if heading.length_squared()>0.0003:
  var target := atan2(-heading.y,heading.x)
  turning = wrapf(target-orient.y,-PI,PI)
  orient.y = lerp_angle(orient.y,target,1.0-exp(-8.1*dt))
 var limit := 0.14 if unit.kind=="helicopter" else 0.42
 var roll := clampf(-turning*0.52,-limit,limit)
 var phase_tilt := -0.085 if phase=="strike" else (0.105 if phase=="egress" else 0.0)
 var pitch := clampf(height_error*0.12+phase_tilt,-0.23,0.23)
 var lean := 1.0-exp(-9.0*dt)
 orient.x = lerpf(orient.x,roll,lean)
 orient.z = lerpf(orient.z,pitch,lean)
 model.rotation = orient

func _ready() -> void:
 _trail = CylinderMesh.new()
 _trail.top_radius = 0.016
 _trail.bottom_radius = 0.027
 _trail.height = 1.0
 _trail.radial_segments = 5
 _flare = SphereMesh.new()
 _flare.radial_segments = 7
 _flare.rings = 4
 _flare.radius = 1.0
 _flare.height = 2.0
 _ring = TorusMesh.new()
 _ring.inner_radius = 0.89
 _ring.outer_radius = 1.0
 _ring.rings = 24
 _ring.ring_segments = 5
 _hot = _material(Color("#ffdf9a"))
 _dust = _material(Color("#9e653c"))
 _edge = _material(Color("#dba765"))

func _material(tint: Color) -> StandardMaterial3D:
 var material := StandardMaterial3D.new()
 material.albedo_color = tint
 material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
 return material

func _part(parent: Node3D, label: String, mesh: Mesh, material: Material) -> MeshInstance3D:
 var part := MeshInstance3D.new()
 part.name = label
 part.mesh = mesh
 part.material_override = material
 part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
 parent.add_child(part)
 return part

func _build(at: Vector3) -> Node3D:
 var strike := Node3D.new()
 add_child(strike)
 strike.position = at
 _part(strike,"Transit",_trail,_hot)
 _part(strike,"Flash",_flare,_hot)
 _part(strike,"Dust",_flare,_dust)
 _part(strike,"GroundPulse",_ring,_edge)
 return strike

func sync(effects: Array, land: Node3D) -> void:
 var seen: Dictionary = {}
 for effect in effects:
  if effect.get("kind")!="air_strike" or seen.size()>=14:
   continue
  var a: Vector2 = effect.get("a",Vector2.INF)
  var b: Vector2 = effect.get("b",Vector2.INF)
  var life: float = float(effect.get("life",0.0))
  if not a.is_finite() or not b.is_finite() or life<=0.0:
   continue
  var key := [a,b,effect.get("f",-1),effect.get("unit_id",-1)]
  if seen.has(key):
   continue
  seen[key] = true
  var surface_y: float = land.ground_height(b) if is_instance_valid(land) else 0.0
  var hit := Vector3(b.x,surface_y+0.07,b.y)
  var strike: Node3D = _strikes.get(key)
  if not is_instance_valid(strike):
   strike = _build(hit)
   _strikes[key] = strike
  var duration := maxf(0.1,float(effect.get("duration",0.64)))
  var age := clampf(1.0-life/duration,0.0,1.0)
  var origin := Vector3(a.x,clampf(float(effect.get("altitude",1.24)),0.28,5.0),a.y)-hit
  var transit := strike.get_node("Transit") as MeshInstance3D
  transit.visible = age<0.44
  if transit.visible:
   var lead := origin.lerp(Vector3.ZERO,clampf(age*3.1+0.18,0.0,1.0))
   var tail := origin.lerp(Vector3.ZERO,clampf(age*2.7-0.09,0.0,1.0))
   var segment := tail-lead
   transit.position = (lead+tail)*0.5
   var normal := segment.normalized() if segment.length_squared()>0.00001 else Vector3.UP
   transit.basis = Basis(Quaternion(Vector3.UP,normal)).scaled(Vector3(1.0,maxf(0.01,segment.length()),1.0))
  var flash := strike.get_node("Flash") as MeshInstance3D
  flash.visible = age>=0.21 and age<0.63
  flash.position.y = 0.08
  flash.scale = Vector3(0.31,0.24,0.31)*maxf(0.12,sin(clampf((age-0.21)*2.4,0.0,1.0)*PI))
  var dust := strike.get_node("Dust") as MeshInstance3D
  dust.visible = age>=0.35
  var spread := lerpf(0.06,0.39,smoothstep(0.35,0.85,age))*maxf(0.14,1.0-smoothstep(0.78,1.0,age))
  dust.position.y = spread*0.60
  dust.scale = Vector3(spread,spread*0.68,spread)
  var ring := strike.get_node("GroundPulse") as MeshInstance3D
  ring.visible = age>=0.28 and age<0.87
  var radius := lerpf(0.13,0.69,smoothstep(0.28,0.87,age))
  ring.scale = Vector3(radius,0.065,radius)
 for key in _strikes.keys():
  if not seen.has(key):
   var strike: Node3D = _strikes[key]
   remove_child(strike)
   strike.queue_free()
   _strikes.erase(key)
