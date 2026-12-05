class_name Turret
extends Node3D
## Roof turret aiming, LockRules target selection/cycling, and ~3 shots/s tracer firing.

const FIRE_INTERVAL := 0.33
const TRACER_DURATION := 0.05
const HIT_FLASH_DURATION := 0.09
const MAX_SHOT_RANGE := 42.0
const YAW_SLEW_DEG := 280.0
const PITCH_SLEW_DEG := 160.0
const IDLE_PITCH_DEG := 4.0
const IDLE_RETURN_FACTOR := 0.45
const MUZZLE_LOCAL := Vector3(0.0, 0.20, -1.06)
const TRACER_POOL_SIZE := 8
const FLASH_POOL_SIZE := 4
const LOS_CACHE_INTERVAL := 1.0 / 8.0

## Every shot, for mirroring tracers to co-op teammates.
signal shot_fired(start_pos: Vector3, end_pos: Vector3)
## A shot that actually hurt a worm; co-op clients forward it to the host.
signal worm_damaged(worm_id: String, amount: float, killed: bool)

var locked_id := ""
var damage_mult := 1.0

var _yaw_deg := 0.0
var _pitch_deg := IDLE_PITCH_DEG
var _fire_cd := 0.0
var _elapsed := 0.0
var _los_blocked_sec := 0.0
var _los_cache: Dictionary = {}
var _tracers: Array[Dictionary] = []
var _flashes: Array[Dictionary] = []


func _init() -> void:
	_build_tracer_pool()
	_build_flash_pool()


func reset() -> void:
	locked_id = ""
	_yaw_deg = 0.0
	_pitch_deg = IDLE_PITCH_DEG
	_fire_cd = 0.0
	_elapsed = 0.0
	_los_blocked_sec = 0.0
	_los_cache.clear()
	for t in _tracers:
		t["life"] = 0.0
		(t["node"] as MeshInstance3D).visible = false
	for f in _flashes:
		f["life"] = 0.0
		(f["node"] as MeshInstance3D).visible = false


func step(
	delta: float,
	rig: BuggyRig,
	track: DesertTrack,
	input: InputController,
	worms: Array[Dictionary],
	bump_positions: Dictionary = {}
) -> Dictionary:
	_elapsed += maxf(delta, 0.0)
	_update_effects(delta)
	if rig == null or rig.turret_yaw == null or rig.turret_pitch == null:
		return {}

	var origin := rig.turret_pitch.global_position
	var rig_basis := rig.global_transform.basis
	var rig_fwd := -rig_basis.z

	var candidates: Array[Dictionary] = []
	var by_id: Dictionary = {}
	for w in worms:
		var wid := String(w.get("id", ""))
		var alive := not bool(w.get("dead", false)) and float(w.get("hp", WormRules.WORM_HP)) > 0.0
		if not alive or wid.is_empty():
			if not wid.is_empty():
				_los_cache.erase(wid)
			continue

		var pos := _resolve_bump_pos(w, wid, track, bump_positions)
		var los_entry := _cached_los(wid, origin, pos, track)
		var phase := String(w.get("phase", WormRules.PHASE_DORMANT))
		var prio := 1.0 if phase == WormRules.PHASE_VULNERABLE else (0.5 if phase == WormRules.PHASE_ATTACK else 0.1)
		var cand := {
			"id": wid,
			"pos": pos,
			"los_clear": bool(los_entry["los_clear"]),
			"los_time": float(los_entry["los_time"]),
			"alive": true,
			"priority": prio,
			"hp": float(w.get("hp", WormRules.WORM_HP)),
			"max_hp": float(w.get("max_hp", WormRules.WORM_HP)),
			"phase": phase,
			"label": String(w.get("label", "Грабоид")),
		}
		candidates.append(cand)
		by_id[wid] = cand

	if input.lock_pressed:
		_handle_lock_toggle(origin, rig_fwd, rig_basis, candidates, input)

	var locked_info: Dictionary = {}
	if not locked_id.is_empty():
		if by_id.has(locked_id):
			var tgt: Dictionary = by_id[locked_id]
			var chk := LockRules.step_hold(
				origin,
				rig_basis,
				tgt["pos"],
				bool(tgt["los_clear"]),
				true,
				_los_blocked_sec,
				delta
			)
			_los_blocked_sec = float(chk["blocked_sec"])
			if bool(chk["ok"]):
				var angles := LockRules.compute_turret_angles_deg(origin, rig_basis, tgt["pos"])
				_slew_to(angles.x, angles.y, delta)
				locked_info = tgt.duplicate()
				locked_info["distance"] = float(chk["distance"])
				locked_info["label"] = _format_locked_label(String(tgt["label"]), String(tgt["phase"]))
			else:
				locked_id = ""
				_los_blocked_sec = 0.0
		else:
			locked_id = ""
			_los_blocked_sec = 0.0

	if locked_id.is_empty():
		_slew_to(0.0, IDLE_PITCH_DEG, delta * IDLE_RETURN_FACTOR)

	rig.turret_yaw.rotation.y = deg_to_rad(_yaw_deg)
	rig.turret_pitch.rotation.x = deg_to_rad(_pitch_deg)

	_fire_cd = maxf(0.0, _fire_cd - delta)
	if input.fire_held and _fire_cd <= 0.0:
		_fire_cd = FIRE_INTERVAL
		_fire_shot(rig, input, worms, by_id, locked_info)

	var hover_id := LockRules.pick_best_target_id(origin, rig_fwd, rig_basis, candidates)
	var nearest := _find_nearest(origin, rig_basis, candidates)
	return {
		"locked_target": locked_info,
		"hover_target": by_id.get(hover_id, {}),
		"nearest_target": nearest.get("target", {}),
		"nearest_reason": String(nearest.get("reason", "")),
	}


