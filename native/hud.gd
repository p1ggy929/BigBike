extends CanvasLayer

const Room = preload("res://session.gd")
const Crank = Room.Bike.Crank
const Coach = preload("res://ride/ride_coach.gd")
const PedalMarker = preload("res://pedal_marker.gd")
var coach := Coach.new()
var marker: PedalMarker
var team_line: Label
var _turn_prediction := {}
var _turn_tick := -1
const FOREST_PANEL := 394
var panel_width := 557
var _turn_segment := &""
const Drill = preload("res://ride/practice_drill.gd")
const ORANGE := Color("ff712d")
const WHITE := Color("f5faf7")
const GREY := Color("aec4c5")
const DARK := Color("0a1c23")
const ROLE := ["未选择", "左腿", "右腿"]
const COLORS := [WHITE, Color("43dfed"), Color("ffbf4d")]
var room: Room
const Bindings = preload("res://ride/local_input.gd")
var bindings: Bindings
var address := LineEdit.new()
var content := Control.new()
var ip_list := PackedStringArray()
var hints := true
var signals_visible := true
var signal_panel: ColorRect
var signal_rows: Array[Label] = []
var signal_keys: Label
var gate_panel: ColorRect
var gate_tip: Label
var bg := ColorRect.new()
var stripe := ColorRect.new()
var running := false
var stats: Label
var cue: Label
var rescue_bar: ColorRect
var net_status: Label
var reservation: Label
var feedback: Label
var route: Label
var controls: Label
var meter_start := 0.0
var replay: Button
var retry_section: Button
var switch_course: Button
var finish_exit: Button
const Navigation = preload("res://menu_navigation.gd")
var pad := false
var leave_button: Button
var leave_until := 0
const Challenges = preload("res://levels/forest_bridge/forest_challenges.gd")
const CourseGate = preload("res://levels/forest_bridge/timber_gate.gd")
const Catalog = preload("res://levels/catalog.gd")
const Forest = preload("res://levels/forest_bridge/forest_route.gd")
const Guide = preload("res://levels/route_guide.gd")
const CourseMap = preload("res://course_map.gd")
var minimap: CourseMap
const TurnGuide = preload("res://turn_guide.gd")
var turn_guide: TurnGuide
var meter: ColorRect
var logo := TextureRect.new()
const Experience = preload("res://levels/ride_experience.gd")
const RecordStore = preload("res://ride/practice_records.gd")
var race_records := RecordStore.new()
var map_picker := false
var intro_enabled := true
var pace: Label
var pace_bg: ColorRect
var warning: Label
var toast: Label
var toast_tween: Tween
var observed_cp := -1
var observed_attempt := -1
var finish_panel: Control
var finish_vote: Label
var finish_drawn := false
var map_buttons: Array[Button] = []

func setup(session: Room) -> void:
	bindings = get_parent().local_input
	hints = bindings.show_hints
	room = session
	intro_enabled = bool(get_tree().get_meta("bb_intro_enabled",true))
	race_records.path = room.records.path.replace(RecordStore.FILENAME, "course-results-v1.json") if not room.records.path.is_empty() else ""
	bg.color = Color("081c23f7")
	bg.size = Vector2(418, 720)
	add_child(bg)
	stripe.size = Vector2(4, 720)
	stripe.position.x = 418
	stripe.color = ORANGE
	add_child(stripe)
	logo.texture = preload("res://wordmark.svg")
	logo.position = Vector2(44, 65)
	logo.scale = Vector2(0.56, 0.56)
	add_child(logo)
	add_child(content)
	address.placeholder_text = "房主的局域网 IP"
	address.position = Vector2(44, 414)
	address.size = Vector2(330, 54)
	address.max_length = 45
	address.add_theme_font_size_override("font_size", 19)
	address.add_theme_stylebox_override("normal", _style(Color("20353c")))
	address.add_theme_stylebox_override("focus", _outline(Color("30464d")))
	address.text_submitted.connect(func(_t: String): _join())
	add_child(address)
	for ip in IP.get_local_addresses():
		if "." in ip and ":" not in ip and not ip.begins_with("127.") and not ip.begins_with("169.254."):
			ip_list.append(ip)
	room.changed.connect(refresh)
	refresh()

