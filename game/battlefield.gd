extends Node

const TerrainPath := "res://game/terrain_3d.gd"
const UnitsPath := "res://game/world_units_3d.gd"
const PITCH := deg_to_rad(42)
var viewport: SubViewport
var surface: TextureRect
var camera: Camera3D
var terrain: Node3D
var pieces: Node3D
var stage: Node3D
var size_on_screen := Vector2(1440,900)
var active := false
var yaw := 0.0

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
 camera.projection = Camera3D.PROJECTION_ORTHOGONAL
 camera.keep_aspect = Camera3D.KEEP_HEIGHT
 camera.near = 0.15
 camera.far = 220.0
 stage.add_child(camera)
 camera.current = true
 var env_node := WorldEnvironment.new()
 var env := Environment.new()
 env.background_mode = Environment.BG_COLOR
 env.background_color = Color("#263830")
 env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
 env.ambient_light_color = Color("#d0e3ff")
 env.ambient_light_energy = 0.51
 env.ambient_light_sky_contribution = 0.0
 env_node.environment = env
 stage.add_child(env_node)
 var sun := DirectionalLight3D.new()
 sun.light_energy = 0.83
 sun.light_color = Color("#fff1d2")
 sun.rotation_degrees = Vector3(-48,-34,-10)
 sun.shadow_enabled = not OS.has_feature("mobile")
 sun.directional_shadow_max_distance = 74.0
 stage.add_child(sun)
 surface = TextureRect.new()
 surface.texture = viewport.get_texture()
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
 yaw = wrapf(yaw+delta,-PI,PI)

func frame_camera(sim, screen_size: Vector2, usable: Rect2, zoom: float, shift: Vector2) -> void:
 if not active:
  return
 size_on_screen = screen_size
 surface.size = screen_size
 var render_scale := 0.87 if OS.has_feature("mobile") else 1.0
 var desired := (screen_size*render_scale).round()
 var size_px := Vector2i(desired).max(Vector2i(8,8))
 if viewport.size != size_px:
  viewport.size = size_px
 var sins := absf(sin(yaw))
 var coss := absf(cos(yaw))
 var span_x: float = sim.width*coss+sim.height*sins
 var span_y: float = (sim.width*sins+sim.height*coss)*sin(PITCH)
 var units_per_pixel := maxf(span_x/maxf(1,usable.size.x),span_y/maxf(1,usable.size.y))*1.035/zoom
 camera.size = units_per_pixel*screen_size.y
 var toward := Vector3(sin(yaw),0,cos(yaw))
 var right := Vector3(cos(yaw),0,-sin(yaw))
 var center := Vector3(sim.width/2.0,0,sim.height/2.0)
 var delta := usable.get_center()-screen_size/2.0+shift
 var target := center-right*delta.x*units_per_pixel-toward*delta.y*units_per_pixel/sin(PITCH)
 camera.position = target+toward*cos(PITCH)*68.0+Vector3.UP*sin(PITCH)*68.0
 camera.look_at(target,Vector3.UP)

func sync(state: Dictionary, sim, dt:float) -> void:
 if active:
  terrain.sync(state,sim)
  pieces.sync(state,sim,dt)

func project(p: Vector2, above: float = 0.04) -> Vector2:
 if not active:
  return Vector2.ZERO
 return camera.unproject_position(Vector3(p.x,above,p.y))*size_on_screen/Vector2(viewport.size)

func ground(p: Vector2) -> Vector2:
 if not active:
  return Vector2.ZERO
 var screen := p*Vector2(viewport.size)/size_on_screen
 var pos := camera.project_ray_origin(screen)
 var dir := camera.project_ray_normal(screen)
 if absf(dir.y) < 0.00001:
  return Vector2(pos.x,pos.z)
 var ray := pos+dir*(-pos.y/dir.y)
 return Vector2(ray.x,ray.z)

func ground_outline(cell: Vector2i) -> PackedVector2Array:
 var p := Vector2(cell)
 return PackedVector2Array([project(p),project(p+Vector2.RIGHT),project(p+Vector2.ONE),project(p+Vector2.DOWN)])
