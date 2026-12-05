class_name NetHunt
extends Node3D
## Co-op free hunt over the network. The host simulates worms, hunter armour and kills;
## every peer drives its own buggy locally and streams its pose. Must sit at Main/NetHunt on every peer.

const POSE_SEND_INTERVAL := 1.0 / 20.0
const SNAPSHOT_INTERVAL := 1.0 / 15.0
const SPAWN_STAGGER_SEC := 1.4
const REMOTE_SMOOTH_RATE := 14.0
const NOTICE_SEC := 4.5
const RADAR_MAX_RANGE := 60.0
const LABEL_HEIGHT := 2.7
const UNREACHABLE_POS := Vector3(100000.0, 0.0, 100000.0)

var active := false
## Fixed worm slots shared with the local turret (inactive slots are dead with an empty id).
var worms: Array[Dictionary] = []

var _track: DesertTrack
var _turret: Turret
var _session: NetSession
var _rig_factory: Callable
var _visuals: Array[WormVisual] = []
var _rng := RandomNumberGenerator.new()

## Host-only state.
var _lives: Dictionary = {}
var _kills: Dictionary = {}
var _poses: Dictionary = {}
var _holds: Dictionary = {}
var _coop_credits: Dictionary = {}
var _drops: Array[Dictionary] = []
var _drop_seq := 0
var _director: Dictionary = DirectorRules.make_state()
var _host_kills_delta := 0
var _spawn_cd := 0.0
var _worm_seq := 0
var _snapshot_t := 0.0

## Replicated view of every hunter: peer -> {hp, dead, respawn_t, kills}.
var _scoreboard: Dictionary = {}
var _peer_cargo: Dictionary = {}
var _replicated_drops: Array[Dictionary] = []
var _drop_nodes: Dictionary = {}
var _heat := 0.0
var _heat_tier := 0
var _heat_hunter := false
## peer -> {rig, label, target, speed, steer, turret, spin}.
var _remotes: Dictionary = {}
var _seen_attack_seq: Dictionary = {}

var _pose_t := 0.0
var _local_hp := CoopRules.PLAYER_MAX_HP
var _local_dead := false
var _local_respawn_t := 0.0
var _respawn_pending := false
var _notice := ""
var _notice_t := 0.0


func setup(track: DesertTrack, turret: Turret, session: NetSession, rig_factory: Callable) -> void:
	_track = track
	_turret = turret
	_session = session
	_rig_factory = rig_factory
	_rng.randomize()
	_turret.shot_fired.connect(_on_local_shot)
	_turret.worm_damaged.connect(_on_local_worm_damaged)
	_session.peer_joined.connect(_on_peer_joined)
	_session.peer_left.connect(_on_peer_left)
	_session.relay_status.connect(_on_relay_status)
	for i in CoopRules.MAX_WORM_SLOTS:
		var vis := WormVisual.new()
		vis.name = "NetWorm_%d" % i
		vis.set_terrain(_track)
		vis.visible = false
		add_child(vis)
		_visuals.append(vis)
	_clear_worms()


func start() -> void:
	active = true
	_clear_worms()
	_lives.clear()
	_kills.clear()
	_poses.clear()
	_holds.clear()
	_coop_credits.clear()
	_drops.clear()
	_drop_seq = 0
	_director = DirectorRules.reset_for_contract({}, maxi(1, _session.roster.size()), CoopRules.desired_worm_count(maxi(1, _session.roster.size())))
	_host_kills_delta = 0
	_scoreboard.clear()
	_peer_cargo.clear()
	_replicated_drops.clear()
	_clear_drop_nodes()
	_heat = 0.0
	_heat_tier = 0
	_heat_hunter = false
	_seen_attack_seq.clear()
	_spawn_cd = 2.0
	_snapshot_t = 0.0
	_pose_t = 0.0
	_local_hp = CoopRules.PLAYER_MAX_HP
	_local_dead = false
	_local_respawn_t = 0.0
	_respawn_pending = false
	if _session.is_host():
		_ensure_hunter(1)
	for pid: int in _session.roster:
		if pid != _session.local_peer_id():
			_ensure_remote(pid)
	_post_notice("Сетевая охота началась — черви идут на самого громкого")


func stop() -> void:
	active = false
	_clear_worms()
	_drops.clear()
	_replicated_drops.clear()
	_clear_drop_nodes()
	_heat = 0.0
	_heat_tier = 0
	_heat_hunter = false
	_host_kills_delta = 0
	for pid: int in _remotes.keys():
		_free_remote(pid)
	for vis in _visuals:
		vis.reset()
		vis.visible = false