func _style(tint: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = tint
	style.set_corner_radius_all(6)
	style.content_margin_left = 14
	style.content_margin_right = 14
	return style

func _outline(tint: Color) -> StyleBoxFlat:
	var style := _style(tint)
	style.border_color = WHITE
	style.set_border_width_all(3)
	style.set_expand_margin_all(3)
	return style

func _label(title: String, y: int, size: int, tint := WHITE, x := 44) -> Label:
	var item := Label.new()
	item.position = Vector2(x, y)
	item.text = title
	item.add_theme_font_size_override("font_size", size)
	item.add_theme_color_override("font_color", tint)
	content.add_child(item)
	return item

func _button(title: String, y: int, action: Callable, main := false, x := 44, width := 330) -> Button:
	var btn := Button.new()
	btn.text = title
	btn.position = Vector2(x, y)
	btn.size = Vector2(width, 54)
	btn.focus_mode = Control.FOCUS_NONE if running else Control.FOCUS_CLICK
	btn.add_theme_stylebox_override("focus", _outline(Color.TRANSPARENT))
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_font_size_override("font_size", 20)
	for key: String in ["normal", "hover", "pressed", "disabled"]:
		var color := ORANGE if main else Color("253f48")
		if key == "hover":
			color = color.lightened(0.17)
		elif key == "pressed":
			color = color.darkened(0.18)
		elif key == "disabled":
			color = Color("162e36")
		btn.add_theme_stylebox_override(key, _style(color))
		var label_color := DARK if main else WHITE
		btn.add_theme_color_override("font_color" if key == "normal" else "font_" + key + "_color",
			Color("74898e") if key == "disabled" else label_color)
	btn.pressed.connect(action)
	content.add_child(btn)
	return btn

func _join() -> void:
	address.release_focus()
	var value := address.text.strip_edges()
	if not Catalog.identify(room.route).is_empty() and not "." in value:
		if value.is_empty():
			room.notice = Room.Directory.ERRORS.INVALID
			room.changed.emit()
		else:
			room.private_room(value)
	else:
		room.join(value)

func show_pad(enabled: bool) -> void:
	if pad == enabled:
		return
	pad = enabled
	if not running:
		refresh()

func toggle_hints() -> void:
	hints = not hints
	if not bindings.save_options(bindings.deadzone,bindings.invert,hints):
		push_warning("Hint preference could not be saved")

func _ride_hint(message: String) -> String:
	if not pad:
		return bindings.hint(message)
	return message.replace("空格","RT").replace(" S", " LT").replace(" W", " A").replace("按 R", "按 Y")

func navigate(event: InputEvent) -> bool:
	if room.state == Room.State.LOBBY and room.transfer.busy():
		if Navigation.intent(event) == "back":
			room.transfer.cancel()
		return event is InputEventKey or event is InputEventJoypadButton
	if running and room.can_signal():
		var kind := Room.Signals.intent(event)
		if kind == Room.Signals.TOGGLE:
			signals_visible = not signals_visible
			return true
		if kind != Room.Signals.NONE and signals_visible:
			room.send_signal_request(kind)
			return true
	if running and room.sample.get("done",false) and not room.other_course().is_empty():
		if (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_N) \
				or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_X):
			_vote_course()
			return true
	if running and room.sample.get("done",false) and room.can_retry_section():
		if (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_T) \
				or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_Y):
			room.quick_replay(Room.Replay.TRIAL)
			return true
	var action := Navigation.intent(event)
	if action.is_empty():
		return false
	if running:
		if room.sample.get("done", false):
			if action == "back":
				if room.transfer.busy():
					room.transfer.cancel()
				else:
					room.leave()
				return true
			if action == "accept":
				if room.practice and room.drill.mode != Drill.FULL:
					room.repeat_practice()
				else:
					room.quick_replay()
				return true
		if not room.practice and (action == "start" or (action == "back" and event is InputEventKey)):
			var now := Time.get_ticks_msec()
			if now < leave_until:
				room.leave()
			else:
				leave_until = now + 3000
				leave_button.text = "再次确认退出"
			return true
		return false
	var owner := get_viewport().gui_get_focus_owner()
	if owner == address and event is InputEventKey and action in ["left","right","accept"]:
		return false
	if action == "back":
		if map_picker:
			map_picker = false
			refresh()
		elif owner == address:
			address.release_focus()
		elif room.practice and room.state == Room.State.COUNTDOWN:
			room.pause_practice()
		elif room.state != Room.State.HOME:
			room.leave()
		return true
	if room.state == Room.State.LOBBY:
		if action == "assist" and room.server:
			room.act("assist", (room.assist+1)%3)
			return true
		if action == "start" and room.practice:
			room.act("ready", 1)
			return true
	if action in ["assist","start"]:
		return false
	var items := Navigation.choices(content, address)
	if action == "accept":
		if owner is Button and items.has(owner):
			owner.pressed.emit()
		elif owner == address:
			_join()
		elif not items.is_empty():
			items[0].grab_focus()
	else:
		Navigation.move(items, owner, action)
	return true

func _practice_menu(side: int) -> void:
	var n := room.drill.mode
	if room.paused:
		_label("已暂停    ·    " + ("分段练习" if room.run.trial else Drill.TITLES[n]), 210, 23)
		_label("保留当前位置与选腿，继续后倒数三秒", 266, 16, GREY)
	elif room.route and room.route.route_id == Forest.ID:
		var fast := room.run.trail.preferred_exit == Forest.SHORT
		_button("AI 领骑    ·    " + ("断桥捷径" if fast else "缓坡绕行"),203,_cycle_forest)
		_label("点击切换领骑路线，实际走向由压弯决定",266,16,GREY)
	elif room.route and room.route.route_id == Catalog.Ridge.ID:
		_label("雾岭栈道 · 全程练习",210,23)
		_label("碎石坡提前收脚，湿滑 S 弯轻压转向",266,16,GREY)
	elif room.route:
		_label("山路全程练习",210,23)
		_label("按领骑提示通过分岔和合流",266,16,GREY)
	else:
		_button("‹", 203, room.cycle_drill.bind(-1), false, 44, 55)
		_button("›", 203, room.cycle_drill.bind(1), false, 319, 55)
		var title := _label("%02d    %s" % [n+1, Drill.TITLES[n]], 214, 21, WHITE, 100)
		title.size.x = 218
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label(_ride_hint(Drill.TASKS[n]), 266, 15, GREY)
	var level: String = ["关闭","标准","入门"][room.assist]
	_label("辅助 · " + level + ("" if room.paused else ("   Y 切换" if pad else "   B 切换")), 296, 15, ORANGE)
	var completed := room.records.completed(side, room.assist)
	if not room.route:
		_label("专项 %d / %d" % [completed, Drill.TITLES.size()-1], 296, 15, COLORS[side], 286)
	var best := room.records.lookup(n, side, room.assist)
	var summary := "选择你的腿位，AI 负责另一侧"
	if room.records.error:
		summary = room.records.error
	elif best:
		summary = "最佳 %.2f 秒    ·    上次 %.2f 秒    ·    %d 次" % [best.best/60.0, best.last/60.0, best.wins]
	if room.run.trial:
		summary = "分段练习  CP04 → CP06  ·  不计入全程最佳"
	_label(summary, 325, 15, WHITE)
	for s in [1, 2]:
		var btn := _button(("我 · " if side == s else "AI · ") + ROLE[s], 360,
			room.act.bind("seat", s), side == s, 44 + (s-1)*171, 159)
		btn.disabled = room.paused and side != s
		if side == s:
			btn.add_theme_stylebox_override("normal", _style(COLORS[s]))
	for i in range(1, 1 if room.route else Drill.TITLES.size()):
		var finished := not room.records.lookup(i, side, room.assist).is_empty()
		_bar(Vector2(44 + (i-1)*84, 467), Vector2(78, 4), COLORS[side] if finished else Color("253f48"))
	var mapping := "空格 踩踏    %s 压弯    S 制动    W 下压" % ("A" if side == 1 else "D")
	_label("RT 踩踏    左摇杆压弯    LT 制动    A 下压" if pad else bindings.hint(mapping), 434, 16, GREY)
	_button("继续练习" if room.paused else "开始练习    →", 489, room.act.bind("ready", 1), true)

