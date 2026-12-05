extends Node3D
## Visual-only client representation. The authoritative state stays two-dimensional.

const Infantry := preload("res://game/infantry_actor.gd")
const CrowdVisual := preload("res://game/infantry_crowd.gd")
var _crowd: CrowdVisual
const AirVisual := preload("res://game/air_visual.gd")
const UltimateVisual := preload("res://game/ultimate_visual.gd")
var _air_fx: AirVisual
var _ultimate_fx: UltimateVisual
const MESH_PATH := "res://game/assets/meshes/"
const TEAM := [Color("#56bcff"),Color("#e87478"),Color("#eab76b"),Color("#5ed5a7")]
const FOOTPRINTS := {"armor":0.84,"air":1.03,"helicopter":1.08,"capital":1.22,"city":0.83,"factory":0.87,"hangar":0.96,"resource_fuel":0.76,"resource_alloy":0.65,"resource_credits":0.76,"silo":1.09,"wall":0.91,"market":0.94,"rig":0.83,"ruin":0.83}
const FIELD := "res://game/assets/field/"
const BODY_ASSETS := {"capital":"command_center","city":"service_hut","factory":"industrial_factory","hangar":"industrial_hangar","resource_fuel":"fuel_tank","resource_alloy":"pallets","resource_credits":"container","silo":"strategic_center","barracks":"infantry_barracks","market":"container","rig":"fuel_tank","wall":"barrier","ruin":"rubble"}
var _scenes: Dictionary = {}
var _entries: Dictionary = {}
var _marker_colors: Array[StandardMaterial3D] = []
var _ring: TorusMesh
var _mat_cache: Dictionary = {}
var _vehicle_materials: Dictionary = {}
var _selected: Dictionary = {}
var _selection_ring: TorusMesh
var _selection_mat: StandardMaterial3D
var _visual_frame := 0
var _in_crowd := false

func _ready() -> void:
 _crowd = CrowdVisual.new()
 _crowd.name = "DistantInfantry"
 add_child(_crowd)
 _air_fx = AirVisual.new()
 _air_fx.name = "AirEffects"
 add_child(_air_fx)
 _ultimate_fx = UltimateVisual.new()
 _ultimate_fx.name = "UltimateEffects"
 add_child(_ultimate_fx)
 for key in ["armor","air","helicopter"]:
  var path: String = MESH_PATH+key+".glb"
  if ResourceLoader.exists(path):
   _scenes[key] = load(path) as PackedScene
 for key in BODY_ASSETS:
  var path: String = FIELD+BODY_ASSETS[key]+".glb"
  if ResourceLoader.exists(path):
   _scenes[key] = load(path) as PackedScene
 _ring = TorusMesh.new()
 _ring.inner_radius = 0.39
 _ring.outer_radius = 0.445
 _ring.rings = 24
 _ring.ring_segments = 8
 _selection_ring = TorusMesh.new()
 _selection_ring.inner_radius = 0.465
 _selection_ring.outer_radius = 0.505
 _selection_ring.rings = 32
 _selection_ring.ring_segments = 6
 _selection_mat = _material(Color("#f7f5d0"))
 _selection_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
 for c in TEAM+[Color("#9eb4bf")]:
  var m: StandardMaterial3D = _material(c)
  m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
  _marker_colors.append(m)

func set_selected(ids: Array) -> void:
 var next: Dictionary = {}
 for id in ids:
  next[int(id)] = true
 if next == _selected:
  return
 _selected = next
 for name in _entries:
  var entry: Node3D = _entries[name]
  if entry.has_meta("unit_id"):
   _update_selection(entry,int(entry.get_meta("unit_id")))

func offscreenculling_guard(onscreen: bool, range_squared: float, cutoff: float, existing: bool) -> bool:
 var threshold := cutoff-0.6 if existing else cutoff+0.6
 return onscreen and range_squared>threshold*threshold

func visual_position(id: int, fallback: Vector2) -> Vector3:
 var entry: Node3D = _entries.get("u%s" % id)
 return entry.position if is_instance_valid(entry) else Vector3(fallback.x,0.0,fallback.y)

