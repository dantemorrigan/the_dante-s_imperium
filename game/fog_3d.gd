extends Node3D
## Transparent ground veil; never writes depth or changes the rendered unit list.
const FogShader := preload("res://game/fog_3d.gdshader")
const VISIBILITY_LUT := [204,107,0]

var overlay: MeshInstance3D
var veil: ShaderMaterial
var mask: ImageTexture
var previous := PackedByteArray()
var dimensions := Vector2i.ZERO

func _ready() -> void:
 veil = ShaderMaterial.new()
 veil.shader = FogShader
 veil.render_priority = 12
 overlay = MeshInstance3D.new()
 overlay.name = "FogOfWarVeil"
 overlay.material_override = veil
 overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
 overlay.hide()
 add_child(overlay)

func sync(view: Dictionary, sim) -> void:
 if not is_instance_valid(overlay):
  return
 var vis: PackedByteArray = view.get("visibility",PackedByteArray())
 if sim == null or vis.is_empty() or vis.size() != sim.width*sim.height:
  overlay.hide()
  return
 var next := Vector2i(sim.width,sim.height)
 if next != dimensions:
  dimensions = next
  var plane := PlaneMesh.new()
  plane.size = Vector2(dimensions)
  overlay.mesh = plane
  overlay.position = Vector3(dimensions.x/2.0,0.123,dimensions.y/2.0)
  veil.set_shader_parameter("map_dimensions",Vector2(dimensions))
  previous = PackedByteArray()
  mask = null
 if vis != previous:
  previous = vis.duplicate()
  var alpha := PackedByteArray()
  alpha.resize(vis.size())
  for i in range(vis.size()):
   alpha[i] = VISIBILITY_LUT[clampi(vis[i],0,2)]
  var image := Image.create_from_data(dimensions.x,dimensions.y,false,Image.FORMAT_R8,alpha)
  if mask == null:
   mask = ImageTexture.create_from_image(image)
   veil.set_shader_parameter("fog_mask",mask)
  else:
   mask.update(image)
 overlay.show()
