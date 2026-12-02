class_name Mission
extends Node
## Story missions 1 ("Пропавший скот"), 2 ("Кладка в пещере"), and 3 ("Сейсмостанция под угрозой"): shared worm/radio/radar loop and per-mission setups.

const PLAYER_MAX_HP := 100.0
const RADAR_MAX_RANGE := 60.0
const REPORT_RADIUS := 8.0
const RADIO_LINE_DURATION := 4.5
const RADIO_COMPLETE_DURATION := 5.0
const M2_TURRET_DAMAGE_MULT := 1.5

const GATE_POS_XZ := Vector2(0.0, -26.0)
const FUNNEL_POS_XZ := Vector2(16.0, -86.0)
const WORM_SPAWNS_M1_XZ: Array[Vector2] = [
	Vector2(10.0, -72.0),
	Vector2(24.0, -84.0),
	Vector2(14.0, -98.0),
]

const CAVE_ZONE_XZ := Vector2(20.0, -98.0)
const WORM_SPAWNS_M2_XZ: Array[Vector2] = [
	Vector2(-4.0, -84.0),
	Vector2(46.0, -80.0),
	Vector2(28.0, -132.0),
]
const SLAB_REST_LOCAL := Vector3(0.0, 5.9, -1.0)
const SLAB_DROP_LOCAL := Vector3(0.0, 0.35, -0.4)

const STATION_POS_XZ := Vector2(0.0, -108.0)
const STATION_DOOR_OFFSET_Z := 4.55
const STATION_BLOCK_SIZE := Vector3(12.0, 5.0, 9.0)
const STATION_DOOR_SIZE := Vector3(2.4, 3.2, 0.16)
const STATION_MAST_HEIGHT := 9.0
const WAVE_SPAWN_MIN_R := 80.0
const WAVE_SPAWN_MAX_R := 110.0

const RADIO_INTRO_VAL := "Вэл: «Ребята из PSS, у ворот ранчо огромная воронка — за ночь пропал весь скот!»"
const RADIO_INTRO_RHONDA := "Ронда: «Вижу три отметки на сейсморадаре. Это грабоиды — бей турелью в окно после выныривания!»"
const RADIO_COMPLETE_RHONDA := "Ронда: «Чистая работа, Барсук. Сейсмика утихла — выезд закрыт, кредиты начислены.»"
const RADIO_M2_START_RHONDA := "Ронда: «Кладка подтверждена. Ставь заряд и уходи.»"
const RADIO_M2_BLAST_RHONDA := "Ронда: «Слишком организованно для животных...»"
const RADIO_M3_START_TECH := "Техник: «Не дай им добраться до двери!»"
const RADIO_M3_WAVE2_RHONDA := "Ронда: «Они действуют стаей.»"
const RADIO_M3_VICTORY_RHONDA := "Ронда: «Станция держится...»"

var worms: Array[Dictionary] = []
var player_hp := PLAYER_MAX_HP
var failed := false
var completed := false
var active := true

var _mission_no := 1
var _track: DesertTrack
var _props_root: Node3D
var _visuals: Array[WormVisual] = []
var _report_ring: MeshInstance3D
var _radio_queue: Array[Dictionary] = []
var _radio_text := ""
var _radio_timer := 0.0
var _elapsed := 0.0

var _cave_root: Node3D
var _cave_slab: MeshInstance3D
var _cave_zone_pos := Vector3.ZERO
var _bomb_zone_ring: MeshInstance3D
var _bomb_mesh: MeshInstance3D
var _bomb_mat: StandardMaterial3D
var _crater_ring: MeshInstance3D
var _blast_light: OmniLight3D
var _blast_dust: GPUParticles3D
var _slab_tween: Tween
var _flash_tween: Tween
var _bomb: Dictionary = BombRules.make_bomb()
var _bomb_progress := 0.0
var _bomb_fuse_remaining := 0.0

var _station_root: Node3D
var _station_pos := Vector3.ZERO
var _station_door_pos := Vector3.ZERO
var _station_beacon_mat: StandardMaterial3D
var _door_ring: MeshInstance3D
var _door_ring_mat: StandardMaterial3D
var _station: Dictionary = StationRules.make_station()
var _wave_state: Dictionary = {"wave": 0, "timer": 0.0, "active": false}
var _current_wave_index := 0
var _wave_rng := RandomNumberGenerator.new()

var _prev_worm_positions: Dictionary = {}
var _worm_headings: Dictionary = {}


func setup(track: DesertTrack, world_parent: Node3D, mission_no: int = 1) -> void:
	_track = track
	_mission_no = mission_no
	_props_root = Node3D.new()
	_props_root.name = "MissionProps"
	world_parent.add_child(_props_root)

	if _mission_no == 3:
		_build_mission3()
	elif _mission_no == 2:
		_build_mission2()
	else:
		_build_mission1()
	_build_worm_visuals()
	reset()


func reset() -> void:
	player_hp = PLAYER_MAX_HP
	failed = false
	completed = false
	_elapsed = 0.0
	_radio_queue.clear()
	_radio_text = ""
	_radio_timer = 0.0
	_prev_worm_positions.clear()
	_worm_headings.clear()

	if _mission_no == 3:
		_reset_mission3()
		return

	worms.clear()
	var spawns := _worm_spawns()
	for i in spawns.size():
		var sp := spawns[i]
		var y := _sample_y(sp.x, sp.y)
		var w := {
			"id": "worm_%d" % i,
			"label": "Грабоид %d" % (i + 1),
			"pos": Vector3(sp.x, y, sp.y),
			"phase": WormRules.PHASE_DORMANT,
			"hp": WormRules.WORM_HP,
			"dead": false,
			"just_attacked": false,
		}
		worms.append(w)
		if i < _visuals.size():
			_visuals[i].visible = true
			_visuals[i].reset()
			_visuals[i].update(w, 0.0)

	if _mission_no == 2:
		_reset_mission2()
	else:
		if _report_ring != null:
			_report_ring.visible = false
		_queue_radio(RADIO_INTRO_VAL, RADIO_LINE_DURATION)
		_queue_radio(RADIO_INTRO_RHONDA, RADIO_LINE_DURATION)