func refresh() -> void:
	if running and room.state == Room.State.RUNNING:
		return
	var owner := get_viewport().gui_get_focus_owner()
	var previous := owner.position if owner is Button else Vector2(-1, -1)
	_rebuild()
	if not running and previous.x >= 0:
		for item in Navigation.choices(content, address):
			if item.position == previous:
				item.grab_focus()
				break

func _cycle_forest() -> void:
	var trail := room.run.trail
	trail.preferred_exit = &"creek" if trail.preferred_exit == Forest.SHORT else Forest.SHORT
	refresh()

func _switch_map() -> void:
	if room.state != Room.State.HOME:
		return
	map_picker = true
	refresh()
	if not map_buttons.is_empty():
		map_buttons[0].grab_focus()

func _map_id() -> StringName:
	if room.route:
		for entry in Catalog.ENTRIES:
			if room.route.route_id==entry.route:
				return entry.id
	return &"park"

func _select_map(id: StringName) -> void:
	if room.state != Room.State.HOME:
		return
	if id == _map_id():
		map_picker = false
		refresh()
		return
	var path: String = "res://main.tscn" if id==&"park" else Catalog.entry(id).get("scene","")
	if get_tree().change_scene_to_file(path) != OK:
		map_picker = false
		room.notice = "地图载入失败"
		refresh()

func _rebuild() -> void:
	reservation = null
	map_buttons.clear()
	if toast_tween and toast_tween.is_valid():
		toast_tween.kill()
	running = room.state == Room.State.RUNNING
	bg.visible = not running
	stripe.visible = not running
	logo.visible = not running
	for child in content.get_children():
		content.remove_child(child)
		child.queue_free()
	if running:
		address.visible = false
		_dashboard()
		return
	if room.state == Room.State.HOME or (room.state == Room.State.COUNTDOWN and not room.paused):
		coach = Coach.new()
		observed_cp = -1
		observed_attempt = -1
		finish_drawn = false
	if map_picker and room.state == Room.State.HOME:
		address.visible = false
		_map_selection()
		return
	var home := room.state == Room.State.HOME
	address.visible = home
	_label(("单人练习" if room.practice else "双人协作") + "    /    " + room.layout.title, 158, 19, GREY)
	_label("V%s   •     " % ProjectSettings.get_setting("application/config/version") + ("离线" if room.practice else "桌面版") + "      /      " + Room.Info.BUILD, 655, 14, GREY)
	_label("方向键选择    A 确认    B 返回" if pad else "方向键选择    Enter 确认    Esc 返回", 682, 14, GREY)
	if home:
		_button("单人练习    ·    AI 队友", 210, room.start_practice)
		var forest := room.route != null and room.route.route_id == Forest.ID
		address.placeholder_text = "局域网 IP 或 8 位房间码" if not Catalog.identify(room.route).is_empty() else "房主的局域网 IP"
		_label("局域网 / 私房" if forest else "局域网联机", 284, 20)
		if forest:
			_button("创建房间",319,room.host,true,44,159)
			_button("创建私房",319,room.private_room,false,215,159)
		else:
			_button("创建房间    →", 319, room.host, true)
		_label("或加入队友的房间", 384, 16, GREY)
		_button("加入房间", 479, _join)
		var note := _label(room.notice if room.notice else "两台电脑连接同一局域网，使用相同构建。", 553, 16, ORANGE if room.notice else GREY)
		note.size.x = 330
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if room.notice and (room.host_retry or room.retry_address):
			var again := _button("重新建房" if room.host_retry else "重新连接", 605, room.retry if room.host_retry or room.room_code else _join)
			again.size.y = 39
		elif not room.route or room.route.route_id in [Forest.ID,Catalog.Ridge.ID]:
			_button("选择地图    →", 599, _switch_map).size.y = 43
		return
	var exit_title := "取消连接" if room.state == Room.State.CONNECTING else "离开房间"
	_button("退出练习" if room.practice else exit_title, 568, room.leave)
	if room.state == Room.State.CONNECTING:
		_label(room.notice if room.directory else "正在连接队友…", 282, 22)
		return
	var me := room.local_index()
	var side := room.seats[me]
	var other := room.seats[1-me]
	if room.state == Room.State.LOBBY:
		if room.practice:
			_practice_menu(side)
			return
		_label(("我是房主" if room.server else "我是队员") + ("      2 / 2" if room.paired() else "      1 / 2"), 222, 24)
		var mode: String = ["关闭","标准","入门"][room.assist]
		var switch_key := "   Y 切换" if pad else "   B 切换"
		_label("辅助 · "+mode+(switch_key if room.server and not room.paused else ""),291,15,ORANGE)
		if room.server:
			var ips := _label("房间 IP    " + ("  /  ".join(ip_list) if ip_list else "请检查网络"), 264, 15, GREY)
			ips.size = Vector2(334, 32)
			ips.clip_text = true
			ips.tooltip_text = ips.text
			ips.mouse_filter = Control.MOUSE_FILTER_STOP
		else:
			_label(("加密私房    " if room.room_tls else "本机房间码    ") + room.room_code if room.room_code else "已连接    " + address.text, 264, 16, GREY)
		if room.transfer.busy():
			_label("正在载入 · "+Room.Coop.describe(room.proposal),345,18)
			_button("取消换关",425,room.transfer.cancel,true)
			return
		var can_continue := not room.paused and not room.proposal.is_empty() and room.paired()
		if can_continue:
			var pick_title := "取消续关" if room.continue_votes[me] else "续关"
			var choice := _button(pick_title+" · "+Room.Coop.describe(room.proposal),316,
				room.act.bind("continue",int(not room.continue_votes[me])),false)
			choice.size.y = 36
			choice.add_theme_font_size_override("font_size",16)
		else:
			_label("已暂停 · 原腿保留，请重新准备" if room.paused else "点击选择你控制的一侧", 321, 17)
		for s in [1, 2]:
			var pick := "我 · " if s == side else ("队友 · " if s == other else "")
			var btn := _button(pick + ROLE[s], 360, room.act.bind("seat", 0 if side == s else s), s == side, 44 + (s-1)*171, 159)
			btn.disabled = room.paused or other == s
			if side == s:
				btn.add_theme_stylebox_override("normal", _style(COLORS[s]))
		var status := "队友已准备" if room.ready_flags[1-me] else "等待队友准备"
		if not room.paired():
			status = "等待队友加入…" if not room.notice else room.notice
		var mismatch: bool = can_continue and room.continue_votes[me] != room.continue_votes[1-me]
		if mismatch:
			status = "你想续关 · 等待队友同意" if room.continue_votes[me] else "队友想续关 · 请选择是否同意"
		elif can_continue:
			status = ("从存档出发" if room.continue_votes[me] else "从本关起点出发")+" · "+status
		if room.transfer.notice and not mismatch:
			status = room.transfer.notice
		if not room.coop.notice.is_empty() and not Catalog.identify(room.route).is_empty():
			_label(room.coop.notice,460,14,ORANGE)
		var label := _label(status, 434, 16, GREY)
		if room.paused and room.server and not room.guest:
			reservation = label
		_button("取消准备" if room.ready_flags[me] else "准备", 489, room.act.bind("ready", int(not room.ready_flags[me])), true).disabled = not room.paired() or side == 0 or mismatch
	else:
		_label("我控制" + ROLE[side], 241, 30, COLORS[side])
		_label(("AI 控制" if room.practice else "队友控制") + ROLE[other], 289, 18, COLORS[other])
		_label(str(room.countdown), 344, 80, ORANGE)
		var start_title := "即将进入山路" if room.route else "即将进入八字训练场"
		if room.run.resumed_cp:
			start_title = "续关 CP%02d · 本轮单独计时" % room.run.resumed_cp
		elif room.run.trial:
			start_title = "分段练习  CP04 → CP06  ·  左脚先踩"
		elif room.practice:
			start_title = Drill.TITLES[room.drill.mode] + "    ·    左脚先踩"
		_label(start_title,468,19)
		_label("1.5 秒内换脚，红条消失前还能补踩", 510, 16, GREY)

