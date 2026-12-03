class_name DrivingRules
extends RefCounted
## Pure progressive steering curve, speed-sensitive max lock, and smoothed yaw dynamics.

const MAX_STEER_LOW_DEG := 22.0
const MAX_STEER_HIGH_DEG := 9.5
const HIGH_SPEED_REF := 26.0
const STEER_IN_RATE_DEG := 68.0
const STEER_COUNTER_RATE_DEG := 145.0
const STEER_RETURN_RATE_DEG := 125.0
const YAW_RESPONSE_TRACK := 10.5
const YAW_RESPONSE_SAND := 7.2
const LOW_SPEED_ASSIST_MPS := 3.6


static func compute_max_steer_deg(speed: float) -> float:
	var ratio := clampf(absf(speed) / HIGH_SPEED_REF, 0.0, 1.0)
	var curved := ratio * (0.65 + 0.35 * ratio)
	return lerpf(MAX_STEER_LOW_DEG, MAX_STEER_HIGH_DEG, curved)


static func step_steer_angle(
	current_steer_deg: float,
	steer_input: float,
	speed: float,
	dt: float
) -> float:
	var mag := clampf(absf(steer_input), 0.0, 1.0)
	var shaped := signf(steer_input) * lerpf(mag, mag * mag, 0.35)
	var max_steer := compute_max_steer_deg(speed)
	var target := shaped * max_steer

	var rate := STEER_RETURN_RATE_DEG
	if mag > 0.01:
		var countering := absf(current_steer_deg) > 1.0 and signf(target) != signf(current_steer_deg)
		rate = STEER_COUNTER_RATE_DEG if countering else STEER_IN_RATE_DEG

	return move_toward(current_steer_deg, target, rate * maxf(dt, 0.0))


static func step_yaw_rate(
	current_yaw_vel: float,
	speed: float,
	steer_deg: float,
	throttle: float,
	steer_input: float,
	wheelbase: float,
	on_track: bool,
	dt: float,
	collided: bool = false
) -> float:
	var steer_rad := deg_to_rad(steer_deg)
	var grip := 1.0 if on_track else 0.84
	var eff_speed := speed

	# Allow smooth low-speed/collision pull-out when the driver actively applies throttle + steering.
	var actively_maneuvering := absf(steer_input) > 0.05 and (absf(throttle) > 0.05 or collided)
	if actively_maneuvering and absf(eff_speed) < LOW_SPEED_ASSIST_MPS:
		var dir_sign := 1.0 if throttle >= -0.05 else -1.0
		if absf(speed) > 0.25 and absf(throttle) <= 0.05:
			dir_sign = signf(speed)
		eff_speed = dir_sign * LOW_SPEED_ASSIST_MPS

	var target_yaw_rate := (eff_speed / maxf(wheelbase, 0.5)) * tan(steer_rad) * grip
	var resp := YAW_RESPONSE_TRACK if on_track else YAW_RESPONSE_SAND
	var k := 1.0 - exp(-resp * maxf(dt, 0.0))
	return lerpf(current_yaw_vel, target_yaw_rate, k)
