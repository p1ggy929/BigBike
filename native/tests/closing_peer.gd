extends SceneTree
## Exercise the interval after a WebSocket starts closing and before the next peer poll.
const Room = preload("res://session.gd")

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var host := Room.new()
	host.dedicated = true
	root.add_child(host)
	var socket := WebSocketMultiplayerPeer.new()
	var probe := TCPServer.new()
	if probe.listen(0,"127.0.0.1") != OK:
		quit(2)
		return
	var port := probe.get_local_port()
	probe.stop()
	if socket.create_server(port,"127.0.0.1") != OK:
		quit(2)
		return
	host.multiplayer.multiplayer_peer = socket
	host.server = true
	var clients: Array[WebSocketMultiplayerPeer] = []
	for i in 2:
		var peer := WebSocketMultiplayerPeer.new()
		if peer.create_client("ws://127.0.0.1:%d" % port) != OK:
			quit(2)
			return
		clients.append(peer)
	var deadline := Time.get_ticks_msec()+3000
	while host.multiplayer.get_peers().size() < 2 and Time.get_ticks_msec() < deadline:
		for client in clients:
			client.poll()
		await process_frame
	var ids := host.multiplayer.get_peers()
	if ids.size() != 2:
		printerr("FAIL WebSocket handshake")
		quit(2)
		return
	host.connections.assign(ids)
	host._bind_peers()
	var ok := host._targets().size() == 2
	socket.get_peer(ids[0]).close()
	ok = ok and host._targets() == [ids[1]] and host.connections[0] == ids[0]
	socket.get_peer(ids[1]).close()
	ok = ok and host._targets().is_empty()
	# No packets should be sent to either closing connection.
	host.ride_sync.outbound.emit(&"_rows","closing",[])
	for client in clients:
		client.close()
	host.leave()
	if not ok:
		printerr("FAIL closing peer remained a send target")
	else:
		print("PASS closing WebSocket excluded before disconnect callback")
	quit(int(not ok))
