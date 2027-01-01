extends SceneTree
const Trail = preload("res://trail.gd")
const Ridge = preload("res://levels/mist_ridge.gd")

func _initialize() -> void:
	for mist in [false,true]:
		var trail := Trail.new()
		if mist:
			trail.route = Ridge.build()
		var rng := RandomNumberGenerator.new()
		rng.seed = 913
		trail._forest(rng)
		var count := 0
		var positions := Vector3.ZERO
		var rendered := DisplayServer.get_name() != "headless"
		for child in trail.get_children():
			assert(child is MultiMeshInstance3D and child.material_override)
			count += child.multimesh.instance_count
			# Dummy rendering has no transform readback. Check the actual upload on desktop.
			if rendered:
				for index in child.multimesh.instance_count:
					var pose: Transform3D = child.multimesh.get_instance_transform(index)
					assert(pose.is_finite() and pose.basis.determinant() > 0)
					positions += pose.origin
		assert(count == (1082 if mist else 1198))
		assert(trail.get_child_count() <= 80)
		assert(rng.state == (-2411049399155648159 if mist else 1447707038103291027))
		if rendered:
			var expected := Vector3(2.030107,0.253507,-59.51196) if mist else Vector3(0.981389,0.273134,-59.35727)
			assert((positions/count).distance_to(expected)<0.001)
		print("WOOD ",mist," pieces=",count," nodes=",trail.get_child_count()," readback=",rendered)
		trail.beacon.free()
		trail.free()
	print("PASS woodland")
	quit()