func update(
	delta: float,
	buggy_pos: Vector3,
	buggy_fwd: Vector3,
	speed: float,
	boosting: bool,
	input: InputController
) -> Dictionary:
	_elapsed += delta
	_step_radio(delta)

	var noise := WormRules.noise_radius(speed, boosting)
	var bump_positions: Dictionary = {}
	var just_hit := false
	_snapshot_worm_positions()

	if _mission_no == 3:
		just_hit = _step_mission3(delta, buggy_pos, input)
	elif active and not failed:
		var player_state := {
			"pos": buggy_pos,
			"speed": speed,
			"boosting": boosting,
			"noise_radius": noise,
		}
		for i in worms.size():
			var next_w := WormRules.step_worm(worms[i], player_state, delta)
			if not completed and bool(next_w.get("just_attacked", false)):
				var atk: Dictionary = next_w.get("last_attack", {})
				if bool(atk.get("hit", false)):
					var dmg := float(atk.get("damage", WormRules.DAMAGE_PER_HIT))
					player_hp = maxf(0.0, player_hp - dmg)
					just_hit = true
					if input != null:
						input.rumble(0.65, 0.90, 0.28)
					if player_hp <= 0.0:
						failed = true
			worms[i] = next_w

	_update_worm_headings()

	for i in _visuals.size():
		if i < worms.size():
			_visuals[i].visible = true
			_visuals[i].update(worms[i], delta)
			bump_positions[String(worms[i]["id"])] = _visuals[i].get_bump_world_position()
		else:
			_visuals[i].visible = false

	var alive_count := _count_alive_worms()
	var just_exploded := false
	if _mission_no == 2:
		var m2_res := _step_mission2(delta, buggy_pos, speed, input)
		just_exploded = bool(m2_res["exploded"])
		if bool(m2_res["blast_hit"]):
			just_hit = true
	elif _mission_no == 1:
		_step_mission1(alive_count, buggy_pos, input)

	var pings := WormRules.radar_pings(worms, buggy_pos, buggy_fwd, RADAR_MAX_RANGE)
	_attach_ping_headings(pings, buggy_fwd)
	return {
		"mission_no": _mission_no,
		"mission_title": _mission_title(),
		"worms": worms,
		"bump_positions": bump_positions,
		"pings": pings,
		"max_range": RADAR_MAX_RANGE,
		"noise_radius": noise,
		"player_hp": player_hp,
		"worms_alive": alive_count,
		"worms_total": worms.size(),
		"objective": _current_objective(alive_count, buggy_pos),
		"notice": _radio_text,
		"completed": completed,
		"failed": failed,
		"just_hit": just_hit,
		"just_exploded": just_exploded,
		"bomb_state": String(_bomb.get("state", BombRules.STATE_IDLE)),
		"bomb_progress": _bomb_progress,
		"bomb_fuse_remaining": _bomb_fuse_remaining,
		"damage_mult_reward": M2_TURRET_DAMAGE_MULT if (_mission_no == 2 and completed) else 1.0,
		"station_hp": float(_station.get("hp", StationRules.STATION_HP)),
		"station_max_hp": float(_station.get("max_hp", StationRules.STATION_HP)),
		"wave_num": _current_wave_index + 1,
		"wave_total": StationRules.WAVE_SIZES.size(),
		"radar_upgrade": _mission_no == 3 and completed,
	}


func get_bump_positions() -> Dictionary:
	var out: Dictionary = {}
	for i in worms.size():
		if i < _visuals.size():
			out[String(worms[i]["id"])] = _visuals[i].get_bump_world_position()
	return out


func is_failed() -> bool:
	return failed


func _build_mission1() -> void:
	_build_ranch_gate()
	_build_field_funnel()
	_build_report_ring()


func _build_mission2() -> void:
	var zx := CAVE_ZONE_XZ.x
	var zz := CAVE_ZONE_XZ.y
	_cave_zone_pos = Vector3(zx, _sample_y(zx, zz), zz)
	_build_cave_prop()
	_build_bomb_zone_ring()
	_build_bomb_mesh()
	_build_blast_fx()


func _build_mission3() -> void:
	var sx := STATION_POS_XZ.x
	var sz := STATION_POS_XZ.y
	_station_pos = Vector3(sx, _sample_y(sx, sz), sz)
	var dz := sz + STATION_DOOR_OFFSET_Z
	_station_door_pos = Vector3(sx, _sample_y(sx, dz), dz)
	_build_station_prop()
	_build_door_ring()


