class_name CoopRules
extends RefCounted
## Pure rules for networked co-op free hunt: worm target choice among several buggies, bite splash,
## spawn placement, respawn timers, address parsing and compact worm snapshots.

const MODE_NET_HUNT := "net_hunt"
const PROTOCOL_VERSION := 1
const DEFAULT_PORT := 24680
const MAX_PLAYERS := 4
const MAX_WORM_SLOTS := 6
const RESPAWN_SEC := 6.0
const WORM_CORPSE_SEC := 5.0
const SPAWN_MIN_R := 42.0
const SPAWN_MAX_R := 70.0
const SPAWN_BOUNDARY := 160.0
const SPAWN_TRIES := 16
const SPAWN_SLOT_SPACING := 5.0
const NAME_MAX_LEN := 16
const PLAYER_MAX_HP := 100.0

const STICKY_PHASES: Array[String] = [
	WormRules.PHASE_ATTACK,
	WormRules.PHASE_VULNERABLE,
	WormRules.PHASE_RETREAT,
]

## Phase names travel as indices to keep each snapshot inside one UDP packet.
const PHASES: Array[String] = [
	WormRules.PHASE_DORMANT,
	WormRules.PHASE_APPROACH,
	WormRules.PHASE_ATTACK,
	WormRules.PHASE_VULNERABLE,
	WormRules.PHASE_RETREAT,
]
const ATTACK_KINDS: Array[String] = ["bite", "acid_spit"]


## Worms keep 2 + one per hunter, capped by the shared visual pool.
static func desired_worm_count(player_count: int) -> int:
	return clampi(2 + player_count, 3, MAX_WORM_SLOTS)


## Picks which hunter a worm listens to. `players` entries: {peer, pos, noise_radius, alive}.
## Mid-strike worms stay on their victim; otherwise the loudest signal (noise minus distance) wins,
## then the previous target, then the nearest live hunter. Returns -1 when nobody is alive.
static func select_target(worm: Dictionary, players: Array) -> int:
	var prev_peer := int(worm.get("target_peer", 0))
	var prev_idx := _index_of_alive_peer(players, prev_peer)
	var phase := String(worm.get("phase", WormRules.PHASE_DORMANT))
	if prev_idx >= 0 and STICKY_PHASES.has(phase):
		return prev_idx

	var is_hunter := bool(worm.get("hunter", false))
	var worm_pos := worm.get("pos", Vector3.ZERO) as Vector3
	var best_idx := -1
	var best_score := -1.0
	var loudest_idx := -1
	var loudest_noise := -1.0
	var nearest_idx := -1
	var nearest_d := INF
	for i in players.size():
		var p := players[i] as Dictionary
		if not bool(p.get("alive", true)):
			continue
		var d := _xz_distance(worm_pos, p.get("pos", Vector3.ZERO) as Vector3)
		var noise := float(p.get("noise_radius", 0.0))
		if noise > loudest_noise:
			loudest_noise = noise
			loudest_idx = i
		if d <= noise and noise - d > best_score:
			best_score = noise - d
			best_idx = i
		if d < nearest_d:
			nearest_d = d
			nearest_idx = i
	if is_hunter and loudest_idx >= 0:
		return loudest_idx
	if best_idx >= 0:
		return best_idx
	if prev_idx >= 0:
		return prev_idx
	return nearest_idx


## Everyone loud enough inside the strike radius gets bitten, not only the hunter the worm chased.
static func bite_victims(worm_pos: Vector3, players: Array) -> Array[int]:
	var out: Array[int] = []
	for i in players.size():
		var p := players[i] as Dictionary
		if not bool(p.get("alive", true)):
			continue
		var d := _xz_distance(worm_pos, p.get("pos", Vector3.ZERO) as Vector3)
		if d <= WormRules.ATTACK_RADIUS and d <= float(p.get("noise_radius", 0.0)):
			out.append(i)
	return out


## Finds a sand spawn point near a random hunter but outside everyone's comfort radius.
static func pick_spawn_xz(
	rng: RandomNumberGenerator,
	anchors: Array[Vector2],
	rock_check: Callable = Callable()
) -> Dictionary:
	if anchors.is_empty():
		return {"ok": false, "xz": Vector2.ZERO}
	for _try in SPAWN_TRIES:
		var anchor := anchors[rng.randi_range(0, anchors.size() - 1)]
		var ang := rng.randf_range(-PI, PI)
		var r := rng.randf_range(SPAWN_MIN_R, SPAWN_MAX_R)
		var xz := anchor + Vector2(cos(ang), sin(ang)) * r
		if absf(xz.x) > SPAWN_BOUNDARY or absf(xz.y) > SPAWN_BOUNDARY:
			continue
		if rock_check.is_valid() and bool(rock_check.call(xz.x, xz.y)):
			continue
		var too_close := false
		for a in anchors:
			if a.distance_to(xz) < SPAWN_MIN_R:
				too_close = true
				break
		if not too_close:
			return {"ok": true, "xz": xz}
	return {"ok": false, "xz": Vector2.ZERO}


## Garage spawn spot for a lobby slot (0 = host = the single-player spot). Extra buggies line up
## eastwards, away from the garage building, so neither they nor their chase cameras sit inside it.
static func spawn_point_for_slot(slot: int) -> Dictionary:
	var s := clampi(slot, 0, MAX_PLAYERS - 1)
	var xz := WorldRules.GARAGE_REPAIR_XZ + Vector2(float(s) * SPAWN_SLOT_SPACING, 0.0)
	return {"xz": xz, "yaw": -0.35}


## First free lobby slot, or -1 when the lobby is full.
static func free_slot(taken: Array) -> int:
	for s in MAX_PLAYERS:
		if not taken.has(s):
			return s
	return -1


