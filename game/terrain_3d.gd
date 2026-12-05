extends Node3D
## Cheap 3D battlefield drawn in vertex-color batches. Cell x/y maps to world x/z.

const Scenery := preload("res://game/field_scenery.gd")
const MicroLandmarks := preload("res://game/micro_landmarks.gd")
const PROP_KEYS := ["barrier","container","fuel_tank","rubble","road_marker","pallets","service_hut","stump"]
const FACTIONS := [Color("#65caff"),Color("#fb6f77"),Color("#ffce6b"),Color("#78edb4")]
const MEADOW := Color("#6d6c5e")
const LOAM := Color("#5d594d")
const WOODS := Color("#434941")
const ROAD := Color("#716e64")
const WATER_Y := -0.22
var map_key := ""
var dimensions := Vector2i.ZERO
var tiles := PackedByteArray()
var owners := PackedInt32Array()
var static_root: Node3D
var overlay: MeshInstance3D
var border: MeshInstance3D
var flat: StandardMaterial3D
var alpha: StandardMaterial3D
var earth: ShaderMaterial
var pavement: ShaderMaterial
var vertices := PackedVector3Array()
var colors := PackedColorArray()
var rng := RandomNumberGenerator.new()
var micro_landmarks := MicroLandmarks.new()

func _ready() -> void:
 flat = _material(false)
 alpha = _material(true)
 earth = _surface_material("ground", true)
 pavement = _surface_material("asphalt", false)
 static_root = Node3D.new()
 static_root.name = "GroundAndScenery"
 add_child(static_root)
 overlay = _instance(self, "TerritoryWash", alpha)
 border = _instance(self, "BorderStroke", alpha)

func _material(translucent: bool) -> StandardMaterial3D:
 var m := StandardMaterial3D.new()
 m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
 m.cull_mode = BaseMaterial3D.CULL_DISABLED
 m.vertex_color_use_as_albedo = true
 if translucent:
  m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
 return m

func _surface_material(texture_name: String, ground: bool) -> ShaderMaterial:
 var mat := ShaderMaterial.new()
 mat.shader = preload("res://game/field_surface.gdshader")
 mat.set_shader_parameter("detail", load("res://game/assets/field/"+texture_name+".jpg"))
 mat.set_shader_parameter("is_ground", ground)
 mat.set_shader_parameter("detail_scale", 0.62 if ground else 1.45)
 return mat

func _instance(parent: Node3D, label: String, mat: Material) -> MeshInstance3D:
 var instance := MeshInstance3D.new()
 instance.name = label
 instance.material_override = mat
 instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
 parent.add_child(instance)
 return instance

func sync(state: Dictionary, sim) -> void:
 if not is_instance_valid(static_root):
  return
 var next_key := str(state.get("map_id",sim.map_id))
 var next_dimensions := Vector2i(sim.width,sim.height)
 var swapped := map_key != next_key or dimensions != next_dimensions
 if swapped:
  map_key = next_key
  dimensions = next_dimensions
  tiles = sim.terrain.duplicate()
  owners = PackedInt32Array()
  _build_land(sim)
 var territory: PackedInt32Array = state.get("owner",PackedInt32Array())
 if territory != owners:
  owners = territory.duplicate()
  _build_borders()
 micro_landmarks.sync_buildings(state.get("build",[]))

func _read(x: int, z: int) -> int:
 if x < 0 or z < 0 or x >= dimensions.x or z >= dimensions.y:
  return -1
 return tiles[z*dimensions.x+x]

func _owner(x: int, z: int) -> int:
 if x < 0 or z < 0 or x >= dimensions.x or z >= dimensions.y:
  return -1
 return owners[z*dimensions.x+x]

func _ground_color(x: int, z: int) -> Color:
 var cover := 0.0
 for dz in range(-1,1):
  for dx in range(-1,1):
   if _read(x+dx,z+dz) == 1:
    cover += 0.25
 var variation := 0.5+0.5*sin(float(x)*0.43+cos(float(z)*0.36))*cos(float(z)*0.38)
 return MEADOW.lerp(LOAM,variation*.74).lerp(WOODS,cover*.78)

func _land_quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,x: int,z: int) -> void:
 var ca := _ground_color(x,z)
 var cb := _ground_color(x+1,z)
 var cc := _ground_color(x+1,z+1)
 var cd := _ground_color(x,z+1)
 vertices.append_array(PackedVector3Array([a,b,c,a,c,d]))
 colors.append_array(PackedColorArray([ca,cb,cc,ca,cc,cd]))

func ground_height(p: Vector2) -> float:
 return _height(p.x,p.y)

func _height(x: float, z: float) -> float:
 return sin(x*0.52+cos(z*0.39))*cos(z*0.46)*0.041

