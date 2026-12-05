extends Node3D
## Presentation only: interpolated movement and visible shot messages drive the rig.
const ROOT := "res://game/assets/infantry/"
const ARMED_KINDS := ["infantry","grenadier"]
const IDLE := &"Idle"
const RUN := &"Run"
const FIRE := &"Fire"
static var _scenes: Dictionary = {}
var player: AnimationPlayer
var skeleton: Skeleton3D
var clip: StringName = &""
var _last_shot: float = -INF
var _moving_for := 0.0
var _fire_for := 0.0
var _firing_at := Vector2.ZERO
var _bones: Dictionary = {}
var _terrain: Node3D
var _plant: Dictionary = {}
var _foot_corrections: Dictionary = {}
var _body_adjust := 0.0
var _asset: Node3D
var _foot_baseline: Dictionary = {}
var _motion_speed := 0.0
var _fire_age := 0.0
var _model_key := ""
static var _baselines: Dictionary = {}
var _held: Node3D
var _flash: MeshInstance3D
var _flash_for := 0.0
var _queued_advance := 0.0
var _queued_pose := 0.0
var _last_eval := true
var _mesh_parts: Array[MeshInstance3D] = []
var _shadow_active := true
var _proxy := false
var _cached_proxy: Dictionary = {}
const PROXY_BONES := ["hips","neck","head","leftarm","leftforearm","lefthand","rightarm","rightforearm","righthand","leftupleg","leftleg","leftfoot","rightupleg","rightleg","rightfoot"]

func configure(kind: String, variant: int) -> void:
 _model_key = "field_grenadier" if kind == "grenadier" else "field_rifleman"
 var source := _scene(_model_key)
 if source == null:
  return
 var asset := source.instantiate() as Node3D
 if asset == null:
  return
 asset.name = "Character"
 add_child(asset)
 _asset = asset
 player = _find_type(asset,"AnimationPlayer") as AnimationPlayer
 skeleton = _find_type(asset,"Skeleton3D") as Skeleton3D
 if not is_instance_valid(player) or not is_instance_valid(skeleton):
  return
 for obj in asset.find_children("*","MeshInstance3D",true,false):
  var mesh := obj as MeshInstance3D
  _mesh_parts.append(mesh)
  mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if OS.has_feature("mobile") else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
  if variant % 3 != 0:
   # Small uniform differences, never faction-coloured skin or full-body rings.
   for i in mesh.mesh.get_surface_count():
    var material := mesh.mesh.surface_get_material(i) as StandardMaterial3D
    if material == null or not (
      "Clothes" in material.resource_name or "Mil_Suit_R5" == material.resource_name):
     continue
    var adjusted := material.duplicate() as StandardMaterial3D
    adjusted.albedo_color = material.albedo_color.lerp(Color("#807965") if variant%3==1 else Color("#646d67"),0.22)
    mesh.set_surface_override_material(i,adjusted)
 player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
 for i in skeleton.get_bone_count():
  var key := skeleton.get_bone_name(i).to_lower().trim_prefix("mixamorig").trim_prefix(":").trim_prefix("_").get_slice("_",0)
  if not _bones.has(key):
   _bones[key] = i
 if _bones.has("righthand") and _bones.has("lefthand"):
  _attach_held(kind)
 for loop in [IDLE,RUN]:
  if player.has_animation(loop):
   player.get_animation(loop).loop_mode = Animation.LOOP_LINEAR
 _sample_feet()
 _play(IDLE,0.0)
 if player.has_animation(IDLE):
  player.advance(float(variant%7)*0.073)
 _pose(0.0)

static func _scene(key: String) -> PackedScene:
 if not _scenes.has(key):
  var path := ROOT+key+".glb"
  if ResourceLoader.exists(path):
   _scenes[key] = load(path) as PackedScene
 return _scenes.get(key)

