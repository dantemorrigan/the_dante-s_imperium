extends Node3D
## Distant characters stay 3D and follow the same animated joints as the near mesh.
const SEGMENTS := [
 ["hips","neck",.104,.094,"vest"],
 ["leftarm","leftforearm",.046,.044,"cloth"],["leftforearm","lefthand",.039,.037,"cloth"],
 ["rightarm","rightforearm",.046,.044,"cloth"],["rightforearm","righthand",.039,.037,"cloth"],
 ["leftupleg","leftleg",.049,.048,"cloth"],["leftleg","leftfoot",.037,.035,"cloth"],
 ["rightupleg","rightleg",.049,.048,"cloth"],["rightleg","rightfoot",.037,.035,"cloth"],
]
var _limbs: MultiMeshInstance3D
var _heads: MultiMeshInstance3D
var _shadows: MultiMeshInstance3D
var _parts := 0
var _caps := 0
var _shade := 0

func _ready() -> void:
 var body := CapsuleMesh.new()
 body.radial_segments = 6
 body.rings = 2
 body.radius = .12
 body.height = 1.0
 var head := SphereMesh.new()
 head.radial_segments = 6
 head.rings = 3
 head.radius = 1.0
 head.height = 2.0
 var color := StandardMaterial3D.new()
 color.vertex_color_use_as_albedo = true
 color.roughness = 0.94
 _limbs = _batch(body,color)
 _heads = _batch(head,color)
 var plane := PlaneMesh.new()
 var shade := ShaderMaterial.new()
 shade.shader = preload("res://game/field_shade.gdshader")
 _shadows = _batch(plane,shade,false)

func _batch(mesh: Mesh, material: Material, with_colors: bool = true) -> MultiMeshInstance3D:
 var mm := MultiMesh.new()
 mm.transform_format = MultiMesh.TRANSFORM_3D
 mm.use_colors = with_colors
 mm.mesh = mesh
 var batch := MultiMeshInstance3D.new()
 batch.multimesh = mm
 batch.material_override = material
 batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
 add_child(batch)
 return batch

func _reserve(batch: MultiMeshInstance3D, wanted: int) -> void:
 if wanted>batch.multimesh.instance_count:
  batch.multimesh.instance_count = maxi(32,wanted*2)

func start(count: int) -> void:
 _parts = 0
 _caps = 0
 _shade = 0
 if count>0:
  _reserve(_limbs,count*(SEGMENTS.size()+3))
  _reserve(_heads,count)
  _reserve(_shadows,count)

func _draw_segment(a: Vector3,b: Vector3,rx:float,rz:float,color: Color) -> void:
 var axis := b-a
 if axis.length_squared()<.00002:
  return
 var basis := Basis(Quaternion(Vector3.UP,axis.normalized()))*Basis.from_scale(Vector3(rx/.12,axis.length()+.059,rz/.12))
 _limbs.multimesh.set_instance_transform(_parts,Transform3D(basis,(a+b)*.5))
 _limbs.multimesh.set_instance_color(_parts,color)
 _parts += 1

func character(actor: Node3D, pose: Dictionary, kind: String) -> void:
 if pose.is_empty():
  return
 var dark := kind=="grenadier"
 var cloth := Color("#6a7259") if not dark else Color("#666454")
 var vest := Color("#3d493a") if not dark else Color("#4c4839")
 var helmet := Color("#67745a") if not dark else Color("#79715b")
 var frame := actor.global_transform
 for row in SEGMENTS:
  if pose.has(row[0]) and pose.has(row[1]):
   _draw_segment(frame*Vector3(pose[row[0]]),frame*Vector3(pose[row[1]]),row[2],row[3],vest if row[4]=="vest" else cloth)
 if pose.has("head"):
  var top: Vector3 = frame*Vector3(pose.head)+Vector3.UP*.036
  _heads.multimesh.set_instance_transform(_caps,Transform3D(frame.basis*Basis.from_scale(Vector3(.050,.065,.051)),top))
  _heads.multimesh.set_instance_color(_caps,helmet)
  _caps += 1
 for side in ["left","right"]:
  var key: String = side+"foot"
  if pose.has(key):
   var foot: Vector3 = frame*Vector3(pose[key])-Vector3.UP*.025
   _draw_segment(foot-frame.basis.x*.020,foot+frame.basis.x*.047,.033,.026,vest)
 if pose.has("lefthand") and pose.has("righthand"):
  var grip: Vector3 = frame*((Vector3(pose.lefthand)+Vector3(pose.righthand))*.5)
  _draw_segment(grip-frame.basis.x*.042,grip+frame.basis.x*.108,.023,.023,vest.darkened(.32))

func shadow(at: Vector3) -> void:
 var basis := Basis.from_scale(Vector3(.37,1.0,.37))
 _shadows.multimesh.set_instance_transform(_shade,Transform3D(basis,at+Vector3.UP*.018))
 _shade += 1

func finish() -> void:
 _limbs.multimesh.visible_instance_count = _parts
 _heads.multimesh.visible_instance_count = _caps
 _shadows.multimesh.visible_instance_count = _shade
