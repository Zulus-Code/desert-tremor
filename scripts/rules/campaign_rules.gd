class_name CampaignRules
extends RefCounted
## Pure state machine for seamless campaign progression across world zones without teleportation.

const MODE_MENU := "menu"
const MODE_TRANSIT := "transit"
const MODE_ACTIVE := "active"
const MODE_CLEANUP := "cleanup"
const MODE_EPILOGUE := "epilogue"
const MODE_FREEROAM := "freeroam"
const MODE_CONTRACT_TRANSIT := "contract_transit"
const MODE_CONTRACT_ACTIVE := "contract_active"
const MODE_CONTRACT_RETURN := "contract_return"
const ARMOR_HP_BONUS := 50.0
const ARMOR_DAMAGE_MULT := 0.65
const CLEANUP_TOTAL := 3

var mode := MODE_MENU
var target_mission_no := 1
var is_debug_teleport := false
var completed_zones: Dictionary = {}
var built_zones: Dictionary = {}
var garage_repair_ready := false
var cleanup_remaining := 0
var campaign_won := false
var credits := 0
var contracts_completed := 0
var board_seed := 2301
var active_contract: Dictionary = {}
var last_contract_report: Dictionary = {}
var cargo_hold: Dictionary = CargoRules.make_hold()
var earl_upgrades: Dictionary = {}
var last_cargo_sale: Dictionary = {}


func collect_cargo_item(item: Dictionary) -> Dictionary:
	var res := CargoRules.add_loot(cargo_hold, item)
	cargo_hold = res["hold"] as Dictionary
	return res


func lose_cargo_on_death() -> Dictionary:
	var res := CargoRules.drop_on_death(cargo_hold, Vector2.ZERO, 1, false)
	cargo_hold = res["hold"] as Dictionary
	return res


func deliver_cargo_at_garage() -> Dictionary:
	if (cargo_hold.get("items", []) as Array).is_empty():
		return {"earned": 0, "credits": credits, "items_sold": 0, "hold": cargo_hold}
	var res := CargoRules.deliver_at_garage(cargo_hold, credits)
	cargo_hold = res["hold"] as Dictionary
	credits = int(res["credits"])
	last_cargo_sale = {
		"earned": int(res["earned"]),
		"items_sold": int(res["items_sold"]),
		"credits_total": credits,
	}
	return res


func buy_earl_upgrade(upgrade_id: String) -> Dictionary:
	var res := CargoRules.buy_upgrade(upgrade_id, credits, earl_upgrades)
	credits = int(res["credits"])
	earl_upgrades = res["purchased"] as Dictionary
	if bool(res["bought"]):
		cargo_hold["capacity_kg"] = CargoRules.effective_capacity(earl_upgrades)
		cargo_hold = CargoRules.recompute_hold(cargo_hold)
	return {
		"bought": bool(res["bought"]),
		"credits": credits,
		"purchased": earl_upgrades.duplicate(),
		"capacity_kg": float(cargo_hold.get("capacity_kg", CargoRules.CAPACITY_KG)),
	}


func is_contract_mode() -> bool:
	return mode == MODE_CONTRACT_TRANSIT or mode == MODE_CONTRACT_ACTIVE or mode == MODE_CONTRACT_RETURN


func get_contract_board() -> Array[Dictionary]:
	return ContractRules.generate_board(board_seed)


func reroll_contract_board() -> Array[Dictionary]:
	board_seed += 1
	return get_contract_board()


func start_contract(contract: Dictionary) -> Dictionary:
	active_contract = contract.duplicate(true)
	last_contract_report.clear()
	mode = MODE_CONTRACT_TRANSIT
	is_debug_teleport = false
	garage_repair_ready = false
	var center := active_contract.get("center_xz", WorldRules.ZONE_RANCH_XZ) as Vector2
	var sp := WorldRules.GARAGE_REPAIR_XZ
	return {
		"mode": mode,
		"contract": active_contract,
		"spawn_pos": sp,
		"spawn_yaw": WorldRules.facing_yaw(sp, center),
		"teleport": false,
	}