func _cached_los(wid: String, origin: Vector3, pos: Vector3, track: DesertTrack) -> Dictionary:
	if origin.distance_squared_to(pos) > MAX_SHOT_RANGE * MAX_SHOT_RANGE:
		return {"los_clear": false, "los_time": -1.0}
	if _los_cache.has(wid):
		var cached: Dictionary = _los_cache[wid]
		if _elapsed - float(cached.get("los_time", -1.0)) < LOS_CACHE_INTERVAL:
			return cached

	var los_clear := track.has_line_of_sight(origin, pos) if track != null else true
	var entry := {
		"los_clear": los_clear,
		"los_time": _elapsed,
	}
	_los_cache[wid] = entry
	return entry


func _resolve_bump_pos(
	worm: Dictionary,
	wid: String,
	track: DesertTrack,
	bump_positions: Dictionary
) -> Vector3:
	if bump_positions.has(wid):
		return bump_positions[wid] as Vector3
	var wp: Vector3 = worm.get("pos", Vector3.ZERO)
	var y := track.sample_height(wp.x, wp.z) + 0.35 if track != null else wp.y + 0.35
	return Vector3(wp.x, y, wp.z)


func _handle_lock_toggle(
	origin: Vector3,
	rig_fwd: Vector3,
	rig_basis: Basis,
	candidates: Array[Dictionary],
	input: InputController
) -> void:
	if locked_id.is_empty():
		var picked := LockRules.pick_best_target_id(origin, rig_fwd, rig_basis, candidates)
		if not picked.is_empty():
			locked_id = picked
			_los_blocked_sec = 0.0
			input.rumble(0.2, 0.35, 0.1)
		else:
			input.rumble(0.12, 0.0, 0.06)
		return

	var cycled := LockRules.pick_best_target_id(origin, rig_fwd, rig_basis, candidates, locked_id, 1)
	if not cycled.is_empty() and cycled != locked_id:
		locked_id = cycled
		_los_blocked_sec = 0.0
		input.rumble(0.2, 0.35, 0.1)
		return

	locked_id = ""
	_los_blocked_sec = 0.0
	input.rumble(0.12, 0.0, 0.06)


func _format_locked_label(base_label: String, phase: String) -> String:
	if phase == WormRules.PHASE_VULNERABLE:
		return "%s [УЯЗВИМ]" % base_label
	if phase == WormRules.PHASE_ATTACK:
		return "%s [АТАКА]" % base_label
	return "%s [под землёй]" % base_label


func _find_nearest(origin: Vector3, rig_basis: Basis, candidates: Array[Dictionary]) -> Dictionary:
	var best_d := 1e9
	var best_cand: Dictionary = {}
	var best_reason := ""
	for c in candidates:
		var d := origin.distance_to(c["pos"] as Vector3)
		if d < best_d:
			best_d = d
			best_cand = c
			var chk := LockRules.can_acquire(origin, rig_basis, c["pos"], c["los_clear"], true)
			best_reason = String(chk["reason"])
	return {"target": best_cand, "reason": best_reason}


func _slew_to(target_yaw_deg: float, target_pitch_deg: float, delta: float) -> void:
	var dy := wrapf(target_yaw_deg - _yaw_deg, -180.0, 180.0)
	var max_yaw := YAW_SLEW_DEG * delta
	_yaw_deg = wrapf(_yaw_deg + clampf(dy, -max_yaw, max_yaw), -180.0, 180.0)
	var clamped_pitch := clampf(target_pitch_deg, LockRules.MIN_PITCH_DEG, LockRules.MAX_PITCH_DEG)
	_pitch_deg = move_toward(_pitch_deg, clamped_pitch, PITCH_SLEW_DEG * delta)