## Applies damage to a hunter's life state {hp, dead, respawn_t}; reports whether this hit killed.
static func damage_player(life: Dictionary, amount: float) -> Dictionary:
	var out := life.duplicate()
	out["just_died"] = false
	if bool(out.get("dead", false)) or amount <= 0.0:
		return out
	var hp := maxf(0.0, float(out.get("hp", PLAYER_MAX_HP)) - amount)
	out["hp"] = hp
	if hp <= 0.0:
		out["dead"] = true
		out["respawn_t"] = RESPAWN_SEC
		out["just_died"] = true
	return out


## Counts down a dead hunter's respawn timer; revives with full armour when it expires.
static func step_player_life(life: Dictionary, dt: float) -> Dictionary:
	var out := life.duplicate()
	out["just_respawned"] = false
	if not bool(out.get("dead", false)):
		return out
	var t := float(out.get("respawn_t", RESPAWN_SEC)) - maxf(dt, 0.0)
	if t > 0.0:
		out["respawn_t"] = t
		return out
	out["dead"] = false
	out["respawn_t"] = 0.0
	out["hp"] = PLAYER_MAX_HP
	out["just_respawned"] = true
	return out


static func make_player_life() -> Dictionary:
	return {"hp": PLAYER_MAX_HP, "dead": false, "respawn_t": 0.0}


static func make_worm(seq: int, pos: Vector3) -> Dictionary:
	return {
		"id": worm_id(seq),
		"seq": seq,
		"label": "Грабоид №%d" % seq,
		"variant": WormRules.VARIANT_NORMAL,
		"pos": pos,
		"phase": WormRules.PHASE_DORMANT,
		"hp": WormRules.WORM_HP,
		"max_hp": WormRules.WORM_HP,
		"dead": false,
		"just_attacked": false,
		"slot_active": true,
		"attack_seq": 0,
	}


static func empty_slot() -> Dictionary:
	return {"id": "", "dead": true, "hp": 0.0, "slot_active": false, "phase": WormRules.PHASE_DORMANT}


static func worm_id(seq: int) -> String:
	return "net_w%d" % seq


## Packs what clients need to draw, radar and shoot a worm into a small positional array.
## Inactive slots pack to an empty array.
static func pack_worm(worm: Dictionary) -> Array:
	if not bool(worm.get("slot_active", false)):
		return []
	var tier_code := 2 if bool(worm.get("hunter", false)) else (1 if bool(worm.get("elite", false)) else 0)
	return [
		int(worm.get("seq", 0)),
		worm.get("pos", Vector3.ZERO) as Vector3,
		maxi(PHASES.find(String(worm.get("phase", WormRules.PHASE_DORMANT))), 0),
		float(worm.get("phase_timer", 0.0)),
		float(worm.get("hp", WormRules.WORM_HP)),
		bool(worm.get("dead", false)),
		worm.get("target_pos", worm.get("pos", Vector3.ZERO)) as Vector3,
		int(worm.get("target_peer", 0)),
		int(worm.get("attack_seq", 0)),
		maxi(ATTACK_KINDS.find(String(worm.get("attack_kind", "bite"))), 0),
		tier_code,
	]


static func unpack_worm(packed: Array) -> Dictionary:
	if packed.size() < 10:
		return empty_slot()
	var w := make_worm(int(packed[0]), packed[1] as Vector3)
	w["phase"] = PHASES[clampi(int(packed[2]), 0, PHASES.size() - 1)]
	w["phase_timer"] = float(packed[3])
	w["hp"] = float(packed[4])
	w["dead"] = bool(packed[5])
	w["target_pos"] = packed[6] as Vector3
	w["target_peer"] = int(packed[7])
	w["attack_seq"] = int(packed[8])
	w["attack_kind"] = ATTACK_KINDS[clampi(int(packed[9]), 0, ATTACK_KINDS.size() - 1)]
	var t_code := int(packed[10]) if packed.size() >= 11 else 0
	if t_code >= 2:
		w["hunter"] = true
		w["elite"] = true
		w["label"] = "Охотник сектора"
	elif t_code == 1:
		w["elite"] = true
		w["label"] = "Элитный грабоид"
	return w


## Parses "host", "host:port" or "[ipv6]:port". Empty host means localhost.
static func parse_address(text: String) -> Dictionary:
	var s := text.strip_edges()
	var host := s
	var port := DEFAULT_PORT
	if s.begins_with("["):
		var close := s.find("]")
		if close < 0:
			return {"ok": false, "host": "", "port": DEFAULT_PORT}
		host = s.substr(1, close - 1)
		var rest := s.substr(close + 1)
		if rest.begins_with(":"):
			port = _parse_port(rest.substr(1))
	elif s.count(":") == 1:
		var parts := s.split(":")
		host = parts[0]
		port = _parse_port(parts[1])
	if host.is_empty():
		host = "127.0.0.1"
	return {"ok": port > 0, "host": host, "port": port}


static func sanitize_name(raw: String, fallback: String) -> String:
	var s := raw.strip_edges().replace("\n", " ")
	if s.is_empty():
		return fallback
	return s.substr(0, NAME_MAX_LEN)


static func _parse_port(text: String) -> int:
	var t := text.strip_edges()
	if not t.is_valid_int():
		return -1
	var p := t.to_int()
	return p if p >= 1 and p <= 65535 else -1


static func _index_of_alive_peer(players: Array, peer: int) -> int:
	if peer == 0:
		return -1
	for i in players.size():
		var p := players[i] as Dictionary
		if int(p.get("peer", 0)) == peer and bool(p.get("alive", true)):
			return i
	return -1


static func _xz_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
