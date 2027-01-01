extends Node
## Opt-in host trace for real ENet tests. No input, frame-rate or simulation changes.
const Room = preload("res://session.gd")
var room: Room
var frames: FileAccess
var last_us := 0
var view: RID
var joining := false
var switching := false
var folder: String

func start(session: Room, directory: String) -> void:
	room = session
	folder = directory
	view = get_viewport().get_viewport_rid()
	frames = FileAccess.open(folder.path_join("frames.csv"), FileAccess.WRITE)
	if frames == null or DisplayServer.get_name() == "headless":
		push_error("Desktop trace requires a writable QA directory and a display")
		get_tree().quit(2)
		return
	frames.store_line("phase,t_us,frame_us,cpu_ms,gpu_ms,physics_ms,draws,static_bytes,tick,build_us")
	RenderingServer.viewport_set_measure_render_time(view,true)
	RenderingServer.frame_post_draw.connect(_frame)

func _metadata(now: int) -> void:
	var screen := DisplayServer.window_get_current_screen()
	var meta := {
		"system":OS.get_name()+" "+OS.get_version(), "cpu":OS.get_processor_name(),
		"gpu":RenderingServer.get_video_adapter_name(), "driver":RenderingServer.get_current_rendering_driver_name(),
		"scale":DisplayServer.screen_get_scale(screen), "dpi":DisplayServer.screen_get_dpi(screen),
		"window":str(DisplayServer.window_get_size()), "logical":str(get_viewport().get_visible_rect().size),
		"quality":room.get_parent().presentation.quality, "engine":Engine.get_version_info().string,
		"build":Room.Info.BUILD, "protocol":Room.Info.PROTOCOL, "physics_hz":Engine.physics_ticks_per_second,
		"startup_ms":now/1000.0, "debug":OS.is_debug_build()
	}
	var file := FileAccess.open(folder.path_join("device.json"), FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(meta,"  "))

func _phase() -> String:
	if room.transfer.busy():
		switching = true
	if room.paused:
		joining = true
	if room.state == Room.State.RUNNING and not room.paused and not room.sample.get("done",false) and not room.transfer.busy():
		joining = false
		switching = false
		return str(room.Catalog.identify(room.route)) if room.route else "park"
	if switching:
		return "switch" if room.transfer.busy() else "new_countdown"
	if joining:
		return "rejoin"
	return "idle"

func _frame() -> void:
	var now := Time.get_ticks_usec()
	if not last_us:
		_metadata(now)
	else:
		frames.store_line("%s,%d,%d,%.6f,%.6f,%.6f,%d,%d,%d,%d" % [
			_phase(),now,now-last_us,RenderingServer.viewport_get_measured_render_time_cpu(view),
			RenderingServer.viewport_get_measured_render_time_gpu(view),
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.MEMORY_STATIC),room.sample.get("tick",0),room.transfer.build_us])
	last_us = now

func _exit_tree() -> void:
	if RenderingServer.frame_post_draw.is_connected(_frame):
		RenderingServer.frame_post_draw.disconnect(_frame)
	if frames:
		frames.close()
