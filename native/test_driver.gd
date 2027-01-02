extends Node

# Explicit test mode, per-process mailbox. Uses the same session and InputEvent path as the UI.
var room: Node
var root := ""
var sequence := 0
var last_command := ""
var deferred_reads := 0
var next_snapshot_usec := 0
var started := 0
const Pilot = preload("res://ride/riding_line.gd")
var driving := false
var try_gate := false
var gate_tick := -1
var previous := {}
var token := -1
var events: Array[String] = []
var countdown_trace: Array[int] = []
var air_tick := 0
var landed := false
var replay_start := -1
var edge := 0
var ride_head := {}
var accepted := 0
var closed := 0
var missing := false
var row_gap := false
var track_gap := false
var skip := []
var old_close := {}
var old_motion := {}
var latest_motion := {}
var old_finish := {}
var initial_totals := {}
var opening_revision := 0
var packet_bytes := 0
var frame_us := []
var write_us := []
var frame_start := 0
var metrics := {}

func _observe_head(value: Dictionary) -> void:
	if ride_head.get("run_id") != value.run_id:
		var profile: Dictionary = room.recorder.profile.snapshot()
		initial_totals = profile.totals
		opening_revision = profile.revision
		packet_bytes = 0
		frame_us.clear()
		write_us.clear()
		frame_start = 0
		metrics.clear()
		missing = false
		row_gap = false
		track_gap = false
	ride_head = value
	if value.status != "active":
		closed += 1

func _observe_row(row: Dictionary) -> void:
	if row.kind == "start":
		accepted = 0
	accepted += 1

func _observe_gap(_first: int, _last: int, track: bool) -> void:
	if track:
		track_gap = true
	else:
		row_gap = true

func _relay_packet(method: StringName, key: String, payload: Variant) -> void:
	packet_bytes = maxi(packet_bytes, var_to_bytes([key,payload]).size())
	if method in skip:
		skip.erase(method)
		return
	if method == &"_head" and key == "close":
		old_close = payload
	room.ride_sync._send(method,key,payload)

func _p95(samples: Array) -> int:
	if samples.is_empty():
		return 0
	samples.sort()
	return samples[ceili(samples.size() * 0.95) - 1]

func _saved(revision: int, error: int, elapsed_usec: int) -> void:
	if error != OK or ride_head.is_empty() or revision < opening_revision:
		return
	write_us.append(elapsed_usec)
	if ride_head.status == "finished" and revision == room.recorder.profile.snapshot().revision:
		metrics = {"ride_max_bytes":packet_bytes, "frames":frame_us.size(), "frame_p95_us":_p95(frame_us),
			"writes":write_us.size(), "save_p95_us":_p95(write_us), "save_max_us":write_us.max(),
			"display":DisplayServer.get_name()}

func timed_input() -> void:
	var side: int = room.seats[room.local_index()]-1
	# First four cycles of pair.json. Both processes use the host clock.
	var tick: float = (room.host_time()-replay_start)*0.06
	while edge<8 and tick >= (edge/2)*72 + side*36 + (edge%2)*35:
		key_event(KEY_SPACE,edge%2==0)
		edge += 1
	if edge==8:
		replay_start = -1

func key_event(code: Key, held: bool) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.pressed = held
	Input.parse_input_event(key)

func ride() -> void:
	var f: Dictionary = room.sample
	if f.is_empty() or f.done:
		return
	if token != f.attempt:
		token = f.attempt
		previous.clear()
		air_tick = 0
	var side: int = room.seats[room.local_index()]-1
	var cmd := Pilot.command(f, side, room.layout, previous.get("pedal",0) > 0)
	if try_gate and f.has("trail") and f.trail.has("coop") and f.trail.coop[0] == 0 and f.trail.s >= 26.0 and f.trail.s <= 32.0:
		cmd.brake = 1
		cmd.pedal = 0
	# Deliberately ride off the right edge once. Resume from the real checkpoint.
	if not f.has("trail") and f.cp == 3 and f.falls == 0:
		cmd.lean = int(side == 1)
	var keys := {"lean":KEY_A if side==0 else KEY_D,"brake":KEY_S,"pedal":KEY_SPACE,"crouch":KEY_W}
	for action in cmd:
		if previous.get(action,0) != cmd[action]:
			key_event(keys[action],cmd[action]>0)
	previous = cmd
	if f.meters > room.layout.lip - 1 and f.meters < room.layout.landing_end:
		if f.air and air_tick == 0:
			air_tick = f.tick
			events.append("takeoff %d/%d %.2fm" % [token,f.tick,f.meters])
		elif not f.air and air_tick>0:
			events.append("land %d/%d %.2fm" % [token,f.tick,f.meters])
			landed = true
			air_tick = 0


