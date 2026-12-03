extends SceneTree
## Headless unit tests for MineRules (destructible generator, radar jammer degradation, and blast radius).

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)


func _init() -> void:
	_test_generator_damage_and_destruction()
	_test_radar_jam_shrinks_range_and_adds_phantoms()
	_test_radio_glitch_and_generator_blast()
	if _fails == 0:
		print("ALL MINE RULE TESTS PASSED")
	quit(1 if _fails > 0 else 0)


func _test_generator_damage_and_destruction() -> void:
	var gen := MineRules.make_generator()
	_check(is_equal_approx(float(gen["hp"]), MineRules.GENERATOR_HP) and not bool(gen["destroyed"]), "generator initializes at full HP")
	_check(MineRules.jam_level(gen) > 0.9, "intact generator produces strong jam level")

	var tgt := MineRules.make_generator_target(gen, MineRules.GENERATOR_XZ.x * Vector3.RIGHT + MineRules.GENERATOR_XZ.y * Vector3.BACK)
	_check(String(tgt["id"]) == MineRules.GENERATOR_ID and String(tgt["phase"]) == WormRules.PHASE_VULNERABLE, "generator target is lockable and always vulnerable")

	# Apply partial hit -> still jamming at reduced strength.
	var hit1 := WormRules.damage_worm(tgt, 70.0, true)
	gen = MineRules.sync_generator_from_target(gen, hit1)
	_check(is_equal_approx(float(gen["hp"]), 110.0) and not bool(gen["just_destroyed"]), "partial turret damage lowers generator HP")
	_check(MineRules.jam_level(gen) >= 0.55, "damaged generator keeps jamming until destroyed")

	# Finish generator -> clears jammer cleanly.
	var hit2 := WormRules.damage_worm(MineRules.make_generator_target(gen, Vector3.ZERO), 150.0, true)
	gen = MineRules.sync_generator_from_target(gen, hit2)
	_check(bool(gen["destroyed"]) and bool(gen["just_destroyed"]) and is_equal_approx(float(gen["hp"]), 0.0), "lethal hit destroys generator once")
	_check(is_equal_approx(MineRules.jam_level(gen), 0.0), "destroying generator zeroes radar jam level")


func _test_radar_jam_shrinks_range_and_adds_phantoms() -> void:
	var near_ping := {"id": "w_near", "angle_deg": 0.0, "distance": 16.0, "strength": 0.7, "phase": WormRules.PHASE_APPROACH}
	var far_ping := {"id": "w_far", "angle_deg": 45.0, "distance": 46.0, "strength": 0.25, "phase": WormRules.PHASE_DORMANT}
	var pings := [near_ping, far_ping]

	var clear := MineRules.apply_radar_jam(pings, 0.0, 1.0)
	_check(clear.size() == 2, "zero jam preserves all radar pings untouched")

	var jammed := MineRules.apply_radar_jam(pings, 1.0, 1.5)
	_check(MineRules.active_radar_range(1.0) < 30.0, "max jam shrinks radar range below 30m")
	var has_far := false
	var has_near := false
	var phantom_count := 0
	for item in jammed:
		var p := item as Dictionary
		if bool(p.get("phantom", false)):
			phantom_count += 1
		elif String(p.get("id", "")) == "w_far":
			has_far = true
		elif String(p.get("id", "")) == "w_near":
			has_near = true
	_check(has_near and not has_far, "jam drops far worms beyond degraded radar radius")
	_check(phantom_count >= 1, "active jammer injects phantom contacts")


func _test_radio_glitch_and_generator_blast() -> void:
	var clean := MineRules.glitch_speaker_title("РОНДА · PSS", 0.0, 1.0)
	_check(clean == "РОНДА · PSS", "no glitch tag when jammer offline")
	var dirty := MineRules.glitch_speaker_title("РОНДА · PSS", 0.9, 1.0)
	_check(dirty.contains("ПОМЕХИ") or dirty.contains("ГЛУШИЛКА"), "active jam adds interference tag to radio speaker header")

	_check(MineRules.blast_damage_from_generator(Vector3.ZERO, Vector3(8.0, 0.0, 0.0)) > 0.0, "generator explosion hurts nearby buggy")
	_check(is_equal_approx(MineRules.blast_damage_from_generator(Vector3.ZERO, Vector3(45.0, 0.0, 0.0)), 0.0), "buggy beyond blast radius takes zero explosion damage")
