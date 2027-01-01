extends "res://geometry.gd"

const Scenery = preload("res://levels/forest_bridge/forest_scenery.gd")
var land: Scenery

const Course = preload("res://physics/park.gd")
var layout: Course.Layout
const Forest = preload("res://levels/forest_bridge/forest_route.gd")
const Road = preload("res://levels/trail_road.gd")
const Route = preload("res://levels/trail_route.gd")
var route: Route
var beacon := Node3D.new()
var marks: Array[Node3D] = []

func show_contact(i: int, spot: Vector3, contact: bool) -> void:
	marks[i].visible = contact
	marks[i].position = spot + Vector3.UP * 0.012

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color("3476ad")
	sky.sky_horizon_color = Color("ffe6be")
	sky.sky_curve = 0.28
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("e4efff")
	env.ambient_light_energy = 0.74
	env.fog_enabled = true
	env.fog_density = 0.014
	env.fog_light_color = Color("b6d8ea")
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, -45, 0)
	sun.light_color = Color("ffe1b6")
	sun.light_energy = 1.48
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 35
	add_child(sun)
	var rng := RandomNumberGenerator.new()
	rng.seed = 913
	var adventure := route != null and route.route_id == Forest.ID
	if adventure:
		sun.rotation_degrees = Vector3(-46,-38,0)
		sun.light_color = Color("ffe2b9")
		sun.light_energy = 0.95
		sun.directional_shadow_max_distance = 105
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		env.ambient_light_color = Color("b6cad3")
		env.ambient_light_energy = 0.38
		env.ambient_light_sky_contribution = 0.0
		env.fog_density = 0.0026
		env.fog_light_color = Color("90b3c1")
		env.fog_sky_affect = 0.28
		var sky_material := ShaderMaterial.new()
		sky_material.shader = preload("res://levels/forest_bridge/forest_sky.gdshader")
		env.sky.sky_material = sky_material
		# Slowly updated cloud offset; avoid regenerating the cubemap every frame.
		env.sky.radiance_size = Sky.RADIANCE_SIZE_64
		env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	elif route and route.route_id == preload("res://levels/mist_ridge.gd").ID:
		env.fog_density = 0.019
		env.fog_light_color = Color("92b7c2")
		sun.light_color = Color("ffecce")
		box(Vector3(0,-5,-74),Vector3(200,0.2,245),Color("335e59"))
		box(Vector3(0,-3.9,-87),Vector3(150,0.12,54),Color("488692"))
		_ridge_markers()
	else:
		box(Vector3(0,-5,-48), Vector3(190,0.2,225), Color("608e53"))
	add_child(beacon)
	beacon.visible = false
	for side in [-1,1]:
		box(Vector3(2.5*side,1.25,0),Vector3(0.10,2.5,0.10),Color("f6fdd2"),beacon)
		box(Vector3(2.5*side,2.5,0),Vector3(0.32,0.3,0.32),Color("ff851d"),beacon)
		rod(Vector3(0,2.4,0),Vector3(side*0.45,2.78,0),0.10,Color("ff871c"),beacon)
	if route:
		_build_route(rng, adventure)
		return
	var course := Course.new()
	course.layout = layout
	add_child(course)
	for i in 2:
		var mark := box(Vector3.ZERO, Vector3(0.53, 0.025, 0.08), Color("20ff90"))
		mark.visible = false
		marks.append(mark)
	for piece in course.get_children():
		var size: Vector3 = piece.shape.size
		var terrain := course.surface(piece.position)
		var tint: Color = [Color("bc8a5a"),Color("7b7970"),Color("4a6668")][terrain]
		var pavement := box(piece.position - Vector3.UP*0.003, size, tint)
		if terrain == 2:
			var boards := maxi(1, roundi(size.z / 0.25))
			var spacing := size.z / boards
			for j in boards:
				box(Vector3(0,0.059,(j+0.5)*spacing-size.z/2),Vector3(size.x-0.01,0.01,spacing*0.94),
					Color("477378").lerp(Color("89b2b2"),rng.randf()*0.7),pavement)
		if terrain == 1:
			for j in 90:
				box(Vector3(rng.randf_range(-3.8,3.8),0.06,rng.randf_range(-size.z/2+0.1,size.z/2-0.1)),
					Vector3(0.085,0.04,0.12),Color("bdb4a5"),pavement)
		pavement.rotation = piece.rotation
		for side: int in [-1,1]:
			box(Vector3(side*(size.x/2-0.14),0.062,0),Vector3(0.09,0.008,size.z), Color("fff1bf"),pavement)
	for loop in 2:
		var tint := Color("057585") if loop == 0 else Color("e6631c")
		for i in 72:
			var a := layout.arc(loop, i*TAU/72)
			var b := layout.arc(loop, (i+1)*TAU/72)
			var stripe := box((a+b)/2 + Vector3.UP*(0.009+0.003*loop), Vector3(0.23,0.01,a.distance_to(b)*0.82),tint)
			stripe.rotation.y = atan2(b.x-a.x,b.z-a.z)
			if i%6 == 3:
				for sign_dir in [-1,1]:
					var tip := b+Vector3.UP*0.03
					rod(tip, tip + b.direction_to(a).rotated(Vector3.UP,sign_dir*0.63)*0.58,0.055,tint)
		var center := Vector3((loop*2-1)*layout.radii[loop],0,-layout.crossing)
		var pole := StaticBody3D.new()
		pole.collision_layer = 2
		add_child(pole)
		var collider := CollisionShape3D.new()
		collider.shape = CylinderShape3D.new()
		collider.shape.height = 3.2
		collider.shape.radius = 0.14
		pole.add_child(collider)
		pole.position = center+Vector3.UP*1.6
		rod(center,center+Vector3.UP*3.2,0.065,Color("212d36"))
		box(center+Vector3(0.66,2.8,0),Vector3(1.32,0.8,0.05),tint)
	var signs := [[layout.gravel_start+2, "GRAVEL"], [layout.wet_start, "BRAKE  /  S"],
		[layout.wet_end, "CP 03"], [layout.ramp_start-2, "LOAD  /  W"],
		[layout.lip-1, "RELEASE"], [layout.landing_end+1, "CP 04"], [layout.finish, "FINISH"]]
	for sign_data in signs:
		var m: float = sign_data[0]
		var label := Label3D.new()
		label.text = sign_data[1]
		label.position = Vector3(3.4, 2.2 if m == layout.lip-1 else 1.35, -m)
		label.font_size = 62
		label.outline_size = 14
		add_child(label)
		for side in [-1,1]:
			box(Vector3(side*3.85,0.68,-m),Vector3(0.12,2.4,0.12),Color("ed591c"))
	for j in 32:
		for k in 2:
			box(Vector3(j*0.25-3.875,0,-layout.finish+k*0.25),Vector3(0.25,0.012,0.25),Color.WHITE if (j+k)%2 else Color.BLACK)
	for i in range(-17, 18):
		var wood := Color("ac794b").lerp(Color("daae7a"), rng.randf())
		box(Vector3(0, -0.044, i * 0.22), Vector3(4.2, 0.087, 0.213), wood)
	for s: int in [-1, 1]:
		var x := s * 2.08
		box(Vector3(x, 0.04, 0), Vector3(0.14, 0.12, 7.76), Color("6a4933"))
		for j in range(-4, 5):
			box(Vector3(x, 0.36, j * 1.39), Vector3(0.105, 0.93, 0.105), Color("704634"))
			box(Vector3(x, 0.77, j * 1.39), Vector3(0.112, 0.089, 0.112), Color("ff6923"))
		for h: float in [0.32, 0.66]:
			rod(Vector3(x, h, -5.6), Vector3(x, h, 5.6), 0.019, Color("382e28"))
	_forest(rng)

