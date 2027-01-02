extends Node3D
## A visual height field shared by the dressing and terrain mesh. No collision.
const Route = preload("res://levels/trail_route.gd")
const MIN_Z := -950
const MAX_Z := 32
const RIVER_Z := -639.0
const WATER_Y := -4.4
# Retain only immutable terrain buffers for the most recent route geometry.
# Each scene owns its nodes, shader parameters and spatial queries.
static var _key := ""
static var _meshes: Array[ArrayMesh] = []
var geometry_key := ""
var rows := {}
var clearance_rows := {}
var clearance_cache := {}
var noise := FastNoiseLite.new()
var fine := FastNoiseLite.new()
var ground_material := ShaderMaterial.new()

func build(route: Route) -> void:
	noise.seed = 911
	noise.frequency = 0.016
	fine.seed = 193
	fine.frequency = 0.13
	# Cache every metre of Z along both branches, without connecting unrelated segments.
	for segment in route.segments:
		# One-metre arc-length samples cover sideways hairpins even where a
		# row crosses the centreline at a nearly horizontal tangent.
		for s in range(0,ceili(segment.length_m())+1):
			var p: Vector3 = segment.sample(s).center
			var zi := roundi(p.z)
			if not clearance_rows.has(zi):
				clearance_rows[zi] = []
			clearance_rows[zi].append(p)
		var points := segment.curve.get_baked_points()
		for i in range(1, points.size()):
			var a := points[i-1]
			var b := points[i]
			if absf(b.z-a.z) < 0.001:
				continue
			for z in range(ceili(minf(a.z,b.z)), floori(maxf(a.z,b.z))+1):
				var p := a.lerp(b,inverse_lerp(a.z,b.z,z))
				if not rows.has(z):
					rows[z] = []
				rows[z].append(p)
	ground_material.shader = preload("res://levels/forest_bridge/forest_ground.gdshader")
	geometry_key = route.signature()
	if geometry_key == _key and not _meshes.is_empty():
		for surface in _meshes:
			_attach(surface)
		return
	_meshes.clear()
	_key = geometry_key
	var xs: Array[float] = []
	for x in range(-220,-76,8):
		xs.append(float(x))
	for x in range(-76,78,2):
		xs.append(float(x))
	for x in range(80,225,8):
		xs.append(float(x))
	for z in range(MIN_Z, MAX_Z, 40):
		_chunk(xs,z,mini(z+40,MAX_Z))

func _near_row(z: float) -> Array:
	var zi := clampi(roundi(z),-850,8)
	if rows.has(zi):
		return rows[zi]
	for k in range(1,5):
		if rows.has(zi+k):
			return rows[zi+k]
		if rows.has(zi-k):
			return rows[zi-k]
	return [Vector3(0,0,z)]

func _close_roads(z: float) -> Array:
	var zi := roundi(z)
	if not clearance_cache.has(zi):
		var points := []
		for k in range(zi-12,zi+13):
			points.append_array(clearance_rows.get(k,[]))
		clearance_cache[zi] = points
	return clearance_cache[zi]

func nearest(x: float,z: float) -> Vector2:
	var best := Vector2(INF,0)
	for p: Vector3 in _near_row(z):
		if absf(x-p.x) < best.x:
			best = Vector2(absf(x-p.x),p.y)
	# At a sharp bend lateral X is not the perpendicular road distance.
	for p: Vector3 in _close_roads(z):
		var d := Vector2(x-p.x,z-p.z).length()
		if d < best.x:
			best = Vector2(d,p.y)
	return best

func height_at(x: float,z: float) -> float:
	var road := nearest(x,z)
	var d := road.x
	var broad := noise.get_noise_2d(x,z)
	var detail := fine.get_noise_2d(x,z)
	var rise := smoothstep(8.0,77.0,d) * (13.0+17.0*broad) + smoothstep(64.0,175.0,d)*(45.0+28.0*broad)
	var h := road.y - 0.35 + rise + smoothstep(5.0,25.0,d)*(detail*1.5)
	var river := 1.0-smoothstep(19.0,33.0,absf(z-RIVER_Z))
	var valley := 1.0-smoothstep(24.0,94.0,absf(z-RIVER_Z))
	h = lerpf(h,minf(h,-1.9+detail*0.6+rise*0.20),valley)
	h = lerpf(h,-6.8+detail*0.35,river)
	# Keep the mesh below both roads, including the jump gap and shoulder.
	for p: Vector3 in _close_roads(z):
		var lateral := Vector2(x-p.x,z-p.z).length()
		if lateral < 11.0:
			h = minf(h,p.y-0.38+smoothstep(6.0,11.0,lateral)*1.4)
	return h

func _color(p: Vector3) -> Color:
	var v := clampf(0.52+noise.get_noise_2d(p.x+63,p.z-31)*0.45+fine.get_noise_2d(p.x,p.z)*0.20,0,1)
	var grass := Color("40583a").lerp(Color("84944f"),v)
	var d := nearest(p.x,p.z).x
	grass = grass.lerp(Color("786c49"),(1.0-smoothstep(3.0,8.0,d))*0.7)
	grass = grass.lerp(Color("667579"),smoothstep(19.0,50.0,p.y)*0.85)
	return grass.lerp(Color("796d56").lerp(Color("4d6667"),v),1.0-smoothstep(23.0,34.0,absf(p.z-RIVER_Z)))

func _chunk(xs: Array[float],start: int,stop: int) -> void:
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prev: Array[Vector3] = []
	var prev_colors: Array[Color] = []
	for z in range(start,stop+1,2):
		var row: Array[Vector3] = []
		var colors: Array[Color] = []
		for x in xs:
			var p := Vector3(x,height_at(x,z),z)
			row.append(p)
			colors.append(_color(p))
		if not prev.is_empty():
			for i in range(1,row.size()):
				var ps := [prev[i-1],prev[i],row[i],row[i-1]]
				var cs := [prev_colors[i-1],prev_colors[i],colors[i],colors[i-1]]
				for v in [0,1,2,0,2,3]:
					mesh.set_color(cs[v])
					mesh.add_vertex(ps[v])
		prev = row
		prev_colors = colors
	mesh.index()
	mesh.generate_normals()
	var surface := mesh.commit()
	_meshes.append(surface)
	_attach(surface)

func _attach(surface: ArrayMesh) -> void:
	var part := MeshInstance3D.new()
	part.mesh = surface
	part.material_override = ground_material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
