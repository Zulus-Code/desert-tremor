extends SceneTree

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)


func _init() -> void:
	_test_facing_yaw_math()
	_test_mission_profiles_distinct()
	_test_rocky_zones_and_wave_arc()
	_test_zone_table_and_sun_arc()
	_test_atmosphere_smoothing_and_bearing()
	if _fails == 0:
		print("ALL WORLD RULE TESTS PASSED")
	quit(1 if _fails > 0 else 0)


func _test_facing_yaw_math() -> void:
	var yaw_north := WorldRules.facing_yaw(Vector2(0.0, 6.0), Vector2(0.0, -26.0))
	var fwd_north := Vector3(-sin(yaw_north), 0.0, -cos(yaw_north))
	_check(absf(fwd_north.z + 1.0) < 0.001, "yaw facing North produces -Z forward")

	var yaw_south := WorldRules.facing_yaw(Vector2(18.0, 28.0), Vector2(18.0, 92.0))
	var fwd_south := Vector3(-sin(yaw_south), 0.0, -cos(yaw_south))
	_check(absf(fwd_south.z - 1.0) < 0.001, "yaw facing South produces +Z forward")

	var yaw_ne := WorldRules.facing_yaw(Vector2(58.0, -12.0), Vector2(98.0, -52.0))
	var fwd_ne := Vector3(-sin(yaw_ne), 0.0, -cos(yaw_ne))
	_check(fwd_ne.x > 0.65 and fwd_ne.z < -0.65, "M2 spawn yaw faces Northeast canyon toward cave")


func _test_mission_profiles_distinct() -> void:
	var p1 := WorldRules.get_scene_profile(1, false)
	var p2 := WorldRules.get_scene_profile(2, false)
	var p3 := WorldRules.get_scene_profile(3, false)
	var pm := WorldRules.get_scene_profile(1, true)

	_check((p1["spawn_pos"] as Vector2).distance_to(p2["spawn_pos"] as Vector2) > 40.0, "M1 and M2 start in distinct valley areas")
	_check((p1["spawn_pos"] as Vector2).distance_to(p3["spawn_pos"] as Vector2) > 25.0, "M1 and M3 start in distinct areas")
	_check((p2["spawn_pos"] as Vector2).distance_to(p3["spawn_pos"] as Vector2) > 40.0, "M2 and M3 start in distinct areas")

	_check((p1["sky_top"] as Color) != (p2["sky_top"] as Color), "M1 morning vs M2 sunset skies differ")
	_check((p2["sky_top"] as Color) != (p3["sky_top"] as Color), "M2 sunset vs M3 dusk skies differ")
	_check(float(p3["sun_energy"]) < float(p1["sun_energy"]), "M3 dusk has lower sun energy than M1 daylight")
	_check(not pm.is_empty(), "menu profile returns valid settings")


func _test_rocky_zones_and_wave_arc() -> void:
	_check(WorldRules.terrain_zone_rockiness(98.0, -52.0) > 0.75, "canyon cave area is rocky ground")
	_check(WorldRules.terrain_zone_rockiness(0.0, -26.0) < 0.15, "ranch gate area is open sandy flat")
	_check(WorldRules.terrain_zone_rockiness(155.0, 0.0) > 0.5, "outer mesa rim is rocky")

	var north_arc := WorldRules.compute_front_arc(Vector2(0.0, -1.0))
	var mid := (north_arc.x + north_arc.y) * 0.5
	_check(sin(mid) < -0.95, "front arc for North-facing station centers at -Z")


