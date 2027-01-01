extends SceneTree
## Explicit client-presentation regression; synthetic accepted snapshots use the real scene.
const Presentation = preload("res://presentation/ride_presentation.gd")
const Audio = preload("res://presentation/ride_audio.gd")
const Forest = preload("res://levels/forest_bridge/forest_route.gd")
var failed := false

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failed = true
		printerr("FAIL ",label)

func snap(label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var out := OS.get_environment("BB_QA_DIR")
	if out.is_absolute_path():
		check(root.get_texture().get_image().save_png(out.path_join(label+".png"))==OK,"screenshot "+label)

func run() -> void:
	change_scene_to_file("res://levels/forest_bridge/forest_bridge.tscn")
	await scene_changed
	var game := current_scene
	game.set_process(false)
	var trail: Node3D = game.get_node("Trail")
	var p: Presentation = game.presentation
	if p == null:
		p = Presentation.new()
		game.add_child(p)
		p.setup(trail,true,false)
	p.persist = false
	var a: Audio = p.audio
	var fx = p.fx
	var route = trail.route
	var config_before: String = route.signature()
	check(a.loops.size()==9 and a.cues.size()==5,"all loop/one-shot players and forest bed present")
	for player in a.loops.values():
		check(player.stream is AudioStreamWAV and player.stream.loop_mode==AudioStreamWAV.LOOP_FORWARD and player.stream.loop_end>0,"loop asset")
	check(AudioServer.get_bus_index(Audio.RIDE)>=0 and AudioServer.get_bus_index(Audio.ENVIRONMENT)>=0,"bus layout")
	var f := {"attempt":1,"tick":1,"speed":5.0,"active":0,"rpm":52.0,"surface":0,"braking":0,"air":false,"loads":[300.0,300.0],"points":[Vector3(0,0,-9.61),Vector3(0,0,-8.39)],"position":Vector3(0,0,-9),"heading":0.0,"cp":0,"jumps":0,"falls":0,"done":false}
	var frozen := f.duplicate(true)
	for i in 20:
		f.tick += 1
		p.update_presentation(f,true,f.position,1.0/60)
	check(a.gains[&"dirt"]>0.08 and a.gains[&"chain"]>0.07 and a.gains[&"ratchet"]<0.005,"dirt and pedalling, no freewheel")
	check(fx.dust.emitting and not fx.spray.emitting,"dry trail emits dust")
	check(fx.dust.global_position.is_equal_approx(f.points[1]+Vector3.UP*0.08),"dust at rear contact")
	f.loads = [300.0,0.0]
	fx.update_fx(f,true,f.position,1.0/60)
	check(not fx.dust.emitting and not fx.spray.emitting,"front contact alone emits no rear particles")
	f.loads = [0.0,300.0]
	fx.update_fx(f,true,f.position,1.0/60)
	check(fx.dust.emitting,"rear contact alone emits dust")
	f.loads = [300.0,300.0]
	f.surface = 1
	f.active = -1
	f.braking = 2
	for i in 40:
		f.tick += 1
		p.update_presentation(f,true,f.position,1.0/60)
	check(a.gains[&"gravel"]>a.gains[&"dirt"] and a.gains[&"ratchet"]>a.gains[&"chain"] and a.gains[&"brake"]>0.04,"gravel, freewheel and braking")
	f.surface = 2
	f.braking = 0
	for i in 40:
		f.tick += 1
		p.update_presentation(f,true,f.position,1.0/60)
	check(fx.spray.emitting and not fx.dust.emitting and a.gains[&"wood"]>a.gains[&"gravel"],"wet wood/spray")
	f.air = true
	for i in 20:
		f.tick += 1
		p.update_presentation(f,true,f.position,1.0/60)
	check(not fx.dust.emitting and not fx.spray.emitting,"no tyre particles airborne")
	f.tick += 1
	f.air = false
	f.jumps += 1
	f.cp = 1
	var unchanged := f.duplicate(true)
	for i in 5:
		p.update_presentation(f,true,f.position,1.0/60)
	check(f==unchanged,"presentation never mutates snapshot")
	check(a.cue_counts[&"landing"]==1 and a.cue_counts[&"checkpoint"]==1 and a.cue_counts[&"splash"]==1,"repeated frame does not retrigger cues")
	f.attempt=2
	f.tick=0
	f.reason="gap"
	for i in 5:
		p.update_presentation(f,true,f.position,1.0/60)
	check(a.cue_counts[&"crash"]==1,"one crash cue per failed attempt")
	f.tick += 1
	f.done = true
	for i in 4:
		p.update_presentation(f,true,f.position,1.0/60)
	check(a.cue_counts[&"finish"]==1,"one finish cue despite repeated frame")
	f.tick += 1
	f.done = false
	for i in 60:
		p.update_presentation(f,true,f.position,1.0/60)
	check(a.gains[&"wood"]<0.005,"stale frame silences movement loops")
	for i in 60:
		p.update_presentation({},false,Vector3.ZERO,1.0/60)
	check(a.gains[&"wind"]<0.005 and not fx.dust.emitting,"lobby/pause silences bike")
	p.muted=true
	p._apply()
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index(Audio.RIDE)) and AudioServer.is_bus_mute(AudioServer.get_bus_index(Audio.ENVIRONMENT)),"local mute")
	var silent_frame := f.duplicate()
	silent_frame.attempt = 4
	p.update_presentation(silent_frame,true,f.position,0.016)
	for player in a.loops.values() + [a.river,a.waterfall]:
		check(not player.playing,"mute releases loop playback")
	check(a.gains.values().max()==0.0,"muted snapshots do not restart loops")
	silent_frame.tick += 2
	silent_frame.jumps += 1
	silent_frame.cp += 1
	silent_frame.done = true
	p.update_presentation(silent_frame,true,f.position,0.016)
	p.muted=false
	p._apply()
	p.update_presentation(silent_frame,true,f.position,0.016)
	check(a.cue_counts[&"landing"]==1 and a.cue_counts[&"finish"]==1,"no delayed muted impacts")
	p.update_presentation({},false,f.position,0.016)
	var isolated := OS.get_environment("BB_QA_DIR")
	if isolated.is_absolute_path():
		p.settings_path = isolated.path_join("settings-%s.cfg" % OS.get_process_id())
		p.persist = true
		for index in [0,2,1]:
			p._select_quality(index)
			check(p.quality_picker.selected==index and int(root.msaa_3d)==index,"quality selection")
			check(route.signature()==config_before,"quality changed route")
			var range_end := float(p.vegetation.get_child(0).visibility_range_end)
			check(range_end>=0.0 and is_equal_approx(p.sunlight.directional_shadow_max_distance,[38.0,70.0,105.0][index]),"quality shadow distance")
		p.shake_button.button_pressed = true
		p.quality = 0
		p.shake = false
		p._load_settings()
		p._apply()
		check(p.quality==1 and p.shake and p.shake_button.button_pressed and not p.muted,"restore independent camera shake")
		p.set_shake(false)
		p.persist = false
		check(not p.shake_button.button_pressed,"camera button follows keyboard")

	p.weather=2
	p._apply()
	p.update_presentation({},false,Vector3.ZERO,0.3)
	check(fx.rain.emitting and a.gains[&"rain"]>0.1 and not fx.leaf.emitting,"rain preset visuals and audio")
	p.motion=false
	p._apply()
	check(not fx.rain.emitting and not fx.birds[0].visible and float(fx.vegetation.get_shader_parameter("wind_strength"))==0.0,"disable motion")
	p.motion=true
	p._apply()
	p._weather_selected(5)
	p.weather_elapsed = 74.99
	p.update_presentation(f,true,f.position,0.02)
	check(p.weather == 3 and p.auto_weather,"automatic weather advances during play")
	p._weather_selected(0)
	check(route.signature()==config_before,"weather never affects route signature")
	for node in fx.get_children():
		check(not node is CollisionObject3D,"effects are non-colliding")
	# Render the real forest bridge in each local weather with actual particle nodes.
	var at: Vector3 = route.find(&"creek").sample(78.0).center
	var camera: Camera3D = game.get_node("Camera")
	var rider: Node3D = game.get_node("Rider")
	var hud: CanvasLayer = game.get_node("HUD")
	hud.hide()
	rider.global_position = at
	camera.global_position = at+Vector3(9,5,10)
	camera.look_at(at+Vector3(0,1,-3))
	for mode in 5:
		p.weather=mode
		p._apply()
		for i in 75:
			p.update_presentation({},false,at,1.0/60)
			if DisplayServer.get_name()!="headless":
				await process_frame
		await snap("weather-%d"%mode)
	p._toggle_panel()
	await snap("settings")
	p._toggle_panel()
	if DisplayServer.get_name() != "headless":
		await record_mix(p,at,f)
	var pine := Audio.new()
	game.add_child(pine)
	pine.setup(false)
	check(not pine.forest and pine.loops.size()==8 and pine.river==null,"Pine Ridge shares riding sound without forest sources")
	pine.free()
	print("PRESENTATION audio_cues=",a.cue_counts," route=",config_before," weather_modes=5")
	print("ride presentation checks finished")
	game.queue_free()
	await process_frame
	# Fixed-FPS headless frames can finish before the audio thread has mixed
	# the stopped players. Allow real audio buffers to drain before quitting.
	var deadline := Time.get_ticks_msec() + 120
	while Time.get_ticks_msec() < deadline:
		OS.delay_msec(5)
		await process_frame
	quit(int(failed))