func _update_selection(node: Node3D, id: int) -> void:
 var marker := node.get_node_or_null("Selected") as MeshInstance3D
 if marker != null:
  marker.visible = _selected.has(id)

func sync(state: Dictionary, sim, dt: float, land: Node3D = null, view_camera: Camera3D = null) -> void:
 if not is_inside_tree() or _marker_colors.is_empty():
  return
 _visual_frame = (_visual_frame+1)%12000
 var units: Array = state.get("units",[])
 var infantry_total := 0
 for u in units:
  if u.kind in Infantry.ARMED_KINDS:
   infantry_total += 1
 _in_crowd = infantry_total>17 if _in_crowd else infantry_total>22
 if view_camera == null:
  view_camera = get_viewport().get_camera_3d()
 var safe_screen := Rect2()
 if is_instance_valid(view_camera):
  safe_screen = view_camera.get_viewport().get_visible_rect().grow(80.0)
 # An entire selected army must not force dozens of expensive near meshes at once.
 var cap_detail := infantry_total>48 and is_instance_valid(view_camera)
 var detailed := {}
 if cap_detail:
  var ranked: Array = []
  for u in units:
   if u.kind not in Infantry.ARMED_KINDS:
    continue
   var anchor := Vector3(u.p.x,.3,u.p.y)
   if view_camera.is_position_behind(anchor) or not safe_screen.has_point(view_camera.unproject_position(anchor)):
    continue
   var distance := view_camera.global_position.distance_squared_to(anchor)
   var existing: Node3D = _entries.get("u%s" % u.id)
   var stable: float = 1.5 if is_instance_valid(existing) and not existing.get_meta("rig_proxy",true) else 0.0
   ranked.append([distance-stable-(2.0 if _selected.has(int(u.id)) else 0.0),int(u.id)])
  ranked.sort_custom(func(a,b):return a[0]<b[0])
  for i in range(mini(16,ranked.size())):
   detailed[ranked[i][1]]=true
 _crowd.start(infantry_total if _in_crowd else 0)
 var keep: Dictionary = {}
 var shots: Dictionary = {}
 for effect in state.get("fx",[]):
  if not effect.has("unit_id"):
   continue
  var unit: int = int(effect.unit_id)
  if not shots.has(unit) or float(effect.shot_at)>float(shots[unit].shot_at):
   shots[unit] = effect
 for u in units:
  var id: String = "u%s" % u.id
  var p: Vector2 = u.p
  var kind: String = str(u.kind)
  var airborne := kind in AirVisual.AIR_KINDS
  var y: float = AirVisual.altitude(u) if airborne else 0.0
  if kind in Infantry.ARMED_KINDS and is_instance_valid(land):
   y = land.ground_height(p)
  var pos := Vector3(p.x,y,p.y)
  var node: Node3D = _spawn(id,kind,pos,true)
  if not node.has_meta("unit_id"):
   node.set_meta("unit_id",int(u.id))
   _update_selection(node,int(u.id))
  var previous: Vector3 = node.position
  var delta: Vector3 = pos-previous
  var k: float = minf(1.0,dt*13.0)
  node.position = pos if delta.length_squared()>16.0 else previous.lerp(pos,k)
  var heading := Vector2(delta.x,delta.z)
  var model: Node3D = node.get_node("Model")
  var actor := model.get_node_or_null("InfantryRig")
  var proxy := false
  var contact_shadow := false
  if actor != null:
   var speed := Vector2(node.position.x-previous.x,node.position.z-previous.z).length()/maxf(dt,0.00001)
   var unit_id := int(u.id)
   var shot: Dictionary = shots.get(unit_id,{})
   var onscreen := true
   if is_instance_valid(view_camera):
    var anchor := node.global_position+Vector3.UP*.3
    onscreen = not view_camera.is_position_behind(anchor) and safe_screen.has_point(view_camera.unproject_position(anchor))
   var shown_before := bool(node.get_meta("rig_onscreen",false))
   node.set_meta("rig_onscreen",onscreen)
   var focus := _selected.has(unit_id)
   if _in_crowd and is_instance_valid(view_camera):
    var distance := view_camera.global_position.distance_squared_to(node.global_position)
    var cutoff := 11.8 if focus else 10.1
    proxy = offscreenculling_guard(onscreen,distance,cutoff,bool(node.get_meta("rig_proxy",false)))
   if cap_detail and onscreen and not detailed.has(unit_id):
    proxy=true
   node.set_meta("rig_proxy",proxy)
   actor.set_proxy(proxy)
   contact_shadow = _in_crowd and onscreen
   actor.set_crowd_shadow(not _in_crowd and onscreen)
   # Keep selected units and moments of visible contact at full pose cadence.
   # Spread everyone else's IK over two updates instead of one large wave.
   var priority := _selected.has(unit_id) or not shot.is_empty() or not shown_before
   var evaluate := onscreen and (not _in_crowd or priority or (unit_id+_visual_frame)%2==0)
   actor.tick(dt,speed,shot,land,evaluate)
   var target: Vector2 = actor.target_direction()
   if target.is_finite():
    heading = target-Vector2(node.position.x,node.position.z)
  if airborne:
   AirVisual.animate(model,u,heading,delta.y,dt)
   var ground: float = land.ground_height(p) if is_instance_valid(land) else 0.0
   var marker := node.get_node("Team") as Node3D
   var selected := node.get_node("Selected") as Node3D
   marker.position.y = ground-node.position.y+0.10
   selected.position.y = marker.position.y+0.006
  elif heading.length_squared()>0.0003:
   var a := atan2(-heading.y,heading.x)
   model.rotation.y = lerp_angle(model.rotation.y,a,minf(1.0,dt*(20.0 if actor!=null else 8.0)))
  if actor != null:
   actor.update_pose(dt)
   if proxy:
    _crowd.character(actor,actor.proxy_pose(),kind)
   if contact_shadow:
    _crowd.shadow(node.position)
  _set_marker(node,int(u.f))
  keep[id] = true
 _crowd.finish()
 _air_fx.sync(state.get("fx",[]),land)
 _ultimate_fx.sync(state.get("fx",[]),land)
 var cities: Array = state.get("sites",[])
 for i in cities.size():
  var data: Dictionary = cities[i]
  if data.get("destroyed",false):
   continue
  var p := Vector2(data.p)+Vector2(0.5,0.5)
  var id: String = "c%d" % i
  var node: Node3D = _spawn(id,"capital" if data.get("is_capital",i<4) else "city",Vector3(p.x,0,p.y),false)
  node.position = Vector3(p.x,0,p.y)
  _set_marker(node,int(data.f))
  keep[id] = true
 var wall_tiles := {}
 for piece in state.get("build",[]):
  if piece.kind=="wall":
   wall_tiles[piece.p]=piece.f
 for b in state.get("build",[]):
  var id: String = "b%s" % b.p
  var p := Vector2(b.p)+Vector2(0.5,0.5)
  var node: Node3D = _spawn(id,str(b.kind),Vector3(p.x,0,p.y),false)
  var model: Node3D = node.get_node("Model")
  model.scale = Vector3(1.0,clampf(float(b.ready),0.25,1.0),1.0)
  if b.kind=="wall":
   _orient_wall(model,b,wall_tiles)
  _set_marker(node,int(b.f))
  keep[id] = true
 for rubble in state.get("ruins",[]):
  if not (rubble is Dictionary) or not (rubble.get("p") is Vector2i or rubble.get("p") is Vector2):
   continue
  var cell := Vector2i(rubble.p)
  var center := Vector2(cell)+Vector2(0.5,0.5)
  var spread := 0.62 if str(rubble.get("kind")) in ["wall","aa","mg"] else 1.0
  var debris_count := 2 if spread<1.0 else 3
  for i in debris_count:
   var id := "debris%d:%d:%s" % [cell.x,cell.y,i]
   var phase := float(posmod(cell.x*19+cell.y*27+i*47,360))*PI/180.0
   var offset := (Vector2(cos(phase),sin(phase))*float(i)*0.18)*spread
   var p := center+offset
   var height: float = land.ground_height(p) if is_instance_valid(land) else 0.0
   var node := _spawn(id,"ruin",Vector3(p.x,height+0.026,p.y),false)
   var model := node.get_node("Model") as Node3D
   model.rotation.y = phase
   model.scale = Vector3.ONE*(0.68-float(i)*0.14)*spread
   keep[id] = true
 var resources = state.get("resource_sites",[])
 if resources is Dictionary:
  var converted: Array = []
  for key in resources:
   var entry = resources[key]
   if entry is Dictionary:
    var values: Dictionary = entry.duplicate()
    if not values.has("p") and (key is Vector2 or key is Vector2i):
     values["p"] = key
    converted.append(values)
   elif key is Vector2i or key is Vector2:
    converted.append({"p":key,"kind":str(entry)})
  resources = converted
 if resources is Array:
  for item in resources:
   var data: Dictionary = item if item is Dictionary else {"p":item}
   var at = data.get("p",data.get("pos",data.get("position")))
   if not (at is Vector2 or at is Vector2i):
    continue
   var p := Vector2(at)+Vector2(0.5,0.5)
   var type: String = str(data.get("kind",data.get("type","supply")))
   var id := "r%0.2f:%0.2f" % [p.x,p.y]
   var resource := _spawn(id,"resource_"+type,Vector3(p.x,0.05,p.y),false)
   var decoration := resource.get_node_or_null("Team") as MeshInstance3D
   if decoration != null:
    decoration.visible = false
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
 var scene: PackedScene = _scenes.get(kind)
 if kind in Infantry.ARMED_KINDS:
  var actor := Infantry.new()
  actor.name = "InfantryRig"
  model.add_child(actor)
  actor.configure(kind,int(id.trim_prefix("u")))
 elif scene != null:
  var asset := scene.instantiate() as Node3D
  if asset:
   model.add_child(asset)
   var bounds: AABB = _aabb(asset,Transform3D.IDENTITY)
   var target: float = FOOTPRINTS.get(kind,0.83)
   var factor := target/maxf(0.001,maxf(bounds.size.x,bounds.size.z))
   asset.position = Vector3(-bounds.get_center().x,-bounds.position.y,-bounds.get_center().z)*factor
   asset.scale = Vector3.ONE*factor
   _finish_materials(asset,kind in ["armor","air","helicopter"])
 else:
  _placeholder(model,kind)
 if kind=="ruin":
  _entries[id] = node
  return node
 var marker := MeshInstance3D.new()
 marker.name = "Team"
 marker.mesh = _ring
 marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
 marker.position.y = -0.98 if kind in ["air","helicopter"] else 0.10
 if kind in Infantry.ARMED_KINDS:
  marker.scale *= 0.76
  marker.position.y = 0.037
 if not moving:
  marker.scale *= 1.18
 node.add_child(marker)
 if moving:
  var selected := MeshInstance3D.new()
  selected.name = "Selected"
  selected.mesh = _selection_ring
  selected.material_override = _selection_mat
  selected.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
  selected.position.y = marker.position.y+0.006
  selected.scale = marker.scale
  selected.visible = false
  node.add_child(selected)
 _entries[id] = node
 return node