func _surf(x: float, z: float, offset: float = 0.0) -> Vector3:
 return Vector3(x,_height(x,z)+offset,z)

func _tri(a: Vector3,b: Vector3,c: Vector3, color: Color) -> void:
 vertices.append(a)
 vertices.append(b)
 vertices.append(c)
 colors.append(color)
 colors.append(color)
 colors.append(color)

func _quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,color: Color) -> void:
 _tri(a,b,c,color)
 _tri(a,c,d,color)

func _take_mesh() -> ArrayMesh:
 if vertices.is_empty():
  return null
 var arrays: Array = []
 arrays.resize(Mesh.ARRAY_MAX)
 arrays[Mesh.ARRAY_VERTEX] = vertices
 arrays[Mesh.ARRAY_COLOR] = colors
 var mesh := ArrayMesh.new()
 mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
 vertices = PackedVector3Array()
 colors = PackedColorArray()
 return mesh

func _line(a: Vector2, b: Vector2, width: float, color: Color, lift: float) -> void:
 if a.is_equal_approx(b):
  return
 var n := (b-a).orthogonal().normalized()*width*0.5
 _quad(_surf(a.x+n.x,a.y+n.y,lift),_surf(b.x+n.x,b.y+n.y,lift),_surf(b.x-n.x,b.y-n.y,lift),_surf(a.x-n.x,a.y-n.y,lift),color)

func _road_curve(path: PackedVector2Array) -> PackedVector2Array:
 var result := PackedVector2Array()
 var center := Vector2(0.5,0.5)
 if path.size() < 2:
  return result
 result.append(path[0]+center)
 for i in range(1,path.size()-1):
  var prev := path[i-1]
  var at := path[i]
  var next := path[i+1]
  if (at-prev).dot(next-at) > 0.999:
   result.append(at+center)
   continue
  var before := at.lerp(prev,0.26)
  var after := at.lerp(next,0.26)
  result.append(before+center)
  for part in range(1,4):
   var t := part*0.25
   result.append(before.lerp(at,t).lerp(at.lerp(after,t),t)+center)
  result.append(after+center)
 result.append(path[path.size()-1]+center)
 return result

func _wet_near(x: int,z: int) -> bool:
 return _read(x-1,z)==2 or _read(x+1,z)==2 or _read(x,z-1)==2 or _read(x,z+1)==2

func _is_bridge(x: int,z: int) -> bool:
 if absi(x-dimensions.x/2) > 4:
  return false
 return (_read(x,z-1)==2 or _read(x,z-2)==2) and (_read(x,z+1)==2 or _read(x,z+2)==2)

