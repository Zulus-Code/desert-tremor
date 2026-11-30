class_name TurretWeapons
extends Node3D
## Auto-tracking lock-on roof turret with overheating machine gun and MultiMesh tracers/sparks.

const TRACER_COUNT := 28
const SPARK_COUNT := 24
const BOLT_SPEED := 125.0
const FIRE_INTERVAL := 0.092
const DMG_PER_ROUND := 13.0

var locked_id := ""
var hover_candidate_id := ""
var nearest_id := ""
var nearest_reason := ""
var break_notice := ""
var break_timer := 0.0

var heat := 0.0
var overheated := false

var _yaw_deg := 0.0
var _pitch_deg := 6.0
var _fire_cd := 0.0
var _tracer_mm: MultiMeshInstance3D
var _spark_mm: MultiMeshInstance3D
var _tracers: Array[Dictionary] = []
var _sparks: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.seed = 3319


func build() -> void:
	_build_tracers()
	_build_sparks()


func reset_state() -> void:
	locked_id = ""
	hover_candidate_id = ""
	nearest_id = ""
	nearest_reason = ""
	break_notice = ""
	break_timer = 0.0
	heat = 0.0
	overheated = false
	_yaw_deg = 0.0
	_pitch_deg = 6.0
	for t in _tracers:
		t["active"] = false
	for s in _sparks:
		s["active"] = false


func step(delta: float, rig: BuggyRig, track: DesertTrack, train: LandTrain, input: InputController) -> Dictionary:
	if rig == null or rig.turret_pitch == null or rig.turret_yaw == null:
		return {}

	if break_timer > 0.0:
		break_timer = maxf(0.0, break_timer - delta)
		if break_timer <= 0.0:
			break_notice = ""

	var origin := rig.turret_pitch.global_position
	var rig_basis := rig.global_transform.basis
	var rig_fwd := -rig_basis.z
	var car_boxes := train.get_car_boxes()
	var candidates := train.get_lock_candidates()

	# Enrich candidates with live LOS check from buggy turret to target weak-point.
	var by_id := {}
	for c in candidates:
		var los := false
		if c["alive"]:
			los = track.has_line_of_sight(origin, c["pos"], car_boxes, int(c["car_index"]))
		c["los_clear"] = los
		by_id[String(c["id"])] = c

	# Handle Lock-On toggle or target cycling
	if input.lock_pressed:
		if not locked_id.is_empty():
			locked_id = ""
			break_notice = ""
		else:
			var picked := LockRules.pick_best_target_id(origin, rig_fwd, rig_basis, candidates)
			if not picked.is_empty():
				locked_id = picked
				break_notice = ""
				input.rumble(0.2, 0.35, 0.1)
			else:
				_set_acquire_failure_notice(origin, rig_basis, candidates)
				input.rumble(0.15, 0.0, 0.08)
	elif input.cycle_target_dir != 0 and not locked_id.is_empty():
		var next_id := LockRules.pick_best_target_id(origin, rig_fwd, rig_basis, candidates, locked_id, input.cycle_target_dir)
		if not next_id.is_empty():
			locked_id = next_id

	# Validate active lock (distance <= 38m, clear LOS, alive, elevation angles)
	var locked_info: Dictionary = {}
	if not locked_id.is_empty():
		if not by_id.has(locked_id):
			_break_lock("dead", input)
		else:
			var tgt: Dictionary = by_id[locked_id]
			var chk := LockRules.should_keep_lock(origin, rig_basis, tgt["pos"], tgt["los_clear"], tgt["alive"])
			if not chk["ok"]:
				_break_lock(String(chk["reason"]), input)
			else:
				locked_info = tgt
				locked_info["distance"] = chk["distance"]
				_slew_turret_to(float(chk["yaw_deg"]), float(chk["pitch_deg"]), delta)
	else:
		# Smoothly return turret toward neutral forward patrol when unlocked
		_slew_turret_to(0.0, 6.0, delta * 0.45)

	rig.turret_yaw.rotation.y = deg_to_rad(_yaw_deg)
	rig.turret_pitch.rotation.x = -deg_to_rad(_pitch_deg)

	# Compute best hover / nearest target for HUD guidance
	hover_candidate_id = LockRules.pick_best_target_id(origin, rig_fwd, rig_basis, candidates)
	_update_nearest(origin, rig_basis, candidates)

	# Firing & Heat
	_fire_cd = maxf(0.0, _fire_cd - delta)
	if input.fire_held and not overheated:
		heat = minf(1.0, heat + delta * 0.24)
		if heat >= 1.0:
			overheated = true
		if _fire_cd <= 0.0:
			_fire_cd = FIRE_INTERVAL
			_fire_round(rig, locked_info, train, input)
	else:
		heat = maxf(0.0, heat - delta * 0.34)
		if overheated and heat <= 0.25:
			overheated = false

	_update_tracers(delta)
	_update_sparks(delta)

	return {
		"locked_target": locked_info,
		"hover_target": by_id.get(hover_candidate_id, {}),
		"nearest_target": by_id.get(nearest_id, {}),
		"nearest_reason": nearest_reason,
		"break_notice": break_notice,
	}