func _orient_wall(model: Node3D, piece: Dictionary, walls: Dictionary) -> void:
 var at: Vector2i = piece.p
 var horizontal: bool = walls.get(at+Vector2i.LEFT,-1)==piece.f or walls.get(at+Vector2i.RIGHT,-1)==piece.f
 var vertical: bool = walls.get(at+Vector2i.UP,-1)==piece.f or walls.get(at+Vector2i.DOWN,-1)==piece.f
 model.rotation.y = PI*.5 if vertical and not horizontal else 0.0
 var branch := model.get_node_or_null("CornerArm") as Node3D
 if horizontal and vertical and branch==null and _scenes.has("wall") and model.get_child_count()>0:
  var main_arm := model.get_child(0) as Node3D
  if main_arm:
   branch=main_arm.duplicate() as Node3D
   branch.name="CornerArm"
   branch.rotation.y=PI*.5
   model.add_child(branch)
 if branch:
  branch.visible=horizontal and vertical

func _set_marker(node: Node3D, team: int) -> void:
 if node.get_meta("team",-2)==team:
  return
 node.set_meta("team",team)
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

func _finish_materials(node: Node3D, vehicle: bool) -> void:
 if node is MeshInstance3D and node.mesh != null:
  node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
  if vehicle:
   for i in node.mesh.get_surface_count():
    var source := node.mesh.surface_get_material(i) as StandardMaterial3D
    if source == null:
     continue
    var id := source.get_instance_id()
    if not _vehicle_materials.has(id):
     var weathered := source.duplicate() as StandardMaterial3D
     var lightness := source.albedo_color.get_luminance()
     var coat := Color("#272c2a").lerp(Color("#747765"),pow(lightness,0.82))
     weathered.albedo_color = coat.lerp(source.albedo_color,0.11)
     weathered.roughness = 0.90
     weathered.metallic = 0.07
     _vehicle_materials[id] = weathered
    node.set_surface_override_material(i,_vehicle_materials[id])
 for child in node.get_children():
  if child is Node3D:
   _finish_materials(child,vehicle)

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
 if kind.begins_with("resource_"):
  _resource_prop(model,kind.trim_prefix("resource_"))
  return
 match kind:
  "aa","mg":
   _box(model,Vector3(.66,.09,.63),Vector3(0,.045,0),Color("#394349"))
   _box(model,Vector3(.52,.20,.49),Vector3(0,.19,0),Color("#6e7c7d"))
   if kind=="aa":
    var body := Node3D.new()
    body.rotation_degrees.z = 24
    body.position = Vector3(0,.34,0)
    model.add_child(body)
    _box(body,Vector3(.39,.21,.33),Vector3(0,0,0),Color("#879ba0"))
    _box(body,Vector3(.29,.11,.14),Vector3(.26,.02,0),Color("#5c717d"))
    _box(model,Vector3(.09,.37,.09),Vector3(-.25,.25,0),Color("#c6ae65"))
   else:
    _box(model,Vector3(.43,.11,.08),Vector3(.16,.33,0),Color("#31393d"))
    _box(model,Vector3(.19,.21,.48),Vector3(-.21,.32,0),Color("#838674"))
    _box(model,Vector3(.11,.23,.09),Vector3(.14,.28,-.20),Color("#c6ae65"))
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

