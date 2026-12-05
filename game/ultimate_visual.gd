extends Node3D
## Stylized local telegraph and arena burst. Renders filtered snapshots only.
var _active: Dictionary = {}
var _rim: TorusMesh
var _ball: SphereMesh
var _pointer: BoxMesh

func _ready() -> void:
 _rim = TorusMesh.new()
 _rim.inner_radius = 0.965
 _rim.outer_radius = 1.0
 _rim.rings = 48
 _rim.ring_segments = 5
 _ball = SphereMesh.new()
 _ball.radius = 1.0
 _ball.height = 2.0
 _ball.radial_segments = 10
 _ball.rings = 5
 _pointer = BoxMesh.new()
 _pointer.size = Vector3(1,1,1)

func _piece(parent: Node3D, label: String, mesh: Mesh) -> MeshInstance3D:
 var part := MeshInstance3D.new()
 part.name = label
 part.mesh = mesh
 part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
 var material := StandardMaterial3D.new()
 material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
 material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
 part.material_override = material
 parent.add_child(part)
 return part

func _tone(piece: MeshInstance3D, color: Color) -> void:
 var material := piece.material_override as StandardMaterial3D
 material.albedo_color = color

func _height(land: Node3D, point: Vector2) -> float:
 return float(land.ground_height(point)) if is_instance_valid(land) else 0.0

func _create(warning: bool) -> Node3D:
 var marker := Node3D.new()
 marker.name = "Warning" if warning else "ArenaBurst"
 add_child(marker)
 _piece(marker,"Boundary",_rim)
 _piece(marker,"Wave",_rim)
 if warning:
  for i in 8:
   _piece(marker,"Tick%d" % i,_pointer)
 else:
  _piece(marker,"Core",_ball)
  for i in 10:
   _piece(marker,"Cloud%d" % i,_ball)
 return marker

func _warning(marker: Node3D, age: float, radius: float, at: Vector2, land: Node3D) -> void:
 var boundary := marker.get_node("Boundary") as MeshInstance3D
 boundary.scale = Vector3(radius,0.12,radius)
 _tone(boundary,Color(0.98,0.46,0.21,0.72))
 var wave := marker.get_node("Wave") as MeshInstance3D
 var wave_radius := radius*lerpf(0.96,0.13,age)
 wave.scale = Vector3(wave_radius,0.09,wave_radius)
 _tone(wave,Color(0.98,0.68,0.36,0.45))
 for i in 8:
  var tick := marker.get_node("Tick%d" % i) as MeshInstance3D
  var heading := float(i)*TAU/8.0
  var offset := Vector2(cos(heading),sin(heading))*radius*0.99
  tick.position = Vector3(offset.x,_height(land,at+offset)-marker.position.y+0.19,offset.y)
  tick.rotation.y = -heading
  tick.scale = Vector3(0.38,0.14,0.085)
  _tone(tick,Color(1.0,0.65,0.31,0.78))

func _burst(marker: Node3D, age: float, radius: float) -> void:
 var boundary := marker.get_node("Boundary") as MeshInstance3D
 boundary.scale = Vector3(radius,0.14,radius)
 _tone(boundary,Color(0.98,0.56,0.31,0.28*(1.0-age)))
 var wave := marker.get_node("Wave") as MeshInstance3D
 var reach := radius * lerpf(0.08,1.04,smoothstep(0.0,0.68,age))
 wave.scale = Vector3(reach,0.24,reach)
 _tone(wave,Color(1.0,0.73,0.39,0.82*(1.0-smoothstep(0.12,0.78,age))))
 var core := marker.get_node("Core") as MeshInstance3D
 var pulse := radius * lerpf(0.08,0.31,smoothstep(0.0,0.33,age))
 core.scale = Vector3(pulse,0.54*pulse,pulse)
 core.position.y = pulse*0.12
 _tone(core,Color(1.0,0.76,0.48,0.72*(1.0-smoothstep(0.03,0.42,age))))
 for i in 10:
  var cloud := marker.get_node("Cloud%d" % i) as MeshInstance3D
  var heading := float(i)*TAU/10.0+0.17
  var out := radius*lerpf(0.14,0.76,smoothstep(0.0,0.86,age))*lerpf(0.73,1.0,float(i%3)/2.0)
  var size := radius*lerpf(0.07,0.24,smoothstep(0.03,0.57,age))
  var variation := float((i*7)%11)/10.0
  cloud.position = Vector3(cos(heading)*out,size*(0.39+variation*0.4),sin(heading)*out)
  cloud.scale = Vector3(size,size*(0.53+variation*0.32),size)
  _tone(cloud,Color(0.44+variation*0.16,0.31+variation*0.12,0.25,0.32*smoothstep(0.02,0.22,age)*(1.0-smoothstep(0.51,1.0,age))))

func sync(events: Array, land: Node3D) -> void:
 var seen: Dictionary = {}
 for event in events:
  var kind := str(event.get("kind",""))
  if kind not in ["nuke_warning","nuke"] or seen.size()>=4:
   continue
  var at: Vector2 = event.get("b",event.get("a",Vector2.INF))
  var life := float(event.get("life",0.0))
  if not at.is_finite() or life<=0.0:
   continue
  var key := [kind,at,event.get("f",-1)]
  if seen.has(key):
   continue
  seen[key] = true
  var warning := kind=="nuke_warning"
  var marker: Node3D = _active.get(key)
  if not is_instance_valid(marker):
   marker = _create(warning)
   _active[key] = marker
  marker.position = Vector3(at.x,_height(land,at)+0.13,at.y)
  var duration := maxf(0.1,float(event.get("duration",2.3 if warning else 3.2)))
  var age := clampf(1.0-life/duration,0.0,1.0)
  var radius := clampf(float(event.get("radius",6.6)),0.3,25.0)
  if warning:
   _warning(marker,age,radius,at,land)
  else:
   _burst(marker,age,radius)
 for key in _active.keys():
  if not seen.has(key):
   var marker: Node3D = _active[key]
   remove_child(marker)
   marker.queue_free()
   _active.erase(key)