## Bump/aim positions for the turret, keyed by worm id.
func bump_positions() -> Dictionary:
	var out: Dictionary = {}
	for i in worms.size():
		var wid := String(worms[i].get("id", ""))
		if not wid.is_empty():
			out[wid] = _visuals[i].get_bump_world_position()
	return out


## Session counters for the two-process smoke test (tools/net_smoke.gd).
func stats() -> Dictionary:
	var active_worms := 0
	var hunting := 0
	for w in worms:
		if bool(w.get("slot_active", false)) and not _worm_dead(w):
			active_worms += 1
			if String(w.get("phase", WormRules.PHASE_DORMANT)) != WormRules.PHASE_DORMANT:
				hunting += 1
	var shown := 0
	for pid: int in _remotes:
		if bool((_remotes[pid] as Dictionary)["has_pose"]):
			shown += 1
	return {
		"remotes": shown,
		"worms": active_worms,
		"hunting": hunting,
		"hp": _local_hp,
		"scoreboard": _scoreboard.duplicate(true),
		"drops": _replicated_drops.size(),
		"cargo": _peer_cargo.duplicate(true),
		"heat": _heat,
		"heat_tier": _heat_tier,
		"heat_hunter": _heat_hunter,
	}


func is_local_dead() -> bool:
	return _local_dead


## True once after the local hunter respawns; main then moves the buggy back to the garage.
func consume_respawn() -> bool:
	var r := _respawn_pending
	_respawn_pending = false
	return r


## Advances the hunt one frame. `local` = {xform, pos, fwd, speed, steer_deg, boosting, turret_rot}.
func step(dt: float, local: Dictionary) -> Dictionary:
	if not active:
		return {}
	var my_id := _session.local_peer_id()
	var speed := float(local.get("speed", 0.0))
	var boosting := bool(local.get("boosting", false))
	var my_cargo := _peer_cargo.get(my_id, {}) as Dictionary
	var w_kg := float(my_cargo.get("weight_kg", 0.0))
	var c_noise_mult := CargoRules.noise_multiplier(w_kg)
	var c_speed_mult := CargoRules.speed_multiplier(w_kg)
	var noise := (WormRules.noise_radius(speed, boosting) * c_noise_mult) if not _local_dead else 0.0
	var prev_hp := _local_hp

	_send_pose(dt, local)
	if _session.is_host():
		_poses[1] = {"pos": local.get("pos", Vector3.ZERO), "speed": speed, "boosting": boosting}
		_host_step(dt)
		_snapshot_t -= dt
		if _snapshot_t <= 0.0:
			_snapshot_t = SNAPSHOT_INTERVAL
			_rpc_snapshot.rpc(_make_snapshot())
		_apply_local_life(_scoreboard.get(1, {}) as Dictionary)

	_sync_visuals(dt, local.get("pos", Vector3.ZERO) as Vector3)
	_sync_drop_visuals(dt)
	_step_remotes(dt)
	_notice_t = maxf(0.0, _notice_t - dt)
	if _notice_t <= 0.0:
		_notice = ""

	var pos := local.get("pos", Vector3.ZERO) as Vector3
	var fwd := local.get("fwd", Vector3.FORWARD) as Vector3
	var pings := WormRules.radar_pings(worms, pos, fwd, RADAR_MAX_RANGE)
	var pos2 := Vector2(pos.x, pos.z)
	var fwd2 := Vector2(fwd.x, fwd.z)
	var nearest := _nearest_worm_xz(pos2)
	var markers := NavigationRules.build_coop_markers(pos2, fwd2, _mate_markers(my_id), bool(nearest["has"]), nearest["xz"] as Vector2)
	var alive := 0
	for w in worms:
		if not _worm_dead(w):
			alive += 1

	return {
		"pings": pings,
		"max_range": RADAR_MAX_RANGE,
		"nav_markers": markers,
		"player_heading_deg": NavigationRules.heading_deg_from_fwd(fwd2),
		"player_hp": _local_hp,
		"player_max_hp": CoopRules.PLAYER_MAX_HP,
		"dead": _local_dead,
		"respawn_t": _local_respawn_t,
		"noise_radius": noise,
		"worms_alive": alive,
		"worms_total": worms.size(),
		"just_hit": _local_hp < prev_hp - 0.01,
		"mission_title": _title_text(),
		"objective": _objective_text(),
		"notice": _notice,
		"net_status": _status_text(noise),
		"campaign_mode": CoopRules.MODE_NET_HUNT,
		"cargo_weight_kg": w_kg,
		"cargo_capacity_kg": CargoRules.CAPACITY_KG,
		"cargo_value": int(my_cargo.get("value", 0)),
		"cargo_heavy": CargoRules.is_heavy(w_kg),
		"cargo_overloaded": CargoRules.is_overloaded(w_kg),
		"cargo_speed_mult": c_speed_mult,
		"cargo_noise_mult": c_noise_mult,
		"credits": int(my_cargo.get("credits", 0)),
		"drops": _replicated_drops.size(),
		"heat": _heat,
		"heat_tier": _heat_tier,
		"heat_hunter": _heat_hunter,
		"heat_label": DirectorRules.tier_label(_heat_tier),
	}


