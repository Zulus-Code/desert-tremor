extends SceneTree
## Headless unit tests for CoopRules (networked co-op free hunt).

var _failures := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		push_error("FAIL: " + msg)
		_failures += 1


func _initialize() -> void:
	_test_worm_count_scales_with_lobby()
	_test_target_prefers_loudest()
	_test_target_sticks_during_strike()
	_test_target_fallbacks()
	_test_bite_splash()
	_test_spawn_points()
	_test_lobby_slots()
	_test_player_life_cycle()
	_test_worm_packing_roundtrip()
	_test_address_parsing()
	_test_name_sanitizing()
	_test_coop_compass_markers()

	if _failures == 0:
		print("ALL COOP RULE TESTS PASSED")
		quit(0)
	else:
		print("TESTS FAILED: ", _failures)
		quit(1)


func _hunter(peer: int, pos: Vector3, noise: float, alive: bool = true) -> Dictionary:
	return {"peer": peer, "pos": pos, "noise_radius": noise, "alive": alive}


func _test_worm_count_scales_with_lobby() -> void:
	_check(CoopRules.desired_worm_count(1) == 3, "solo host hunts 3 worms")
	_check(CoopRules.desired_worm_count(2) == 4, "two hunters get 4 worms")
	_check(CoopRules.desired_worm_count(4) == CoopRules.MAX_WORM_SLOTS, "full lobby fills every worm slot")
	_check(CoopRules.desired_worm_count(99) == CoopRules.MAX_WORM_SLOTS, "worm count never exceeds the visual pool")


func _test_target_prefers_loudest() -> void:
	var worm := {"pos": Vector3.ZERO, "phase": WormRules.PHASE_DORMANT}
	# Quiet hunter is closer, loud one further away but its noise reaches much further.
	var players := [
		_hunter(1, Vector3(10.0, 0.0, 0.0), 12.0),
		_hunter(2, Vector3(30.0, 0.0, 0.0), 80.0),
	]
	_check(CoopRules.select_target(worm, players) == 1, "worm follows the loudest signal, not the nearest buggy")

	var silent := [
		_hunter(1, Vector3(10.0, 0.0, 0.0), 3.0),
		_hunter(2, Vector3(30.0, 0.0, 0.0), 3.0),
	]
	_check(CoopRules.select_target(worm, silent) == 0, "nobody audible: fall back to the nearest live hunter")


func _test_target_sticks_during_strike() -> void:
	var players := [
		_hunter(1, Vector3(5.0, 0.0, 0.0), 10.0),
		_hunter(2, Vector3(20.0, 0.0, 0.0), 90.0),
	]
	for phase: String in [WormRules.PHASE_ATTACK, WormRules.PHASE_VULNERABLE, WormRules.PHASE_RETREAT]:
		var worm := {"pos": Vector3.ZERO, "phase": phase, "target_peer": 1}
		_check(CoopRules.select_target(worm, players) == 0, "%s keeps the chosen victim" % phase)
	var approaching := {"pos": Vector3.ZERO, "phase": WormRules.PHASE_APPROACH, "target_peer": 1}
	_check(CoopRules.select_target(approaching, players) == 1, "approaching worm re-targets a louder hunter")

	var victim_dead := [
		_hunter(1, Vector3(5.0, 0.0, 0.0), 10.0, false),
		_hunter(2, Vector3(20.0, 0.0, 0.0), 90.0),
	]
	var striking := {"pos": Vector3.ZERO, "phase": WormRules.PHASE_ATTACK, "target_peer": 1}
	_check(CoopRules.select_target(striking, victim_dead) == 1, "a dead victim releases the sticky target")


func _test_target_fallbacks() -> void:
	var worm := {"pos": Vector3.ZERO, "phase": WormRules.PHASE_APPROACH, "target_peer": 2}
	var quiet := [
		_hunter(1, Vector3(8.0, 0.0, 0.0), 3.0),
		_hunter(2, Vector3(40.0, 0.0, 0.0), 3.0),
	]
	_check(CoopRules.select_target(worm, quiet) == 1, "quiet field keeps the previous target")
	var all_dead := [_hunter(1, Vector3.ZERO, 50.0, false)]
	_check(CoopRules.select_target(worm, all_dead) == -1, "no live hunters returns -1")
	_check(CoopRules.select_target(worm, []) == -1, "empty lobby returns -1")


