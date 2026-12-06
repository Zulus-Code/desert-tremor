extends SceneTree
## Headless unit tests for DirectorRules: noise/kill heat build, silence decay, escalation tiers, co-op scaling, and contract reset.

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)


func _init() -> void:
	_test_noise_heat_build_and_silence_decay()
	_test_escalation_thresholds_swarm_elite_hunter()
	_test_contract_params_coop_scaling_and_reset()
	_test_loudest_peer_and_worm_traits()
	_test_finite_budget_and_elimination_guard()
	if _fails == 0:
		print("ALL DIRECTOR RULE TESTS PASSED")
	quit(1 if _fails > 0 else 0)


func _test_noise_heat_build_and_silence_decay() -> void:
	var st := DirectorRules.make_state({}, 1, 3)
	var step_loud := DirectorRules.step_heat(st, 68.0, 4.0, 0, 2)
	var h1 := float(step_loud["heat"])
	_check(h1 > 20.0, "sustained loud driving raises zone heat")

	var step_kill := DirectorRules.step_heat(step_loud["state"] as Dictionary, 10.0, 0.2, 2, 1)
	var h2 := float(step_kill["heat"])
	_check(h2 > h1 + 20.0, "worm kills add immediate heat spikes")

	var quiet_st := step_kill["state"] as Dictionary
	for _i in 20:
		quiet_st = (DirectorRules.step_heat(quiet_st, 6.0, 0.5, 0, 2))["state"] as Dictionary
	_check(float(quiet_st["heat"]) < h2 and float(quiet_st["heat"]) <= 1.0, "silence decays heat back down")


func _test_escalation_thresholds_swarm_elite_hunter() -> void:
	var st := DirectorRules.make_state({}, 1, 3)
	# Tier 1 >= 25 -> swarm (at 65 m excess noise -> ~6.6/s -> ~26.3 in 4s)
	var r1 := DirectorRules.step_heat(st, 65.0, 4.0, 0, 2)
	_check(int(r1["tier"]) >= DirectorRules.TIER_WARM and String(r1["spawn_request"]) == DirectorRules.SPAWN_SWARM, "tier 1 triggers swarm reinforcement")
	st = r1["state"] as Dictionary

	# Advance 7s at moderate-high noise to cross 55 (elite) without skipping straight to 80
	var saw_elite := false
	for _i in 7:
		var r2 := DirectorRules.step_heat(st, 55.0, 1.0, 0, 3)
		st = r2["state"] as Dictionary
		if String(r2["spawn_request"]) == DirectorRules.SPAWN_ELITE:
			saw_elite = true
	_check(saw_elite and bool((st["triggered"] as Dictionary).get(DirectorRules.TIER_HOT, false)), "tier 2 triggers elite wave")

	# Push past cooldown + heat >= 80 with kill spike -> hunter
	var saw_hunter := false
	for _j in 8:
		var r3 := DirectorRules.step_heat(st, 78.0, 1.0, 1 if _j == 4 else 0, 3)
		st = r3["state"] as Dictionary
		if String(r3["spawn_request"]) == DirectorRules.SPAWN_HUNTER:
			saw_hunter = true
	_check(saw_hunter and bool(st.get("hunter_active", false)), "tier 3 triggers Hunter worm onto loudest buggy")


func _test_contract_params_coop_scaling_and_reset() -> void:
	var red_rules := ContractRules.baseline_rules(ContractRules.ARCH_ELITE, ContractRules.DIFF_RED)
	var green_rules := ContractRules.baseline_rules(ContractRules.ARCH_CLEAR, ContractRules.DIFF_GREEN)
	var solo_green := DirectorRules.step_heat(DirectorRules.make_state(green_rules, 1, 3), 50.0, 3.0, 1, 2)
	var quad_red := DirectorRules.step_heat(DirectorRules.make_state(red_rules, 4, 3), 50.0, 3.0, 1, 2)
	_check(float(quad_red["heat"]) > float(solo_green["heat"]) * 1.6, "red contract + 4 players scale heat noticeably faster")

	var reset_st := DirectorRules.reset_for_contract(green_rules, 1, 3)
	_check(float(reset_st["heat"]) == 0.0 and int(reset_st["tier"]) == DirectorRules.TIER_CALM and not bool(reset_st["hunter_active"]), "reset_for_contract clears heat and active hunter state")


func _test_loudest_peer_and_worm_traits() -> void:
	var hunters := [
		{"peer": 1, "alive": true, "noise_radius": 24.0},
		{"peer": 2, "alive": true, "noise_radius": 78.0},
		{"peer": 3, "alive": false, "noise_radius": 99.0},
	]
	_check(DirectorRules.loudest_hunter_peer(hunters) == 2, "loudest_hunter_peer selects loudest alive hunter")

	var base_w := {"id": "w_0", "variant": WormRules.VARIANT_NORMAL, "hp": WormRules.WORM_HP, "phase": WormRules.PHASE_DORMANT}
	var hw := DirectorRules.apply_director_to_worm(base_w, DirectorRules.SPAWN_HUNTER, 2)
	_check(bool(hw.get("hunter", false)) and bool(hw.get("elite", false)) and float(hw["hp"]) > WormRules.WORM_HP, "hunter reuses existing worm model with boosted HP and aggression")
	_check(int(hw.get("target_peer", 0)) == 2 and float(hw.get("speed_scale", 1.0)) > 1.2, "hunter locks onto loudest peer with elevated burrow speed")


func _test_finite_budget_and_elimination_guard() -> void:
	# Story mission mode (budget 0, no revive from 0): heat rises visibly without spawning extra waves.
	var m1_st := DirectorRules.make_state({}, 1, 3, 0, false)
	for _i in 10:
		var step := DirectorRules.step_heat(m1_st, 78.0, 2.0, 1, 2)
		m1_st = step["state"] as Dictionary
		_check(String(step["spawn_request"]) == DirectorRules.SPAWN_NONE, "story budget 0 never spawns extra worms into M1")
	_check(float(m1_st["heat"]) > 50.0, "story mode still tracks heat telemetry without spawning")

	# Elimination contract mode (budget 2, allow_revive_from_zero = false): stops on cap and never revives at 0 alive.
	var clear_st := DirectorRules.make_state({}, 1, 3, 2, false)
	var total_spawns := 0
	for _j in 25:
		var r := DirectorRules.step_heat(clear_st, 78.0, 2.5, 0, 2)
		clear_st = r["state"] as Dictionary
		if String(r["spawn_request"]) != DirectorRules.SPAWN_NONE:
			total_spawns += 1
	_check(total_spawns == 2, "finite elimination contract caps total director spawns at budget (got %d)" % total_spawns)

	var zero_alive := DirectorRules.step_heat(DirectorRules.make_state({}, 1, 3, 3, false), 78.0, 4.0, 1, 0)
	_check(String(zero_alive["spawn_request"]) == DirectorRules.SPAWN_NONE, "killing last alive worm (0 remaining) never triggers ambush resurrection")
