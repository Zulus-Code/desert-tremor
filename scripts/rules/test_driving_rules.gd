extends SceneTree
## Headless unit tests for DrivingRules (progressive steering, high-speed stability, low-speed pull-out).

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)


func _init() -> void:
	_test_speed_sensitive_lock()
	_test_smooth_steer_ramp_and_fast_counter()
	_test_yaw_inertia_and_unstick_maneuver()
	if _fails == 0:
		print("ALL DRIVING RULE TESTS PASSED")
	quit(1 if _fails > 0 else 0)


func _test_speed_sensitive_lock() -> void:
	var low_lock := DrivingRules.compute_max_steer_deg(2.0)
	var mid_lock := DrivingRules.compute_max_steer_deg(13.0)
	var high_lock := DrivingRules.compute_max_steer_deg(26.0)
	_check(low_lock > mid_lock and mid_lock > high_lock, "max steer angle must taper smoothly with speed")
	_check(high_lock <= 11.0, "high-speed steer lock stays calm and controllable")


func _test_smooth_steer_ramp_and_fast_counter() -> void:
	# Short 80ms keyboard tap should not jerk wheels to extreme angle.
	var after_tap := DrivingRules.step_steer_angle(0.0, 1.0, 20.0, 0.08)
	_check(after_tap > 2.0 and after_tap < 7.0, "brief steer tap stays gentle (got %.2f)" % after_tap)

	# Releasing steering returns faster than turning in, and counter-steering is even faster.
	var turn_step := absf(DrivingRules.step_steer_angle(0.0, 1.0, 10.0, 0.05))
	var return_step := absf(DrivingRules.step_steer_angle(15.0, 0.0, 10.0, 0.05) - 15.0)
	var counter_step := absf(DrivingRules.step_steer_angle(15.0, -1.0, 10.0, 0.05) - 15.0)
	_check(return_step > turn_step and counter_step >= return_step, "return and counter-steer feel snappier than turn-in")


func _test_yaw_inertia_and_unstick_maneuver() -> void:
	# Standing completely idle does not spin in place even with steering held.
	var parked_rate := DrivingRules.step_yaw_rate(0.0, 0.0, 20.0, 0.0, 1.0, 2.6, true, 0.05, false)
	_check(is_equal_approx(parked_rate, 0.0), "parked buggy with no throttle must not rotate")

	# Pressing throttle + steer right after an obstacle stop gives turn authority to steer clear.
	var unstick_rate := DrivingRules.step_yaw_rate(0.0, 0.1, 18.0, 1.0, 1.0, 2.6, false, 0.05, true)
	_check(absf(unstick_rate) > 0.10, "actively maneuvering after collision provides pull-out yaw authority")

	# Sudden steer step smooths yaw rate rather than snapping instantaneously.
	var y1 := DrivingRules.step_yaw_rate(0.0, 20.0, 10.0, 1.0, 1.0, 2.6, true, 0.016, false)
	var y2 := DrivingRules.step_yaw_rate(y1, 20.0, 10.0, 1.0, 1.0, 2.6, true, 0.016, false)
	_check(y2 > y1 and y1 > 0.0, "yaw angular velocity ramps smoothly with chassis inertia")
