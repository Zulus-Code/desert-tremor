class_name ContractRules
extends RefCounted
## Pure deterministic contract generator, archetype×zone matrix, and modifier rule resolution.

const BOARD_SIZE := 3
const ZONE_TRIGGER_RADIUS := 44.0
const RECON_SCAN_RADIUS := 10.5
const RECON_SCAN_SEC := 6.0
const DEFENSE_HOLD_SEC := 22.0

const ARCH_CLEAR := "clear"
const ARCH_BOMB := "bomb"
const ARCH_DEFENSE := "defense"
const ARCH_RECON := "recon"
const ARCH_NEST := "nest"
const ARCH_ELITE := "elite"

const MOD_NIGHT := "night"
const MOD_STORM := "storm"
const MOD_JAMMER := "jammer"
const MOD_SWARM := "swarm"
const MOD_QUIET := "quiet"

const DIFF_GREEN := "green"
const DIFF_YELLOW := "yellow"
const DIFF_RED := "red"


static func get_archetypes() -> Array[String]:
	return [ARCH_CLEAR, ARCH_BOMB, ARCH_DEFENSE, ARCH_RECON, ARCH_NEST, ARCH_ELITE]


static func get_modifiers() -> Array[String]:
	return [MOD_NIGHT, MOD_STORM, MOD_JAMMER, MOD_SWARM, MOD_QUIET]


static func get_difficulties() -> Array[String]:
	return [DIFF_GREEN, DIFF_YELLOW, DIFF_RED]


static func get_contract_zones() -> Array[Dictionary]:
	var zones: Array[Dictionary] = []
	for nz: Dictionary in WorldRules.get_named_zones():
		if String(nz.get("id", "")) == "town":
			continue
		zones.append(nz.duplicate(true))
	return zones


static func get_compatible_zones(archetype: String) -> Array[String]:
	match archetype:
		ARCH_CLEAR:
			return ["ranch", "canyon", "mine", "salt_flats", "nests"]
		ARCH_BOMB:
			return ["ranch", "canyon", "mine", "nests"]
		ARCH_DEFENSE:
			return ["ranch", "salt_flats", "canyon", "mine"]
		ARCH_RECON:
			return ["ranch", "salt_flats", "canyon", "mine", "nests"]
		ARCH_NEST:
			return ["canyon", "mine", "nests", "ranch"]
		ARCH_ELITE:
			return ["ranch", "salt_flats", "canyon", "mine", "nests"]
	return ["ranch"]


static func is_valid_combo(archetype: String, zone_id: String) -> bool:
	return archetype in get_archetypes() and zone_id in get_compatible_zones(archetype)


static func archetype_title(archetype: String) -> String:
	match archetype:
		ARCH_CLEAR:
			return "Зачистка сектора"
		ARCH_BOMB:
			return "Подрыв ходов"
		ARCH_DEFENSE:
			return "Оборона точки"
		ARCH_RECON:
			return "Тихая разведка"
		ARCH_NEST:
			return "Уничтожение гнезда"
		ARCH_ELITE:
			return "Охота на элиту"
	return "Контракт"


static func modifier_title(mod_id: String) -> String:
	match mod_id:
		MOD_NIGHT:
			return "Ночь"
		MOD_STORM:
			return "Буря"
		MOD_JAMMER:
			return "Глушилка"
		MOD_SWARM:
			return "Стая"
		MOD_QUIET:
			return "Тихий"
	return mod_id


static func difficulty_title(difficulty: String) -> String:
	match difficulty:
		DIFF_GREEN:
			return "Зелёный"
		DIFF_YELLOW:
			return "Жёлтый"
		DIFF_RED:
			return "Красный"
	return "Зелёный"


static func baseline_rules(archetype: String, difficulty: String) -> Dictionary:
	var tier := _difficulty_tier(difficulty)
	var base_worms := 3
	var spitter := 0.25
	var elite := 0
	var hp_mult := 1.0 + 0.22 * float(tier - 1)
	var noise_limit := 0.0
	match archetype:
		ARCH_CLEAR:
			base_worms = 3
			spitter = 0.25
		ARCH_BOMB:
			base_worms = 3
			spitter = 0.35
		ARCH_DEFENSE:
			base_worms = 4
			spitter = 0.25
		ARCH_RECON:
			base_worms = 2
			spitter = 0.20
			noise_limit = 34.0 - 3.0 * float(tier - 1)
		ARCH_NEST:
			base_worms = 4
			spitter = 0.35
		ARCH_ELITE:
			base_worms = 2
			spitter = 0.50
			elite = 2 if tier >= 3 else 1
			hp_mult *= 1.35

	return {
		"worm_count": base_worms + (tier - 1),
		"worm_hp_mult": hp_mult,
		"worm_speed_mult": 1.0 + 0.09 * float(tier - 1),
		"spitter_share": clampf(spitter + 0.10 * float(tier - 1), 0.0, 0.85),
		"radar_range_m": 60.0,
		"jam_level": 0.0,
		"noise_mult": 1.0,
		"noise_limit_m": noise_limit,
		"visibility_m": 950.0,
		"storm_drag_mult": 1.0,
		"night_ambient_scale": 1.0,
		"elite_count": elite,
		"heat_gain_mult": (0.85 + 0.20 * float(tier - 1)) * (1.15 if archetype == ARCH_ELITE else 1.0),
		"heat_cool_mult": clampf(1.15 - 0.15 * float(tier - 1), 0.70, 1.25),
		"director_max_extra": 1 + tier,
	}