func _fire_shot(
	rig: BuggyRig,
	input: InputController,
	worms: Array[Dictionary],
	by_id: Dictionary,
	locked_info: Dictionary
) -> void:
	var muzzle := rig.turret_pitch.to_global(MUZZLE_LOCAL)
	var barrel_dir := (-rig.turret_pitch.global_transform.basis.z).normalized()

	var hit_id := ""
	var end_pos := muzzle + barrel_dir * MAX_SHOT_RANGE

	if not locked_info.is_empty():
		var tgt_pos: Vector3 = locked_info["pos"]
		var to_tgt := tgt_pos - muzzle
		var dist := to_tgt.length()
		if dist > 0.1 and barrel_dir.dot(to_tgt / dist) >= 0.94:
			hit_id = String(locked_info["id"])
			end_pos = tgt_pos
	else:
		var best_proj := MAX_SHOT_RANGE
		for wid in by_id.keys():
			var c: Dictionary = by_id[wid]
			if not bool(c["los_clear"]):
				continue
			var to_c := (c["pos"] as Vector3) - muzzle
			var proj := to_c.dot(barrel_dir)
			if proj > 0.0 and proj < best_proj:
				var perp2 := to_c.length_squared() - proj * proj
				if perp2 <= 1.45 * 1.45:
					best_proj = proj
					hit_id = String(wid)
					end_pos = c["pos"]

	_spawn_tracer(muzzle, end_pos)
	shot_fired.emit(muzzle, end_pos)

	if not hit_id.is_empty():
		var damaged := _apply_shot_damage(hit_id, worms, end_pos, input)
		if damaged:
			return

	input.rumble(0.12, 0.05, 0.04)


func _apply_shot_damage(
	hit_id: String,
	worms: Array[Dictionary],
	hit_pos: Vector3,
	input: InputController
) -> bool:
	for i in worms.size():
		if String(worms[i].get("id", "")) != hit_id:
			continue
		var in_window := String(worms[i].get("phase", "")) == WormRules.PHASE_VULNERABLE
		var dmg := WormRules.DAMAGE_PER_HIT * maxf(damage_mult, 0.0)
		var updated := WormRules.damage_worm(worms[i], dmg, in_window)
		worms[i] = updated
		if bool(updated.get("damaged", false)):
			worm_damaged.emit(hit_id, float(updated.get("damage_taken", dmg)), bool(updated.get("dead", false)))
			_spawn_flash(hit_pos)
			if bool(updated.get("dead", false)):
				input.rumble(0.55, 0.80, 0.20)
			else:
				input.rumble(0.28, 0.45, 0.08)
			return true
		return false
	return false


## Draws a teammate's tracer received over the network.
func spawn_remote_tracer(start_pos: Vector3, end_pos: Vector3) -> void:
	_spawn_tracer(start_pos, end_pos)


func _spawn_tracer(start_pos: Vector3, end_pos: Vector3) -> void:
	var diff := end_pos - start_pos
	var dist := diff.length()
	if dist < 0.05:
		return
	var dir := diff / dist
	var ref := Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.99 else Vector3.UP
	var cyl_basis := (Basis.looking_at(dir, ref) * Basis(Vector3.RIGHT, -PI * 0.5)).scaled_local(Vector3(1.0, dist, 1.0))
	var mid := (start_pos + end_pos) * 0.5

	for slot in _tracers:
		if float(slot["life"]) <= 0.0:
			var mi := slot["node"] as MeshInstance3D
			mi.global_transform = Transform3D(cyl_basis, mid)
			mi.visible = true
			slot["life"] = TRACER_DURATION
			return


func _spawn_flash(pos: Vector3) -> void:
	for slot in _flashes:
		if float(slot["life"]) <= 0.0:
			var mi := slot["node"] as MeshInstance3D
			mi.global_position = pos
			mi.scale = Vector3.ONE
			mi.visible = true
			slot["life"] = HIT_FLASH_DURATION
			return


func _update_effects(delta: float) -> void:
	for slot in _tracers:
		var life := float(slot["life"])
		if life > 0.0:
			life -= delta
			slot["life"] = life
			if life <= 0.0:
				(slot["node"] as MeshInstance3D).visible = false

	for slot in _flashes:
		var life := float(slot["life"])
		if life > 0.0:
			life -= delta
			slot["life"] = life
			var mi := slot["node"] as MeshInstance3D
			if life <= 0.0:
				mi.visible = false
			else:
				var s := lerpf(0.3, 1.3, life / HIT_FLASH_DURATION)
				mi.scale = Vector3.ONE * s


func _build_tracer_pool() -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.022
	mesh.bottom_radius = 0.022
	mesh.height = 1.0
	mesh.radial_segments = 6

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.92, 0.45)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.74, 0.18)
	mat.emission_energy_multiplier = 3.2
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	for i in TRACER_POOL_SIZE:
		var mi := MeshInstance3D.new()
		mi.name = "Tracer_%d" % i
		mi.mesh = mesh
		mi.material_override = mat
		mi.visible = false
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_tracers.append({"node": mi, "life": 0.0})


func _build_flash_pool() -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 0.32
	mesh.height = 0.64
	mesh.radial_segments = 6
	mesh.rings = 3

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.45, 0.16)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.35, 0.10)
	mat.emission_energy_multiplier = 2.8
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	for i in FLASH_POOL_SIZE:
		var mi := MeshInstance3D.new()
		mi.name = "HitFlash_%d" % i
		mi.mesh = mesh
		mi.material_override = mat
		mi.visible = false
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_flashes.append({"node": mi, "life": 0.0})