static func _find_type(node: Node, type: String) -> Node:
 if node.is_class(type):
  return node
 for child in node.get_children():
  var found := _find_type(child,type)
  if found != null:
   return found
 return null

func _attach_held(kind: String) -> void:
 # Mock weapon silhouettes. The asset is strictly decorative and has no collision.
 var key := "prop_launcher" if kind=="grenadier" else "prop_rifle"
 var source := _scene(key)
 if source == null:
  return
 _held = Node3D.new()
 _held.name = "HeldProp"
 add_child(_held)
 var mesh := source.instantiate() as Node3D
 _held.add_child(mesh)
 # Forma mesh uses +X as its forward axis. The socket uses -Z.
 mesh.basis = Basis(Vector3.FORWARD,Vector3.UP,Vector3.RIGHT)
 var light := SphereMesh.new()
 light.radius = 0.026
 light.height = 0.052
 light.radial_segments = 5
 light.rings = 2
 var material := StandardMaterial3D.new()
 material.albedo_color = Color("#ffcf83")
 material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
 _flash = MeshInstance3D.new()
 _flash.name = "Flash"
 _flash.mesh = light
 _flash.material_override = material
 _flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
 _held.add_child(_flash)
 _flash.position = Vector3(0,0.021,-0.169)
 _flash.hide()

func _sample_feet() -> void:
 if _baselines.has(_model_key):
  _foot_baseline = _baselines[_model_key]
  return
 for state in [IDLE,RUN,FIRE]:
  if not player.has_animation(state):
   continue
  player.play(state,0.0)
  player.advance(0.0)
  var by_side: Dictionary = {}
  for i in range(24):
   player.seek(player.get_animation(state).length*.999*float(i)/23.0,true)
   skeleton.force_update_all_bone_transforms()
   for side in ["right","left"]:
    if _bones.has(side+"foot"):
     var p := _local_joint(int(_bones[side+"foot"]))
     by_side[side] = minf(float(by_side.get(side,INF)),p.y)
  _foot_baseline[state] = by_side
 player.stop()
 _baselines[_model_key] = _foot_baseline

func _local_joint(i: int) -> Vector3:
 return to_local(skeleton.to_global(skeleton.get_bone_global_pose(i).origin))

func _aim_joint(i: int, from: Vector3, to: Vector3) -> void:
 if from.length_squared()<0.0000001 or to.length_squared()<0.0000001:
  return
 var pose := skeleton.get_bone_global_pose(i)
 var spin := Quaternion(from.normalized(),to.normalized())
 skeleton.set_bone_global_pose(i,Transform3D(Basis(spin)*pose.basis,pose.origin))
 skeleton.force_update_all_bone_transforms()

func _chain(upper: int, mid: int, end: int, target_local: Vector3, pole_local: Vector3, preserve_end: bool = false) -> void:
 var sh := skeleton.get_bone_global_pose(upper).origin
 var el := skeleton.get_bone_global_pose(mid).origin
 var hand_pose := skeleton.get_bone_global_pose(end)
 var hand := hand_pose.origin
 var v := skeleton.to_local(to_global(target_local))-sh
 var pole := skeleton.to_local(to_global(pole_local))-sh
 var axis := v.normalized()
 var upper_len := sh.distance_to(el)
 var lower_len := el.distance_to(hand)
 if upper_len<0.0001 or lower_len<0.0001 or v.length_squared()<0.0000001:
  return
 var length := clampf(v.length(),absf(upper_len-lower_len)+0.001,upper_len+lower_len-0.002)
 var along := (upper_len*upper_len-lower_len*lower_len+length*length)/(2.0*length)
 var bend := (pole-axis*pole.dot(axis)).normalized()
 if bend.length_squared()<0.01:
  bend = axis.cross(Vector3.RIGHT).normalized()
 var elbow := sh+axis*along+bend*sqrt(maxf(0.0,upper_len*upper_len-along*along))
 var wrist := sh+axis*length
 _aim_joint(upper,el-sh,elbow-sh)
 var actual_elbow := skeleton.get_bone_global_pose(mid).origin
 var actual_hand := skeleton.get_bone_global_pose(end).origin
 _aim_joint(mid,actual_hand-actual_elbow,wrist-actual_elbow)
 if preserve_end:
  var finished := skeleton.get_bone_global_pose(end)
  finished.basis = hand_pose.basis
  skeleton.set_bone_global_pose(end,finished)
  skeleton.force_update_all_bone_transforms()