static func apply_modifiers(base_rules: Dictionary, modifiers: Array[String], difficulty: String) -> Dictionary:
	var r := base_rules.duplicate(true)
	var tier := _difficulty_tier(difficulty)
	for mod_id in modifiers:
		match mod_id:
			MOD_NIGHT:
				r["night_ambient_scale"] = float(r["night_ambient_scale"]) * 0.38
				r["visibility_m"] = minf(float(r["visibility_m"]), 280.0)
				r["radar_range_m"] = float(r["radar_range_m"]) * 1.15
			MOD_STORM:
				r["visibility_m"] = minf(float(r["visibility_m"]), 280.0) * 0.5
				r["radar_range_m"] = float(r["radar_range_m"]) * 0.65
				r["storm_drag_mult"] = float(r["storm_drag_mult"]) * 0.90
				r["noise_mult"] = float(r["noise_mult"]) * 0.85
				r["heat_cool_mult"] = float(r.get("heat_cool_mult", 1.0)) * 1.15
			MOD_JAMMER:
				r["jam_level"] = clampf(float(r["jam_level"]) + 0.65, 0.0, 1.0)
				r["radar_range_m"] = float(r["radar_range_m"]) * 0.72
			MOD_SWARM:
				var wc := int(r["worm_count"])
				r["worm_count"] = maxi(wc + 2, roundi(float(wc) * 1.5))
				r["worm_speed_mult"] = float(r["worm_speed_mult"]) * 1.12
				r["worm_hp_mult"] = float(r["worm_hp_mult"]) * 0.90
				r["heat_gain_mult"] = float(r.get("heat_gain_mult", 1.0)) * 1.20
				r["director_max_extra"] = int(r.get("director_max_extra", 2)) + 1
			MOD_QUIET:
				var cap := 26.0 - 4.0 * float(tier - 1)
				var prev := float(r["noise_limit_m"])
				r["noise_limit_m"] = minf(prev, cap) if prev > 0.0 else cap
				r["noise_mult"] = float(r["noise_mult"]) * 1.30
				r["heat_gain_mult"] = float(r.get("heat_gain_mult", 1.0)) * 1.25
	return r


static func compute_reward(
	archetype: String,
	distance_m: float,
	modifiers: Array[String],
	difficulty: String
) -> int:
	var arch_base := _archetype_base_reward(archetype)
	var dist_bonus := clampf(distance_m / 1000.0, 0.2, 1.5) * 15.0
	var mod_mult := 1.0
	for mod_id in modifiers:
		mod_mult += _modifier_reward_bonus(mod_id)
	var diff_mult := _difficulty_reward_mult(difficulty)
	var raw := (arch_base + dist_bonus) * mod_mult * diff_mult
	return maxi(50, roundi(raw / 5.0) * 5)


static func build_contract(
	seed_value: int,
	slot: int,
	archetype: String,
	zone: Dictionary,
	modifiers: Array[String],
	difficulty: String
) -> Dictionary:
	var zone_id := String(zone.get("id", "ranch"))
	var center := zone.get("center", WorldRules.ZONE_RANCH_XZ) as Vector2
	var dist_m := center.distance_to(WorldRules.GARAGE_REPAIR_XZ)
	var base := baseline_rules(archetype, difficulty)
	var rules := apply_modifiers(base, modifiers, difficulty)
	var mod_names: Array[String] = []
	for mod_id in modifiers:
		mod_names.append(modifier_title(mod_id))
	var reward := compute_reward(archetype, dist_m, modifiers, difficulty)

	return {
		"id": "c_%d_%d_%s_%s" % [seed_value, slot, archetype, zone_id],
		"seed": seed_value,
		"slot": slot,
		"archetype": archetype,
		"archetype_title": archetype_title(archetype),
		"zone_id": zone_id,
		"zone_title": String(zone.get("title", zone_id)),
		"zone_short": String(zone.get("short", zone_id)),
		"center_xz": center,
		"surface": String(zone.get("surface", "sand")),
		"distance_m": roundi(dist_m),
		"difficulty": difficulty,
		"difficulty_title": difficulty_title(difficulty),
		"modifiers": modifiers.duplicate(),
		"modifier_titles": mod_names,
		"reward": reward,
		"objective_hint": _objective_hint(archetype, zone, rules),
		"rules": rules,
		"site_params": _site_params(archetype, center),
	}


