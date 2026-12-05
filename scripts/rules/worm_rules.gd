class_name WormRules
extends RefCounted
## Pure underground worm rules: vibration noise, state machine, attack resolution, damage, and radar pings.

const DIG_SPEED := 14.0
const ATTACK_RADIUS := 6.0
const VULNERABLE_SEC := 2.5
const WORM_HP := 100.0
const SPITTER_HP := 150.0
const NOISE_BASE := 3.0
const NOISE_PER_SPEED := 3.0
const BOOST_NOISE := 45.0
const DAMAGE_PER_HIT := 25.0

const VARIANT_NORMAL := "normal"
const VARIANT_SPITTER := "spitter"
const VARIANT_BOSS := "boss"
const SPITTER_RANGE := 24.0
const SPITTER_MIN_RANGE := 6.5
const SPITTER_COOLDOWN_SEC := 2.4
const SPIT_FLIGHT_SEC := 0.65
const ACID_SPLASH_RADIUS := 4.4
const ACID_SPIT_DAMAGE := 20.0
const ACID_POOL_DURATION := 5.5
const ACID_POOL_DPS := 12.0

const DECOY_NOISE_RADIUS := 78.0
const DECOY_DURATION := 10.0
const DECOY_COOLDOWN := 12.0
const DECOY_THROW_DIST := 11.0
const DECOY_FLIGHT_SEC := 0.28

const TELEGRAPH_SEC := 1.5
const RETREAT_SEC := 2.0
const TIMER_EPS := 0.0001

const PHASE_DORMANT := "dormant"
const PHASE_APPROACH := "approach"
const PHASE_ATTACK := "attack"
const PHASE_VULNERABLE := "vulnerable"
const PHASE_RETREAT := "retreat"


static func noise_radius(speed: float, boosting: bool) -> float:
	var bonus := BOOST_NOISE if boosting else 0.0
	return NOISE_BASE + absf(speed) * NOISE_PER_SPEED + bonus


static func step_worm(
	worm: Dictionary,
	player: Dictionary,
	dt: float,
	rock_check: Callable = Callable(),
	decoys: Array = []
) -> Dictionary:
	var out := worm.duplicate()
	out["just_attacked"] = false
	var hp := float(out.get("hp", WORM_HP))
	if _is_dead(out):
		out["hp"] = maxf(0.0, hp)
		out["dead"] = true
		return out

	out["hp"] = hp
	out["dead"] = false
	var step_dt := maxf(dt, 0.0)
	if out.has("spit_cd"):
		out["spit_cd"] = maxf(0.0, float(out["spit_cd"]) - step_dt)
	var phase := String(out.get("phase", PHASE_DORMANT))
	if step_dt <= 0.0:
		out["phase"] = phase
		return out

	var effective_decoys: Array = decoys if not decoys.is_empty() else (player.get("decoys", []) as Array)
	match phase:
		PHASE_DORMANT:
			return _step_dormant(out, player, step_dt, rock_check, effective_decoys)
		PHASE_APPROACH:
			return _step_approach(out, player, step_dt, rock_check, effective_decoys)
		PHASE_ATTACK:
			return _step_attack(out, player, step_dt, effective_decoys)
		PHASE_VULNERABLE:
			return _step_vulnerable(out, step_dt)
		PHASE_RETREAT:
			return _step_retreat(out, player, step_dt, rock_check)

	out["phase"] = PHASE_DORMANT
	return out


static func resolve_attack(worm: Dictionary, player: Dictionary) -> Dictionary:
	var worm_pos := _get_vec3(worm, "pos")
	var player_pos := _get_vec3(player, "pos")
	var dist := _xz_distance(worm_pos, player_pos)
	if _is_dead(worm):
		return {
			"hit": false,
			"damage": 0.0,
			"vulnerable_sec": 0.0,
			"distance": dist,
			"reason": "dead",
		}

	var noise := _player_noise(player)
	var in_radius := dist <= ATTACK_RADIUS
	var noisy_enough := dist <= noise
	var hit := in_radius and noisy_enough
	var reason := "hit" if hit else ("too_quiet" if in_radius else "out_of_range")
	return {
		"hit": hit,
		"damage": DAMAGE_PER_HIT if hit else 0.0,
		"vulnerable_sec": VULNERABLE_SEC,
		"distance": dist,
		"reason": reason,
	}


