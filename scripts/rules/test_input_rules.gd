extends SceneTree
## Headless unit tests for InputRules (trigger/stick drift calibration and device switching).

var _failures := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		push_error("FAIL: " + msg)
		_failures += 1


func _initialize() -> void:
	_test_f710_resting_trigger_offset_and_jitter()
	_test_healthy_trigger_pull_hold_and_release()
	_test_idle_trigger_drift_adapts_in_kbm()
	_test_stick_drift_calibration_and_activation()
	_test_unknown_axis_ignored()

	if _failures == 0:
		print("ALL INPUT RULE TESTS PASSED")
		quit(0)
	else:
		print("TESTS FAILED: ", _failures)
		quit(1)


func _test_f710_resting_trigger_offset_and_jitter() -> void:
	var pad := InputRules.make_pad_state()
	# Frame 0: Godot reports 0.0 before first evdev packet arrives.
	_check(
		not InputRules.should_activate_on_motion(pad, JOY_AXIS_TRIGGER_RIGHT, 0.0, "kbm"),
		"0.0 must not activate gamepad"
	)
	_check(
		is_equal_approx(InputRules.step_trigger(pad, JOY_AXIS_TRIGGER_RIGHT, 0.0, "kbm", 0.016), 0.0),
		"0.0 trigger must output 0.0"
	)

	# First report jumps to ~0.38..0.40 and oscillates at rest (observed Logitech F710 behavior).
	for i in 20:
		var raw := 0.3804 if i % 2 == 0 else 0.3961
		_check(
			not InputRules.should_activate_on_motion(pad, JOY_AXIS_TRIGGER_RIGHT, raw, "kbm"),
			"resting RT jitter %.4f must not switch active_device to gamepad" % raw
		)
		_check(
			is_equal_approx(InputRules.step_trigger(pad, JOY_AXIS_TRIGGER_RIGHT, raw, "kbm", 0.016), 0.0),
			"resting RT jitter in kbm must output 0.0"
		)

	# User presses gamepad button A -> switches to gamepad; untouched RT must stay 0.0.
	for i in 10:
		var raw := 0.3804 if i % 2 == 0 else 0.3961
		var out := InputRules.step_trigger(pad, JOY_AXIS_TRIGGER_RIGHT, raw, "gamepad", 0.016)
		_check(is_equal_approx(out, 0.0), "untouched drifted RT in gamepad mode must output 0.0, got %.4f" % out)

	# User intentionally squeezes RT past resting offset -> accelerates smoothly to full 1.0.
	var half := InputRules.step_trigger(pad, JOY_AXIS_TRIGGER_RIGHT, 0.72, "gamepad", 0.016)
	_check(half > 0.40 and half < 0.70, "squeezing RT beyond rest must produce mid throttle")
	var full := InputRules.step_trigger(pad, JOY_AXIS_TRIGGER_RIGHT, 1.0, "gamepad", 0.016)
	_check(is_equal_approx(full, 1.0), "full RT squeeze must reach 1.0")

	# User releases RT back to resting offset -> returns to 0.0.
	var released := InputRules.step_trigger(pad, JOY_AXIS_TRIGGER_RIGHT, 0.3804, "gamepad", 0.016)
	_check(is_equal_approx(released, 0.0), "releasing RT back to resting band must output 0.0")


func _test_healthy_trigger_pull_hold_and_release() -> void:
	var pad := InputRules.make_pad_state()
	# Healthy pad sits at 0.0 during kbm mode.
	for _i in 15:
		InputRules.step_trigger(pad, JOY_AXIS_TRIGGER_RIGHT, 0.0, "kbm", 0.02)

	# Player pulls RT quickly to switch to gamepad.
	_check(
		not InputRules.should_activate_on_motion(pad, JOY_AXIS_TRIGGER_RIGHT, 0.10, "kbm"),
		"initial light 0.10 pull must not switch yet"
	)
	_check(
		InputRules.should_activate_on_motion(pad, JOY_AXIS_TRIGGER_RIGHT, 0.65, "kbm"),
		"decisive 0.65 pull must switch active_device to gamepad"
	)

	# Holding RT steady at 0.65 in gamepad mode must NOT adapt rest upward.
	var held_first := InputRules.step_trigger(pad, JOY_AXIS_TRIGGER_RIGHT, 0.65, "gamepad", 0.05)
	var held_later := held_first
	for _i in 20:
		held_later = InputRules.step_trigger(pad, JOY_AXIS_TRIGGER_RIGHT, 0.65, "gamepad", 0.05)
	_check(held_later > 0.50 and is_equal_approx(held_later, held_first), "holding steady RT in gamepad mode must not decay")

	# Releasing to 0.0 snaps rest back down to 0.0.
	_check(
		is_equal_approx(InputRules.step_trigger(pad, JOY_AXIS_TRIGGER_RIGHT, 0.0, "gamepad", 0.016), 0.0),
		"releasing healthy RT to 0.0 must output 0.0"
	)
	var after_release := InputRules.step_trigger(pad, JOY_AXIS_TRIGGER_RIGHT, 0.53, "gamepad", 0.016)
	_check(is_equal_approx(after_release, 0.50), "after full release to 0.0, rest must be 0.0 (got %.4f)" % after_release)