func complete_contract_objective() -> Dictionary:
	if mode != MODE_CONTRACT_ACTIVE:
		return {"mode": mode, "reward": 0}
	mode = MODE_CONTRACT_RETURN
	garage_repair_ready = true
	return {
		"mode": mode,
		"reward": int(active_contract.get("reward", 0)),
	}


func complete_contract_report() -> Dictionary:
	if active_contract.is_empty():
		return {}
	var reward := int(active_contract.get("reward", 0))
	credits += reward
	contracts_completed += 1
	board_seed += 1
	last_contract_report = {
		"id": String(active_contract.get("id", "")),
		"title": String(active_contract.get("archetype_title", "Контракт")),
		"zone_title": String(active_contract.get("zone_title", "")),
		"difficulty_title": String(active_contract.get("difficulty_title", "")),
		"reward": reward,
		"credits_total": credits,
		"contracts_completed": contracts_completed,
	}
	active_contract.clear()
	garage_repair_ready = false
	mode = MODE_FREEROAM
	return last_contract_report.duplicate(true)


func start_campaign() -> Dictionary:
	mode = MODE_TRANSIT
	target_mission_no = 1
	is_debug_teleport = false
	completed_zones.clear()
	garage_repair_ready = false
	cleanup_remaining = 0
	campaign_won = false
	cargo_hold = CargoRules.make_hold(CargoRules.effective_capacity(earl_upgrades))
	last_cargo_sale.clear()
	credits = 0
	contracts_completed = 0
	active_contract.clear()
	last_contract_report.clear()
	earl_upgrades.clear()
	cargo_hold = CargoRules.make_hold()
	last_cargo_sale.clear()
	var cfg := WorldRules.get_zone_config(1)
	return {
		"mode": mode,
		"target_mission_no": target_mission_no,
		"spawn_pos": cfg["spawn_pos"],
		"spawn_yaw": float(cfg["spawn_yaw"]),
		"teleport": false,
	}


func start_debug_mission(mission_no: int) -> Dictionary:
	var target := clampi(mission_no, 1, WorldRules.PLAYABLE_MISSION_COUNT)
	mode = MODE_ACTIVE
	target_mission_no = target
	is_debug_teleport = true
	completed_zones.clear()
	for prev_no in range(1, target):
		completed_zones[prev_no] = true
	garage_repair_ready = false
	cleanup_remaining = 0
	campaign_won = false
	cargo_hold = CargoRules.make_hold(CargoRules.effective_capacity(earl_upgrades))
	last_cargo_sale.clear()
	var cfg := WorldRules.get_zone_config(target)
	return {
		"mode": mode,
		"target_mission_no": target,
		"spawn_pos": cfg["spawn_pos"],
		"spawn_yaw": float(cfg["spawn_yaw"]),
		"teleport": true,
	}


func mark_zone_built(mission_no: int) -> void:
	built_zones[mission_no] = true


func is_zone_built(mission_no: int) -> bool:
	return bool(built_zones.get(mission_no, false))


func has_armor_upgrade() -> bool:
	return bool(completed_zones.get(4, false))


func has_geotec_upgrade() -> bool:
	return bool(completed_zones.get(5, false))


func get_max_hp() -> float:
	return 100.0 + (ARMOR_HP_BONUS if has_armor_upgrade() else 0.0)


func get_damage_multiplier() -> float:
	return ARMOR_DAMAGE_MULT if has_armor_upgrade() else 1.0


func can_activate_zone(mission_no: int) -> bool:
	return mode == MODE_TRANSIT and mission_no == target_mission_no and not bool(completed_zones.get(mission_no, false))


func _zones_to_preload(pos_xz: Vector2) -> Array[int]:
	var to_build: Array[int] = []
	for no in range(1, WorldRules.PLAYABLE_MISSION_COUNT + 1):
		if is_zone_built(no):
			continue
		if no == target_mission_no or WorldRules.is_in_build_radius(no, pos_xz):
			to_build.append(no)
	return to_build


