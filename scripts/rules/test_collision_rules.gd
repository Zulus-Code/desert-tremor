extends SceneTree

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)


func _init() -> void:
	_test_circle_collision_and_head_on_stop()
	_test_obb_rotation_and_sliding()
	_test_corner_multi_pass_separation()
	_test_zone_collider_filtering()
	_test_angled_deflection_and_unstick_slide()
	if _fails == 0:
		print("ALL COLLISION RULE TESTS PASSED")
	quit(1 if _fails > 0 else 0)


func _test_circle_collision_and_head_on_stop() -> void:
	var cols: Array[Dictionary] = [CollisionRules.make_circle(0.0, -10.0, 1.5)]
	var fwd := Vector2(0.0, -1.0)
	# Far away -> no collision
	var miss := CollisionRules.resolve_buggy_collisions(Vector3(0.0, 0.0, 0.0), 15.0, fwd, cols)
	_check(not bool(miss["hit"]), "no collision when clear")
	_check(is_equal_approx(float(miss["speed"]), 15.0), "speed preserved when clear")

	# Overlapping rock -> pushed outside combined radius (1.5 + 1.15 = 2.65m) and speed heavily damped
	var res := CollisionRules.resolve_buggy_collisions(Vector3(0.0, 0.0, -8.0), 14.0, fwd, cols)
	_check(bool(res["hit"]), "overlapping rock registers hit")
	var out_p := res["pos"] as Vector3
	_check(Vector2(out_p.x, out_p.z).distance_to(Vector2(0.0, -10.0)) >= 2.64, "buggy pushed outside rock radius")
	_check(float(res["speed"]) < 2.0, "head-on collision stops forward velocity")
	_check(float(res["impact"]) > 10.0, "records head-on impact magnitude")


func _test_obb_rotation_and_sliding() -> void:
	# Concrete barrier 4m wide along X rotated 90 deg (becomes 4m long along Z, half-x=0.5, half-z=2.0)
	var cols: Array[Dictionary] = [CollisionRules.make_obb(5.0, 0.0, 2.0, 0.5, PI * 0.5)]
	# Grazing contact from left side while driving straight North (-Z)
	var pos := Vector3(5.0 - 0.5 - 0.85, 0.0, 0.2)
	var res := CollisionRules.resolve_buggy_collisions(pos, 12.0, Vector2(0.0, -1.0), cols)
	_check(bool(res["hit"]), "rotated OBB detects grazing side contact")
	var out_p := res["pos"] as Vector3
	_check(out_p.x <= 5.0 - 0.5 - CollisionRules.BUGGY_RADIUS + 0.01, "pushes buggy out of rotated OBB X flank")
	_check(float(res["speed"]) > 9.0, "grazing wall slide keeps most forward speed")


func _test_corner_multi_pass_separation() -> void:
	# Corner formed by vertical OBB wall (right edge x = -1.0) and intersecting boulder at (-0.6, -4.2)
	var cols: Array[Dictionary] = [
		CollisionRules.make_obb(-2.0, 0.0, 1.0, 4.0, 0.0),
		CollisionRules.make_circle(-0.6, -4.2, 1.0),
	]
	var pos := Vector3(0.4, 0.0, -2.6)
	var res := CollisionRules.resolve_buggy_collisions(pos, 8.0, Vector2(0.0, -1.0), cols)
	var out_p := res["pos"] as Vector3
	var dist_circle := Vector2(out_p.x, out_p.z).distance_to(Vector2(-0.6, -4.2))
	_check(dist_circle >= 1.0 + CollisionRules.BUGGY_RADIUS - 0.02, "corner multi-pass clears circle obstacle")
	_check(out_p.x >= -1.0 + CollisionRules.BUGGY_RADIUS - 0.02, "corner multi-pass clears OBB")


func _test_zone_collider_filtering() -> void:
	var cols: Array[Dictionary] = [
		CollisionRules.make_circle(0.0, 0.0, 1.0, false, 0),
		CollisionRules.make_circle(0.0, -26.0, 1.0, true, 1),
		CollisionRules.make_obb(98.0, -52.0, 4.0, 4.0, 0.0, true, 2),
	]
	var kept := CollisionRules.filter_out_zone(cols, 2)
	_check(kept.size() == 2, "filter_out_zone removes only target zone colliders")
	_check(int(kept[0]["zone_id"]) == 0 and int(kept[1]["zone_id"]) == 1, "filter_out_zone preserves base and other zone colliders")


func _test_angled_deflection_and_unstick_slide() -> void:
	# Approach circular boulder at ~35 deg offset -> should deflect yaw smoothly along tangent and preserve speed.
	var cols: Array[Dictionary] = [CollisionRules.make_circle(1.3, -10.0, 1.5)]
	var pos := Vector3(0.0, 0.0, -8.2)
	var res := CollisionRules.resolve_buggy_collisions(pos, 14.0, Vector2(0.0, -1.0), cols)
	_check(bool(res["hit"]), "angled boulder impact detected")
	_check(float(res["yaw_deflect"]) > 0.02, "angled impact deflects nose left away from boulder center")
	_check(float(res["speed"]) > 4.0, "angled glance preserves rolling speed for slide-out")

	# Head-on contact with active left steering slides left along tangent instead of gluing in place.
	var head_cols: Array[Dictionary] = [CollisionRules.make_circle(0.0, -10.0, 1.5)]
	var head_res := CollisionRules.resolve_buggy_collisions(Vector3(0.0, 0.0, -8.0), 4.0, Vector2(0.0, -1.0), head_cols, CollisionRules.BUGGY_RADIUS, 1.0)
	_check(bool(head_res["hit"]), "head-on contact registered")
	var slid := head_res["pos"] as Vector3
	_check(absf(slid.x) > 0.02 and absf(float(head_res["yaw_deflect"])) > 0.01, "steering at head-on obstacle slides and turns free")
