extends Node

signal changed
const Catalog = preload("res://levels/catalog.gd")
const Transfer = preload("res://net/level_transfer.gd")
var transfer := Transfer.new()
const Coop = preload("res://ride/coop_progress.gd")
var coop := Coop.new()
var proposal := {}
var continue_votes := [false,false]
var _offered := [false,false]
const CONNECT_MS := 5000
const RESERVE_MS := 30000
const EXPIRED := "原座位已失效，请重新加入并选腿"
const Info = preload("res://build_info.gd")
const PORT := 27431
enum State { HOME, CONNECTING, LOBBY, COUNTDOWN, RUNNING }
var state := State.HOME
var server := false
# The LAN host occupies slot 0 locally. A dedicated room binds both slots to ENet peers.
const Directory = preload("res://net/private_rooms.gd")
var directory: Directory
var admissions := ""
var room_code := ""
var admission := ""
var room_tls: TLSOptions
var original_port := 0
var dedicated := false
var connections: Array[int] = [0,0]
var guest: int:
	get: return connections[1]
	set(value): connections[1] = value
var remote_slot := 1
var partner_present := false
var tickets: Array[String] = ["",""]
var seats: Array[int] = [0, 0] # 0 = unassigned, 1 = left, 2 = right
var ready_flags: Array[bool] = [false, false]
const RideControls = preload("res://ride/ride_controls.gd")
const RideFacts = preload("res://ride/ride_facts.gd")
var facts := RideFacts.new()
const Partner = preload("res://ride/practice_partner.gd")
const Drill = preload("res://ride/practice_drill.gd")
const Records = preload("res://ride/practice_records.gd")
var records := Records.new()
var drill := Drill.new()
var practice := false
var waiting_for_restart := false
var _paused_velocity := Vector3.ZERO
var _paused_spin := Vector3.ZERO
const Signals = preload("res://ride/team_signals.gd")
var calls := Signals.new()
var controls := RideControls.new()
var pressed: Array[bool]:
	get: return controls.pressed
var countdown := 0
var notice := ""
var strokes: int:
	get: return controls.strokes
var last_side: int:
	get: return controls.last_side
var port := PORT
var protocol := Info.PROTOCOL
const Bike = preload("res://physics/bike.gd")
const Config = preload("res://net/ride_config.gd")
var tuning := Config.Tuning.new()
var room_config := ""
var bike: Bike
const Park = preload("res://physics/park.gd")
var attempt := 0
var assist := 2
const CourseRun = preload("res://ride/course_run.gd")
const ProgressStore = preload("res://ride/progress_store.gd")
var layout: Park.Layout
const TrailRoute = preload("res://levels/trail_route.gd")
const TrailRoad = preload("res://levels/trail_road.gd")
var route: TrailRoute
var run: CourseRun
const RideSync = preload("res://net/ride_sync.gd")
var ride_sync := RideSync.new()
const RideRecorder = preload("res://ride/ride_recorder.gd")
var recorder := RideRecorder.new()
var _ride_rows := []
var received: Array[int] = [-1, -1]
var sample := {}
const SyncClock = preload("res://net/clock.gd")
const Inputs = preload("res://net/inputs.gd")
var clock := SyncClock.new()
var streams := [Inputs.new(), Inputs.new()]
const Playback = preload("res://net/playback.gd")
var playback := Playback.new()
var snapshot_hz := Playback.HZ
var event_id := 0
var settlements := 0
var paused := false
var resume_key := ""
var resume_address := ""
var _returning_guest := false
var reserve_until := 0
var last_signal: Array[int] = [0,0]
var unloaded: Array[bool] = [false,false]
var first_clock := SyncClock.new()
var muted := false # Explicit test harness only.
var local_down := false
var local_seq := 0
var next_probe := 0
var outgoing := 0
var tick_at := 0
var started := 0
var pending := {}
# Account per connection, separately from gameplay's sequence and attempt rules.
const RPC_CAPS := {"control":24, "input":180, "clock":24}
var budgets := {}

func _allow(id: int, kind: String, now: int) -> bool:
	if not dedicated:
		return true
	if id not in connections or id <= 1:
		return false
	if not budgets.has(id):
		budgets[id] = {}
	var limits: Dictionary = budgets[id]
	if not limits.has(kind) or now >= limits[kind].until:
		limits[kind] = {"until":now+1000,"left":RPC_CAPS[kind]}
	if limits[kind].left <= 0:
		return false
	limits[kind].left -= 1
	return true
var retry_address := ""
var host_retry := false

func _mark(event: String) -> void:
	print("BB ", event, " t_ms=", Time.get_ticks_msec(), " elapsed_ms=", Time.get_ticks_msec() - started)

func config_id() -> String:
	return config_for(layout,route)

func config_for(course: Park.Layout, path: TrailRoute) -> String:
	var base := Config.signature(course, tuning)
	return base if not path else (base + path.signature()).sha256_text()

func _begin(as_host: bool, address := "") -> void:
	started = Time.get_ticks_msec()
	room_config = config_id()
	if dedicated or "--bb-test" in OS.get_cmdline_user_args():
		print("BB_CONFIG ", room_config, " route=", Catalog.identify(route))
	host_retry = as_host
	retry_address = address
	_mark("host" if as_host else "join")

func retry() -> void:
	if host_retry:
		host()
	elif not retry_address.is_empty():
		join(retry_address,not room_code.is_empty())

func _targets() -> Array[int]:
	var ids: Array[int] = []
	if server:
		for id in connections:
			if id != 0 and Directory.can_send(multiplayer,id):
				ids.append(id)
	elif guest and Directory.can_send(multiplayer,1):
		ids.append(1)
	return ids

func _sender() -> int:
	var id := multiplayer.get_remote_sender_id()
	return connections.find(id) if server and id > 1 else -1

func paired() -> bool:
	if not server:
		return partner_present
	return practice or (guest != 0 and (not dedicated or connections[0] != 0))

