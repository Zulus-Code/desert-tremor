class_name BossRules
extends RefCounted
## Pure rules for Mission 6 (Western Quarry): guard waves, Blind Burrower boss stealth/decoy AI, thermobaric nest bomb, and outro camera path.

const QUARRY_CENTER_XZ := WorldRules.ZONE_NESTS_XZ
const NEST_ESCAPE_XZ := WorldRules.ZONE_NESTS_XZ + Vector2(36.0, 2.0)

const GUARD_WAVE_SIZES: Array[int] = [2, 3, 3]
const GUARD_WAVE_DELAY_SEC := 1.4

const BOSS_ID := "matriarch_boss"
const BOSS_HP := 450.0
const BOSS_DIG_SPEED := 15.8
const BOSS_LISTEN_MULT := 1.45
const BOSS_QUIET_THRESHOLD := 3.5
const BOSS_VULNERABLE_SEC := 3.0
const BOSS_BITE_DAMAGE := 38.0

const THERMO_FUSE_SEC := 10.0
const THERMO_BLAST_RADIUS := 36.0

const STAGE_GUARDS := "guards"
const STAGE_BOSS := "boss"
const STAGE_BOMB := "nest_bomb"
const STAGE_OUTRO := "outro"

const OUTRO_DURATION := 15.0


static func get_cleanup_stragglers() -> Array[Dictionary]:
	return [
		{
			"id": "straggler_0",
			"label": "Беглая особь 1 · Ранчо",
			"short": "1/3",
			"variant": WormRules.VARIANT_NORMAL,
			"xz": WorldRules.ZONE_RANCH_XZ + Vector2(18.0, -40.0),
		},
		{
			"id": "straggler_1",
			"label": "Беглая особь 2 · Восток",
			"short": "2/3",
			"variant": WormRules.VARIANT_NORMAL,
			"xz": Vector2(620.0, -160.0),
		},
		{
			"id": "straggler_2",
			"label": "Беглый плевун 3 · Юг",
			"short": "3/3",
			"variant": WormRules.VARIANT_SPITTER,
			"xz": WorldRules.ZONE_SALT_FLATS_XZ + Vector2(40.0, -120.0),
		},
	]


static func make_guard_state() -> Dictionary:
	return {
		"wave": 0,
		"timer": 0.0,
		"waiting": false,
		"done": false,
	}


static func step_guard_waves(state: Dictionary, alive_count: int, dt: float) -> Dictionary:
	var wave := int(state.get("wave", 0))
	var timer := float(state.get("timer", 0.0))
	var waiting := bool(state.get("waiting", false))
	var done := bool(state.get("done", false))
	var spawn := 0
	var spawn_wave := -1

	if not done:
		if wave == 0 and not waiting and alive_count == 0 and is_equal_approx(dt, 0.0):
			spawn = int(GUARD_WAVE_SIZES[0])
			spawn_wave = 0
			wave = 1
		elif waiting:
			timer = maxf(0.0, timer - maxf(dt, 0.0))
			if timer <= 0.0:
				waiting = false
				if wave < GUARD_WAVE_SIZES.size():
					spawn = int(GUARD_WAVE_SIZES[wave])
					spawn_wave = wave
					wave += 1
				else:
					done = true
		elif alive_count <= 0:
			if wave < GUARD_WAVE_SIZES.size():
				waiting = true
				timer = GUARD_WAVE_DELAY_SEC
			else:
				done = true

	state["wave"] = wave
	state["timer"] = timer
	state["waiting"] = waiting
	state["done"] = done
	return {
		"spawn": spawn,
		"wave_index": spawn_wave,
		"waves_total": GUARD_WAVE_SIZES.size(),
		"done": done,
	}


## M6 terraced quarry cover slabs where the buggy rests on solid bedrock/concrete shelves above burrowing Graboids.
static func get_quarry_cover_pads(quarry_xz: Vector2 = QUARRY_CENTER_XZ) -> Array[Dictionary]:
	return [
		{"center": quarry_xz + Vector2(-13.5, 7.0), "hx": 4.6, "hz": 3.0, "yaw": 0.72},
		{"center": quarry_xz + Vector2(1.5, 15.0), "hx": 4.6, "hz": 3.0, "yaw": 0.14},
		{"center": quarry_xz + Vector2(13.0, -9.5), "hx": 4.6, "hz": 3.0, "yaw": -0.42},
	]


## True when XZ lies inside any quarry concrete/bedrock cover pad (extended by pad meters).
static func is_point_on_quarry_cover(
	x: float,
	z: float,
	quarry_xz: Vector2 = QUARRY_CENTER_XZ,
	pad: float = 0.0
) -> bool:
	for cover: Dictionary in get_quarry_cover_pads(quarry_xz):
		if WorldRules.is_point_in_obox_xz(x, z, cover, pad):
			return true
	return false