static func damage_worm(worm: Dictionary, amount: float, in_window: bool) -> Dictionary:
	var out := worm.duplicate()
	var prev_hp := maxf(0.0, float(out.get("hp", WORM_HP)))
	if _is_dead(out):
		out["hp"] = 0.0
		out["dead"] = true
		out["damaged"] = false
		out["damage_taken"] = 0.0
		return out

	if not in_window or amount <= 0.0:
		out["hp"] = prev_hp
		out["dead"] = false
		out["damaged"] = false
		out["damage_taken"] = 0.0
		return out

	var new_hp := maxf(0.0, prev_hp - amount)
	var is_dead := new_hp <= 0.0
	out["hp"] = new_hp
	out["dead"] = is_dead
	out["damaged"] = new_hp < prev_hp
	out["damage_taken"] = prev_hp - new_hp
	return out


static func radar_pings(worms: Array, origin: Vector3, forward: Vector3, max_range: float) -> Array:
	var pings: Array = []
	if max_range <= 0.0:
		return pings

	var fwd := Vector3(forward.x, 0.0, forward.z)
	if fwd.length_squared() <= 0.000001:
		fwd = Vector3.FORWARD
	else:
		fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP).normalized()

	for item in worms:
		if not (item is Dictionary):
			continue
		var w: Dictionary = item
		if _is_dead(w):
			continue

		var w_pos := _get_vec3(w, "pos")
		var delta := Vector3(w_pos.x - origin.x, 0.0, w_pos.z - origin.z)
		var dist := delta.length()
		if dist > max_range:
			continue

		var angle_deg := 0.0
		if dist > 0.0001:
			var dir := delta / dist
			var side := dir.dot(right)
			var ahead := dir.dot(fwd)
			angle_deg = rad_to_deg(atan2(side, ahead))
			if is_equal_approx(absf(angle_deg), 180.0):
				angle_deg = 180.0

		var strength := clampf(1.0 - dist / max_range, 0.0, 1.0)
		pings.append({
			"id": String(w.get("id", "")),
			"angle_deg": angle_deg,
			"distance": dist,
			"strength": strength,
			"phase": String(w.get("phase", PHASE_DORMANT)),
			"elite": bool(w.get("elite", false)),
			"hunter": bool(w.get("hunter", false)),
		})

	pings.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["distance"]) < float(b["distance"])
	)
	return pings


static func make_decoy(
	decoy_id: String,
	target_pos: Vector3,
	launch_pos: Vector3 = Vector3.INF
) -> Dictionary:
	var has_flight := launch_pos.is_finite() and not launch_pos.is_equal_approx(target_pos)
	return {
		"id": decoy_id,
		"pos": launch_pos if has_flight else target_pos,
		"launch_pos": launch_pos if has_flight else target_pos,
		"target": target_pos,
		"flight_t": DECOY_FLIGHT_SEC if has_flight else 0.0,
		"remaining": DECOY_DURATION,
		"duration": DECOY_DURATION,
		"noise_radius": DECOY_NOISE_RADIUS,
		"destroyed": false,
	}


static func compute_decoy_throw_pos(
	player_pos: Vector3,
	fwd_xz: Vector2,
	dist: float = DECOY_THROW_DIST
) -> Vector3:
	var dir := fwd_xz.normalized() if fwd_xz.length_squared() > 1e-6 else Vector2(0.0, -1.0)
	return Vector3(player_pos.x + dir.x * dist, player_pos.y, player_pos.z + dir.y * dist)