static func generate_board(seed_value: int) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = _mix_seed(seed_value)
	rng.randi()
	rng.randi()

	var zones := get_contract_zones()
	var zone_by_id: Dictionary = {}
	for z in zones:
		zone_by_id[String(z["id"])] = z

	var archetypes := get_archetypes()
	_shuffle_strings(archetypes, rng)
	var difficulties := get_difficulties()
	var all_mods := get_modifiers()

	var used_zones: Array[String] = []
	var used_pairs: Dictionary = {}
	var board: Array[Dictionary] = []

	for slot in BOARD_SIZE:
		var arch := archetypes[slot % archetypes.size()]
		var diff := difficulties[slot % difficulties.size()]
		var compat := get_compatible_zones(arch)
		_shuffle_strings(compat, rng)

		var picked_zone_id := _pick_zone_id(compat, arch, used_zones, used_pairs)
		used_zones.append(picked_zone_id)
		used_pairs["%s:%s" % [arch, picked_zone_id]] = true

		var mods_pool := all_mods.duplicate()
		_shuffle_strings(mods_pool, rng)
		var mod_count := 1 if (rng.randi() % 2 == 0) else 2
		var mods: Array[String] = []
		for m_i in mod_count:
			mods.append(mods_pool[m_i])

		var z_dict: Dictionary = zone_by_id.get(picked_zone_id, zones[0])
		board.append(build_contract(seed_value, slot, arch, z_dict, mods, diff))

	return board


static func _pick_zone_id(
	compat: Array[String],
	arch: String,
	used_zones: Array[String],
	used_pairs: Dictionary
) -> String:
	for zid in compat:
		if zid not in used_zones and not used_pairs.has("%s:%s" % [arch, zid]):
			return zid
	for zid in compat:
		if not used_pairs.has("%s:%s" % [arch, zid]):
			return zid
	return compat[0]


static func _shuffle_strings(arr: Array[String], rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


static func _mix_seed(seed_value: int) -> int:
	var h := hash(seed_value)
	var mixed := ((h * 1103515245) + 12345) & 0x7FFFFFFF
	if mixed == 0:
		return 123456789
	return mixed


static func _difficulty_tier(difficulty: String) -> int:
	if difficulty == DIFF_RED:
		return 3
	if difficulty == DIFF_YELLOW:
		return 2
	return 1


static func _archetype_base_reward(archetype: String) -> float:
	match archetype:
		ARCH_CLEAR:
			return 100.0
		ARCH_RECON:
			return 105.0
		ARCH_DEFENSE:
			return 115.0
		ARCH_BOMB:
			return 120.0
		ARCH_NEST:
			return 125.0
		ARCH_ELITE:
			return 135.0
	return 100.0


static func _modifier_reward_bonus(mod_id: String) -> float:
	match mod_id:
		MOD_NIGHT:
			return 0.15
		MOD_QUIET:
			return 0.20
		MOD_JAMMER:
			return 0.22
		MOD_STORM:
			return 0.25
		MOD_SWARM:
			return 0.28
	return 0.15


static func _difficulty_reward_mult(difficulty: String) -> float:
	if difficulty == DIFF_RED:
		return 4.2
	if difficulty == DIFF_YELLOW:
		return 2.1
	return 1.0


static func _objective_hint(archetype: String, zone: Dictionary, rules: Dictionary) -> String:
	var short_name := String(zone.get("short", "сектор"))
	var wc := int(rules.get("worm_count", 3))
	match archetype:
		ARCH_CLEAR:
			return "%s: уничтожь %d червей в зоне" % [short_name, wc]
		ARCH_BOMB:
			return "%s: заложи заряд у ходов и подорви цель" % short_name
		ARCH_DEFENSE:
			return "%s: удержи периметр от волн грабоидов" % short_name
		ARCH_RECON:
			return "%s: отсканируй маяки (шум <= %d м)" % [short_name, roundi(float(rules.get("noise_limit_m", 30.0)))]
		ARCH_NEST:
			return "%s: подорви гнездо и добей стражей" % short_name
		ARCH_ELITE:
			return "%s: выследи и убей элитного червя" % short_name
	return short_name


static func _site_params(archetype: String, center_xz: Vector2) -> Dictionary:
	return {
		"archetype": archetype,
		"center_xz": center_xz,
		"approach_xz": center_xz + Vector2(0.0, 44.0),
		"funnel_xz": center_xz + Vector2(12.0, -32.0),
	}
