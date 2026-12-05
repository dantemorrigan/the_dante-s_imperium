extends Node3D
## Visual-only client representation. The authoritative state stays two-dimensional.

const MESH_PATH := "res://game/assets/meshes/"
const TEAM := [Color("#56bcff"),Color("#e87478"),Color("#eab76b"),Color("#5ed5a7")]
const FOOTPRINTS := {"armor":0.84,"air":1.03,"helicopter":1.08,"capital":1.22,"city":0.83,"factory":0.87,"hangar":0.96}
var _scenes: Dictionary = {}
var _entries: Dictionary = {}
var _marker_colors: Array[StandardMaterial3D] = []
var _ring: TorusMesh
var _mat_cache: Dictionary = {}

func _ready() -> void:
 for key in ["armor","air","helicopter","capital","factory","hangar"]:
  var path: String = MESH_PATH+key+".glb"
  if ResourceLoader.exists(path):
   _scenes[key] = load(path) as PackedScene
 _ring = TorusMesh.new()
 _ring.inner_radius = 0.39
 _ring.outer_radius = 0.445
 _ring.rings = 24
 _ring.ring_segments = 8
 for c in TEAM+[Color("#9eb4bf")]:
  var m: StandardMaterial3D = _material(c)
  m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
  _marker_colors.append(m)

func sync(state: Dictionary, sim, dt: float) -> void:
 if not is_inside_tree() or _marker_colors.is_empty():
  return
 var keep: Dictionary = {}
 for u in state.get("units",[]):
  var id: String = "u%s" % u.id
  var p: Vector2 = u.p
  var kind: String = str(u.kind)
  var pos := Vector3(p.x,1.08 if kind in ["air","helicopter"] else 0.0,p.y)
  var node: Node3D = _spawn(id,kind,pos,true)
  var previous: Vector3 = node.position
  var delta: Vector3 = pos-previous
  var k: float = minf(1.0,dt*13.0)
  node.position = pos if delta.length_squared()>16.0 else previous.lerp(pos,k)
  if Vector2(delta.x,delta.z).length_squared()>0.0003:
   var a := atan2(-delta.z,delta.x)
   var model: Node3D = node.get_node("Model")
   model.rotation.y = lerp_angle(model.rotation.y,a,minf(1.0,dt*8.0))
  _set_marker(node,int(u.f))
  keep[id] = true
 var cities: Array = state.get("sites",[])
 for i in cities.size():
  var data: Dictionary = cities[i]
  var p := Vector2(data.p)+Vector2(0.5,0.5)
  var id: String = "c%d" % i
  var node: Node3D = _spawn(id,"capital" if data.get("is_capital",i<4) else "city",Vector3(p.x,0,p.y),false)
  node.position = Vector3(p.x,0,p.y)
  _set_marker(node,int(data.f))
  keep[id] = true
 for b in state.get("build",[]):
  var id: String = "b%s" % b.p
  var p := Vector2(b.p)+Vector2(0.5,0.5)
  var node: Node3D = _spawn(id,str(b.kind),Vector3(p.x,0,p.y),false)
  var model: Node3D = node.get_node("Model")
  model.scale = Vector3(1.0,clampf(float(b.ready),0.25,1.0),1.0)
  _set_marker(node,int(b.f))
  keep[id] = true
 for id in _entries.keys():
  if not keep.has(id):
   var node: Node3D = _entries[id]
   remove_child(node)
   node.queue_free()
   _entries.erase(id)

func _spawn(id: String, kind: String, pos: Vector3, moving: bool) -> Node3D:
 if _entries.has(id):
  var old: Node3D = _entries[id]
  if old.get_meta("kind")==kind:
   return old
  remove_child(old)
  old.queue_free()
 var node := Node3D.new()
 node.set_meta("kind",kind)
 node.position = pos
 add_child(node)
 var model := Node3D.new()
 model.name = "Model"
 node.add_child(model)
 var scene: PackedScene = _scenes.get("capital" if kind=="city" else kind)
 if scene != null:
  var asset := scene.instantiate() as Node3D
  if asset:
   model.add_child(asset)
   var bounds: AABB = _aabb(asset,Transform3D.IDENTITY)
   var target: float = FOOTPRINTS.get(kind,0.83)
   var factor := target/maxf(0.001,maxf(bounds.size.x,bounds.size.z))
   asset.position = Vector3(-bounds.get_center().x,-bounds.position.y,-bounds.get_center().z)*factor
   asset.scale = Vector3.ONE*factor
   _force_mesh_color(asset)
 else:
  _placeholder(model,kind)
 var marker := MeshInstance3D.new()
 marker.name = "Team"
 marker.mesh = _ring
 marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
 marker.position.y = -1.02 if kind in ["air","helicopter"] else 0.05
 if not moving:
  marker.scale *= 1.18
 node.add_child(marker)
 _entries[id] = node
 return node

func _set_marker(node: Node3D, team: int) -> void:
 var marker := node.get_node("Team") as MeshInstance3D
 marker.material_override = _marker_colors[team if team>=0 and team<4 else 4]

func _aabb(node: Node3D, parent_xform: Transform3D) -> AABB:
 var current: Transform3D = parent_xform*node.transform
 var result := AABB()
 if node is MeshInstance3D and node.mesh != null:
  result = current*node.get_aabb()
 for child in node.get_children():
  if child is Node3D:
   var next := _aabb(child,current)
   if next.has_volume():
    result = next if not result.has_volume() else result.merge(next)
 return result

func _force_mesh_color(node: Node3D) -> void:
 # Imported GLB uses its own materials, while dynamic faction color remains on the rings.
 if node is MeshInstance3D:
  node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
 for child in node.get_children():
  if child is Node3D:
   _force_mesh_color(child)

func _material(c: Color) -> StandardMaterial3D:
 var m := StandardMaterial3D.new()
 m.albedo_color = c
 m.roughness = 0.78
 return m

func _box(parent: Node3D, size: Vector3, at: Vector3, color: Color) -> void:
 var b := BoxMesh.new()
 b.size = size
 var mesh := MeshInstance3D.new()
 mesh.mesh = b
 mesh.position = at
 if not _mat_cache.has(color):
  _mat_cache[color] = _material(color)
 mesh.material_override = _mat_cache[color]
 parent.add_child(mesh)

func _placeholder(model: Node3D, kind: String) -> void:
 match kind:
  "wall":
   _box(model,Vector3(0.92,0.24,0.24),Vector3(0,0.12,0),Color("#42515c"))
   for x in [-0.31,0.0,0.31]:
    _box(model,Vector3(0.17,0.11,0.26),Vector3(x,0.295,0),Color("#93a1a0"))
  "rig":
   _box(model,Vector3(0.65,0.13,0.64),Vector3(0,0.065,0),Color("#3a4855"))
   _box(model,Vector3(0.28,0.58,0.29),Vector3(-0.15,0.37,0.10),Color("#7fa8aa"))
   _box(model,Vector3(0.21,0.36,0.22),Vector3(0.17,0.24,-0.06),Color("#c79551"))
  "market":
   _box(model,Vector3(0.73,0.30,0.60),Vector3(0,0.15,0),Color("#436278"))
   _box(model,Vector3(0.78,0.08,0.68),Vector3(0,0.34,0),Color("#779eab"))
   _box(model,Vector3(0.51,0.12,0.018),Vector3(0,0.19,-0.305),Color("#70cfd6"))
  _:
   _box(model,Vector3(0.59,0.33,0.50),Vector3(0,0.165,0),Color("#4f788a"))
