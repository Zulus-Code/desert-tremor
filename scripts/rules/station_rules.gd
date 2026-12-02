class_name StationRules
extends RefCounted
## Pure seismic station defense rules: target priority, door chew DPS, leash penalty, and waves.

const STATION_HP := 300.0
const DOOR_RADIUS := 8.0
const CHEW_DPS := 8.0
const LEASH_RADIUS := 70.0
const LEASH_MULT := 1.6
const WAVE_PAUSE := 4.0
const WAVE_SIZES: Array[int] = [2, 3, 3]
const PLAYER_AGGRO_RADIUS := 25.0
const TIMER_EPS := 0.0001

const TARGET_PLAYER := "player"
const TARGET_STATION := "station"


static func make_station() -> Dictionary:
	return {
		"hp": STATION_HP,
		"max_hp": STATION_HP,
	}


static func pick_target(worm_pos: Vector3, player_pos: Vector3, _door_pos: Vector3) -> String:
	if _xz_distance(worm_pos, player_pos) < PLAYER_AGGRO_RADIUS:
		return TARGET_PLAYER
	return TARGET_STATION


static func step_station(
	station: Dictionary,
	worm_positions: Array,
	door_pos: Vector3,
	player_pos: Vector3,
	delta: float
) -> Dictionary:
	var prev_hp := maxf(0.0, float(station.get("hp", STATION_HP)))
	var chewing := 0
	for item in worm_positions:
		var wpos: Vector3
		if item is Vector3:
			wpos = item as Vector3
		elif item is Dictionary:
			var wd := item as Dictionary
			if bool(wd.get("dead", false)) or float(wd.get("hp", 1.0)) <= 0.0:
				continue
			if wd.has("phase") and String(wd["phase"]) != WormRules.PHASE_VULNERABLE:
				continue
			var pval: Variant = wd.get("pos", Vector3.ZERO)
			if not (pval is Vector3):
				continue
			wpos = pval as Vector3
		else:
			continue
		if _xz_distance(wpos, door_pos) <= DOOR_RADIUS:
			chewing += 1

	var step_dt := maxf(delta, 0.0)
	var rate := CHEW_DPS * LEASH_MULT if _xz_distance(player_pos, door_pos) > LEASH_RADIUS else CHEW_DPS
	var raw_damage := float(chewing) * rate * step_dt
	var new_hp := maxf(0.0, prev_hp - raw_damage)
	station["hp"] = new_hp
	if not station.has("max_hp"):
		station["max_hp"] = STATION_HP

	return {
		"damage": prev_hp - new_hp,
		"destroyed": new_hp <= 0.0,
		"chewing": chewing,
	}


static func step_waves(state: Dictionary, alive_count: int, delta: float) -> Dictionary:
	var wave := maxi(0, int(state.get("wave", 0)))
	var timer := maxf(0.0, float(state.get("timer", 0.0)))
	var active := bool(state.get("active", false))
	var step_dt := maxf(delta, 0.0)
	var total_waves := WAVE_SIZES.size()

	if active:
		var active_idx := clampi(wave - 1, 0, total_waves - 1)
		if alive_count > 0:
			return {"spawn": 0, "wave_index": active_idx, "done": false}
		state["active"] = false
		state["timer"] = 0.0
		if wave >= total_waves:
			return {"spawn": 0, "wave_index": total_waves - 1, "done": true}
		return {"spawn": 0, "wave_index": active_idx, "done": false}

	if wave >= total_waves:
		state["timer"] = 0.0
		return {"spawn": 0, "wave_index": total_waves - 1, "done": true}

	if wave == 0:
		if alive_count > 0:
			return {"spawn": 0, "wave_index": 0, "done": false}
		state["wave"] = 1
		state["timer"] = 0.0
		state["active"] = true
		return {"spawn": WAVE_SIZES[0], "wave_index": 0, "done": false}

	if alive_count > 0:
		return {"spawn": 0, "wave_index": wave - 1, "done": false}

	timer += step_dt
	if timer >= WAVE_PAUSE - TIMER_EPS:
		var next_idx := wave
		state["wave"] = wave + 1
		state["timer"] = 0.0
		state["active"] = true
		return {"spawn": WAVE_SIZES[next_idx], "wave_index": next_idx, "done": false}

	state["timer"] = timer
	return {"spawn": 0, "wave_index": wave - 1, "done": false}


static func _xz_distance(a: Vector3, b: Vector3) -> float:
	var dx := b.x - a.x
	var dz := b.z - a.z
	return sqrt(dx * dx + dz * dz)
