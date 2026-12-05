extends Node3D
## Cheap 3D battlefield drawn in vertex-color batches. Cell x/y maps to world x/z.

const FACTIONS := [Color("#65caff"),Color("#fb6f77"),Color("#ffce6b"),Color("#78edb4")]
const GROUND := [Color("#82805a"),Color("#8c855d"),Color("#998865"),Color("#777954"),Color("#807450")]
const FOREST := [Color("#4c6344"),Color("#5c724b"),Color("#65724c"),Color("#59664a")]
const SHORE := Color("#6a6450")
const ROAD := Color("#b7a079")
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
var vertices := PackedVector3Array()
var colors := PackedColorArray()
var rng := RandomNumberGenerator.new()

func _ready() -> void:
 flat = _material(false)
 alpha = _material(true)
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

func _read(x: int, z: int) -> int:
 if x < 0 or z < 0 or x >= dimensions.x or z >= dimensions.y:
  return -1
 return tiles[z*dimensions.x+x]

func _owner(x: int, z: int) -> int:
 if x < 0 or z < 0 or x >= dimensions.x or z >= dimensions.y:
  return -1
 return owners[z*dimensions.x+x]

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
 var rocks: Array[Vector3] = []
 var roads_tiles: Dictionary = {}
 for pair in sim.roads:
  var begin: Vector2i = sim.sites[pair[0]]
  var finish: Vector2i = sim.sites[pair[1]]
  var path: PackedVector2Array = sim.astar.get_point_path(begin,finish)
  for i in range(path.size()-1):
   var a := Vector2i(path[i])
   var b := Vector2i(path[i+1])
   if not roads_tiles.has(a):
    roads_tiles[a] = []
   if not roads_tiles[a].has(b):
    roads_tiles[a].append(b)
   if not roads_tiles.has(b):
    roads_tiles[b] = []
 for z in range(dimensions.y):
  for x in range(dimensions.x):
   var kind := _read(x,z)
   var hashv := (x*29+z*57+x*z*13)%127
   if kind == 2:
    var shade := Color("#38667a") if _wet_near(x,z) else Color("#325a71")
    shade = shade.darkened(float(hashv%5)*0.026)
    _quad(Vector3(x,WATER_Y,z),Vector3(x+1,WATER_Y,z),Vector3(x+1,WATER_Y,z+1),Vector3(x,WATER_Y,z+1),shade)
    if hashv%4 == 0:
     var k := float(hashv%8)*0.052
     _quad(Vector3(x+0.12,WATER_Y+0.012,z+0.24+k),Vector3(x+0.70,WATER_Y+0.012,z+0.25+k),Vector3(x+0.74,WATER_Y+0.012,z+0.28+k),Vector3(x+0.20,WATER_Y+0.012,z+0.27+k), Color("#5b8190"))
    continue
   var a := _surf(x,z)
   var b := _surf(x+1,z)
   var c := _surf(x+1,z+1)
   var d := _surf(x,z+1)
   var lo: int = posmod(hashv,5)
   var shade: Color = GROUND[lo]
   if kind == 1:
    shade = FOREST[hashv%4]
   elif _wet_near(x,z):
    shade = shade.lerp(SHORE,0.44)
   _tri(a,b,c,shade.lightened(float(hashv%3)*0.018))
   _tri(a,c,d,shade.darkened(float(hashv%5)*0.011))
   if _read(x-1,z) in [-1,2]:
    _shore(a,d,kind)
   if _read(x+1,z) in [-1,2]:
    _shore(c,b,kind)
   if _read(x,z-1) in [-1,2]:
    _shore(b,a,kind)
   if _read(x,z+1) in [-1,2]:
    _shore(d,c,kind)
   var p := Vector2i(x,z)
   if kind == 1 and not p in sim.sites:
    for j in range(2 if roads_tiles.has(p) else 3):
     var ox := rng.randf_range(0.13,0.86)
     var oz := rng.randf_range(0.12,0.88)
     if roads_tiles.has(p) and absf(ox-0.50)<0.20 and absf(oz-0.50)<0.20:
      continue
     grass.append(_surf(x+ox,z+oz,0.008))
     grass_scale.append(rng.randf_range(0.64,1.05))
   elif hashv%15==1 and not roads_tiles.has(p):
    rocks.append(_surf(x+0.27,z+0.28,0.03))
 var land := _instance(static_root,"LandAndWater",flat)
 land.mesh = _take_mesh()
 for p in roads_tiles:
  var begin := Vector2(p)+Vector2(0.5,0.5)
  for target in roads_tiles[p]:
   var finish := Vector2(target)+Vector2(0.5,0.5)
   _line(begin,finish,0.21,Color("#665e48"),0.014)
   _line(begin,finish,0.139,ROAD,0.018)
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
 var paths := _instance(static_root,"RoadsAndCrossings",flat)
 paths.mesh = _take_mesh()
 _trees(grass,grass_scale)
 _rocks(rocks)

