class_name NavigationRules
extends RefCounted
## Pure navigation math: compass strip projection, cardinal ticks, 2D world map mapping, and contextual markers.

const COMPASS_HALF_FOV_DEG := 75.0
const WORLD_HALF_EXTENT := WorldRules.WORLD_HALF_EXTENT
const TICK_STEP_DEG := 15

const KIND_OBJECTIVE := "objective"
const KIND_URGENT := "urgent"
const KIND_RETURN := "return"
const KIND_REPAIR := "repair"
const KIND_TEASER := "teaser"

const CARDINALS := {
	0: "С",
	45: "СВ",
	90: "В",
	135: "ЮВ",
	180: "Ю",
	225: "ЮЗ",
	270: "З",
	315: "СЗ",
}


static func heading_deg_from_fwd(fwd_xz: Vector2) -> float:
	if fwd_xz.length_squared() <= 1e-6:
		return 0.0
	var norm := fwd_xz.normalized()
	return fposmod(rad_to_deg(atan2(norm.x, -norm.y)), 360.0)


static func heading_label(deg: float) -> String:
	var snapped_deg := int(round(fposmod(deg, 360.0) / 45.0)) * 45 % 360
	return String(CARDINALS.get(snapped_deg, "С"))


static func project_compass_offset(
	rel_deg: float,
	half_fov: float = COMPASS_HALF_FOV_DEG
) -> Dictionary:
	var wrapped := wrapf(rel_deg, -180.0, 180.0)
	var span := maxf(half_fov, 1.0)
	var norm_x := clampf(wrapped / span, -1.0, 1.0)
	var edge := -1 if wrapped < -span else (1 if wrapped > span else 0)
	return {
		"norm_x": norm_x,
		"rel_deg": wrapped,
		"edge": edge,
	}


static func compass_ticks(
	heading_deg: float,
	half_fov: float = COMPASS_HALF_FOV_DEG
) -> Array[Dictionary]:
	var ticks: Array[Dictionary] = []
	var span := maxf(half_fov, 1.0)
	var h := fposmod(heading_deg, 360.0)
	for deg_val in range(0, 360, TICK_STEP_DEG):
		var rel := wrapf(float(deg_val) - h, -180.0, 180.0)
		if absf(rel) > span + 0.5:
			continue
		var norm_x := clampf(rel / span, -1.0, 1.0)
		var label := String(CARDINALS.get(deg_val, ""))
		ticks.append({
			"deg": deg_val,
			"rel_deg": rel,
			"norm_x": norm_x,
			"label": label,
			"major": (deg_val % 45) == 0,
		})
	return ticks


static func world_to_map_norm(
	pos_xz: Vector2,
	half_world: float = WORLD_HALF_EXTENT
) -> Vector2:
	var h := maxf(half_world, 1.0)
	var span := h * 2.0
	return Vector2(
		clampf((pos_xz.x + h) / span, 0.0, 1.0),
		clampf((pos_xz.y + h) / span, 0.0, 1.0)
	)