static func step_decoys(decoys: Array[Dictionary], dt: float) -> Array[Dictionary]:
	var active: Array[Dictionary] = []
	var step_dt := maxf(dt, 0.0)
	for item in decoys:
		var d := item.duplicate()
		if bool(d.get("destroyed", false)):
			continue
		var ft := float(d.get("flight_t", 0.0))
		var target := _get_vec3(d, "target")
		if ft > 0.0:
			var next_ft := maxf(0.0, ft - step_dt)
			d["flight_t"] = next_ft
			if next_ft <= 0.0:
				d["pos"] = target
			else:
				var p := 1.0 - (next_ft / DECOY_FLIGHT_SEC)
				var launch := _get_vec3(d, "launch_pos")
				d["pos"] = launch.lerp(target, p) + Vector3(0.0, sin(p * PI) * 2.6, 0.0)
			active.append(d)
			continue

		var rem := float(d.get("remaining", 0.0)) - step_dt
		if rem <= 0.0:
			continue
		d["remaining"] = rem
		d["pos"] = target
		active.append(d)
	return active


static func resolve_vibration_source(
	worm_pos: Vector3,
	player: Dictionary,
	decoys: Array = []
) -> Dictionary:
	var player_pos := _get_vec3(player, "pos")
	var p_noise := _player_noise(player)
	var p_dist := _xz_distance(worm_pos, player_pos)
	var best_score := (p_noise - p_dist) if p_dist <= p_noise else -1.0
	var best_pos := player_pos
	var best_dist := p_dist
	var best_is_decoy := false
	var best_decoy_id := ""

	for item in decoys:
		if not (item is Dictionary):
			continue
		var d := item as Dictionary
		if bool(d.get("destroyed", false)) or float(d.get("flight_t", 0.0)) > 0.0:
			continue
		if float(d.get("remaining", 0.0)) <= 0.0:
			continue
		var d_pos := _get_vec3(d, "pos")
		var d_noise := float(d.get("noise_radius", DECOY_NOISE_RADIUS))
		var d_dist := _xz_distance(worm_pos, d_pos)
		if d_dist <= d_noise:
			var d_score := (d_noise - d_dist) + 18.0
			if d_score > best_score:
				best_score = d_score
				best_pos = d_pos
				best_dist = d_dist
				best_is_decoy = true
				best_decoy_id = String(d.get("id", ""))

	return {
		"has_signal": best_score >= 0.0,
		"is_decoy": best_is_decoy,
		"decoy_id": best_decoy_id,
		"pos": best_pos,
		"dist": best_dist,
		"player_pos": player_pos,
		"player_dist": p_dist,
		"player_noise": p_noise,
	}


static func _step_dormant(
	out: Dictionary,
	player: Dictionary,
	dt: float,
	rock_check: Callable = Callable(),
	decoys: Array = []
) -> Dictionary:
	var worm_pos := _get_vec3(out, "pos")
	var sig := resolve_vibration_source(worm_pos, player, decoys)
	if not bool(sig["has_signal"]):
		out["phase"] = PHASE_DORMANT
		out["targeting_decoy"] = false
		return out

	var tgt := sig["pos"] as Vector3
	var dist := float(sig["dist"])
	out["phase"] = PHASE_APPROACH
	out["target_pos"] = tgt
	out["targeting_decoy"] = bool(sig["is_decoy"])
	out["target_decoy_id"] = String(sig["decoy_id"])
	var spd_scale := maxf(float(out.get("speed_scale", 1.0)), 0.1)
	if dist > ATTACK_RADIUS:
		out["pos"] = _move_with_rock_avoidance(worm_pos, tgt, DIG_SPEED * spd_scale * dt, rock_check)
	return out


