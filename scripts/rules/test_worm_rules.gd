extends SceneTree
## Headless unit tests for WormRules.

var _failures := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		push_error("FAIL: " + msg)
		_failures += 1


func _initialize() -> void:
	_test_noise_radius()
	_test_dormant_and_approach()
	_test_attack_hit_miss_and_vulnerable_window()
	_test_damage_window_and_death()
	_test_retreat_and_cycle_back()
	_test_radar_angles_and_filtering()
	_test_rock_impassable_and_spitter_acid()
	_test_decoy_diverts_worm_and_opens_window()

	if _failures == 0:
		print("ALL WORM RULE TESTS PASSED")
		quit(0)
	else:
		print("TESTS FAILED: ", _failures)
		quit(1)


func _test_noise_radius() -> void:
	var idle := WormRules.noise_radius(0.0, false)
	var slow := WormRules.noise_radius(10.0, false)
	var fast := WormRules.noise_radius(22.0, false)
	var fast_boost := WormRules.noise_radius(22.0, true)
	var idle_boost := WormRules.noise_radius(0.0, true)
	var rev := WormRules.noise_radius(-10.0, false)

	_check(is_equal_approx(idle, WormRules.NOISE_BASE), "stationary noise must equal NOISE_BASE")
	_check(idle < slow and slow < fast, "noise must grow strictly with driving speed")
	_check(fast_boost > fast and is_equal_approx(fast_boost - fast, WormRules.BOOST_NOISE), "boost must add BOOST_NOISE")
	_check(idle_boost > idle, "boosting from rest must increase noise")
	_check(is_equal_approx(rev, slow), "reverse speed must match forward speed noise")


func _test_dormant_and_approach() -> void:
	var worm := {
		"id": "w1",
		"pos": Vector3(0.0, -1.0, -30.0),
		"phase": WormRules.PHASE_DORMANT,
		"hp": WormRules.WORM_HP,
	}
	var quiet_player := {"pos": Vector3.ZERO, "speed": 0.0, "boosting": false}
	var stayed := WormRules.step_worm(worm, quiet_player, 1.0)
	_check(stayed["phase"] == WormRules.PHASE_DORMANT, "stationary player at 30m must not wake dormant worm")
	_check((stayed["pos"] as Vector3).is_equal_approx(worm["pos"] as Vector3), "dormant worm must not move")

	var noisy_player := {"pos": Vector3.ZERO, "speed": 20.0, "boosting": false}
	var woken := WormRules.step_worm(stayed, noisy_player, 0.5)
	_check(woken["phase"] == WormRules.PHASE_APPROACH, "noisy player must wake worm into approach")
	var expected_z := -30.0 + WormRules.DIG_SPEED * 0.5
	_check(is_equal_approx((woken["pos"] as Vector3).z, expected_z), "approach must advance toward player at DIG_SPEED")

	# Player silently relocates far outside noise radius; worm keeps heading to last noisy spot.
	var silent_relocated := {"pos": Vector3(80.0, 0.0, 80.0), "speed": 0.0, "boosting": false}
	var chasing_old := WormRules.step_worm(woken, silent_relocated, 0.5)
	_check(chasing_old["phase"] == WormRules.PHASE_APPROACH, "worm should continue toward last noisy position")
	_check(is_equal_approx((chasing_old["pos"] as Vector3).z, expected_z + WormRules.DIG_SPEED * 0.5), "worm must still dig toward last noisy spot, not silent player")


