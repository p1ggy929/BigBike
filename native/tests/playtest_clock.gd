extends Node
## Optional, anonymous timings for a supervised playtest. Runs only in a field profile.
## Receive accepted ride totals. Never write the ride ID, network credentials or inputs.
const Forest = preload("res://levels/forest_bridge/forest_route.gd")
const Ridge = preload("res://levels/mist_ridge.gd")
const Info = preload("res://build_info.gd")
var path := ""
var milestones := {}

func start(room: Node) -> void:
	var args := OS.get_cmdline_user_args()
	var folder := OS.get_environment("BB_QA_DIR")
	if "--bb-field" not in args or "--bb-playtest" not in args or "--bb-test" in args \
			or not folder.is_absolute_path() or not DirAccess.dir_exists_absolute(folder):
		return
	if not get_tree().has_meta("bb_playtest"):
		var index := 1
		while FileAccess.file_exists(folder.path_join("timing-%d.json" % index)):
			index += 1
		get_tree().set_meta("bb_playtest",{"path":folder.path_join("timing-%d.json" % index),"events":{}})
	var state: Dictionary = get_tree().get_meta("bb_playtest")
	path = state.path
	milestones = state.events
	_mark("home")
	room.ride_sync.receiver.updated.connect(_confirmed)

func _confirmed(head: Dictionary) -> void:
	if head.meta.practice:
		_mark("practice")
		if head.best >= 2:
			_mark("practice_pair")
		return
	if head.meta.route == str(Ridge.ID):
		_mark("ridge")
		return
	if head.meta.route != str(Forest.ID):
		return
	if head.meta.mode == -1:
		_mark("resume")
		return
	_mark("forest")
	if head.best >= 2:
		_mark("forest_pair")
	if head.status == "finished":
		_mark("forest_finish")

func _mark(event: String) -> void:
	if milestones.has(event):
		return
	milestones[event] = Time.get_ticks_msec()
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify({"build":Info.BUILD,"platform":OS.get_name(),"elapsed_ms":milestones},"  "))
		file.close()
	else:
		push_warning("Unable to save local playtest milestones")