static func _step_approach(
	out: Dictionary,
	player: Dictionary,
	dt: float,
	rock_check: Callable = Callable(),
	decoys: Array = []
) -> Dictionary:
	var worm_pos := _get_vec3(out, "pos")
	var sig := resolve_vibration_source(worm_pos, player, decoys)
	var is_hunter := bool(out.get("hunter", false))
	var spd_scale := maxf(float(out.get("speed_scale", 1.0)), 0.1)
	var step_m := DIG_SPEED * spd_scale * dt
	if bool(sig["has_signal"]):
		out["target_pos"] = sig["pos"]
		out["targeting_decoy"] = bool(sig["is_decoy"])
		out["target_decoy_id"] = String(sig["decoy_id"])
	elif decoys.is_empty():
		out["targeting_decoy"] = false

	var targeting_decoy := bool(out.get("targeting_decoy", false))
	var player_pos := sig["player_pos"] as Vector3
	var p_dist := float(sig["player_dist"])
	var p_noise := float(sig["player_noise"])
	if is_hunter and not targeting_decoy:
		out["target_pos"] = player_pos
	if not targeting_decoy and p_dist <= ATTACK_RADIUS:
		return _enter_attack(out, "bite", player_pos)

	var atk_target := (out.get("target_pos", player_pos) as Vector3) if targeting_decoy else player_pos
	var atk_dist := _xz_distance(worm_pos, atk_target)
	if targeting_decoy and atk_dist <= ATTACK_RADIUS:
		return _enter_attack(out, "bite", atk_target)

	var is_spitter := String(out.get("variant", VARIANT_NORMAL)) == VARIANT_SPITTER
	var spit_ready := is_spitter and float(out.get("spit_cd", 0.0)) <= 0.0
	if spit_ready and atk_dist >= SPITTER_MIN_RANGE and atk_dist <= SPITTER_RANGE and (targeting_decoy or is_hunter or p_dist <= p_noise + 6.0):
		var target_on_rock := (not targeting_decoy and bool(player.get("on_rock", false))) or _is_rock_blocked(atk_target, rock_check)
		var next_step := _move_with_rock_avoidance(worm_pos, atk_target, step_m, rock_check)
		var blocked := next_step.is_equal_approx(worm_pos)
		if target_on_rock or blocked or atk_dist >= 11.0:
			return _enter_attack(out, "acid_spit", atk_target)

	if not out.has("target_pos"):
		out["phase"] = PHASE_DORMANT
		return out

	var target_pos := _get_vec3(out, "target_pos")
	var next_pos := _move_with_rock_avoidance(worm_pos, target_pos, step_m, rock_check)
	out["pos"] = next_pos
	var next_dist := _xz_distance(next_pos, atk_target)
	if next_dist <= ATTACK_RADIUS:
		return _enter_attack(out, "bite", atk_target)

	if not is_hunter and _xz_distance(next_pos, target_pos) <= 0.001 and not bool(sig["has_signal"]):
		out["phase"] = PHASE_DORMANT
		return out

	out["phase"] = PHASE_APPROACH
	return out


static func _enter_attack(
	out: Dictionary,
	attack_kind: String = "bite",
	target_pos: Vector3 = Vector3.ZERO
) -> Dictionary:
	out["phase"] = PHASE_ATTACK
	out["phase_timer"] = TELEGRAPH_SEC
	out["attack_kind"] = attack_kind
	out["spit_target"] = target_pos
	return out


static func _step_attack(
	out: Dictionary,
	player: Dictionary,
	dt: float,
	decoys: Array = []
) -> Dictionary:
	var timer := float(out["phase_timer"]) if out.has("phase_timer") else TELEGRAPH_SEC
	var attack_kind := String(out.get("attack_kind", "bite"))
	var targeting_decoy := bool(out.get("targeting_decoy", false))
	if attack_kind == "acid_spit" and timer > 0.45 and not targeting_decoy:
		out["spit_target"] = _get_vec3(player, "pos")

	timer -= dt
	if timer > TIMER_EPS:
		out["phase"] = PHASE_ATTACK
		out["phase_timer"] = timer
		return out

	out["targeting_decoy"] = false
	out.erase("target_decoy_id")
	if attack_kind == "acid_spit":
		var worm_pos := _get_vec3(out, "pos")
		var tgt := _get_vec3(out, "spit_target")
		out["just_attacked"] = true
		out["last_attack"] = {
			"kind": "acid_spit",
			"hit": false,
			"damage": ACID_SPIT_DAMAGE,
			"splash_radius": ACID_SPLASH_RADIUS,
			"origin_pos": worm_pos,
			"target_pos": tgt,
			"vulnerable_sec": VULNERABLE_SEC,
			"consumed_decoy_ids": [] as Array[String],
		}
		out["spit_cd"] = SPITTER_COOLDOWN_SEC
		out["phase"] = PHASE_VULNERABLE
		out["phase_timer"] = VULNERABLE_SEC
		return out

	var atk := resolve_attack(out, player)
	atk["kind"] = "bite"
	atk["consumed_decoy_ids"] = _consumed_decoy_ids(_get_vec3(out, "pos"), decoys)
	out["just_attacked"] = true
	out["last_attack"] = atk
	out["phase"] = PHASE_VULNERABLE
	out["phase_timer"] = VULNERABLE_SEC
	return out