func _break_lock(reason: String, input: InputController) -> void:
	locked_id = ""
	break_timer = 1.9
	match reason:
		"too_far":
			break_notice = "СРЫВ ЗАХВАТА: ДАЛЕКО (>%d м)" % int(LockRules.BREAK_RANGE)
		"blocked":
			break_notice = "СРЫВ ЗАХВАТА: ПРЕПЯТСТВИЕ"
		"out_of_angle":
			break_notice = "СРЫВ ЗАХВАТА: ВНЕ УГЛОВ ТУРЕЛИ"
		"dead":
			break_notice = "УЗЕЛ УНИЧТОЖЕН"
		_:
			break_notice = "ЗАХВАТ СБРОШЕН"
	input.rumble(0.25, 0.1, 0.12)


func _set_acquire_failure_notice(origin: Vector3, rig_basis: Basis, candidates: Array[Dictionary]) -> void:
	_update_nearest(origin, rig_basis, candidates)
	break_timer = 1.6
	match nearest_reason:
		"too_far":
			break_notice = "НЕ ДОСТУПНО: ПОДЪЕДЬ В <= %d м" % int(LockRules.ACQUIRE_RANGE)
		"blocked":
			break_notice = "НЕТ ПРОСТРЕЛА: ПРЕПЯТСТВИЕ"
		"out_of_angle":
			break_notice = "ВНЕ УГЛОВ НАВЕДЕНИЯ"
		_:
			break_notice = "НЕТ ЦЕЛЕЙ"


func _update_nearest(origin: Vector3, rig_basis: Basis, candidates: Array[Dictionary]) -> void:
	nearest_id = ""
	nearest_reason = ""
	var best_d := 1e9
	for c in candidates:
		if not c["alive"]:
			continue
		var d := origin.distance_to(c["pos"])
		if d < best_d:
			best_d = d
			nearest_id = String(c["id"])
			var chk := LockRules.can_acquire(origin, rig_basis, c["pos"], c["los_clear"], true)
			nearest_reason = String(chk["reason"])


func _slew_turret_to(target_yaw_deg: float, target_pitch_deg: float, delta: float) -> void:
	var dy := wrapf(target_yaw_deg - _yaw_deg, -180.0, 180.0)
	var max_yaw_step := 280.0 * delta
	_yaw_deg = wrapf(_yaw_deg + clampf(dy, -max_yaw_step, max_yaw_step), -180.0, 180.0)
	var clamped_pitch := clampf(target_pitch_deg, LockRules.MIN_PITCH_DEG, LockRules.MAX_PITCH_DEG)
	_pitch_deg = move_toward(_pitch_deg, clamped_pitch, 160.0 * delta)