func _title_text() -> String:
	var title := "Сетевая охота · охотников: %d/%d" % [_session.roster.size(), CoopRules.MAX_PLAYERS]
	if not _session.public_address.is_empty():
		title += " · адрес для друзей: %s" % _session.public_address
	return title


func _objective_text() -> String:
	if _local_dead:
		return "Багги подбит — возрождение в гараже через %.0f с" % ceilf(_local_respawn_t)
	return "Бейте червей вместе — они идут на самый громкий багги"


func _status_text(noise: float) -> String:
	var parts: Array[String] = []
	var ids: Array = _session.roster.keys()
	ids.sort_custom(func(a: int, b: int) -> bool:
		return _session.player_slot(a) < _session.player_slot(b)
	)
	for pid: int in ids:
		var sb := _scoreboard.get(pid, {}) as Dictionary
		var tag := ""
		if bool(sb.get("dead", false)):
			tag = " ☠%.0fс" % ceilf(float(sb.get("respawn_t", 0.0)))
		else:
			tag = " %d%%" % roundi(float(sb.get("hp", CoopRules.PLAYER_MAX_HP)))
		var me := "▶" if pid == _session.local_peer_id() else ""
		parts.append("%s%s: %d★%s" % [me, _session.player_name(pid), int(sb.get("kills", 0)), tag])
	return "Броня: %d%% · Шум: %d м\n%s" % [roundi(_local_hp), roundi(noise), "  ·  ".join(parts)]


# ---------------------------------------------------------------- host simulation


func _host_step(dt: float) -> void:
	for pid: int in _session.roster:
		_ensure_hunter(pid)
		var life := CoopRules.step_player_life(_lives[pid] as Dictionary, dt)
		_lives[pid] = life

	var hunters := _hunter_list()
	var anchors: Array[Vector2] = []
	for h: Dictionary in hunters:
		var hp3 := h["pos"] as Vector3
		anchors.append(Vector2(hp3.x, hp3.z))
	var rock_check := Callable(self, "_rock_blocked")

	var active_slots := 0
	var alive_worms := 0
	var dir_spd := DirectorRules.worm_speed_mult(int(_director.get("tier", 0)))
	for i in worms.size():
		var w := worms[i]
		if not bool(w.get("slot_active", false)):
			continue
		active_slots += 1
		if _worm_dead(w):
			var corpse := float(w.get("corpse_t", CoopRules.WORM_CORPSE_SEC)) - dt
			w["corpse_t"] = corpse
			if corpse <= 0.0:
				worms[i] = CoopRules.empty_slot()
			continue
		alive_worms += 1
		var idx := CoopRules.select_target(w, hunters)
		var target_state := {"pos": UNREACHABLE_POS, "speed": 0.0, "boosting": false, "noise_radius": 0.0, "on_rock": false, "decoys": []}
		if idx >= 0:
			target_state = hunters[idx]
			w["target_peer"] = int((hunters[idx] as Dictionary)["peer"])
		var next_w := WormRules.step_worm(w, target_state, dt * dir_spd, rock_check)
		if bool(next_w.get("just_attacked", false)):
			next_w["attack_seq"] = int(next_w.get("attack_seq", 0)) + 1
			var atk := next_w.get("last_attack", {}) as Dictionary
			if String(atk.get("kind", "bite")) == "bite":
				for v in CoopRules.bite_victims(next_w["pos"] as Vector3, hunters):
					_host_damage_hunter(int((hunters[v] as Dictionary)["peer"]), WormRules.DAMAGE_PER_HIT)
		worms[i] = next_w

	_spawn_cd = maxf(0.0, _spawn_cd - dt)
	if _spawn_cd <= 0.0 and not anchors.is_empty() and active_slots < CoopRules.desired_worm_count(_session.roster.size()):
		_host_spawn_worm(anchors, rock_check)

	_host_step_director(dt, hunters, anchors, rock_check, alive_worms)
	_host_step_cargo()
	_sync_host_cargo_view()

	for pid: int in _session.roster:
		var life := _lives[pid] as Dictionary
		_scoreboard[pid] = {
			"hp": float(life["hp"]),
			"dead": bool(life["dead"]),
			"respawn_t": float(life.get("respawn_t", 0.0)),
			"kills": int(_kills.get(pid, 0)),
		}
	for pid: int in _scoreboard.keys():
		if not _session.roster.has(pid):
			_scoreboard.erase(pid)


