extends Node3D

@onready var camera: Camera3D = $Camera
const Forest = preload("res://levels/forest_bridge/forest_route.gd")
@export var forest_bridge := false
@export var mist_ridge := false
const Catalog = preload("res://levels/catalog.gd")
const Room = preload("res://session.gd")
const Layout = preload("res://levels/park_layout.gd")
@export var layout: Layout
@onready var room: Room = $Session
var chase := preload("res://chase.gd").new()
var yaw := 1.03
var debug_contacts := false
var local_input := preload("res://ride/local_input.gd").new()
var seen_attempt := 0
var riding := false
var distance := 3.52
var elevation := 0.19
var intro_elapsed := 0.0
var intro_active := false
var presentation: Node3D

func _enter_tree() -> void:
	# Inject the same layout before either child builds colliders or starts a room.
	if layout == null or not layout.validate():
		push_error("Invalid BigBike course layout, using Pine Ridge")
		layout = load(Room.Park.DEFAULT_PATH)
	if forest_bridge or mist_ridge:
		var adventure := Catalog.build(Catalog.SECOND if mist_ridge else Catalog.START)
		assert(adventure.validate())
		layout = layout.duplicate()
		layout.title = Catalog.Ridge.TITLE if mist_ridge else Forest.TITLE
		$Session.route = adventure
		$Trail.route = adventure
	for arg in OS.get_cmdline_user_args():
		if not forest_bridge and not mist_ridge and arg in ["--bb-route=ridge","--bb-route=cut"]:
			var shortcut: bool = arg == "--bb-route=cut"
			var trial := preload("res://levels/fork_trial.gd").build(shortcut)
			if trial.validate():
				layout = layout.duplicate()
				layout.title = "山路测试 · " + ("碎石捷径" if shortcut else "山脊主线")
				$Session.route = trial
				$Trail.route = trial
			break
	$Trail.layout = layout
	$Session.layout = layout

# Stage a complete, separate world. The current settlement remains usable
# on cancellation. Session, local input, rider, HUD and camera stay in place.
var test_load_ms := 0

func course_test_delay() -> int:
	return test_load_ms

func stage_course(view: SubViewport, route: Room.TrailRoute, course: Layout) -> bool:
	var trail := preload("res://trail.gd").new()
	trail.name = "Trail"
	trail.route = route
	trail.layout = course
	view.add_child(trail)
	return trail.marks.size() == 2 and (route.route_id != Forest.ID or is_instance_valid(trail.land))

func install_course(trail: Node3D) -> void:
	if presentation:
		presentation.free()
		presentation = null
	$Trail.free()
	trail.reparent(self, false)
	layout = room.layout
	forest_bridge = room.route.route_id == Forest.ID
	mist_ridge = room.route.route_id == Catalog.Ridge.ID
	_setup_presentation()

func _ready() -> void:
	var hud := preload("res://hud.gd").new()
	hud.name = "HUD"
	add_child(hud)
	local_input.load_keys()
	hud.setup(room)
	local_input.remapped.connect(hud.refresh)
	_setup_presentation()
	room.changed.connect(_on_state)
	Input.joy_connection_changed.connect(_on_pad_changed)
	_update_camera()
	print("BIGBIKE scene ready | ", Engine.get_version_info().string, " | ", OS.get_name(), " | ", Room.Info.BUILD, " t_ms=", Time.get_ticks_msec())
	if "--bb-playtest" in OS.get_cmdline_user_args():
		var clock := preload("res://presentation/playtest_clock.gd").new()
		add_child(clock)
		clock.start(room)
	if "--bb-observe" in OS.get_cmdline_user_args():
		var observer := preload("res://net/ride_observer.gd").new()
		observer.room = room
		add_child(observer)
	if "--bb-test" in OS.get_cmdline_user_args():
		var driver := preload("res://test_driver.gd").new()
		add_child(driver)
		driver.start(room)
	if "--capture" in OS.get_cmdline_user_args():
		await get_tree().create_timer(1.0).timeout
		await RenderingServer.frame_post_draw
		var path := OS.get_environment("BB_CAPTURE")
		print("capture ", get_viewport().get_texture().get_image().save_png(path))
		get_tree().quit()

func _setup_presentation() -> void:
	if DisplayServer.get_name() != "headless":
		presentation = preload("res://presentation/ride_presentation.gd").new()
		presentation.name = "RidePresentation"
		add_child(presentation)
		presentation.shake_changed.connect(func(enabled: bool): chase.shake = enabled)
		presentation.setup($Trail,forest_bridge)

func _on_pad_changed(id: int, connected: bool) -> void:
	if not connected:
		local_input.disconnect_pad(id, room.act)
		if Input.get_connected_joypads().is_empty():
			$HUD.show_pad(false)