func _test_bite_splash() -> void:
	var r := WormRules.ATTACK_RADIUS
	var players := [
		_hunter(1, Vector3(r - 1.0, 0.0, 0.0), 40.0),
		_hunter(2, Vector3(0.0, 0.0, r - 2.0), 40.0),
		_hunter(3, Vector3(r + 3.0, 0.0, 0.0), 40.0),
		_hunter(4, Vector3(1.0, 0.0, 0.0), 0.5),
		_hunter(5, Vector3(1.0, 0.0, 1.0), 40.0, false),
	]
	var victims := CoopRules.bite_victims(Vector3.ZERO, players)
	_check(victims.has(0) and victims.has(1), "both loud hunters inside the strike radius are bitten")
	_check(not victims.has(2), "hunter outside the strike radius escapes")
	_check(not victims.has(3), "a creeping hunter is too quiet to be bitten")
	_check(not victims.has(4), "dead hunters are not bitten again")


func _test_spawn_points() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var anchors: Array[Vector2] = [Vector2(0.0, 0.0), Vector2(30.0, 10.0)]
	for _i in 40:
		var res := CoopRules.pick_spawn_xz(rng, anchors)
		_check(bool(res["ok"]), "spawn found on open sand")
		var xz := res["xz"] as Vector2
		for a in anchors:
			_check(a.distance_to(xz) >= CoopRules.SPAWN_MIN_R - 0.001, "spawn keeps clear of every hunter")
		_check(absf(xz.x) <= CoopRules.SPAWN_BOUNDARY and absf(xz.y) <= CoopRules.SPAWN_BOUNDARY, "spawn stays inside the valley")

	var all_rock := func(_x: float, _z: float) -> bool: return true
	var blocked := CoopRules.pick_spawn_xz(rng, anchors, all_rock)
	_check(not bool(blocked["ok"]), "worms never spawn inside rock")
	var none: Array[Vector2] = []
	_check(not bool(CoopRules.pick_spawn_xz(rng, none)["ok"]), "no hunters, no spawn")


func _test_lobby_slots() -> void:
	_check(CoopRules.free_slot([]) == 0, "first slot goes to the host")
	_check(CoopRules.free_slot([0, 2]) == 1, "gaps left by a departed hunter are reused")
	_check(CoopRules.free_slot([0, 1, 2, 3]) == -1, "full lobby has no slot")
	var seen: Array[Vector2] = []
	for s in CoopRules.MAX_PLAYERS:
		var sp := CoopRules.spawn_point_for_slot(s)
		var xz := sp["xz"] as Vector2
		for other in seen:
			_check(other.distance_to(xz) >= 3.0, "slot %d spawn does not overlap another buggy" % s)
		seen.append(xz)
		_check(xz.distance_to(WorldRules.GARAGE_REPAIR_XZ) < 18.0, "slot %d spawns at the PSS garage" % s)
		_check(xz.x >= WorldRules.GARAGE_REPAIR_XZ.x, "slot %d lines up away from the garage building" % s)


func _test_player_life_cycle() -> void:
	var life := CoopRules.make_player_life()
	life = CoopRules.damage_player(life, 40.0)
	_check(is_equal_approx(float(life["hp"]), 60.0) and not bool(life["dead"]), "armour drops on a bite")
	life = CoopRules.damage_player(life, 80.0)
	_check(bool(life["dead"]) and bool(life["just_died"]), "lethal bite wrecks the buggy")
	_check(is_equal_approx(float(life["hp"]), 0.0), "armour clamps at zero")
	var again := CoopRules.damage_player(life, 25.0)
	_check(not bool(again["just_died"]), "a wreck cannot die twice")

	life = CoopRules.step_player_life(life, CoopRules.RESPAWN_SEC * 0.5)
	_check(bool(life["dead"]) and not bool(life["just_respawned"]), "still waiting half-way through respawn")
	life = CoopRules.step_player_life(life, CoopRules.RESPAWN_SEC)
	_check(not bool(life["dead"]) and bool(life["just_respawned"]), "respawns after the timer")
	_check(is_equal_approx(float(life["hp"]), CoopRules.PLAYER_MAX_HP), "respawn restores full armour")
	life = CoopRules.step_player_life(life, 0.1)
	_check(not bool(life["just_respawned"]), "respawn flag lasts one step")