# The park and ridge share the same static, non-colliding scenery. Split it
# by location so one visible tree does not submit every tree on the course.
class Woodland:
	var cells := {}
	var meshes := {}
	var materials := {}

	func _init() -> void:
		var trunk := CylinderMesh.new()
		trunk.top_radius = 1.0
		trunk.bottom_radius = 1.0
		trunk.radial_segments = 10
		trunk.rings = 1
		trunk.height = 1.0
		var rock := SphereMesh.new()
		rock.radial_segments = 16
		rock.rings = 9
		meshes[&"trunk"] = trunk
		meshes[&"rock"] = rock
		for kind in [&"crown",&"hill"]:
			var cone := CylinderMesh.new()
			cone.radial_segments = 7 if kind == &"crown" else 6
			cone.top_radius = 0.0
			cone.bottom_radius = 1.0
			cone.height = 1.0
			meshes[kind] = cone

	func add(kind: StringName, pos: Vector3, size: Vector3, tint: Color, angle := 0.0) -> void:
		var cell := Vector2i(floori(pos.x/48.0),floori(pos.z/48.0))
		if not cells.has(cell):
			cells[cell] = {}
		var group: Dictionary = cells[cell]
		if not group.has(tint):
			group[tint] = {"mesh":meshes[kind],"items":[]}
		var basis := Basis(Vector3.BACK,angle).scaled_local(size)
		group[tint].items.append(Transform3D(basis,pos))

	func attach(trail: Node3D) -> void:
		for cell: Dictionary in cells.values():
			for tint: Color in cell:
				var batch := MultiMesh.new()
				batch.transform_format = MultiMesh.TRANSFORM_3D
				batch.mesh = cell[tint].mesh
				var items: Array = cell[tint].items
				batch.instance_count = items.size()
				for i in items.size():
					batch.set_instance_transform(i,items[i])
				if not materials.has(tint):
					var material := StandardMaterial3D.new()
					material.albedo_color = tint
					material.roughness = 0.72
					materials[tint] = material
				var node := MultiMeshInstance3D.new()
				node.multimesh = batch
				node.material_override = materials[tint]
				trail.add_child(node)

