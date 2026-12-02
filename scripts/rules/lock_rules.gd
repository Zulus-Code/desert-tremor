class_name LockRules
extends RefCounted
## Pure lock-on targeting rules: acquire range, break hysteresis, elevation limits, and target selection.

const ACQUIRE_RANGE := 32.0
const BREAK_RANGE := 38.0
const MIN_PITCH_DEG := -30.0
const MAX_PITCH_DEG := 26.0
const MIN_KEEP_PITCH_DEG := -55.0
const MAX_KEEP_PITCH_DEG := 38.0
const LOS_BREAK_GRACE_SEC := 0.85


static func compute_turret_angles_deg(origin: Vector3, rig_basis: Basis, target_pos: Vector3) -> Vector2:
	var local_dir := rig_basis.inverse() * (target_pos - origin)
	var horiz := sqrt(local_dir.x * local_dir.x + local_dir.z * local_dir.z)
	var yaw_deg := rad_to_deg(atan2(-local_dir.x, -local_dir.z))
	var pitch_deg := rad_to_deg(atan2(local_dir.y, maxf(horiz, 0.0001)))
	return Vector2(yaw_deg, pitch_deg)


static func check_candidate(
	origin: Vector3,
	rig_basis: Basis,
	target_pos: Vector3,
	los_clear: bool,
	alive: bool,
	max_range: float,
	min_pitch_deg: float = MIN_PITCH_DEG,
	max_pitch_deg: float = MAX_PITCH_DEG
) -> Dictionary:
	if not alive:
		return {"ok": false, "reason": "dead", "distance": 0.0, "pitch_deg": 0.0}

	var dist := origin.distance_to(target_pos)
	if dist > max_range:
		return {"ok": false, "reason": "too_far", "distance": dist, "pitch_deg": 0.0}

	if not los_clear:
		return {"ok": false, "reason": "blocked", "distance": dist, "pitch_deg": 0.0}

	var angles := compute_turret_angles_deg(origin, rig_basis, target_pos)
	var pitch_deg := angles.y
	if pitch_deg < min_pitch_deg or pitch_deg > max_pitch_deg:
		return {"ok": false, "reason": "out_of_angle", "distance": dist, "pitch_deg": pitch_deg}

	return {"ok": true, "reason": "ok", "distance": dist, "pitch_deg": pitch_deg, "yaw_deg": angles.x}


static func can_acquire(
	origin: Vector3,
	rig_basis: Basis,
	target_pos: Vector3,
	los_clear: bool,
	alive: bool
) -> Dictionary:
	return check_candidate(origin, rig_basis, target_pos, los_clear, alive, ACQUIRE_RANGE, MIN_PITCH_DEG, MAX_PITCH_DEG)


static func should_keep_lock(
	origin: Vector3,
	rig_basis: Basis,
	target_pos: Vector3,
	los_clear: bool,
	alive: bool,
	los_blocked_sec: float = 0.0,
	los_grace_sec: float = 0.0
) -> Dictionary:
	var effective_los := los_clear or los_blocked_sec < los_grace_sec
	return check_candidate(
		origin,
		rig_basis,
		target_pos,
		effective_los,
		alive,
		BREAK_RANGE,
		MIN_KEEP_PITCH_DEG,
		MAX_KEEP_PITCH_DEG
	)


static func step_hold(
	origin: Vector3,
	rig_basis: Basis,
	target_pos: Vector3,
	los_clear: bool,
	alive: bool,
	prev_blocked_sec: float,
	dt: float
) -> Dictionary:
	var blocked_sec := 0.0 if los_clear else prev_blocked_sec + maxf(dt, 0.0)
	var res := should_keep_lock(
		origin,
		rig_basis,
		target_pos,
		los_clear,
		alive,
		blocked_sec,
		LOS_BREAK_GRACE_SEC
	)
	res["blocked_sec"] = blocked_sec
	return res


static func pick_best_target_id(
	origin: Vector3,
	forward_dir: Vector3,
	rig_basis: Basis,
	candidates: Array[Dictionary],
	current_id: String = "",
	cycle_dir: int = 0
) -> String:
	var valid: Array[Dictionary] = []
	for c in candidates:
		var chk := can_acquire(origin, rig_basis, c["pos"], c["los_clear"], c["alive"])
		if chk["ok"]:
			var dir := ((c["pos"] as Vector3) - origin).normalized()
			var align := forward_dir.normalized().dot(dir)
			var prio := float(c.get("priority", 0.0))
			var score := (1.0 - float(chk["distance"]) / ACQUIRE_RANGE) * 1.4 + align * 0.6 + prio
			valid.append({
				"id": String(c["id"]),
				"score": score,
				"azimuth": atan2(-dir.x, -dir.z),
			})

	if valid.is_empty():
		return ""

	if cycle_dir != 0 and valid.size() > 1 and not current_id.is_empty():
		valid.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["azimuth"]) < float(b["azimuth"])
		)
		for i in valid.size():
			if valid[i]["id"] == current_id:
				var next_i := (i + cycle_dir + valid.size()) % valid.size()
				return String(valid[next_i]["id"])

	var best := valid[0]
	for item in valid:
		if float(item["score"]) > float(best["score"]):
			best = item
	return String(best["id"])