static func _consumed_decoy_ids(worm_pos: Vector3, decoys: Array) -> Array[String]:
	var hit_ids: Array[String] = []
	for item in decoys:
		if not (item is Dictionary):
			continue
		var d := item as Dictionary
		if bool(d.get("destroyed", false)) or float(d.get("flight_t", 0.0)) > 0.0:
			continue
		if _xz_distance(worm_pos, _get_vec3(d, "pos")) <= ATTACK_RADIUS + 1.0:
			var did := String(d.get("id", ""))
			if not did.is_empty():
				hit_ids.append(did)
	return hit_ids


static func _step_vulnerable(out: Dictionary, dt: float) -> Dictionary:
	var timer := float(out["phase_timer"]) if out.has("phase_timer") else VULNERABLE_SEC
	timer -= dt
	if timer > TIMER_EPS:
		out["phase"] = PHASE_VULNERABLE
		out["phase_timer"] = timer
		return out

	out["phase"] = PHASE_RETREAT
	out["phase_timer"] = RETREAT_SEC
	return out


static func _step_retreat(
	out: Dictionary,
	player: Dictionary,
	dt: float,
	rock_check: Callable = Callable()
) -> Dictionary:
	var timer := float(out["phase_timer"]) if out.has("phase_timer") else RETREAT_SEC
	var worm_pos := _get_vec3(out, "pos")
	var player_pos := _get_vec3(player, "pos")
	var move_dt := minf(dt, maxf(timer, 0.0)) * maxf(float(out.get("speed_scale", 1.0)), 0.1)
	var away_dir := _move_xz_away(worm_pos, player_pos, DIG_SPEED * move_dt)
	var next_pos := _move_with_rock_avoidance(worm_pos, away_dir, DIG_SPEED * move_dt, rock_check)
	out["pos"] = next_pos
	timer -= dt
	if timer > TIMER_EPS:
		out["phase"] = PHASE_RETREAT
		out["phase_timer"] = timer
		return out

	out["phase"] = PHASE_APPROACH
	out["phase_timer"] = 0.0
	if _xz_distance(next_pos, player_pos) <= _player_noise(player):
		out["target_pos"] = player_pos
	return out


static func make_acid_spit(from_pos: Vector3, target_pos: Vector3, damage: float = ACID_SPIT_DAMAGE) -> Dictionary:
	return {
		"origin": from_pos,
		"target": target_pos,
		"pos": from_pos,
		"t": 0.0,
		"duration": SPIT_FLIGHT_SEC,
		"radius": ACID_SPLASH_RADIUS,
		"damage": damage,
	}


static func step_acid_spits(spits: Array[Dictionary], player_pos: Vector3, dt: float) -> Dictionary:
	var active: Array[Dictionary] = []
	var new_pools: Array[Dictionary] = []
	var impact_damage := 0.0
	var impacts: Array[Vector3] = []
	var step_dt := maxf(dt, 0.0)

	for item in spits:
		var s := item.duplicate()
		var dur := maxf(float(s.get("duration", SPIT_FLIGHT_SEC)), 0.05)
		var t := float(s.get("t", 0.0)) + step_dt
		var origin := _get_vec3(s, "origin")
		var target := _get_vec3(s, "target")
		if t >= dur:
			var rad := float(s.get("radius", ACID_SPLASH_RADIUS))
			if _xz_distance(player_pos, target) <= rad:
				impact_damage += float(s.get("damage", ACID_SPIT_DAMAGE))
			impacts.append(target)
			new_pools.append({
				"pos": target,
				"radius": rad,
				"life": ACID_POOL_DURATION,
				"max_life": ACID_POOL_DURATION,
				"dps": ACID_POOL_DPS,
			})
		else:
			var p := clampf(t / dur, 0.0, 1.0)
			var arc_y := sin(p * PI) * 5.2
			s["t"] = t
			s["pos"] = origin.lerp(target, p) + Vector3(0.0, arc_y, 0.0)
			active.append(s)

	return {
		"spits": active,
		"new_pools": new_pools,
		"impact_damage": impact_damage,
		"impacts": impacts,
	}


