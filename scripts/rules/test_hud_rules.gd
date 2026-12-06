extends SceneTree
## Headless unit tests for HudRules (armor tiers, noise zones, module cooldowns, and radar normalization).

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)


func _init() -> void:
	_test_armor_tiers_and_m4_upgrade()
	_test_noise_tiers_and_rock_mask()
	_test_surface_tags_and_module_slots()
	_test_radar_noise_ring_and_decoy_pings()
	if _fails == 0:
		print("ALL HUD RULE TESTS PASSED")
	quit(1 if _fails > 0 else 0)


func _test_armor_tiers_and_m4_upgrade() -> void:
	_check(is_equal_approx(HudRules.armor_ratio(75.0, 150.0), 0.5), "M4 150 HP normalizes half armor to 0.5")
	_check(HudRules.armor_tier(0.85) == HudRules.TIER_OK, "85% armor is ok tier")
	_check(HudRules.armor_tier(0.45) == HudRules.TIER_WARN, "45% armor is warn tier")
	_check(HudRules.armor_tier(0.20) == HudRules.TIER_CRITICAL, "20% armor is critical tier")


func _test_noise_tiers_and_rock_mask() -> void:
	_check(HudRules.noise_tier(10.0, false) == HudRules.NOISE_QUIET, "low speed noise is quiet")
	_check(HudRules.noise_tier(24.0, false) == HudRules.NOISE_CAUTION, "moderate speed noise is caution")
	_check(HudRules.noise_tier(52.0, false) == HudRules.NOISE_LOUD, "high speed / boost noise is loud")
	_check(HudRules.noise_tier(52.0, true) == HudRules.NOISE_QUIET, "rock stealth forces quiet tier")
	_check(HudRules.noise_tier_label(HudRules.NOISE_LOUD, true) == "СКАЛА", "rock label overrides loud state")


func _test_surface_tags_and_module_slots() -> void:
	_check(HudRules.surface_tag(false, true) == "СКАЛА", "rock takes precedence in surface tag")
	_check(HudRules.surface_tag(true, false) == "ТРАССА", "asphalt track tagged ТРАССА")
	_check(HudRules.surface_tag(false, false) == "ПЕСОК", "off-road sand tagged ПЕСОК")
	_check(HudRules.surface_tag(true, true, true) == "ТУННЕЛЬ · ТИХО", "tunnel surface tag takes precedence over rock and track")
	_check(HudRules.surface_color("ТУННЕЛЬ · ТИХО").g > 0.85 and HudRules.surface_color("ТУННЕЛЬ · ТИХО").b > 0.80, "tunnel tag renders bright teal safety tint")
	_check(HudRules.noise_tier_label(HudRules.NOISE_LOUD, false, true).contains("0.35"), "tunnel noise label displays 0.35x noise damping")

	var ready := HudRules.module_slot_state(false, 0.0, 12.0)
	_check(bool(ready["ready"]) and is_equal_approx(float(ready["fill_ratio"]), 1.0), "ready module fills at 1.0")
	var active := HudRules.module_slot_state(true, 10.0, 12.0)
	_check(bool(active["active"]) and is_equal_approx(float(active["fill_ratio"]), 1.0), "active module stays highlighted at 1.0")
	var recharging := HudRules.module_slot_state(false, 3.0, 12.0)
	_check(not bool(recharging["ready"]) and is_equal_approx(float(recharging["fill_ratio"]), 0.75), "3s left of 12s cooldown equals 75% refill")


func _test_radar_noise_ring_and_decoy_pings() -> void:
	_check(is_equal_approx(HudRules.radar_noise_radius_norm(30.0, 60.0, false), 0.5), "30m noise maps to half radius on 60m radar")
	_check(is_equal_approx(HudRules.radar_noise_radius_norm(40.0, 60.0, true), 0.0), "rock stealth collapses vibration ring to 0")

	var decoys := [
		{"id": "d1", "pos": Vector3(15.0, 0.0, 0.0), "flight_t": 0.0, "destroyed": false},
		{"id": "d2", "pos": Vector3(0.0, 0.0, -20.0), "flight_t": 0.15, "destroyed": false},
	]
	var pings := HudRules.relative_radar_pings(decoys, Vector3.ZERO, Vector3.FORWARD, 60.0)
	_check(pings.size() == 1, "in-flight decoy excluded from radar pings until landed")
	_check(String(pings[0]["id"]) == "d1" and absf(float(pings[0]["angle_deg"]) - 90.0) < 0.2, "east decoy maps to +90 deg relative to north forward")
	_check(is_equal_approx(float(pings[0]["distance"]), 15.0) and bool(pings[0]["in_range"]), "landed decoy preserves 15m range")