func _build_land(sim) -> void:
 for child in static_root.get_children():
  static_root.remove_child(child)
  child.queue_free()
 rng.seed = 36007+dimensions.x*105
 var grass: Array[Vector3] = []
 var grass_scale: Array[float] = []
 var props: Dictionary = {}
 var reserved := {}
 for p in sim.sites:
  reserved[p] = true
 for point in (preload("res://game/maps.gd").DUEL if map_key == "duel" else preload("res://game/maps.gd").TEAMS).resources:
  reserved[point.p] = true
 var roads_tiles: Dictionary = {}
 var routes: Array[PackedVector2Array] = []
 for pair in sim.roads:
  var begin: Vector2i = sim.sites[pair[0]]
  var finish: Vector2i = sim.sites[pair[1]]
  var path: PackedVector2Array = sim.astar.get_point_path(begin,finish)
  routes.append(_road_curve(path))
  for i in range(path.size()-1):
   var a := Vector2i(path[i])
   var b := Vector2i(path[i+1])
   if not roads_tiles.has(a):
    roads_tiles[a] = []
   if not roads_tiles[a].has(b):
    roads_tiles[a].append(b)
   if not roads_tiles.has(b):
    roads_tiles[b] = []
 micro_landmarks.plan(map_key,self,reserved,roads_tiles,sim.capitals)
 for tile in micro_landmarks.cells:
  reserved[tile] = true
 for z in range(dimensions.y):
  for x in range(dimensions.x):
   var kind := _read(x,z)
   var hashv := (x*29+z*57+x*z*13)%127
   if kind == 2:
    var shade := Color("#464f50") if _wet_near(x,z) else Color("#3d494e")
    shade = shade.darkened(float(hashv%5)*0.026)
    _quad(Vector3(x,WATER_Y,z),Vector3(x+1,WATER_Y,z),Vector3(x+1,WATER_Y,z+1),Vector3(x,WATER_Y,z+1),Color(shade,0.5))
    continue
   var a := _surf(x,z)
   var b := _surf(x+1,z)
   var c := _surf(x+1,z+1)
   var d := _surf(x,z+1)
   _land_quad(a,b,c,d,x,z)
   if _read(x-1,z) in [-1,2]:
    _shore(a,d,kind)
   if _read(x+1,z) in [-1,2]:
    _shore(c,b,kind)
   if _read(x,z-1) in [-1,2]:
    _shore(b,a,kind)
   if _read(x,z+1) in [-1,2]:
    _shore(d,c,kind)
   var p := Vector2i(x,z)
   if reserved.has(p):
    continue
   var base_buffer := false
   for base in sim.capitals:
    if p.distance_squared_to(base) <= 5:
     base_buffer = true
     break
   if kind == 1 and not roads_tiles.has(p) and not base_buffer:
    for j in range(2 if hashv%3 == 0 else 1):
     var ox := rng.randf_range(0.19,0.81)
     var oz := rng.randf_range(0.18,0.82)
     grass.append(_surf(x+ox,z+oz,0.008))
     grass_scale.append(rng.randf_range(0.54,1.02))
    if hashv%15==1:
     _prop(props,"stump",_surf(x+.72,z+.22,0.008),rng.randf_range(0.48,0.75))
   elif not roads_tiles.has(p) and hashv%30==1:
    _prop(props,"rubble",_surf(x+.25,z+.28,0.005),rng.randf_range(0.6,1.0))
   elif roads_tiles.has(p):
    var neighbors: Array = roads_tiles[p]
    if neighbors.is_empty():
     continue
    var next: Vector2i = neighbors[0]
    var tangent := Vector2(next-p).normalized()
    var side := tangent.orthogonal()
    var shoulder := Vector2(p)+Vector2(0.5,0.5)+side*0.36
    if hashv%17==0:
     _prop(props,"barrier",_surf(shoulder.x,shoulder.y,0.014),0.66,-tangent.angle())
    elif hashv%21==0:
     _prop(props,"road_marker",_surf(shoulder.x,shoulder.y,0.016),0.73,-tangent.angle()+PI/2)
    elif hashv%25==0:
     var adjacent := Vector2(p)+Vector2(0.5,0.5)-side*0.47
     var choices := ["service_hut","pallets","container","fuel_tank"]
     _prop(props,choices[posmod(floori(hashv/25.0),4)],_surf(adjacent.x,adjacent.y,0.02),rng.randf_range(0.64,0.86),-tangent.angle())
 var land := _instance(static_root,"LandAndWater",earth)
 land.mesh = _take_mesh()
 micro_landmarks.mount(land)
 # Unplayable dark apron: the landscape continues beyond the board instead of floating.
 var w := float(dimensions.x)
 var h := float(dimensions.y)
 var fill := Color("#22292b")
 for rect: Rect2 in [Rect2(-75,-75,w+150,75),Rect2(-75,h,w+150,75),Rect2(-75,0,75,h),Rect2(w,0,75,h)]:
  var y := -0.07
  _quad(Vector3(rect.position.x,y,rect.position.y),Vector3(rect.end.x,y,rect.position.y),Vector3(rect.end.x,y,rect.end.y),Vector3(rect.position.x,y,rect.end.y),fill)
 var surroundings := _instance(static_root,"LandscapeBeyondBounds",earth)
 surroundings.mesh = _take_mesh()
 # Uneven tarmac shoulders around bases. These are decals, not build footprints.
 for p: Vector2i in sim.sites:
  var cx := float(p.x)+0.5
  var cz := float(p.y)+0.5
  var r := 0.80 if p in sim.capitals else 0.57
  var corners := PackedVector2Array([Vector2(-1,-.60),Vector2(-.61,-.95),Vector2(.71,-.92),Vector2(1,-.58),Vector2(.94,.77),Vector2(.53,.98),Vector2(-.77,.91),Vector2(-1,.50)])
  for i in corners.size():
   var a := corners[i]*r
   var b := corners[(i+1)%corners.size()]*r
   _tri(_surf(cx,cz,0.011),_surf(cx+a.x,cz+a.y,0.011),_surf(cx+b.x,cz+b.y,0.011),Color("#585950"))
 var used_segments := {}
 for path in routes:
  for i in range(path.size()-1):
   var a := path[i]
   var b := path[i+1]
   if used_segments.has(Vector4(a.x,a.y,b.x,b.y)) or used_segments.has(Vector4(b.x,b.y,a.x,a.y)):
    continue
   used_segments[Vector4(a.x,a.y,b.x,b.y)] = true
   var start := a if i==0 else a-(b-a).normalized()*.038
   var end := b if i==path.size()-2 else b+((b-a).normalized()*.038)
   _line(start,end,0.36,Color("#59574e"),0.014)
   _line(start,end,0.283,ROAD,0.020)
   if a.distance_to(b)>0.38:
    _line(a.lerp(b,.23),a.lerp(b,.68),0.015,Color("#9a907a"),0.025)
 for z in range(dimensions.y):
  for x in range(dimensions.x):
   if _read(x,z)==2 or not _is_bridge(x,z):
    continue
   # Only paint bridge decks where a crossing road actually uses the cell.
   if not roads_tiles.has(Vector2i(x,z)):
    continue
   var start := Vector2(x,z+0.50)
   var finish := Vector2(x+1,z+0.50)
   _line(start,finish,0.65,Color("#747b72"),0.025)
   _line(start,finish,0.54,Color("#a8a798"),0.029)
   for side in [-0.29,0.29]:
    _line(start+Vector2(0,side),finish+Vector2(0,side),0.065,Color("#d2b681"),0.045)
   for i in range(3):
    _line(start+Vector2(i/3.0,-0.23),start+Vector2(i/3.0,0.23),0.022,Color("#8a877d"),0.034)
 var paths := _instance(static_root,"RoadsAndCrossings",pavement)
 paths.mesh = _take_mesh()
 _trees(grass,grass_scale)
 for key in PROP_KEYS:
  if props.has(key):
   Scenery.batch(static_root,"Prop_"+key,Scenery.asset(key),props[key])