func _hunter_list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for pid: int in _session.roster:
		if not _poses.has(pid):
			continue
		var pose := _poses[pid] as Dictionary
		var life := _lives.get(pid, CoopRules.make_player_life()) as Dictionary
		var pos := pose["pos"] as Vector3
		var spd := float(pose["speed"])
		var boost := bool(pose["boosting"])
		var hold := _holds.get(pid, CargoRules.make_hold()) as Dictionary
		var cn := CargoRules.noise_multiplier(float(hold.get("weight_kg", 0.0)), float(hold.get("capacity_kg", CargoRules.CAPACITY_KG)))
		out.append({
			"peer": pid,
			"pos": pos,
			"speed": spd,
			"boosting": boost,
			"noise_radius": WormRules.noise_radius(spd, boost) * cn,
			"on_rock": WorldRules.is_buggy_on_rock(pos.x, pos.z),
			"alive": not bool(life["dead"]),
			"decoys": [],
		})
	return out


func _host_spawn_worm(anchors: Array[Vector2], rock_check: Callable) -> void:
	var slot := -1
	for i in worms.size():
		if not bool(worms[i].get("slot_active", false)):
			slot = i
			break
	if slot < 0:
		return
	var res := CoopRules.pick_spawn_xz(_rng, anchors, rock_check)
	if not bool(res["ok"]):
		_spawn_cd = 0.4
		return
	var xz := res["xz"] as Vector2
	_worm_seq += 1
	worms[slot] = CoopRules.make_worm(_worm_seq, Vector3(xz.x, _track.sample_height(xz.x, xz.y), xz.y))
	_visuals[slot].reset()
	_spawn_cd = SPAWN_STAGGER_SEC


func _host_damage_hunter(peer_id: int, amount: float) -> void:
	_ensure_hunter(peer_id)
	var life := CoopRules.damage_player(_lives[peer_id] as Dictionary, amount)
	_lives[peer_id] = life
	if bool(life["just_died"]):
		var cur_hold := _holds.get(peer_id, CargoRules.make_hold()) as Dictionary
		var drop_xz := Vector2.ZERO
		if _poses.has(peer_id):
			var dp := (_poses[peer_id] as Dictionary).get("pos", Vector3.ZERO) as Vector3
			drop_xz = Vector2(dp.x, dp.z)
		_drop_seq += 1
		var d_res := CargoRules.drop_on_death(cur_hold, drop_xz, peer_id, true, _drop_seq)
		_holds[peer_id] = d_res["hold"]
		var drop := d_res.get("drop", {}) as Dictionary
		if not drop.is_empty():
			_drops.append(drop)
			_sync_host_cargo_view()
			_rpc_event.rpc("%s подбит — груз (%d кг) на песке!" % [_session.player_name(peer_id), roundi(float(drop["weight_kg"]))])
		else:
			_rpc_event.rpc("%s подбит! Возрождение через %d с" % [_session.player_name(peer_id), roundi(CoopRules.RESPAWN_SEC)])


func _host_damage_worm(worm_id: String, amount: float, shooter: int) -> void:
	for i in worms.size():
		if String(worms[i].get("id", "")) != worm_id:
			continue
		if _worm_dead(worms[i]):
			return
		var updated := WormRules.damage_worm(worms[i], amount, true)
		worms[i] = updated
		if bool(updated.get("dead", false)):
			_host_credit_kill(shooter, updated)
		return


func _host_credit_kill(shooter: int, worm: Dictionary) -> void:
	_ensure_hunter(shooter)
	_kills[shooter] = int(_kills.get(shooter, 0)) + 1
	_host_kills_delta += 1
	var wp := worm.get("pos", Vector3.ZERO) as Vector3
	var item := CargoRules.loot_for_worm(String(worm.get("variant", "")), Vector2(wp.x, wp.z), bool(worm.get("elite", false)))
	var add_res := CargoRules.add_loot(_holds.get(shooter, CargoRules.make_hold()) as Dictionary, item)
	_holds[shooter] = add_res["hold"]
	_sync_host_cargo_view()
	_rpc_event.rpc("%s добил: %s (+%d кг, +%d кр.)" % [
		_session.player_name(shooter),
		String(worm.get("label", "червя")),
		roundi(float(item.get("weight_kg", 0.0))),
		int(item.get("value", 0)),
	])


func _ensure_hunter(peer_id: int) -> void:
	if not _lives.has(peer_id):
		_lives[peer_id] = CoopRules.make_player_life()
	if not _holds.has(peer_id):
		_holds[peer_id] = CargoRules.make_hold()
	if not _coop_credits.has(peer_id):
		_coop_credits[peer_id] = 0


