extends SceneTree
## Headless unit tests for ContractRules (determinism, 1000-seed matrix coverage, modifier effects, reward scaling).

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)


func _init() -> void:
	_test_determinism_and_uniqueness()
	_test_modifiers_are_not_noops()
	_test_reward_scales_strictly_with_difficulty()
	_test_1000_seeds_and_matrix_coverage()
	if _fails == 0:
		print("ALL CONTRACT RULE TESTS PASSED")
	quit(1 if _fails > 0 else 0)


func _test_determinism_and_uniqueness() -> void:
	for seed_val: int in [0, 1, 42, 777, -15]:
		var b1 := ContractRules.generate_board(seed_val)
		var b2 := ContractRules.generate_board(seed_val)
		_check(b1.size() == ContractRules.BOARD_SIZE, "board size is 3")
		_check(var_to_str(b1) == var_to_str(b2), "generate_board is deterministic for seed %d" % seed_val)

	var s1 := ContractRules.generate_board(101)
	var s2 := ContractRules.generate_board(102)
	_check(var_to_str(s1) != var_to_str(s2), "distinct seeds produce distinct contract boards")


func _test_modifiers_are_not_noops() -> void:
	var numeric_keys: Array[String] = [
		"worm_count",
		"worm_hp_mult",
		"worm_speed_mult",
		"radar_range_m",
		"jam_level",
		"noise_mult",
		"noise_limit_m",
		"visibility_m",
		"storm_drag_mult",
		"night_ambient_scale",
	]
	for arch in ContractRules.get_archetypes():
		for diff in ContractRules.get_difficulties():
			var base := ContractRules.baseline_rules(arch, diff)
			for mod_id in ContractRules.get_modifiers():
				var modified := ContractRules.apply_modifiers(base, [mod_id], diff)
				var changed := false
				for k in numeric_keys:
					if not is_equal_approx(float(base[k]), float(modified[k])):
						changed = true
						break
				_check(changed, "modifier %s must change rule number for %s/%s" % [mod_id, arch, diff])


func _test_reward_scales_strictly_with_difficulty() -> void:
	for arch in ContractRules.get_archetypes():
		for mod_id in ContractRules.get_modifiers():
			var mods: Array[String] = [mod_id]
			var r_g := ContractRules.compute_reward(arch, 800.0, mods, ContractRules.DIFF_GREEN)
			var r_y := ContractRules.compute_reward(arch, 800.0, mods, ContractRules.DIFF_YELLOW)
			var r_r := ContractRules.compute_reward(arch, 800.0, mods, ContractRules.DIFF_RED)
			_check(r_g < r_y and r_y < r_r, "reward grows green < yellow < red for %s/%s" % [arch, mod_id])


func _test_1000_seeds_and_matrix_coverage() -> void:
	var valid_zones: Array[String] = []
	for z in ContractRules.get_contract_zones():
		valid_zones.append(String(z["id"]))
	_check("town" not in valid_zones, "town hub excluded from field contracts")

	var matrix: Dictionary = {}
	for arch in ContractRules.get_archetypes():
		var init_row: Dictionary = {}
		for zid in ContractRules.get_compatible_zones(arch):
			init_row[zid] = 0
		matrix[arch] = init_row

	var mod_hits: Dictionary = {}
	var diff_hits: Dictionary = {}

	for seed_val in range(1000):
		var board := ContractRules.generate_board(seed_val)
		_check(board.size() == 3, "seed %d produces 3 contracts" % seed_val)
		var seen_pairs: Dictionary = {}
		var prev_reward := -1

		for idx in board.size():
			var c := board[idx] as Dictionary
			var arch := String(c.get("archetype", ""))
			var zid := String(c.get("zone_id", ""))
			var diff := String(c.get("difficulty", ""))
			var mods: Array = c.get("modifiers", [])
			var reward := int(c.get("reward", 0))
			var hint := String(c.get("objective_hint", ""))
			var rules: Dictionary = c.get("rules", {})

			_check(not String(c.get("id", "")).is_empty(), "contract id non-empty")
			_check(not hint.is_empty(), "objective hint non-empty")
			_check(ContractRules.is_valid_combo(arch, zid), "valid archetype×zone %s×%s" % [arch, zid])
			_check(zid in valid_zones, "zone %s in contract zones" % zid)
			_check(diff in ContractRules.get_difficulties(), "valid difficulty %s" % diff)
			_check(mods.size() >= 1 and mods.size() <= 2, "1-2 modifiers present")
			if mods.size() == 2:
				_check(String(mods[0]) != String(mods[1]), "two modifiers must be distinct")
			for m in mods:
				var ms := String(m)
				_check(ms in ContractRules.get_modifiers(), "valid modifier %s" % ms)
				mod_hits[ms] = int(mod_hits.get(ms, 0)) + 1

			var pair_key := "%s:%s" % [arch, zid]
			_check(not seen_pairs.has(pair_key), "no duplicate archetype×zone within seed %d" % seed_val)
			seen_pairs[pair_key] = true

			_check(int(rules.get("worm_count", 0)) > 0, "positive worm count")
			_check(reward > prev_reward, "reward grows across board slots at seed %d" % seed_val)
			prev_reward = reward

			diff_hits[diff] = int(diff_hits.get(diff, 0)) + 1
			var row: Dictionary = matrix[arch]
			row[zid] = int(row.get(zid, 0)) + 1

	for mod_id in ContractRules.get_modifiers():
		_check(int(mod_hits.get(mod_id, 0)) > 0, "modifier %s generated over 1000 seeds" % mod_id)
	for diff in ContractRules.get_difficulties():
		_check(int(diff_hits.get(diff, 0)) > 0, "difficulty %s generated over 1000 seeds" % diff)
	for arch in ContractRules.get_archetypes():
		var row: Dictionary = matrix[arch]
		for zid in ContractRules.get_compatible_zones(arch):
			_check(int(row.get(zid, 0)) > 0, "pair %s×%s generated in 1000-seed sweep" % [arch, zid])

	if OS.has_feature("verbose_matrix") or "--print-matrix" in OS.get_cmdline_user_args():
		for arch in ContractRules.get_archetypes():
			print("CONTRACT_MATRIX ", arch, " => ", matrix[arch])