func _reset_mission3() -> void:
	_station = StationRules.make_station()
	_wave_state = {"wave": 0, "timer": 0.0, "active": false}
	_current_wave_index = 0
	_wave_rng.seed = 3030
	if _door_ring != null:
		_door_ring.visible = true
	if _door_ring_mat != null:
		_door_ring_mat.albedo_color = Color(0.28, 0.82, 1.0, 0.72)
		_door_ring_mat.emission = Color(0.28, 0.82, 1.0)
	if _station_beacon_mat != null:
		_station_beacon_mat.emission_energy_multiplier = 3.0

	worms.clear()
	var first_wave := StationRules.step_waves(_wave_state, 0, 0.0)
	_current_wave_index = int(first_wave.get("wave_index", 0))
	var count := int(first_wave.get("spawn", 0))
	if count > 0:
		_spawn_station_wave(_current_wave_index, count)
	_queue_radio(RADIO_M3_START_TECH, RADIO_LINE_DURATION)


func _reset_mission2() -> void:
	if _slab_tween != null and _slab_tween.is_valid():
		_slab_tween.kill()
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()

	_bomb = BombRules.make_bomb()
	_bomb_progress = 0.0
	_bomb_fuse_remaining = 0.0

	if _cave_slab != null:
		_cave_slab.position = SLAB_REST_LOCAL
		_cave_slab.rotation = Vector3.ZERO
	if _bomb_zone_ring != null:
		_bomb_zone_ring.visible = true
	if _bomb_mesh != null:
		_bomb_mesh.visible = false
	if _crater_ring != null:
		_crater_ring.visible = false
	if _blast_light != null:
		_blast_light.visible = false
		_blast_light.light_energy = 0.0
	if _blast_dust != null:
		_blast_dust.emitting = false
		_blast_dust.restart()

	_queue_radio(RADIO_M2_START_RHONDA, RADIO_LINE_DURATION)


func _step_mission1(alive_count: int, buggy_pos: Vector3, input: InputController) -> void:
	var returning := active and alive_count == 0 and not failed and not completed
	if _report_ring != null:
		_report_ring.visible = returning
		if returning:
			var pulse := 0.96 + 0.04 * sin(_elapsed * 4.5)
			_report_ring.scale = Vector3(pulse, 0.25, pulse)

	if returning and _is_in_report_zone(buggy_pos):
		completed = true
		if _report_ring != null:
			_report_ring.visible = false
		_radio_queue.clear()
		_play_radio_now(RADIO_COMPLETE_RHONDA, RADIO_COMPLETE_DURATION)
		if input != null:
			input.rumble(0.25, 0.45, 0.22)


func _step_mission2(delta: float, buggy_pos: Vector3, speed: float, input: InputController) -> Dictionary:
	if _bomb_zone_ring != null and _bomb_zone_ring.visible:
		var pulse := 0.97 + 0.03 * sin(_elapsed * 4.0)
		_bomb_zone_ring.scale = Vector3(pulse, 0.25, pulse)

	if not active or failed or completed:
		return {"exploded": false, "blast_hit": false}

	var state := String(_bomb.get("state", BombRules.STATE_IDLE))
	if state == BombRules.STATE_IDLE:
		_bomb_progress = 0.0
		_bomb_fuse_remaining = 0.0
		if input != null and input.use_held:
			if BombRules.start_place(_bomb, buggy_pos, _cave_zone_pos, absf(speed)):
				input.rumble(0.15, 0.22, 0.08)
		return {"exploded": false, "blast_hit": false}

	if state == BombRules.STATE_PLACING:
		if input == null or not input.use_held:
			BombRules.cancel_place(_bomb)
			_bomb_progress = 0.0
			return {"exploded": false, "blast_hit": false}

		var place_res := BombRules.step_place(_bomb, buggy_pos, _cave_zone_pos, delta, absf(speed))
		var status := String(place_res.get("status", BombRules.STATUS_CANCELLED))
		if status == BombRules.STATUS_ARMED:
			_bomb_progress = 1.0
			_bomb_fuse_remaining = BombRules.FUSE_SEC
			if _bomb_zone_ring != null:
				_bomb_zone_ring.visible = false
			if _bomb_mesh != null:
				_bomb_mesh.visible = true
			if input != null:
				input.rumble(0.32, 0.55, 0.18)
		elif status == BombRules.STATUS_CANCELLED:
			_bomb_progress = 0.0
		else:
			_bomb_progress = float(place_res.get("progress", 0.0))
		return {"exploded": false, "blast_hit": false}

	if state == BombRules.STATE_ARMED:
		var fuse_res := BombRules.step_fuse(_bomb, delta)
		_bomb_fuse_remaining = float(fuse_res.get("remaining", 0.0))
		if _bomb_mat != null:
			var blink := 0.5 + 0.5 * sin(_elapsed * 14.0)
			_bomb_mat.emission_energy_multiplier = lerpf(1.2, 4.2, blink)
		if bool(fuse_res.get("exploded", false)):
			_trigger_m2_explosion()
			var blast_dmg := BombRules.blast_damage(buggy_pos, _cave_zone_pos)
			var blast_hit := blast_dmg > 0.0
			if blast_hit:
				player_hp = maxf(0.0, player_hp - blast_dmg)
				if input != null:
					input.rumble(0.85, 1.0, 0.45)
				if player_hp <= 0.0:
					failed = true
			if not failed:
				completed = true
				_radio_queue.clear()
				_play_radio_now(RADIO_M2_BLAST_RHONDA, RADIO_COMPLETE_DURATION)
				if input != null and not blast_hit:
					input.rumble(0.35, 0.65, 0.30)
			return {"exploded": true, "blast_hit": blast_hit}

	return {"exploded": false, "blast_hit": false}