func _input(event: InputEvent) -> void:
	if not is_node_ready():
		return
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.3):
		$HUD.show_pad(true)
	elif event is InputEventKey and event.pressed:
		$HUD.show_pad(false)
	if $HUD.navigate(event):
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and not event.echo and event.pressed:
		if event.keycode == KEY_ESCAPE and room.practice:
			room.pause_practice()
			return
		if event.keycode == KEY_C:
			if presentation:
				presentation.set_shake(not chase.shake)
			else:
				chase.shake = not chase.shake
		if event.keycode == KEY_B and room.server and room.state == Room.State.LOBBY:
			room.act("assist", (room.assist+1)%3)
		if event.keycode == KEY_H:
			$HUD.toggle_hints()
		if event.keycode == KEY_F3:
			debug_contacts = not debug_contacts
	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_START:
				if room.practice:
					room.pause_practice()
					return
			JOY_BUTTON_X: $HUD.toggle_hints()
	if room.state == Room.State.RUNNING:
		local_input.input(event, room.seats[room.local_index()], room.act)
	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_RIGHT):
		yaw -= event.relative.x * 0.006
		elevation = clampf(elevation + event.relative.y * 0.005, 0.03, 0.91)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = maxf(2.4, distance - 0.18)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = minf(5.7, distance + 0.18)
	_update_camera()

func _update_camera() -> void:
	if riding:
		return
	var target: Vector3 = $Rider.position + Vector3.UP * 0.917
	camera.position = target + Vector3.BACK.rotated(Vector3.RIGHT, -elevation).rotated(Vector3.UP, yaw + $Rider.rotation.y) * distance
	camera.look_at(target)
	camera.h_offset = 0 if riding else -distance * 0.215

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		local_input.clear()

func _on_state() -> void:
	if room.state == Room.State.COUNTDOWN and not room.paused and not intro_active:
		intro_active = true
		intro_elapsed = 0.0
	elif room.state != Room.State.COUNTDOWN:
		intro_active = false
	if seen_attempt != room.attempt:
		local_input.clear()
	if room.state != Room.State.RUNNING and not riding:
		_place_preview()
		_update_camera()
		return
	if riding and room.state == Room.State.RUNNING:
		return
	riding = not riding
	local_input.clear()
	chase.attempt = -1
	yaw = 0.0 if riding else 1.03
	distance = 5.65 if riding else 3.52
	elevation = (0.215 if forest_bridge else 0.29) if riding else 0.19
	if not riding:
		$Trail.show_gate(-1)
		seen_attempt = 0
		_place_preview()
		$Rider.pose(0.44)
		for i in 2:
			$Trail.show_contact(i,Vector3.ZERO,false)
	_update_camera()

func _place_preview() -> void:
	$Rider.transform = Transform3D.IDENTITY
	if room.run.resumed_cp and room.state == Room.State.COUNTDOWN:
		var branch: Array = room.proposal.get("path",room.run.trail.history)
		var point := room.route.find(branch.back()).sample(Room.TrailRoute.ENTRY)
		$Rider.position = point.center
		$Rider.basis = Basis.looking_at(point.forward,point.up)
	elif room.run.trial and room.state == Room.State.COUNTDOWN:
		$Rider.position = room.route.find(&"gate").sample(Room.TrailRoute.ENTRY).center

func _process(delta: float) -> void:
	# Gate and HUD consume the same accepted authority sample, including restores.
	if forest_bridge and not room.sample.is_empty():
		$Trail.land.set_phase(room.sample.trail.timber)
	if intro_active and not riding:
		intro_elapsed += delta
		# Local-only camera during the existing three-second countdown.
		if $HUD.intro_enabled and intro_elapsed < 3.0:
			var t := smoothstep(0.0,1.0,clampf(intro_elapsed/2.7,0.0,1.0))
			var origin: Vector3 = $Rider.position
			var target := origin + Vector3(0,0.9,-9).lerp(Vector3(0,0.917,0),t)
			var near := target + Vector3.BACK.rotated(Vector3.RIGHT,-0.19).rotated(Vector3.UP,1.03)*3.52
			camera.position = (origin + Vector3(8,8,8)).lerp(near,t)
			camera.look_at(target)
			camera.h_offset = -0.75
		else:
			_update_camera()
	var frame := room.render_frame()
	if presentation != null:
		presentation.update_presentation(frame,riding and not room.paused,$Rider.position,delta)
	if not riding or frame.is_empty():
		return
	var weight := 1.0 if seen_attempt != frame.attempt else 1.0-exp(-28*delta)
	seen_attempt = frame.attempt
	if frame.has("trail"):
		$Trail.beacon.visible = not frame.done
		$Trail.beacon.position = frame.trail.marker
	else:
		$Trail.show_gate(-1 if room.practice and room.drill.mode == Room.Drill.RELAY else frame.gate)
	$Rider.position = $Rider.position.lerp(frame.position,weight)
	$Rider.rotation.x = lerpf($Rider.rotation.x,frame.pitch,weight)
	$Rider.rotation.y = lerp_angle($Rider.rotation.y, frame.heading, weight)
	$Rider.rotation.z = lerpf($Rider.rotation.z, frame.roll, weight)
	$Rider.follow_sample(frame,weight,0.0 if room.paused else delta)
	for i in 2:
		$Trail.show_contact(i,frame.points[i],debug_contacts and frame.loads[i]>0)
	chase.follow(camera, $Rider, frame, delta, yaw, elevation, distance)
