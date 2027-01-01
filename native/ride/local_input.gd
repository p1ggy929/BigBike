extends RefCounted
## Merge held sources before emitting actions. Disconnecting a pad must not release
## a keyboard key (or another controller) that is still physically held.
const DEFAULTS := {"pedal":KEY_SPACE,"brake":KEY_S,"crouch":KEY_W,"left":KEY_A,"right":KEY_D,"reset":KEY_R}
const LABELS := {"pedal":"踩踏","brake":"刹车","crouch":"下压","left":"左脚压弯","right":"右脚压弯","reset":"共同复位"}
const Storage = preload("res://ride/profile_path.gd")
const DEADZONES := [100,200,350]
var options_path := Storage.file("controls.cfg")
var deadzone := 0
var invert := false
var show_hints := true
var keys := DEFAULTS.duplicate()
var path := Storage.file("keyboard.cfg")
var pattern := RegEx.create_from_string("空格|(?<![A-Za-z])[ASWDR](?![A-Za-z])")
var replacements := {}
signal remapped
var _held := {"pedal":{}, "brake":{}, "crouch":{}, "lean":{}}

func save_options(level: int, reversed: bool, enabled: bool) -> bool:
	if level < 0 or level >= DEADZONES.size() or options_path.is_empty():
		return false
	var cfg := ConfigFile.new()
	cfg.set_value("pad","deadzone",level)
	cfg.set_value("pad","invert",reversed)
	cfg.set_value("hud","hints",enabled)
	if cfg.save(options_path) != OK:
		return false
	deadzone = level
	invert = reversed
	show_hints = enabled
	return true

func _load_options() -> void:
	var cfg := ConfigFile.new()
	if options_path.is_empty() or cfg.load(options_path) != OK:
		return
	var level = cfg.get_value("pad","deadzone",0)
	var reversed = cfg.get_value("pad","invert",false)
	var enabled = cfg.get_value("hud","hints",true)
	if level is int and level >= 0 and level < DEADZONES.size() and reversed is bool and enabled is bool:
		deadzone = level
		invert = reversed
		show_hints = enabled

func load_keys() -> void:
	_load_options()
	var cfg := ConfigFile.new()
	if path.is_empty() or cfg.load(path)!=OK:
		return
	var candidate := {}
	for action in DEFAULTS:
		var code = cfg.get_value("keys",action,-1)
		# Older versions allowed N before post-finish course voting existed.
		if not code is int or (not allowed(code) and code != KEY_N) or code in candidate.values():
			return
		candidate[action] = code
	_install(candidate)

static func allowed(code: int) -> bool:
	return code == KEY_SPACE or (code>=KEY_A and code<=KEY_Z and code not in [KEY_B,KEY_C,KEY_H,KEY_M,KEY_N,KEY_Q,KEY_T])

static func caption(code: int) -> String:
	return "空格" if code==KEY_SPACE else OS.get_keycode_string(code)

func _install(candidate: Dictionary) -> void:
	keys = candidate.duplicate()
	replacements.clear()
	for action in DEFAULTS:
		if keys[action]!=DEFAULTS[action]:
			replacements[caption(DEFAULTS[action])] = caption(keys[action])
	remapped.emit()

func hint(message: String) -> String:
	if replacements.is_empty():
		return message
	var result := ""
	var start := 0
	for hit in pattern.search_all(message):
		result += message.substr(start,hit.get_start()-start) + str(replacements.get(hit.get_string(),hit.get_string()))
		start = hit.get_end()
	return result+message.substr(start)

func bind_key(action: String, code: int) -> String:
	if not DEFAULTS.has(action) or not allowed(code):
		return "请选择未保留的字母或空格"
	var owner = keys.find_key(code)
	if owner!=null and owner!=action:
		return "已用于"+str(LABELS[owner])
	var candidate := keys.duplicate()
	candidate[action] = code
	return save_keys(candidate)

func save_keys(candidate: Dictionary) -> String:
	var cfg := ConfigFile.new()
	for action in DEFAULTS:
		cfg.set_value("keys",action,candidate[action])
	if path.is_empty() or cfg.save(path)!=OK:
		return "无法保存，请检查目录权限"
	_install(candidate)
	return ""

func clear() -> void:
	for sources: Dictionary in _held.values():
		sources.clear()

func _update_source(action: String, source: String, value: int, deliver: Callable) -> void:
	var sources: Dictionary = _held[action]
	var before: int = 0 if sources.is_empty() else sources.values().max()
	if value:
		sources[source] = value
	else:
		sources.erase(source)
	var after: int = 0 if sources.is_empty() else sources.values().max()
	if before != after:
		deliver.call(action, after)

func disconnect_pad(id: int, deliver: Callable) -> void:
	for action: String in _held:
		for source: String in _held[action].keys():
			if source.begins_with("%d/" % id):
				_update_source(action, source, 0, deliver)

func input(event: InputEvent, seat: int, deliver: Callable) -> void:
	if event is InputEventKey and not event.echo:
		var value := int(event.pressed)
		var action = keys.find_key(event.keycode)
		if action == ("left" if seat == 1 else "right"):
			_update_source("lean","key",value,deliver)
		elif action in ["pedal","brake","crouch"]:
			_update_source(action,"key",value*1000 if action=="pedal" else value,deliver)
		elif action=="reset" and event.pressed:
			deliver.call("reset",1)
	elif event is InputEventJoypadButton:
		var source := "%d/button" % event.device
		var lean_button := JOY_BUTTON_DPAD_LEFT if seat == 1 else JOY_BUTTON_DPAD_RIGHT
		if event.button_index == lean_button:
			_update_source("lean", source, int(event.pressed), deliver)
		elif event.button_index == JOY_BUTTON_A:
			_update_source("crouch", source, int(event.pressed), deliver)
		elif event.button_index == JOY_BUTTON_Y and event.pressed:
			deliver.call("reset", 1)
	elif event is InputEventJoypadMotion:
		var source := "%d/axis" % event.device
		match event.axis:
			JOY_AXIS_TRIGGER_RIGHT:
				var threshold: int = DEADZONES[deadzone] - (50 if _held.pedal.has(source) else 0)
				var amount := roundi(clampf(event.axis_value, 0, 1) * 20) * 50
				_update_source("pedal", source, amount if event.axis_value >= threshold/1000.0 else 0, deliver)
			JOY_AXIS_TRIGGER_LEFT:
				var threshold := (0.18 if _held.brake.has(source) else 0.32) + 0.1*deadzone
				_update_source("brake", source, int(event.axis_value > threshold), deliver)
			JOY_AXIS_LEFT_X:
				var threshold := (0.25 if _held.lean.has(source) else 0.45) + 0.1*deadzone
				var direction := (-1 if seat == 1 else 1) * (-1 if invert else 1)
				_update_source("lean", source, int(direction * event.axis_value > threshold), deliver)