func _host_step_cargo() -> void:
	for di in range(_drops.size() - 1, -1, -1):
		var drop := _drops[di]
		for pid: int in _session.roster:
			var life := _lives.get(pid, {}) as Dictionary
			if bool(life.get("dead", false)) or not _poses.has(pid):
				continue
			var p3 := (_poses[pid] as Dictionary).get("pos", Vector3.ZERO) as Vector3
			var p_res := CargoRules.pickup_drop(_holds.get(pid, CargoRules.make_hold()) as Dictionary, drop, Vector2(p3.x, p3.z))
			if bool(p_res.get("picked", false)):
				_holds[pid] = p_res["hold"]
				_drops.remove_at(di)
				_rpc_event.rpc("%s подобрал груз (+%d кг, +%d кр.)" % [
					_session.player_name(pid),
					roundi(float(p_res.get("added_weight", 0.0))),
					int(p_res.get("added_value", 0)),
				])
				break

	for pid: int in _session.roster:
		var life := _lives.get(pid, {}) as Dictionary
		if bool(life.get("dead", false)) or not _poses.has(pid):
			continue
		var hold := _holds.get(pid, CargoRules.make_hold()) as Dictionary
		if (hold.get("items", []) as Array).is_empty():
			continue
		var p3 := (_poses[pid] as Dictionary).get("pos", Vector3.ZERO) as Vector3
		if WorldRules.is_in_garage_pad(Vector2(p3.x, p3.z)):
			var sold := CargoRules.deliver_at_garage(hold, int(_coop_credits.get(pid, 0)))
			_holds[pid] = sold["hold"]
			_coop_credits[pid] = int(sold["credits"])
			_rpc_event.rpc("%s сдал груз в Гараж PSS: +%d кр." % [_session.player_name(pid), int(sold.get("earned", 0))])


func _sync_host_cargo_view() -> void:
	_replicated_drops.clear()
	for d in _drops:
		var dp := d.get("pos_xz", Vector2.ZERO) as Vector2
		_replicated_drops.append({
			"id": int(d["id"]),
			"pos_xz": dp,
			"value": int(d.get("total_value", 0)),
			"weight_kg": float(d.get("weight_kg", 0.0)),
		})
	_peer_cargo.clear()
	for pid: int in _session.roster:
		var h := _holds.get(pid, CargoRules.make_hold()) as Dictionary
		_peer_cargo[pid] = {
			"weight_kg": float(h.get("weight_kg", 0.0)),
			"value": int(h.get("total_value", 0)),
			"credits": int(_coop_credits.get(pid, 0)),
		}


func _make_snapshot() -> Dictionary:
	var ws: Array = []
	for w in worms:
		ws.append(CoopRules.pack_worm(w))
	var ps: Array = []
	for pid: int in _scoreboard:
		var sb := _scoreboard[pid] as Dictionary
		ps.append([pid, float(sb["hp"]), bool(sb["dead"]), float(sb["respawn_t"]), int(sb["kills"])])
	var ds: Array = []
	for d in _drops:
		var dp := d.get("pos_xz", Vector2.ZERO) as Vector2
		ds.append([int(d["id"]), dp.x, dp.y, int(d.get("total_value", 0)), float(d.get("weight_kg", 0.0))])
	var hs: Array = []
	for pid: int in _session.roster:
		var c := _peer_cargo.get(pid, {}) as Dictionary
		hs.append([pid, float(c.get("weight_kg", 0.0)), int(c.get("value", 0)), int(c.get("credits", 0))])
	return {"w": ws, "p": ps, "d": ds, "h": hs, "t": [_heat, _heat_tier, _heat_hunter]}