func _shore(a: Vector3,b: Vector3,kind: int) -> void:
 var tint := Color("#665a43") if kind != 1 else Color("#4b5840")
 _quad(a,b,Vector3(b.x,WATER_Y-0.028,b.z),Vector3(a.x,WATER_Y-0.028,a.z),tint)

func _prop(container: Dictionary, key: String, pos: Vector3, size: float, yaw: float = -9.0) -> void:
 if not container.has(key):
  var placements: Array[Transform3D] = []
  container[key] = placements
 var basis := Basis(Vector3.UP,rng.randf()*TAU if yaw < -8.0 else yaw).scaled(Vector3.ONE*size)
 container[key].append(Transform3D(basis,pos))

func _trees(positions: Array[Vector3], scales: Array[float]) -> void:
 var batches := {}
 var shadows: Array[Transform3D] = []
 var tints := [PackedColorArray(),PackedColorArray(),PackedColorArray()]
 for i in positions.size():
  var index := rng.randi_range(0,2)
  var size := scales[i]
  var p := positions[i]
  var turn := rng.randf()*TAU
  _prop(batches,"trunk",p,size,turn)
  _prop(batches,str(index),p,size,turn)
  tints[index].append(Color.WHITE.darkened(rng.randf_range(0.0,0.14)))
  var center := Vector3(p.x+size*.22,0,p.z-size*.12)
  center.y = _height(center.x,center.z)+0.029
  shadows.append(Transform3D(Basis(Vector3.UP,0.42).scaled(Vector3(size*1.04,1,size*.64)),center))
 Scenery.shadows(static_root,shadows)
 if batches.has("trunk"):
  Scenery.batch(static_root,"PineTrunksAndBranches",Scenery.asset("tree_skeleton"),batches.trunk)
 for j in range(3):
  if batches.has(str(j)):
   Scenery.batch(static_root,"Conifers_"+str(j),Scenery.card(j),batches[str(j)],tints[j])

func _build_borders() -> void:
 if owners.size() != dimensions.x*dimensions.y:
  overlay.mesh = null
  border.mesh = null
  return
 for z in range(dimensions.y):
  for x in range(dimensions.x):
   var f := _owner(x,z)
   if f < 0 or f >= FACTIONS.size() or _read(x,z)==2:
    continue
   var tint: Color = FACTIONS[f]
   _quad(_surf(x,z,0.054),_surf(x+1,z,0.054),_surf(x+1,z+1,0.054),_surf(x,z+1,0.054), Color(tint,0.08))
 overlay.mesh = _take_mesh()
 for z in range(dimensions.y):
  for x in range(dimensions.x):
   var f := _owner(x,z)
   if f < 0 or f >= FACTIONS.size() or _read(x,z)==2:
    continue
   var tint: Color = FACTIONS[f]
   if _owner(x-1,z) != f:
    _border(Vector2(x+0.045,z),Vector2(x+0.045,z+1),tint)
   if _owner(x+1,z) != f:
    _border(Vector2(x+0.955,z),Vector2(x+0.955,z+1),tint)
   if _owner(x,z-1) != f:
    _border(Vector2(x,z+0.045),Vector2(x+1,z+0.045),tint)
   if _owner(x,z+1) != f:
    _border(Vector2(x,z+0.955),Vector2(x+1,z+0.955),tint)
 border.mesh = _take_mesh()

func _border(a: Vector2,b: Vector2,tint: Color) -> void:
 _line(a,b,0.105,Color(tint,0.13),0.067)
 _line(a,b,0.041,Color(tint,0.65),0.075)
