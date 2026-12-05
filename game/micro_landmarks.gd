extends RefCounted
## Purely cosmetic, authored roadside landmarks: no physics or LAN state.
const Scenery := preload("res://game/field_scenery.gd")
const ASSET_PATH := "res://game/assets/poi/"
const DESIGNS := ["signal_relay","water_pump","weigh_station","freight_depot"]
const DUEL := [
 [[19,6],[20,21]],
 [[15,18],[24,18]],
 [[10,8],[29,8]],
 [[13,20],[26,20]]
]
const TEAMS := [
 [[30,8],[31,33],[25,17],[36,24]],
 [[29,20],[32,21],[25,9],[36,32]],
 [[23,6],[38,6],[25,24],[36,17]],
 [[13,11],[48,11],[13,30],[48,30],[23,35],[38,35]]
]
static var baked: Dictionary = {}
var cells: Dictionary = {}
var entries: Dictionary = {}
var blocked_cells: Dictionary = {}

func plan(map: String, terrain: Object, general_reservations: Dictionary, roads: Dictionary, capitals: Array) -> void:
 cells.clear()
 entries.clear()
 blocked_cells.clear()
 var authored: Array = DUEL if map=="duel" else (TEAMS if map=="teams" else [])
 for i in authored.size():
  var design: String = DESIGNS[i]
  for pair in authored[i]:
   var reference := Vector2i(pair[0],pair[1])
   var tile := _nearest(reference,terrain,general_reservations,roads,capitals)
   if tile.x < 0:
    continue
   var point := Vector2(tile)+Vector2(0.5,0.5)
   var roadside := _nearest_road(tile,roads)
   var toward: Vector2 = Vector2(roadside-tile)
   if toward.length_squared() < 0.1:
    toward = Vector2(reference-tile)
   var facing := atan2(toward.x,toward.y)
   var scale := 0.88+float(posmod(tile.x*7+tile.y*17,7))*0.027
   var transform := Transform3D(Basis(Vector3.UP,facing).scaled(Vector3.ONE*scale),Vector3(point.x,terrain.ground_height(point)+0.011,point.y))
   cells[tile] = {"design":design,"xform":transform}

func _nearest(anchor: Vector2i, terrain: Object, reserved: Dictionary, roads: Dictionary, capitals: Array) -> Vector2i:
 var best := Vector2i(-1,-1)
 var score := INF
 for z in range(-4,5):
  for x in range(-4,5):
   var at := anchor+Vector2i(x,z)
   if at == anchor or reserved.has(at) or roads.has(at) or cells.has(at) or terrain._read(at.x,at.y) != 0:
    continue
   var crowded := false
   for existing: Vector2i in cells.keys():
    if at.distance_squared_to(existing)<3:
     crowded = true
     break
   if crowded:
    continue
   for capital: Vector2i in capitals:
    if at.distance_squared_to(capital)<9:
     crowded = true
     break
   if crowded:
    continue
   var nearest_road := _nearest_road(at,roads)
   var road_dist: int = mini(50,at.distance_squared_to(nearest_road))
   if road_dist<=0:
    continue
   var value := float(x*x+z*z)+float(road_dist)*0.20
   value += float(posmod(at.x*29+at.y*47,23))*0.001
   if value < score:
    best = at
    score = value
 return best

func _nearest_road(at: Vector2i, roads: Dictionary) -> Vector2i:
 var best := Vector2i(-10,-10)
 var score := 40
 for z in range(-4,5):
  for x in range(-4,5):
   var distance := x*x+z*z
   if distance >= score:
    continue
   var candidate := at+Vector2i(x,z)
   if roads.has(candidate):
    best = candidate
    score = distance
 return best

func mount(parent: Node3D) -> void:
 if cells.is_empty():
  return
 var group := Node3D.new()
 group.name = "MicroLandmarks"
 parent.add_child(group)
 for design: String in DESIGNS:
  var transforms: Array[Transform3D] = []
  var locations: Array[Vector2i] = []
  for cell: Vector2i in cells:
   var entry: Dictionary = cells[cell]
   if entry.design==design:
    transforms.append(entry.xform)
    locations.append(cell)
  var mesh := _load_mesh(design)
  if mesh == null or transforms.is_empty():
   continue
  Scenery.batch(group,design,mesh,transforms)
  var view := group.get_node(design) as MultiMeshInstance3D
  for i in transforms.size():
   entries[locations[i]] = {"view":view,"index":i,"xform":transforms[i]}
 group.set_meta(&"cell_count",entries.size())

func sync_buildings(builds: Array) -> void:
 if entries.is_empty():
  return
 var next := {}
 for building in builds:
  var tile: Vector2i = building.p
  if entries.has(tile):
   next[tile] = true
 if next==blocked_cells:
  return
 for tile: Vector2i in blocked_cells:
  if not next.has(tile):
   var entry: Dictionary = entries[tile]
   entry.view.multimesh.set_instance_transform(entry.index,entry.xform)
 for tile: Vector2i in next:
  if not blocked_cells.has(tile):
   var entry: Dictionary = entries[tile]
   # Keep the strategic build location entirely unobstructed without touching simulation.
   entry.view.multimesh.set_instance_transform(entry.index,Transform3D(Basis.from_scale(Vector3.ZERO),entry.xform.origin))
 blocked_cells = next

func _load_mesh(design: String) -> ArrayMesh:
 if baked.has(design):
  return baked[design]
 var scene := load(ASSET_PATH+design+".glb") as PackedScene
 if scene == null:
  return null
 var node := scene.instantiate() as Node3D
 var surfaces: Dictionary = {}
 _append_meshes(node,Transform3D.IDENTITY,surfaces)
 node.free()
 var combined := ArrayMesh.new()
 for id in surfaces:
  var surface: SurfaceTool = surfaces[id]
  surface.commit(combined)
 baked[design] = combined
 return combined

func _append_meshes(node: Node3D, parent_xform: Transform3D, surfaces: Dictionary) -> void:
 var xform := parent_xform * node.transform
 if node is MeshInstance3D and node.mesh != null:
  var mesh: Mesh = node.mesh
  for i in mesh.get_surface_count():
   var material: Material = mesh.surface_get_material(i)
   var id := material.get_instance_id() if material else 0
   if not surfaces.has(id):
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    tool.set_material(material)
    surfaces[id] = tool
   var target: SurfaceTool = surfaces[id]
   target.append_from(mesh,i,xform)
 for child in node.get_children():
  if child is Node3D:
   _append_meshes(child,xform,surfaces)
