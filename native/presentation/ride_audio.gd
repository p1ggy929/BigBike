extends Node3D
## Local-only sound mixer. Consumes accepted render snapshots without changing them.
const SOUND_DIR := "res://presentation/sounds/"
const RIDE := &"Ride SFX"
const ENVIRONMENT := &"Environment"
const ROAD := [&"dirt", &"gravel", &"wood"]
const Terrain = preload("res://levels/forest_bridge/forest_terrain.gd")
var loops := {}
var cues := {}
var gains := {}
var cue_counts := {}
var previous := {}
var silent := false
var environment_silent := false
var stale := 0.0
var forest := false
var weather := 0
var forest_source: AudioStreamPlayer
var river: AudioStreamPlayer3D
var waterfall: AudioStreamPlayer3D

func setup(is_forest: bool) -> void:
	forest = is_forest
	for id in [&"dirt",&"gravel",&"wood",&"chain",&"ratchet",&"brake",&"wind"]:
		_loop(id, RIDE)
	for id in [&"landing",&"crash",&"checkpoint",&"splash",&"finish"]:
		var player := AudioStreamPlayer.new()
		player.bus = RIDE
		player.stream = _stream(id, false)
		player.volume_db = -9.0
		player.max_polyphony = 2
		add_child(player)
		cues[id] = player
		cue_counts[id] = 0
	_loop(&"rain", ENVIRONMENT)
	if is_forest:
		if ResourceLoader.exists(SOUND_DIR+"forest.wav"):
			forest_source = _loop(&"forest", ENVIRONMENT)
		river = _positioned(&"river", 72.0, 12.0)
		waterfall = _positioned(&"waterfall", 105.0, 13.0)
		waterfall.global_position = Vector3(-62,Terrain.WATER_Y,-660)

func _stream(id: StringName, looped: bool) -> AudioStreamWAV:
	var stream := load(SOUND_DIR+String(id)+".wav") as AudioStreamWAV
	if stream == null:
		push_error("Missing ride sound: "+String(id))
		return null
	stream = stream.duplicate() as AudioStreamWAV
	if looped:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = roundi(stream.get_length()*stream.mix_rate)
	return stream

func _loop(id: StringName, bus_name: StringName) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = bus_name
	player.stream = _stream(id,true)
	player.volume_db = -70.0
	add_child(player)
	loops[id] = player
	gains[id] = 0.0
	return player

func _positioned(id: StringName, distance: float, unit: float) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.bus = ENVIRONMENT
	player.stream = _stream(id,true)
	player.max_distance = distance
	player.unit_size = unit
	player.max_db = -12.0
	player.volume_db = -70.0
	player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	add_child(player)
	gains[id] = 0.0
	return player

func _gain(id: StringName, player: Node, target: float, pitch: float, dt: float) -> void:
	# Muting the bus alone keeps looping WAV playbacks alive until the next audio mix.
	if (silent if player.bus == RIDE else environment_silent):
		return
	var gain := lerpf(float(gains.get(id,0.0)),target,1.0-exp(-9.0*dt))
	gains[id] = gain
	player.volume_db = linear_to_db(maxf(gain,0.00032))
	player.pitch_scale = lerpf(player.pitch_scale,pitch,1.0-exp(-8.0*dt))
	if gain > 0.002 and not player.playing:
		player.play()
	elif gain < 0.001 and target == 0.0 and player.playing:
		player.stop()

func _cue(id: StringName) -> void:
	if silent:
		return
	var player: AudioStreamPlayer = cues[id]
	player.play()
	cue_counts[id] += 1

func set_levels(ride: float, ambience: float, muted: bool) -> void:
	silent = muted or ride <= 0.0
	environment_silent = muted or ambience <= 0.0
	for id in loops:
		var player: AudioStreamPlayer = loops[id]
		if (silent if player.bus == RIDE else environment_silent):
			player.stop()
			gains[id] = 0.0
	if environment_silent and river != null:
		river.stop()
		waterfall.stop()
		gains[&"river"] = 0.0
		gains[&"waterfall"] = 0.0
	if silent:
		for player in cues.values():
			player.stop()
	for pair in [[RIDE,ride],[ENVIRONMENT,ambience]]:
		var bus := AudioServer.get_bus_index(pair[0])
		if bus >= 0:
			AudioServer.set_bus_mute(bus,muted or float(pair[1]) <= 0.0)
			AudioServer.set_bus_volume_db(bus,linear_to_db(maxf(float(pair[1]),0.0001)))

