extends HTTPRequest
## Directory and gameplay share the configured destination. Neither the room code nor the grant is written to logs.
signal resolved(info: Dictionary, error: String)
const ERRORS := {
	"EXPIRED":"房间码不存在或已过期",
	"INVALID":"请输入 8 位房间码",
	"FULL":"房间已满或保留原座位",
	"VERSION":"版本、赛道或配置不一致",
	"BUSY":"房间服务繁忙，请稍后重试"
}
const OFFLINE := "房间服务不可用，请检查网络、证书与服务"
var pending := false

func _ready() -> void:
	timeout = 8.0
	max_redirects = 0
	body_size_limit = 512
	request_completed.connect(_received)

# A closing socket can still occupy its seat until the disconnect callback.
# Only filter outbound packets. Seat cleanup and reservations belong to Session.
static func can_send(api: MultiplayerAPI, id: int) -> bool:
	if not api:
		return false
	var sockets := api.multiplayer_peer as WebSocketMultiplayerPeer
	if not sockets:
		return true
	if id not in api.get_peers():
		return false
	var peer := sockets.get_peer(id)
	return peer != null and peer.get_ready_state() == WebSocketPeer.STATE_OPEN

static func valid_code(value: String, size := 8) -> bool:
	return value.length() == size and value.is_valid_hex_number(false) and not value.begins_with("-") and not value.begins_with("+")

const LOCAL := "127.0.0.1"
const INVALID_CONFIG := "私房配置无效，请检查域名、端口与证书"
var destination := ""
var tls: TLSOptions
var expected_code := ""

static func valid_host(host: String) -> bool:
	# Only a bare ASCII DNS name, never a URL, credentials, port or IP literal.
	if host.is_empty() or host.length() > 253 or host.get_extension().is_valid_int():
		return false
	for label in host.split("."):
		if label.is_empty() or label.length() > 63 or label.begins_with("-") or label.ends_with("-"):
			return false
		for c in label:
			if c not in "abcdefghijklmnopqrstuvwxyz0123456789-":
				return false
	return host == "localhost" or "." in host

func lookup(code: String, protocol: int, build: String, config: String) -> void:
	var host := OS.get_environment("BB_ROOM_HOST").to_lower()
	var ca := OS.get_environment("BB_ROOM_CA")
	var raw_port := OS.get_environment("BB_DIRECTORY_PORT")
	var port := 27432 if raw_port.is_empty() else raw_port.to_int()
	if (not host.is_empty() and (ca.is_empty() or not valid_host(host))) \
			or port < 1024 or port > 65535 or (raw_port and str(port) != raw_port):
		resolved.emit({},INVALID_CONFIG)
		return
	destination = LOCAL if host in ["","localhost"] else host
	expected_code = code
	if not ca.is_empty():
		var cert := X509Certificate.new()
		if cert.load(ca) != OK:
			resolved.emit({},INVALID_CONFIG)
			return
		tls = TLSOptions.client(cert,"localhost" if host.is_empty() else host)
		set_tls_options(tls)
	var url := "%s://%s:%d/rooms" % ["https" if tls else "http",destination,port]
	var body := JSON.stringify({"action":"create" if code.is_empty() else "join",
		"code":code,"protocol":protocol,"build":build,"config":config})
	pending = true
	if request(url,["Content-Type: application/json"],HTTPClient.METHOD_POST,body) != OK:
		pending = false
		resolved.emit({},OFFLINE)

func _received(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if not pending:
		return
	pending = false
	var data := JSON.new()
	if result != RESULT_SUCCESS or status != 200 or data.parse(body.get_string_from_utf8()) != OK or not data.data is Dictionary:
		resolved.emit({},OFFLINE)
		return
	var info: Dictionary = data.data
	if info.has("error"):
		resolved.emit({},ERRORS.get(info.error,OFFLINE))
	elif not info.get("code") is String or not info.get("grant") is String \
			or (expected_code and info.code != expected_code) or not valid_code(info.code) or not valid_code(info.grant,32) \
			or not info.get("port") is float or info.port < 1024 or info.port > 65535 or info.port != floorf(info.port):
		resolved.emit({},OFFLINE)
	else:
		resolved.emit(info,"")