func _bar(pos: Vector2, size: Vector2, tint: Color) -> ColorRect:
	var item := ColorRect.new()
	item.position = pos
	item.size = size
	item.color = tint
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(item)
	return item

func _dashboard() -> void:
	var side := room.seats[room.local_index()]
	_turn_tick = -1
	# Keep both gate lights and landing posts inside the unobstructed view.
	panel_width = FOREST_PANEL if room.route and room.route.route_id == Forest.ID else 557
	marker = PedalMarker.new()
	content.add_child(marker)
	_bar(Vector2(28,26),Vector2(panel_width,112),Color("0a1c23eb"))
	_bar(Vector2(28,26),Vector2(6,88),COLORS[side])
	var title: String = Drill.TITLES[room.drill.mode] if room.practice else room.layout.title
	meter_start = 0.0
	if room.run.trial:
		title = "分段 CP04–06"
		meter_start = Room.TrailRoute.ENTRY
		var segment := room.route.find(room.route.first)
		for i in Room.CourseRun.TRIAL_START:
			meter_start += segment.length_m()
			segment = room.route.find(segment.successors[0])
	_label(title + "     /     我的" + ROLE[side], 35, 17, COLORS[side], 52)
	stats = _label("",62,24,WHITE,52)
	route = _label("",99,17,GREY,52)
	meter = _bar(Vector2(28,138),Vector2(0,5),ORANGE)
	_bar(Vector2(28,143),Vector2(panel_width,35),Color("091923d9"))
	net_status = _label("",148,15,WHITE,52)
	minimap = CourseMap.new()
	minimap.layout = room.layout
	if room.route:
		minimap.set_route(room.route)
	minimap.position = Vector2(1007,99)
	minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(minimap)
	turn_guide = TurnGuide.new()
	turn_guide.position = Vector2(1007, 263)
	content.add_child(turn_guide)
	leave_until = 0
	leave_button = _button("退出练习" if room.practice else "离开房间",26,room.leave,false,1100,151)
	finish_panel = null
	pace_bg = _bar(Vector2(28,178),Vector2(panel_width,37),Color("091923d9"))
	pace = _label("", 184, 17, WHITE, 52)
	warning = _label("", 268, 18, ORANGE, 52)
	warning.add_theme_color_override("font_outline_color", Color("081c23"))
	warning.add_theme_constant_override("outline_size", 6)
	warning.add_theme_color_override("font_shadow_color", Color("071319"))
	warning.add_theme_constant_override("shadow_offset_x", 2)
	warning.add_theme_constant_override("shadow_offset_y", 2)
	toast = _label("", 220, 21, Color("9df6d0"), 52)
	toast.add_theme_color_override("font_outline_color", Color("081c23"))
	toast.add_theme_constant_override("outline_size", 8)
	toast.modulate.a = 0
	_bar(Vector2(306,575),Vector2(668,125),Color("081c23e8"))
	rescue_bar = _bar(Vector2(306,575),Vector2(668,5),Color("ff6555"))
	rescue_bar.visible = false
	cue = _label("",585,22,COLORS[side],328)
	feedback = _label("",628,16,WHITE,328)
	controls = _label("",661,15,GREY,328)
	gate_panel = _bar(Vector2(28,305), Vector2(384,69), Color("081c23ed"))
	gate_panel.hide()
	gate_tip = _label("",0,17,Color("9df6d0"))
	gate_tip.reparent(gate_panel,false)
	gate_tip.position = Vector2(14,8)
	signal_panel = _bar(Vector2(955,390), Vector2(296,109), Color("081c23ec"))
	signal_panel.hide()
	signal_rows.clear()
	for i in 2:
		var line := _label("", 0, 16, WHITE)
		line.reparent(signal_panel, false)
		signal_rows.append(line)
	signal_keys = _label("", 0, 15, GREY)
	signal_keys.reparent(signal_panel, false)