func _test_attack_hit_miss_and_vulnerable_window() -> void:
	_check(is_equal_approx(WormRules.VULNERABLE_SEC, 2.5), "VULNERABLE_SEC must be 2.5s")

	# Direct resolve_attack checks.
	var player := {"pos": Vector3.ZERO, "speed": 10.0, "boosting": false}
	var near_worm := {"id": "w_near", "pos": Vector3(0.0, 0.0, -4.0), "hp": WormRules.WORM_HP}
	var far_worm := {"id": "w_far", "pos": Vector3(0.0, 0.0, -12.0), "hp": WormRules.WORM_HP}

	var hit_res := WormRules.resolve_attack(near_worm, player)
	_check(hit_res["hit"] and is_equal_approx(float(hit_res["damage"]), WormRules.DAMAGE_PER_HIT), "resolve_attack inside ATTACK_RADIUS must hit")
	_check(is_equal_approx(float(hit_res["vulnerable_sec"]), 2.5), "resolve_attack must report 2.5s vulnerable window")

	var miss_res := WormRules.resolve_attack(far_worm, player)
	_check(not miss_res["hit"] and is_equal_approx(float(miss_res["damage"]), 0.0), "resolve_attack outside ATTACK_RADIUS must miss")
	_check(is_equal_approx(float(miss_res["vulnerable_sec"]), 2.5), "miss must still report 2.5s vulnerable window")

	# State machine: approach -> attack at radius -> telegraph -> hit -> vulnerable (2.5s).
	var w := {
		"id": "w_atk",
		"pos": Vector3(0.0, 0.0, -10.0),
		"phase": WormRules.PHASE_APPROACH,
		"hp": WormRules.WORM_HP,
	}
	w = WormRules.step_worm(w, player, 0.5)
	_check(w["phase"] == WormRules.PHASE_ATTACK, "worm reaching ATTACK_RADIUS must enter attack phase")
	var atk_pos: Vector3 = w["pos"]

	w = WormRules.step_worm(w, player, 0.5)
	_check(w["phase"] == WormRules.PHASE_ATTACK, "worm must stay in attack during telegraph")
	_check((w["pos"] as Vector3).is_equal_approx(atk_pos), "worm must not chase while telegraphing")

	# Telegraph finishes with player still inside radius -> hit and vulnerable 2.5s.
	w = WormRules.step_worm(w, player, WormRules.TELEGRAPH_SEC)
	_check(w["just_attacked"] and w["last_attack"]["hit"], "attack finishing with player in radius must hit")
	_check(w["phase"] == WormRules.PHASE_VULNERABLE, "worm must enter vulnerable after attack")
	_check(is_equal_approx(float(w["phase_timer"]), 2.5), "vulnerable window timer must start at 2.5s")

	# Miss path: player boosts away during telegraph -> miss, but STILL enters vulnerable for 2.5s.
	var w_dodge := {
		"id": "w_dodge",
		"pos": Vector3(0.0, 0.0, -3.0),
		"phase": WormRules.PHASE_ATTACK,
		"phase_timer": 0.5,
		"hp": WormRules.WORM_HP,
	}
	var dodged_player := {"pos": Vector3(20.0, 0.0, 0.0), "speed": 25.0, "boosting": true}
	w_dodge = WormRules.step_worm(w_dodge, dodged_player, 0.6)
	_check(w_dodge["just_attacked"] and not w_dodge["last_attack"]["hit"], "dodged attack must miss")
	_check(w_dodge["phase"] == WormRules.PHASE_VULNERABLE, "dodged attack must still enter vulnerable")
	_check(is_equal_approx(float(w_dodge["phase_timer"]), 2.5), "dodged attack vulnerable window must be 2.5s")


func _test_damage_window_and_death() -> void:
	var w := {"id": "w_dmg", "pos": Vector3.ZERO, "phase": WormRules.PHASE_APPROACH, "hp": 100.0}

	var ignored := WormRules.damage_worm(w, 40.0, false)
	_check(is_equal_approx(float(ignored["hp"]), 100.0) and not ignored["dead"], "damage outside window must be ignored")

	var hit1 := WormRules.damage_worm(ignored, 40.0, true)
	_check(is_equal_approx(float(hit1["hp"]), 60.0) and not hit1["dead"], "first hit inside window must reduce hp")

	var hit2 := WormRules.damage_worm(hit1, 40.0, true)
	_check(is_equal_approx(float(hit2["hp"]), 20.0) and not hit2["dead"], "second hit must leave worm alive at 20 hp")

	var killed := WormRules.damage_worm(hit2, 40.0, true)
	_check(is_equal_approx(float(killed["hp"]), 0.0) and killed["dead"], "enough hits inside window must kill worm")

	# Dead worm never acts again.
	var active_player := {"pos": Vector3(0.0, 0.0, -2.0), "speed": 20.0, "boosting": true}
	var stepped_dead := WormRules.step_worm(killed, active_player, 1.0)
	_check(stepped_dead["dead"] and (stepped_dead["pos"] as Vector3).is_equal_approx(killed["pos"] as Vector3), "dead worm must never move or revive")
	_check(not stepped_dead["just_attacked"], "dead worm must not attack")

	var dead_atk := WormRules.resolve_attack(killed, active_player)
	_check(not dead_atk["hit"] and is_equal_approx(float(dead_atk["damage"]), 0.0), "dead worm resolve_attack must not hit")