func _test_idle_trigger_drift_adapts_in_kbm() -> void:
	var pad := InputRules.make_pad_state()
	# Starts around 0.21 in kbm mode.
	for _i in 15:
		_check(
			not InputRules.should_activate_on_motion(pad, JOY_AXIS_TRIGGER_RIGHT, 0.21, "kbm"),
			"0.21 resting offset must not activate gamepad"
		)
		InputRules.step_trigger(pad, JOY_AXIS_TRIGGER_RIGHT, 0.21, "kbm", 0.02)

	# Later drifts to 0.396 while still unused in kbm mode -> remains in kbm and settles to 0.396.
	for _i in 15:
		_check(
			not InputRules.should_activate_on_motion(pad, JOY_AXIS_TRIGGER_RIGHT, 0.396, "kbm"),
			"0.21 -> 0.396 idle drift step must not activate gamepad"
		)
		InputRules.step_trigger(pad, JOY_AXIS_TRIGGER_RIGHT, 0.396, "kbm", 0.02)

	var after_switch := InputRules.step_trigger(pad, JOY_AXIS_TRIGGER_RIGHT, 0.396, "gamepad", 0.016)
	_check(is_equal_approx(after_switch, 0.0), "settled idle drift must still output 0.0 after switching via button")


func _test_stick_drift_calibration_and_activation() -> void:
	var pad := InputRules.make_pad_state()
	# Healthy stick: tiny noise stays in deadzone, deliberate push activates.
	_check(
		not InputRules.should_activate_on_motion(pad, JOY_AXIS_LEFT_X, 0.12, "kbm"),
		"0.12 stick value inside deadzone must not activate"
	)
	_check(
		InputRules.should_activate_on_motion(pad, JOY_AXIS_LEFT_X, -0.55, "kbm"),
		"-0.55 stick tilt must activate gamepad"
	)

	# Drifted stick sitting at +0.28 in kbm settles its center.
	var drifted_pad := InputRules.make_pad_state()
	for _i in 15:
		_check(
			not InputRules.should_activate_on_motion(drifted_pad, JOY_AXIS_LEFT_X, 0.28, "kbm"),
			"+0.28 stick drift must not activate gamepad"
		)
		InputRules.step_stick(drifted_pad, JOY_AXIS_LEFT_X, 0.28, "kbm", 0.02)
	_check(
		is_equal_approx(InputRules.step_stick(drifted_pad, JOY_AXIS_LEFT_X, 0.28, "gamepad", 0.016), 0.0),
		"calibrated +0.28 stick drift must yield 0.0 steer"
	)
	_check(
		is_equal_approx(InputRules.step_stick(drifted_pad, JOY_AXIS_LEFT_X, 1.0, "gamepad", 0.016), 1.0),
		"drifted stick must still reach +1.0"
	)
	_check(
		is_equal_approx(InputRules.step_stick(drifted_pad, JOY_AXIS_LEFT_X, -1.0, "gamepad", 0.016), -1.0),
		"drifted stick must still reach -1.0"
	)


func _test_unknown_axis_ignored() -> void:
	var pad := InputRules.make_pad_state()
	_check(
		not InputRules.should_activate_on_motion(pad, 6 as JoyAxis, 1.0, "kbm"),
		"unmapped axis 6 must never switch active_device to gamepad"
	)