func _trigger_m2_explosion() -> void:
	if _bomb_mesh != null:
		_bomb_mesh.visible = false
	if _crater_ring != null:
		_crater_ring.visible = true

	if _blast_light != null:
		_blast_light.visible = true
		_blast_light.light_energy = 16.0
		if _flash_tween != null and _flash_tween.is_valid():
			_flash_tween.kill()
		_flash_tween = create_tween()
		_flash_tween.tween_property(_blast_light, "light_energy", 0.0, 0.25)
		_flash_tween.tween_callback(func() -> void:
			if _blast_light != null:
				_blast_light.visible = false
		)

	if _blast_dust != null:
		_blast_dust.restart()
		_blast_dust.emitting = true

	if _cave_slab != null:
		if _slab_tween != null and _slab_tween.is_valid():
			_slab_tween.kill()
		_slab_tween = create_tween().set_parallel(true)
		_slab_tween.tween_property(_cave_slab, "position", SLAB_DROP_LOCAL, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_slab_tween.tween_property(_cave_slab, "rotation", Vector3(0.16, 0.08, -0.14), 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


func _step_mission3(delta: float, buggy_pos: Vector3, input: InputController) -> bool:
	var destroyed := float(_station.get("hp", 0.0)) <= 0.0
	if _station_beacon_mat != null:
		var pulse := 0.5 + 0.5 * sin(_elapsed * 5.2)
		_station_beacon_mat.emission_energy_multiplier = 0.15 if destroyed else lerpf(0.9, 5.2, pulse)

	if not active or failed or completed:
		return false

	var player_hit := false
	var alive_positions: Array[Vector3] = []
	for i in worms.size():
		var w := worms[i]
		if bool(w.get("dead", false)) or float(w.get("hp", WormRules.WORM_HP)) <= 0.0:
			continue

		var w_pos := w.get("pos", Vector3.ZERO) as Vector3
		var target_kind := StationRules.pick_target(w_pos, buggy_pos, _station_door_pos)
		if String(w.get("phase", "")) == WormRules.PHASE_DORMANT:
			w["phase"] = WormRules.PHASE_APPROACH
		if target_kind == StationRules.TARGET_STATION and String(w.get("phase", "")) == WormRules.PHASE_APPROACH:
			w["target_pos"] = _station_door_pos

		var target_pos := _station_door_pos if target_kind == StationRules.TARGET_STATION else buggy_pos
		var target_state := {
			"pos": target_pos,
			"speed": 0.0,
			"noise_radius": 30.0,
		}
		var next_w := WormRules.step_worm(w, target_state, delta)
		if target_kind == StationRules.TARGET_PLAYER and bool(next_w.get("just_attacked", false)):
			var atk: Dictionary = next_w.get("last_attack", {})
			if bool(atk.get("hit", false)):
				var dmg := float(atk.get("damage", WormRules.DAMAGE_PER_HIT))
				player_hp = maxf(0.0, player_hp - dmg)
				player_hit = true
				if input != null:
					input.rumble(0.65, 0.90, 0.28)
				if player_hp <= 0.0:
					failed = true
		worms[i] = next_w
		if not bool(next_w.get("dead", false)) and float(next_w.get("hp", WormRules.WORM_HP)) > 0.0:
			alive_positions.append(next_w.get("pos", Vector3.ZERO) as Vector3)

	var st_res := StationRules.step_station(_station, alive_positions, _station_door_pos, buggy_pos, delta)
	if _door_ring != null:
		var ring_pulse := 0.97 + 0.03 * sin(_elapsed * 4.0)
		_door_ring.scale = Vector3(ring_pulse, 0.25, ring_pulse)
		if _door_ring_mat != null:
			var chewing := int(st_res.get("chewing", 0)) > 0
			var ring_col := Color(1.0, 0.30, 0.16, 0.86) if chewing else Color(0.28, 0.82, 1.0, 0.72)
			_door_ring_mat.albedo_color = ring_col
			_door_ring_mat.emission = Color(ring_col.r, ring_col.g, ring_col.b)

	if bool(st_res.get("destroyed", false)):
		failed = true
		if input != null:
			input.rumble(0.85, 1.0, 0.45)
		return player_hit

	if failed:
		return player_hit

	var wave_res := StationRules.step_waves(_wave_state, alive_positions.size(), delta)
	_current_wave_index = int(wave_res.get("wave_index", _current_wave_index))
	var spawn_count := int(wave_res.get("spawn", 0))
	if spawn_count > 0:
		_spawn_station_wave(_current_wave_index, spawn_count)
		if _current_wave_index == 1:
			_queue_radio(RADIO_M3_WAVE2_RHONDA, RADIO_LINE_DURATION)
	elif bool(wave_res.get("done", false)) and not completed:
		completed = true
		_radio_queue.clear()
		_play_radio_now(RADIO_M3_VICTORY_RHONDA, RADIO_COMPLETE_DURATION)
		if input != null:
			input.rumble(0.25, 0.45, 0.22)

	return player_hit


func _spawn_station_wave(wave_idx: int, count: int) -> void:
	worms.clear()
	_prev_worm_positions.clear()
	_worm_headings.clear()
	var arc_min := -0.14 * PI
	var arc_max := 1.14 * PI
	var span := arc_max - arc_min
	var avoid_origin := Vector2.ZERO if wave_idx == 0 else Vector2(_station_door_pos.x, _station_door_pos.z)

	for i in count:
		var t0 := float(i) / float(maxi(count, 1))
		var t1 := float(i + 1) / float(maxi(count, 1))
		var sp_xz := Vector2.ZERO
		for _attempt in 8:
			var ang := _wave_rng.randf_range(arc_min + span * t0, arc_min + span * t1)
			var dist := _wave_rng.randf_range(WAVE_SPAWN_MIN_R, WAVE_SPAWN_MAX_R)
			var cx := _station_pos.x + cos(ang) * dist
			var cz := _station_pos.z + sin(ang) * dist
			if absf(cx) > 165.0 or absf(cz) > 165.0:
				continue
			if wave_idx == 0 and Vector2(cx, cz).distance_to(avoid_origin) < 30.0:
				continue
			sp_xz = Vector2(cx, cz)
			break
		if sp_xz == Vector2.ZERO:
			var fallback_ang := arc_min + span * ((t0 + t1) * 0.5)
			var fallback_r := (WAVE_SPAWN_MIN_R + WAVE_SPAWN_MAX_R) * 0.5
			sp_xz = Vector2(
				clampf(_station_pos.x + cos(fallback_ang) * fallback_r, -165.0, 165.0),
				clampf(_station_pos.z + sin(fallback_ang) * fallback_r, -165.0, 165.0)
			)

		var sy := _sample_y(sp_xz.x, sp_xz.y)
		var wpos := Vector3(sp_xz.x, sy, sp_xz.y)
		var wid := "w%d_%d" % [wave_idx, i]
		var w := {
			"id": wid,
			"label": "Грабоид %d" % (i + 1),
			"pos": wpos,
			"phase": WormRules.PHASE_APPROACH,
			"target_pos": _station_door_pos,
			"hp": WormRules.WORM_HP,
			"dead": false,
			"just_attacked": false,
		}
		worms.append(w)
		var to_door := Vector3(_station_door_pos.x - wpos.x, 0.0, _station_door_pos.z - wpos.z)
		if to_door.length_squared() > 0.0001:
			_worm_headings[wid] = to_door.normalized()
		if i < _visuals.size():
			_visuals[i].visible = true
			_visuals[i].reset()
			_visuals[i].update(w, 0.0)

	for j in range(worms.size(), _visuals.size()):
		_visuals[j].visible = false


func _worm_spawns() -> Array[Vector2]:
	return WORM_SPAWNS_M2_XZ if _mission_no == 2 else WORM_SPAWNS_M1_XZ


func _mission_title() -> String:
	if _mission_no == 3:
		return "Миссия 3: Сейсмостанция под угрозой"
	if _mission_no == 2:
		return "Миссия 2: Кладка в пещере"
	return "Миссия 1: Пропавший скот"


func _count_alive_worms() -> int:
	var count := 0
	for w in worms:
		if not bool(w.get("dead", false)) and float(w.get("hp", WormRules.WORM_HP)) > 0.0:
			count += 1
	return count


func _is_in_report_zone(buggy_pos: Vector3) -> bool:
	var dx := buggy_pos.x - GATE_POS_XZ.x
	var dz := buggy_pos.z - GATE_POS_XZ.y
	return sqrt(dx * dx + dz * dz) <= REPORT_RADIUS


func _current_objective(alive_count: int, buggy_pos: Vector3) -> String:
	if failed:
		var station_lost := _mission_no == 3 and float(_station.get("hp", 0.0)) <= 0.0
		return "Станция разрушена" if station_lost else "Багги уничтожен"
	if completed:
		return "Миссия выполнена"
	if _mission_no == 3:
		var outside_leash := active and _xz_distance(buggy_pos, _station_door_pos) > StationRules.LEASH_RADIUS
		return "Вернись к станции!" if outside_leash else "Защити станцию от волн грабоидов"
	if _mission_no == 2:
		var armed := String(_bomb.get("state", BombRules.STATE_IDLE)) == BombRules.STATE_ARMED
		return "Уезжай! Бомба 10 с" if armed else "Поставь бомбу у кладки"
	return "Вернись к воротам" if alive_count == 0 else "Уничтожь грабоидов у воронки"


func _snapshot_worm_positions() -> void:
	_prev_worm_positions.clear()
	for w in worms:
		var wid := String(w.get("id", ""))
		if wid.is_empty():
			continue
		_prev_worm_positions[wid] = w.get("pos", Vector3.ZERO) as Vector3


func _update_worm_headings() -> void:
	for w in worms:
		var wid := String(w.get("id", ""))
		if wid.is_empty() or not _prev_worm_positions.has(wid):
			continue
		var prev_pos := _prev_worm_positions[wid] as Vector3
		var cur_pos := w.get("pos", Vector3.ZERO) as Vector3
		var move := Vector3(cur_pos.x - prev_pos.x, 0.0, cur_pos.z - prev_pos.z)
		if move.length_squared() > 0.0001:
			_worm_headings[wid] = move.normalized()


func _attach_ping_headings(pings: Array, buggy_fwd: Vector3) -> void:
	var fwd := Vector3(buggy_fwd.x, 0.0, buggy_fwd.z)
	if fwd.length_squared() <= 0.000001:
		fwd = Vector3.FORWARD
	else:
		fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP).normalized()

	for item in pings:
		if not (item is Dictionary):
			continue
		var ping := item as Dictionary
		var wid := String(ping.get("id", ""))
		if not _worm_headings.has(wid):
			continue
		var h_world := _worm_headings[wid] as Vector3
		ping["heading"] = rad_to_deg(atan2(h_world.dot(right), h_world.dot(fwd)))


func _xz_distance(a: Vector3, b: Vector3) -> float:
	var dx := b.x - a.x
	var dz := b.z - a.z
	return sqrt(dx * dx + dz * dz)


func _queue_radio(text: String, duration: float) -> void:
	if _radio_timer <= 0.0 and _radio_text.is_empty():
		_play_radio_now(text, duration)
	else:
		_radio_queue.append({"text": text, "duration": duration})


func _play_radio_now(text: String, duration: float) -> void:
	_radio_text = text
	_radio_timer = duration


func _step_radio(delta: float) -> void:
	if _radio_timer <= 0.0:
		return
	_radio_timer -= delta
	if _radio_timer <= 0.0:
		if _radio_queue.is_empty():
			_radio_text = ""
			_radio_timer = 0.0
		else:
			var nxt: Dictionary = _radio_queue.pop_front()
			_play_radio_now(String(nxt["text"]), float(nxt["duration"]))


func _build_worm_visuals() -> void:
	var vis_count := _max_worm_visuals()
	for i in vis_count:
		var vis := WormVisual.new()
		vis.name = "WormVisual_%d" % i
		vis.set_terrain(_track)
		_props_root.add_child(vis)
		_visuals.append(vis)


func _max_worm_visuals() -> int:
	if _mission_no == 3:
		var max_sz := 0
		for sz in StationRules.WAVE_SIZES:
			max_sz = maxi(max_sz, sz)
		return max_sz
	return _worm_spawns().size()


func _build_station_prop() -> void:
	_station_root = Node3D.new()
	_station_root.name = "SeismicStation"
	_station_root.position = _station_pos
	_props_root.add_child(_station_root)

	var concrete_mat := StandardMaterial3D.new()
	concrete_mat.albedo_color = Color(0.62, 0.60, 0.56)
	concrete_mat.roughness = 0.92

	var block_mesh := BoxMesh.new()
	block_mesh.size = STATION_BLOCK_SIZE
	var block := MeshInstance3D.new()
	block.name = "StationBlock"
	block.mesh = block_mesh
	block.material_override = concrete_mat
	block.position = Vector3(0.0, 2.1, 0.0)
	_station_root.add_child(block)

	var door_mat := StandardMaterial3D.new()
	door_mat.albedo_color = Color(0.05, 0.05, 0.06)
	door_mat.roughness = 0.85

	var door_mesh := BoxMesh.new()
	door_mesh.size = STATION_DOOR_SIZE
	var door := MeshInstance3D.new()
	door.name = "StationDoor"
	door.mesh = door_mesh
	door.material_override = door_mat
	door.position = Vector3(0.0, 1.5, STATION_DOOR_OFFSET_Z)
	_station_root.add_child(door)

	var mast_mat := StandardMaterial3D.new()
	mast_mat.albedo_color = Color(0.34, 0.36, 0.38)
	mast_mat.metallic = 0.55
	mast_mat.roughness = 0.45

	var mast_mesh := CylinderMesh.new()
	mast_mesh.top_radius = 0.08
	mast_mesh.bottom_radius = 0.15
	mast_mesh.height = STATION_MAST_HEIGHT
	mast_mesh.radial_segments = 8
	var mast := MeshInstance3D.new()
	mast.name = "AntennaMast"
	mast.mesh = mast_mesh
	mast.material_override = mast_mat
	mast.position = Vector3(3.4, 4.6 + STATION_MAST_HEIGHT * 0.5, -1.5)
	_station_root.add_child(mast)

	var beacon_mesh := SphereMesh.new()
	beacon_mesh.radius = 0.38
	beacon_mesh.height = 0.76
	beacon_mesh.radial_segments = 10
	beacon_mesh.rings = 6

	_station_beacon_mat = StandardMaterial3D.new()
	_station_beacon_mat.albedo_color = Color(1.0, 0.18, 0.12)
	_station_beacon_mat.emission_enabled = true
	_station_beacon_mat.emission = Color(1.0, 0.12, 0.08)
	_station_beacon_mat.emission_energy_multiplier = 3.0
	_station_beacon_mat.roughness = 0.35

	var beacon := MeshInstance3D.new()
	beacon.name = "AntennaBeacon"
	beacon.mesh = beacon_mesh
	beacon.material_override = _station_beacon_mat
	beacon.position = Vector3(3.4, 4.6 + STATION_MAST_HEIGHT + 0.15, -1.5)
	_station_root.add_child(beacon)


func _build_door_ring() -> void:
	_door_ring = _make_ground_ring(
		"StationDoorRing",
		StationRules.DOOR_RADIUS - 0.35,
		StationRules.DOOR_RADIUS,
		Color(0.28, 0.82, 1.0, 0.72),
		_station_door_pos + Vector3(0.0, 0.10, 0.0),
		true
	)
	_door_ring_mat = _door_ring.material_override as StandardMaterial3D


func _build_cave_prop() -> void:
	var into_cave := Vector3(CAVE_ZONE_XZ.x, 0.0, CAVE_ZONE_XZ.y).normalized()
	var yaw := atan2(-into_cave.x, -into_cave.z)

	_cave_root = Node3D.new()
	_cave_root.name = "CaveProp"
	_cave_root.position = _cave_zone_pos
	_cave_root.rotation.y = yaw
	_props_root.add_child(_cave_root)

	var mouth_mat := StandardMaterial3D.new()
	mouth_mat.albedo_color = Color(0.04, 0.035, 0.035)
	mouth_mat.roughness = 1.0

	var mouth_mesh := BoxMesh.new()
	mouth_mesh.size = Vector3(12.0, 5.8, 7.0)
	var mouth := MeshInstance3D.new()
	mouth.name = "CaveMouth"
	mouth.mesh = mouth_mesh
	mouth.material_override = mouth_mat
	mouth.position = Vector3(0.0, 2.3, -8.5)
	_cave_root.add_child(mouth)

	var rock_mat := StandardMaterial3D.new()
	rock_mat.albedo_color = Color(0.50, 0.39, 0.27)
	rock_mat.roughness = 0.94

	var pillar_mesh := BoxMesh.new()
	pillar_mesh.size = Vector3(2.6, 7.0, 3.2)
	var cave_basis := Basis(Vector3.UP, yaw)
	for side: float in [-1.0, 1.0]:
		var local_xz := Vector3(side * 7.0, 0.0, -2.2)
		var world_xz := _cave_zone_pos + cave_basis * local_xz
		var gy := _sample_y(world_xz.x, world_xz.z)
		var pillar := MeshInstance3D.new()
		pillar.name = "CavePillar_%s" % ("L" if side < 0.0 else "R")
		pillar.mesh = pillar_mesh
		pillar.material_override = rock_mat
		pillar.position = Vector3(local_xz.x, (gy - _cave_zone_pos.y) + 2.9, local_xz.z)
		_cave_root.add_child(pillar)

	var slab_mesh := BoxMesh.new()
	slab_mesh.size = Vector3(16.2, 1.3, 9.2)
	_cave_slab = MeshInstance3D.new()
	_cave_slab.name = "CaveSlabRoof"
	_cave_slab.mesh = slab_mesh
	_cave_slab.material_override = rock_mat
	_cave_slab.position = SLAB_REST_LOCAL
	_cave_root.add_child(_cave_slab)


func _build_bomb_zone_ring() -> void:
	_bomb_zone_ring = _make_ground_ring(
		"BombZoneRing",
		BombRules.ZONE_RADIUS - 0.35,
		BombRules.ZONE_RADIUS,
		Color(1.0, 0.72, 0.20, 0.76),
		_cave_zone_pos + Vector3(0.0, 0.10, 0.0),
		true
	)


func _build_bomb_mesh() -> void:
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.42
	cyl.bottom_radius = 0.48
	cyl.height = 0.85
	cyl.radial_segments = 10

	_bomb_mat = StandardMaterial3D.new()
	_bomb_mat.albedo_color = Color(0.92, 0.28, 0.14)
	_bomb_mat.emission_enabled = true
	_bomb_mat.emission = Color(1.0, 0.24, 0.10)
	_bomb_mat.emission_energy_multiplier = 2.2
	_bomb_mat.roughness = 0.55

	_bomb_mesh = MeshInstance3D.new()
	_bomb_mesh.name = "ArmedBomb"
	_bomb_mesh.mesh = cyl
	_bomb_mesh.material_override = _bomb_mat
	_bomb_mesh.position = _cave_zone_pos + Vector3(0.0, 0.45, 0.0)
	_bomb_mesh.visible = false
	_props_root.add_child(_bomb_mesh)


func _build_blast_fx() -> void:
	_blast_light = OmniLight3D.new()
	_blast_light.name = "BlastFlash"
	_blast_light.light_color = Color.WHITE
	_blast_light.omni_range = 65.0
	_blast_light.omni_attenuation = 1.2
	_blast_light.light_energy = 0.0
	_blast_light.shadow_enabled = false
	_blast_light.visible = false
	_blast_light.position = _cave_zone_pos + Vector3(0.0, 2.5, 0.0)
	_props_root.add_child(_blast_light)

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pmat.emission_sphere_radius = 4.5
	pmat.direction = Vector3(0.0, 1.0, 0.0)
	pmat.spread = 72.0
	pmat.initial_velocity_min = 6.0
	pmat.initial_velocity_max = 15.0
	pmat.gravity = Vector3(0.0, -6.5, 0.0)
	pmat.scale_min = 1.4
	pmat.scale_max = 3.2

	var puff_mesh := SphereMesh.new()
	puff_mesh.radius = 0.45
	puff_mesh.height = 0.90
	puff_mesh.radial_segments = 6
	puff_mesh.rings = 3

	var puff_mat := StandardMaterial3D.new()
	puff_mat.albedo_color = Color(0.84, 0.72, 0.52, 0.55)
	puff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	puff_mat.roughness = 1.0
	puff_mesh.material = puff_mat

	_blast_dust = GPUParticles3D.new()
	_blast_dust.name = "BlastDust"
	_blast_dust.amount = 48
	_blast_dust.lifetime = 1.6
	_blast_dust.one_shot = true
	_blast_dust.explosiveness = 0.92
	_blast_dust.emitting = false
	_blast_dust.process_material = pmat
	_blast_dust.draw_pass_1 = puff_mesh
	_blast_dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_blast_dust.position = _cave_zone_pos + Vector3(0.0, 0.5, 0.0)
	_props_root.add_child(_blast_dust)

	_crater_ring = _make_ground_ring(
		"BlastCraterRing",
		4.2,
		7.4,
		Color(0.32, 0.24, 0.16, 1.0),
		_cave_zone_pos + Vector3(0.0, 0.06, 0.0),
		false
	)
	_crater_ring.scale = Vector3(1.0, 0.28, 1.0)


func _build_ranch_gate() -> void:
	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.42, 0.29, 0.17)
	wood_mat.roughness = 0.88

	var rail_mat := StandardMaterial3D.new()
	rail_mat.albedo_color = Color(0.50, 0.36, 0.22)
	rail_mat.roughness = 0.90

	var gx := GATE_POS_XZ.x
	var gz := GATE_POS_XZ.y
	var half_span := 6.2
	var post_h := 5.0

	var post_mesh := CylinderMesh.new()
	post_mesh.top_radius = 0.22
	post_mesh.bottom_radius = 0.25
	post_mesh.height = post_h
	post_mesh.radial_segments = 8

	var left_y := _sample_y(gx - half_span, gz)
	var right_y := _sample_y(gx + half_span, gz)
	var top_y := maxf(left_y, right_y) + post_h - 0.18

	for side: float in [-1.0, 1.0]:
		var px := gx + side * half_span
		var py := _sample_y(px, gz)
		var post := MeshInstance3D.new()
		post.name = "RanchGatePost_%s" % ("L" if side < 0.0 else "R")
		post.mesh = post_mesh
		post.material_override = wood_mat
		post.position = Vector3(px, py + post_h * 0.5, gz)
		_props_root.add_child(post)

	var crossbar_mesh := BoxMesh.new()
	crossbar_mesh.size = Vector3(half_span * 2.0 + 1.0, 0.34, 0.34)
	var crossbar := MeshInstance3D.new()
	crossbar.name = "RanchGateCrossbar"
	crossbar.mesh = crossbar_mesh
	crossbar.material_override = wood_mat
	crossbar.position = Vector3(gx, top_y, gz)
	_props_root.add_child(crossbar)

	var fence_post_mesh := CylinderMesh.new()
	fence_post_mesh.top_radius = 0.12
	fence_post_mesh.bottom_radius = 0.14
	fence_post_mesh.height = 1.5
	fence_post_mesh.radial_segments = 6

	var section_len := 4.0
	for side: float in [-1.0, 1.0]:
		for s in 3:
			var x0 := gx + side * (half_span + float(s) * section_len)
			var x1 := gx + side * (half_span + float(s + 1) * section_len)
			var y0 := _sample_y(x0, gz)
			var y1 := _sample_y(x1, gz)

			var fpost := MeshInstance3D.new()
			fpost.name = "FencePost_%s_%d" % ["L" if side < 0.0 else "R", s]
			fpost.mesh = fence_post_mesh
			fpost.material_override = wood_mat
			fpost.position = Vector3(x1, y1 + 0.72, gz)
			_props_root.add_child(fpost)

			var ax := minf(x0, x1)
			var bx := maxf(x0, x1)
			var ay := y0 if x0 <= x1 else y1
			var by := y1 if x0 <= x1 else y0
			var dx := bx - ax
			var dy := by - ay
			var span_len := sqrt(dx * dx + dy * dy)
			var angle := atan2(dy, dx)
			var mid_x := (ax + bx) * 0.5
			var mid_y := (ay + by) * 0.5
			for rail_h: float in [0.55, 1.12]:
				var rail_mesh := BoxMesh.new()
				rail_mesh.size = Vector3(span_len, 0.12, 0.10)
				var rail := MeshInstance3D.new()
				rail.name = "FenceRail_%s_%d" % ["L" if side < 0.0 else "R", s]
				rail.mesh = rail_mesh
				rail.material_override = rail_mat
				rail.position = Vector3(mid_x, mid_y + rail_h, gz)
				rail.rotation.z = angle
				_props_root.add_child(rail)