func _test_retreat_and_cycle_back() -> void:
	var player := {"pos": Vector3.ZERO, "speed": 15.0, "boosting": false}
	var start_pos := Vector3(0.0, 0.0, -4.0)
	var w := {
		"id": "w_cycle",
		"pos": start_pos,
		"phase": WormRules.PHASE_VULNERABLE,
		"phase_timer": WormRules.VULNERABLE_SEC,
		"hp": WormRules.WORM_HP,
	}

	# Vulnerable: does not move for 2.4s, exits to retreat at 2.5s.
	for _i in 24:
		w = WormRules.step_worm(w, player, 0.1)
	_check(w["phase"] == WormRules.PHASE_VULNERABLE, "worm must stay vulnerable until 2.5s elapses")
	_check((w["pos"] as Vector3).is_equal_approx(start_pos), "worm must not move during vulnerable window")

	w = WormRules.step_worm(w, player, 0.1)
	_check(w["phase"] == WormRules.PHASE_RETREAT, "worm must transition from vulnerable to retreat after 2.5s")

	# Retreat moves away from player.
	var dist_before := (w["pos"] as Vector3).distance_to(player["pos"] as Vector3)
	w = WormRules.step_worm(w, player, 0.5)
	_check(w["phase"] == WormRules.PHASE_RETREAT, "worm must remain in retreat before RETREAT_SEC finishes")
	var dist_after := (w["pos"] as Vector3).distance_to(player["pos"] as Vector3)
	_check(dist_after > dist_before, "retreat must increase distance from player")

	# Complete retreat -> back to approach.
	w = WormRules.step_worm(w, player, WormRules.RETREAT_SEC)
	_check(w["phase"] == WormRules.PHASE_APPROACH, "retreat must transition back to approach after fixed duration")