static func step_acid_pools(pools: Array[Dictionary], player_pos: Vector3, dt: float) -> Dictionary:
	var active: Array[Dictionary] = []
	var pool_damage := 0.0
	var step_dt := maxf(dt, 0.0)
	for item in pools:
		var p := item.duplicate()
		var life := float(p.get("life", 0.0)) - step_dt
		if life <= 0.0:
			continue
		p["life"] = life
		var pos := _get_vec3(p, "pos")
		var rad := float(p.get("radius", ACID_SPLASH_RADIUS))
		if _xz_distance(player_pos, pos) <= rad:
			pool_damage += float(p.get("dps", ACID_POOL_DPS)) * step_dt
		active.append(p)
	return {"pools": active, "pool_damage": pool_damage}


static func _is_rock_blocked(pos: Vector3, rock_check: Callable) -> bool:
	return rock_check.is_valid() and bool(rock_check.call(pos.x, pos.z))


static func _move_with_rock_avoidance(
	from_pos: Vector3,
	to_pos: Vector3,
	max_step: float,
	rock_check: Callable
) -> Vector3:
	var direct := _move_xz_toward(from_pos, to_pos, max_step)
	if not rock_check.is_valid() or not bool(rock_check.call(direct.x, direct.z)):
		return direct

	var dx := to_pos.x - from_pos.x
	var dz := to_pos.z - from_pos.z
	var dist := sqrt(dx * dx + dz * dz)
	if dist <= 0.0001 or max_step <= 0.0:
		return from_pos
	var step := minf(max_step, dist)
	var base_ang := atan2(dz, dx)
	for offset_deg: float in [35.0, -35.0, 65.0, -65.0, 90.0, -90.0]:
		var ang := base_ang + deg_to_rad(offset_deg)
		var cand := Vector3(from_pos.x + cos(ang) * step, from_pos.y, from_pos.z + sin(ang) * step)
		if not bool(rock_check.call(cand.x, cand.z)):
			return cand
	return from_pos


static func _is_dead(worm: Dictionary) -> bool:
	return bool(worm.get("dead", false)) or float(worm.get("hp", WORM_HP)) <= 0.0


static func _get_vec3(dict: Dictionary, key: String) -> Vector3:
	var val: Variant = dict.get(key, Vector3.ZERO)
	if val is Vector3:
		return val
	return Vector3.ZERO


static func _player_noise(player: Dictionary) -> float:
	if player.has("noise_radius"):
		return maxf(0.0, float(player["noise_radius"]))
	return noise_radius(float(player.get("speed", 0.0)), bool(player.get("boosting", false)))


static func _xz_distance(a: Vector3, b: Vector3) -> float:
	var dx := b.x - a.x
	var dz := b.z - a.z
	return sqrt(dx * dx + dz * dz)


static func _move_xz_toward(from_pos: Vector3, to_pos: Vector3, max_step: float) -> Vector3:
	var dx := to_pos.x - from_pos.x
	var dz := to_pos.z - from_pos.z
	var dist := sqrt(dx * dx + dz * dz)
	if dist <= 0.0001 or max_step <= 0.0:
		return from_pos
	var step := minf(max_step, dist)
	var ratio := step / dist
	return Vector3(from_pos.x + dx * ratio, from_pos.y, from_pos.z + dz * ratio)


static func _move_xz_away(from_pos: Vector3, away_from: Vector3, step_dist: float) -> Vector3:
	if step_dist <= 0.0:
		return from_pos
	var dx := from_pos.x - away_from.x
	var dz := from_pos.z - away_from.z
	var dist := sqrt(dx * dx + dz * dz)
	if dist <= 0.0001:
		return Vector3(from_pos.x, from_pos.y, from_pos.z + step_dist)
	var inv := step_dist / dist
	return Vector3(from_pos.x + dx * inv, from_pos.y, from_pos.z + dz * inv)