# Keep only monotonic markers, never duplicate the whole route and split history.
func _remember(frame: Dictionary) -> void:
	for key in ["attempt","tick","jumps","cp","done"]:
		previous[key] = frame.get(key,0)
	stale = 0.0

func _events(frame: Dictionary, active: bool) -> bool:
	if not active or frame.is_empty():
		if not previous.is_empty():
			for player in cues.values():
				player.stop()
		previous.clear()
		stale = 0.0
		return false
	var attempt := int(frame.get("attempt",0))
	var tick := int(frame.get("tick",0))
	if previous.is_empty():
		_remember(frame)
		return true
	var old_attempt := int(previous.get("attempt",0))
	var old_tick := int(previous.get("tick",0))
	if attempt < old_attempt or (attempt == old_attempt and tick <= old_tick):
		return false
	if attempt != old_attempt:
		if String(frame.get("reason","")) in ["fall","timber","gap"]:
			_cue(&"crash")
	elif stale < 0.55:
		var landed := int(frame.get("jumps",0)) > int(previous.get("jumps",0))
		if landed:
			_cue(&"landing")
			if int(frame.get("surface",0)) == 2:
				_cue(&"splash")
		if int(frame.get("cp",0)) > int(previous.get("cp",0)):
			_cue(&"checkpoint")
		if bool(frame.get("done",false)) and not bool(previous.get("done",false)):
			_cue(&"finish")
	_remember(frame)
	return true

func update_mix(frame: Dictionary, active: bool, focus: Vector3, dt: float) -> void:
	if not _events(frame,active):
		stale += dt
	var live: bool = active and not frame.is_empty() and stale < 0.45 and not frame.get("done",false)
	var speed := absf(float(frame.get("speed",0.0))) if live else 0.0
	var velocity := clampf(speed/8.0,0.0,1.0)
	var on_ground: bool = live and not bool(frame.get("air",false))
	var surface := clampi(int(frame.get("surface",0)),0,2)
	var rpm := absf(float(frame.get("rpm",0.0))) if live else 0.0
	var driving: bool = live and int(frame.get("active",-1)) >= 0 and rpm > 5.0
	# Distinguish rolling, drive engagement, coasting and brake friction.
	for i in ROAD.size():
		var id: StringName = ROAD[i]
		_gain(id,loops[id], velocity*(0.34 if i == 1 else 0.24) if on_ground and i == surface else 0.0,
			clampf(0.62+speed*0.085,0.65,1.8),dt)
	_gain(&"wind",loops[&"wind"],velocity*0.32,0.84+velocity*0.45,dt)
	_gain(&"chain",loops[&"chain"],clampf(rpm/80.0,0.0,1.0)*0.26 if driving else 0.0,clampf(rpm/55.0,0.65,1.7),dt)
	_gain(&"ratchet",loops[&"ratchet"],velocity*0.17 if live and not driving else 0.0,clampf(0.65+speed*0.10,0.65,1.9),dt)
	_gain(&"brake",loops[&"brake"],velocity*(0.12+int(frame.get("braking",0))*0.045) if on_ground and int(frame.get("braking",0))>0 else 0.0,0.82+velocity*0.4,dt)
	_gain(&"rain",loops[&"rain"],0.22 if forest and weather == 2 else 0.0,1.0,dt)
	if forest_source != null:
		_gain(&"forest",forest_source,0.24 if weather != 2 else 0.12,1.0,dt)
	if forest:
		river.global_position = Vector3(clampf(focus.x,-220,220),Terrain.WATER_Y,Terrain.RIVER_Z)
		_gain(&"river",river,0.36*clampf(1.0-absf(focus.z-Terrain.RIVER_Z)/75.0,0.0,1.0),1.0,dt)
		_gain(&"waterfall",waterfall,0.42*clampf(1.0-focus.distance_to(waterfall.global_position)/105.0,0.0,1.0),1.0,dt)

func _exit_tree() -> void:
	for player in loops.values() + cues.values():
		player.stop()
	if river != null:
		river.stop()
	if waterfall != null:
		waterfall.stop()