func _test_zone_table_and_sun_arc() -> void:
	var zones := WorldRules.get_all_zones()
	_check(zones.size() == WorldRules.TOTAL_ZONE_COUNT, "world defines all 6 campaign zones")
	_check(bool(zones[0]["implemented"]) and bool(zones[2]["implemented"]) and bool(zones[3]["implemented"]), "zones 1-4 are implemented")
	_check(not bool(zones[4]["implemented"]) and not bool(zones[5]["implemented"]), "zones 5-6 remain placeholders")
	_check(WorldRules.is_point_on_rock_shelf(-54.0, 66.0) and WorldRules.is_rock_blocked_for_worm(-54.0, 66.0), "M4 rock shelf blocks worm burrowing")
	_check(not WorldRules.is_rock_blocked_for_worm(WorldRules.M4_BOMB_A_XZ.x, WorldRules.M4_BOMB_A_XZ.y), "M4 bomb pocket stays burrowed sand")

	# Single sun arc progresses monotonically Westward without huge azimuth jumps.
	var p1 := WorldRules.get_scene_profile(1, false)
	var p2 := WorldRules.get_scene_profile(2, false)
	var p3 := WorldRules.get_scene_profile(3, false)
	var y1 := float(p1["sun_yaw_deg"])
	var y2 := float(p2["sun_yaw_deg"])
	var y3 := float(p3["sun_yaw_deg"])
	_check(y1 > y2 and y2 > y3, "single sun azimuth moves monotonically across the day")
	_check(absf(y2 - y1) < 60.0 and absf(y3 - y2) < 60.0, "sun azimuth delta between consecutive zones stays physical")
	_check(float(p1["sun_pitch_deg"]) < float(p2["sun_pitch_deg"]) and float(p2["sun_pitch_deg"]) < float(p3["sun_pitch_deg"]), "sun elevation lowers from morning to dusk")

	_check(WorldRules.is_in_zone_trigger(1, Vector2(0.0, -24.0)), "ranch gate triggers zone 1")
	_check(not WorldRules.is_in_zone_trigger(1, Vector2(0.0, 6.0)), "PSS garage start is outside zone 1 combat trigger")
	_check(WorldRules.is_in_zone_trigger(2, Vector2(58.0, -12.0)), "canyon approach triggers zone 2")
	_check(WorldRules.is_in_zone_trigger(3, Vector2(18.0, 28.0)), "station approach triggers zone 3")
	_check(WorldRules.is_in_garage_pad(WorldRules.GARAGE_REPAIR_XZ), "garage repair pad detects parked buggy")


func _test_atmosphere_smoothing_and_bearing() -> void:
	var m1 := WorldRules.get_scene_profile(1, false)
	var m2 := WorldRules.get_scene_profile(2, false)
	var step := WorldRules.smooth_atmosphere(m1, m2, 0.25)
	_check(absf(float(step["sun_yaw_deg"]) - float(m1["sun_yaw_deg"])) <= WorldRules.MAX_SUN_YAW_STEP_DEG * 0.25 + 0.01, "sun yaw smoothing enforces rate cap")
	_check(absf(float(step["sun_pitch_deg"]) - float(m1["sun_pitch_deg"])) <= WorldRules.MAX_SUN_PITCH_STEP_DEG * 0.25 + 0.01, "sun pitch smoothing enforces rate cap")
	_check((step["sky_top"] as Color) != (m1["sky_top"] as Color) and (step["sky_top"] as Color) != (m2["sky_top"] as Color), "sky smoothly interpolates toward target")

	var transit_mid := WorldRules.compute_target_atmosphere(2, Vector2(50.0, -39.0), true, false)
	_check(float(transit_mid["sun_pitch_deg"]) < float(m2["sun_pitch_deg"]) and float(transit_mid["sun_pitch_deg"]) > float(m1["sun_pitch_deg"]), "transit atmosphere blends along route")

	var ahead := WorldRules.bearing_and_distance(Vector2.ZERO, Vector2(0.0, -1.0), Vector2(0.0, -40.0))
	_check(is_equal_approx(float(ahead["angle_deg"]), 0.0) and is_equal_approx(float(ahead["distance"]), 40.0), "bearing straight ahead is 0 deg")
	var east := WorldRules.bearing_and_distance(Vector2.ZERO, Vector2(0.0, -1.0), Vector2(25.0, 0.0))
	_check(is_equal_approx(float(east["angle_deg"]), 90.0), "bearing right is +90 deg")