func _test_radar_angles_and_filtering() -> void:
	var origin := Vector3.ZERO
	var worms := [
		{"id": "front", "pos": Vector3(0.0, 0.0, -20.0), "phase": WormRules.PHASE_APPROACH, "hp": 100.0},
		{"id": "right", "pos": Vector3(30.0, 0.0, 0.0), "phase": WormRules.PHASE_DORMANT, "hp": 100.0},
		{"id": "behind", "pos": Vector3(0.0, 0.0, 40.0), "phase": WormRules.PHASE_RETREAT, "hp": 100.0},
		{"id": "left", "pos": Vector3(-10.0, 0.0, 0.0), "phase": WormRules.PHASE_VULNERABLE, "hp": 100.0},
		{"id": "dead_near", "pos": Vector3(0.0, 0.0, -5.0), "phase": WormRules.PHASE_VULNERABLE, "hp": 0.0, "dead": true},
		{"id": "too_far", "pos": Vector3(0.0, 0.0, -120.0), "phase": WormRules.PHASE_DORMANT, "hp": 100.0},
	]

	var pings := WormRules.radar_pings(worms, origin, Vector3.FORWARD, 60.0)
	_check(pings.size() == 4, "radar must exclude dead and out-of-range worms")

	var by_id := {}
	for p in pings:
		var ping: Dictionary = p
		by_id[ping["id"]] = ping
		var ang := float(ping["angle_deg"])
		_check(ang >= -180.0 and ang <= 180.0, "radar angle must stay within -180..180")
		var str_val := float(ping["strength"])
		_check(str_val >= 0.0 and str_val <= 1.0, "radar strength must be normalized 0..1")

	_check(is_equal_approx(float(by_id["front"]["angle_deg"]), 0.0), "front worm angle must be 0 deg")
	_check(is_equal_approx(float(by_id["right"]["angle_deg"]), 90.0), "right worm angle must be +90 deg")
	_check(is_equal_approx(absf(float(by_id["behind"]["angle_deg"])), 180.0), "behind worm angle must be 180 deg")
	_check(is_equal_approx(float(by_id["left"]["angle_deg"]), -90.0), "left worm angle must be -90 deg")
	_check(is_equal_approx(float(by_id["front"]["distance"]), 20.0), "front worm distance must be 20m")
	_check(by_id["front"]["phase"] == WormRules.PHASE_APPROACH, "ping must preserve worm phase")
	_check(float(by_id["left"]["strength"]) > float(by_id["behind"]["strength"]), "closer worm must have stronger ping")
	_check(not by_id.has("dead_near"), "dead worm must be excluded from radar")
	_check(not by_id.has("too_far"), "out-of-range worm must be excluded from radar")

	# Verify relative orientation when player forward points East (+X).
	var east_pings := WormRules.radar_pings(
		[{"id": "east", "pos": Vector3(15.0, 0.0, 0.0), "phase": WormRules.PHASE_APPROACH, "hp": 100.0}],
		origin,
		Vector3.RIGHT,
		60.0
	)
	_check(east_pings.size() == 1 and is_equal_approx(float(east_pings[0]["angle_deg"]), 0.0), "radar angle must be relative to player forward")


func _test_rock_impassable_and_spitter_acid() -> void:
	_check(WormRules.NOISE_BASE < WormRules.ATTACK_RADIUS, "NOISE_BASE must stay below ATTACK_RADIUS for stealth")

	# Rock shelf blocks underground worm straight ahead at z <= -10.
	var rock_fn := func(x: float, z: float) -> bool:
		return absf(x) <= 5.0 and z >= -14.0 and z <= -8.0

	var blocked_w := {"id": "wb", "pos": Vector3(0.0, 0.0, -16.0), "phase": WormRules.PHASE_APPROACH, "hp": 100.0}
	var quiet_on_rock := {"pos": Vector3(0.0, 0.0, -10.0), "speed": 15.0, "boosting": false, "on_rock": true}
	var stepped := WormRules.step_worm(blocked_w, quiet_on_rock, 0.25, rock_fn)
	var sp := stepped["pos"] as Vector3
	_check(not bool(rock_fn.call(sp.x, sp.z)), "worm must never burrow inside rock shelf")

	# Spitter worm at range spits acid toward player on rock, then becomes vulnerable.
	var spitter := {
		"id": "sp1",
		"variant": WormRules.VARIANT_SPITTER,
		"pos": Vector3(0.0, 0.0, -24.0),
		"phase": WormRules.PHASE_APPROACH,
		"hp": WormRules.SPITTER_HP,
	}
	var spit_w := WormRules.step_worm(spitter, quiet_on_rock, 0.1, rock_fn)
	_check(spit_w["phase"] == WormRules.PHASE_ATTACK and String(spit_w.get("attack_kind", "")) == "acid_spit", "spitter initiates ranged acid spit")
	spit_w = WormRules.step_worm(spit_w, quiet_on_rock, WormRules.TELEGRAPH_SEC + 0.05, rock_fn)
	_check(bool(spit_w["just_attacked"]) and spit_w["phase"] == WormRules.PHASE_VULNERABLE, "spit fires and opens vulnerable window")
	var atk: Dictionary = spit_w["last_attack"]
	_check(String(atk["kind"]) == "acid_spit", "last_attack records acid_spit kind")

	# Acid projectile flies, hits target creating pool and dealing impact damage, then pool ticks DPS and expires.
	var spits: Array[Dictionary] = [WormRules.make_acid_spit(Vector3(0.0, 0.0, -24.0), Vector3(0.0, 0.0, -10.0))]
	var mid_flight := WormRules.step_acid_spits(spits, Vector3(0.0, 0.0, -10.0), 0.2)
	_check((mid_flight["spits"] as Array).size() == 1 and is_equal_approx(float(mid_flight["impact_damage"]), 0.0), "mid-flight spit does not damage yet")
	var landed := WormRules.step_acid_spits(mid_flight["spits"] as Array[Dictionary], Vector3(0.0, 0.0, -10.0), WormRules.SPIT_FLIGHT_SEC)
	_check(float(landed["impact_damage"]) > 0.0 and (landed["new_pools"] as Array).size() == 1, "landing spit deals damage and spawns pool")

	var pools: Array[Dictionary] = landed["new_pools"] as Array[Dictionary]
	var tick := WormRules.step_acid_pools(pools, Vector3(0.0, 0.0, -10.0), 1.0)
	_check(float(tick["pool_damage"]) > 0.0, "standing in acid pool deals DPS")
	var expired := WormRules.step_acid_pools(tick["pools"] as Array[Dictionary], Vector3.ZERO, WormRules.ACID_POOL_DURATION)
	_check((expired["pools"] as Array).is_empty(), "acid pool clears after duration")