func _pose(dt: float) -> void:
 if skeleton == null:
  return
 skeleton.force_update_all_bone_transforms()
 _feet(dt)
 _arms(dt)

func _arms(dt: float) -> void:
 if not is_instance_valid(_held) or not _bones.has("rightforearm") or not _bones.has("leftforearm"):
  return
 var r := _local_joint(int(_bones.rightarm))
 var l := _local_joint(int(_bones.leftarm))
 var lateral := Vector3(0.0,0.0,1.0 if l.z>r.z else -1.0)
 var midpoint := (r+l)*0.5
 var lift := 0.0
 if clip == FIRE:
  lift = 0.055
 var swing := sin(player.current_animation_position*TAU) * (0.008 if clip==RUN else 0.003)
 var recoil := sin(clampf(_fire_age*15.0,0.0,PI))*0.012 if clip==FIRE else 0.0
 var heading := Vector3(1.0, -0.20 + lift*3.1,-lateral.z*0.16).normalized()
 _held.basis = Basis.looking_at(heading,Vector3.UP)
 _held.position = midpoint + Vector3(0.137-recoil,-0.073+lift+swing,0) - lateral*.039
 var primary := _held.position-Vector3.UP*.007
 var offhand := _held.position+heading*.059-Vector3.UP*.010+lateral*.014
 _chain(int(_bones.rightarm),int(_bones.rightforearm),int(_bones.righthand),primary,r-lateral*.13-Vector3.UP*.23)
 _chain(int(_bones.leftarm),int(_bones.leftforearm),int(_bones.lefthand),offhand,l+lateral*.16-Vector3.UP*.22)
 _flash_for = maxf(0.0,_flash_for-dt)
 if is_instance_valid(_flash):
  _flash.visible = _flash_for>0.0

func _feet(dt: float) -> void:
 var limits: Dictionary = _foot_baseline.get(clip,{})
 var idle: Dictionary = _foot_baseline.get(IDLE,{})
 var running := clip==RUN
 var ease := 1.0-exp(-minf(dt,0.06)*18.0)
 var floor_shift := 0.0
 if running and not limits.is_empty():
  for side in ["right","left"]:
   floor_shift += (float(idle.get(side,.050))-float(limits.get(side,.050)))*0.5
 _body_adjust = lerpf(_body_adjust,clampf(floor_shift,-.085,.085),ease)
 _asset.position.y = _body_adjust
 for side in ["right","left"]:
  if not _bones.has(side+"foot") or not _bones.has(side+"upleg") or not _bones.has(side+"leg"):
   continue
  var foot_id: int = _bones[side+"foot"]
  var foot := _local_joint(foot_id)
  var base: float = float(limits.get(side,0.050)) + _body_adjust
  var sole := clampf(float(idle.get(side,base))-0.001,0.023,0.057)
  var lift := maxf(0.0,foot.y-base)
  var location := to_global(foot)
  var plane := Vector2(location.x,location.z)
  var floor_height: float = _terrain.ground_height(plane) if is_instance_valid(_terrain) else global_position.y
  var handoff := 1.0-smoothstep(0.013,0.052,lift) if running else 1.0
  var target := location
  if running and _motion_speed>.11 and is_instance_valid(_terrain):
   if lift<0.020 and not _plant.has(side):
    _plant[side] = plane
   if _plant.has(side):
    var lock: Vector2 = _plant[side]
    if lift>0.066 or lock.distance_to(plane)>0.105:
     _plant.erase(side)
    else:
     var blend := handoff*0.82
     var anchored := plane.lerp(lock,blend)
     target.x = anchored.x
     target.z = anchored.y
     floor_height = _terrain.ground_height(anchored)
  else:
   _plant.erase(side)
  var surface_delta := clampf(floor_height+sole-location.y,-0.041,0.039)
  target.y += surface_delta*handoff
  var correction := to_local(target)-foot
  var previous: Vector3 = _foot_corrections.get(side,Vector3.ZERO)
  correction = previous.lerp(correction,ease)
  _foot_corrections[side] = correction
  if correction.length_squared()<0.000002:
   continue
  var knee := _local_joint(int(_bones[side+"leg"]))
  var thigh := _local_joint(int(_bones[side+"upleg"]))
  var outward := Vector3(0,0,(1.0 if side=="left" else -1.0)*.025)
  _chain(int(_bones[side+"upleg"]),int(_bones[side+"leg"]),foot_id,foot+correction,knee+(knee-thigh)*.08+Vector3.RIGHT*.065+outward,true)