func _shore(a: Vector3,b: Vector3,kind: int) -> void:
 var tint := Color("#665a43") if kind != 1 else Color("#4b5840")
 _quad(a,b,Vector3(b.x,WATER_Y-0.028,b.z),Vector3(a.x,WATER_Y-0.028,a.z),tint)

func _multi(label: String, proto: Mesh, pos: Array[Vector3], scales: Array[float], level: float, base: Color, variance: float) -> void:
 if pos.is_empty():
  return
 var m := MultiMesh.new()
 m.transform_format = MultiMesh.TRANSFORM_3D
 m.use_colors = true
 m.mesh = proto
 m.instance_count = pos.size()
 for i in range(pos.size()):
  var size := scales[i]
  var shape := Vector3.ONE*size
  var axis := Basis(Vector3.UP,rng.randf()*TAU).scaled(shape)
  m.set_instance_transform(i,Transform3D(axis,pos[i]+Vector3(0,level*size,0)))
  m.set_instance_color(i,base.lightened(rng.randf_range(0.0,variance)))
 var drawer := MultiMeshInstance3D.new()
 drawer.name = label
 drawer.multimesh = m
 drawer.material_override = flat
 drawer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
 static_root.add_child(drawer)

func _trees(positions: Array[Vector3], scales: Array[float]) -> void:
 var trunk := CylinderMesh.new()
 trunk.top_radius = 0.038
 trunk.bottom_radius = 0.051
 trunk.height = 0.25
 trunk.radial_segments = 5
 _multi("Trunks",trunk,positions,scales,0.125,Color("#574638"),0.11)
 var lower := CylinderMesh.new()
 lower.top_radius = 0.028
 lower.bottom_radius = 0.24
 lower.height = 0.34
 lower.radial_segments = 6
 _multi("ForestCanopy",lower,positions,scales,0.33,Color("#2b4a39"),0.16)
 var top := CylinderMesh.new()
 top.top_radius = 0.007
 top.bottom_radius = 0.176
 top.height = 0.34
 top.radial_segments = 5
 _multi("ForestCrown",top,positions,scales,0.51,Color("#43654a"),0.13)

func _rocks(positions: Array[Vector3]) -> void:
 var rock := SphereMesh.new()
 rock.radius = 0.18
 rock.height = 0.16
 rock.radial_segments = 5
 rock.rings = 2
 var sizes: Array[float] = []
 for i in range(positions.size()):
  sizes.append(rng.randf_range(0.58,1.08))
 _multi("StoneClusters",rock,positions,sizes,0.04,Color("#685f52"),0.15)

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
   _quad(_surf(x,z,0.054),_surf(x+1,z,0.054),_surf(x+1,z+1,0.054),_surf(x,z+1,0.054), Color(tint,0.16))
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
 _line(a,b,0.15,Color(tint,0.20),0.067)
 _line(a,b,0.061,Color(tint,0.92),0.075)
