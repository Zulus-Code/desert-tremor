extends SceneTree
## Headless unit tests for BossRules (guard waves, Blind Burrower silent-vs-noisy stealth & decoy hunting, outro flyover).

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)


func _init() -> void:
	_test_guard_wave_progression()
	_test_blind_burrower_stealth_and_decoy_priority()
	_test_outro_camera_keyframes()
	_test_cleanup_stragglers_clear_sand()
	if _fails == 0:
		print("ALL BOSS RULE TESTS PASSED")
	quit(1 if _fails > 0 else 0)


func _test_guard_wave_progression() -> void:
	var gs := BossRules.make_guard_state()
	var w1 := BossRules.step_guard_waves(gs, 0, 0.0)
	_check(int(w1["spawn"]) == BossRules.GUARD_WAVE_SIZES[0] and not bool(w1["done"]), "initial guard step spawns wave 1")

	# Clearing wave 1 -> delay -> spawns wave 2, clearing wave 2 -> wave 3, clearing wave 3 -> marks done for boss entry.
	BossRules.step_guard_waves(gs, 0, 0.016)
	var w2 := BossRules.step_guard_waves(gs, 0, BossRules.GUARD_WAVE_DELAY_SEC + 0.05)
	_check(int(w2["spawn"]) == BossRules.GUARD_WAVE_SIZES[1] and int(w2["wave_index"]) == 1, "wave 2 spawns after guard delay")

	BossRules.step_guard_waves(gs, 0, 0.016)
	var w3 := BossRules.step_guard_waves(gs, 0, BossRules.GUARD_WAVE_DELAY_SEC + 0.05)
	_check(int(w3["spawn"]) == BossRules.GUARD_WAVE_SIZES[2] and int(w3["wave_index"]) == 2, "wave 3 spawns cleanly")

	var done := BossRules.step_guard_waves(gs, 0, 0.016)
	_check(bool(done["done"]), "clearing final guard wave triggers Matriarch Boss entrance")


func _test_blind_burrower_stealth_and_decoy_priority() -> void:
	var boss := BossRules.make_boss(Vector3(0.0, 0.0, 0.0))
	_check(is_equal_approx(float(boss["hp"]), BossRules.BOSS_HP) and boss["variant"] == WormRules.VARIANT_BOSS, "boss initializes at 450 HP")

	# 1. Stationary / ultra-quiet player nearby (10m away, noise 3.0 <= threshold 3.5) is NOT heard by Blind Burrower.
	var quiet := {"pos": Vector3(0.0, 0.0, 10.0), "speed": 0.0, "boosting": false}
	var silent_step := BossRules.step_boss_worm(boss, quiet, 0.25)
	_check(silent_step["phase"] == WormRules.PHASE_DORMANT and String(silent_step["alert_state"]) == "listening", "stopped buggy stays undetected by Blind Burrower")

	# 2. High-speed / boosting buggy far away (55m) IS heard due to 1.45x listen multiplier!
	var loud := {"pos": Vector3(0.0, 0.0, 55.0), "speed": 20.0, "boosting": true}
	var loud_step := BossRules.step_boss_worm(boss, loud, 0.25)
	_check(loud_step["phase"] == WormRules.PHASE_APPROACH and String(loud_step["alert_state"]) == "hunting_noise", "noisy throttle/boost pulls Blind Burrower from afar")

	# 3. Dropped decoy draws Blind Burrower while player freezes quietly -> opens extended 3.0s vulnerable mouth window!
	var decoys: Array[Dictionary] = [WormRules.make_decoy("bd0", Vector3(12.0, 0.0, 0.0))]
	var decoy_boss := BossRules.make_boss(Vector3(16.0, 0.0, 0.0))
	var d_step := BossRules.step_boss_worm(decoy_boss, quiet, 0.1, Callable(), decoys)
	_check(bool(d_step.get("targeting_decoy", false)) and String(d_step["alert_state"]) == "hunting_decoy", "Blind Burrower rushes landed vibro-decoy while player stays silent")

	var steps := 0
	while d_step["phase"] != WormRules.PHASE_VULNERABLE and steps < 30:
		d_step = BossRules.step_boss_worm(d_step, quiet, 0.2, Callable(), decoys)
		steps += 1
	_check(d_step["phase"] == WormRules.PHASE_VULNERABLE and String(d_step["alert_state"]) == "exposed", "decoy strike exposes boss mouth")
	_check(float(d_step["phase_timer"]) > WormRules.VULNERABLE_SEC, "boss vulnerable window extends to 3.0s")


func _test_outro_camera_keyframes() -> void:
	var k0 := BossRules.sample_outro_camera(0.0)
	var k_mid := BossRules.sample_outro_camera(BossRules.OUTRO_DURATION * 0.5)
	var k_end := BossRules.sample_outro_camera(BossRules.OUTRO_DURATION + 1.0)
	_check(not bool(k0["finished"]) and is_equal_approx(float(k0["progress"]), 0.0), "outro camera starts at quarry crater")
	_check(not bool(k_mid["finished"]) and float(k_mid["progress"]) > 0.45, "outro glides across valley scars")
	_check(bool(k_end["finished"]) and is_equal_approx(float(k_end["progress"]), 1.0), "outro ends back at PSS garage")


func _test_cleanup_stragglers_clear_sand() -> void:
	var list := BossRules.get_cleanup_stragglers()
	_check(list.size() == 3, "finale cleanup defines exactly 3 surviving stragglers")
	var seen := {}
	for item: Dictionary in list:
		var wid := String(item.get("id", ""))
		var xz := item.get("xz", Vector2.ZERO) as Vector2
		_check(not seen.has(wid), "straggler ID unique: %s" % wid)
		seen[wid] = true
		_check(not WorldRules.is_rock_blocked_for_worm(xz.x, xz.y), "straggler %s spawns in diggable sand" % wid)