func _test_decoy_diverts_worm_and_opens_window() -> void:
	# Throw decoy forward from buggy -> lands after flight arc and expires cleanly.
	var throw_pos := WormRules.compute_decoy_throw_pos(Vector3.ZERO, Vector2(1.0, 0.0), 12.0)
	_check(is_equal_approx(throw_pos.x, 12.0) and is_equal_approx(throw_pos.z, 0.0), "decoy throw target projects along buggy forward XZ")

	var decoys: Array[Dictionary] = [WormRules.make_decoy("d0", Vector3(22.0, 0.0, 0.0), Vector3.ZERO)]
	_check(float(decoys[0]["flight_t"]) > 0.0, "launched decoy begins in flight arc")
	decoys = WormRules.step_decoys(decoys, WormRules.DECOY_FLIGHT_SEC + 0.05)
	_check(decoys.size() == 1 and float(decoys[0]["flight_t"]) <= 0.0, "decoy lands cleanly after flight duration")

	# Quiet or cruising buggy near West (-15, 0) while landed decoy thumps at East (22, 0): worm near (25, 0) chooses decoy over buggy.
	var quiet_buggy := {"pos": Vector3(-18.0, 0.0, 0.0), "speed": 2.0, "boosting": false}
	var w := {"id": "w_decoy", "pos": Vector3(26.0, 0.0, 0.0), "phase": WormRules.PHASE_DORMANT, "hp": 100.0}
	w = WormRules.step_worm(w, quiet_buggy, 0.1, Callable(), decoys)
	_check(w["phase"] == WormRules.PHASE_APPROACH or w["phase"] == WormRules.PHASE_ATTACK, "worm wakes up to landed decoy vibration")
	_check(bool(w.get("targeting_decoy", false)), "worm prioritizes louder decoy thumper over distant buggy")

	# Worm reaches decoy, telegraphs bite on decoy, does NOT hurt distant quiet buggy, consumes decoy, and stays vulnerable!
	var step_count := 0
	while w["phase"] != WormRules.PHASE_VULNERABLE and step_count < 30:
		w = WormRules.step_worm(w, quiet_buggy, 0.2, Callable(), decoys)
		step_count += 1
	_check(w["phase"] == WormRules.PHASE_VULNERABLE and bool(w["just_attacked"]), "worm erupts at decoy and opens vulnerable window")
	var atk: Dictionary = w["last_attack"]
	_check(not bool(atk["hit"]), "decoy bite deals zero damage to distant quiet buggy")
	_check((atk.get("consumed_decoy_ids", []) as Array).has("d0"), "bite on decoy marks decoy consumed")

	decoys = WormRules.step_decoys(decoys, WormRules.DECOY_DURATION + 0.1)
	_check(decoys.is_empty(), "decoy despawns after duration expires")
