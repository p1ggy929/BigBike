extends SceneTree
const Room = preload("res://session.gd")
const Keys = preload("res://ride/local_input.gd")
const Options = preload("res://presentation/desktop_options.gd")
var failed := false
var out := OS.get_environment("BB_QA_DIR")

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool,label: String) -> void:
	if not ok:
		printerr("FAIL ",label)
		failed = true

func press(code: Key, down := true) -> void:
	var event := InputEventKey.new()
	event.pressed = down
	event.keycode = code
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func pad(code: JoyButton) -> void:
	for down in [true,false]:
		var event := InputEventJoypadButton.new()
		event.pressed = down
		event.button_index = code
		Input.parse_input_event(event)
		Input.flush_buffered_events()

func view(label: String) -> void:
	var until := Time.get_ticks_msec()+1100
	while Time.get_ticks_msec()<until:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	print("DISPLAY ",label," pixels=",image.get_size()," mode=",root.mode," scale=",DisplayServer.screen_get_scale())
	check(image.save_png(out.path_join(label+".png"))==OK,"capture "+label)

func run() -> void:
	if not "--bb-field" in OS.get_cmdline_user_args() or not out.is_absolute_path():
		quit(2)
		return
	change_scene_to_file("res://levels/forest_bridge/forest_bridge.tscn")
	await scene_changed
	var game := current_scene
	var room: Room = game.room
	var editor: Options
	var keys: Keys = game.local_input
	var p = game.presentation
	if not p:
		p = preload("res://presentation/ride_presentation.gd").new()
		game.add_child(p)
		p.setup(game.get_node("Trail"),true,false)
	await process_frame
	var address: LineEdit = game.get_node("HUD").address
	address.grab_focus()
	press(KEY_M)
	press(KEY_M,false)
	check(not p.muted,"invite typing does not mute audio")
	address.clear()
	press(KEY_F6)
	check(p.panel.visible and p.mute_button.has_focus(),"keyboard opens settings")
	pad(JOY_BUTTON_DPAD_DOWN)
	check(root.gui_get_focus_owner() is HSlider,"pad advances within settings")
	press(KEY_LEFT)
	check(p.ride_level < 0.8,"arrow adjusts the level")
	press(KEY_ESCAPE)
	check(not p.panel.visible and address.has_focus(),"settings return focus")
	address.release_focus()
	pad(JOY_BUTTON_BACK)
	press(KEY_UP)
	pad(JOY_BUTTON_A)
	editor = p.desktop
	check(editor.is_visible_in_tree() and editor.back.has_focus() and room.state==Room.State.HOME,"pad opens controls without choosing practice")
	editor.capture("pedal")
	pad(JOY_BUTTON_B)
	check(editor.waiting.is_empty() and editor.is_visible_in_tree(),"pad cancels capture only")
	await process_frame
	editor.capture("pedal")
	press(KEY_N)
	check(editor.waiting=="pedal" and keys.keys.pedal==KEY_SPACE,"course key reserved")
	press(KEY_C)
	check(editor.waiting=="pedal" and not game.chase.shake,"reserved key intercepted")
	press(KEY_S)
	check(editor.waiting=="pedal" and keys.keys.pedal==KEY_SPACE,"duplicate")
	press(KEY_ESCAPE)
	check(editor.waiting.is_empty() and room.state==Room.State.HOME,"cancel")
	editor.capture("pedal")
	press(KEY_J)
	press(KEY_J,false)
	check(keys.keys.pedal==KEY_J and editor.waiting.is_empty(),"capture")
	editor.capture("brake")
	press(KEY_SPACE)
	var restored := Keys.new()
	restored.load_keys()
	check(restored.keys==keys.keys and restored.hint("S 制动 空格 踩踏 AI")=="空格 制动 J 踩踏 AI","key labels round trip")
	editor.sensitivity.select(2)
	editor.invert.button_pressed = true
	editor.hints.button_pressed = false
	restored.load_keys()
	check(restored.deadzone==2 and restored.invert and not restored.show_hints,"preferences persisted")
	check(not game.get_node("HUD").hints,"HUD follows preference")
	editor.reset_pad.pressed.emit()
	restored.load_keys()
	check(restored.deadzone==0 and not restored.invert and restored.show_hints and restored.keys.pedal==KEY_J,"independent restore")
	editor.capture("reset")
	editor.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(editor.waiting.is_empty(),"blur cancels capture")
	if game.presentation:
		await view("keyboard")
		editor.resize(0)
		await view("small")
		check(root.size==Vector2i(960,540),"small window")
		editor.resize(Options.SIZES.size())
		await view("fullscreen")
		check(root.mode==Window.MODE_FULLSCREEN,"fullscreen")
		editor.resize(1)
		await view("window")
		check(root.mode==Window.MODE_WINDOWED,"back to window")
	p._toggle_panel()
	room.start_practice()
	room.act("ready",1)
	for i in 3:
		room.tick_at = 0
		room._process(0)
	editor.capture("pedal")
	check(editor.waiting.is_empty(),"no edits in motion")
	print("BRAKE before ",room.sample.tick," ",room.streams[0].applied)
	press(KEY_SPACE)
	check(room.streams[0].history.back()[5]==1,"brake queued")
	await physics_frame
	print("BRAKE at physics boundary ",room.sample.tick," ",room.streams[0].applied," ",room.bike.brakes)
	await physics_frame
	print("BRAKE after physics ",room.sample.tick," ",room.streams[0].applied," ",room.bike.brakes)
	check(room.bike.brakes[0] and not room.local_down,"new brake")
	press(KEY_SPACE,false)
	press(KEY_J)
	await physics_frame
	await physics_frame
	check(room.local_down and room.bike.crank.attempts[0]==1,"new pedal")
	press(KEY_J,false)
	await process_frame
	print("HUD at boundary ",game.get_node("HUD").controls.text)
	await process_frame
	check("J 踩踏" in game.get_node("HUD").controls.text,"HUD follows keys")
	room.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	check(room.paused,"focus loss pauses practice")
	editor.restore()
	restored.load_keys()
	check(restored.keys==Keys.DEFAULTS,"restore persisted")
	print("desktop options checks finished")
	quit(int(failed))