func _host_step_director(
	dt: float,
	hunters: Array[Dictionary],
	anchors: Array[Vector2],
	rock_check: Callable,
	alive_worms: int
) -> void:
	var max_noise := 0.0
	for h in hunters:
		if bool(h.get("alive", true)):
			max_noise = maxf(max_noise, float(h.get("noise_radius", 0.0)))
	var d_res := DirectorRules.step_heat(
		_director,
		max_noise,
		dt,
		_host_kills_delta,
		alive_worms,
		maxi(1, _session.roster.size())
	)
	_director = d_res["state"] as Dictionary
	_host_kills_delta = 0
	_heat = float(d_res.get("heat", 0.0))
	_heat_tier = int(d_res.get("tier", 0))
	_heat_hunter = bool(d_res.get("hunter_active", false))

	var req := String(d_res.get("spawn_request", DirectorRules.SPAWN_NONE))
	if req == DirectorRules.SPAWN_NONE or anchors.is_empty():
		return

	var target_peer := DirectorRules.loudest_hunter_peer(hunters)
	var slot := -1
	for i in worms.size():
		if not bool(worms[i].get("slot_active", false)):
			slot = i
			break
	if slot >= 0:
		var pick := CoopRules.pick_spawn_xz(_rng, anchors, rock_check)
		if bool(pick["ok"]):
			var xz := pick["xz"] as Vector2
			_worm_seq += 1
			var base_w := CoopRules.make_worm(_worm_seq, Vector3(xz.x, _track.sample_height(xz.x, xz.y), xz.y))
			worms[slot] = DirectorRules.apply_director_to_worm(base_w, req, target_peer)
			_visuals[slot].reset()
	else:
		# When all shared slots are busy (e.g. 4-player lobby), escalate an active regular worm in place.
		for i in worms.size():
			var cur := worms[i]
			if bool(cur.get("slot_active", false)) and not _worm_dead(cur) and not bool(cur.get("hunter", false)):
				worms[i] = DirectorRules.apply_director_to_worm(cur, req, target_peer)
				break

	if req == DirectorRules.SPAWN_HUNTER:
		var t_name := _session.player_name(target_peer) if target_peer > 0 else "самый громкий"
		_rpc_event.rpc("ЖАРА %d%%: вышел ОХОТНИК на сигнал %s!" % [roundi(_heat), t_name])
	elif req == DirectorRules.SPAWN_ELITE:
		_rpc_event.rpc("ЖАРА %d%%: обнаружен элитный грабоид!" % roundi(_heat))
	else:
		_rpc_event.rpc("ЖАРА %d%%: стая усиливается!" % roundi(_heat))


static func _worm_dead(w: Dictionary) -> bool:
	return bool(w.get("dead", false)) or float(w.get("hp", 0.0)) <= 0.0


func _rock_blocked(x: float, z: float) -> bool:
	return WorldRules.is_rock_blocked_for_worm(x, z)


# ---------------------------------------------------------------- shared view


func _apply_local_life(entry: Dictionary) -> void:
	if entry.is_empty():
		return
	var was_dead := _local_dead
	_local_hp = float(entry.get("hp", CoopRules.PLAYER_MAX_HP))
	_local_dead = bool(entry.get("dead", false))
	_local_respawn_t = float(entry.get("respawn_t", 0.0))
	if was_dead and not _local_dead:
		_respawn_pending = true


func _sync_visuals(dt: float, local_pos: Vector3) -> void:
	for i in _visuals.size():
		var vis := _visuals[i]
		var w := worms[i] if i < worms.size() else {}
		if not bool(w.get("slot_active", false)):
			vis.visible = false
			continue
		vis.visible = true
		var w_pos := w.get("pos", Vector3.ZERO) as Vector3
		var face_to := w.get("target_pos", local_pos) as Vector3
		vis.update(w, dt, face_to - w_pos)
		w["just_attacked"] = false


func _nearest_worm_xz(pos_xz: Vector2) -> Dictionary:
	var best := INF
	var best_xz := Vector2.ZERO
	for w in worms:
		if _worm_dead(w):
			continue
		var wp := w.get("pos", Vector3.ZERO) as Vector3
		var d := pos_xz.distance_to(Vector2(wp.x, wp.z))
		if d < best:
			best = d
			best_xz = Vector2(wp.x, wp.z)
	return {"has": best < INF, "xz": best_xz}


func _mate_markers(my_id: int) -> Array:
	var out: Array = []
	for pid: int in _remotes:
		if pid == my_id:
			continue
		var r := _remotes[pid] as Dictionary
		var rig := r["rig"] as BuggyRig
		var p := rig.global_position
		out.append({
			"id": str(pid),
			"name": _session.player_name(pid),
			"world_xz": Vector2(p.x, p.z),
			"dead": bool((_scoreboard.get(pid, {}) as Dictionary).get("dead", false)),
		})
	return out


func _clear_worms() -> void:
	worms.clear()
	for i in CoopRules.MAX_WORM_SLOTS:
		worms.append(CoopRules.empty_slot())


func _post_notice(text: String) -> void:
	_notice = text
	_notice_t = NOTICE_SEC


# ---------------------------------------------------------------- remote buggies


func _ensure_remote(peer_id: int) -> Dictionary:
	if _remotes.has(peer_id):
		return _remotes[peer_id] as Dictionary
	var rig := _rig_factory.call() as BuggyRig
	rig.name = "RemoteBuggy_%d" % peer_id
	add_child(rig)
	rig.visible = false
	var label := Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.fixed_size = true
	label.pixel_size = 0.0011
	label.font_size = 28
	label.outline_size = 8
	label.modulate = Color(0.55, 0.95, 0.90)
	label.position = Vector3(0.0, LABEL_HEIGHT, 0.0)
	rig.add_child(label)
	var entry := {
		"rig": rig,
		"label": label,
		"has_pose": false,
		"target": Transform3D.IDENTITY,
		"speed": 0.0,
		"steer": 0.0,
		"turret": Vector2.ZERO,
		"spin": 0.0,
	}
	_remotes[peer_id] = entry
	return entry


