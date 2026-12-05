extends RefCounted
## Pure scenery: stable across LAN clients, no physics and no influence on navigation.
const ROOT := "res://game/assets/field/"
const CARDS := preload("res://game/foliage_cards.gdshader")
const SHADOW := preload("res://game/field_shade.gdshader")
static var cache: Dictionary = {}

static func asset(key: String) -> Mesh:
 if cache.has(key):
  return cache[key]
 var scene := load(ROOT+key+".glb") as PackedScene
 if scene == null:
  return null
 var node := scene.instantiate()
 var found: Mesh = _find_mesh(node)
 node.free()
 if found != null:
  cache[key] = found
 return found

static func _find_mesh(node: Node) -> Mesh:
 if node is MeshInstance3D:
  return node.mesh
 for child in node.get_children():
  var result := _find_mesh(child)
  if result != null:
   return result
 return null

static func card(variant: int) -> Mesh:
 var key := "conifer_"+str(variant)
 if cache.has(key):
  return cache[key]
 var mat := ShaderMaterial.new()
 mat.shader = CARDS
 mat.set_shader_parameter("needles",load(ROOT+key+".webp"))
 var vertices := PackedVector3Array()
 var uv := PackedVector2Array()
 var indices := PackedInt32Array()
 var half_width: Array[float] = [0.49,0.46,0.35]
 for k in range(3):
  var direction := Vector3(cos(k*PI/3.0),0,sin(k*PI/3.0))
  var side := direction*half_width[variant]
  var top := Vector3(0,1.52,0)
  var skew := direction.cross(Vector3.UP)*(-0.19 if k%2 == 0 else 0.16)
  var j := vertices.size()
  vertices.append_array(PackedVector3Array([-side,side,top+side+skew,top-side+skew]))
  uv.append_array(PackedVector2Array([Vector2(0,1),Vector2(1,1),Vector2(1,0),Vector2(0,0)]))
  indices.append_array(PackedInt32Array([j,j+1,j+2,j,j+2,j+3]))
 var arrays := []
 arrays.resize(Mesh.ARRAY_MAX)
 arrays[Mesh.ARRAY_VERTEX] = vertices
 arrays[Mesh.ARRAY_TEX_UV] = uv
 arrays[Mesh.ARRAY_INDEX] = indices
 var mesh := ArrayMesh.new()
 mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
 mesh.surface_set_material(0,mat)
 cache[key] = mesh
 return mesh

static func batch(parent: Node3D, label: String, mesh: Mesh, transforms: Array[Transform3D], colors: PackedColorArray = PackedColorArray()) -> void:
 if mesh == null or transforms.is_empty():
  return
 var multimesh := MultiMesh.new()
 multimesh.transform_format = MultiMesh.TRANSFORM_3D
 multimesh.use_colors = colors.size() == transforms.size()
 multimesh.mesh = mesh
 multimesh.instance_count = transforms.size()
 for i in transforms.size():
  multimesh.set_instance_transform(i,transforms[i])
  if multimesh.use_colors:
   multimesh.set_instance_color(i,colors[i])
 var drawer := MultiMeshInstance3D.new()
 drawer.name = label
 drawer.multimesh = multimesh
 drawer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
 parent.add_child(drawer)

static func shadows(parent: Node3D, transforms: Array[Transform3D]) -> void:
 var pad := PlaneMesh.new()
 pad.size = Vector2.ONE
 var mat := ShaderMaterial.new()
 mat.shader = SHADOW
 mat.render_priority = -6
 pad.material = mat
 batch(parent,"BakedTreeShadows",pad,transforms)
