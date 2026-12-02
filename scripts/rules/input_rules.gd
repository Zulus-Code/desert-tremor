class_name InputRules
extends RefCounted
## Pure gamepad axis calibration and device-switching rules: filters resting drift/jitter and prevents phantom input.

const STICK_DEADZONE := 0.14
const TRIGGER_DEADZONE := 0.06
const TRIGGER_MAX_REST := 0.60
const STICK_MAX_REST := 0.45
const TRIGGER_SWITCH_THRESHOLD := 0.35
const STICK_SWITCH_THRESHOLD := 0.25
const IDLE_SETTLE_TOLERANCE := 0.06
const IDLE_SETTLE_SEC := 0.20
const TRIGGER_SNAP_EPS := 0.02


static func make_pad_state() -> Dictionary:
	return {
		"triggers": {},
		"sticks": {},
	}


static func shape_trigger(raw_input: float, rest: float = 0.0) -> float:
	var raw := clampf(raw_input, 0.0, 1.0)
	var base := clampf(rest, 0.0, TRIGGER_MAX_REST)
	var span := maxf(1.0 - base, 0.25)
	var rel := clampf((raw - base) / span, 0.0, 1.0)
	if rel < TRIGGER_DEADZONE:
		return 0.0
	return (rel - TRIGGER_DEADZONE) / (1.0 - TRIGGER_DEADZONE)


static func shape_axis(raw_input: float, rest: float = 0.0) -> float:
	var base := clampf(rest, -STICK_MAX_REST, STICK_MAX_REST)
	var offset := raw_input - base
	var span := (1.0 - base) if offset >= 0.0 else (1.0 + base)
	var norm_val := clampf(offset / maxf(span, 0.25), -1.0, 1.0)
	var mag := absf(norm_val)
	if mag < STICK_DEADZONE:
		return 0.0
	var shaped := (mag - STICK_DEADZONE) / (1.0 - STICK_DEADZONE)
	return signf(norm_val) * pow(shaped, 1.35)


static func step_trigger(
	pad_state: Dictionary,
	axis: JoyAxis,
	raw_input: float,
	active_device: String,
	dt: float = 0.0
) -> float:
	var raw := clampf(raw_input, 0.0, 1.0)
	var triggers: Dictionary = pad_state["triggers"]
	var st := _ensure_axis(triggers, axis)
	var rest := float(st["rest"])

	if not bool(st["initialized"]):
		if raw <= 0.001:
			return 0.0
		st["initialized"] = true
		rest = raw if raw <= TRIGGER_MAX_REST else 0.0
		st["rest"] = rest
		_update_idle_plateau(st, raw, 0.0)
		return shape_trigger(raw, rest)

	if active_device == "kbm":
		if _update_idle_plateau(st, raw, dt):
			var plateau_top := float(st["max_in_band"])
			if plateau_top <= TRIGGER_MAX_REST:
				rest = plateau_top
				st["rest"] = rest
		if raw <= TRIGGER_SNAP_EPS or raw < rest - IDLE_SETTLE_TOLERANCE:
			rest = minf(rest, raw)
			st["rest"] = rest
	else:
		st["has_anchor"] = false
		if raw <= TRIGGER_SNAP_EPS or raw < rest - IDLE_SETTLE_TOLERANCE:
			rest = minf(rest, raw)
			st["rest"] = rest

	return shape_trigger(raw, rest)


static func step_stick(
	pad_state: Dictionary,
	axis: JoyAxis,
	raw_input: float,
	active_device: String,
	dt: float = 0.0
) -> float:
	var raw := clampf(raw_input, -1.0, 1.0)
	var sticks: Dictionary = pad_state["sticks"]
	var st := _ensure_axis(sticks, axis)
	var rest := float(st["rest"])

	if active_device == "kbm":
		if _update_idle_plateau(st, raw, dt):
			var center := (float(st["min_in_band"]) + float(st["max_in_band"])) * 0.5
			if absf(center) <= STICK_MAX_REST:
				rest = center
				st["rest"] = rest
	else:
		st["has_anchor"] = false

	return shape_axis(raw, rest)


static func should_activate_on_motion(
	pad_state: Dictionary,
	axis: JoyAxis,
	raw_value: float,
	active_device: String
) -> bool:
	if axis == JOY_AXIS_TRIGGER_LEFT or axis == JOY_AXIS_TRIGGER_RIGHT:
		return step_trigger(pad_state, axis, raw_value, active_device, 0.0) >= TRIGGER_SWITCH_THRESHOLD
	if (
		axis == JOY_AXIS_LEFT_X
		or axis == JOY_AXIS_LEFT_Y
		or axis == JOY_AXIS_RIGHT_X
		or axis == JOY_AXIS_RIGHT_Y
	):
		return absf(step_stick(pad_state, axis, raw_value, active_device, 0.0)) >= STICK_SWITCH_THRESHOLD
	return false


static func _ensure_axis(bucket: Dictionary, axis: JoyAxis) -> Dictionary:
	if not bucket.has(axis):
		bucket[axis] = {
			"initialized": false,
			"has_anchor": false,
			"rest": 0.0,
			"anchor": 0.0,
			"min_in_band": 0.0,
			"max_in_band": 0.0,
			"stable_sec": 0.0,
		}
	return bucket[axis]


static func _update_idle_plateau(st: Dictionary, raw: float, dt: float) -> bool:
	if not bool(st["has_anchor"]):
		st["has_anchor"] = true
		st["anchor"] = raw
		st["min_in_band"] = raw
		st["max_in_band"] = raw
		st["stable_sec"] = 0.0
		return false
	var anchor := float(st["anchor"])
	if absf(raw - anchor) <= IDLE_SETTLE_TOLERANCE:
		st["stable_sec"] = float(st["stable_sec"]) + maxf(dt, 0.0)
		st["min_in_band"] = minf(float(st["min_in_band"]), raw)
		st["max_in_band"] = maxf(float(st["max_in_band"]), raw)
		return float(st["stable_sec"]) >= IDLE_SETTLE_SEC
	st["anchor"] = raw
	st["min_in_band"] = raw
	st["max_in_band"] = raw
	st["stable_sec"] = 0.0
	return false
