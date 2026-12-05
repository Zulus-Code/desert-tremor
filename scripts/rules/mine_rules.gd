class_name MineRules
extends RefCounted
## Pure rules for Mission 5 (GeoTek Mine): destructible seismic generator, radar jammer degradation, and radio interference.

const GENERATOR_ID := "geotec_generator"
const GENERATOR_XZ := WorldRules.ZONE_MINE_XZ
const MINE_PORTAL_XZ := WorldRules.ZONE_MINE_XZ + Vector2(0.0, -22.0)
const DRILL_RIG_XZ := WorldRules.ZONE_MINE_XZ + Vector2(-15.0, -4.0)
const GENERATOR_HP := 180.0
const GENERATOR_BLAST_RADIUS := 24.0
const GENERATOR_BLAST_DAMAGE := 35.0
const JAMMED_RADAR_RANGE := 26.0
const CLEAR_RADAR_RANGE := 60.0
const M5_TURRET_DAMAGE_MULT := 2.0
const M5_BOOST_COOLDOWN_MULT := 0.75


static func make_generator() -> Dictionary:
	return {
		"hp": GENERATOR_HP,
		"max_hp": GENERATOR_HP,
		"destroyed": false,
		"just_destroyed": false,
	}


static func make_generator_target(gen: Dictionary, world_pos: Vector3) -> Dictionary:
	var hp := maxf(0.0, float(gen.get("hp", GENERATOR_HP)))
	var max_hp := maxf(1.0, float(gen.get("max_hp", GENERATOR_HP)))
	var dead := bool(gen.get("destroyed", false)) or hp <= 0.0
	return {
		"id": GENERATOR_ID,
		"label": "Генератор «ГеоТек»",
		"pos": world_pos,
		"phase": WormRules.PHASE_VULNERABLE,
		"hp": hp,
		"max_hp": max_hp,
		"dead": dead,
		"is_structure": true,
	}


static func sync_generator_from_target(gen: Dictionary, target_dict: Dictionary) -> Dictionary:
	var out := gen.duplicate()
	var prev_destroyed := bool(out.get("destroyed", false))
	var next_hp := maxf(0.0, float(target_dict.get("hp", out.get("hp", GENERATOR_HP))))
	var now_destroyed := prev_destroyed or next_hp <= 0.0 or bool(target_dict.get("dead", false))
	out["hp"] = 0.0 if now_destroyed else next_hp
	out["destroyed"] = now_destroyed
	out["just_destroyed"] = now_destroyed and not prev_destroyed
	return out


static func jam_level(gen: Dictionary) -> float:
	if bool(gen.get("destroyed", false)):
		return 0.0
	var hp := maxf(0.0, float(gen.get("hp", 0.0)))
	if hp <= 0.0:
		return 0.0
	var max_hp := maxf(1.0, float(gen.get("max_hp", GENERATOR_HP)))
	return clampf(0.55 + 0.45 * (hp / max_hp), 0.0, 1.0)


static func active_radar_range(jam: float, normal_range: float = CLEAR_RADAR_RANGE) -> float:
	return lerpf(normal_range, JAMMED_RADAR_RANGE, clampf(jam, 0.0, 1.0))


static func apply_radar_jam(pings: Array, jam: float, time_sec: float) -> Array:
	var j := clampf(jam, 0.0, 1.0)
	if j <= 0.01:
		return pings

	var eff_range := active_radar_range(j)
	var out: Array = []
	var idx := 0
	for item in pings:
		if not (item is Dictionary):
			continue
		var src := item as Dictionary
		var d := float(src.get("distance", CLEAR_RADAR_RANGE))
		if d > eff_range:
			continue
		var noisy := src.duplicate()
		var ang := float(noisy.get("angle_deg", 0.0))
		var ang_jit := sin(time_sec * 11.0 + float(idx) * 2.7) * (24.0 * j)
		var dist_jit := cos(time_sec * 8.5 + float(idx) * 1.9) * (4.2 * j)
		noisy["angle_deg"] = wrapf(ang + ang_jit, -180.0, 180.0)
		noisy["distance"] = clampf(d + dist_jit, 1.5, eff_range)
		noisy["strength"] = clampf(float(noisy.get("strength", 0.5)) * (0.65 + 0.35 * sin(time_sec * 16.0 + float(idx))), 0.1, 1.0)
		out.append(noisy)
		idx += 1

	var phantom_count := 2 if j >= 0.45 else 1
	for p_idx in phantom_count:
		var p_ang := wrapf(time_sec * (95.0 if p_idx == 0 else -130.0) + float(p_idx) * 145.0, -180.0, 180.0)
		var p_dist := eff_range * (0.58 + 0.32 * absf(sin(time_sec * 3.2 + float(p_idx) * 2.1)))
		out.append({
			"id": "jam_phantom_%d" % p_idx,
			"phantom": true,
			"angle_deg": p_ang,
			"distance": p_dist,
			"strength": clampf(0.35 + 0.45 * absf(cos(time_sec * 13.0 + float(p_idx))), 0.2, 0.85),
			"phase": WormRules.PHASE_DORMANT,
		})
	return out


static func glitch_speaker_title(title: String, jam: float, time_sec: float) -> String:
	if jam <= 0.01:
		return title
	var flicker := sin(time_sec * 15.0) > 0.25
	var tag := "▓ ПОМЕХИ «ГЕОТЕК»" if flicker else "░ ГЛУШИЛКА АКТИВНА"
	if title.is_empty():
		return tag
	return "%s · %s" % [title, tag]


static func blast_damage_from_generator(buggy_pos: Vector3, gen_pos: Vector3) -> float:
	var dx := buggy_pos.x - gen_pos.x
	var dz := buggy_pos.z - gen_pos.z
	var dist := sqrt(dx * dx + dz * dz)
	if dist > GENERATOR_BLAST_RADIUS:
		return 0.0
	var falloff := clampf(1.0 - (dist / GENERATOR_BLAST_RADIUS) * 0.65, 0.35, 1.0)
	return GENERATOR_BLAST_DAMAGE * falloff