static func build_nav_markers(ctx: Dictionary) -> Array[Dictionary]:
	if bool(ctx.get("failed", false)):
		return []
	var mode := String(ctx.get("mode", CampaignRules.MODE_MENU))
	if mode == CampaignRules.MODE_MENU:
		return []

	var pos_xz: Vector2 = ctx.get("pos_xz", Vector2.ZERO)
	var fwd_xz: Vector2 = ctx.get("fwd_xz", Vector2(0.0, -1.0))
	var raw_markers: Array[Dictionary] = []

	if mode == CampaignRules.MODE_TRANSIT:
		var wp := ctx.get("waypoint", {}) as Dictionary
		if bool(wp.get("active", false)):
			var mno := int(wp.get("mission_no", ctx.get("target_mission_no", 1)))
			raw_markers.append({
				"id": "transit_zone",
				"label": "М%d · %s" % [mno, String(wp.get("title", ""))],
				"short_label": "М%d" % mno,
				"kind": KIND_OBJECTIVE,
				"world_xz": wp.get("world_xz", Vector2.ZERO) as Vector2,
				"priority": 0,
			})
		_maybe_append_repair(raw_markers, ctx)
	elif mode == CampaignRules.MODE_CLEANUP:
		var targets: Array = ctx.get("cleanup_targets", [])
		var sorted: Array[Dictionary] = []
		for item in targets:
			if item is Dictionary:
				var td := (item as Dictionary).duplicate()
				var wxz := td.get("world_xz", Vector2.ZERO) as Vector2
				td["dist_sort"] = pos_xz.distance_to(wxz)
				sorted.append(td)
		sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["dist_sort"]) < float(b["dist_sort"])
		)
		for i in sorted.size():
			var st := sorted[i]
			raw_markers.append({
				"id": String(st.get("id", "cleanup_%d" % i)),
				"label": String(st.get("label", "Оторвавшаяся особь")),
				"short_label": String(st.get("short", "ОСТАТОК")),
				"kind": KIND_URGENT,
				"world_xz": st.get("world_xz", Vector2.ZERO) as Vector2,
				"priority": i,
			})
		_maybe_append_repair(raw_markers, ctx)
	elif mode == CampaignRules.MODE_EPILOGUE:
		raw_markers.append({
			"id": "epilogue_report",
			"label": "Штаб PSS · Отчёт",
			"short_label": "ДОКЛАД",
			"kind": KIND_RETURN,
			"world_xz": WorldRules.EPILOGUE_REPORT_XZ,
			"priority": 0,
		})
		_maybe_append_repair(raw_markers, ctx)
	elif mode == CampaignRules.MODE_CONTRACT_TRANSIT:
		var wp := ctx.get("waypoint", {}) as Dictionary
		if bool(wp.get("active", false)):
			raw_markers.append({
				"id": "contract_zone",
				"label": "%s · %s" % [String(wp.get("title", "Контракт")), String(wp.get("sector", ""))],
				"short_label": "ЗАКАЗ",
				"kind": KIND_OBJECTIVE,
				"world_xz": wp.get("world_xz", Vector2.ZERO) as Vector2,
				"priority": 0,
			})
		_maybe_append_repair(raw_markers, ctx)
	elif mode == CampaignRules.MODE_CONTRACT_RETURN:
		raw_markers.append({
			"id": "contract_return",
			"label": "Отчёт: Гараж PSS",
			"short_label": "ОТЧЁТ",
			"kind": KIND_RETURN,
			"world_xz": WorldRules.GARAGE_REPAIR_XZ,
			"priority": 0,
		})
	elif mode == CampaignRules.MODE_CONTRACT_ACTIVE:
		_append_contract_markers(raw_markers, ctx)
	elif mode == CampaignRules.MODE_FREEROAM:
		_maybe_append_repair(raw_markers, ctx)
	elif mode == CampaignRules.MODE_ACTIVE and not bool(ctx.get("completed", false)):
		_append_active_markers(raw_markers, ctx)

	return _enrich_markers(raw_markers, pos_xz, fwd_xz)


static func _append_contract_markers(out: Array[Dictionary], ctx: Dictionary) -> void:
	var arch := String(ctx.get("contract_archetype", ContractRules.ARCH_CLEAR))
	var center := ctx.get("contract_center_xz", Vector2.ZERO) as Vector2
	if (arch == ContractRules.ARCH_BOMB or arch == ContractRules.ARCH_NEST) and String(ctx.get("bomb_state", BombRules.STATE_IDLE)) == BombRules.STATE_ARMED:
		out.append({
			"id": "contract_escape",
			"label": "ОТХОД ИЗ ЗОНЫ ВЗРЫВА",
			"short_label": "БЕГИ!",
			"kind": KIND_URGENT,
			"world_xz": ctx.get("contract_approach_xz", center + Vector2(0.0, 44.0)) as Vector2,
			"priority": 0,
		})
		return
	if arch == ContractRules.ARCH_RECON:
		out.append({
			"id": "contract_recon",
			"label": "Точка сканирования",
			"short_label": "СКАН",
			"kind": KIND_OBJECTIVE,
			"world_xz": center,
			"priority": 0,
		})
		return
	if (arch == ContractRules.ARCH_CLEAR or arch == ContractRules.ARCH_ELITE) and bool(ctx.get("has_nearest_worm", false)):
		out.append({
			"id": "contract_worm",
			"label": "Цель контракта",
			"short_label": "ЦЕЛЬ",
			"kind": KIND_OBJECTIVE,
			"world_xz": ctx.get("nearest_worm_xz", center) as Vector2,
			"priority": 0,
		})
		return
	out.append({
		"id": "contract_target",
		"label": "Зона контракта",
		"short_label": "ЗОНА",
		"kind": KIND_OBJECTIVE,
		"world_xz": center,
		"priority": 0,
	})


## Co-op hunt compass: nearest live worm as the primary marker, teammates as secondary pips.
## `mates` entries: {id, name, world_xz, dead}.
static func build_coop_markers(
	pos_xz: Vector2,
	fwd_xz: Vector2,
	mates: Array,
	has_worm: bool,
	worm_xz: Vector2
) -> Array[Dictionary]:
	var raw: Array[Dictionary] = []
	if has_worm:
		raw.append({
			"id": "coop_worm",
			"label": "Ближайший червь",
			"short_label": "ЧЕРВЬ",
			"kind": KIND_URGENT,
			"world_xz": worm_xz,
			"priority": 0,
		})
	for i in mates.size():
		var m := mates[i] as Dictionary
		var mate_name := String(m.get("name", "Охотник"))
		raw.append({
			"id": "coop_mate_%s" % String(m.get("id", str(i))),
			"label": ("%s (подбит)" % mate_name) if bool(m.get("dead", false)) else mate_name,
			"short_label": mate_name,
			"kind": KIND_TEASER,
			"world_xz": m.get("world_xz", Vector2.ZERO) as Vector2,
			"priority": i + 1,
		})
	return _enrich_markers(raw, pos_xz, fwd_xz)


