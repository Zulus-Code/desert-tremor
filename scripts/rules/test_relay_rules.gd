extends SceneTree
## Headless unit tests for RelayRules (host side of tools/relay/desert_relay.py).

var _failures := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		push_error("FAIL: " + msg)
		_failures += 1


func _initialize() -> void:
	_test_register_frame_matches_relay_wire_format()
	_test_data_frame_roundtrip()
	_test_decode_ack_error_close()
	_test_decode_rejects_junk()
	_test_spec_parsing()
	_test_friends_address()

	if _failures == 0:
		print("ALL RELAY RULE TESTS PASSED")
		quit(0)
	else:
		print("TESTS FAILED: ", _failures)
		quit(1)


func _test_register_frame_matches_relay_wire_format() -> void:
	# Same bytes as desert_relay.encode_register(0x01020304, "ключ") in Python.
	var frame := RelayRules.encode_register(0x01020304, "ключ")
	var expected := PackedByteArray([0x52, 0x01, 0x02, 0x03, 0x04])
	expected.append_array("ключ".to_utf8_buffer())
	_check(frame == expected, "register frame: 'R' + big-endian nonce + utf-8 key")
	var big := RelayRules.encode_register(0xFFFFFFFF, "")
	_check(big == PackedByteArray([0x52, 0xFF, 0xFF, 0xFF, 0xFF]), "nonce is masked to 32 bits")


func _test_data_frame_roundtrip() -> void:
	var payload := PackedByteArray([9, 8, 7, 0, 255])
	var frame := RelayRules.encode_data(0xA1B2C3D4, payload)
	_check(frame.slice(0, 5) == PackedByteArray([0x44, 0xA1, 0xB2, 0xC3, 0xD4]), "data header is 'D' + big-endian id")
	var msg := RelayRules.decode_frame(frame)
	_check(String(msg["type"]) == "data", "relay data frame decodes as data")
	_check(int(msg["id"]) == 0xA1B2C3D4, "client id survives (got %d)" % int(msg["id"]))
	_check((msg["payload"] as PackedByteArray) == payload, "payload survives byte for byte")
	var empty := RelayRules.decode_frame(RelayRules.encode_data(5, PackedByteArray()))
	_check(String(empty["type"]) == "data" and (empty["payload"] as PackedByteArray).is_empty(), "empty payload is still data")


func _test_decode_ack_error_close() -> void:
	var ack := RelayRules.decode_frame(PackedByteArray([0x41, 0x60, 0x18]))
	_check(String(ack["type"]) == "ack" and int(ack["game_port"]) == 24600, "ack carries the friends' game port")
	var err_frame := PackedByteArray([0x45])
	err_frame.append_array("неверный ключ relay".to_utf8_buffer())
	var err := RelayRules.decode_frame(err_frame)
	_check(String(err["type"]) == "error" and String(err["text"]) == "неверный ключ relay", "error text is utf-8")
	var close := RelayRules.decode_frame(PackedByteArray([0x43, 0, 0, 0, 42]))
	_check(String(close["type"]) == "close" and int(close["id"]) == 42, "close names the idle client")


func _test_decode_rejects_junk() -> void:
	_check(String(RelayRules.decode_frame(PackedByteArray())["type"]) == "junk", "empty frame is junk")
	_check(String(RelayRules.decode_frame(PackedByteArray([0x41, 1]))["type"]) == "junk", "short ack is junk")
	_check(String(RelayRules.decode_frame(PackedByteArray([0x44, 1, 2]))["type"]) == "junk", "short data is junk")
	_check(String(RelayRules.decode_frame(PackedByteArray([0x5A, 0, 0, 0, 1]))["type"]) == "junk", "unknown type is junk")


func _test_spec_parsing() -> void:
	var off := RelayRules.parse_spec("   ")
	_check(bool(off["ok"]) and not bool(off["enabled"]), "empty field hosts directly")
	var basic := RelayRules.parse_spec("hunt42@203.0.113.5")
	_check(bool(basic["ok"]) and bool(basic["enabled"]), "key@ip enables the relay")
	_check(String(basic["key"]) == "hunt42" and String(basic["host"]) == "203.0.113.5", "key and host split")
	_check(int(basic["control_port"]) == RelayRules.DEFAULT_CONTROL_PORT, "default control port")
	var ported := RelayRules.parse_spec("a@b@relay.example.net:9001")
	_check(String(ported["key"]) == "a@b" and String(ported["host"]) == "relay.example.net", "key may contain @, the last one splits")
	_check(int(ported["control_port"]) == 9001, "explicit control port")
	var v6 := RelayRules.parse_spec("k@[2001:db8::1]:9002")
	_check(bool(v6["ok"]) and String(v6["host"]) == "2001:db8::1" and int(v6["control_port"]) == 9002, "bracketed IPv6")
	for bad: String in ["203.0.113.5", "@203.0.113.5", "key@", "k@host:abc", "k@host:0", "k@[::1"]:
		var res := RelayRules.parse_spec(bad)
		_check(not bool(res["ok"]) and not String(res.get("error", "")).is_empty(), "'%s' is rejected with a reason" % bad)


func _test_friends_address() -> void:
	_check(RelayRules.friends_address("203.0.113.5", 24680) == "203.0.113.5:24680", "IPv4 friends address")
	_check(RelayRules.friends_address("2001:db8::1", 24680) == "[2001:db8::1]:24680", "IPv6 friends address is bracketed")
	var parsed := CoopRules.parse_address(RelayRules.friends_address("2001:db8::1", 24680))
	_check(bool(parsed["ok"]) and String(parsed["host"]) == "2001:db8::1", "the join field understands what the host shows")
