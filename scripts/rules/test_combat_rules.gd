extends SceneTree
## Headless unit tests for LockRules.

var _failures := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		push_error("FAIL: " + msg)
		_failures += 1


func _initialize() -> void:
	_test_lock_range_and_hysteresis()
	_test_lock_los_and_angles()
	_test_close_worm_pitch_and_hold_grace()
	_test_target_cycling()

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


func _test_close_worm_pitch_and_hold_grace() -> void:
	var origin := Vector3(0.0, 1.685, 0.0)
	var basis := Basis.IDENTITY

	# Worm approaching within attack radius (5m, ground bump at y=0.35 -> ~-15 deg) must acquire and keep.
	var attack_pos := Vector3(0.0, 0.35, -5.0)
	var acq_close := LockRules.can_acquire(origin, basis, attack_pos, true, true)
	_check(bool(acq_close["ok"]), "5m ground worm must be acquirable (pitch=%.1f)" % float(acq_close["pitch_deg"]))

	# Very close / dune-slope worm (-38 deg) stays locked under keep-lock hysteresis.
	var very_close := Vector3(0.0, 0.35, -1.7)
	var keep_close := LockRules.should_keep_lock(origin, basis, very_close, true, true)
	_check(bool(keep_close["ok"]), "close worm inside keep pitch hysteresis must stay locked")

	# Brief LOS flicker keeps lock via step_hold grace window, then resets when LOS returns.
	var hold1 := LockRules.step_hold(origin, basis, Vector3(0.0, 0.35, -14.0), false, true, 0.0, 0.35)
	_check(bool(hold1["ok"]), "brief 0.35s occlusion must keep lock")
	var hold_clear := LockRules.step_hold(origin, basis, Vector3(0.0, 0.35, -14.0), true, true, float(hold1["blocked_sec"]), 0.05)
	_check(bool(hold_clear["ok"]) and is_equal_approx(float(hold_clear["blocked_sec"]), 0.0), "clear LOS must reset blocked timer")

	# Sustained occlusion >= LOS_BREAK_GRACE_SEC breaks lock.
	var hold_long := LockRules.step_hold(origin, basis, Vector3(0.0, 0.35, -14.0), false, true, 0.60, 0.30)
	_check(not bool(hold_long["ok"]) and hold_long["reason"] == "blocked", "sustained occlusion must break lock")

	# Out of range breaks immediately regardless of grace timer.
	var hold_far := LockRules.step_hold(origin, basis, Vector3(0.0, 0.35, -40.0), false, true, 0.0, 0.05)
	_check(not bool(hold_far["ok"]) and hold_far["reason"] == "too_far", "beyond BREAK_RANGE must break immediately")