func _update_signals(f: Dictionary) -> void:
	signal_panel.visible = room.can_signal() and signals_visible
	if not signal_panel.visible:
		return
	var count := 0
	for player in 2:
		var line := signal_rows[player]
		var callout := room.calls.current(player, f.tick)
		line.visible = not callout.is_empty()
		if not line.visible:
			continue
		var seat := room.seats[player]
		var owner := "我" if player == room.local_index() else "队友"
		var answer := "已回应" if callout.ack else ("等待回应" if player == room.local_index() else ("↓ 回应" if pad else "Q 回应"))
		var seconds := ceili((callout.until-f.tick)/60.0)
		line.text = "%s·%s  %s  %s  %d秒" % [owner, ROLE[seat], Room.Signals.LABELS[callout.kind], answer, seconds]
		line.add_theme_color_override("font_color", COLORS[seat])
		line.position = Vector2(13, 7 + count*26)
		count += 1
	signal_keys.text = "LB 收脚   RB 刹车   ↑ 起跳\n↓ 回应   Back 隐藏信号" if pad else "1 收脚    2 刹车    3 起跳\nQ 回应    F4 隐藏信号"
	signal_keys.position = Vector2(13, 8 + count*26)
	signal_panel.size.y = 60 + count*26

func _process(_delta: float) -> void:
	if reservation:
		var seconds := ceili(maxi(0, room.reserve_until - Time.get_ticks_msec()) / 1000.0)
		reservation.text = "等待队友回座 · 剩余 %d 秒" % seconds
	if not running or room.sample.is_empty():
		return
	if leave_until and Time.get_ticks_msec() >= leave_until:
		leave_until = 0
		leave_button.text = "离开房间"
	var f := room.sample
	var full := not room.practice or room.drill.mode == Drill.FULL
	if f.done:
		_show_result(f, full)
		return
	_update_signals(f)
	gate_panel.hide()
	if hints and f.has("trail") and f.trail.has("coop") and f.relay < Crank.WARN_TICKS:
		gate_tip.text = Room.CourseRun.Relay.hint(f.trail,pad)
		if not pad:
			gate_tip.text = bindings.hint(gate_tip.text)
		gate_panel.visible = not gate_tip.text.is_empty()
	pace_bg.visible = full
	if full:
		_update_experience(f)
	minimap.visible = (f.has("trail") or f.gate < room.layout.gate_count) and hints
	minimap.frame = f
	minimap.queue_redraw()
	var leg := room.seats[room.local_index()]-1
	coach.observe(f, room.layout, leg, room.local_index())
	var coast := TurnGuide.coast(f, room.layout)
	if not hints or f.relay >= Crank.WARN_TICKS or room.waiting_for_restart:
		marker.hide()
		marker.modulate.a = 0.0
	else:
		var lesson := coach.hint(f, leg, room.local_down, pad, coast)
		if not pad:
			lesson = bindings.hint(lesson)
		marker.update_marker(get_parent().camera, get_parent().get_node("Rider").bike.pedals[leg],
			leg, COLORS[leg+1], lesson, _delta)
	rescue_bar.visible = f.relay >= Crank.WARN_TICKS
	cue.add_theme_color_override("font_color", rescue_bar.color if rescue_bar.visible else COLORS[leg+1])
	var turn_drill := room.practice and room.drill.mode == Drill.TURN
	turn_guide.visible = minimap.visible and (room.drill.mode == Drill.FULL or turn_drill)
	if turn_guide.visible:
		turn_guide.update_hint(f, room.layout, leg, pad, room.practice, turn_drill, room.assist == 2)
		if not pad:
			turn_guide.prompt.text = bindings.hint(turn_guide.prompt.text)
			turn_guide.caption.text = bindings.hint(turn_guide.caption.text)
	var waiting: bool = f.ack[room.local_index()] < room.local_seq
	var key := "按下" if room.local_down else "松开"
	var forest := panel_width == FOREST_PANEL
	if room.practice:
		var detail := "我 %s · %d 脚     AI %s · %d 脚" if forest else "单人练习    我 %s · 有效 %d 次      AI %s · 有效 %d 次"
		net_status.text = detail % [key, f.valid[leg], "踩踏" if f.down[1] else "松开", f.valid[1-leg]]
	else:
		var detail := "%s · %s    有效 %d 脚    RTT %d ms" if forest else "本地 %s   ·   %s     房主确认 %d 次     RTT %d ms"
		net_status.text = detail % [key, "传输中" if waiting else "已收到", f.valid[leg], room.clock.rtt]
	var m: float = maxf(0, f.meters)
	var surface: String = ["硬土","碎石","湿木板"][f.surface]
	var section := _ride_hint(Guide.section(room.layout, f.gate, m, f.wet_stop))
	if f.has("trail"):
		section = _ride_hint(Guide.trail_hint(f))
	var speed_format := "%.1f km/h   %d rpm   %s%s" if forest else "%4.1f km/h     %3d rpm     %s   %s"
	stats.text = speed_format % [f.speed*3.6,f.rpm,surface," 滑移" if f.sliding else ""]
	if forest:
		route.text = "%s  ·  CP%02d  ·  跌落 %d" % [section,f.cp,f.falls]
	elif room.practice:
		route.text = "%s    CP %02d    跌落 %d" % [section,f.cp,f.falls]
	else:
		route.text = "%s    CP %02d    尝试 %d    跌落 %d" % [section,f.cp,f.attempt,f.falls]
	meter.size.x = panel_width * (clampf(inverse_lerp(meter_start,f.trail.total,m),0,1) if f.has("trail") else Guide.progress(room.layout, f.gate, m))
	controls.text = "%s 压弯    S 制动    W 下压    R 双人复位    H 提示    F3 接地    C 震动%s" % [("A" if leg==0 else "D"), "开" if get_parent().chase.shake else "关"]
	if room.practice:
		var elapsed := room.drill.ticks / 60.0
		controls.text = "%s 压弯    空格 踩踏    S 制动    W 下压    R 复位    Esc 暂停    H 提示" % ("A" if leg==0 else "D")
		if room.drill.mode != Drill.FULL:
			var prompt := room.drill.guidance(f, room.layout, leg, room.assist == 2) if hints else "专项练习"
			if pad and hints and room.drill.mode == Drill.TURN:
				prompt = prompt.replace(" A ", " 左方向键 ").replace(" D ", " 右方向键 ")
			else:
				prompt = _ride_hint(prompt)
			route.text = "%s    ·    %.1f 秒" % [prompt, elapsed]
			meter.size.x = 557 * room.drill.progress(f, room.layout)
			minimap.visible = hints and room.drill.mode == Drill.TURN
	if pad:
		controls.text = "RT 踩踏   %s压弯   LT 刹车   A 下压   Y 复位   X 提示   Start " % ("反向摇杆" if bindings.invert else "左摇杆") + ("暂停" if room.practice else "退出")
	var tip := "等队友踩下" if f.leg != leg else "轮到你 · 按住空格"
	if room.practice and f.leg != leg:
		tip = "AI 正在发力 · 准备接力" if f.active == 1-leg else "AI 滑行控速 · 保持方向"
	if f.pending == leg:
		tip = "继续按住 · 即将换脚"
	elif f.active == leg:
		tip = "正在发力 · 踩到底再松开" if room.pressed[room.local_index()] else "已松开 · 等待换脚"
	elif room.pressed[room.local_index()]:
		tip = "松开，准备下一脚"
	if not room.local_down and f.leg != leg and room.predict_leg(room.host_time())==leg:
		tip = "即将换脚 · 可以提前按下"
	if turn_guide.visible and coast:
		tip = "弯道控速 · 松开踏板，先滑行到约 15 km/h"
	if f.air:
		tip = "腾空 · 等待轮胎接地"
	elif f.braking:
		tip = "制动中  ·  %d / 2" % f.braking
	elif f.crouching:
		tip = "压车中  ·  %d / 2" % f.crouching
	if f.has("trail") and f.trail.route == Forest.ID and f.trail.segment == &"gate":
		var distance: float = CourseGate.AT - f.trail.s
		if distance < -1.1:
			tip = "左转走缓坡    /    直行挑战断桥"
		elif distance > 1.1 and distance <= maxf(20.0, f.speed * f.speed / 4.0 + 5):
			if f.trail.timber >= CourseGate.RAISE:
				tip = "抬闸中 · 等绿灯再通过"
			elif f.trail.timber >= CourseGate.LOWER:
				tip = "红灯 · 按住 S 合力刹停 · %.1f 秒后通行" % ((CourseGate.PERIOD - f.trail.timber) / 60.0)
			elif f.trail.timber >= CourseGate.WARN:
				tip = "木闸即将关闭 · 准备制动"
	if f.has("trail") and f.trail.route == Forest.ID and f.trail.segment != &"gate":
		var challenge := Challenges.action_tip(f,leg)
		if not challenge.is_empty():
			tip = challenge
	if f.votes > 0:
		tip = "复位已确认 1 / 2 · 队友请在 5 秒内按 R"
	if f.tick < (35 if room.practice and f.reason in ["resume", "reset"] else 120) and f.reason not in ["start", "relay"]:
		tip = Experience.reason(f.reason)
		if f.has("trail") and f.reason == "miss":
			tip = "偏离路线 · 沿箭头控速，已回到检查点"
		if room.practice and f.reason in ["resume", "reset"]:
			tip = "继续练习" if f.reason == "resume" else "已回到检查点"
	cue.text = _ride_hint(tip) if hints or f.votes > 0 else "有效踩踏    %d 次" % f.valid[leg]
	var status: String = f.result[leg] if hints else "提示关闭"
	if room.waiting_for_restart:
		var key_name := "RT" if pad else "空格"
		cue.text = ("松开 %s，让 AI 起步" if room.local_down else "轻点 %s，让 AI 重新起步") % key_name
		controls.text = "RT 重新起步    Start 暂停    X 提示" if pad else "空格 重新起步    Esc 暂停    H 提示"
		status = "接力超时 · 已回到检查点"
	elif rescue_bar.visible:
		var left: int = Crank.FALL_TICKS - f.relay
		rescue_bar.size.x = 668.0 * left / (Crank.FALL_TICKS - Crank.WARN_TICKS)
		var foot := "左脚" if f.leg == 0 else "右脚"
		var action := "等队友补踩" if not room.practice else "等待 AI 补踩"
		if f.leg == leg:
			action = ("松开再按 " if room.local_down else "快按 ") + ("RT" if pad else "空格")
		status = "补踩恢复平衡" if f.leg == leg else "准备下一脚"
		cue.text = "即将摔车  ·  %s接力  ·  %s  ·  %.1f 秒" % [foot, action, ceilf(left / 6.0) / 10.0]
	elif f.reason == "relay" and f.relay < 0 and f.tick < 120:
		cue.text = Experience.reason(f.reason)
	elif hints and TurnGuide.Line.relay_due(f) and not f.air and f.braking == 0 and f.leg == leg:
		cue.text = ("接力快超时了 · 松开再按 " if room.local_down else "接力快超时了 · 轻点 ") + ("RT" if pad else "空格")
	if not pad:
		controls.text = bindings.hint(controls.text)
		if room.waiting_for_restart or rescue_bar.visible or cue.text.begins_with("接力快超时"):
			cue.text = bindings.hint(cue.text)
	feedback.text = status + "     /     标记门 %02d / %02d    转把 %+.0f°    倾角 %+.0f°" % [f.gate,room.layout.gate_count,rad_to_deg(f.steer),rad_to_deg(f.roll)]
	if f.has("trail") or (room.practice and room.drill.mode != Drill.FULL):
		feedback.text = status + "    ·    转把 %+.0f°    倾角 %+.0f°" % [rad_to_deg(f.steer), rad_to_deg(f.roll)]

