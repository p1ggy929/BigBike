extends SceneTree
## Art-only contract: a loaded scene must contain visual batches without extra physics.
const Forest = preload("res://levels/forest_bridge/forest_route.gd")
const Vegetation = preload("res://levels/forest_bridge/forest_vegetation.gd")
const Terrain = preload("res://levels/forest_bridge/forest_terrain.gd")
var failed := false

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, what: String) -> void:
	if not ok:
		printerr("FAIL ",what)
		failed = true

func count_nodes(node: Node, type: String) -> int:
	var total := int(node.is_class(type))
	for child in node.get_children():
		total += count_nodes(child,type)
	return total

func run() -> void:
	change_scene_to_file("res://levels/forest_bridge/forest_bridge.tscn")
	await scene_changed
	var trail = current_scene.get_node("Trail")
	var route = trail.route
	var land = trail.land
	check(route.route_id == Forest.ID,"forest route intact")
	check(count_nodes(trail,"WorldEnvironment")==1,"single world environment")
	check(count_nodes(trail,"DirectionalLight3D")==1,"single sunlight")
	check(count_nodes(land,"PhysicsBody3D")==0 and count_nodes(land,"CollisionShape3D")==0,"decorations remain non-colliding")
	var terrain: Terrain = land.get_node("Landscape")
	var plants: Vegetation = land.get_node("Vegetation")
	check(terrain.get_child_count()>=20,"chunked terrain")
	check(plants.get_child_count()>=20,"spatial vegetation batches")
	var instances := 0
	for batch in plants.get_children():
		check(batch is MultiMeshInstance3D,"vegetation batch type")
		if batch is MultiMeshInstance3D:
			instances += batch.multimesh.instance_count
	check(instances>2000,"tree, shrub, gravel and grass population")
	# Repeat a transfer without retaining scene nodes or sharing local presentation.
	var again := Vegetation.new()
	again.build(terrain)
	check(again.get_child_count()==plants.get_child_count(),"same spatial groups on return")
	check(again.wind_material != plants.wind_material,"wind stays local")
	for i in mini(again.get_child_count(),plants.get_child_count()):
		var before: MultiMeshInstance3D = plants.get_child(i)
		var after: MultiMeshInstance3D = again.get_child(i)
		check(before != after and before.multimesh == after.multimesh,"reuse buffers only")
		check(before.position == after.position and before.get_meta("plant_kind") == after.get_meta("plant_kind"),"unchanged vegetation")
		check(before.material_override != after.material_override,"independent materials")
		var distance := before.visibility_range_end
		after.visibility_range_end = 4.0
		check(before.visibility_range_end == distance,"independent draw distance")
	again.free()
	var changed := Forest.build()
	changed.segments[0].width += 0.25
	var other := Terrain.new()
	other.build(changed)
	var replacement := Vegetation.new()
	replacement.build(other)
	check(other.geometry_key != terrain.geometry_key,"route signature changed")
	check(replacement.get_child(0).multimesh != plants.get_child(0).multimesh,"do not reuse mismatched buffers")
	replacement.free()
	other.free()
	# Interpolate actual triangles from the 2m inner landscape grid. Check
	# road centre and both edges along every segment, including both branches.
	var max_delta := -INF
	var samples := 0
	for seg in route.segments:
		for s in range(0,floori(seg.length_m()),2):
			var f: Dictionary = seg.sample(float(s))
			for offset in [-seg.width/2,0.0,seg.width/2]:
				var p: Vector3 = f.center+f.right*offset
				var x := floorf(p.x/2)*2
				var z := floorf(p.z/2)*2
				var tx := (p.x-x)/2
				var tz := (p.z-z)/2
				var a := terrain.height_at(x,z)
				var c := terrain.height_at(x+2,z+2)
				var h: float
				if tx>=tz:
					h = a*(1-tx)+terrain.height_at(x+2,z)*(tx-tz)+c*tz
				else:
					h = a*(1-tz)+terrain.height_at(x,z+2)*(tz-tx)+c*tx
				max_delta = maxf(max_delta,h-p.y)
				samples += 1
	check(max_delta < -0.025,"visual terrain cannot cover road")
	var jump = route.find(Forest.SHORT)
	var gap: Vector3 = jump.sample((jump.gap.x+jump.gap.y)*0.5).center
	check(terrain.height_at(gap.x,gap.z)<gap.y-3.0,"jump gap visibly open")
	print("FOREST ART batches=",plants.get_child_count()," instances=",instances," terrain_chunks=",terrain.get_child_count()," clearance_samples=",samples," max_ground_minus_road=",max_delta)
	print("forest environment checks finished")
	quit(int(failed))
