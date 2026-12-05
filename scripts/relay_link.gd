class_name RelayLink
extends RefCounted
## Host side of the UDP relay: keeps an outbound link to the relay's control port and bridges each
## relayed friend to the local ENet server through its own loopback socket, so ENet sees normal peers.

signal linked(address_for_friends: String)
signal failed(reason: String)
signal lost

var friends_address := ""

var _ctrl: PacketPeerUDP
var _relay_host := ""
var _control_port := RelayRules.DEFAULT_CONTROL_PORT
var _key := ""
var _local_port := 0
var _nonce := 0
var _keepalive_t := 0.0
var _since_ack := 0.0
var _elapsed := 0.0
var _is_ready := false
var _is_lost := false
## client_id -> PacketPeerUDP connected to 127.0.0.1:_local_port
var _bridges: Dictionary = {}


## Opens the control link. Returns "" or a readable error.
func start(spec: Dictionary, local_port: int) -> String:
	stop()
	_relay_host = String(spec["host"])
	_key = String(spec["key"])
	_control_port = int(spec["control_port"])
	_local_port = local_port
	var ip := _relay_host
	if not ip.is_valid_ip_address():
		ip = IP.resolve_hostname(_relay_host)
		if ip.is_empty():
			return "Relay: не удалось найти адрес %s" % _relay_host
	_ctrl = PacketPeerUDP.new()
	var err := _ctrl.connect_to_host(ip, _control_port)
	if err != OK:
		_ctrl = null
		return "Relay: не удалось открыть сокет (ошибка %d)" % err
	_nonce = randi() & 0x7FFFFFFF
	_keepalive_t = 0.0
	_elapsed = 0.0
	_since_ack = 0.0
	_is_ready = false
	_is_lost = false
	friends_address = ""
	return ""


func stop() -> void:
	for cid: int in _bridges:
		(_bridges[cid] as PacketPeerUDP).close()
	_bridges.clear()
	if _ctrl != null:
		_ctrl.close()
	_ctrl = null


func is_running() -> bool:
	return _ctrl != null


## Moves every pending datagram both ways and keeps the registration alive.
func poll(dt: float) -> void:
	if _ctrl == null:
		return
	_elapsed += dt
	_since_ack += dt
	_keepalive_t -= dt
	if _keepalive_t <= 0.0:
		_keepalive_t = RelayRules.KEEPALIVE_SEC
		_ctrl.put_packet(RelayRules.encode_register(_nonce, _key))

	while _ctrl != null and _ctrl.get_available_packet_count() > 0:
		_handle_frame(RelayRules.decode_frame(_ctrl.get_packet()))
	if _ctrl == null:
		return

	for cid: int in _bridges:
		var sock := _bridges[cid] as PacketPeerUDP
		while sock.get_available_packet_count() > 0:
			_ctrl.put_packet(RelayRules.encode_data(cid, sock.get_packet()))

	if not _is_ready and _elapsed >= RelayRules.ACK_TIMEOUT_SEC:
		var reason := "Relay %s не отвечает — проверьте адрес, что сервер запущен и UDP %d открыт" % [
			_relay_host, _control_port
		]
		stop()
		failed.emit(reason)
	elif _is_ready and not _is_lost and _since_ack >= RelayRules.LINK_LOST_SEC:
		_is_lost = true
		lost.emit()


func _handle_frame(msg: Dictionary) -> void:
	match String(msg["type"]):
		"ack":
			_since_ack = 0.0
			if not _is_ready or _is_lost:
				_is_ready = true
				_is_lost = false
				friends_address = RelayRules.friends_address(_relay_host, int(msg["game_port"]))
				linked.emit(friends_address)
		"error":
			var reason := "Relay отказал: %s" % String(msg["text"])
			stop()
			failed.emit(reason)
		"data":
			var cid := int(msg["id"])
			var sock := _bridges.get(cid) as PacketPeerUDP
			if sock == null:
				sock = PacketPeerUDP.new()
				if sock.connect_to_host("127.0.0.1", _local_port) != OK:
					return
				_bridges[cid] = sock
			sock.put_packet(msg["payload"] as PackedByteArray)
		"close":
			var cid := int(msg["id"])
			if _bridges.has(cid):
				(_bridges[cid] as PacketPeerUDP).close()
				_bridges.erase(cid)
