extends SceneTree
const Terrain = preload("res://game/terrain_3d.gd")
const Sim = preload("res://game/sim.gd")
var failures := 0

func _initialize() -> void:
 call_deferred("_run")

func check(ok: bool, label: String) -> void:
 print(("PASS " if ok else "FAIL ")+label)
 if not ok:
  failures += 1

func _run() -> void:
 var mesh := Terrain.new()
 root.add_child(mesh)
 var sim := Sim.new()
 sim.configure_map("duel")
 var state := sim.start()
 mesh.sync(state,sim)
 var ground := mesh.static_root.get_node_or_null("LandAndWater") as MeshInstance3D
 check(ground != null and ground.mesh.get_aabb().size.x > 25.9,"duel 3D ground covers the map")
 check(mesh.overlay.mesh != null and mesh.border.mesh != null,"dynamic territory is populated")
 check(mesh.static_root.get_child_count() <= 16,"scenery uses fixed draw batches")
 var pine := mesh.static_root.get_node_or_null("PineTrunksAndBranches") as MultiMeshInstance3D
 check(pine != null and pine.multimesh.instance_count > 20 and pine.multimesh.mesh.get_aabb().size.y > 1.4,"pine trunks and branches are live 3D geometry in one batch")
 check(mesh.static_root.get_node_or_null("Conifers_0") != null and mesh.static_root.get_node_or_null("BakedTreeShadows") != null,"layered crowns and ground shadows are active")
 check(ground.material_override is ShaderMaterial and mesh.static_root.get_node_or_null("Prop_rubble") != null,"textured ground and instanced props are present")
 var original_overlay: Mesh = mesh.overlay.mesh
 mesh.sync(state,sim)
 check(original_overlay == mesh.overlay.mesh,"unchanged ownership keeps the mesh")
 var at := Vector2i(1,1)
 state.owner[sim.idx(at)] = 0
 mesh.sync(state,sim)
 check(original_overlay != mesh.overlay.mesh and mesh.owners[sim.idx(at)] == 0,"ownership change rebuilds only overlays")
 check(mesh.static_root.get_node("LandAndWater") == ground,"ownership updates do not rebuild land")
 sim.configure_map("teams")
 state = sim.start()
 mesh.sync(state,sim)
 ground = mesh.static_root.get_node_or_null("LandAndWater") as MeshInstance3D
 check(ground != null and ground.mesh.get_aabb().size.x > 41.9,"new map rebuilds larger ground")
 mesh.sync({"map_id":"teams"},sim)
 check(mesh.overlay.mesh == null and mesh.border.mesh == null,"empty territory clears previous overlays")
 mesh.queue_free()
 await process_frame
 quit(failures)