func _build_field_funnel() -> void:
	var fx := FUNNEL_POS_XZ.x
	var fz := FUNNEL_POS_XZ.y
	var fy := _sample_y(fx, fz)

	var funnel := _make_ground_ring(
		"FieldFunnelRim",
		2.1,
		4.6,
		Color(0.54, 0.41, 0.26),
		Vector3(fx, fy + 0.05, fz),
		false
	)
	funnel.scale = Vector3(1.0, 0.25, 1.0)
	funnel.visible = true

	var pit_mesh := CylinderMesh.new()
	pit_mesh.top_radius = 2.3
	pit_mesh.bottom_radius = 1.6
	pit_mesh.height = 0.10
	pit_mesh.radial_segments = 14

	var pit_mat := StandardMaterial3D.new()
	pit_mat.albedo_color = Color(0.24, 0.18, 0.12)
	pit_mat.roughness = 1.0

	var pit := MeshInstance3D.new()
	pit.name = "FieldFunnelPit"
	pit.mesh = pit_mesh
	pit.material_override = pit_mat
	pit.position = Vector3(fx, fy + 0.03, fz)
	pit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_props_root.add_child(pit)


func _build_report_ring() -> void:
	var gy := _sample_y(GATE_POS_XZ.x, GATE_POS_XZ.y)
	_report_ring = _make_ground_ring(
		"ReportZoneRing",
		REPORT_RADIUS - 0.35,
		REPORT_RADIUS,
		Color(0.32, 0.95, 0.45, 0.72),
		Vector3(GATE_POS_XZ.x, gy + 0.10, GATE_POS_XZ.y),
		true
	)


func _make_ground_ring(
	node_name: String,
	inner_r: float,
	outer_r: float,
	color: Color,
	pos: Vector3,
	unshaded_emissive: bool
) -> MeshInstance3D:
	var ring := TorusMesh.new()
	ring.inner_radius = inner_r
	ring.outer_radius = outer_r
	ring.rings = 28
	ring.ring_segments = 6

	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if unshaded_emissive:
		mat.emission_enabled = true
		mat.emission = Color(color.r, color.g, color.b)
		mat.emission_energy_multiplier = 1.6
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		mat.roughness = 0.98

	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = ring
	mi.material_override = mat
	mi.position = pos
	mi.scale = Vector3(1.0, 0.25, 1.0)
	mi.visible = false
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_props_root.add_child(mi)
	return mi


func _sample_y(x: float, z: float) -> float:
	if _track != null:
		return _track.sample_height(x, z)
	return 0.0