func private_room(code := "") -> void:
	if state != State.HOME or Catalog.identify(route).is_empty() or (code.is_empty() and route.route_id != CourseRun.Forest.ID):
		return
	if not code.is_empty() and not Directory.valid_code(code):
		notice = Directory.ERRORS.INVALID
		changed.emit()
		return
	_clear_private()
	resume_key = ""
	retry_address = ""
	host_retry = false
	state = State.CONNECTING
	notice = "正在联系房间服务"
	started = Time.get_ticks_msec()
	directory = Directory.new()
	add_child(directory)
	directory.resolved.connect(_resolved)
	changed.emit()
	directory.lookup(code.to_upper(), protocol, Info.BUILD, config_id())

func _resolved(info: Dictionary, error: String) -> void:
	if state != State.CONNECTING:
		return
	var destination := directory.destination
	room_tls = directory.tls
	directory.queue_free()
	directory = null
	if error:
		leave(error)
		return
	original_port = port
	port = int(info.port)
	room_code = info.code
	admission = info.grant
	state = State.HOME
	join(destination,true)

func _clear_private() -> void:
	if directory:
		directory.queue_free()
		directory = null
	if original_port:
		port = original_port
		original_port = 0
		resume_key = ""
		retry_address = ""
	room_code = ""
	room_tls = null
	admission = ""

func _pending(id: int) -> void:
	if server:
		if dedicated and pending.size() >= 4:
			multiplayer.multiplayer_peer.disconnect_peer(id)
			return
		pending[id] = {"until":Time.get_ticks_msec()+CONNECT_MS, "handled":false}

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		if practice:
			pause_practice()
			return
		if not dedicated and state == State.RUNNING:
			act("pedal", 0)
			act("lean", 0)
			act("brake", 0)
			act("crouch", 0)

func _init() -> void:
	transfer.name = "LevelTransfer"
	add_child(transfer)
	ride_sync.name = "RideSync"
	add_child(ride_sync)

func _ready() -> void:
	if not dedicated:
		_attach_recorder()
	_setup_room()

func _attach_recorder() -> void:
	recorder.warning.connect(_save_warning)
	var path := RideRecorder.storage_path()
	var err := recorder.attach(ride_sync.receiver,path)
	if err == OK:
		coop.open()
	else:
		coop.open("")
		_save_warning("测试目录无效，骑行档案已禁写" if path.is_empty() else "骑行档案只读，无法保存进度")

func _setup_room() -> void:
	if layout == null:
		layout = load(Park.DEFAULT_PATH)
	_new_run()
	multiplayer.connected_to_server.connect(_connected)
	multiplayer.connection_failed.connect(_failed)
	multiplayer.server_disconnected.connect(_lost)
	multiplayer.peer_disconnected.connect(_departed)
	multiplayer.peer_connected.connect(_pending)

func _save_warning(message: String) -> void:
	push_warning(message)
	notice = message
	if ride_sync.is_inside_tree():
		changed.emit()

func _bind_peers() -> void:
	ride_sync.first_peer = connections[0]
	ride_sync.guest = connections[1]

func _exit_tree() -> void:
	facts.detach()
	ride_sync.first_peer = 0
	ride_sync.guest = 0
	_flush_ride()
	if recorder.shutdown() != OK:
		push_warning("退出时未能保存全部骑行进度")

enum Replay { NONE, FULL, TRIAL, SWITCH }
var choices: Array[int] = [Replay.NONE, Replay.NONE]

func _new_run() -> void:
	choices.fill(Replay.NONE)
	calls.clear()
	facts.detach()
	run = CourseRun.new(layout,route)
	run.flight_event.connect(_on_flight)
	_ride_rows.clear()
	ride_sync.clear_sender()
	run.events.recorded.connect(_ride_rows.append)
	run.history.sampled.connect(ride_sync.sample)

func _flush_ride() -> void:
	if server and run and not run.trial:
		recorder.path = sample.get("trail",{}).get("path",[])
		ride_sync.publish(run.events.summary(), _ride_rows, [])
		_ride_rows.clear()

func _on_flight(kind: String, tick: int, meters: float, air_ticks: int) -> void:
	if not run.trial:
		run.events.append(run.ride_ticks, kind, -1, {"meters":meters, "air_ticks":air_ticks})
	var suffix := " air_ticks=%d" % air_ticks if air_ticks else ""
	_mark("%s attempt=%d tick=%d m=%.2f%s" % [kind, attempt, tick, meters, suffix])

func _reset_room() -> void:
	transfer.reset()
	proposal = {}
	continue_votes.fill(false)
	_offered.fill(false)
	ride_sync.first_peer = 0
	ride_sync.guest = 0
	_returning_guest = false
	if server:
		resume_key = ""
	practice = false
	waiting_for_restart = false
	drill = Drill.new()
	paused = false
	reserve_until = 0
	local_down = false
	local_seq = 0
	unloaded.fill(false)
	last_signal.fill(0)
	if is_instance_valid(bike):
		bike.queue_free()
		bike = null
	sample = {}
	clock = SyncClock.new()
	playback.clear(0)
	event_id = 0
	settlements = 0
	next_probe = 0
	streams = [Inputs.new(), Inputs.new()]
	assist = 2
	_new_run()
	attempt = 0
	connections.fill(0)
	tickets.fill("")
	first_clock = SyncClock.new()
	remote_slot = 1
	partner_present = false
	seats.assign([0, 0])
	ready_flags.assign([false, false])
	controls = RideControls.new()
	countdown = 0

func leave(message := "", shutting_down := false) -> void:
	ride_sync.guest = 0
	ride_sync.first_peer = 0
	_flush_ride()
	if not dedicated and not practice and not run.trial:
		ProgressStore.save(sample)
	if server or message.is_empty() or (state == State.LOBBY and not paused):
		resume_key = ""
	if message.is_empty() or resume_key.is_empty():
		_clear_private()
	if resume_key.is_empty():
		recorder.close_incomplete()
	state = State.HOME
	pending.clear()
	budgets.clear()
	if message.is_empty():
		retry_address = ""
		host_retry = false
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	# A terminating server has no lobby to return to. Let the scene tree remove
	# cached RPC nodes on exit instead of clearing their signals a second time.
	if not (dedicated and shutting_down):
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_reset_room()
	server = false
	notice = message
	changed.emit()

