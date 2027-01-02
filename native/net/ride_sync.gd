extends Node
## One receiver across rooms and attempts. Only the host maintains a resend window.
signal outbound(method: StringName, key: String, payload: Variant)
const Directory = preload("res://net/private_rooms.gd")
const Receiver = preload("res://net/ride_receiver.gd")
const WINDOW := 256
const MAX_BYTES := 1000
const TOTALS := ["seq","tick","mm","valid","rescues","streak","best","retries","falls","splits","status"]
const MOTION_KEYS := [
	"position","compression","crouching","air","pitch","speed","heading","roll","steer","surface",
	"braking","radius","sliding","pending","relay","angle","rpm","spin","loads","points","leg",
	"active","valid","result","stamp","velocity","wheel_rate","down","count","last","ack","attempt",
	"tick",&"trail",&"meters",&"done",&"cp",&"gate",&"falls",&"jumps",&"reason",&"votes",&"wet_stop",&"experience"
]

var guest := 0
var first_peer := 0
var _recipient := 0
var receiver := Receiver.new()
var head := {}
var _opening := {}
var _recent := []
var _points := []

func _init() -> void:
	receiver.updated.connect(func(value: Dictionary): head = value)
	receiver.missing.connect(_request_missing)

func _ready() -> void:
	outbound.connect(_send)

# Only dictionary keys change. Keep all Variant types, including packed arrays.
static func encode_motion(frame: Dictionary) -> Dictionary:
	var wire := {}
	for key in frame:
		var index := MOTION_KEYS.find(key)
		if index < 0 or typeof(key) != typeof(MOTION_KEYS[index]):
			wire[key] = frame[key]
		else:
			wire[index] = frame[key]
	return wire

static func decode_motion(wire: Dictionary) -> Dictionary:
	var frame := {}
	for key in wire:
		if key is int and key >= 0 and key < MOTION_KEYS.size():
			frame[MOTION_KEYS[key]] = wire[key]
		else:
			frame[key] = wire[key]
	return frame

func _send(method: StringName, key: String, payload: Variant) -> void:
	for id in [first_peer,guest]:
		if id and (not _recipient or id == _recipient) and Directory.can_send(multiplayer,id):
			rpc_id(id, method, key, payload)

func _send_head(mode: String, value: Dictionary) -> void:
	if not guest and not first_peer:
		return
	var totals := []
	for key in TOTALS:
		totals.append(value[key])
	var wire := {"run_id":value.run_id, "totals":totals}
	if mode == "open":
		wire.meta = value.meta
		wire.start = value.start
	if var_to_bytes([mode, wire]).size() > MAX_BYTES:
		push_error("Oversized ride summary")
		return
	outbound.emit(&"_head", mode, wire)

func _batches(method: StringName, id: String, items: Array) -> void:
	if not guest and not first_peer:
		return
	var batch := []
	for item in items:
		if var_to_bytes([id, batch + [item]]).size() > MAX_BYTES:
			if not batch.is_empty():
				outbound.emit(method, id, batch)
				batch = []
			if var_to_bytes([id, [item]]).size() > MAX_BYTES:
				push_error("Oversized ride item")
				continue
		batch.append(item)
	if not batch.is_empty():
		outbound.emit(method, id, batch)

# A 6-tick event flush must never restart the independent 12-tick sample clock.
func sample(point: Dictionary) -> void:
	if head.get("status") != "active":
		return
	_trace(head.run_id, [point])
	_points.append(point)
	if _points.size() == 2:
		_batches(&"_trace", head.run_id, _points)
		_points.clear()

func publish(summary: Dictionary, rows: Array, points: Array) -> void:
	var id: String = summary.run_id
	if id.is_empty():
		return
	if not rows.is_empty() and rows.front().kind == "start":
		var opening := summary.duplicate(true)
		opening.start = rows.front()
		if not receiver.open_run(opening,false):
			return
		_opening = opening
		_recent = [opening.start]
		_points.clear()
		_send_head("open", opening)
		return
	if id != head.get("run_id") or head.status != "active":
		return
	if not rows.is_empty():
		_recent.append_array(rows)
		if _recent.size() > WINDOW:
			_recent = _recent.slice(-WINDOW)
		receiver.push_batch(rows)
		_batches(&"_rows", id, rows)
	for point in points:
		sample(point)
	if summary.status != "active":
		_batches(&"_trace", id, _points)
		_points.clear()
		receiver.reconcile(summary)
		_send_head("close", summary)
	else:
		receiver.update(summary)
		_send_head("update", summary)

func clear_sender() -> void:
	_opening = {}
	_recent.clear()
	_points.clear()

func reopen() -> void:
	# A disconnect can race the first reliable start. Replaying the same opening
	# is idempotent and lets the guest validate its cursor before requesting rows.
	if not _opening.is_empty() and _opening.run_id == head.get("run_id"):
		_send_head("open", _opening)

func resume() -> void:
	if head.get("status") == "active":
		_request_missing(head.run_id, receiver.push_batch([]))

func _request_missing(id: String, after: int) -> void:
	if is_inside_tree() and not multiplayer.is_server() and Directory.can_send(multiplayer,1):
		_request_since.rpc_id(1, id, after)

@rpc("any_peer","call_remote","reliable")
func _request_since(run_id: String, after_seq: int) -> void:
	resend(multiplayer.get_remote_sender_id(), run_id, after_seq)

func resend(sender: int, id: String, after: int) -> void:
	if not sender or sender not in [guest,first_peer] or id != head.get("run_id") or _recent.is_empty():
		return
	if after > head.seq or (after < 0 and after != Receiver.FULL_REPAIR):
		return
	_recipient = sender
	if head.status != "active":
		_send_head("close", head)
	elif after == Receiver.FULL_REPAIR or after < _recent.front().seq - 1:
		_send_head("repair", head)
	else:
		_batches(&"_rows", id, _recent.slice(after + 1 - _recent.front().seq))
		_send_head("resume", head)
	_recipient = 0

@rpc("authority","call_remote","reliable")
func _head(mode: String, wire: Dictionary) -> void:
	if not wire.get("totals") is Array or wire.totals.size() != TOTALS.size():
		return
	var id: Variant = wire.get("run_id")
	if mode != "open" and id != head.get("run_id"):
		return
	var value := {"run_id":id, "meta":wire.get("meta") if mode == "open" else head.get("meta")}
	for index in TOTALS.size():
		value[TOTALS[index]] = wire.totals[index]
	match mode:
		"open":
			value.start = wire.get("start")
			receiver.open_run(value,false)
		"resume": receiver.open_run(value,true)
		"update": receiver.update(value)
		"repair":
			if value.status == "active":
				receiver.reconcile(value)
		"close":
			if value.status != "active":
				receiver.reconcile(value)

@rpc("authority","call_remote","reliable")
func _rows(run_id: String, rows: Array) -> void:
	if run_id == head.get("run_id"):
		receiver.push_batch(rows)

@rpc("authority","call_remote","unreliable_ordered",4)
func _trace(run_id: String, points: Array) -> void:
	if run_id != head.get("run_id"):
		return
	var tagged := []
	for point in points:
		if point is Dictionary:
			var value: Dictionary = point.duplicate()
			value.run_id = run_id
			tagged.append(value)
	receiver.push_trace(tagged)
