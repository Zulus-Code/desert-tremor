class_name CampaignRules
extends RefCounted
## Pure state machine for seamless campaign progression across world zones without teleportation.

const MODE_MENU := "menu"
const MODE_TRANSIT := "transit"
const MODE_ACTIVE := "active"
const MODE_FREEROAM := "freeroam"
const ARMOR_HP_BONUS := 50.0
const ARMOR_DAMAGE_MULT := 0.65

var mode := MODE_MENU
var target_mission_no := 1
var is_debug_teleport := false
var completed_zones: Dictionary = {}
var built_zones: Dictionary = {}
var garage_repair_ready := false


func start_campaign() -> Dictionary:
	mode = MODE_TRANSIT
	target_mission_no = 1
	is_debug_teleport = false
	completed_zones.clear()
	garage_repair_ready = false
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


func zones_to_preload(pos_xz: Vector2) -> Array[int]:
	var to_build: Array[int] = []
	for no in range(1, WorldRules.PLAYABLE_MISSION_COUNT + 1):
		if is_zone_built(no):
			continue
		if no == target_mission_no or WorldRules.is_in_build_radius(no, pos_xz):
			to_build.append(no)
	return to_build


func step_position(pos_xz: Vector2, player_hp: float, max_hp: float = 100.0) -> Dictionary:
	var preload_list := zones_to_preload(pos_xz)
	var activated_no := 0
	var repaired := false

	if mode == MODE_TRANSIT and WorldRules.is_in_zone_trigger(target_mission_no, pos_xz):
		mode = MODE_ACTIVE
		activated_no = target_mission_no
	elif (mode == MODE_TRANSIT or mode == MODE_FREEROAM) and garage_repair_ready:
		if player_hp < max_hp - 0.1 and WorldRules.is_in_garage_pad(pos_xz):
			garage_repair_ready = false
			repaired = true

	return {
		"preload_zones": preload_list,
		"activated_mission": activated_no,
		"garage_repaired": repaired,
		"mode": mode,
		"target_mission_no": target_mission_no,
	}


func complete_active_mission() -> Dictionary:
	if mode != MODE_ACTIVE:
		return {"next_mission_no": 0, "freeroam": mode == MODE_FREEROAM}
	var finished := target_mission_no
	completed_zones[finished] = true
	garage_repair_ready = true
	if finished < WorldRules.PLAYABLE_MISSION_COUNT:
		target_mission_no = finished + 1
		mode = MODE_TRANSIT
		return {
			"completed_mission_no": finished,
			"next_mission_no": target_mission_no,
			"freeroam": false,
		}
	mode = MODE_FREEROAM
	return {
		"completed_mission_no": finished,
		"next_mission_no": 0,
		"freeroam": true,
	}


func restart_checkpoint() -> Dictionary:
	var cp_no := clampi(target_mission_no, 1, WorldRules.PLAYABLE_MISSION_COUNT)
	var cfg := WorldRules.get_zone_config(cp_no)
	if mode == MODE_FREEROAM:
		mode = MODE_ACTIVE
		completed_zones.erase(cp_no)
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
	if mode == MODE_FREEROAM:
		var next_no := mini(WorldRules.PLAYABLE_MISSION_COUNT + 1, WorldRules.TOTAL_ZONE_COUNT)
		var next_cfg := WorldRules.get_zone_config(next_no)
		var next_wp := next_cfg["waypoint_xz"] as Vector2
		var bd_next := WorldRules.bearing_and_distance(pos_xz, fwd_xz, next_wp)
		return {
			"active": true,
			"mission_no": next_no,
			"title": String(next_cfg["title"]),
			"sector": String(next_cfg["sector"]),
			"world_xz": next_wp,
			"angle_deg": float(bd_next["angle_deg"]),
			"distance": float(bd_next["distance"]),
			"kind": "sector_teaser",
		}
	return {"active": false}