func start(session: Node) -> void:
	room = session
	try_gate = "--bb-try-gate" in OS.get_cmdline_user_args()
	room.recorder.store.saved.connect(_saved)
	var sync = room.ride_sync
	sync.receiver.updated.connect(_observe_head)
	sync.receiver.accepted.connect(_observe_row)
	sync.receiver.gap.connect(_observe_gap)
	sync.receiver.missing.connect(func(_id,_seq): missing = true)
	sync.outbound.disconnect(sync._send)
	sync.outbound.connect(_relay_packet)
	root = OS.get_environment("BB_QA_DIR")
	if not root.is_absolute_path() or not DirAccess.dir_exists_absolute(root):
		get_tree().quit(2)
		return
	room.port = int(OS.get_environment("BB_QA_PORT"))
	if "--bb-desktop-trace" in OS.get_cmdline_user_args():
		var trace := preload("res://presentation/desktop_bench.gd").new()
		add_child(trace)
		trace.start(session,root)

func _read_command() -> String:
	var path := root.path_join(str(sequence) + ".cmd")
	if not FileAccess.file_exists(path):
		return ""
	# A visible mailbox entry does not guarantee that the open/read succeeded.
	# Leave this sequence pending and keep publishing frames until it is readable.
	var file := FileAccess.open(path, FileAccess.READ)
	var line := file.get_as_text().strip_edges() if file else ""
	if line.is_empty():
		deferred_reads += 1
	return line

