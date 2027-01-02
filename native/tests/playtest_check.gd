extends SceneTree
const Clock = preload("res://presentation/playtest_clock.gd")
const Room = preload("res://session.gd")

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var base := OS.get_environment("BB_QA_DIR")
	if not base.is_absolute_path() or not "--bb-field" in OS.get_cmdline_user_args():
		quit(2)
		return
	var session := Room.new()
	root.add_child(session)
	var timer := Clock.new()
	session.add_child(timer)
	timer.start(session)
	if not "--bb-playtest" in OS.get_cmdline_user_args():
		assert(timer.path.is_empty() and not FileAccess.file_exists(base.path_join("timing-1.json")))
		print("PASS playtest disabled")
		quit()
		return
	var row := {"meta":{"practice":true,"mode":0,"route":"park"},"status":"active","best":2,"run_id":"not-for-export"}
	session.ride_sync.receiver.updated.emit(row)
	assert(timer.milestones.has("practice_pair") and not timer.milestones.has("forest_pair"))
	var first: int = timer.milestones.home
	timer.free()
	await process_frame
	timer = Clock.new()
	session.add_child(timer)
	timer.start(session)
	assert(timer.milestones.home == first and timer.milestones.has("practice_pair"))
	row.meta.practice = false
	row.meta.route = str(Clock.Forest.ID)
	row.meta.mode = -1
	row.status = "finished"
	session.ride_sync.receiver.updated.emit(row)
	assert(timer.milestones.has("resume") and not timer.milestones.has("forest_finish"))
	row.meta.mode = 0
	session.ride_sync.receiver.updated.emit(row)
	var doc: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(timer.path))
	assert(doc.elapsed_ms.has("forest_finish") and doc.elapsed_ms.has("forest_pair"))
	assert(not "not-for-export" in JSON.stringify(doc) and doc.size() == 3)
	print("PASS playtest milestones")
	quit()
