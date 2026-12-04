class_name RelayRules
extends RefCounted
## Pure rules for hosting through the UDP relay (tools/relay/desert_relay.py): control frames,
## "key@host[:port]" parsing and the address friends should type. Integers are big-endian.

const DEFAULT_CONTROL_PORT := 24681
## Where the host's ENet server listens (loopback only) when traffic arrives through the relay.
const LOCAL_SERVER_PORT := 24690
const KEEPALIVE_SEC := 1.0
const ACK_TIMEOUT_SEC := 5.0
const LINK_LOST_SEC := 6.0

const T_REGISTER := 0x52  # "R"
const T_ACK := 0x41  # "A"
const T_ERROR := 0x45  # "E"
const T_DATA := 0x44  # "D"
const T_CLOSE := 0x43  # "C"


static func encode_register(nonce: int, key: String) -> PackedByteArray:
	var out := PackedByteArray([T_REGISTER])
	out.append_array(_u32(nonce))
	out.append_array(key.to_utf8_buffer())
	return out


static func encode_data(client_id: int, payload: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray([T_DATA])
	out.append_array(_u32(client_id))
	out.append_array(payload)
	return out


## Decodes a relay -> host frame into {"type": "ack"|"error"|"data"|"close"|"junk", ...}.
static func decode_frame(frame: PackedByteArray) -> Dictionary:
	if frame.is_empty():
		return {"type": "junk"}
	var kind := frame[0]
	if kind == T_ACK and frame.size() >= 3:
		return {"type": "ack", "game_port": (frame[1] << 8) | frame[2]}
	if kind == T_ERROR:
		return {"type": "error", "text": frame.slice(1).get_string_from_utf8()}
	if (kind == T_DATA or kind == T_CLOSE) and frame.size() >= 5:
		var cid := _read_u32(frame, 1)
		if kind == T_CLOSE:
			return {"type": "close", "id": cid}
		return {"type": "data", "id": cid, "payload": frame.slice(5)}
	return {"type": "junk"}


## Parses the host's relay field "key@host[:control_port]". Empty text means "no relay".
static func parse_spec(text: String) -> Dictionary:
	var s := text.strip_edges()
	if s.is_empty():
		return {"ok": true, "enabled": false}
	var at := s.rfind("@")
	if at <= 0 or at == s.length() - 1:
		return {"ok": false, "enabled": true, "error": "Relay: нужен формат ключ@адрес (например hunt42@203.0.113.5)"}
	var key := s.substr(0, at)
	var addr := s.substr(at + 1)
	var host := addr
	var port := DEFAULT_CONTROL_PORT
	if addr.begins_with("["):
		var close := addr.find("]")
		if close < 0:
			return {"ok": false, "enabled": true, "error": "Relay: незакрытая скобка в IPv6-адресе"}
		host = addr.substr(1, close - 1)
		var rest := addr.substr(close + 1)
		if rest.begins_with(":"):
			port = _parse_port(rest.substr(1))
	elif addr.count(":") == 1:
		host = addr.get_slice(":", 0)
		port = _parse_port(addr.get_slice(":", 1))
	if host.is_empty() or port <= 0:
		return {"ok": false, "enabled": true, "error": "Relay: неверный адрес или порт"}
	return {"ok": true, "enabled": true, "key": key, "host": host, "control_port": port}


## What the host tells friends to type into "Адрес хоста".
static func friends_address(relay_host: String, game_port: int) -> String:
	if relay_host.contains(":"):
		return "[%s]:%d" % [relay_host, game_port]
	return "%s:%d" % [relay_host, game_port]


static func _u32(v: int) -> PackedByteArray:
	var x := v & 0xFFFFFFFF
	return PackedByteArray([(x >> 24) & 0xFF, (x >> 16) & 0xFF, (x >> 8) & 0xFF, x & 0xFF])


static func _read_u32(b: PackedByteArray, at: int) -> int:
	return (b[at] << 24) | (b[at + 1] << 16) | (b[at + 2] << 8) | b[at + 3]


static func _parse_port(text: String) -> int:
	var t := text.strip_edges()
	if not t.is_valid_int():
		return -1
	var p := t.to_int()
	return p if p >= 1 and p <= 65535 else -1
