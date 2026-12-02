class_name BombRules
extends RefCounted
## Pure bomb placement, fuse countdown, and blast damage rules.

const PLACE_SEC := 2.5
const FUSE_SEC := 10.0
const BLAST_RADIUS := 35.0
const BLAST_DAMAGE := 50.0
const ZONE_RADIUS := 6.0
const SAFE_SPEED := 1.0
const TIMER_EPS := 0.0001

const STATE_IDLE := "idle"
const STATE_PLACING := "placing"
const STATE_ARMED := "armed"
const STATE_EXPLODED := "exploded"

const STATUS_PLACING := "placing"
const STATUS_ARMED := "armed"
const STATUS_CANCELLED := "cancelled"


static func make_bomb() -> Dictionary:
	return {
		"state": STATE_IDLE,
		"place_t": 0.0,
		"fuse_t": 0.0,
	}


static func start_place(
	bomb: Dictionary,
	player_pos: Vector3,
	zone_center: Vector3,
	player_speed: float = 0.0
) -> bool:
	var state := String(bomb.get("state", STATE_IDLE))
	if state != STATE_IDLE:
		return false
	if absf(player_speed) > SAFE_SPEED:
		return false
	if _xz_distance(player_pos, zone_center) > ZONE_RADIUS:
		return false

	bomb["state"] = STATE_PLACING
	bomb["place_t"] = 0.0
	bomb["fuse_t"] = 0.0
	bomb["_last_pos"] = player_pos
	return true


static func cancel_place(bomb: Dictionary) -> void:
	bomb["state"] = STATE_IDLE
	bomb["place_t"] = 0.0
	bomb["fuse_t"] = 0.0
	bomb.erase("_last_pos")


static func step_place(
	bomb: Dictionary,
	player_pos: Vector3,
	zone_center: Vector3,
	delta: float,
	player_speed: float = -1.0
) -> Dictionary:
	var state := String(bomb.get("state", STATE_IDLE))
	if state == STATE_ARMED:
		return {"status": STATUS_ARMED, "progress": 1.0}
	if state != STATE_PLACING:
		return {"status": STATUS_CANCELLED, "progress": 0.0}

	var step_dt := maxf(delta, 0.0)
	var in_zone := _xz_distance(player_pos, zone_center) <= ZONE_RADIUS
	var speed := absf(player_speed) if player_speed >= 0.0 else _estimate_speed(bomb, player_pos, step_dt)
	if not in_zone or speed > SAFE_SPEED:
		cancel_place(bomb)
		return {"status": STATUS_CANCELLED, "progress": 0.0}

	var place_t := float(bomb.get("place_t", 0.0)) + step_dt
	if place_t >= PLACE_SEC - TIMER_EPS:
		bomb["state"] = STATE_ARMED
		bomb["place_t"] = PLACE_SEC
		bomb["fuse_t"] = 0.0
		bomb.erase("_last_pos")
		return {"status": STATUS_ARMED, "progress": 1.0}

	bomb["state"] = STATE_PLACING
	bomb["place_t"] = place_t
	bomb["_last_pos"] = player_pos
	return {
		"status": STATUS_PLACING,
		"progress": clampf(place_t / PLACE_SEC, 0.0, 1.0),
	}


static func step_fuse(bomb: Dictionary, delta: float) -> Dictionary:
	var state := String(bomb.get("state", STATE_IDLE))
	if state != STATE_ARMED:
		return {"remaining": 0.0, "exploded": false}

	var step_dt := maxf(delta, 0.0)
	var fuse_t := float(bomb.get("fuse_t", 0.0)) + step_dt
	if fuse_t >= FUSE_SEC - TIMER_EPS:
		bomb["state"] = STATE_EXPLODED
		bomb["fuse_t"] = FUSE_SEC
		return {"remaining": 0.0, "exploded": true}

	bomb["fuse_t"] = fuse_t
	return {
		"remaining": maxf(0.0, FUSE_SEC - fuse_t),
		"exploded": false,
	}


static func blast_damage(player_pos: Vector3, bomb_pos: Vector3) -> float:
	if player_pos.distance_to(bomb_pos) <= BLAST_RADIUS:
		return BLAST_DAMAGE
	return 0.0


static func _estimate_speed(bomb: Dictionary, player_pos: Vector3, step_dt: float) -> float:
	if step_dt <= 0.0 or not bomb.has("_last_pos"):
		return 0.0
	var prev_val: Variant = bomb.get("_last_pos", player_pos)
	if not (prev_val is Vector3):
		return 0.0
	return _xz_distance(prev_val as Vector3, player_pos) / step_dt


static func _xz_distance(a: Vector3, b: Vector3) -> float:
	var dx := b.x - a.x
	var dz := b.z - a.z
	return sqrt(dx * dx + dz * dz)
