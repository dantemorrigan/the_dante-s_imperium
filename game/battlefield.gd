extends Node

const TerrainPath := "res://game/terrain_3d.gd"
const UnitsPath := "res://game/world_units_3d.gd"
const PITCH := deg_to_rad(37.0)
const LENS := 44.0
const BASE_DISTANCE := 17.0
const SMOOTHNESS := 15.0
var viewport: SubViewport
var surface: TextureRect
var camera: Camera3D
var terrain: Node3D
var pieces: Node3D
var stage: Node3D
var size_on_screen := Vector2(1440,900)
var active := false
var yaw := 0.0
var _focus := Vector2.INF
var _shown_focus := Vector2.INF
var _shown_yaw := 0.0
var _shown_zoom := 1.0
var _wanted_zoom := 1.0
var _usable := Rect2()
var _extent := Vector2.ZERO
var _last_frame := -1
var _smooth_anchor := Vector2.INF
var _smooth_pointer := Vector2.ZERO

func setup(parent: Node2D) -> void:
 viewport = SubViewport.new()
 viewport.size = Vector2i(1280,720)
 viewport.own_world_3d = true
 viewport.transparent_bg = false
 viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
 viewport.msaa_3d = Viewport.MSAA_DISABLED
 add_child(viewport)
 stage = Node3D.new()
 viewport.add_child(stage)
 camera = Camera3D.new()
 camera.projection = Camera3D.PROJECTION_PERSPECTIVE
 camera.fov = LENS
 camera.keep_aspect = Camera3D.KEEP_HEIGHT
 camera.near = 0.15
 camera.far = 220.0
 stage.add_child(camera)
 camera.current = true
 var env_node := WorldEnvironment.new()
 var env := Environment.new()
 env.background_mode = Environment.BG_COLOR
 env.background_color = Color("#273034")
 env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
 env.ambient_light_color = Color("#ced7dc")
 env.ambient_light_energy = 0.67
 env.ambient_light_sky_contribution = 0.0
 env_node.environment = env
 stage.add_child(env_node)
 var sun := DirectionalLight3D.new()
 sun.light_energy = 0.78
 sun.light_color = Color("#ece8dc")
 sun.rotation_degrees = Vector3(-48,-34,-10)
 sun.shadow_enabled = not OS.has_feature("mobile")
 sun.directional_shadow_max_distance = 74.0
 stage.add_child(sun)
 surface = TextureRect.new()
 surface.texture = viewport.get_texture()
 var grade := ShaderMaterial.new()
 grade.shader = preload("res://game/field_grade.gdshader")
 surface.material = grade
 surface.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
 surface.stretch_mode = TextureRect.STRETCH_SCALE
 surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
 surface.hide()
 parent.add_child(surface)
 if ResourceLoader.exists(TerrainPath):
  var source = load(TerrainPath)
  if source != null and source.can_instantiate():
   terrain = source.new()
   stage.add_child(terrain)
 if ResourceLoader.exists(UnitsPath):
  var source = load(UnitsPath)
  if source != null and source.can_instantiate():
   pieces = source.new()
   stage.add_child(pieces)

func set_active(on: bool) -> void:
 var was_active := active
 active = on and is_instance_valid(terrain) and is_instance_valid(pieces)
 if was_active and not active:
  pieces.sync({},null,0.0)
 surface.visible = active
 viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED

func rotate_by(delta: float) -> void:
 _smooth_anchor = Vector2.INF
 yaw = wrapf(yaw+delta,-PI,PI)

func reset_camera() -> void:
 _focus = Vector2.INF
 _shown_focus = Vector2.INF
 _smooth_anchor = Vector2.INF
 _shown_yaw = 0.0
 yaw = 0.0
 _wanted_zoom = 1.0
 _shown_zoom = 1.0

func focus_world(p: Vector2, snap := false) -> void:
 if not p.is_finite():
  return
 _smooth_anchor = Vector2.INF
 _focus = _bounded(p)
 if snap:
  _shown_focus = _focus
  _shown_yaw = yaw
  _shown_zoom = _wanted_zoom
  if active and _usable.has_area():
   _place(_shown_focus,_shown_yaw,_shown_zoom)

func pan_screen(by: Vector2) -> void:
 if not active or not _usable.has_area() or by.is_zero_approx():
  return
 _smooth_anchor = Vector2.INF
 var center: Vector2 = _usable.get_center()
 var delta: Vector2 = ground(center)-ground(center+by.limit_length(420.0))
 if delta.is_finite():
  _focus = _bounded(_focus+delta)

func zoom_about(value: float, point: Vector2) -> void:
 if not active or not _usable.has_area():
  return
 var next := clampf(value,1.0,2.85)
 if is_equal_approx(_wanted_zoom,next):
  return
 var anchor := ground(point)
 if not anchor.is_finite():
  return
 _smooth_anchor = anchor
 _smooth_pointer = point
 _wanted_zoom = next
 var old_transform := camera.transform
 _place(_focus,yaw,_wanted_zoom)
 var moved := ground(point)
 if moved.is_finite():
  _focus = _bounded(_focus+anchor-moved)
 camera.transform = old_transform

func _bounded(p: Vector2) -> Vector2:
 return _bounded_at(p,_wanted_zoom,yaw)

