extends Node
## Only the authority chooses a destination. A vote is not a load receipt.
## The old world stays live until each occupied slot has built the new world.
const Directory = preload("res://net/private_rooms.gd")
const Catalog = preload("res://levels/catalog.gd")
const Road = preload("res://levels/trail_road.gd")
const TIMEOUT_MS := 15000
@onready var room: Node = get_parent()
var epoch := 0
var serial := 0
var target := &""
var notice := ""
var loaded := false
var receipts := [false,false]
var deadline := 0
var build_us := 0
var _world: SubViewport
var _route: Catalog.Route
const Layout = preload("res://levels/park_layout.gd")
var _layout: Layout
var _config := ""
var _generation := 0
var _delayed_until := 0

func busy() -> bool:
	return not target.is_empty()

func reset() -> void:
	_clear()
	notice = ""
	epoch = 0
	serial = 0

func _clear() -> void:
	_generation += 1
	target = &""
	_delayed_until = 0
	loaded = false
	receipts.fill(false)
	if _world:
		_world.free()
		_world = null
	_route = null
	_layout = null

func begin(id: StringName) -> void:
	if not room.server or busy() or id.is_empty() or not room.paired():
		return
	serial += 1
	_start(id)
	if not _configure(Catalog.entry(id).version):
		abort("关卡资源不可用")
		return
	for peer in room._targets():
		_prepare.rpc_id(peer, serial, room.attempt, id, Catalog.entry(id).version, _config)
	room.changed.emit()
	_build.call_deferred(_generation)

func _start(id: StringName) -> void:
	_generation += 1
	target = id
	notice = ""
	deadline = Time.get_ticks_msec() + TIMEOUT_MS

func _configure(version: int) -> bool:
	var info := Catalog.entry(target)
	if info.is_empty() or info.version != version:
		return false
	_route = Catalog.build(target)
	_layout = room.layout.duplicate()
	_layout.title = Catalog.Forest.TITLE if target == Catalog.START else info.title
	if not _route or not _route.validate() or _route.route_id != info.route or not _layout.validate():
		return false
	_config = room.config_for(_layout, _route)
	return true

@rpc("authority","call_remote","reliable")
func _prepare(number: int, token: int, id: StringName, version: int, signature: String) -> void:
	if room.server or number <= serial or busy() or token != room.attempt:
		return
	serial = number
	_start(id)
	if (id != room.other_course() and id != room.resume_destination()) or not _configure(version) or signature != _config:
		_receipt.rpc_id(1, serial, "")
		return
	room.changed.emit()
	_build.call_deferred(_generation)

func _build(generation: int) -> void:
	if generation != _generation or not busy():
		return
	var start := Time.get_ticks_usec()
	_world = SubViewport.new()
	_world.own_world_3d = true
	_world.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_world)
	var scene := room.get_parent()
	var ok: bool = scene.has_method("stage_course") and scene.stage_course(_world, _route, _layout)
	if ok:
		var count := 0
		for node in _world.get_node("Trail").get_children():
			if node is Road and node.floor_shape and node.floor_shape.shape:
				count += 1
		ok = count == _route.segments.size()
	build_us = Time.get_ticks_usec() - start
	print("BB_COURSE ", target, " build_us=", build_us, " ok=", ok)
	# The test driver can hold a real prepared world, emulating a slow peer.
	if scene.has_method("course_test_delay") and "--bb-test" in OS.get_cmdline_user_args():
		var delay: int = scene.course_test_delay()
		if delay < 0:
			ok = false
		elif ok and delay:
			_delayed_until = Time.get_ticks_msec() + delay
			return
	_ready_to_swap(ok)

func _ready_to_swap(ok: bool) -> void:
	loaded = ok
	if not room.server:
		if Directory.can_send(multiplayer,1):
			_receipt.rpc_id(1, serial, _config if ok else "")
	elif not ok:
		abort("加载失败，请重试")
	else:
		receipts[0] = not room.dedicated or receipts[0]
		_try_commit()

@rpc("any_peer","call_remote","reliable")
func _receipt(number: int, signature: String) -> void:
	var slot: int = room._sender()
	if not room.server or slot < 0 or number != serial or not busy():
		return
	if signature != _config:
		abort("关卡版本不一致或加载失败")
		return
	receipts[slot] = true
	_try_commit()

func _try_commit() -> void:
	if Time.get_ticks_msec() >= deadline:
		abort("换关超时，请重试")
	elif loaded and receipts.all(func(v): return v) and room.paired():
		for peer in room._targets():
			_commit.rpc_id(peer, serial)
		_commit(serial)
		room._publish()

@rpc("authority","call_remote","reliable")
func _commit(number: int) -> void:
	if not loaded or not busy() or number != serial:
		return
	epoch = serial
	room.route = _route
	room.layout = _layout
	room.room_config = _config
	room.get_parent().install_course(_world.get_node("Trail"))
	_clear()
	room.start_round(false)

func cancel() -> void:
	if not busy():
		return
	if room.server:
		abort("已取消换关")
	elif Directory.can_send(multiplayer,1):
		_cancel.rpc_id(1, serial)

@rpc("any_peer","call_remote","reliable")
func _cancel(number: int) -> void:
	if room.server and room._sender() >= 0 and number == serial and busy():
		abort("已取消换关")

func abort(reason: String) -> void:
	if not room.server or not busy():
		return
	for peer in room._targets():
		_aborted.rpc_id(peer,serial,reason)
	_aborted(serial,reason)
	room._publish()

@rpc("authority","call_remote","reliable")
func _aborted(number: int, reason: String) -> void:
	if number != serial or not busy():
		return
	_clear()
	notice = reason
	room.choices.fill(0)
	room.ready_flags.fill(false)

func _process(_delta: float) -> void:
	if _delayed_until and Time.get_ticks_msec() >= _delayed_until:
		_delayed_until = 0
		_ready_to_swap(true)
	if busy() and room.server and Time.get_ticks_msec() >= deadline:
		abort("换关超时，请重试")