func _free_remote(peer_id: int) -> void:
	if not _remotes.has(peer_id):
		return
	var rig := (_remotes[peer_id] as Dictionary)["rig"] as BuggyRig
	rig.queue_free()
	_remotes.erase(peer_id)


func _step_remotes(dt: float) -> void:
	var k := 1.0 - exp(-REMOTE_SMOOTH_RATE * dt)
	for pid: int in _remotes:
		var r := _remotes[pid] as Dictionary
		if not bool(r["has_pose"]):
			continue
		var rig := r["rig"] as BuggyRig
		var target := r["target"] as Transform3D
		var dead := bool((_scoreboard.get(pid, {}) as Dictionary).get("dead", false))
		rig.visible = true
		rig.global_transform = rig.global_transform.interpolate_with(target, k)
		var spd := float(r["speed"])
		var spin := fmod(float(r["spin"]) + spd / maxf(rig.wheel_radius, 0.1) * dt, TAU * 100.0)
		r["spin"] = spin
		for suffix: String in rig.wheel_spin:
			(rig.wheel_spin[suffix] as Node3D).rotation.x = -spin
		var steer_rad := deg_to_rad(float(r["steer"]))
		for suffix: String in rig.wheel_steer:
			(rig.wheel_steer[suffix] as Node3D).rotation.y = steer_rad
		var tr := r["turret"] as Vector2
		if rig.turret_yaw != null:
			rig.turret_yaw.rotation.y = tr.x
		if rig.turret_pitch != null:
			rig.turret_pitch.rotation.x = tr.y
		var sb := _scoreboard.get(pid, {}) as Dictionary
		var label := r["label"] as Label3D
		var hp_txt := "ПОДБИТ" if dead else "%d%%" % roundi(float(sb.get("hp", CoopRules.PLAYER_MAX_HP)))
		label.text = "%s · %s" % [_session.player_name(pid), hp_txt]
		label.modulate = Color(1.0, 0.4, 0.3) if dead else Color(0.55, 0.95, 0.90)


func _send_pose(dt: float, local: Dictionary) -> void:
	_pose_t -= dt
	if _pose_t > 0.0:
		return
	_pose_t = POSE_SEND_INTERVAL
	_rpc_pose.rpc(
		local.get("xform", Transform3D.IDENTITY) as Transform3D,
		float(local.get("speed", 0.0)),
		float(local.get("steer_deg", 0.0)),
		bool(local.get("boosting", false)),
		local.get("turret_rot", Vector2.ZERO) as Vector2
	)


# ---------------------------------------------------------------- signals


func _on_peer_joined(peer_id: int, player_name: String, _slot: int) -> void:
	if not active or peer_id == _session.local_peer_id():
		return
	_ensure_remote(peer_id)
	_post_notice("%s в деле" % player_name)


func _on_peer_left(peer_id: int, player_name: String) -> void:
	if not active:
		return
	_post_notice("%s отключился" % player_name)
	_free_remote(peer_id)
	_poses.erase(peer_id)
	_lives.erase(peer_id)
	_holds.erase(peer_id)
	_coop_credits.erase(peer_id)
	_peer_cargo.erase(peer_id)


func _on_relay_status(text: String, _ok: bool) -> void:
	if active:
		_post_notice(text)


func _on_local_shot(start_pos: Vector3, end_pos: Vector3) -> void:
	if active:
		_rpc_tracer.rpc(start_pos, end_pos)


func _on_local_worm_damaged(worm_id: String, amount: float, killed: bool) -> void:
	if not active:
		return
	if _session.is_host():
		# The host turret already wrote the damage into `worms`; only the kill needs crediting.
		if killed:
			for w in worms:
				if String(w.get("id", "")) == worm_id:
					_host_credit_kill(1, w)
					break
		return
	_rpc_damage_worm.rpc_id(1, worm_id, amount)