func _test_worm_packing_roundtrip() -> void:
	var w := CoopRules.make_worm(12, Vector3(3.0, 1.0, -7.0))
	w["phase"] = WormRules.PHASE_VULNERABLE
	w["phase_timer"] = 1.25
	w["hp"] = 50.0
	w["target_pos"] = Vector3(1.0, 0.0, 2.0)
	w["target_peer"] = 99
	w["attack_seq"] = 4
	w["attack_kind"] = "bite"
	w["last_attack"] = {"hit": true}
	var packed := CoopRules.pack_worm(w)
	var back := CoopRules.unpack_worm(packed)
	_check(String(back["id"]) == CoopRules.worm_id(12) and String(back["label"]) == String(w["label"]), "id and label survive packing")
	_check((back["pos"] as Vector3).is_equal_approx(Vector3(3.0, 1.0, -7.0)), "position survives packing")
	_check(String(back["phase"]) == WormRules.PHASE_VULNERABLE, "phase survives packing")
	_check(is_equal_approx(float(back["phase_timer"]), 1.25) and is_equal_approx(float(back["hp"]), 50.0), "timer and hp survive")
	_check(int(back["target_peer"]) == 99 and int(back["attack_seq"]) == 4, "target and attack counter survive")
	_check(not back.has("last_attack"), "host-only attack details stay on the host")
	_check(bool(back["slot_active"]) and not bool(back["dead"]), "packed worm is an active live slot")

	var empty := CoopRules.empty_slot()
	_check(CoopRules.pack_worm(empty).is_empty(), "inactive slot packs to nothing")
	var unpacked_empty := CoopRules.unpack_worm([])
	_check(not bool(unpacked_empty["slot_active"]) and bool(unpacked_empty["dead"]), "empty packet is an inactive dead slot")

	var bytes := var_to_bytes([packed, packed, packed, packed, packed, packed])
	_check(bytes.size() < 1000, "six packed worms fit well inside one UDP packet (%d bytes)" % bytes.size())

	var hw := w.duplicate()
	hw["hunter"] = true
	hw["elite"] = true
	hw["target_peer"] = 7
	var h_back := CoopRules.unpack_worm(CoopRules.pack_worm(hw))
	_check(bool(h_back.get("hunter", false)) and bool(h_back.get("elite", false)), "hunter and elite tier flags survive worm packing")
	var far_loud := [
		_hunter(1, Vector3(8.0, 0.0, 0.0), 10.0),
		_hunter(7, Vector3(90.0, 0.0, 0.0), 75.0),
	]
	_check(CoopRules.select_target(hw, far_loud) == 1, "hunter worm chases loudest buggy across long range")


func _test_address_parsing() -> void:
	var plain := CoopRules.parse_address("100.64.0.7")
	_check(bool(plain["ok"]) and String(plain["host"]) == "100.64.0.7" and int(plain["port"]) == CoopRules.DEFAULT_PORT, "bare IP uses the default port")
	var with_port := CoopRules.parse_address("  game.example.net:7777 ")
	_check(bool(with_port["ok"]) and String(with_port["host"]) == "game.example.net" and int(with_port["port"]) == 7777, "host:port parses")
	var v6 := CoopRules.parse_address("[fd7a:115c::1]:9000")
	_check(bool(v6["ok"]) and String(v6["host"]) == "fd7a:115c::1" and int(v6["port"]) == 9000, "bracketed IPv6 with port parses")
	var empty := CoopRules.parse_address("")
	_check(bool(empty["ok"]) and String(empty["host"]) == "127.0.0.1", "empty address means this machine")
	_check(not bool(CoopRules.parse_address("host:abc")["ok"]), "non-numeric port is rejected")
	_check(not bool(CoopRules.parse_address("host:70000")["ok"]), "out-of-range port is rejected")
	_check(not bool(CoopRules.parse_address("[::1")["ok"]), "unterminated IPv6 bracket is rejected")


func _test_name_sanitizing() -> void:
	_check(CoopRules.sanitize_name("   ", "Охотник") == "Охотник", "blank name falls back")
	_check(CoopRules.sanitize_name(" Макс ", "x") == "Макс", "name is trimmed")
	_check(CoopRules.sanitize_name("x".repeat(40), "y").length() == CoopRules.NAME_MAX_LEN, "long names are cut")


func _test_coop_compass_markers() -> void:
	var mates := [
		{"id": "7", "name": "Петя", "world_xz": Vector2(0.0, -30.0), "dead": false},
		{"id": "9", "name": "Вася", "world_xz": Vector2(30.0, 0.0), "dead": true},
	]
	var markers := NavigationRules.build_coop_markers(Vector2.ZERO, Vector2(0.0, -1.0), mates, true, Vector2(0.0, -10.0))
	_check(markers.size() == 3, "worm plus two teammates on the compass")
	_check(String(markers[0]["kind"]) == NavigationRules.KIND_URGENT and int(markers[0]["priority"]) == 0, "nearest worm is the primary marker")
	_check(is_equal_approx(float(markers[1]["distance"]), 30.0), "teammate distance is measured")
	_check(int(markers[1]["edge"]) == 0, "teammate straight ahead sits on the compass strip")
	_check(String(markers[2]["label"]).contains("подбит"), "a wrecked teammate is labelled")
	var no_worm := NavigationRules.build_coop_markers(Vector2.ZERO, Vector2(0.0, -1.0), [], false, Vector2.ZERO)
	_check(no_worm.is_empty(), "no worms and no mates means an empty compass")
