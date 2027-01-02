extends Node3D
## Deterministic, spatially batched visual vegetation. Only the trail owns collision.
const Terrain = preload("res://levels/forest_bridge/forest_terrain.gd")
# Like the ground cache, retain only the latest route's immutable buffers.
# Wind, visibility, quality settings and nodes always belong to the current scene.
class Batch:
	var kind: StringName
	var origin: Vector3
	var mesh: MultiMesh

static var _key := ""
static var _batches: Array[Batch] = []

var rng := RandomNumberGenerator.new()
var groups := {}
var meshes := {}
var material := StandardMaterial3D.new()
var wind_material := ShaderMaterial.new()

func build(terrain: Terrain) -> void:
	rng.seed = 427
	material.vertex_color_use_as_albedo = true
	material.roughness = 1
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	wind_material.shader = preload("res://presentation/vegetation_wind.gdshader")
	if terrain.geometry_key == _key and not _batches.is_empty():
		for batch in _batches:
			_attach(batch)
		return
	_batches.clear()
	_key = terrain.geometry_key
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.55
	trunk.bottom_radius = 1.0
	trunk.height = 1.0
	trunk.radial_segments = 7
	trunk.rings = 0
	var crown := _crown_mesh()
	var rock := SphereMesh.new()
	rock.radius = 1
	rock.height = 2
	rock.radial_segments = 7
	rock.rings = 3
	meshes = {&"trunk":trunk,&"crown":crown,&"rock":rock,&"grass":_grass_mesh()}
	# Clusters with open meadows along the route. Avoid the decks and landmarks.
	for z in range(-875,20,7):
		for x in range(-108,110,7):
			var p := Vector3(x+rng.randf_range(-2.9,2.9),0,z+rng.randf_range(-2.9,2.9))
			p.y = terrain.height_at(p.x,p.z)
			var d := terrain.nearest(p.x,p.z).x
			if p.y < Terrain.WATER_Y+0.65 or d < 8.5 or _clearing(p,d):
				continue
			var cover := 0.62+terrain.noise.get_noise_2d(p.x+300,p.z)*0.6
			if rng.randf() < cover:
				_tree(p,rng.randf_range(5.8,13.6))
			elif rng.randf() < 0.65:
				_shrub(p,rng.randf_range(0.42,1.05))
	# Denser low vegetation, gravel and irregular boulders along the outside shoulder.
	for z in range(-875,20,3):
		for i in 16:
			var x := rng.randf_range(-78,78)
			var p := Vector3(x,0,z+rng.randf_range(-1.2,1.2))
			p.y = terrain.height_at(p.x,p.z)
			var d := terrain.nearest(p.x,p.z).x
			if d < 3.9 or d > 31 or p.y < Terrain.WATER_Y+0.5 or _clearing(p,d):
				continue
			var r := rng.randf()
			if r < 0.73:
				var h := rng.randf_range(0.16,0.48)
				_add(&"grass",p,Vector3(h*1.35,h,h*1.35),Color("53692c").lerp(Color("b7b46a"),rng.randf()),rng.randf()*TAU)
			elif r < 0.86:
				_shrub(p, rng.randf_range(0.25,0.55))
			else:
				var s := rng.randf_range(0.09,0.85)
				_add(&"rock",p+Vector3.UP*s*0.15,Vector3(s*1.5,s*0.66,s),Color("424d4d").lerp(Color("a69a7b"),rng.randf()),rng.randf()*TAU)
	# Roadside grass clusters read clearly even from the low follow camera.
	for z in range(-840,12,2):
		for road: Vector3 in terrain._near_row(z):
			for side in [-1,1]:
				for j in 3:
					var x: float = road.x+side*rng.randf_range(4.1,7.4)
					var p := Vector3(x,terrain.height_at(x,z),z+rng.randf_range(-0.7,0.7))
					if terrain.nearest(p.x,p.z).x<4 or p.y<Terrain.WATER_Y+0.7 or _clearing(p,absf(x-road.x)):
						continue
					var h := rng.randf_range(0.21,0.48)
					_add(&"grass",p,Vector3(h*1.7,h,h*1.7),Color("45602c").lerp(Color("9aab56"),rng.randf()),rng.randf()*TAU)
	_flush()