func start_practice() -> void:
	if state != State.HOME:
		return
	_clear_private()
	# Remain on OfflineMultiplayerPeer. No socket, fake guest ID or RPCs.
	started = Time.get_ticks_msec()
	server = true
	practice = true
	records.open(layout, config_id())
	resume_key = ""
	notice = ""
	state = State.LOBBY
	act("seat", 1)

func pause_practice() -> void:
	if not practice:
		return
	if state == State.RUNNING and not run.finished:
		_pause()
	elif state == State.COUNTDOWN:
		countdown = 0
		state = State.LOBBY
		ready_flags[0] = false
		changed.emit()

func repeat_practice() -> void:
	if not practice or not run.finished:
		return
	var side := seats[0]
	var level := assist
	var preferred := run.trail.preferred_exit if run.trail else &""
	var selection := drill.mode
	_reset_room()
	assist = level
	drill.mode = selection
	if run.trail:
		run.trail.preferred_exit = preferred
	practice = true
	state = State.LOBBY
	act("seat", side)

func can_retry_section() -> bool:
	return route != null and route.route_id == CourseRun.Forest.ID and drill.mode == Drill.FULL

func _progress_event(kind: String, frame: Dictionary) -> void:
	if practice or dedicated or run.trial or kind not in ["checkpoint","finish"]:
		return
	var id := Catalog.identify(route)
	if id.is_empty() or frame.get("trail",{}).get("route") != route.route_id:
		return
	var done := Catalog.completed(id, frame, false)
	if (kind == "finish") != done:
		return
	var row := Coop.point(id,frame.trail.path,done)
	if not row.is_empty() and frame.cp == row.cp:
		coop.record(row)

func _local_offer() -> Dictionary:
	if Catalog.identify(route).is_empty():
		return {}
	return coop.proposal()

func _consider_offer(candidate: Dictionary) -> void:
	if candidate.is_empty():
		return
	# Break equal-distance branch ties independently of host or arrival order.
	var equal := Coop.rank(candidate) == Coop.rank(proposal)
	if Coop.rank(candidate) > Coop.rank(proposal) or (equal and str(candidate.path) < str(proposal.path)):
		proposal = candidate
		continue_votes.fill(false)
		ready_flags.fill(false)

@rpc("any_peer","call_remote","reliable")
func _offer(candidate: Dictionary) -> void:
	var index := _sender()
	if not server or index < 0 or _offered[index] or state != State.LOBBY or paused or transfer.busy() \
			or Catalog.identify(route).is_empty():
		return
	_offered[index] = true
	if Coop.valid(candidate) and not candidate.done:
		_consider_offer(candidate)
		_publish()

func resume_destination() -> StringName:
	if state == State.LOBBY and not paused and not practice and not proposal.is_empty() and continue_votes == [true,true]:
		return StringName(proposal.id)
	return &""

func other_course() -> StringName:
	if practice or state != State.RUNNING:
		return &""
	var id := Catalog.identify(route)
	if not Catalog.completed(id, sample, run.trial):
		return &""
	return Catalog.START if id == Catalog.SECOND else Catalog.next_level(id, sample, false)

func quick_replay(mode := Replay.FULL) -> void:
	if transfer.busy() or (mode == Replay.SWITCH and other_course().is_empty()):
		return
	if mode == Replay.TRIAL and not can_retry_section():
		return
	if state != State.RUNNING or not sample.get("done", false):
		return
	if practice:
		repeat_practice()
		if mode == Replay.TRIAL:
			run.start_trial()
		act("ready", 1)
	else:
		act("rematch", Replay.NONE if choices[local_index()] == mode else mode)

func _rematch(index: int, value: int) -> void:
	if not server or practice or not paired() or state != State.RUNNING or not run.finished or value not in Replay.values():
		return
	if transfer.busy() or (value == Replay.TRIAL and not can_retry_section()):
		return
	if value == Replay.SWITCH and other_course().is_empty():
		return
	transfer.notice = ""
	choices[index] = value
	ready_flags[index] = value != Replay.NONE
	if value != Replay.NONE and choices[1-index] == value:
		if config_id() != room_config:
			leave(Config.MISMATCH)
			return
		if value == Replay.SWITCH:
			_publish()
			transfer.begin(other_course())
			return
		start_round(value == Replay.TRIAL)
	_publish()

func start_round(trial: bool) -> void:
	var resume := resume_destination()
	# Retain seats, assist and monotonically increasing attempt/event ids.
	if is_instance_valid(bike):
		bike.queue_free()
		bike = null
	_new_run()
	if trial:
		run.start_trial()
	elif not resume.is_empty():
		run.continue_at(proposal.path)
	continue_votes.fill(false)
	proposal = {}
	controls = RideControls.new()
	streams = [Inputs.new(), Inputs.new()]
	received.fill(-1)
	local_seq = 0
	local_down = false
	sample = {}
	playback.clear(attempt)
	state = State.COUNTDOWN
	countdown = 3
	tick_at = Time.get_ticks_msec() + 1000

func cycle_drill(direction: int) -> void:
	if not route and practice and state == State.LOBBY and not paused:
		drill.mode = posmod(drill.mode + direction, Drill.TITLES.size())
		changed.emit()

func host() -> void:
	if state != State.HOME:
		return
	_clear_private()
	_begin(true)
	var cert_path := OS.get_environment("BB_SERVER_CERT")
	if dedicated:
		multiplayer.server_relay = false
	if dedicated and not cert_path.is_empty():
		var key := CryptoKey.new()
		var cert := X509Certificate.new()
		var socket := WebSocketMultiplayerPeer.new()
		socket.inbound_buffer_size = 16384
		if key.load(OS.get_environment("BB_SERVER_KEY")) != OK or cert.load(cert_path) != OK \
				or socket.create_server(port,"127.0.0.1",TLSOptions.server(key,cert)) != OK:
			leave("专用服证书或监听端口不可用")
			return
		multiplayer.multiplayer_peer = socket
	else:
		var peer := ENetMultiplayerPeer.new()
		if dedicated:
			peer.set_bind_ip("127.0.0.1")
		if peer.create_server(port, 4 if dedicated else 3) != OK:
			leave("无法建房，UDP %d 可能被占用或受限。" % port)
			return
		multiplayer.multiplayer_peer = peer
	server = true
	notice = ""
	state = State.LOBBY
	changed.emit()