func _resource_prop(model: Node3D, kind: String) -> void:
 _box(model,Vector3(.85,.10,.80),Vector3(0,.05,0),Color("#564f42"))
 if kind in ["oil","fuel","rig"]:
  for p in [Vector3(-.14,.20,-.13),Vector3(.17,.20,.10),Vector3(-.09,.20,.19)]:
   var drum := CylinderMesh.new()
   drum.top_radius = .105
   drum.bottom_radius = .105
   drum.height = .28
   drum.radial_segments = 8
   var item := MeshInstance3D.new()
   item.mesh = drum
   item.position = p
   var c := Color("#364956")
   if not _mat_cache.has(c):
    _mat_cache[c] = _material(c)
   item.material_override = _mat_cache[c]
   model.add_child(item)
   _box(model,Vector3(.24,.05,.024),p+Vector3(0,.10,.105),Color("#c99455"))
 else:
  _box(model,Vector3(.36,.22,.28),Vector3(-.17,.20,-.16),Color("#aa935e"))
  _box(model,Vector3(.30,.30,.34),Vector3(.16,.24,.14),Color("#a07c4b"))
  _box(model,Vector3(.30,.23,.23),Vector3(-.16,.19,.15),Color("#c5ac72"))
  for p in [Vector3(-.16,.225,.275),Vector3(.16,.285,.32),Vector3(-.17,.25,-.01)]:
   _box(model,Vector3(.205,.042,.016),p,Color("#dce6cd"))
