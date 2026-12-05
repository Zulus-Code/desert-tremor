class_name NetSession
extends Node
## ENet lobby for co-op free hunt: host/join/leave, handshake with protocol check, lobby slots and names.
## Must sit at the same node path on every peer (Main/NetSession) so RPCs resolve.

signal session_started(is_host: bool, slot: int)
signal session_ended(reason: String)
signal peer_joined(peer_id: int, joined_name: String, slot: int)
signal peer_left(peer_id: int, left_name: String)
## Relay link news for the host: ok=false while the link is down.
signal relay_status(text: String, ok: bool)

var local_name := "Охотник"
## Address friends should type when hosting through the relay ("" when hosting directly).
var public_address := ""
var local_slot := -1
## peer_id -> {"name": String, "slot": int}
var roster: Dictionary = {}

const JOIN_TIMEOUT_SEC := 10.0

var _peer: ENetMultiplayerPeer
var _relay: RelayLink
var _joining := false
var _join_wait := 0.0


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _process(delta: float) -> void:
	if _relay != null:
		_relay.poll(delta)
	if not _joining:
		return
	_join_wait += delta
	if _join_wait >= JOIN_TIMEOUT_SEC:
		leave("Хост не ответил за %d с — проверьте адрес, порт и брандмауэр" % roundi(JOIN_TIMEOUT_SEC))


func is_active() -> bool:
	return _peer != null and local_slot >= 0


func is_host() -> bool:
	return _peer != null and multiplayer.is_server()


func is_connecting() -> bool:
	return _joining


func local_peer_id() -> int:
	return multiplayer.get_unique_id() if _peer != null else 1


## Opens the lobby. `relay_text` is "key@host[:port]" to host through tools/relay, or "" for a direct host.
func host(port: int, wanted_name: String, relay_text: String = "") -> String:
	leave("")
	var spec := RelayRules.parse_spec(relay_text)
	if not bool(spec["ok"]):
		return String(spec["error"])
	var use_relay := bool(spec["enabled"])
	local_name = CoopRules.sanitize_name(wanted_name, "Хост")
	_peer = ENetMultiplayerPeer.new()
	var listen_port := port
	if use_relay:
		# Friends arrive through the relay bridge only, so the real server hides on loopback.
		_peer.set_bind_ip("127.0.0.1")
		listen_port = RelayRules.LOCAL_SERVER_PORT
	# One spare ENet slot so a fifth hunter gets a readable "lobby full" instead of a silent timeout.
	var err := _peer.create_server(listen_port, CoopRules.MAX_PLAYERS)
	if err != OK:
		_peer = null
		return "Не удалось открыть порт %d (ошибка %d)" % [listen_port, err]
	if use_relay:
		_relay = RelayLink.new()
		_relay.linked.connect(_on_relay_linked)
		_relay.failed.connect(_on_relay_failed)
		_relay.lost.connect(_on_relay_lost)
		var relay_err := _relay.start(spec, listen_port)
		if not relay_err.is_empty():
			_relay = null
			_peer.close()
			_peer = null
			return relay_err
	multiplayer.multiplayer_peer = _peer
	local_slot = 0
	roster = {1: {"name": local_name, "slot": 0}}
	session_started.emit(true, local_slot)
	return ""


func join(address_text: String, wanted_name: String) -> String:
	leave("")
	var addr := CoopRules.parse_address(address_text)
	if not bool(addr["ok"]):
		return "Неверный адрес: %s" % address_text
	local_name = CoopRules.sanitize_name(wanted_name, "Охотник")
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(String(addr["host"]), int(addr["port"]))
	if err != OK:
		_peer = null
		return "Не удалось подключиться к %s:%d (ошибка %d)" % [addr["host"], addr["port"], err]
	multiplayer.multiplayer_peer = _peer
	_joining = true
	_join_wait = 0.0
	return ""