func join(address: String, private_retry := false) -> void:
	if state != State.HOME:
		return
	if not private_retry:
		_clear_private()
	elif room_code.is_empty() or (not room_tls and address != Directory.LOCAL) or (retry_address and address != retry_address):
		leave(Directory.INVALID_CONFIG)
		return
	if not private_retry and (not address.is_valid_ip_address() or ":" in address or address in ["0.0.0.0", "255.255.255.255"]):
		retry_address = ""
		host_retry = false
		leave("请输入房主的 IPv4 地址，例如 192.168.1.8。")
		return
	_begin(false, address)
	if private_retry and room_tls:
		var socket := WebSocketMultiplayerPeer.new()
		if socket.create_client("wss://%s:%d" % [address,port],room_tls) != OK:
			leave("无法与私房建立加密连接")
			return
		multiplayer.multiplayer_peer = socket
	else:
		var peer := ENetMultiplayerPeer.new()
		if peer.create_client(address, port) != OK:
			leave("无法初始化网络，请检查网络连接。")
			return
		multiplayer.multiplayer_peer = peer
	state = State.CONNECTING
	notice = "连接中…"
	changed.emit()

func _connected() -> void:
	if state == State.CONNECTING:
		# Keep three arguments so protocol 4 peers can still report a version error.
		var key := resume_key if resume_address == retry_address else ""
		_hello.rpc_id(1, protocol, Info.BUILD + "|" + room_config, admission if admission else key)
		admission = ""

func _failed() -> void:
	if state == State.CONNECTING:
		if room_code:
			leave("房间连接失败，请检查服务或重新获取房间码")
			return
		leave("连接失败，请检查房主地址、局域网与 UDP %d。" % port)

func _lost() -> void:
	if not server and state != State.HOME:
		# The reliable opening is sent just before the RUNNING sync assigns attempt.
		var unopened := (attempt == 0 or (state == State.COUNTDOWN and not paused)) and not recorder.has_active_run()
		if state != State.CONNECTING and (unopened or sample.get("done", false)):
			resume_key = ""
		if not resume_key.is_empty():
			recorder.suspend_run(Time.get_ticks_msec() + RESERVE_MS,true)
		leave("私房连接中断，服务重启后请重新建房" if room_code else "房主已退出或连接中断，请确认房间后重试。")

func _departed(id: int) -> void:
	pending.erase(id)
	budgets.erase(id)
	if not server or not id or id not in connections:
		return
	var index := connections.find(id)
	connections[index] = 0
	_bind_peers()
	transfer.abort("队友已离开")
	if bike and (paused or not bike.freeze):
		if not reserve_until:
			reserve_until = Time.get_ticks_msec() + RESERVE_MS
		_pause()
		return
	if dedicated:
		_reopen()
		return
	if run.finished and not run.trial:
		ProgressStore.save(sample)
	_flush_ride()
	recorder.close_incomplete()
	var keep := seats[0]
	_reset_room()
	seats[0] = keep
	state = State.LOBBY
	notice = "队友已离开"
	changed.emit()

func _reopen() -> void:
	# Never reuse a token while another rider is still connected.
	var keep := connections.duplicate()
	var previous := seats.duplicate()
	var token := attempt
	var serial := event_id
	var epoch := transfer.epoch
	var request := transfer.serial
	_reset_room()
	state = State.LOBBY
	connections.assign(keep)
	_bind_peers()
	if _targets().size():
		attempt = token
		event_id = serial
		transfer.epoch = epoch
		transfer.serial = request
		for i in 2:
			if connections[i] and Directory.can_send(multiplayer,connections[i]):
				seats[i] = previous[i]
				_issue_ticket(i)
	_publish()

func _issue_ticket(index: int) -> void:
	tickets[index] = Crypto.new().generate_random_bytes(16).hex_encode()
	_ticket.rpc_id(connections[index],tickets[index],index,ride_sync.head.get("run_id","") if paused and not run.trial else "")

func _admit(key: String) -> int:
	if not Directory.valid_code(key,32):
		return -1
	for index in 2:
		if connections[index]:
			continue
		var path := admissions.path_join("admit-%d.json" % index)
		if not FileAccess.file_exists(path):
			continue
		var json := JSON.new()
		if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
			continue
		var grant: Dictionary = json.data
		if grant.get("token") == key and grant.get("expires",0) > Time.get_unix_time_from_system():
			if DirAccess.remove_absolute(path) == OK:
				return index
	return -1

func _available_slot(key: String) -> int:
	for index in range(0 if dedicated else 1, 2):
		if connections[index]:
			continue
		if not paused or (not key.is_empty() and tickets[index] == key):
			return index
	return -1

@rpc("any_peer", "call_remote", "reliable")
func _hello(version: int, build: String, key: String) -> void:
	if not server:
		return
	var id := multiplayer.get_remote_sender_id()
	if id in connections or id not in pending:
		return
	# A failed handshake can receive one rejection but cannot be retried in-place.
	if build.length() > 128 or key.length() > 32 or pending[id].handled or pending[id].until <= Time.get_ticks_msec():
		multiplayer.multiplayer_peer.disconnect_peer(id)
		return
	pending[id].handled = true
	# RPCs can arrive before this frame's timeout processing.
	_expire_reservation(Time.get_ticks_msec())
	var index := -1
	if version != protocol or build.get_slice("|", 0) != Info.BUILD:
		_reject.rpc_id(id, "版本不匹配，请使用相同构建")
	elif build != Info.BUILD + "|" + room_config or config_id() != room_config:
		print("BB_CONFIG mismatch current=",config_id(), " expected=",room_config)
		_reject.rpc_id(id, Config.MISMATCH)
	elif not paused and admissions.is_empty() and not key.is_empty():
		_reject.rpc_id(id, EXPIRED)
	else:
		index = _admit(key) if not admissions.is_empty() and not paused else _available_slot(key)
		if index < 0:
			_reject.rpc_id(id, EXPIRED if not admissions.is_empty() and not key.is_empty() else "房间已满")
			return
		pending.erase(id)
		connections[index] = id
		if index == 0:
			first_clock = SyncClock.new()
		else:
			clock = SyncClock.new()
		last_signal[index] = Time.get_ticks_msec()
		if paired():
			reserve_until = 0
		if not paused and not dedicated:
			_consider_offer(_local_offer())
		_issue_ticket(index)
		_bind_peers()
		_mark("handshake")
		notice = ""
		_publish()
		if paused:
			recorder.resume_run(ride_sync.head.get("run_id",""))
			ride_sync.reopen()
			_restore.rpc_id(id,snapshot())