static func _maybe_append_repair(out: Array[Dictionary], ctx: Dictionary) -> void:
	if not bool(ctx.get("garage_repair_ready", false)):
		return
	var hp := float(ctx.get("player_hp", 100.0))
	var max_hp := float(ctx.get("max_hp", 100.0))
	if hp >= max_hp - 0.1:
		return
	out.append({
		"id": "garage_repair",
		"label": "Гараж PSS (ремонт)",
		"short_label": "PSS",
		"kind": KIND_REPAIR,
		"world_xz": WorldRules.GARAGE_REPAIR_XZ,
		"priority": 1,
	})


static func _append_active_markers(out: Array[Dictionary], ctx: Dictionary) -> void:
	var story_marker: Variant = ctx.get("story_marker", {})
	if story_marker is Dictionary and not (story_marker as Dictionary).is_empty():
		var marker_copy := (story_marker as Dictionary).duplicate()
		if not marker_copy.has("priority"):
			marker_copy["priority"] = 0
		out.append(marker_copy)
		return
	var mission_no := int(ctx.get("mission_no", 1))
	if mission_no == 1:
		_append_m1_marker(out, ctx)
	elif mission_no == 2:
		_append_m2_marker(out, ctx)
	elif mission_no == 3:
		_append_m3_marker(out, ctx)
	elif mission_no == 4:
		_append_m4_markers(out, ctx)
	elif mission_no == 5:
		_append_m5_marker(out, ctx)
	elif mission_no == 6:
		_append_m6_marker(out, ctx)


static func _append_m1_marker(out: Array[Dictionary], ctx: Dictionary) -> void:
	var alive := int(ctx.get("worms_alive", 0))
	if alive == 0:
		out.append({
			"id": "m1_report",
			"label": "Ворота ранчо",
			"short_label": "ОТЧЁТ",
			"kind": KIND_RETURN,
			"world_xz": WorldRules.ZONE_RANCH_XZ,
			"priority": 0,
		})
		return
	var target_xz := WorldRules.M1_FUNNEL_XZ
	if bool(ctx.get("has_nearest_worm", false)):
		target_xz = ctx.get("nearest_worm_xz", target_xz) as Vector2
	out.append({
		"id": "m1_worms",
		"label": "Воронка / цели",
		"short_label": "ЦЕЛЬ",
		"kind": KIND_OBJECTIVE,
		"world_xz": target_xz,
		"priority": 0,
	})


static func _append_m2_marker(out: Array[Dictionary], ctx: Dictionary) -> void:
	if String(ctx.get("bomb_state", BombRules.STATE_IDLE)) == BombRules.STATE_ARMED:
		out.append({
			"id": "m2_escape",
			"label": "ОТХОД ИЗ КАНЬОНА",
			"short_label": "БЕГИ!",
			"kind": KIND_URGENT,
			"world_xz": WorldRules.M2_APPROACH_XZ,
			"priority": 0,
		})
		return
	out.append({
		"id": "m2_bomb",
		"label": "Кладка у грота",
		"short_label": "БОМБА",
		"kind": KIND_OBJECTIVE,
		"world_xz": WorldRules.ZONE_CANYON_EAST_XZ,
		"priority": 0,
	})


static func _append_m3_marker(out: Array[Dictionary], ctx: Dictionary) -> void:
	var outside := bool(ctx.get("outside_leash", false))
	out.append({
		"id": "m3_station",
		"label": "ВЕРНИСЬ К СТАНЦИИ" if outside else "Станция PSS",
		"short_label": "СТАНЦ." if outside else "PSS",
		"kind": KIND_URGENT if outside else KIND_OBJECTIVE,
		"world_xz": ctx.get("station_door_xz", WorldRules.ZONE_SALT_FLATS_XZ + Vector2(0.0, -4.55)) as Vector2,
		"priority": 0,
	})


