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
const SPITTER_RANGE := 24.0
const SPITTER_MIN_RANGE := 6.5
const SPITTER_COOLDOWN_SEC := 2.4
const SPIT_FLIGHT_SEC := 0.65
const ACID_SPLASH_RADIUS := 4.4
const ACID_SPIT_DAMAGE := 20.0
const ACID_POOL_DURATION := 5.5
const ACID_POOL_DPS := 12.0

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
	rock_check: Callable = Callable()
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

	match phase:
		PHASE_DORMANT:
			return _step_dormant(out, player, step_dt, rock_check)
		PHASE_APPROACH:
			return _step_approach(out, player, step_dt, rock_check)
		PHASE_ATTACK:
			return _step_attack(out, player, step_dt)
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
		})

	pings.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["distance"]) < float(b["distance"])
	)
	return pings


static func _step_dormant(
	out: Dictionary,
	player: Dictionary,
	dt: float,
	rock_check: Callable = Callable()
) -> Dictionary:
	var worm_pos := _get_vec3(out, "pos")
	var player_pos := _get_vec3(player, "pos")
	var dist := _xz_distance(worm_pos, player_pos)
	var noise := _player_noise(player)
	if dist > noise:
		out["phase"] = PHASE_DORMANT
		return out

	out["phase"] = PHASE_APPROACH
	out["target_pos"] = player_pos
	if dist > ATTACK_RADIUS:
		out["pos"] = _move_with_rock_avoidance(worm_pos, player_pos, DIG_SPEED * dt, rock_check)
	return out


static func _step_approach(
	out: Dictionary,
	player: Dictionary,
	dt: float,
	rock_check: Callable = Callable()
) -> Dictionary:
	var worm_pos := _get_vec3(out, "pos")
	var player_pos := _get_vec3(player, "pos")
	var dist := _xz_distance(worm_pos, player_pos)
	var noise := _player_noise(player)
	if dist <= noise:
		out["target_pos"] = player_pos

	if dist <= ATTACK_RADIUS:
		return _enter_attack(out, "bite", player_pos)

	var is_spitter := String(out.get("variant", VARIANT_NORMAL)) == VARIANT_SPITTER
	var spit_ready := is_spitter and float(out.get("spit_cd", 0.0)) <= 0.0
	if spit_ready and dist >= SPITTER_MIN_RANGE and dist <= SPITTER_RANGE and dist <= noise + 6.0:
		var player_on_rock := bool(player.get("on_rock", false)) or _is_rock_blocked(player_pos, rock_check)
		var next_step := _move_with_rock_avoidance(worm_pos, player_pos, DIG_SPEED * dt, rock_check)
		var blocked := next_step.is_equal_approx(worm_pos)
		if player_on_rock or blocked or dist >= 11.0:
			return _enter_attack(out, "acid_spit", player_pos)

	if not out.has("target_pos"):
		out["phase"] = PHASE_DORMANT
		return out

	var target_pos := _get_vec3(out, "target_pos")
	var next_pos := _move_with_rock_avoidance(worm_pos, target_pos, DIG_SPEED * dt, rock_check)
	out["pos"] = next_pos
	var next_dist := _xz_distance(next_pos, player_pos)
	if next_dist <= ATTACK_RADIUS:
		return _enter_attack(out, "bite", player_pos)

	if _xz_distance(next_pos, target_pos) <= 0.001 and next_dist > noise:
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


static func _step_attack(out: Dictionary, player: Dictionary, dt: float) -> Dictionary:
	var timer := float(out["phase_timer"]) if out.has("phase_timer") else TELEGRAPH_SEC
	var attack_kind := String(out.get("attack_kind", "bite"))
	if attack_kind == "acid_spit" and timer > 0.45:
		out["spit_target"] = _get_vec3(player, "pos")

	timer -= dt
	if timer > TIMER_EPS:
		out["phase"] = PHASE_ATTACK
		out["phase_timer"] = timer
		return out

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
		}
		out["spit_cd"] = SPITTER_COOLDOWN_SEC
		out["phase"] = PHASE_VULNERABLE
		out["phase_timer"] = VULNERABLE_SEC
		return out

	var atk := resolve_attack(out, player)
	atk["kind"] = "bite"
	out["just_attacked"] = true
	out["last_attack"] = atk
	out["phase"] = PHASE_VULNERABLE
	out["phase_timer"] = VULNERABLE_SEC
	return out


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
	var move_dt := minf(dt, maxf(timer, 0.0))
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