func _bounded_at(p: Vector2, camera_zoom: float, heading: float) -> Vector2:
 if _extent.x <= 0.0 or _extent.y <= 0.0:
  return p
 # Limit the *focus* by the approximate ground footprint at this zoom.
 # Roughly 45% of a half-footprint can still extend beyond an edge, so
 # border tiles are easy to reach without drifting into an empty apron.
 var half_lens := BASE_DISTANCE/clampf(camera_zoom,1.0,2.85)*tan(deg_to_rad(LENS/2.0))
 var aspect := clampf(size_on_screen.x/maxf(1.0,size_on_screen.y),1.0,2.4)
 var lateral := half_lens*aspect
 var longitudinal := half_lens/sin(PITCH)
 var sides := Vector2(lateral,longitudinal).rotated(heading)
 var delta := Vector2(-lateral,longitudinal).rotated(heading)
 var footprint := sides.abs().max(delta.abs())
 var margin := (footprint*0.52).clamp(Vector2.ONE,Vector2(7.7,7.7)).min(_extent*0.29)
 return p.clamp(margin,_extent-margin)

func _place(target: Vector2, angle: float, z: float) -> void:
 var flat := Vector3(sin(angle),0,cos(angle))
 var world := Vector3(target.x,0,target.y)
 var distance := BASE_DISTANCE/clampf(z,1,2.85)
 camera.position = world+(flat*cos(PITCH)+Vector3.UP*sin(PITCH))*distance
 camera.look_at(world,Vector3.UP)
 var virtual_pixel := 2.0*distance*tan(deg_to_rad(LENS/2.0))/maxf(1.0,size_on_screen.y)
 var offset := _usable.get_center()-size_on_screen/2.0
 camera.position += (camera.transform.basis.y*offset.y-camera.transform.basis.x*offset.x)*virtual_pixel

func frame_camera(sim, screen_size: Vector2, usable: Rect2, zoom: float, _shift: Vector2) -> void:
 if not active:
  return
 size_on_screen = screen_size
 _usable = usable
 _extent = Vector2(sim.width,sim.height)
 surface.size = screen_size
 var render_scale := 0.87 if OS.has_feature("mobile") else 1.0
 var desired := (screen_size*render_scale).round()
 var size_px := Vector2i(desired).max(Vector2i(8,8))
 if viewport.size != size_px:
  viewport.size = size_px
 _wanted_zoom = clampf(zoom,1.0,2.85)
 if not _focus.is_finite():
  _focus = _extent/2.0
 _focus = _bounded(_focus)
 if not _shown_focus.is_finite():
  _shown_focus = _focus
  _shown_yaw = yaw
  _shown_zoom = _wanted_zoom
 var frame := Engine.get_process_frames()
 if frame != _last_frame:
  _last_frame = frame
  var k := 1.0-exp(-SMOOTHNESS*minf(0.06,get_process_delta_time()))
  _shown_focus = _shown_focus.lerp(_focus,k)
  _shown_yaw = lerp_angle(_shown_yaw,yaw,k)
  _shown_zoom = lerpf(_shown_zoom,_wanted_zoom,k)
 _shown_focus = _bounded_at(_shown_focus,_shown_zoom,_shown_yaw)
 _place(_shown_focus,_shown_yaw,_shown_zoom)
 if _smooth_anchor.is_finite():
  var under := ground(_smooth_pointer)
  if under.is_finite():
   var corrected := _bounded_at(_shown_focus+_smooth_anchor-under,_shown_zoom,_shown_yaw)
   if corrected.distance_squared_to(_shown_focus)>0.000001:
    _shown_focus = corrected
    _place(_shown_focus,_shown_yaw,_shown_zoom)
  if absf(_shown_zoom-_wanted_zoom)<0.001:
   _smooth_anchor = Vector2.INF

func sync(state: Dictionary, sim, dt:float) -> void:
 if active:
  terrain.sync(state,sim)
  pieces.sync(state,sim,dt,terrain,camera)

func project(p: Vector2, above: float = 0.04) -> Vector2:
 return project_visual(Vector3(p.x,above,p.y))

func project_visual(p: Vector3) -> Vector2:
 if not active:
  return Vector2.ZERO
 if camera.is_position_behind(p):
  return Vector2(-100000,-100000)
 return camera.unproject_position(p)*size_on_screen/Vector2(viewport.size)

func ground(p: Vector2) -> Vector2:
 if not active:
  return Vector2.ZERO
 var screen := p*Vector2(viewport.size)/size_on_screen
 var pos := camera.project_ray_origin(screen)
 var dir := camera.project_ray_normal(screen)
 if dir.y >= -0.00001:
  return Vector2.INF
 var ray := pos+dir*(-pos.y/dir.y)
 return Vector2(ray.x,ray.z)

func ground_outline(cell: Vector2i) -> PackedVector2Array:
 if not active:
  return PackedVector2Array()
 var p := Vector2(cell)
 var result := PackedVector2Array()
 for offset in [Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.DOWN]:
  var corner: Vector2 = p+offset
  var point := Vector3(corner.x,0.04,corner.y)
  if camera.to_local(point).z >= -maxf(0.60,camera.near*3.0):
   return PackedVector2Array()
  var screen := project_visual(point)
  if not screen.is_finite():
   return PackedVector2Array()
  result.append(screen)
 return result