func record_mix(p: Presentation, at: Vector3, frame: Dictionary) -> void:
	var record := AudioEffectRecord.new()
	AudioServer.add_bus_effect(0,record)
	record.set_recording_active(true)
	p._weather_selected(2)
	frame.position = at
	frame.attempt = 10
	frame.tick = 0
	frame.surface = 1
	frame.speed = 8.0
	frame.active = -1
	frame.rpm = 0.0
	frame.braking = 2
	frame.cp = 0
	frame.jumps = 0
	var started := Time.get_ticks_msec()
	var next_cue := false
	while Time.get_ticks_msec()-started < 2600:
		await process_frame
		frame.tick += 1
		if Time.get_ticks_msec()-started > 1000 and not next_cue:
			frame.cp = 1
			frame.jumps = 1
			next_cue = true
		p.update_presentation(frame,true,at,1.0/60.0)
	record.set_recording_active(false)
	var recording := record.get_recording()
	check(recording != null and recording.get_length()>1.0,"captured actual mix")
	var out := OS.get_environment("BB_QA_DIR")
	if recording != null and out.is_absolute_path():
		check(recording.save_to_wav(out.path_join("mix.wav"))==OK,"mix recording output")
	AudioServer.remove_bus_effect(0,AudioServer.get_bus_effect_count(0)-1)
