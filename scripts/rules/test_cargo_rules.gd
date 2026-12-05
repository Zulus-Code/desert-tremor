extends SceneTree
## Headless unit tests for CargoRules (weight->speed/noise, distance value multiplier, solo loss vs co-op drop pickup, Earl shop).

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)


func _init() -> void:
	_test_distance_multiplier_and_loot_values()
	_test_weight_affects_speed_and_noise()
	_test_solo_overload_deliver_and_death_loss()
	_test_coop_drop_pickup_and_earl_shop()
	if _fails == 0:
		print("ALL CARGO RULE TESTS PASSED")
	quit(1 if _fails > 0 else 0)


func _test_distance_multiplier_and_loot_values() -> void:
	var near := CargoRules.distance_multiplier(WorldRules.GARAGE_REPAIR_XZ + Vector2(30.0, 0.0))
	var mid := CargoRules.distance_multiplier(WorldRules.ZONE_RANCH_XZ)
	var far := CargoRules.distance_multiplier(WorldRules.ZONE_NESTS_XZ)
	_check(is_equal_approx(near, 1.0), "near-garage distance multiplier stays 1.0")
	_check(mid > near and far > mid, "farther from garage gives higher value multiplier")

	var v_near := CargoRules.loot_value(CargoRules.LOOT_WORM_CORE, WorldRules.GARAGE_REPAIR_XZ)
	var v_far := CargoRules.loot_value(CargoRules.LOOT_WORM_CORE, WorldRules.ZONE_NESTS_XZ)
	_check(v_far > v_near * 2, "same trophy at Nests pays more than double Garage baseline")


func _test_weight_affects_speed_and_noise() -> void:
	var spd0 := CargoRules.speed_multiplier(0.0)
	var spd_half := CargoRules.speed_multiplier(60.0)
	var spd_full := CargoRules.speed_multiplier(120.0)
	var spd_over := CargoRules.speed_multiplier(165.0)
	_check(is_equal_approx(spd0, 1.0), "empty buggy runs at full speed multiplier")
	_check(spd0 > spd_half and spd_half > spd_full and spd_full > spd_over, "heavier cargo strictly slows top speed")
	_check(spd_over >= CargoRules.MIN_SPEED_MULT, "overload clamps above MIN_SPEED_MULT")

	var n0 := CargoRules.noise_multiplier(0.0)
	var n_half := CargoRules.noise_multiplier(60.0)
	var n_full := CargoRules.noise_multiplier(120.0)
	var n_over := CargoRules.noise_multiplier(165.0)
	_check(is_equal_approx(n0, 1.0), "empty buggy adds 0% noise penalty")
	_check(n0 < n_half and n_half < n_full and n_full < n_over, "heavier cargo amplifies seismic noise")
	_check(CargoRules.noise_multiplier(120.0, 120.0, true) < n_full, "Earl silent_tires upgrade lowers cargo noise penalty")

	_check(not CargoRules.is_overloaded(90.0, 120.0), "90/120 kg is not overloaded")
	_check(CargoRules.is_heavy(105.0, 120.0), "105/120 kg warns heavy >= 85%")
	_check(CargoRules.is_overloaded(125.0, 120.0), "125/120 kg triggers overload")


func _test_solo_overload_deliver_and_death_loss() -> void:
	var hold := CargoRules.make_hold(CargoRules.CAPACITY_KG)
	for _i in 6:
		var item := CargoRules.loot_for_worm(WormRules.VARIANT_NORMAL, WorldRules.ZONE_RANCH_XZ)
		var res := CargoRules.add_loot(hold, item)
		hold = res["hold"] as Dictionary
	_check(CargoRules.is_overloaded(float(hold["weight_kg"]), CargoRules.CAPACITY_KG), "6 cores (132 kg) overload 120 kg hold")
	var expected_val := int(hold["total_value"])
	_check(expected_val > 250, "loaded cargo accumulates distance-scaled value")

	# Turning in cargo at Garage empties hold and credits Earl wallet.
	var sale := CargoRules.deliver_at_garage(hold, 100)
	_check(int(sale["earned"]) == expected_val and int(sale["credits"]) == 100 + expected_val, "delivering at garage pays earned credits")
	var sold_hold := sale["hold"] as Dictionary
	_check(is_equal_approx(float(sold_hold["weight_kg"]), 0.0) and int(sold_hold["total_value"]) == 0, "delivery empties buggy cargo hold")

	# Dying in solo drops/loses carried cargo with no rescue crate.
	var re_loaded := (CargoRules.add_loot(sold_hold, CargoRules.make_loot(CargoRules.LOOT_NEST_ORGAN, WorldRules.ZONE_NESTS_XZ))["hold"] as Dictionary)
	var solo_loss := CargoRules.drop_on_death(re_loaded, Vector2(-1000.0, 50.0), 1, false)
	_check(int(solo_loss["lost_value"]) > 0 and (solo_loss["drop"] as Dictionary).is_empty(), "solo death loses cargo and creates no pickup crate")
	_check(is_equal_approx(float((solo_loss["hold"] as Dictionary)["weight_kg"]), 0.0), "solo death clears buggy hold")


func _test_coop_drop_pickup_and_earl_shop() -> void:
	var dead_hold := CargoRules.make_hold()
	dead_hold = CargoRules.add_loot(dead_hold, CargoRules.loot_for_worm(WormRules.VARIANT_SPITTER, WorldRules.ZONE_MINE_XZ))["hold"] as Dictionary
	dead_hold = CargoRules.add_loot(dead_hold, CargoRules.make_loot(CargoRules.LOOT_ELITE_PLATE, WorldRules.ZONE_MINE_XZ))["hold"] as Dictionary
	var expected_val := int(dead_hold["total_value"])
	var death_xz := Vector2(-740.0, -720.0)

	var coop_drop := CargoRules.drop_on_death(dead_hold, death_xz, 2, true, 7)
	var drop := coop_drop["drop"] as Dictionary
	_check(int(coop_drop["lost_value"]) == 0 and not drop.is_empty(), "coop death leaves retrievable cargo drop")
	_check(is_equal_approx(float((coop_drop["hold"] as Dictionary)["weight_kg"]), 0.0), "dead teammate hold clears on drop")

	var mate_hold := CargoRules.make_hold()
	var far_pick := CargoRules.pickup_drop(mate_hold, drop, death_xz + Vector2(30.0, 0.0))
	_check(not bool(far_pick["picked"]), "teammate too far cannot pick up drop")

	var close_pick := CargoRules.pickup_drop(mate_hold, drop, death_xz + Vector2(4.0, 0.0))
	_check(bool(close_pick["picked"]) and int(close_pick["added_value"]) == expected_val, "nearby teammate picks up full dropped loot value")
	mate_hold = close_pick["hold"] as Dictionary
	_check(is_equal_approx(float(mate_hold["weight_kg"]), 70.0), "teammate carries picked-up drop weight")

	# Spend delivered cargo credits in Earl's shop -> +40 kg capacity.
	var delivered := CargoRules.deliver_at_garage(mate_hold, 0)
	var credits := int(delivered["credits"])
	var shop_res := CargoRules.buy_upgrade("chassis_rack", credits, {})
	_check(bool(shop_res["bought"]) and int(shop_res["credits"]) == credits - 120, "Earl shop deducts upgrade cost")
	_check(is_equal_approx(CargoRules.effective_capacity(shop_res["purchased"] as Dictionary), 160.0), "chassis_rack expands capacity from 120 to 160 kg")
