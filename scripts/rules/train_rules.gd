class_name TrainRules
extends RefCounted
## Pure simulation rules for the armored land-train: car chain, coupling detachment, and stealth detection.

const CAR_COUNT := 5
const CAR_SPACING := 14.5
const BASE_TRAIN_SPEED := 10.0
const DETACHED_DECEL := 4.8


class CarState extends RefCounted:
	var index := 0
	var is_locomotive := false
	var dist := 0.0
	var speed := BASE_TRAIN_SPEED
	var detached := false
	var derail_offset := 0.0
	var derail_target := 0.0
	var coupling_hp := 70.0
	var searchlight_hp := 45.0
	var turret_hp := 75.0
	var core_hp := 260.0
	var fire_cooldown := 0.0


var cars: Array[CarState] = []


func reset(start_dist: float = 95.0, track_len: float = 500.0) -> void:
	cars.clear()
	for i in CAR_COUNT:
		var c := CarState.new()
		c.index = i
		c.is_locomotive = (i == 0)
		c.dist = fposmod(start_dist - float(i) * CAR_SPACING, track_len)
		c.speed = BASE_TRAIN_SPEED
		c.detached = false
		c.coupling_hp = 0.0 if i == 0 else 70.0
		c.searchlight_hp = 45.0
		c.turret_hp = 85.0 if i == 0 else 70.0
		c.core_hp = 260.0 if i == 0 else 0.0
		c.fire_cooldown = 0.4 + float(i) * 0.35
		cars.append(c)


func step(dt: float, track_len: float) -> void:
	if cars.is_empty() or track_len <= 1.0:
		return

	var loco := cars[0]
	if loco.core_hp <= 0.0:
		loco.speed = move_toward(loco.speed, 0.0, DETACHED_DECEL * dt)
	else:
		# Train slows slightly as cars are detached or turrets fall, keeping tension dynamic.
		var attached := get_attached_car_count()
		var target_spd := BASE_TRAIN_SPEED - float(CAR_COUNT - 1 - attached) * 0.4
		loco.speed = move_toward(loco.speed, target_spd, 3.0 * dt)

	loco.dist = fposmod(loco.dist + loco.speed * dt, track_len)

	var chain_broken := false
	for i in range(1, cars.size()):
		var c := cars[i]
		if c.coupling_hp <= 0.0 or chain_broken:
			chain_broken = true
			if not c.detached:
				c.detached = true
				c.derail_target = (1.0 if (i % 2 == 0) else -1.0) * 6.8
			c.speed = move_toward(c.speed, 0.0, DETACHED_DECEL * dt)
			c.dist = fposmod(c.dist + c.speed * dt, track_len)
			c.derail_offset = move_toward(c.derail_offset, c.derail_target, 3.2 * dt)
		else:
			c.speed = loco.speed
			c.dist = fposmod(loco.dist - float(i) * CAR_SPACING, track_len)


func damage_node(car_index: int, kind: String, amount: float) -> bool:
	if car_index < 0 or car_index >= cars.size():
		return false
	var c := cars[car_index]
	var destroyed_now := false
	match kind:
		"coupling":
			if c.coupling_hp > 0.0:
				c.coupling_hp = maxf(0.0, c.coupling_hp - amount)
				destroyed_now = (c.coupling_hp <= 0.0)
		"searchlight":
			if c.searchlight_hp > 0.0:
				c.searchlight_hp = maxf(0.0, c.searchlight_hp - amount)
				destroyed_now = (c.searchlight_hp <= 0.0)
		"turret":
			if c.turret_hp > 0.0:
				c.turret_hp = maxf(0.0, c.turret_hp - amount)
				destroyed_now = (c.turret_hp <= 0.0)
		"engine_core":
			if c.core_hp > 0.0:
				c.core_hp = maxf(0.0, c.core_hp - amount)
				destroyed_now = (c.core_hp <= 0.0)
	return destroyed_now


func get_attached_car_count() -> int:
	var count := 0
	for i in range(1, cars.size()):
		if not cars[i].detached and cars[i].coupling_hp > 0.0:
			count += 1
		else:
			break
	return count


func is_train_destroyed() -> bool:
	return not cars.is_empty() and cars[0].core_hp <= 0.0


static func compute_visibility(
	player_pos: Vector3,
	player_speed: float,
	headlights_on: bool,
	los_clear: bool,
	car_pos: Vector3,
	car_forward: Vector3,
	searchlight_alive: bool
) -> float:
	if not los_clear:
		return 0.0

	var to_player := player_pos - car_pos
	var dist := to_player.length()
	var dir := to_player / maxf(dist, 0.001)
	var side_dot := absf(car_forward.normalized().dot(dir))
	# Searchlights sweep laterally & diagonally off the train flanks.
	var in_beam := side_dot < 0.78

	var max_range := 76.0 if searchlight_alive else 26.0
	if searchlight_alive and in_beam:
		max_range += 16.0
	if headlights_on:
		max_range += 24.0
	var speed_factor := clampf(absf(player_speed) / 18.0, 0.0, 1.0)
	max_range += speed_factor * 14.0

	if dist >= max_range:
		return 0.0

	var base := 1.0 - (dist / max_range)
	var mult := 1.0
	if not headlights_on and absf(player_speed) < 6.0:
		mult *= 0.6
	if headlights_on:
		mult *= 1.35
	return clampf(base * mult, 0.0, 1.0)