func _map_selection() -> void:
	_label("选择地图", 157, 28)
	_label("路线预览 · 双人协作或 AI 练习", 197, 15, GREY)
	var choices := [&"park",Catalog.START,Catalog.SECOND]
	for i in choices.size():
		var id: StringName = choices[i]
		var current := id==_map_id()
		var y := 226+i*121
		_bar(Vector2(44,y), Vector2(330,112), Color("20353c"))
		var thumb := CourseMap.new()
		thumb.layout = load(Room.Park.DEFAULT_PATH)
		thumb.preview = true
		if id!=&"park":
			thumb.set_route(Catalog.build(id))
		thumb.position = Vector2(49,y+9)
		thumb.scale = Vector2(0.54,0.54)
		thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(thumb)
		_label("松岭训练场" if i==0 else Catalog.entry(id).title,y+6,20,WHITE,192)
		_label(["双圈 · 跳台","双路线 · 断桥","碎石 · 湿滑 S 弯"][i],y+36,15,GREY,192)
		var btn := _button("继续使用" if current else "选择此地图",y+65,_select_map.bind(id),current,192,170)
		btn.size.y = 39
		map_buttons.append(btn)
	_button("镜头：" + ("开" if intro_enabled else "关"), 600,_toggle_intro,false,44,159).size.y = 44
	_button("返回主页", 600,func(): map_picker=false; refresh(),false,215,159).size.y = 44

