extends VBoxContainer
## Local keyboard and window settings. No network or authority commands.
const Bindings = preload("res://ride/local_input.gd")
const Room = preload("res://session.gd")
const SIZES := [Vector2i(960,540),Vector2i(1280,720),Vector2i(1600,900),Vector2i(1920,1080)]
var keys: Bindings
var room: Room
var waiting := ""
var buttons := {}
var notice := Label.new()
var window_options := OptionButton.new()
var back := Button.new()
var defaults := Button.new()
var sensitivity := OptionButton.new()
var invert := CheckButton.new()
var hints := CheckButton.new()
var reset_pad := Button.new()

func setup(input: Bindings, session: Room) -> void:
	keys = input
	room = session
	add_theme_constant_override("separation",6)
	back.text = "←  返回音画设置"
	back.focus_mode = Control.FOCUS_NONE
	add_child(back)
	var window_row := row("窗口")
	window_options.focus_mode = Control.FOCUS_NONE
	for size: Vector2i in SIZES:
		window_options.add_item("%d × %d" % [size.x,size.y])
	window_options.add_item("全屏")
	window_options.item_selected.connect(resize)
	window_row.add_child(window_options)
	for action in Bindings.DEFAULTS:
		var line := row(Bindings.LABELS[action])
		var key := Button.new()
		key.focus_mode = Control.FOCUS_NONE
		key.custom_minimum_size.x = 100
		key.pressed.connect(capture.bind(action))
		line.add_child(key)
		buttons[action] = key
	var analog := row("扳机与摇杆死区")
	for label in ["标准 · RT 10%","中 · RT 20%","大 · RT 35%"]:
		sensitivity.add_item(label)
	sensitivity.item_selected.connect(func(_i: int): _apply_options())
	analog.add_child(sensitivity)
	invert.text = "反转左摇杆水平方向"
	invert.toggled.connect(func(_on: bool): _apply_options())
	add_child(invert)
	hints.text = "骑行提示 (H / X)"
	hints.toggled.connect(func(_on: bool): _apply_options())
	add_child(hints)
	notice.add_theme_font_size_override("font_size",14)
	notice.modulate = Color("ffbc78")
	add_child(notice)
	defaults.text = "恢复默认按键"
	defaults.focus_mode = Control.FOCUS_NONE
	defaults.pressed.connect(restore)
	var resets := HBoxContainer.new()
	add_child(resets)
	resets.add_child(defaults)
	reset_pad.text = "恢复手柄与提示"
	reset_pad.pressed.connect(func(): _save_options(0,false,true))
	resets.add_child(reset_pad)
	visibility_changed.connect(refresh)
	room.changed.connect(refresh)
	refresh()

func row(title: String) -> HBoxContainer:
	var line := HBoxContainer.new()
	add_child(line)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(label)
	return line

func _apply_options() -> void:
	_save_options(sensitivity.selected,invert.button_pressed,hints.button_pressed)

func _save_options(level: int, reverse: bool, enabled: bool) -> void:
	if not can_edit():
		refresh()
		return
	var saved := keys.save_options(level,reverse,enabled)
	if saved:
		room.get_parent().get_node("HUD").hints = enabled
	refresh()
	notice.text = "已保存 · 方向键不受反转影响" if saved else "无法保存，请检查目录权限"

func can_edit() -> bool:
	return room.state in [Room.State.HOME,Room.State.LOBBY]

func refresh() -> void:
	waiting = ""
	for action in buttons:
		buttons[action].text = Bindings.caption(keys.keys[action])
		buttons[action].disabled = not can_edit()
	sensitivity.select(keys.deadzone)
	invert.set_pressed_no_signal(keys.invert)
	hints.set_pressed_no_signal(keys.show_hints)
	for widget: BaseButton in [sensitivity,invert,hints,defaults,reset_pad]:
		widget.disabled = not can_edit()
	notice.text = "点击按键后按字母或空格" if can_edit() else "请在大厅或练习暂停时改键"
	var window := get_window()
	window_options.select(SIZES.size() if window.mode in [Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN] else SIZES.find(window.size))

func resize(index: int) -> void:
	var window := get_window()
	if index==SIZES.size():
		window.mode = Window.MODE_FULLSCREEN
		return
	window.mode = Window.MODE_WINDOWED
	await get_tree().process_frame
	var bounds := DisplayServer.screen_get_usable_rect(window.current_screen)
	var size: Vector2i = SIZES[index]
	var scale_factor := minf(1.0,minf(float(bounds.size.x)/size.x,float(bounds.size.y-38)/size.y))
	window.size = Vector2i(Vector2(size)*scale_factor)
	window.position = bounds.position+(bounds.size-window.size)/2+Vector2i(0,15)
	refresh()
	if scale_factor < 1.0:
		notice.text = "已按屏幕可用空间缩小窗口"

func capture(action: String) -> void:
	refresh()
	if can_edit():
		waiting = action
		buttons[action].text = "请按键"
		notice.text = "Esc 取消 · 不可重复或占用快捷键"

func restore() -> void:
	if can_edit():
		var error := keys.save_keys(Bindings.DEFAULTS)
		refresh()
		notice.text = error if error else "已恢复默认按键"

func _notification(what: int) -> void:
	if not waiting.is_empty() and what in [NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		refresh()

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or waiting.is_empty():
		return
	if event is InputEventJoypadButton:
		if event.pressed and event.button_index == JOY_BUTTON_B:
			refresh()
		get_viewport().set_input_as_handled()
		return
	if not event is InputEventKey:
		return
	get_viewport().set_input_as_handled()
	if not event.pressed or event.echo:
		return
	if event.keycode==KEY_ESCAPE or not can_edit():
		refresh()
		return
	if event.ctrl_pressed or event.alt_pressed or event.meta_pressed or event.shift_pressed:
		notice.text = "请使用单键"
		return
	var error := keys.bind_key(waiting,event.keycode)
	if error:
		notice.text = error
		return
	refresh()
	notice.text = "按键已保存"