func _forest(rng: RandomNumberGenerator) -> void:
	var wood := Woodland.new()
	for s: int in [-1,1]:
		for i in 160:
			var pos := Vector3(s * rng.randf_range(7,42),-4.9,rng.randf_range(-125,26))
			if (pos.z > -29 and absf(pos.x)<29) or (route and absf(pos.x)<12):
				continue
			var height := rng.randf_range(6.4,15)
			wood.add(&"trunk",pos+Vector3.UP*height*0.36,Vector3(0.12,height*0.72,0.12),Color("503425"))
			for layer in 3:
				var radius := height*(0.24-layer*0.045)
				wood.add(&"crown",pos+Vector3.UP*height*(0.41+layer*0.168),Vector3(radius,height*0.48,radius),
					Color("104637").lerp(Color("498348"),layer*0.31))
		for i in 68:
			var rock := Vector3(s*rng.randf_range(6.4,15),-4.9,rng.randf_range(-110,10))
			var r := rng.randf_range(0.1,1.1)
			wood.add(&"rock",rock,Vector3(r,r*0.8,r*1.5),Color("54625f"),r)
	for i in 45:
		var radius := rng.randf_range(12,28)
		var height := rng.randf_range(14,38)
		var peak := Vector3.BACK.rotated(Vector3.UP,TAU*i/45)*rng.randf_range(70,86)-Vector3.BACK*48
		wood.add(&"hill",peak,Vector3(radius,height,radius),Color("587488"))
		wood.add(&"hill",peak+Vector3.UP*height*0.366,Vector3(radius*0.28,height*0.27,radius*0.28),Color("f4faff"))
	wood.attach(self)

func show_gate(index: int) -> void:
	beacon.visible = index >= 0 and index < layout.gate_count
	if beacon.visible:
		beacon.position = layout.gate(index)
		beacon.rotation.y = (1 if index < layout.gates_per_loop else -1)*(index+1)*TAU/layout.gates_per_loop

func _ridge_markers() -> void:
	# Timber supports, reflective caps, and joints are visual only.
	for section in route.segments:
		var wet := section.surface==2
		for step in range(0,floori(section.length_m()),4):
			var p := section.sample(step)
			for side in [-1,1]:
				var base: Vector3 = p.center+p.right*(section.width*0.5+0.35)*side
				var colour := Color("ffb43b") if wet else Color("a6f3d6")
				if section.rails:
					box(base+Vector3.UP*0.89,Vector3(0.18,0.09,0.18),colour)
				rod(base-Vector3.UP*5.5,base,0.13,Color("493935"))
			var beam := box(p.center-Vector3.UP*0.19,Vector3(section.width+1.0,0.35,0.35),Color("634a39"))
			beam.basis = Basis.looking_at(p.forward,p.up)
		if wet:
			var slats := MultiMesh.new()
			slats.transform_format = MultiMesh.TRANSFORM_3D
			slats.mesh = BoxMesh.new()
			slats.instance_count = floori(section.length_m()/0.34)
			for i in slats.instance_count:
				var plank := section.sample(i*0.34)
				var axes := Basis.looking_at(plank.forward,plank.up)
				slats.set_instance_transform(i,Transform3D(axes.scaled_local(Vector3(section.width,0.005,0.024)),plank.center+plank.up*0.009))
			var seams := MultiMeshInstance3D.new()
			seams.multimesh = slats
			var stain := StandardMaterial3D.new()
			stain.albedo_color = Color("30241f")
			seams.material_override = stain
			seams.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(seams)
	# A roof above the finish gantry separates the refuge from intermediate gates.
	for side in [-1,1]:
		box(Vector3(side*3,0,-142),Vector3(0.33,7.4,0.33),Color("624330"))
		var roof := box(Vector3(side*1.68,4.12,-142),Vector3(3.75,0.18,4.7),Color("ae4424"))
		roof.rotation.z = -side*0.31
	box(Vector3(0,3.4,-142),Vector3(6.4,0.25,0.18),Color("ffb43b"))

func _build_route(rng: RandomNumberGenerator, adventure: bool) -> void:
	for i in 2:
		var mark := box(Vector3.ZERO,Vector3(0.53,0.025,0.08),Color("20ff90"))
		mark.visible = false
		marks.append(mark)
	for segment in route.segments:
		var road := Road.new()
		road.segment = segment
		add_child(road)
		if adventure:
			var surface := ShaderMaterial.new()
			surface.shader = preload("res://levels/forest_bridge/forest_road.gdshader")
			surface.set_shader_parameter("gravel",float(segment.surface == 1))
			road.road_mesh.material_override = surface
			continue
		var tint := Color("f48532") if segment.surface == 1 else Color("30ccd8")
		for step in range(1, floori(segment.length_m())):
			var f := segment.sample(step)
			var stripe := box(f.center+f.up*0.028,Vector3(0.11,0.012,0.64),tint)
			stripe.basis = Basis.looking_at(f.forward,f.up)
		if segment.successors.is_empty():
			var end := segment.sample(segment.length_m()-Route.FINISH_MARGIN)
			for j in 16:
				for k in 2:
					box(end.center+Vector3(j*0.25-1.875,0.02,k*0.25),Vector3(0.25,0.02,0.25),
						Color.WHITE if (j+k)%2 else Color.BLACK)
	if adventure:
		land = Scenery.new()
		add_child(land)
		land.build(route)
	else:
		_forest(rng)
