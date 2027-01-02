extends Node3D
## One process, one forest, one authoritative Session. Same RPC path as the desktop scene.
const Room = preload("res://session.gd")
const Forest = preload("res://levels/forest_bridge/forest_route.gd")
@onready var room: Room = $Session
var folder := ""
var next_check := 0
var stopping := false
var traffic_in := 0
var traffic_out := 0

func _enter_tree() -> void:
	var session: Room = $Session
	session.dedicated = true
	if OS.get_environment("BB_SNAPSHOT_HZ") == "20":
		session.snapshot_hz = 20
	if OS.get_environment("BB_PRIVATE_ROOM") == "1":
		session.admissions = OS.get_environment("BB_SERVER_DIR")
	session.route = Forest.build()
	session.layout = load(Room.Park.DEFAULT_PATH).duplicate()
	session.layout.title = Forest.TITLE

func stage_course(parent: Node, route: Room.TrailRoute, _layout: Room.Park.Layout) -> bool:
	var trail := Node3D.new()
	trail.name = "Trail"
	parent.add_child(trail)
	for segment in route.segments:
		var road := Room.TrailRoad.new()
		road.collision_only = true
		road.segment = segment
		trail.add_child(road)
		if not road.floor_shape or not road.floor_shape.shape:
			return false
	return true

func install_course(trail: Node3D) -> void:
	$Trail.free()
	trail.reparent(self, false)

func _ready() -> void:
	var raw := OS.get_environment("BB_SERVER_PORT")
	folder = OS.get_environment("BB_SERVER_DIR")
	if raw.is_empty():
		raw = str(Room.PORT)
	if DisplayServer.get_name() != "headless" or not raw.is_valid_int() or int(raw) < 1024 or int(raw) > 65535 \
			or not folder.is_absolute_path() or not DirAccess.dir_exists_absolute(folder) or not room.route.validate() or not room.layout.validate():
		printerr("BB_SERVER invalid headless mode, runtime directory, port or course")
		get_tree().quit(2)
		return
	if not stage_course(self, room.route, room.layout):
		get_tree().quit(2)
		return
	room.port = int(raw)
	room.host()
	if not room.server:
		printerr("BB_SERVER cannot start loopback server on ",room.port)
		get_tree().quit(3)
		return
	print("BB_SERVER ready port=",room.port," protocol=",room.protocol," build=",Room.Info.BUILD)
	_health(true)
	room.changed.connect(_refresh_health)

func _refresh_health() -> void:
	if room.server and not stopping:
		_health(true)

func _health(alive: bool) -> void:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if alive and peer and peer.host:
		traffic_in += int(peer.host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA))
		traffic_out += int(peer.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA))
	var path := folder.path_join("health.json")
	var out := FileAccess.open(path+".tmp",FileAccess.WRITE)
	if out:
		out.store_string(JSON.stringify({"alive":alive,"pid":OS.get_process_id(),"port":room.port,
			"snapshot_hz":room.snapshot_hz, "enet_rx":traffic_in, "enet_tx":traffic_out,
			"physics_ms":Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000,
			"build":Room.Info.BUILD,"protocol":room.protocol,"config":room.room_config,"route":room.route.route_id,"state":room.state,
			"slots":[room.connections[0] != 0,room.connections[1] != 0],
			"players":room._targets().size(),"paused":room.paused,"attempt":room.attempt,
			"bikes":int(is_instance_valid(room.bike)), "tick":room.sample.get("tick",0),
			"updated":Time.get_unix_time_from_system()}))
		out.close()
		if DirAccess.rename_absolute(path+".tmp",path) == OK:
			return
	printerr("BB_SERVER unable to publish health")
	get_tree().quit(4)

func _process(_delta: float) -> void:
	if stopping or not room.server or Time.get_ticks_msec() < next_check:
		return
	next_check = Time.get_ticks_msec() + 250
	var lease_expired := not room.admissions.is_empty() and Time.get_unix_time_from_system() - FileAccess.get_modified_time(folder.path_join("lease")) > 30
	if lease_expired or FileAccess.file_exists(folder.path_join("stop")):
		stopping = true
		room.leave("", true)
		_health(false)
		print("BB_SERVER stopped")
		get_tree().quit()
	else:
		_health(true)