# ---------------------------------------------------------------- RPCs


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_pose(xform: Transform3D, speed: float, steer_deg: float, boosting: bool, turret_rot: Vector2) -> void:
	if not active:
		return
	var sender := multiplayer.get_remote_sender_id()
	var r := _ensure_remote(sender)
	if not bool(r["has_pose"]):
		(r["rig"] as BuggyRig).global_transform = xform
	r["has_pose"] = true
	r["target"] = xform
	r["speed"] = speed
	r["steer"] = steer_deg
	r["turret"] = turret_rot
	if _session.is_host():
		_poses[sender] = {"pos": xform.origin, "speed": speed, "boosting": boosting}


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_snapshot(data: Dictionary) -> void:
	if not active:
		return
	var ws := data.get("w", []) as Array
	for i in mini(ws.size(), worms.size()):
		var nw := CoopRules.unpack_worm(ws[i] as Array)
		var wid := String(nw.get("id", ""))
		if wid != String(worms[i].get("id", "")):
			_visuals[i].reset()
		var seq := int(nw.get("attack_seq", 0))
		nw["just_attacked"] = not wid.is_empty() and seq > int(_seen_attack_seq.get(wid, seq))
		_seen_attack_seq[wid] = seq
		worms[i] = nw
	_scoreboard.clear()
	for row: Array in data.get("p", []) as Array:
		if row.size() >= 5:
			_scoreboard[int(row[0])] = {"hp": float(row[1]), "dead": bool(row[2]), "respawn_t": float(row[3]), "kills": int(row[4])}
	_replicated_drops.clear()
	for d_row: Array in data.get("d", []) as Array:
		if d_row.size() >= 5:
			_replicated_drops.append({
				"id": int(d_row[0]),
				"pos_xz": Vector2(float(d_row[1]), float(d_row[2])),
				"value": int(d_row[3]),
				"weight_kg": float(d_row[4]),
			})
	_peer_cargo.clear()
	for h_row: Array in data.get("h", []) as Array:
		if h_row.size() >= 4:
			_peer_cargo[int(h_row[0])] = {
				"weight_kg": float(h_row[1]),
				"value": int(h_row[2]),
				"credits": int(h_row[3]),
			}
	var t_row := data.get("t", []) as Array
	if t_row.size() >= 3:
		_heat = float(t_row[0])
		_heat_tier = int(t_row[1])
		_heat_hunter = bool(t_row[2])
	_apply_local_life(_scoreboard.get(_session.local_peer_id(), {}) as Dictionary)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_damage_worm(worm_id: String, amount: float) -> void:
	if not active or not _session.is_host():
		return
	_host_damage_worm(worm_id, amount, multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_tracer(start_pos: Vector3, end_pos: Vector3) -> void:
	if active:
		_turret.spawn_remote_tracer(start_pos, end_pos)


@rpc("authority", "call_local", "reliable")
func _rpc_event(text: String) -> void:
	if active:
		_post_notice(text)


func _clear_drop_nodes() -> void:
	for did in _drop_nodes.keys():
		var node := _drop_nodes[did] as Node3D
		if node != null and is_instance_valid(node):
			remove_child(node)
			node.queue_free()
	_drop_nodes.clear()


func _sync_drop_visuals(dt: float) -> void:
	var seen: Dictionary = {}
	for d in _replicated_drops:
		var did := int(d["id"])
		seen[did] = true
		var node := _drop_nodes.get(did, null) as Node3D
		if node == null:
			node = _make_coop_drop_node(did, d.get("pos_xz", Vector2.ZERO) as Vector2)
			_drop_nodes[did] = node
		var orb := node.get_node_or_null("BeaconOrb") as Node3D
		if orb != null:
			orb.rotation.y += dt * 1.6
	for did in _drop_nodes.keys():
		if not seen.has(did):
			var node := _drop_nodes[did] as Node3D
			if node != null and is_instance_valid(node):
				remove_child(node)
				node.queue_free()
			_drop_nodes.erase(did)


func _make_coop_drop_node(drop_id: int, pos_xz: Vector2) -> Node3D:
	var py := _track.sample_height(pos_xz.x, pos_xz.y) if _track != null else 0.0
	var root := Node3D.new()
	root.name = "CoopDrop_%d" % drop_id
	root.position = Vector3(pos_xz.x, py, pos_xz.y)
	add_child(root)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.84, 0.56, 0.16)
	mat.metallic = 0.25
	mat.roughness = 0.55
	var bmesh := BoxMesh.new()
	bmesh.size = Vector3(1.2, 0.74, 0.9)
	var box := MeshInstance3D.new()
	box.mesh = bmesh
	box.material_override = mat
	box.position = Vector3(0.0, 0.42, 0.0)
	root.add_child(box)

	var orb_mat := StandardMaterial3D.new()
	orb_mat.albedo_color = Color(1.0, 0.80, 0.22)
	orb_mat.emission_enabled = true
	orb_mat.emission = Color(1.0, 0.80, 0.22)
	orb_mat.emission_energy_multiplier = 2.6
	orb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var omesh := BoxMesh.new()
	omesh.size = Vector3(0.36, 0.36, 0.36)
	var orb := MeshInstance3D.new()
	orb.name = "BeaconOrb"
	orb.mesh = omesh
	orb.material_override = orb_mat
	orb.position = Vector3(0.0, 1.32, 0.0)
	orb.rotation = Vector3(0.5, 0.6, 0.0)
	root.add_child(orb)
	return root