## Position & facing yaw for the north-wall integrated Matriarch Nest vault (opening South toward the bomb pit).
static func get_quarry_nest_transform(quarry_xz: Vector2 = QUARRY_CENTER_XZ) -> Dictionary:
	var offset := Vector2(-2.0, -19.5)
	var pos := quarry_xz + offset
	var yaw := atan2(-offset.x, -offset.y)
	return {"pos": pos, "yaw": yaw}


## Deterministic stepped quarry walls, upper benches, and industrial equipment layout around M6 / contract nests.
static func get_quarry_structures(
	quarry_xz: Vector2 = QUARRY_CENTER_XZ,
	is_campaign_zone: bool = true
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var lower_ring := [
		Vector2(-16.5, -18.0),
		Vector2(12.5, -19.5),
		Vector2(-24.0, -7.5),
		Vector2(-24.5, 9.0),
		Vector2(-15.5, 22.5),
		Vector2(1.5, 26.0),
		Vector2(16.5, 22.0),
	]
	for rel: Vector2 in lower_ring:
		out.append({
			"mesh": "QuarryRockWall",
			"pack": "quarry",
			"kind": "obb",
			"pos": quarry_xz + rel,
			"yaw": atan2(-rel.x, -rel.y),
			"scale": Vector3(1.06, 1.06, 1.06),
			"hx": 8.4,
			"hz": 4.4,
			"obs_r": 5.4,
		})

	if is_campaign_zone:
		var upper_ring := [
			Vector2(2.0, -35.5),
			Vector2(-21.0, -31.5),
			Vector2(-35.0, -1.0),
			Vector2(-23.0, 32.0),
		]
		for urel: Vector2 in upper_ring:
			out.append({
				"mesh": "QuarryRockWall",
				"pack": "quarry",
				"kind": "obb",
				"pos": quarry_xz + urel,
				"yaw": atan2(-urel.x, -urel.y),
				"scale": Vector3(1.18, 1.15, 1.18),
				"hx": 9.2,
				"hz": 4.8,
				"obs_r": 6.0,
			})
		out.append({
			"mesh": "QuarryExcavator",
			"pack": "landmarks",
			"kind": "obb",
			"pos": quarry_xz + Vector2(-16.5, -5.0),
			"yaw": atan2(12.5, 5.0),
			"scale": Vector3.ONE,
			"hx": 2.2,
			"hz": 4.4,
			"obs_r": 3.4,
		})
		out.append({
			"mesh": "QuarryConveyorTrestle",
			"pack": "landmarks",
			"kind": "obb",
			"pos": quarry_xz + Vector2(21.0, -23.5),
			"yaw": -0.55,
			"scale": Vector3.ONE,
			"hx": 1.8,
			"hz": 7.6,
			"obs_r": 3.2,
		})
		out.append({
			"mesh": "QuarryFloodlight",
			"pack": "landmarks",
			"kind": "circle",
			"pos": quarry_xz + Vector2(28.0, -13.5),
			"yaw": atan2(-18.0, 13.5),
			"scale": Vector3.ONE,
			"radius": 1.15,
			"obs_r": 1.2,
		})
	return out


static func make_boss(spawn_pos: Vector3) -> Dictionary:
	return {
		"id": BOSS_ID,
		"label": "Матка · Слепой роющий",
		"variant": WormRules.VARIANT_BOSS,
		"pos": spawn_pos,
		"phase": WormRules.PHASE_DORMANT,
		"hp": BOSS_HP,
		"max_hp": BOSS_HP,
		"dead": false,
		"just_attacked": false,
		"alert_state": "listening",
	}


static func step_boss_worm(
	boss: Dictionary,
	player: Dictionary,
	dt: float,
	rock_check: Callable = Callable(),
	decoys: Array = []
) -> Dictionary:
	var prev_phase := String(boss.get("phase", WormRules.PHASE_DORMANT))
	var raw_noise := float(player.get("noise_radius", WormRules.noise_radius(
		float(player.get("speed", 0.0)),
		bool(player.get("boosting", false))
	)))
	var heard_noise := 0.0 if raw_noise <= BOSS_QUIET_THRESHOLD else raw_noise * BOSS_LISTEN_MULT
	var boss_player := player.duplicate()
	boss_player["noise_radius"] = heard_noise
	boss_player["decoys"] = decoys

	var stepped := WormRules.step_worm(boss, boss_player, dt, rock_check, decoys)
	var next_phase := String(stepped.get("phase", WormRules.PHASE_DORMANT))
	if next_phase == WormRules.PHASE_VULNERABLE and prev_phase != WormRules.PHASE_VULNERABLE:
		stepped["phase_timer"] = BOSS_VULNERABLE_SEC

	if bool(stepped.get("just_attacked", false)):
		var atk := (stepped.get("last_attack", {}) as Dictionary).duplicate()
		if bool(atk.get("hit", false)):
			atk["damage"] = BOSS_BITE_DAMAGE
			stepped["last_attack"] = atk

	var alert := "listening"
	if next_phase == WormRules.PHASE_VULNERABLE:
		alert = "exposed"
	elif bool(stepped.get("targeting_decoy", false)):
		alert = "hunting_decoy"
	elif next_phase == WormRules.PHASE_APPROACH or next_phase == WormRules.PHASE_ATTACK:
		alert = "hunting_noise"
	stepped["alert_state"] = alert
	return stepped


static func get_outro_keyframes() -> Array[Dictionary]:
	return [
		{"t": 0.0, "pos": QUARRY_CENTER_XZ.x * Vector3.RIGHT + QUARRY_CENTER_XZ.y * Vector3.BACK + Vector3(26.0, 22.0, 14.0), "look_at": QUARRY_CENTER_XZ.x * Vector3.RIGHT + QUARRY_CENTER_XZ.y * Vector3.BACK + Vector3(0.0, 2.0, 0.0)},
		{"t": 3.0, "pos": MineRules.GENERATOR_XZ.x * Vector3.RIGHT + MineRules.GENERATOR_XZ.y * Vector3.BACK + Vector3(24.0, 32.0, 28.0), "look_at": MineRules.GENERATOR_XZ.x * Vector3.RIGHT + MineRules.GENERATOR_XZ.y * Vector3.BACK + Vector3(0.0, 3.0, 0.0)},
		{"t": 6.0, "pos": WorldRules.ZONE_CANYON_XZ.x * Vector3.RIGHT + WorldRules.ZONE_CANYON_XZ.y * Vector3.BACK + Vector3(28.0, 26.0, -24.0), "look_at": WorldRules.ZONE_CANYON_XZ.x * Vector3.RIGHT + WorldRules.ZONE_CANYON_XZ.y * Vector3.BACK + Vector3(0.0, 2.0, 0.0)},
		{"t": 9.0, "pos": WorldRules.ZONE_SALT_FLATS_XZ.x * Vector3.RIGHT + WorldRules.ZONE_SALT_FLATS_XZ.y * Vector3.BACK + Vector3(26.0, 24.0, -28.0), "look_at": WorldRules.ZONE_SALT_FLATS_XZ.x * Vector3.RIGHT + WorldRules.ZONE_SALT_FLATS_XZ.y * Vector3.BACK + Vector3(0.0, 4.0, 0.0)},
		{"t": 12.0, "pos": WorldRules.ZONE_CANYON_EAST_XZ.x * Vector3.RIGHT + WorldRules.ZONE_CANYON_EAST_XZ.y * Vector3.BACK + Vector3(-32.0, 26.0, 30.0), "look_at": WorldRules.ZONE_CANYON_EAST_XZ.x * Vector3.RIGHT + WorldRules.ZONE_CANYON_EAST_XZ.y * Vector3.BACK + Vector3(0.0, 3.0, 0.0)},
		{"t": 15.0, "pos": Vector3(-16.0, 14.0, 22.0), "look_at": Vector3(-2.0, 2.5, 4.0)},
	]


static func sample_outro_camera(elapsed: float) -> Dictionary:
	var frames := get_outro_keyframes()
	var t := clampf(elapsed, 0.0, OUTRO_DURATION)
	var finished := elapsed >= OUTRO_DURATION
	var pos := frames[0]["pos"] as Vector3
	var look_at := frames[0]["look_at"] as Vector3

	for i in range(frames.size() - 1):
		var a := frames[i]
		var b := frames[i + 1]
		var ta := float(a["t"])
		var tb := float(b["t"])
		if t >= ta and t <= tb:
			var frac := smoothstep(0.0, 1.0, (t - ta) / maxf(tb - ta, 0.001))
			pos = (a["pos"] as Vector3).lerp(b["pos"] as Vector3, frac)
			look_at = (a["look_at"] as Vector3).lerp(b["look_at"] as Vector3, frac)
			break

	return {
		"pos": pos,
		"look_at": look_at,
		"progress": clampf(t / OUTRO_DURATION, 0.0, 1.0),
		"finished": finished,
	}