func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	if room.state == room.State.RUNNING and ride_head.get("status") == "active":
		if frame_start:
			frame_us.append(now - frame_start)
		frame_start = now
	else:
		frame_start = 0
	var line := _read_command()
	if not line.is_empty():
		var cmd := line.split(" ")
		last_command = cmd[0]
		sequence += 1
		match cmd[0]:
			"call":
				var code: Key = [KEY_1,KEY_2,KEY_3,KEY_Q,KEY_F4][int(cmd[1])]
				key_event(code,true)
				key_event(code,false)
			"pad_call":
				for down in [true,false]:
					var event := InputEventJoypadButton.new()
					event.button_index = [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER,JOY_BUTTON_DPAD_UP,JOY_BUTTON_DPAD_DOWN,JOY_BUTTON_BACK][int(cmd[1])]
					event.pressed = down
					Input.parse_input_event(event)
			"no_hints":
				key_event(KEY_H,true)
				key_event(KEY_H,false)
			"click":
				var hud := get_parent().get_node("HUD")
				hud.address.text = "127.0.0.1"
				for node in hud.content.get_children():
					if node is Button and not node.disabled and node.text.begins_with(cmd[1]):
						node.pressed.emit()
						break
			"capture":
				if DisplayServer.get_name() != "headless":
					get_viewport().get_texture().get_image().save_png(root.path_join("ride.png"))
			"timed":
				replay_start = int(cmd[1])
				edge = 0
			"mute": room.muted = cmd[1]=="1"
			"drop": room._lost()
			"rematch": room.quick_replay()
			"section":
				key_event(KEY_T,true)
				key_event(KEY_T,false)
			"load_ms": get_parent().test_load_ms = int(cmd[1])
			"next":
				key_event(KEY_N,true)
				key_event(KEY_N,false)
			"old_course":
				assert(room.server and not old_motion.is_empty())
				if room.server and not old_motion.is_empty():
					room._motion.rpc_id(room.guest,old_motion)
					room._critical.rpc_id(room.guest,room.event_id+200,"finish",old_finish)
					room._sync.rpc_id(room.guest,room.State.LOBBY,[0,0],[false,false],[false,false],0,0,0,room.attempt,0,false,[0,0],false,true,0)
			"remember_course":
				old_motion = latest_motion
				old_finish = room.sample.duplicate(true)
			"finish_course":
				if room.server and room.run.trail and room.state == room.State.RUNNING:
					var t = room.run.trail
					while not t.current.successors.is_empty():
						t.completed_m += t.current.length_m()
						t.current = room.route.find(t.current.successors[0])
						t.history.append(t.current.segment_id)
					t.restore()
					t.done = true
					room.run.ride_ticks = 599
			"test_finish":
				# Explicit QA mailbox only: inject a terminal authority state to
				# exercise the finish/rematch wire flow without a four-minute lap.
				if room.server and room.state == room.State.RUNNING and room.bike:
					room.run.ride_ticks = 599
					room.run.split_ticks.assign([600])
					room.run.finished = true
					if room.run.trail:
						room.run.trail.done = true
			"skip_batches": skip = [&"_rows",&"_trace"]
			"old_ride": room.ride_sync._head.rpc_id(room.guest,"close",old_close)
			"finish_again":
				for i in 10:
					room._critical.rpc_id(room.guest,room.event_id,"finish",room.sample)
					room.ride_sync._head.rpc_id(room.guest,"close",old_close)
			"brake": key_event(KEY_S, cmd[1] == "1")
			"escape":
				key_event(KEY_ESCAPE, true)
				key_event(KEY_ESCAPE, false)
			"reset":
				key_event(KEY_R,true)
				key_event(KEY_R,false)
			"stale":
				room.outgoing += 1
				room._inputs.rpc_id(1,[PackedInt64Array([room.attempt-1,9999,room.host_time(),1000,0,0,0,0])])
			"drive":
				if room.server and room.run.trail:
					if cmd.size() == 2 and cmd[1] in ["jump","creek"]:
						room.run.trail.preferred_exit = StringName(cmd[1])
					elif "--bb-jump" in OS.get_cmdline_user_args():
						room.run.trail.preferred_exit = &"jump"
				driving = true
				events.clear()
				landed = false
				token = -1
			"coast":
				driving = false
				key_event(KEY_SPACE,false)
			"private": room.private_room(cmd[1] if cmd.size() > 1 else "")
			"host": room.host()
			"join":
				started = Time.get_ticks_msec()
				room.join(cmd[1])
			"seat": room.act("seat", int(cmd[1]))
			"continue": room.act("continue", int(cmd[1]))
			"ready": room.act("ready", 1)
			"retry": room.retry()
			"repeat":
				room.join("127.0.0.1")
				room.join("127.0.0.1")
			"leave": room.leave()
			"bad": room.protocol -= 1
			"good": room.protocol = room.Info.PROTOCOL
			"config":
				match cmd[1]:
					"road":
						room.layout = room.layout.duplicate()
						room.layout.finish += 1
					"power": room.tuning.foot_force += 1
					"restore":
						room.layout = load(room.Park.DEFAULT_PATH).duplicate()
						room.tuning = room.Config.Tuning.new()
			"assist": room.act("assist", int(cmd[1]))
			"key":
				var key := InputEventKey.new()
				key.keycode = KEY_SPACE
				key.pressed = cmd[1] == "1"
				Input.parse_input_event(key)
			"rotate":
				var move := InputEventMouseMotion.new()
				move.button_mask = MOUSE_BUTTON_MASK_RIGHT
				move.position = Vector2(800, 350)
				move.global_position = move.position
				move.relative = Vector2(80, 0)
				Input.parse_input_event(move)
			"blur": get_parent().propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
			"quit":
				room.leave()
				get_tree().quit()
	if room.server and room.route and not room.sample.is_empty() and not room.sample.done and (latest_motion.is_empty() or room.sample.tick % 3 == 0):
		latest_motion = room.RideSync.encode_motion(room._motion_payload())
	if room.state != room.State.RUNNING:
		driving = false
		replay_start = -1
	elif replay_start>=0:
		timed_input()
	elif driving:
		ride()
	if room.sample.get("trail",{}).get("segment") == &"gate" and room.sample.tick != gate_tick:
		gate_tick = room.sample.tick
		var land = get_parent().get_node("Trail").land
		print("TIMBER ",room.attempt," ",gate_tick," ",room.sample.trail.timber," ",land.phase)
	# The external reader can miss a short-lived state.json. Keep the values
	# observed on this client's frames until the next lobby or countdown.
	if room.state == room.State.COUNTDOWN:
		if countdown_trace.is_empty() or countdown_trace.back() != room.countdown:
			countdown_trace.append(room.countdown)
	elif room.state != room.State.RUNNING or room.sample.get("done", false):
		countdown_trace.clear()
	# Publish at most once per 16 ms between commands. Input, driving and
	# countdown observation still run every frame. Always acknowledge promptly.
	if line.is_empty() and now < next_snapshot_usec:
		return
	next_snapshot_usec = now + 16000
	var profile: Dictionary = room.recorder.profile.snapshot()
	var calls := []
	for i in 2:
		calls.append(room.calls.current(i, room.sample.get("tick",0)))
	if not room.room_code.is_empty() and not FileAccess.file_exists(root.path_join("invite")):
		var invite := FileAccess.open(root.path_join("invite"),FileAccess.WRITE)
		invite.store_string(room.room_code)
		invite.close()
	var data := {
		"protocol":room.protocol,"proposal":room.proposal,"continue_votes":room.continue_votes,
		"resumed":room.run.resumed_cp, "progress_revision":room.coop.revision, "progress_notice":room.coop.notice,
		"course":room.Catalog.identify(room.route),"loading":room.transfer.busy(),"built":room.transfer.loaded,
		"load_us":room.transfer.build_us,"epoch":room.transfer.epoch,"load_notice":room.transfer.notice,
		"trails":get_parent().get_children().filter(func(n): return n.name == &"Trail").size(),
		"calls":calls, "signals":get_parent().get_node("HUD").signals_visible,
		"hints":get_parent().get_node("HUD").hints,
		"run_id":profile.cursor.get("run_id",""), "ride_status":profile.cursor.get("status",""),
		"confirmed_seq":profile.cursor.get("seq",0), "profile_revision":profile.revision,
		"saved_revision":room.recorder.saved_revision,
		"metrics":metrics, "initial_totals":initial_totals,
		"ride":ride_head, "closed":closed, "accepted":accepted, "missing":missing,
		"row_gap":row_gap, "track_gap":track_gap,
		"countdown_trace": countdown_trace,
		"drill":room.drill.mode, "passed":room.drill.passed,
		"experience":Array(room.sample.get("experience", PackedInt32Array())),
		"trial":room.run.trial, "choices":room.choices, "failure":room.sample.get("trial_failure",""),
		"team":room.sample.get("team", {}),
		"review":room.sample.get("review", {}),
		"coop":Array(room.sample.get("trail",{}).get("coop",[])),
		"timber":room.sample.get("trail",{}).get("timber",0),
		"remaining":room.sample.get("trail",{}).get("left",0),
		"segment_m":room.sample.get("trail",{}).get("s",0),
		"stamp":room.sample.get("stamp",0), "rtt":snappedf(room.clock.rtt,0.1),
		"paused":room.paused, "local":room.local_down, "settled":room.settlements,
		"attempt":room.sample.get("attempt",0), "gate":room.sample.get("gate",0),
		"branch":room.sample.get("trail",{}).get("path",[]),
		"cp":room.sample.get("cp",0), "falls":room.sample.get("falls",0),
		"reason":room.sample.get("reason",""), "relay":room.sample.get("relay",-1),
		"danger":room.sample.get("relay",-1) >= Pilot.Crank.WARN_TICKS,
		"jumps":room.sample.get("jumps",0), "events":events, "landed":landed,
		"votes":room.sample.get("votes",0), "wet":room.sample.get("wet_stop",false),
		"braking": room.sample.get("braking", 0),
		"stopped": absf(room.sample.get("speed", 0.0)) < 0.09,
		"meters": snappedf(room.sample.meters,0.1) if room.sample else 0,
		"done": room.sample.get("done", false),
		"valid": room.sample.valid if room.sample else [0,0],
		"next": room.sample.leg if room.sample else -1,
		"quality":get_parent().presentation.quality if get_parent().presentation else -1,
		"silent":get_parent().presentation.muted if get_parent().presentation else false,
		"active": room.sample.active if room.sample else -1,
		"authority": is_instance_valid(room.bike),
		"phase":snappedf(get_parent().get_node("Rider").phase, 0.01),
		"raw":get_parent().get_node("Rider").phase,
		"source":room.sample.get("angle",0.0), "rpm":room.sample.get("rpm",0.0),
		"tick":room.sample.get("tick",-1), "host_ms":room.host_time(),
		"cursor":room.playback.cursor, "delay_ms":room.clock.delay(),
		"buffer_ms":0 if room.server else room.Playback.BUFFER_MS,
		"seq": sequence, "command": last_command, "deferred_reads": deferred_reads,
		"slot":room.local_index(), "paired":room.paired(), "state": room.state, "guest": room.guest, "role": room.seats,
		"assist":room.assist, "flags": room.ready_flags, "down": room.pressed, "count": room.strokes,
		"side": room.last_side, "seconds":room.countdown, "notice":room.notice,
		"angle":snappedf(get_parent().yaw, 0.001),
		"ms":Time.get_ticks_msec() - started, "nodes":get_tree().get_node_count(),
		"riders":get_parent().find_children("Rider", "", true, false).size()
	}
	if room.state == room.State.COUNTDOWN and data["riders"] != 1:
		push_error("Expected one rider during countdown")
	# A concurrent reader must never see the interval between truncate and
	# close. If Windows still has the old file open, retry the latest state
	# next frame. The command sequence is monotonic across failed publishes.
	var pending := root.path_join("state.tmp")
	var out := FileAccess.open(pending, FileAccess.WRITE)
	if not out:
		next_snapshot_usec = 0
		return
	var written := out.store_string(JSON.stringify(data))
	out.flush()
	written = written and out.get_error() == OK
	out.close()
	if not written or DirAccess.rename_absolute(pending,root.path_join("state.json")) != OK:
		next_snapshot_usec = 0
