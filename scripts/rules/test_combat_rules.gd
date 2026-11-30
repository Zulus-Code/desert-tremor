extends SceneTree
## Headless unit tests for LockRules and TrainRules.

var _failures := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		push_error("FAIL: " + msg)
		_failures += 1


func _initialize() -> void:
	_test_lock_range_and_hysteresis()
	_test_lock_los_and_angles()
	_test_target_cycling()
	_test_train_detachment_and_visibility()

	if _failures == 0:
		print("ALL COMBAT RULE TESTS PASSED")
		quit(0)
	else:
		print("TESTS FAILED: ", _failures)
		quit(1)


func _test_lock_range_and_hysteresis() -> void:
	var origin := Vector3.ZERO
	var basis := Basis.IDENTITY

	# Beyond ACQUIRE_RANGE (32m): cannot acquire even if inside BREAK_RANGE (38m).
	var far_acquire := LockRules.can_acquire(origin, basis, Vector3(0.0, 0.5, -35.0), true, true)
	_check(not far_acquire["ok"] and far_acquire["reason"] == "too_far", "35m must not allow initial lock")

	# Inside ACQUIRE_RANGE (32m): can acquire.
	var ok_acquire := LockRules.can_acquire(origin, basis, Vector3(0.0, 0.5, -30.0), true, true)
	_check(ok_acquire["ok"] and ok_acquire["reason"] == "ok", "30m clear must allow lock")

	# Hysteresis: at 35m an existing lock is still kept (< 38m).
	var keep_35 := LockRules.should_keep_lock(origin, basis, Vector3(0.0, 0.5, -35.0), true, true)
	_check(keep_35["ok"], "35m must keep existing lock")

	# Beyond BREAK_RANGE (38m): lock breaks, and cannot re-acquire at 35m until returning <= 32m.
	var break_39 := LockRules.should_keep_lock(origin, basis, Vector3(0.0, 0.5, -39.0), true, true)
	_check(not break_39["ok"] and break_39["reason"] == "too_far", "39m must break lock")

	var reacquire_35 := LockRules.can_acquire(origin, basis, Vector3(0.0, 0.5, -35.0), true, true)
	_check(not reacquire_35["ok"], "cannot re-acquire at 35m after break")


func _test_lock_los_and_angles() -> void:
	var origin := Vector3.ZERO
	var basis := Basis.IDENTITY

	var blocked := LockRules.should_keep_lock(origin, basis, Vector3(0.0, 0.5, -18.0), false, true)
	_check(not blocked["ok"] and blocked["reason"] == "blocked", "obstacle must break lock")

	var blocked_acq := LockRules.can_acquire(origin, basis, Vector3(0.0, 0.5, -18.0), false, true)
	_check(not blocked_acq["ok"] and blocked_acq["reason"] == "blocked", "obstacle must prevent acquire")

	var too_high := LockRules.can_acquire(origin, basis, Vector3(0.0, 12.0, -10.0), true, true)
	_check(not too_high["ok"] and too_high["reason"] == "out_of_angle", "50 deg pitch must be rejected")

	var dead := LockRules.should_keep_lock(origin, basis, Vector3(0.0, 0.5, -15.0), true, false)
	_check(not dead["ok"] and dead["reason"] == "dead", "dead target must break lock")


func _test_target_cycling() -> void:
	var origin := Vector3.ZERO
	var basis := Basis.IDENTITY
	var cands: Array[Dictionary] = [
		{"id": "c1", "pos": Vector3(-8.0, 0.5, -20.0), "los_clear": true, "alive": true, "priority": 0.1},
		{"id": "c2", "pos": Vector3(8.0, 0.5, -18.0), "los_clear": true, "alive": true, "priority": 0.1},
		{"id": "c3", "pos": Vector3(0.0, 0.5, -45.0), "los_clear": true, "alive": true, "priority": 1.0},
	]
	var first := LockRules.pick_best_target_id(origin, Vector3.FORWARD, basis, cands)
	_check(first == "c2" or first == "c1", "must ignore out-of-range c3 and pick valid target")
	var cycled := LockRules.pick_best_target_id(origin, Vector3.FORWARD, basis, cands, first, 1)
	_check(cycled != "" and cycled != first and cycled != "c3", "cycling must switch between in-range targets")


func _test_train_detachment_and_visibility() -> void:
	var tr := TrainRules.new()
	tr.reset(100.0, 500.0)
	_check(tr.get_attached_car_count() == 4, "all 4 wagons start attached")
	_check(not tr.is_train_destroyed(), "loco starts alive")

	tr.step(1.0, 500.0)
	_check(tr.cars[0].dist > 100.0, "train moves forward")

	# Destroy coupling of car 2 -> cars 2, 3, 4 detach and decelerate; car 1 stays attached.
	var broke := tr.damage_node(2, "coupling", 100.0)
	_check(broke, "car 2 coupling breaks")
	tr.step(0.5, 500.0)
	_check(tr.get_attached_car_count() == 1, "only car 1 remains attached")
	_check(tr.cars[2].detached and tr.cars[3].detached and tr.cars[4].detached, "cars 2..4 detached")
	_check(not tr.cars[1].detached, "car 1 stays attached")
	_check(tr.cars[2].speed < tr.cars[0].speed, "detached wagon decelerates")

	# Stealth visibility: dune occlusion = 0; lights off & slow < lights on & fast.
	var occluded := TrainRules.compute_visibility(Vector3(20, 0, 0), 15.0, true, false, Vector3.ZERO, Vector3.FORWARD, true)
	_check(is_zero_approx(occluded), "occluded player has 0 visibility")

	var dark_slow := TrainRules.compute_visibility(Vector3(35, 0, 0), 2.0, false, true, Vector3.ZERO, Vector3.FORWARD, true)
	var bright_fast := TrainRules.compute_visibility(Vector3(35, 0, 0), 20.0, true, true, Vector3.ZERO, Vector3.FORWARD, true)
	_check(bright_fast > dark_slow, "headlights and speed increase visibility")

	var blinded := TrainRules.compute_visibility(Vector3(35, 0, 0), 2.0, false, true, Vector3.ZERO, Vector3.FORWARD, false)
	_check(is_zero_approx(blinded), "destroyed searchlight reduces detection range to 26m")

	tr.damage_node(0, "engine_core", 300.0)
	_check(tr.is_train_destroyed(), "destroying loco core ends train")