func _clearing(p: Vector3,d: float) -> bool:
	return d<15 and (p.z>-25 or p.z<-815 or (p.z<-484 and p.z>-558)) or (absf(p.z+639)<32 and d<12)

func _tree(p: Vector3,h: float) -> void:
	var a := rng.randf()*TAU
	var width := h*rng.randf_range(0.14,0.22)
	var col := Color("203e32").lerp(Color("536c3b"),rng.randf())
	_add(&"trunk",p+Vector3.UP*h*0.30,Vector3(h*0.036,h*0.68,h*0.036),Color("584133"),a)
	_add(&"crown",p,Vector3(width,h,width),col,a)

func _shrub(p: Vector3,s: float) -> void:
	for i in 3:
		var a := rng.randf()*TAU
		_add(&"rock",p+Vector3(sin(a)*s*0.65,s*0.42,cos(a)*s*0.65),Vector3(s,s*0.67,s*0.84),
			Color("344d25").lerp(Color("778e42"),rng.randf()),a)

# A connected irregular evergreen silhouette, with tapered branch tiers.
func _crown_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var profile := [Vector2(0.08,0.26),Vector2(1.0,0.30),Vector2(0.62,0.43),
		Vector2(0.82,0.46),Vector2(0.44,0.60),Vector2(0.59,0.62),
		Vector2(0.30,0.76),Vector2(0.38,0.78),Vector2(0.0,1.05)]
	for row in range(profile.size()-1):
		for k in 9:
			var points: Array[Vector3] = []
			for pair: Vector2i in [Vector2i(row,k),Vector2i(row,k+1),Vector2i(row+1,k+1),Vector2i(row+1,k)]:
				var f: Vector2 = profile[pair.x]
				var a := pair.y*TAU/9
				var radius := f.x*(1.0+0.10*sin(a*3.0+pair.x*0.6))
				points.append(Vector3(cos(a)*radius,f.y+0.012*sin(a*2+pair.x),sin(a)*radius))
			for i in [0,1,2,0,2,3]:
				st.set_color(Color.WHITE.darkened(0.19-0.019*row))
				st.add_vertex(points[i])
	st.generate_normals()
	return st.commit()

func _grass_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 5:
		var a := i*TAU/5.0
		var v := Vector3(cos(a),0,sin(a))
		var u := Vector3(-v.z,0,v.x)
		var p := v*0.21
		st.add_vertex(p-u*0.085)
		st.add_vertex(p+u*0.085)
		st.add_vertex(p+v*0.32+Vector3.UP*(0.70+0.30*sin(a+1)))
	st.generate_normals()
	return st.commit()

func _add(kind: StringName,p: Vector3,s: Vector3,c: Color,a: float) -> void:
	var key := Vector3i(floori(p.x/64),floori(p.z/64),meshes.keys().find(kind))
	if not groups.has(key):
		groups[key] = []
	groups[key].append([Transform3D(Basis(Vector3.UP,a).scaled_local(s),p),c])

func _flush() -> void:
	for key: Vector3i in groups:
		var kind: StringName = meshes.keys()[key.z]
		var list: Array = groups[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = meshes[kind]
		mm.instance_count = list.size()
		var origin := Vector3(key.x*64,0,key.y*64)
		for i in list.size():
			var t: Transform3D = list[i][0]
			t.origin -= origin
			mm.set_instance_transform(i,t)
			mm.set_instance_color(i,list[i][1])
		if kind in [&"crown",&"grass"]:
			mm.custom_aabb = mm.get_aabb().grow(0.65)
		var batch := Batch.new()
		batch.kind = kind
		batch.origin = origin
		batch.mesh = mm
		_batches.append(batch)
		_attach(batch)
	groups.clear()

func _attach(batch: Batch) -> void:
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch.mesh
	node.set_meta(&"plant_kind",batch.kind)
	node.material_override = wind_material if batch.kind in [&"crown",&"grass"] else material
	node.position = batch.origin
	if batch.kind == &"grass":
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visibility_range_end = 80.0
		node.visibility_range_end_margin = 12.0
	add_child(node)