## Drops the connection. A non-empty reason is reported through session_ended.
func leave(reason: String) -> void:
	var was_live := _peer != null
	if _relay != null:
		_relay.stop()
		_relay = null
	public_address = ""
	if _peer != null:
		_peer.close()
	_peer = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_joining = false
	local_slot = -1
	roster.clear()
	if was_live and not reason.is_empty():
		session_ended.emit(reason)


func player_name(peer_id: int) -> String:
	return String((roster.get(peer_id, {}) as Dictionary).get("name", "Охотник %d" % peer_id))


func player_slot(peer_id: int) -> int:
	return int((roster.get(peer_id, {}) as Dictionary).get("slot", -1))


func _on_relay_linked(address_for_friends: String) -> void:
	public_address = address_for_friends
	relay_status.emit("Relay на связи — друзьям адрес %s" % address_for_friends, true)


func _on_relay_failed(reason: String) -> void:
	leave(reason)


func _on_relay_lost() -> void:
	relay_status.emit("Связь с relay пропала — пробую восстановить…", false)


func _on_peer_connected(_peer_id: int) -> void:
	# Handshake starts from the client side once it reaches the server.
	pass


func _on_peer_disconnected(peer_id: int) -> void:
	if roster.has(peer_id):
		var nm := player_name(peer_id)
		roster.erase(peer_id)
		peer_left.emit(peer_id, nm)
		if is_host():
			_rpc_roster.rpc(roster)


func _on_connected_to_server() -> void:
	_rpc_hello.rpc_id(1, CoopRules.PROTOCOL_VERSION, local_name)


func _on_connection_failed() -> void:
	leave("Сервер не отвечает — проверьте адрес, порт и брандмауэр")


func _on_server_disconnected() -> void:
	leave("Хост закрыл игру или связь потеряна")


@rpc("any_peer", "call_remote", "reliable")
func _rpc_hello(protocol: int, raw_name: String) -> void:
	if not is_host():
		return
	var sender := multiplayer.get_remote_sender_id()
	if protocol != CoopRules.PROTOCOL_VERSION:
		_rpc_rejected.rpc_id(sender, "Разные версии игры (у хоста протокол %d)" % CoopRules.PROTOCOL_VERSION)
		_kick_later(sender)
		return
	var taken: Array = []
	for pid: int in roster:
		taken.append(int((roster[pid] as Dictionary)["slot"]))
	var slot := CoopRules.free_slot(taken)
	if slot < 0:
		_rpc_rejected.rpc_id(sender, "Лобби заполнено (%d/%d)" % [CoopRules.MAX_PLAYERS, CoopRules.MAX_PLAYERS])
		_kick_later(sender)
		return
	var nm := CoopRules.sanitize_name(raw_name, "Охотник %d" % (slot + 1))
	roster[sender] = {"name": nm, "slot": slot}
	_rpc_welcome.rpc_id(sender, slot)
	_rpc_roster.rpc(roster)
	peer_joined.emit(sender, nm, slot)


@rpc("authority", "call_remote", "reliable")
func _rpc_welcome(slot: int) -> void:
	_joining = false
	local_slot = slot
	session_started.emit(false, slot)


@rpc("authority", "call_remote", "reliable")
func _rpc_rejected(reason: String) -> void:
	_joining = false
	leave(reason)


@rpc("authority", "call_remote", "reliable")
func _rpc_roster(new_roster: Dictionary) -> void:
	var before := roster.duplicate()
	roster = new_roster
	for pid: int in roster:
		if not before.has(pid) and pid != local_peer_id():
			peer_joined.emit(pid, player_name(pid), player_slot(pid))
	for pid: int in before:
		if not roster.has(pid):
			peer_left.emit(pid, String((before[pid] as Dictionary).get("name", "Охотник")))


func _kick_later(peer_id: int) -> void:
	# Give the reliable rejection a moment to leave before the socket drops.
	await get_tree().create_timer(0.5).timeout
	if _peer != null:
		_peer.disconnect_peer(peer_id)