@rpc("authority","call_remote","reliable")
func _ticket(key: String, index := 1, restored_id := "") -> void:
	if state != State.CONNECTING and (state == State.HOME or index != remote_slot):
		return
	remote_slot = index
	# The server rotates tickets on every admission, including a valid return.
	var same_run: bool = not restored_id.is_empty() and restored_id == ride_sync.head.get("run_id")
	_returning_guest = not resume_key.is_empty() and (key == resume_key or same_run) and resume_address == retry_address
	if not _returning_guest:
		recorder.close_incomplete()
	resume_key = key
	resume_address = retry_address
	if not _returning_guest and multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		var point := _local_offer()
		if not point.is_empty():
			_offer.rpc_id(1,point)

@rpc("authority","call_remote","reliable")
func _restore(frame: Dictionary) -> void:
	if paused and frame.attempt==attempt:
		recorder.resume_run(ride_sync.head.get("run_id",""),_returning_guest)
		_returning_guest = false
		ride_sync.resume()
		playback.clear(attempt)
		_accept(frame)
		if frame.get("cp",0) > 0:
			_progress_event("checkpoint",frame)

@rpc("authority", "call_remote", "reliable")
func _reject(reason: String) -> void:
	if state == State.CONNECTING:
		if reason == EXPIRED:
			resume_key = ""
		leave(reason)

func local_index() -> int:
	return 0 if server else remote_slot

func can_signal() -> bool:
	return state == State.RUNNING and not practice and not paused and paired() \
		and route != null and route.route_id == CourseRun.Forest.ID and not sample.is_empty() and not sample.done

func send_signal_request(kind: int) -> void:
	if not can_signal():
		return
	var reply_to: int = calls.current(1-local_index(),sample.tick).get("until", -1)
	if server:
		_apply_call(0, kind, reply_to)
	elif Directory.can_send(multiplayer,1):
		_call_request.rpc_id(1, attempt, kind, reply_to)

func _apply_call(player: int, kind: int, reply_to: int) -> void:
	if calls.apply(player, kind, reply_to, bike.frames):
		for id in _targets():
			_call_state.rpc_id(id, attempt, calls.slots)

@rpc("any_peer", "call_remote", "reliable")
func _call_request(token: int, kind: int, reply_to: int) -> void:
	var index := _sender()
	if index >= 0 and can_signal() and token == attempt and _allow(connections[index],"control",Time.get_ticks_msec()):
		_apply_call(index, kind, reply_to)

@rpc("authority", "call_remote", "reliable")
func _call_state(token: int, slots: Array) -> void:
	if not server and can_signal() and token == attempt:
		calls.slots = slots

func act(action: String, value := 0) -> void:
	if state < State.LOBBY or (not server and not Directory.can_send(multiplayer,1)):
		return
	if state == State.RUNNING:
		if action == "rematch" and not practice and sample.get("done", false):
			if server:
				_rematch(0, value)
			else:
				outgoing += 1
				_request.rpc_id(1, action, value, outgoing, attempt, assist)
			return
		if waiting_for_restart:
			# The restart tap must never become a premature right-foot stroke.
			if action == "pedal":
				if local_down and value == 0:
					waiting_for_restart = false
					bike.freeze = false
					bike.set_physics_process(true)
				local_down = value > 0
			return
		if action in Inputs.ACTIONS and not run.finished and not sample.get("done", false):
			if action == "lean" and practice and drill.mode == Drill.TURN and assist == 2:
				drill.lean_held = value == 1
			else:
				_send_input(action,value)
		return
	if not practice and action == "ready" and config_id() != room_config:
		leave(Config.MISMATCH)
		return
	outgoing += 1
	if server:
		_apply(0, action, value, outgoing, attempt)
	else:
		_request.rpc_id(1, action, value, outgoing, attempt, assist)

@rpc("any_peer", "call_remote", "reliable")
func _request(action: String, value: int, seq: int, token: int, level: int) -> void:
	var index := _sender()
	if index < 0 or action.length() > 8 or action not in ["seat","assist","ready","rematch","continue"] \
			or not _allow(connections[index],"control",Time.get_ticks_msec()):
		return
	if state == State.RUNNING and action == "rematch":
		if token == attempt and level == assist:
			_rematch(index, value)
		return
	if state == State.LOBBY:
		if token != attempt or (action == "ready" and level != assist):
			_publish()
			return
		_apply(index, action, value, seq, token)

func _peer_clock(id: int) -> SyncClock:
	return first_clock if server and connections[0] == id else clock

@rpc("any_peer","call_remote","unreliable",3)
func _probe(sent: int) -> void:
	var now := Time.get_ticks_msec()
	var id := multiplayer.get_remote_sender_id()
	if not muted and id in _targets() and _allow(id,"clock",now):
		_echo.rpc_id(id,sent,now,Time.get_ticks_msec())

