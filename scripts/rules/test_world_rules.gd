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
