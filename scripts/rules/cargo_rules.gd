class_name CargoRules
extends RefCounted
## Pure payload risk/reward rules: weight->speed/noise penalties, distance multiplier, death drop, and Earl's garage shop.

const CAPACITY_KG := 120.0
const RACK_BONUS_KG := 40.0
const OVERLOAD_WARN_RATIO := 0.85
const MIN_SPEED_MULT := 0.52
const MAX_NOISE_MULT := 1.85
const PICKUP_RADIUS := 7.5

const LOOT_WORM_CORE := "worm_core"
const LOOT_ACID_GLAND := "acid_gland"
const LOOT_CLUTCH_EGG := "clutch_egg"
const LOOT_ELITE_PLATE := "elite_plate"
const LOOT_NEST_ORGAN := "nest_organ"


static func get_loot_defs() -> Dictionary:
	return {
		LOOT_WORM_CORE: {"title": "Хитин грабоида", "weight_kg": 22.0, "base_value": 35},
		LOOT_ACID_GLAND: {"title": "Железа стража", "weight_kg": 28.0, "base_value": 50},
		LOOT_CLUTCH_EGG: {"title": "Яйцо кладки", "weight_kg": 34.0, "base_value": 65},
		LOOT_ELITE_PLATE: {"title": "Панцирь элиты", "weight_kg": 42.0, "base_value": 95},
		LOOT_NEST_ORGAN: {"title": "Биоядро гнезда", "weight_kg": 55.0, "base_value": 140},
	}


static func get_shop_catalog() -> Array[Dictionary]:
	return [
		{
			"id": "chassis_rack",
			"title": "Усиленный багажник",
			"subtitle": "+40 кг грузоподъёмности (до 160 кг без перегруза)",
			"price": 120,
		},
		{
			"id": "silent_tires",
			"title": "Тихий протектор",
			"subtitle": "-15% лишнего шума под тяжестью трофеев",
			"price": 160,
		},
		{
			"id": "turbo_tuning",
			"title": "Продувка турбины",
			"subtitle": "-15% времени перезарядки рывка [Shift]",
			"price": 180,
		},
		{
			"id": "turret_ammo",
			"title": "Усиленный БК турели",
			"subtitle": "+20% к урону турели против брони и элиты",
			"price": 200,
		},
	]


static func effective_capacity(purchased: Dictionary) -> float:
	return CAPACITY_KG + (RACK_BONUS_KG if bool(purchased.get("chassis_rack", false)) else 0.0)


static func buy_upgrade(upgrade_id: String, credits: int, purchased: Dictionary) -> Dictionary:
	var out_bought := purchased.duplicate()
	if bool(out_bought.get(upgrade_id, false)):
		return {"bought": false, "credits": credits, "purchased": out_bought}
	var price := -1
	for item in get_shop_catalog():
		if String(item["id"]) == upgrade_id:
			price = int(item["price"])
			break
	if price < 0 or credits < price:
		return {"bought": false, "credits": credits, "purchased": out_bought}
	out_bought[upgrade_id] = true
	return {"bought": true, "credits": credits - price, "purchased": out_bought}


static func distance_multiplier(pos_xz: Vector2) -> float:
	var dist := pos_xz.distance_to(WorldRules.GARAGE_REPAIR_XZ)
	var t := clampf((dist - 120.0) / 1100.0, 0.0, 1.0)
	return 1.0 + t * 1.20


static func loot_value(kind: String, origin_xz: Vector2) -> int:
	var defs := get_loot_defs()
	var d := defs.get(kind, defs[LOOT_WORM_CORE]) as Dictionary
	return maxi(10, roundi(float(d["base_value"]) * distance_multiplier(origin_xz)))


static func make_loot(kind: String, origin_xz: Vector2) -> Dictionary:
	var defs := get_loot_defs()
	var eff_kind := kind if defs.has(kind) else LOOT_WORM_CORE
	var d := defs[eff_kind] as Dictionary
	return {
		"kind": eff_kind,
		"title": String(d["title"]),
		"weight_kg": float(d["weight_kg"]),
		"value": loot_value(eff_kind, origin_xz),
		"origin_xz": origin_xz,
	}


static func loot_for_worm(variant: String, origin_xz: Vector2, is_elite: bool = false) -> Dictionary:
	if is_elite or variant == WormRules.VARIANT_BOSS:
		return make_loot(LOOT_ELITE_PLATE, origin_xz)
	if variant == WormRules.VARIANT_SPITTER:
		return make_loot(LOOT_ACID_GLAND, origin_xz)
	return make_loot(LOOT_WORM_CORE, origin_xz)


static func load_ratio(weight_kg: float, capacity_kg: float = CAPACITY_KG) -> float:
	return maxf(weight_kg, 0.0) / maxf(capacity_kg, 1.0)


static func is_heavy(weight_kg: float, capacity_kg: float = CAPACITY_KG) -> bool:
	return load_ratio(weight_kg, capacity_kg) >= OVERLOAD_WARN_RATIO


static func is_overloaded(weight_kg: float, capacity_kg: float = CAPACITY_KG) -> bool:
	return weight_kg >= maxf(capacity_kg, 1.0) - 0.01


static func speed_multiplier(weight_kg: float, capacity_kg: float = CAPACITY_KG) -> float:
	var r := clampf(load_ratio(weight_kg, capacity_kg), 0.0, 1.6)
	if r <= 1.0:
		return lerpf(1.0, 0.74, r)
	return clampf(lerpf(0.74, MIN_SPEED_MULT, (r - 1.0) / 0.5), MIN_SPEED_MULT, 1.0)