func _toggle_intro() -> void:
	intro_enabled = not intro_enabled
	get_tree().set_meta("bb_intro_enabled",intro_enabled)
	refresh()

func _notify(message: String, color: Color) -> void:
	if toast_tween and toast_tween.is_valid():
		toast_tween.kill()
	toast.text = message
	toast.add_theme_color_override("font_color", color)
	toast.modulate.a = 1.0
	if not hints:
		toast.modulate.a = 0.0
		return
	toast_tween = create_tween()
	if intro_enabled:
		toast.position.y = 233
		toast_tween.tween_property(toast,"position:y",220.0,0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		toast.position.y = 220
	toast_tween.tween_interval(2.3)
	toast_tween.tween_property(toast,"modulate:a",0.0,0.45 if intro_enabled else 0.1)

func _update_experience(f: Dictionary) -> void:
	var data: PackedInt32Array = f.get("experience", PackedInt32Array())
	var elapsed := int(data[0]) if not data.is_empty() else 0
	var splits: Array = Array(data).slice(1)
	var last := int(splits.back()) if not splits.is_empty() else 0
	var dist := Experience.remaining(room.layout, f)
	var pace_format := "约 %d m   %s   本段 %s" if panel_width == FOREST_PANEL else "剩余约 %d m   ·   %s   |   本段 %s"
	pace.text = pace_format % [ceili(dist), Experience.time_text(elapsed), Experience.time_text(elapsed-last)]
	# Route lookahead samples several curves. Reuse it between 10 Hz updates,
	# invalidating immediately on a new segment, attempt, or toggle.
	var segment: StringName = f.trail.segment if f.has("trail") else &""
	if not hints or f.done:
		_turn_tick = -1
		_turn_prediction = {}
	elif _turn_tick < 0 or observed_attempt != f.attempt or _turn_segment != segment or f.tick - _turn_tick >= 6:
		_turn_prediction = Experience.turn(room.route,room.layout,f)
		_turn_tick = f.tick
		_turn_segment = segment
	var prediction := _turn_prediction
	warning.text = ""
	if not prediction.is_empty():
		warning.text = "%s %s   ·   %s" % ["前方" if prediction.distance > 0 else "当前", ("左" if prediction.left else "右")+("急弯" if prediction.sharp else "弯道"), "%d m · 提前减速" % ceili(prediction.distance) if prediction.distance > 0 else "保持控速"]
	warning.visible = hints and not f.done
	if observed_cp >= 0 and f.cp > observed_cp:
		var previous := int(splits[-2]) if splits.size() >= 2 else 0
		_notify("✓  检查点 %02d   ·   本段 %s" % [f.cp, Experience.time_text(last-previous)] + Experience.checkpoint_summary(f),Color("9df6d0"))
	elif observed_attempt >= 0 and f.attempt > observed_attempt and f.reason not in ["start","resume"]:
		_notify(Experience.reason(f.reason), ORANGE)
	observed_cp = int(f.cp)
	observed_attempt = int(f.attempt)
	if not hints:
		toast.modulate.a = 0.0

func _vote_course() -> void:
	if room.transfer.busy():
		room.transfer.cancel()
	else:
		room.quick_replay(Room.Replay.SWITCH)

func _show_votes() -> void:
	if room.practice:
		return
	var me := room.local_index()
	var mine := room.choices[me]
	var other := room.choices[1-me]
	var info := Catalog.entry(room.other_course())
	var title: String = info.get("title","换关")
	var names := ["未选择","整关","分段",title]
	var help := "选项不同，请重新选择" if mine and other and mine != other else "双方选定同一项后开始"
	finish_vote.text = "我  %s    ·    队友  %s        %s" % [names[mine],names[other],help]
	if not info.is_empty() and is_instance_valid(switch_course):
		var loading := room.transfer.busy()
		replay.disabled = loading
		if room.can_retry_section():
			retry_section.disabled = loading
		if loading:
			var wait := "等待队友载入" if room.transfer.loaded else "载入赛道中"
			var seconds := ceili(maxi(0,room.transfer.deadline-Time.get_ticks_msec())/1000.0)
			finish_vote.text = "%s    ·    %s    ·    %d 秒后取消" % [title,wait,seconds]
			switch_course.text = "取消换关"
		else:
			switch_course.text = "撤销换关" if mine == Room.Replay.SWITCH else "去"+title
			if not mine and not other and room.transfer.notice:
				finish_vote.text = room.transfer.notice + "    ·    可重新选择"
	replay.text = "撤销整关" if mine == Room.Replay.FULL else "重试整关"
	if room.can_retry_section():
		retry_section.text = "撤销分段" if mine == Room.Replay.TRIAL else "练习 CP04–06"

func _show_result(f: Dictionary, full: bool) -> void:
	if is_instance_valid(finish_panel):
		_show_votes()
		return
	var data: PackedInt32Array = f.get("experience", PackedInt32Array())
	var ticks := room.drill.ticks if room.practice and not full else (int(data[0]) if not data.is_empty() else 0)
	var trial := room.run.trial
	var failure: String = f.get("trial_failure","")
	var passed := failure.is_empty() and (full or room.drill.passed)
	var result := ""
	if trial:
		result = "分段练习  ·  不计入全程最佳"
		if failure:
			result = Experience.reason(failure).get_slice(" · ",0) + "  ·  可重新选路"
	elif room.run.resumed_cp:
		result = "从 CP%02d 续关 · 不计整关最佳" % room.run.resumed_cp
	elif full and ticks > 0:
		var key := Experience.record_revision(room.config_id(), f, room.practice)
		race_records.open(room.layout, key)
		var side := room.seats[room.local_index()]
		if not finish_drawn:
			race_records.record(Drill.FULL, side, room.assist, ticks)
		var best := race_records.lookup(Drill.FULL, side, room.assist)
		result = race_records.error if race_records.error else "%s  |  最佳 %s" % [race_records.comparison(ticks),Experience.time_text(int(best.get("best",ticks)))]
	elif not full:
		result = room.records.comparison(ticks) if passed else _ride_hint(room.drill.result)
	finish_drawn = true
	for child in content.get_children():
		if child is Control:
			child.hide()
	finish_panel = Control.new()
	finish_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(finish_panel)
	_bar(Vector2(306,92),Vector2(668,536),Color("091c24fa"))
	_bar(Vector2(306,92),Vector2(668,5),Color("9df6d0") if passed else ORANGE)
	var title := "挑战完成" if passed else "继续练习"
	if trial:
		title = "分段练习完成" if passed else "分段练习结束"
	_label(title,116,32,WHITE,336)
	var name := room.layout.title
	if f.has("trail") and f.trail.route == Forest.ID and f.trail.path.size() > 5:
		name += "  /  " + ("断桥捷径" if Forest.SHORT in f.trail.path else "缓坡绕行")
	if full and passed and Catalog.next_level(Catalog.START,f,trial)==Catalog.SECOND:
		_label("下一关 · 返回选图进入雾岭栈道" if room.practice else "下一关 · 雾岭栈道",63,17,Color("9df6d0"),337)
	_label(name if full else Drill.TITLES[room.drill.mode],166,18,GREY,336)
	_label(Experience.time_text(ticks),199,47,Color("9df6d0") if passed else ORANGE,336)
	_label(result if not result.is_empty() else "本轮用时",260,18,WHITE,336)
	if full:
		team_line = _label("最长连续交替  %d 脚      共同重试  %d 次" % [f.team.best, f.team.retries],298,20,WHITE,336)
		_label("本轮左脚 %d 次   ·   右脚 %d 次   ·   跌落 %d 次   ·   跳跃 %d 次" % [f.team.left,f.team.right,f.falls,f.jumps],331,16,GREY,336)
		var rows: Array = f.get("review",{}).get("segments",[])
		if rows.size() > 4:
			var gate: Dictionary = rows[4]
			var outcome := "开闸 %d / %d 次" % [gate.unlocks,gate.windows] if gate.windows else "常规通行"
			if failure and f.cp == Room.CourseRun.TRIAL_START and not gate.windows:
				outcome = "未通过"
			_bar(Vector2(644,118),Vector2(302,130),Color("19363d"))
			_label("木闸  ·  " + outcome,130,17,Color("9df6d0"),660)
			_label("首次轮踩  " + (Experience.time_text(f.review.first_pair) if f.review.first_pair else "未完成"),160,16,WHITE,660)
			var advice := _label(Experience.advice(rows),190,15,GREY,660)
			advice.size.x = 270
			advice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		else:
			_label("分段成绩",365,18,WHITE,336)
		var splits := Experience.split_text(Array(data).slice(1))
		for i in mini(splits.size(), 8):
			var col := i % 4
			var row := int(i/4)
			var x := 336 + col*155
			var y := 364 + row*52 if rows.size() > 4 else 397 + row*34
			var idx := i + (Room.CourseRun.TRIAL_START if trial else room.run.resumed_cp)
			var end := "CP%02d" % (idx+1)
			if i == splits.size()-1:
				end = ("中止" if failure else end) if trial else "终点"
			_label("%s  %s" % [end,splits[i]],y,16,WHITE,x)
			if idx < rows.size():
				_label("空踩 %d  ·  重试 %d" % [rows[idx].misses,rows[idx].retries],y+21,14,GREY,x)
	else:
		_label("本轮左脚 %d 次   ·   右脚 %d 次" % f.valid,302,17,GREY,336)
		_label(_ride_hint(room.drill.result),367,18,WHITE,336)
	finish_vote = _label(("选择下一轮，或退出练习" if full else "返回练习准备页") if room.practice else "两人确认后开始下一轮",475,17,GREY,336)
	var section := room.can_retry_section()
	replay = _button("重试整关" if full else "再练一次",518,room.quick_replay if full else room.repeat_practice,true,336,174 if section else 380)
	var keys := "A 再挑战    B 返回" if pad else "Enter 再挑战    Esc 返回"
	if section:
		retry_section = _button("练习 CP04–06",518,room.quick_replay.bind(Room.Replay.TRIAL),false,524,222)
		keys = "A 整关    Y 分段    B 返回" if pad else "Enter 整关    T 分段    Esc 返回"
	finish_exit = _button("退出练习" if room.practice else "离开房间",518,room.leave,false,760 if section else 732,184 if section else 212)
	if not room.other_course().is_empty():
		switch_course = _button("",518,_vote_course,true,336,162)
		replay.position.x = 508
		replay.size.x = 124 if section else 286
		if section:
			retry_section.position.x = 642
			retry_section.size.x = 158
			retry_section.add_theme_font_size_override("font_size",17)
		finish_exit.position.x = 810
		finish_exit.size.x = 134
		keys = ("X 换关    " if pad else "N 换关    ") + keys
	_label(keys,585,15,GREY,336)
	_show_votes()
	finish_panel.size = Vector2(1280,720)
	leave_button.visible = false