func set_proxy(enabled: bool) -> void:
 if _proxy==enabled:
  return
 _proxy = enabled
 if is_instance_valid(_asset):
  _asset.visible = not enabled
 if is_instance_valid(_held):
  _held.visible = not enabled
 if enabled:
  _cached_proxy.clear()

func proxy_pose() -> Dictionary:
 if _cached_proxy.is_empty() and is_instance_valid(skeleton):
  for key in PROXY_BONES:
   if _bones.has(key):
    _cached_proxy[key] = _local_joint(int(_bones[key]))
 return _cached_proxy

func set_crowd_shadow(enabled: bool) -> void:
 if OS.has_feature("mobile") or enabled==_shadow_active:
  return
 _shadow_active = enabled
 for mesh in _mesh_parts:
  mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if enabled else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func tick(dt: float, speed: float, shot: Dictionary, land: Node3D = null, evaluate: bool = true) -> void:
 if not is_instance_valid(player):
  return
 var old_clip := clip
 _terrain = land
 _motion_speed = lerpf(_motion_speed,speed,minf(1.0,dt*15.0))
 _fire_for = maxf(0.0,_fire_for-dt)
 _fire_age += dt
 _moving_for = 0.15 if speed>0.075 else maxf(0.0,_moving_for-dt)
 if not shot.is_empty() and float(shot.get("shot_at",-INF))>_last_shot:
  _last_shot = float(shot.shot_at)
  _firing_at = shot.b
  if player.has_animation(FIRE):
   _fire_age = 0.0
   _fire_for = 0.34
   _flash_for = 0.075
   _play(FIRE,0.07,1.35)
 elif _fire_for<=0.0:
  _play(RUN if _moving_for>0.0 else IDLE,0.11)
 # Paths are authoritative, so cadence follows the shown speed rather than replacing unit movement.
 var playback := clampf(_motion_speed*1.28,0.72,2.38) if clip==RUN else 1.0
 if clip != old_clip:
  _queued_advance = 0.0
 _queued_advance = minf(_queued_advance+dt*playback,0.12)
 _queued_pose = minf(_queued_pose+dt,0.10)
 _last_eval = evaluate
 if evaluate:
  player.advance(_queued_advance)
  _queued_advance = 0.0
 elif is_instance_valid(_flash) and _fire_age>0.075:
  _flash.hide()

func update_pose(dt: float) -> void:
 if _last_eval:
  _pose(maxf(dt,_queued_pose))
  _cached_proxy.clear()
  _queued_pose = 0.0

func target_direction() -> Vector2:
 return _firing_at if _fire_for>0.0 else Vector2.INF

func _play(name: StringName, blend: float, speed: float = 1.0) -> void:
 if clip == name or not player.has_animation(name):
  return
 clip = name
 player.play(name,blend,speed)