func step_position(pos_xz: Vector2, player_hp: float, max_hp: float = 100.0) -> Dictionary:
	var preload_list := _zones_to_preload(pos_xz)
	var activated_no := 0
	var activated_contract := false
	var reported_contract: Dictionary = {}
	var repaired := false

	if mode == MODE_TRANSIT and WorldRules.is_in_zone_trigger(target_mission_no, pos_xz):
		mode = MODE_ACTIVE
		activated_no = target_mission_no
	elif mode == MODE_CONTRACT_TRANSIT and not active_contract.is_empty():
		var c_center := active_contract.get("center_xz", Vector2.ZERO) as Vector2
		if pos_xz.distance_to(c_center) <= ContractRules.ZONE_TRIGGER_RADIUS:
			mode = MODE_CONTRACT_ACTIVE
			activated_contract = true
	elif mode == MODE_CONTRACT_RETURN and WorldRules.is_in_garage_pad(pos_xz):
		reported_contract = complete_contract_report()
		repaired = player_hp < max_hp - 0.1

	if (mode == MODE_TRANSIT or mode == MODE_CLEANUP or mode == MODE_EPILOGUE or mode == MODE_FREEROAM) and garage_repair_ready:
		if player_hp < max_hp - 0.1 and WorldRules.is_in_garage_pad(pos_xz):
			garage_repair_ready = false
			repaired = true

	var cargo_delivered := {}
	if WorldRules.is_in_garage_pad(pos_xz) and not (cargo_hold.get("items", []) as Array).is_empty():
		cargo_delivered = deliver_cargo_at_garage()

	return {
		"preload_zones": preload_list,
		"activated_mission": activated_no,
		"activated_contract": activated_contract,
		"reported_contract": reported_contract,
		"cargo_delivered": cargo_delivered,
		"garage_repaired": repaired,
		"mode": mode,
		"target_mission_no": target_mission_no,
	}


func complete_active_mission() -> Dictionary:
	if mode != MODE_ACTIVE:
		return {
			"next_mission_no": 0,
			"cleanup": mode == MODE_CLEANUP,
			"freeroam": mode == MODE_FREEROAM,
		}
	var finished := target_mission_no
	completed_zones[finished] = true
	garage_repair_ready = true
	if finished < WorldRules.PLAYABLE_MISSION_COUNT:
		target_mission_no = finished + 1
		mode = MODE_TRANSIT
		return {
			"completed_mission_no": finished,
			"next_mission_no": target_mission_no,
			"cleanup": false,
			"freeroam": false,
		}
	mode = MODE_CLEANUP
	cleanup_remaining = CLEANUP_TOTAL
	campaign_won = false
	return {
		"completed_mission_no": finished,
		"next_mission_no": 0,
		"cleanup": true,
		"freeroam": false,
	}


func update_cleanup_count(alive_count: int) -> Dictionary:
	if mode != MODE_CLEANUP:
		return {"just_won": false, "epilogue": false, "remaining": cleanup_remaining}
	cleanup_remaining = clampi(alive_count, 0, CLEANUP_TOTAL)
	if cleanup_remaining == 0:
		mode = MODE_EPILOGUE
		campaign_won = false
		return {"just_won": false, "epilogue": true, "remaining": 0}
	return {"just_won": false, "epilogue": false, "remaining": cleanup_remaining}


## Finalizes the story epilogue report at PSS HQ in Perfection and unlocks peaceful freeroam.
func complete_epilogue_report() -> Dictionary:
	if mode != MODE_EPILOGUE:
		return {"just_won": false}
	mode = MODE_FREEROAM
	campaign_won = true
	garage_repair_ready = false
	return {"just_won": true}