@rpc("any_peer","call_remote","unreliable",3)
func _echo(sent: int, arrived: int, echoed: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not muted and id in _targets() and _allow(id,"clock",Time.get_ticks_msec()):
		_peer_clock(id).observe(sent,arrived,echoed,Time.get_ticks_msec())

func host_time() -> int:
	var now := Time.get_ticks_msec()
	return now if server else clock.peer_time(now)

func _send_input(action: String, value: int) -> void:
	var stream: Inputs = streams[local_index()]
	var packet := stream.capture(attempt,host_time(),action,value)
	if action=="pedal":
		local_down = value>0
		local_seq = packet[1]
	if muted:
		return
	if server:
		stream.enqueue(packet,attempt,Time.get_ticks_msec(),clock.delay())
	elif Directory.can_send(multiplayer,1):
		_inputs.rpc_id(1,stream.history.slice(-Playback.COPIES))

@rpc("any_peer","call_remote","unreliable",2)
func _inputs(batch: Array) -> void:
	var index := _sender()
	if index < 0 or state != State.RUNNING or run.finished or batch.size() > 4:
		return
	var now := Time.get_ticks_msec()
	if not _allow(connections[index],"input",now):
		return
	var delay := _peer_clock(connections[index]).delay()
	for p in batch:
		if p is PackedInt64Array:
			if streams[index].enqueue(p,attempt,now,delay):
				last_signal[index] = now
				unloaded[index] = false

func _scheduled(action: String,value: int,seq: int,token: int,index: int) -> void:
	_apply(index,action,value,seq,token,true)

func _apply(index: int, action: String, value: int, seq: int, token: int, scheduled := false) -> void:
	if state == State.RUNNING:
		if token != attempt or (not scheduled and seq <= received[index]) or not bike or bike.freeze:
			return
		received[index] = seq
		if action == "reset" and value == 1:
			run.request_reset(index, bike.frames)
		else:
			controls.apply(bike, index, seats[index], action, value, seq)
	elif state == State.LOBBY:
		_apply_lobby(index, action, value)

func _apply_lobby(index: int, action: String, value: int) -> void:
	if transfer.busy() or (paused and action!="ready"):
		return
	if action == "continue" and value in [0,1] and not proposal.is_empty() and paired():
		continue_votes[index] = bool(value)
		ready_flags.fill(false)
		transfer.notice = ""
	elif action == "assist" and index==0 and value in [0,1,2]:
		assist = value
		ready_flags.fill(false)
		ready_flags[1] = practice
	elif practice and action == "seat" and index == 0 and value in [1, 2]:
		seats.assign([value, 3-value])
		ready_flags.assign([false, true])
	elif action == "seat" and value in [0, 1, 2] and (value == 0 or value != seats[1-index]):
		seats[index] = value
		ready_flags[index] = false
	elif action == "ready" and seats[index] != 0 and paired() and value in [0,1]:
		if continue_votes[0] != continue_votes[1]:
			return
		ready_flags[index] = bool(value)
		if ready_flags[0] and ready_flags[1]:
			if not practice and config_id() != room_config:
				leave(Config.MISMATCH)
				return
			var destination := resume_destination()
			if not destination.is_empty():
				if destination != Catalog.identify(route):
					_publish()
					transfer.begin(destination)
					return
				run.continue_at(proposal.path)
			state = State.COUNTDOWN
			_mark("both_ready")
			countdown = 3
			tick_at = Time.get_ticks_msec() + 1000
	else:
		return
	_publish()

func _expire_reservation(now: int) -> void:
	if not server or not paused or paired() or not reserve_until or now < reserve_until:
		return
	recorder.close_incomplete()
	if dedicated:
		_reopen()
		return
	if not run.trial:
		ProgressStore.save(sample)
	_reset_room()
	notice = "重连等待结束，可重新选腿"
	changed.emit()

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	_expire_reservation(now)
	recorder.tick(now)
	if now >= next_probe and not muted:
		next_probe = now + 300
		for id in _targets():
			_probe.rpc_id(id,now)
	if state == State.CONNECTING and not directory and now - started >= CONNECT_MS:
		leave("连接超时，请检查地址、同网段与 UDP %d。请确认两端协议均为 %d。" % [port,protocol])
		return
	if not server:
		return
	for id: int in pending.keys():
		if now >= pending[id].until:
			pending.erase(id)
			multiplayer.multiplayer_peer.disconnect_peer(id)
	if state == State.COUNTDOWN and now >= tick_at:
		countdown -= 1
		tick_at += 1000
		if countdown == 0:
			if not practice and config_id() != room_config:
				leave(Config.MISMATCH)
				return
			state = State.RUNNING
			if paused:
				_resume()
			else:
				spawn("start")
			_publish()
			_event("start")
			_mark("ride_ready")
			return
		_publish()

func _release_remote(index := 1) -> void:
	var input: Inputs = streams[index]
	input.unload()
	# The next pedal edge must follow a release, even for an analog trigger.
	var serial: int = bike.crank.serial[seats[index]-1]
	controls.release(bike, index, seats[index], maxi(input.applied, serial) + 1)
	run.votes[index] = 0
	unloaded[index] = true

func _pause() -> void:
	calls.clear()
	# A second disconnect during the resume countdown must not overwrite
	# the pre-freeze velocity. Preserve flight through a network pause.
	if not paused:
		var keep_motion: bool = practice or (bike.frames > 2 and bike.loads.max() == 0)
		_paused_velocity = bike.linear_velocity if keep_motion else Vector3.ZERO
		_paused_spin = bike.angular_velocity if keep_motion else Vector3.ZERO
	paused = true
	countdown = 0
	state = State.LOBBY
	bike.set_physics_process(false)
	bike.freeze = true
	ready_flags.assign([false, practice])
	run.votes.fill(0)
	_clear_controls()
	sample = snapshot()
	_flush_ride()
	recorder.suspend_run(reserve_until)
	notice = "练习已暂停" if practice else "骑行暂停，等待队友重新连接"
	_publish()
	for id in _targets():
		_restore.rpc_id(id,sample)

func _clear_controls() -> void:
	drill.release_keys()
	local_down = false
	local_seq = 0
	streams = [Inputs.new(),Inputs.new()]
	received.fill(-1)
	controls.suspend(bike, "pause")

func _resume() -> void:
	paused = false
	attempt += 1
	last_signal.fill(Time.get_ticks_msec())
	unloaded.fill(false)
	_clear_controls()
	bike.freeze = waiting_for_restart
	bike.linear_velocity = _paused_velocity
	bike.angular_velocity = _paused_spin
	bike.set_physics_process(not waiting_for_restart)
	run.reason = "resume"
	sample = snapshot()

func predict_leg(now: int) -> int:
	if sample.is_empty() or sample.active<0:
		return -1 if sample.is_empty() else sample.leg
	var horizon := clampi(now-sample.stamp+clock.delay(),0,120)
	var phase := fposmod(sample.angle,PI)
	return 1-sample.leg if phase+sample.rpm*TAU/60*horizon/1000.0 >= PI else sample.leg

func spawn(cause: String) -> void:
	calls.clear()
	local_down = false
	local_seq = 0
	last_signal.fill(Time.get_ticks_msec())
	unloaded.fill(false)
	if bike:
		run.retire_attempt(bike.crank, cause)
		controls.suspend(bike, "respawn")
		if server and cause not in ["start","resume"]:
			var tick := maxi(run.ride_ticks, run.events.summary().tick)
			run.events.locate(str(run.trail.current.segment_id) if run.trail else "park", run.checkpoint, bike.position)
			run.events.append(tick, "retry", -1, {"reason":cause, "falls":run.falls})
		facts.detach()
		bike.free()
	attempt += 1
	streams = [Inputs.new(), Inputs.new()]
	if practice:
		drill.prepare(run, seats[0]-1)
	var distance := run.begin_attempt(cause)
	received.fill(-1)
	controls = RideControls.new()
	bike = Bike.new()
	bike.cfg = tuning.duplicate()
	bike.cfg.assist = assist
	add_child(bike)
	if run.trail:
		TrailRoad.enable_rails(bike)
		var origin := run.trail.spawn_frame()
		bike.basis = Basis.looking_at(origin.forward,origin.up)
		bike.position = origin.center + origin.up*bike.cfg.center_height
	else:
		bike.place(distance, 0, 0, true)
	# With the AI on the left, automatic restarts would repeatedly penalize
	# an idle learner. The first start and deliberate resets still start normally.
	waiting_for_restart = practice and seats[0] == 2 and cause == "relay"
	if waiting_for_restart:
		bike.freeze = true
		bike.set_physics_process(false)
	if server and cause == "start" and not run.trial:
		recorder.bind_seat(local_index(),seats)
		var config := config_id()
		run.events.locate(str(run.trail.current.segment_id) if run.trail else "park", run.checkpoint, bike.position)
		run.events.begin({"config":config, "route":str(route.route_id) if route else "park",
			"route_version":route.signature() if route else config, "practice":practice,
			"mode":drill.mode if not run.resumed_cp else -1, "seats":seats, "assist":assist})
	if server and not run.trial:
		facts.bind(bike, controls, run)
		_flush_ride()
	playback.clear(attempt)
	sample = snapshot()
	_mark("attempt=%d cp=%d cause=%s" % [attempt, run.checkpoint, cause])

func snapshot() -> Dictionary:
	var f := bike.snapshot()
	f.merge({"stamp":Time.get_ticks_msec(),"velocity":bike.linear_velocity,
		"wheel_rate":f.speed/bike.cfg.radius, "down":pressed.duplicate(),"count":strokes,"last":last_side,
		"ack":[streams[0].applied,streams[1].applied], "attempt":attempt, "tick":bike.frames})
	run.write_frame(f, -bike.position.z)
	if run.finished:
		# Terminal reliable snapshot only. Motion packets stay the same size.
		f.team = run.team_result(bike.crank)
		if route and route.route_id == CourseRun.Forest.ID:
			f.review = run.stats.summary()
	if practice:
		f.streak = bike.crank.streak
	return f

func _physics_process(_dt: float) -> void:
	if state != State.RUNNING:
		return
	if not server:
		# A one-way outage must also stop the authority. Stop heartbeats when blind.
		if not sample.is_empty() and host_time()-sample.stamp > 500:
			return
		if Engine.get_physics_frames() % 2 == 0 and not sample.get("done",false):
			_send_input("",0)
		return
	if not bike or bike.freeze:
		return
	for index in 2:
		if not connections[index]:
			continue
		var gap := Time.get_ticks_msec()-last_signal[index]
		if gap>=1500:
			_pause()
			return
		if gap>=350 and not unloaded[index]:
			_release_remote(index)
	var old_cp := run.checkpoint
	var old_attempt := attempt
	if attempt > 0:
		if practice and drill.mode == Drill.TURN and assist == 2:
			var lean := drill.assisted_lean(sample, layout, seats[0]-1)
			if lean != streams[0].keys[Inputs.ACTIONS.find("lean")]:
				_send_input("lean", lean)
		for i in 2:
			if practice and i == 1:
				# Read the human's brake/reset after consuming this tick's local events.
				Partner.queue_actions(sample, seats[1]-1, layout, streams[1], Time.get_ticks_msec(),
					bike.brakes[seats[0]-1], run.votes[0] > 0, drill.mode == Drill.STOP)
			streams[i].drain(Time.get_ticks_msec(),bike.frames,_scheduled.bind(i))
		var cause := run.advance(bike)
		if practice and drill.mode == Drill.FULL:
			drill.ticks += 1
		if practice and drill.mode != Drill.FULL and cause.is_empty():
			drill.advance(run, bike, seats[0]-1)
			if not drill.result.is_empty():
				run.finished = true
		if run.trial and not cause.is_empty():
			run.end_trial(cause)
			cause = ""
		if not cause.is_empty():
			spawn(cause)
			_publish()
		elif run.finished:
			if practice and drill.mode != Drill.FULL:
				run.events.append(run.ride_ticks, "drill", -1, {"passed":drill.passed})
			else:
				run.events.append(run.ride_ticks, "finish", -1, {})
			bike.freeze = true
			bike.set_physics_process(false)
	sample = snapshot()
	if run.finished or run.checkpoint != old_cp or run.ride_ticks % 60 == 0 \
			or (run.ride_ticks % 6 == 0 and not _ride_rows.is_empty()):
		_flush_ride()
	if run.finished:
		if practice and not run.trial and (drill.mode == Drill.FULL or drill.passed):
			records.record(drill.mode, seats[0], assist, drill.ticks)
		if not practice:
			ready_flags.fill(false)
			_publish()
		_event("finish")
	elif attempt!=old_attempt:
		_event("reset")
	elif run.checkpoint != old_cp:
		_event("checkpoint")
	elif guest and Engine.get_physics_frames() % (60 / snapshot_hz) == 0:
		var payload := RideSync.encode_motion(_motion_payload())
		for id in _targets():
			_motion.rpc_id(id,payload)

# Ordered integer fields in protocol 9. Leave room for the longest path,
# all splits and localized crank feedback in the same motion packet.
const TRAIL_COUNTERS := ["cp", "gate", "falls", "jumps", "votes", "braking", "crouching", "relay"]

# Keep the high-rate channel under ENet's MTU. Shared route data is
# reconstructed locally, reliable checkpoint/restore messages stay complete.
func _motion_payload() -> Dictionary:
	if not route:
		return sample
	var frame := sample.duplicate()
	# Derivable wheel rate and authority-only velocity are not needed on
	# the high-rate trail channel. Keep them on reliable full snapshots.
	frame.erase("velocity")
	frame.erase("wheel_rate")
	var t: Dictionary = frame.trail
	var counters := PackedInt32Array()
	for key in TRAIL_COUNTERS:
		counters.append(frame[key])
		frame.erase(key)
	if t.has("last_split"):
		counters.append_array(t.last_split)
	frame.trail = [t.path,t.s,t.aim,t.marker,t.exit,t.total,counters]
	if t.has("timber"):
		frame.trail.append(t.timber)
		if t.has("coop"):
			frame.trail.append(t.coop)
	frame.trail.append(frame.experience)
	frame.erase("experience")
	return frame

func _event(kind: String) -> void:
	_progress_event(kind,sample)
	event_id += 1
	if kind == "finish":
		settlements += 1
	for id in _targets():
		_critical.rpc_id(id,event_id,kind,sample)

@rpc("authority","call_remote","reliable")
func _critical(id: int, kind: String, frame: Dictionary) -> void:
	if server or state!=State.RUNNING or id<=event_id or frame.attempt!=attempt or sample.get("done",false):
		return
	if kind=="finish":
		if not frame.done or frame.tick < playback.tick:
			return
		# A reliable finish supersedes a start/motion sample at the very same tick.
		playback.clear(attempt)
		settlements += 1
	event_id = id
	_accept(frame)
	# A newer motion packet may already be on screen. Only the reliable
	# checkpoint/finish can advance disk state, using its own validated path.
	_progress_event(kind,frame)

func _accept(frame: Dictionary) -> void:
	if not playback.push(frame):
		return
	sample = frame
	recorder.path = sample.get("trail",{}).get("path",[])
	controls.sync(frame.down, frame.count, frame.last)

func render_frame() -> Dictionary:
	if server or sample.is_empty() or sample.done:
		return sample
	return playback.view(host_time()-clock.delay()-Playback.BUFFER_MS)

@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _motion(frame: Dictionary) -> void:
	if not server and state == State.RUNNING and not muted and not sample.get("done",false):
		frame = RideSync.decode_motion(frame)
		if frame.get("attempt") != attempt:
			return
		if route and frame.get("trail") is Array:
			var t: Array = frame.trail
			var segment := route.find(t[0].back())
			var spawn := TrailRoute.START if t[0].size()==1 else TrailRoute.ENTRY
			frame.trail = {"route":route.route_id,"segment":segment.segment_id,"path":t[0],
				"s":t[1],"aim":t[2],"marker":t[3],"exit":t[4],"total":t[5],"spawn_m":spawn,
				"forward":segment.sample(spawn).forward,"left":segment.length_m()-t[1],
				"fork":segment.successors.size()>1,"last":segment.successors.is_empty()}
			for i in TRAIL_COUNTERS.size():
				frame[TRAIL_COUNTERS[i]] = t[6][i]
			if route.route_id == CourseRun.Forest.ID:
				frame.trail.timber = t[7]
				frame.trail.last_split = t[6].slice(TRAIL_COUNTERS.size())
				if segment.segment_id == &"gate":
					frame.trail.coop = t[8]
			frame.experience = t.back()
			frame.wheel_rate = frame.speed/tuning.radius
		_accept(frame)

func _publish() -> void:
	for id in _targets():
		_sync.rpc_id(id, state, seats, ready_flags, pressed, countdown, strokes, last_side, attempt, assist, paused, choices, run.trial, paired(), transfer.epoch,
			proposal, continue_votes, run.resumed_cp)
	changed.emit()

@rpc("authority", "call_remote", "reliable")
func _sync(stage: int, roles: Array, flags: Array, inputs: Array, seconds: int, total: int, side: int, token: int, level: int, suspended := false, votes: Array = [0,0], trial := false, joined := true, epoch := 0,
		point: Dictionary = {}, selections: Array = [false,false], resumed := 0) -> void:
	if server or state == State.HOME:
		return
	if state == State.CONNECTING:
		transfer.epoch = epoch
		transfer.serial = epoch
	elif epoch != transfer.epoch or token < attempt:
		return
	if stage == State.COUNTDOWN and config_id() != room_config:
		leave(Config.MISMATCH)
		return
	if state == State.CONNECTING:
		_mark("handshake")
	elif state == State.LOBBY and stage == State.COUNTDOWN:
		_mark("both_ready")
	elif state == State.COUNTDOWN and stage == State.RUNNING:
		_mark("ride_ready")
	guest = multiplayer.get_unique_id()
	state = stage
	assist = level
	paused = suspended
	partner_present = joined
	choices.assign(votes)
	if choices != [0,0] or stage == State.COUNTDOWN:
		transfer.notice = ""
	run.trial = trial
	run.resumed_cp = resumed
	proposal = point
	continue_votes = selections
	if attempt != token or state != State.RUNNING:
		calls.clear()
		# Keep the restored snapshot while both riders confirm their seats.
		if not suspended or attempt != token:
			sample = {}
		local_down = false
		local_seq = 0
		streams = [Inputs.new(), Inputs.new()]
		attempt = token
		playback.clear(attempt)
	seats.assign(roles)
	recorder.bind_seat(local_index(),seats)
	if paused:
		recorder.flush("pause")
	ready_flags.assign(flags)
	controls.sync(inputs, total, side)
	countdown = seconds
	notice = ""
	changed.emit()