func _fire_round(rig: BuggyRig, locked_info: Dictionary, train: LandTrain, input: InputController) -> void:
	var barrel_dir := (-rig.turret_pitch.global_transform.basis.z).normalized()
	var muzzle := rig.turret_pitch.global_position + barrel_dir * 1.45 + Vector3(0.0, 0.08, 0.0)
	_spawn_tracer(muzzle, barrel_dir)
	input.rumble(0.18, 0.08, 0.05)

	if not locked_info.is_empty():
		var to_tgt: Vector3 = (locked_info["pos"] as Vector3) - rig.turret_pitch.global_position
		var dist := to_tgt.length()
		if dist > 0.1 and barrel_dir.dot(to_tgt / dist) >= 0.985:
			var res := train.apply_hit(String(locked_info["id"]), DMG_PER_ROUND)
			if res.get("hit", false):
				_spawn_sparks(res["pos"], 5 if res.get("destroyed", false) else 2)
				if res.get("destroyed", false):
					input.rumble(0.55, 0.75, 0.22)
	else:
		# Manual/blind shot along barrel line against train targets
		var best_t := 45.0
		var hit_id := ""
		for c in train.get_lock_candidates():
			if not c["alive"]:
				continue
			var to_c := (c["pos"] as Vector3) - muzzle
			var proj := to_c.dot(barrel_dir)
			if proj > 0.0 and proj < best_t:
				var perp2 := to_c.length_squared() - proj * proj
				if perp2 <= 1.25 * 1.25:
					best_t = proj
					hit_id = String(c["id"])
		if not hit_id.is_empty():
			var res := train.apply_hit(hit_id, DMG_PER_ROUND)
			if res.get("hit", false):
				_spawn_sparks(res["pos"], 4 if res.get("destroyed", false) else 2)


func _build_tracers() -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.08, 0.08, 1.7)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.88, 0.38)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.75, 0.18)
	mat.emission_energy_multiplier = 3.5
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = TRACER_COUNT
	for i in TRACER_COUNT:
		_tracers.append({"active": false, "pos": Vector3.ZERO, "vel": Vector3.ZERO, "life": 0.0})
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -100, 0)))

	_tracer_mm = MultiMeshInstance3D.new()
	_tracer_mm.name = "PlayerTracers"
	_tracer_mm.multimesh = mm
	_tracer_mm.material_override = mat
	_tracer_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_tracer_mm)


func _build_sparks() -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.22, 0.22, 0.22)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.55, 0.14)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.48, 0.08)
	mat.emission_energy_multiplier = 3.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = SPARK_COUNT
	for i in SPARK_COUNT:
		_sparks.append({"active": false, "pos": Vector3.ZERO, "vel": Vector3.ZERO, "life": 0.0})
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -100, 0)))

	_spark_mm = MultiMeshInstance3D.new()
	_spark_mm.name = "ImpactSparks"
	_spark_mm.multimesh = mm
	_spark_mm.material_override = mat
	_spark_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_spark_mm)


func _spawn_tracer(from_pos: Vector3, dir: Vector3) -> void:
	for t in _tracers:
		if not t["active"]:
			t["active"] = true
			t["pos"] = from_pos
			t["vel"] = dir * BOLT_SPEED
			t["life"] = 0.45
			return


func _spawn_sparks(pos: Vector3, count: int) -> void:
	var spawned := 0
	for s in _sparks:
		if not s["active"]:
			s["active"] = true
			s["pos"] = pos
			s["vel"] = Vector3(
				_rng.randf_range(-6.0, 6.0),
				_rng.randf_range(2.5, 8.5),
				_rng.randf_range(-6.0, 6.0)
			)
			s["life"] = _rng.randf_range(0.22, 0.42)
			spawned += 1
			if spawned >= count:
				return


func _update_tracers(delta: float) -> void:
	var mm := _tracer_mm.multimesh
	for i in _tracers.size():
		var t := _tracers[i]
		if not t["active"]:
			mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -100, 0)))
			continue
		t["life"] -= delta
		if t["life"] <= 0.0:
			t["active"] = false
			mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -100, 0)))
			continue
		var pos: Vector3 = t["pos"] + (t["vel"] as Vector3) * delta
		t["pos"] = pos
		var dir_v := (t["vel"] as Vector3).normalized()
		var up_ref := Vector3.FORWARD if absf(dir_v.y) > 0.98 else Vector3.UP
		var basis := Basis.looking_at(dir_v, up_ref)
		mm.set_instance_transform(i, Transform3D(basis, pos))


func _update_sparks(delta: float) -> void:
	var mm := _spark_mm.multimesh
	for i in _sparks.size():
		var s := _sparks[i]
		if not s["active"]:
			mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -100, 0)))
			continue
		s["life"] -= delta
		if s["life"] <= 0.0:
			s["active"] = false
			mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -100, 0)))
			continue
		var vel: Vector3 = s["vel"]
		vel.y -= 18.0 * delta
		s["vel"] = vel
		var pos: Vector3 = s["pos"] + vel * delta
		s["pos"] = pos
		var sc := clampf(float(s["life"]) * 3.0, 0.2, 1.2)
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * sc), pos))
