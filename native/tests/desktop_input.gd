extends SceneTree
const Room = preload("res://session.gd")
var failed := false

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL ",label)
		failed = true

func key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func tap(code: Key) -> void:
	key(code, true)
	key(code, false)

func button(code: JoyButton, down: bool, device := 3) -> void:
	var event := InputEventJoypadButton.new()
	event.device = device
	event.button_index = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func click(code: JoyButton) -> void:
	button(code, true)
	button(code, false)

func axis(code: JoyAxis, value: float, device := 3) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = device
	event.axis = code
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func run() -> void:
	if not "--bb-field" in OS.get_cmdline_user_args() or not OS.get_environment("BB_QA_DIR").is_absolute_path():
		printerr("Use -- --bb-field and an isolated BB_QA_DIR")
		quit(2)
		return
	var scene := (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	var room: Room = scene.get_node("Session")
	room.records.path = ""
	var hud := scene.get_node("HUD")
	await process_frame
	tap(KEY_TAB)
	await process_frame
	var focus := root.gui_get_focus_owner()
	check(focus is Button and focus.text.begins_with("单人练习"), "Tab enters menu")
	tap(KEY_DOWN)
	tap(KEY_DOWN)
	await process_frame
	check(root.gui_get_focus_owner() == hud.address, "IP field in focus order")
	tap(KEY_ESCAPE)
	click(JOY_BUTTON_DPAD_DOWN)
	click(JOY_BUTTON_A)
	await process_frame
	check(room.practice and room.state == Room.State.LOBBY, "pad enters practice")
	click(JOY_BUTTON_DPAD_DOWN)
	click(JOY_BUTTON_DPAD_RIGHT)
	click(JOY_BUTTON_A)
	await process_frame
	check(room.drill.mode == Room.Drill.RELAY, "pad selects relay")
	click(JOY_BUTTON_DPAD_DOWN)
	click(JOY_BUTTON_A)
	await process_frame
	check(room.seats == [2,1], "pad selects right leg")
	click(JOY_BUTTON_Y)
	click(JOY_BUTTON_START)
	await process_frame
	check(room.assist == 0 and room.state == Room.State.COUNTDOWN, "pad changes assist and starts")
	if room.state != Room.State.COUNTDOWN:
		quit(1)
		return
	for i in 3:
		room.tick_at = 0
		room._process(0)
	await physics_frame
	var bindings = scene.local_input
	check(bindings.save_options(2,true,true),"persist larger dead zone and reversed steering")
	axis(JOY_AXIS_LEFT_X, 0.95)
	axis(JOY_AXIS_TRIGGER_LEFT, 0.49)
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.34)
	await physics_frame
	check(not room.local_down and not room.bike.brakes[1] and not room.bike.handling.lean_keys[1],"high thresholds reject idle drift and opposite turn")
	axis(JOY_AXIS_LEFT_X, -0.8)
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.36)
	await physics_frame
	check(room.local_down and room.bike.handling.lean_keys[1],"reversed right leg and analog edge")
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.31)
	await physics_frame
	check(room.local_down,"no pedal chatter on release boundary")
	scene._on_pad_changed(3,false)
	await physics_frame
	check(not room.local_down and not room.bike.handling.lean_keys[1],"device release before reattach")
	scene._on_pad_changed(3,true)
	check(bindings.save_options(0,false,true),"return to standard")
	var prior: int = room.bike.crank.attempts[1]
	axis(JOY_AXIS_LEFT_X, -1)
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.03)
	axis(JOY_AXIS_TRIGGER_LEFT, 0.2)
	await physics_frame
	check(not room.bike.handling.lean_keys[1] and not room.local_down and not room.bike.brakes[1], "dead zones and side")
	axis(JOY_AXIS_LEFT_X, 0.8)
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.55)
	axis(JOY_AXIS_TRIGGER_LEFT, 0.5)
	button(JOY_BUTTON_A, true)
	await physics_frame
	check(room.bike.handling.lean_keys[1] and room.bike.brakes[1] and room.bike.crouch[1], "pad actions")
	check(is_equal_approx(room.bike.crank.held[1], 0.55), "analog pedal")
	key(KEY_SPACE, true)
	axis(JOY_AXIS_TRIGGER_LEFT, 0.22)
	axis(JOY_AXIS_LEFT_X, 0.32)
	await physics_frame
	check(room.bike.brakes[1] and room.bike.handling.lean_keys[1], "hysteresis")
	check(room.bike.crank.held[1] == 1 and room.bike.crank.attempts[1] == prior+1, "merged pedal")
	key(KEY_SPACE, false)
	key(KEY_W, true)
	button(JOY_BUTTON_DPAD_RIGHT, true, 4)
	await physics_frame
	check(is_equal_approx(room.bike.crank.held[1], 0.55), "return to analog")
	scene._on_pad_changed(3, false)
	await physics_frame
	check(not room.local_down and not room.bike.brakes[1], "unplug releases pad")
	check(room.bike.crouch[1] and room.bike.handling.lean_keys[1], "preserve keyboard and second controller")
	key(KEY_W, false)
	button(JOY_BUTTON_DPAD_RIGHT, false, 4)
	await physics_frame
	check(not room.bike.crouch[1] and not room.bike.handling.lean_keys[1], "all released")
	click(JOY_BUTTON_Y)
	for i in 3:
		await physics_frame
	check(room.attempt == 2, "pad joint reset")
	for i in 85:
		await physics_frame
	check(hud.marker.visible and "右脚" in hud.marker.caption.text and "RT" in hud.marker.caption.text,
		"second seat sees its own pedal after the AI starts")
	click(JOY_BUTTON_X)
	for i in 100:
		await physics_frame
	check(room.waiting_for_restart and not hud.marker.visible and "RT" in hud.cue.text,
		"can restart with hints off")
	key(KEY_SPACE,true)
	await process_frame
	await process_frame
	check(room.waiting_for_restart and "松开 空格" in hud.cue.text, "restart follows active input device")
	key(KEY_SPACE,false)
	await physics_frame
	check(not room.waiting_for_restart and room.bike.crank.attempts[1] == 0, "release only starts partner")
	click(JOY_BUTTON_START)
	await process_frame
	check(room.paused and not hud.hints, "pause and hints")
	var fresh := preload("res://ride/local_input.gd").new()
	fresh.load_keys()
	check(not fresh.show_hints,"pad shortcut persists for the next session")
	click(JOY_BUTTON_B)
	await process_frame
	check(room.state == Room.State.HOME, "pad returns to menu")
	print("desktop input checks finished")
	quit(int(failed))