func restart_checkpoint() -> Dictionary:
	if is_contract_mode() and not active_contract.is_empty():
		var c_center := active_contract.get("center_xz", Vector2.ZERO) as Vector2
		var sp_cfg := active_contract.get("site_params", {}) as Dictionary
		var app := sp_cfg.get("approach_xz", c_center + Vector2(0.0, 44.0)) as Vector2
		mode = MODE_CONTRACT_ACTIVE
		return {
			"mission_no": 1,
			"spawn_pos": app,
			"spawn_yaw": WorldRules.facing_yaw(app, c_center),
			"contract_retry": true,
		}
	if mode == MODE_CLEANUP:
		return {
			"mission_no": 6,
			"spawn_pos": BossRules.NEST_ESCAPE_XZ,
			"spawn_yaw": 0.0,
			"cleanup": true,
		}
	if mode == MODE_EPILOGUE:
		var ep_sp := WorldRules.EPILOGUE_REPORT_XZ + Vector2(-8.0, 5.0)
		return {
			"mission_no": 6,
			"spawn_pos": ep_sp,
			"spawn_yaw": WorldRules.facing_yaw(ep_sp, WorldRules.PSS_HQ_POS_XZ),
			"epilogue": true,
		}
	if mode == MODE_FREEROAM:
		return {
			"mission_no": 6,
			"spawn_pos": WorldRules.GARAGE_REPAIR_XZ,
			"spawn_yaw": PI * 0.25,
			"freeroam": true,
		}
	var cp_no := clampi(target_mission_no, 1, WorldRules.PLAYABLE_MISSION_COUNT)
	var cfg := WorldRules.get_zone_config(cp_no)
	return {
		"mission_no": cp_no,
		"spawn_pos": cfg["checkpoint_xz"],
		"spawn_yaw": float(cfg["checkpoint_yaw"]),
	}


func get_transit_waypoint(pos_xz: Vector2, fwd_xz: Vector2) -> Dictionary:
	if mode == MODE_TRANSIT:
		var cfg := WorldRules.get_zone_config(target_mission_no)
		var wp := cfg["waypoint_xz"] as Vector2
		var bd := WorldRules.bearing_and_distance(pos_xz, fwd_xz, wp)
		return {
			"active": true,
			"mission_no": target_mission_no,
			"title": String(cfg["title"]),
			"sector": String(cfg["sector"]),
			"world_xz": wp,
			"angle_deg": float(bd["angle_deg"]),
			"distance": float(bd["distance"]),
			"kind": "zone",
		}
	if mode == MODE_CONTRACT_TRANSIT and not active_contract.is_empty():
		var wp := active_contract.get("center_xz", Vector2.ZERO) as Vector2
		var c_bd := WorldRules.bearing_and_distance(pos_xz, fwd_xz, wp)
		return {
			"active": true,
			"mission_no": 0,
			"title": String(active_contract.get("archetype_title", "Контракт")),
			"sector": String(active_contract.get("zone_title", "")),
			"world_xz": wp,
			"angle_deg": float(c_bd["angle_deg"]),
			"distance": float(c_bd["distance"]),
			"kind": "contract_zone",
		}
	if mode == MODE_CONTRACT_RETURN and not active_contract.is_empty():
		var wp := WorldRules.GARAGE_REPAIR_XZ
		var r_bd := WorldRules.bearing_and_distance(pos_xz, fwd_xz, wp)
		return {
			"active": true,
			"mission_no": 0,
			"title": "Отчёт: Гараж PSS",
			"sector": "Гараж PSS",
			"world_xz": wp,
			"angle_deg": float(r_bd["angle_deg"]),
			"distance": float(r_bd["distance"]),
			"kind": "contract_return",
		}
	if mode == MODE_CLEANUP:
		var list := BossRules.get_cleanup_stragglers()
		var wp := (list[0]["xz"] as Vector2) if not list.is_empty() else Vector2.ZERO
		var c_bd := WorldRules.bearing_and_distance(pos_xz, fwd_xz, wp)
		return {
			"active": true,
			"mission_no": 6,
			"title": "Оторвавшиеся особи (%d/%d)" % [cleanup_remaining, CLEANUP_TOTAL],
			"sector": "Долина Перфекшн",
			"world_xz": wp,
			"angle_deg": float(c_bd["angle_deg"]),
			"distance": float(c_bd["distance"]),
			"kind": "cleanup",
		}
	if mode == MODE_EPILOGUE:
		var wp := WorldRules.EPILOGUE_REPORT_XZ
		var e_bd := WorldRules.bearing_and_distance(pos_xz, fwd_xz, wp)
		return {
			"active": true,
			"mission_no": 6,
			"title": "Штаб PSS · Финальный доклад",
			"sector": "Перфекшн · База PSS",
			"world_xz": wp,
			"angle_deg": float(e_bd["angle_deg"]),
			"distance": float(e_bd["distance"]),
			"kind": "epilogue",
		}
	return {"active": false}