static func noise_multiplier(
	weight_kg: float,
	capacity_kg: float = CAPACITY_KG,
	silent_tires: bool = false
) -> float:
	var r := clampf(load_ratio(weight_kg, capacity_kg), 0.0, 1.6)
	var extra := lerpf(0.0, 0.50, minf(r, 1.0)) + maxf(0.0, r - 1.0) * 0.70
	if silent_tires:
		extra *= 0.85
	return clampf(1.0 + extra, 1.0, MAX_NOISE_MULT)


static func make_hold(capacity_kg: float = CAPACITY_KG) -> Dictionary:
	var empty_items: Array[Dictionary] = []
	return {
		"items": empty_items,
		"weight_kg": 0.0,
		"total_value": 0,
		"capacity_kg": maxf(capacity_kg, 1.0),
	}


static func recompute_hold(hold: Dictionary) -> Dictionary:
	var items_out: Array[Dictionary] = []
	var w := 0.0
	var val := 0
	for raw in hold.get("items", []) as Array:
		if raw is Dictionary:
			var it := (raw as Dictionary).duplicate()
			w += maxf(float(it.get("weight_kg", 0.0)), 0.0)
			val += maxi(0, int(it.get("value", 0)))
			items_out.append(it)
	return {
		"items": items_out,
		"weight_kg": w,
		"total_value": val,
		"capacity_kg": maxf(float(hold.get("capacity_kg", CAPACITY_KG)), 1.0),
	}


static func add_loot(hold: Dictionary, item: Dictionary) -> Dictionary:
	var cap := maxf(float(hold.get("capacity_kg", CAPACITY_KG)), 1.0)
	var next := recompute_hold(hold)
	var items := next["items"] as Array[Dictionary]
	items.append(item.duplicate())
	next["items"] = items
	next = recompute_hold(next)
	return {
		"added": true,
		"hold": next,
		"overloaded": is_overloaded(float(next["weight_kg"]), cap),
	}


static func drop_on_death(
	hold: Dictionary,
	death_xz: Vector2,
	owner_id: int,
	is_coop: bool,
	drop_seq: int = 1
) -> Dictionary:
	var cur := recompute_hold(hold)
	var cap := float(cur["capacity_kg"])
	var lost_w := float(cur["weight_kg"])
	var lost_val := int(cur["total_value"])
	var items := cur["items"] as Array[Dictionary]
	var empty := make_hold(cap)
	if not is_coop or items.is_empty():
		return {
			"hold": empty,
			"lost_value": lost_val if not is_coop else 0,
			"lost_weight": lost_w if not is_coop else 0.0,
			"drop": {},
		}
	return {
		"hold": empty,
		"lost_value": 0,
		"lost_weight": 0.0,
		"drop": {
			"id": drop_seq,
			"owner_id": owner_id,
			"pos_xz": death_xz,
			"weight_kg": lost_w,
			"total_value": lost_val,
			"items": items,
		},
	}


static func pickup_drop(hold: Dictionary, drop: Dictionary, picker_xz: Vector2) -> Dictionary:
	var drop_items := drop.get("items", []) as Array
	if drop_items.is_empty():
		return {"picked": false, "hold": recompute_hold(hold), "added_value": 0, "added_weight": 0.0}
	var drop_xz := drop.get("pos_xz", Vector2.ZERO) as Vector2
	if picker_xz.distance_to(drop_xz) > PICKUP_RADIUS:
		return {"picked": false, "hold": recompute_hold(hold), "added_value": 0, "added_weight": 0.0}
	var cur := recompute_hold(hold)
	var items := cur["items"] as Array[Dictionary]
	var add_val := 0
	var add_w := 0.0
	for raw in drop_items:
		if raw is Dictionary:
			var it := (raw as Dictionary).duplicate()
			items.append(it)
			add_val += int(it.get("value", 0))
			add_w += float(it.get("weight_kg", 0.0))
	cur["items"] = items
	cur = recompute_hold(cur)
	return {
		"picked": true,
		"hold": cur,
		"added_value": add_val,
		"added_weight": add_w,
	}


static func deliver_at_garage(hold: Dictionary, credits: int) -> Dictionary:
	var cur := recompute_hold(hold)
	var earned := int(cur["total_value"])
	var count := (cur["items"] as Array).size()
	return {
		"hold": make_hold(float(cur["capacity_kg"])),
		"earned": earned,
		"credits": credits + earned,
		"items_sold": count,
	}


static func hold_effects(hold: Dictionary, purchased: Dictionary) -> Dictionary:
	var w := float(hold.get("weight_kg", 0.0))
	var cap := maxf(float(hold.get("capacity_kg", effective_capacity(purchased))), 1.0)
	return {
		"weight_kg": w,
		"capacity_kg": cap,
		"total_value": int(hold.get("total_value", 0)),
		"item_count": (hold.get("items", []) as Array).size(),
		"load_ratio": load_ratio(w, cap),
		"heavy": is_heavy(w, cap),
		"overloaded": is_overloaded(w, cap),
		"speed_mult": speed_multiplier(w, cap),
		"noise_mult": noise_multiplier(w, cap, bool(purchased.get("silent_tires", false))),
		"boost_cd_mult": 0.85 if bool(purchased.get("turbo_tuning", false)) else 1.0,
		"turret_dmg_mult": 1.20 if bool(purchased.get("turret_ammo", false)) else 1.0,
	}