static func _append_m4_markers(out: Array[Dictionary], ctx: Dictionary) -> void:
	var bombs: Array = ctx.get("m4_bombs", [])
	var any_armed := false
	for b in bombs:
		if b is Dictionary and String((b as Dictionary).get("state", "")) == BombRules.STATE_ARMED:
			any_armed = true
			break
	if any_armed:
		out.append({
			"id": "m4_escape",
			"label": "ВЫЕЗД ИЗ КАНЬОНА",
			"short_label": "ВЫХОД!",
			"kind": KIND_URGENT,
			"world_xz": WorldRules.M4_ESCAPE_XZ,
			"priority": 0,
		})
		return

	var pos_xz: Vector2 = ctx.get("pos_xz", Vector2.ZERO)
	var unplaced: Array[Dictionary] = []
	var site_defaults: Array[Vector2] = [WorldRules.M4_BOMB_A_XZ, WorldRules.M4_BOMB_B_XZ]
	var site_names: Array[String] = ["A", "B"]
	for i in site_defaults.size():
		var st := BombRules.STATE_IDLE
		var target := site_defaults[i]
		if i < bombs.size() and bombs[i] is Dictionary:
			var bd := bombs[i] as Dictionary
			st = String(bd.get("state", BombRules.STATE_IDLE))
			if bd.has("pos_xz"):
				target = bd["pos_xz"] as Vector2
		if st == BombRules.STATE_IDLE or st == BombRules.STATE_PLACING:
			unplaced.append({
				"id": "m4_bomb_%s" % site_names[i].to_lower(),
				"label": "Заряд %s" % site_names[i],
				"short_label": site_names[i],
				"kind": KIND_OBJECTIVE,
				"world_xz": target,
				"dist_sort": pos_xz.distance_to(target),
			})
	unplaced.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist_sort"]) < float(b["dist_sort"])
	)
	for i in unplaced.size():
		var item := unplaced[i]
		item["priority"] = i
		item.erase("dist_sort")
		out.append(item)


static func _append_m5_marker(out: Array[Dictionary], ctx: Dictionary) -> void:
	if not bool(ctx.get("m5_generator_destroyed", false)):
		out.append({
			"id": "m5_generator",
			"label": "Генератор «ГеоТек»",
			"short_label": "ГЕОТЕК",
			"kind": KIND_URGENT,
			"world_xz": MineRules.GENERATOR_XZ,
			"priority": 0,
		})
		return
	var alive := int(ctx.get("worms_alive", 0))
	if alive > 0:
		var target_xz := MineRules.GENERATOR_XZ
		if bool(ctx.get("has_nearest_worm", false)):
			target_xz = ctx.get("nearest_worm_xz", target_xz) as Vector2
		out.append({
			"id": "m5_patrol",
			"label": "Патруль у шахты",
			"short_label": "ЦЕЛЬ",
			"kind": KIND_OBJECTIVE,
			"world_xz": target_xz,
			"priority": 0,
		})


static func _append_m6_marker(out: Array[Dictionary], ctx: Dictionary) -> void:
	var stage := String(ctx.get("m6_stage", BossRules.STAGE_GUARDS))
	if stage == BossRules.STAGE_BOMB:
		if String(ctx.get("bomb_state", BombRules.STATE_IDLE)) == BombRules.STATE_ARMED:
			out.append({
				"id": "m6_escape",
				"label": "ОТХОД ИЗ КАРЬЕРА",
				"short_label": "БЕГИ!",
				"kind": KIND_URGENT,
				"world_xz": BossRules.NEST_ESCAPE_XZ,
				"priority": 0,
			})
		else:
			out.append({
				"id": "m6_bomb",
				"label": "Логово Матки [E]",
				"short_label": "ЗАРЯД",
				"kind": KIND_OBJECTIVE,
				"world_xz": BossRules.QUARRY_CENTER_XZ,
				"priority": 0,
			})
		return
	var target_xz := BossRules.QUARRY_CENTER_XZ
	if bool(ctx.get("has_nearest_worm", false)):
		target_xz = ctx.get("nearest_worm_xz", target_xz) as Vector2
	var is_boss := stage == BossRules.STAGE_BOSS
	out.append({
		"id": "m6_boss" if is_boss else "m6_guards",
		"label": "Матка · Слепой роющий" if is_boss else "Охрана гнезда",
		"short_label": "МАТКА" if is_boss else "ОХРАНА",
		"kind": KIND_URGENT if is_boss else KIND_OBJECTIVE,
		"world_xz": target_xz,
		"priority": 0,
	})


static func _enrich_markers(
	raw_markers: Array[Dictionary],
	pos_xz: Vector2,
	fwd_xz: Vector2
) -> Array[Dictionary]:
	var enriched: Array[Dictionary] = []
	for m in raw_markers:
		var item := m.duplicate()
		var target_xz: Vector2 = item.get("world_xz", Vector2.ZERO) as Vector2
		var bd := WorldRules.bearing_and_distance(pos_xz, fwd_xz, target_xz)
		var ang := float(bd["angle_deg"])
		var proj := project_compass_offset(ang)
		item["angle_deg"] = ang
		item["distance"] = float(bd["distance"])
		item["norm_x"] = float(proj["norm_x"])
		item["edge"] = int(proj["edge"])
		enriched.append(item)
	return enriched
