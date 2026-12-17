class_name Mission
extends Node
## Unified-world mission manager: persistent per-zone landmarks, world scars, shared worm pool, and continuous radio story.

const PLAYER_MAX_HP := 100.0
const RADAR_MAX_RANGE := 60.0
const REPORT_RADIUS := 8.0
const RADIO_LINE_DURATION := 6.5
const RADIO_COMPLETE_DURATION := 7.0
const M2_TURRET_DAMAGE_MULT := 1.5
const MAX_SHARED_WORMS := 3

const GATE_POS_XZ := WorldRules.ZONE_RANCH_XZ
const FUNNEL_POS_XZ := WorldRules.M1_FUNNEL_XZ
const WORM_SPAWNS_M1_XZ: Array[Vector2] = [
	WorldRules.ZONE_RANCH_XZ + Vector2(10.0, -46.0),
	WorldRules.ZONE_RANCH_XZ + Vector2(24.0, -58.0),
	WorldRules.ZONE_RANCH_XZ + Vector2(14.0, -72.0),
]

const CAVE_ZONE_XZ := WorldRules.ZONE_CANYON_EAST_XZ
const M2_APPROACH_XZ := WorldRules.M2_APPROACH_XZ
const WORM_SPAWNS_M2_XZ: Array[Vector2] = [
	WorldRules.ZONE_CANYON_EAST_XZ + Vector2(-26.0, 24.0),
	WorldRules.ZONE_CANYON_EAST_XZ + Vector2(10.0, 22.0),
	WorldRules.ZONE_CANYON_EAST_XZ + Vector2(-22.0, -16.0),
]
const SLAB_REST_LOCAL := Vector3(0.0, 6.2, -2.8)
const SLAB_DROP_LOCAL := Vector3(0.0, -0.35, -3.2)

const STATION_POS_XZ := WorldRules.ZONE_SALT_FLATS_XZ
const M3_SPAWN_XZ := WorldRules.M3_APPROACH_XZ
const STATION_DOOR_OFFSET_Z := 4.55
const STATION_BLOCK_SIZE := Vector3(12.0, 5.0, 9.0)
const STATION_MAST_HEIGHT := 9.0
const WAVE_SPAWN_MIN_R := 66.0
const WAVE_SPAWN_MAX_R := 92.0

const M4_WORM_SPAWNS: Array[Vector2] = [
	WorldRules.ZONE_CANYON_XZ + Vector2(8.0, 9.0),
	WorldRules.ZONE_CANYON_XZ + Vector2(-9.0, -12.0),
]
const MAX_ACID_SPIT_FX := 6
const MAX_ACID_POOL_FX := 8
const DECOY_MODEL_PATH := "res://assets/models/vibro_decoy.glb"
const MAX_ACTIVE_DECOYS := 2
const MAX_TRAIL_MARKS := 96
const TRAIL_STEP_DIST := 1.65
const TRAIL_LIFE_SEC := 7.5
const M5_WORM_SPAWNS: Array[Vector2] = [
	MineRules.GENERATOR_XZ + Vector2(14.0, -12.0),
	MineRules.GENERATOR_XZ + Vector2(-14.0, 10.0),
	MineRules.GENERATOR_XZ + Vector2(10.0, 16.0),
]
const INSPECT_STATE_HIDDEN := "hidden"
const INSPECT_STATE_ACTIVE := "active"
const INSPECT_STATE_SCANNING := "scanning"
const INSPECT_STATE_DONE := "done"
const INSPECT_COLOR_ACTIVE := Color(0.24, 0.90, 1.0, 0.84)
const INSPECT_COLOR_SCAN := Color(0.32, 1.0, 0.72, 0.92)

var worms: Array[Dictionary] = []
var player_hp := PLAYER_MAX_HP
var failed := false
var completed := false
var active := false

var _mission_no := 1
var _track: DesertTrack
var _world_parent: Node3D
var _zones_container: Node3D
var _worms_root: Node3D
var _hub_root: Node3D
var _garage_ring: MeshInstance3D
var _zone_roots: Dictionary = {}
var _visuals: Array[WormVisual] = []
var _radio_queue: Array[Dictionary] = []
var _radio_text := ""
var _radio_speaker := ""
var _radio_body := ""
var _radio_clip_id := ""
var _radio_timer := 0.0
var _radio_duration := RADIO_LINE_DURATION
var _radio_paused := false
var _radio_player: AudioStreamPlayer
var _elapsed := 0.0

var _report_ring: MeshInstance3D
var _m1_probe_node: MeshInstance3D
var _m1_probe_base_pos := Vector3.ZERO
var _m1_probe_beacon_mat: StandardMaterial3D
var _m1_probe_light: OmniLight3D
var _m1_probe_pulse_ring: MeshInstance3D
var _m1_probe_pulse_mat: StandardMaterial3D
var _m1_probe_activated := false
var _inspect_points: Dictionary = {}
var _story_state: Dictionary = {}
var _story_step_info: Dictionary = {}
var _epilogue_state: Dictionary = {}
var _epilogue_step_info: Dictionary = {}
var _cave_root: Node3D
var _cave_slab: MeshInstance3D
var _cave_zone_pos := Vector3.ZERO
var _clutch_glow_light: OmniLight3D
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

var _m4_root: Node3D
var _m4_barricade: MeshInstance3D
var _m4_barricade_base_y := 0.0
var _m4_blockade_pos := Vector3.ZERO
var _m4_bomb_positions: Array[Vector3] = []
var _m4_bomb_rings: Array[MeshInstance3D] = []
var _m4_bomb_ring_mats: Array[StandardMaterial3D] = []
var _m4_bomb_meshes: Array[MeshInstance3D] = []
var _m4_bomb_mats: Array[StandardMaterial3D] = []
var _m4_bombs: Array[Dictionary] = []
var _m4_bomb_state_hud := BombRules.STATE_IDLE
var _m4_bombs_placed_count := 0
var _m4_one_bomb_announced := false
var _m4_both_armed_announced := false
var _m4_crater_ring: MeshInstance3D
var _m4_blast_light: OmniLight3D
var _m4_blast_dust: GPUParticles3D
var _m4_barricade_tween: Tween
var _m4_flash_tween: Tween
var _acid_spits: Array[Dictionary] = []
var _acid_pools: Array[Dictionary] = []
var _acid_spit_fx: Array[MeshInstance3D] = []
var _acid_pool_fx: Array[MeshInstance3D] = []
var _acid_pool_sfx_timer := 0.0
var _decoys: Array[Dictionary] = []
var _decoy_cooldown := 0.0
var _decoy_seq := 0
var _decoy_nodes: Array[Dictionary] = []

var _trail_mm: MultiMeshInstance3D
var _trail_pos: PackedVector3Array = PackedVector3Array()
var _trail_yaw: PackedFloat32Array = PackedFloat32Array()
var _trail_life: PackedFloat32Array = PackedFloat32Array()
var _trail_head := 0
var _trail_last_by_worm: Dictionary = {}

var _m5_root: Node3D
var _m5_generator: Dictionary = MineRules.make_generator()
var _m5_gen_pos := Vector3.ZERO
var _m5_gen_mesh: MeshInstance3D
var _m5_gen_wreck: MeshInstance3D
var _m5_gen_light: OmniLight3D
var _m5_crater_ring: MeshInstance3D
var _m5_blast_light: OmniLight3D
var _m5_blast_dust: GPUParticles3D
var _m5_flash_tween: Tween
var _m5_turret_targets: Array[Dictionary] = []

var _m6_root: Node3D
var _m6_stage := BossRules.STAGE_GUARDS
var _m6_guard_state: Dictionary = BossRules.make_guard_state()
var _m6_boss_alert := "listening"
var _m6_boss_hp := BossRules.BOSS_HP
var _m6_nest_pos := Vector3.ZERO
var _m6_bomb_pos := Vector3.ZERO
var _m6_nest_mesh: MeshInstance3D
var _m6_nest_collapsed: MeshInstance3D
var _m6_nest_light: OmniLight3D
var _m6_bomb_zone_ring: MeshInstance3D
var _m6_bomb_mesh: MeshInstance3D
var _m6_bomb_mat: StandardMaterial3D
var _m6_bomb: Dictionary = BombRules.make_bomb()
var _m6_crater_ring: MeshInstance3D
var _m6_blast_light: OmniLight3D
var _m6_blast_dust: GPUParticles3D
var _m6_flash_tween: Tween
var _outro_active := false
var _outro_timer := 0.0
var _just_won_pending := false
var _victory_ready := false

var _contract_root: Node3D
var _contract_site: Dictionary = {}
var _contract_center_pos := Vector3.ZERO
var _contract_approach_xz := Vector2.ZERO
var _contract_bomb: Dictionary = BombRules.make_bomb()
var _contract_recon_progress := 0.0
var _contract_defense_timer := 0.0
var _contract_station_hp := StationRules.STATION_HP
var _contract_too_loud := false
var _contract_notice_toast := ""
const CONTRACT_ZONE_ID := 100

var _cargo_pickups: Array[Dictionary] = []
var _cargo_pickup_seq := 0
var _dropped_worm_ids: Dictionary = {}
var _cargo_toast := ""
var _cargo_toast_t := 0.0
var _director: Dictionary = DirectorRules.make_state({}, 1, 3, 0, false)
var _director_kills := 0


func start_world_campaign(
	track: DesertTrack,
	world_parent: Node3D,
	campaign: CampaignRules,
	announce_dispatch: bool = true
) -> void:
	cleanup()
	_init_shared_roots(track, world_parent)
	player_hp = _max_hp(campaign)
	_mission_no = 1
	active = false
	completed = false
	failed = false
	_reset_story_director()
	ensure_zone_built(1, campaign)
	_hide_all_worms()
	if announce_dispatch:
		_queue_dialog_beat("campaign_dispatch", RADIO_LINE_DURATION)


func start_debug_mission(
	track: DesertTrack,
	world_parent: Node3D,
	campaign: CampaignRules,
	mission_no: int
) -> void:
	cleanup()
	_init_shared_roots(track, world_parent)
	player_hp = _max_hp(campaign)
	_reset_story_director()
	for zno in range(1, mission_no + 1):
		ensure_zone_built(zno, campaign)
		if zno < mission_no:
			_apply_zone_scar(zno)
	activate_zone(mission_no, campaign)


func ensure_zone_built(zone_no: int, campaign: CampaignRules) -> void:
	if _zone_roots.has(zone_no) or _zones_container == null:
		return
	var zroot := Node3D.new()
	zroot.name = "ZoneProps_%d" % zone_no
	_zones_container.add_child(zroot)
	_zone_roots[zone_no] = zroot

	if zone_no == 6:
		_build_mission6(zroot)
	elif zone_no == 5:
		_build_mission5(zroot)
	elif zone_no == 4:
		_build_mission4(zroot)
	elif zone_no == 3:
		_build_mission3(zroot)
	elif zone_no == 2:
		_build_mission2(zroot)
	else:
		_build_mission1(zroot)

	if campaign != null:
		campaign.mark_zone_built(zone_no)
		if bool(campaign.completed_zones.get(zone_no, false)):
			_apply_zone_scar(zone_no)


func start_contract_transit(
	track: DesertTrack,
	world_parent: Node3D,
	campaign: CampaignRules,
	contract: Dictionary
) -> void:
	if _zones_container == null:
		cleanup()
		_init_shared_roots(track, world_parent)
	else:
		_clear_contract_zone()
		_clear_radio_state()
	player_hp = _max_hp(campaign)
	failed = false
	completed = false
	active = false
	_mission_no = 0
	_hide_all_worms()
	worms.clear()

	_contract_root = Node3D.new()
	_contract_root.name = "ContractZone"
	_zones_container.add_child(_contract_root)

	var arch := String(contract.get("archetype", ContractRules.ARCH_CLEAR))
	var center_xz := contract.get("center_xz", WorldRules.ZONE_RANCH_XZ) as Vector2
	var sp_cfg := contract.get("site_params", {}) as Dictionary
	_contract_approach_xz = sp_cfg.get("approach_xz", center_xz + Vector2(0.0, 44.0)) as Vector2
	_contract_center_pos = Vector3(center_xz.x, _sample_y(center_xz.x, center_xz.y), center_xz.y)
	_contract_site = build_contract_site(arch, center_xz, _contract_root, CONTRACT_ZONE_ID)
	var b_ring := _contract_site.get("bomb_zone_ring", null) as MeshInstance3D
	if b_ring != null:
		b_ring.visible = true
	var r_ring := _contract_site.get("report_ring", null) as MeshInstance3D
	if r_ring != null:
		r_ring.visible = false
	_contract_bomb = BombRules.make_bomb()
	_bomb_progress = 0.0
	_bomb_fuse_remaining = 0.0
	_contract_recon_progress = 0.0
	_contract_defense_timer = ContractRules.DEFENSE_HOLD_SEC
	_contract_station_hp = StationRules.STATION_HP
	_contract_too_loud = false
	_contract_notice_toast = ""
	var c_rules := contract.get("rules", {}) as Dictionary
	_reset_contract_director(arch, c_rules, int(c_rules.get("worm_count", 3)))
	var ztitle := String(contract.get("zone_title", ""))
	var atitle := String(contract.get("archetype_title", "Контракт"))
	var reward := int(contract.get("reward", 0))
	_queue_radio_entry("rhonda", "Заказ принят: %s (%s). Награда %d кр. Выезжай по маяку." % [atitle, ztitle, reward], RADIO_LINE_DURATION)


func _clear_contract_zone() -> void:
	if _contract_root != null and is_instance_valid(_contract_root):
		var parent := _contract_root.get_parent()
		if parent != null:
			parent.remove_child(_contract_root)
		_contract_root.queue_free()
	_contract_root = null
	_contract_site.clear()
	_contract_bomb = BombRules.make_bomb()
	_contract_recon_progress = 0.0
	_contract_defense_timer = 0.0
	_contract_station_hp = StationRules.STATION_HP
	_contract_too_loud = false
	if _track != null:
		_track.clear_zone_obstacles(CONTRACT_ZONE_ID)


func _activate_contract(campaign: CampaignRules) -> void:
	if campaign == null or campaign.active_contract.is_empty():
		return
	var c := campaign.active_contract
	var arch := String(c.get("archetype", ContractRules.ARCH_CLEAR))
	var rules := c.get("rules", {}) as Dictionary
	var center_xz := c.get("center_xz", Vector2.ZERO) as Vector2
	active = true
	completed = false
	failed = false
	_acid_spits.clear()
	_acid_pools.clear()
	_sync_m4_acid_fx()
	_dropped_worm_ids.clear()
	_contract_bomb = BombRules.make_bomb()
	_bomb_progress = 0.0
	_bomb_fuse_remaining = 0.0
	_contract_recon_progress = 0.0
	_contract_defense_timer = ContractRules.DEFENSE_HOLD_SEC
	_contract_station_hp = StationRules.STATION_HP
	_contract_too_loud = false
	var wlist := build_contract_worms(
		center_xz,
		int(rules.get("worm_count", 3)),
		float(rules.get("spitter_share", 0.25)),
		float(rules.get("worm_hp_mult", 1.0)),
		int(rules.get("elite_count", 0))
	)
	_reset_contract_director(arch, rules, wlist.size())
	_spawn_worm_batch(wlist)
	var b_ring := _contract_bomb_ring()
	if b_ring != null:
		b_ring.visible = (arch == ContractRules.ARCH_BOMB or arch == ContractRules.ARCH_NEST)
	var b_mesh := _contract_site.get("bomb_mesh", null) as MeshInstance3D
	if b_mesh != null:
		b_mesh.visible = false
	_queue_radio_entry("val", "%s · зона на связи! %s" % [String(c.get("zone_short", "Сектор")), String(c.get("objective_hint", ""))], RADIO_LINE_DURATION)


func activate_zone(mission_no: int, campaign: CampaignRules) -> void:
	ensure_zone_built(mission_no, campaign)
	_mission_no = mission_no
	active = true
	completed = false
	failed = false
	_reset_zone_gameplay(mission_no, false)


func restart_active_zone(campaign: CampaignRules) -> void:
	player_hp = _max_hp(campaign)
	failed = false
	completed = false
	_outro_active = false
	_outro_timer = 0.0
	_just_won_pending = false
	_victory_ready = false
	_clear_contract_zone()
	_contract_notice_toast = ""
	_dropped_worm_ids.clear()
	_reset_story_director()
	if failed and campaign != null:
		_clear_cargo_pickups()
	active = campaign != null and campaign.mode == CampaignRules.MODE_ACTIVE
	_mission_no = campaign.target_mission_no if campaign != null else _mission_no
	_clear_radio_state()
	if campaign != null and campaign.mode == CampaignRules.MODE_CLEANUP:
		if worms.is_empty():
			_spawn_cleanup_stragglers()
		else:
			for wi in worms.size():
				if not bool(worms[wi].get("dead", false)):
					worms[wi]["phase"] = WormRules.PHASE_DORMANT
		return
	if campaign != null and campaign.mode == CampaignRules.MODE_EPILOGUE:
		_hide_all_worms()
		worms.clear()
		_start_epilogue_report(false)
		return
	if campaign != null and campaign.mode == CampaignRules.MODE_FREEROAM:
		_hide_all_worms()
		worms.clear()
		return
	if campaign != null and campaign.is_contract_mode():
		if _contract_root == null and _zones_container != null:
			start_contract_transit(_track, _world_parent, campaign, campaign.active_contract)
		_activate_contract(campaign)
		return
	_epilogue_state.clear()
	_epilogue_step_info.clear()
	_set_inspect_point_state("epilogue_hq", INSPECT_STATE_HIDDEN)
	if active:
		ensure_zone_built(_mission_no, campaign)
		_reset_zone_gameplay(_mission_no, true)
	else:
		_hide_all_worms()


func _exit_tree() -> void:
	_clear_radio_state()
	if _radio_player != null and is_instance_valid(_radio_player):
		remove_child(_radio_player)
		_radio_player.free()
		_radio_player = null


func set_radio_paused(paused: bool) -> void:
	_radio_paused = paused
	if _radio_player != null:
		_radio_player.stream_paused = paused


func is_outro_active() -> bool:
	return _outro_active


func skip_outro() -> void:
	if not _outro_active:
		return
	_finish_outro()


func consume_victory_prompt() -> bool:
	if not _victory_ready:
		return false
	_victory_ready = false
	return true


func _finish_outro() -> void:
	_outro_active = false
	_outro_timer = BossRules.OUTRO_DURATION
	_clear_radio_state()
	if _just_won_pending:
		_just_won_pending = false
		_victory_ready = true


func ping_next_goal_radio(campaign: CampaignRules, buggy_pos: Vector3, buggy_fwd: Vector3) -> void:
	if campaign == null:
		return
	var pos2 := Vector2(buggy_pos.x, buggy_pos.z)
	var fwd2 := Vector2(buggy_fwd.x, buggy_fwd.z)
	var wp := campaign.get_transit_waypoint(pos2, fwd2)
	if not bool(wp.get("active", false)):
		return
	var title := String(wp.get("title", ""))
	var sector := String(wp.get("sector", ""))
	var dist := roundi(float(wp.get("distance", 0.0)))
	var body := ""
	if String(wp.get("kind", "zone")) == "sector_teaser":
		body = "Сектор «%s» (%d м) откроется в финальном выезде — глушилка снята, дорога на карьер открыта!" % [sector, dist]
	elif String(wp.get("kind", "zone")) == "cleanup":
		body = "Финальная зачистка: добей оторвавшихся особей по красным меткам на компасе и карте [M]."
	else:
		body = "Следующая цель уже на ободке радара: %s (%s, %d м)." % [title, sector, dist]
	_clear_radio_state()
	_play_radio_entry("rhonda", body, RADIO_LINE_DURATION)


func advance_radio() -> bool:
	if _radio_body.is_empty() and _radio_queue.is_empty():
		return false
	if _radio_player != null:
		_radio_player.stop()
	if _radio_queue.is_empty():
		_radio_text = ""
		_radio_speaker = ""
		_radio_body = ""
		_radio_clip_id = ""
		_radio_timer = 0.0
		return true
	var nxt: Dictionary = _radio_queue.pop_front()
	_play_radio_entry(
		String(nxt["speaker"]),
		String(nxt["body"]),
		float(nxt["duration"]),
		String(nxt.get("clip_id", ""))
	)
	return true


func _clear_radio_state() -> void:
	_radio_queue.clear()
	_radio_text = ""
	_radio_speaker = ""
	_radio_body = ""
	_radio_clip_id = ""
	_radio_timer = 0.0
	_radio_duration = RADIO_LINE_DURATION
	_radio_paused = false
	if _radio_player != null:
		_radio_player.stop()
		_radio_player.stream = null


func cleanup() -> void:
	for tw: Tween in [_slab_tween, _flash_tween, _m4_barricade_tween, _m4_flash_tween, _m5_flash_tween, _m6_flash_tween]:
		if tw != null and tw.is_valid():
			tw.kill()
	_slab_tween = null
	_flash_tween = null
	_m4_barricade_tween = null
	_m4_flash_tween = null
	_m5_flash_tween = null
	_m6_flash_tween = null

	worms.clear()
	_visuals.clear()
	_zone_roots.clear()
	_prev_worm_positions.clear()
	_worm_headings.clear()
	_acid_spits.clear()
	_acid_pools.clear()
	_acid_spit_fx.clear()
	_acid_pool_fx.clear()
	_acid_pool_sfx_timer = 0.0
	_decoys.clear()
	_decoy_cooldown = 0.0
	_decoy_seq = 0
	_decoy_nodes.clear()
	_clear_radio_state()
	completed = false
	failed = false
	active = false

	_report_ring = null
	_m1_probe_node = null
	_m1_probe_base_pos = Vector3.ZERO
	_m1_probe_beacon_mat = null
	_m1_probe_light = null
	_m1_probe_pulse_ring = null
	_m1_probe_pulse_mat = null
	_m1_probe_activated = false
	_inspect_points.clear()
	_story_state.clear()
	_story_step_info.clear()
	_epilogue_state.clear()
	_epilogue_step_info.clear()
	_garage_ring = null
	_cave_root = null
	_cave_slab = null
	_clutch_glow_light = null
	_bomb_zone_ring = null
	_bomb_mesh = null
	_bomb_mat = null
	_crater_ring = null
	_blast_light = null
	_blast_dust = null
	_station_root = null
	_station_beacon_mat = null
	_door_ring = null
	_door_ring_mat = null
	_m4_root = null
	_m4_barricade = null
	_m4_bomb_positions.clear()
	_m4_bomb_rings.clear()
	_m4_bomb_ring_mats.clear()
	_m4_bomb_meshes.clear()
	_m4_bomb_mats.clear()
	_m4_bombs.clear()
	_m4_bomb_state_hud = BombRules.STATE_IDLE
	_m4_bombs_placed_count = 0
	_m4_one_bomb_announced = false
	_m4_both_armed_announced = false
	_m4_crater_ring = null
	_m4_blast_light = null
	_m4_blast_dust = null
	_trail_mm = null
	_trail_last_by_worm.clear()
	_m5_root = null
	_m5_generator = MineRules.make_generator()
	_m5_gen_mesh = null
	_m5_gen_wreck = null
	_m5_gen_light = null
	_m5_crater_ring = null
	_m5_blast_light = null
	_m5_blast_dust = null
	_m5_turret_targets.clear()
	_m6_root = null
	_m6_stage = BossRules.STAGE_GUARDS
	_m6_guard_state = BossRules.make_guard_state()
	_m6_boss_alert = "listening"
	_m6_boss_hp = BossRules.BOSS_HP
	_m6_nest_mesh = null
	_m6_nest_collapsed = null
	_m6_nest_light = null
	_m6_bomb_zone_ring = null
	_m6_bomb_mesh = null
	_m6_bomb_mat = null
	_m6_bomb = BombRules.make_bomb()
	_m6_crater_ring = null
	_m6_blast_light = null
	_m6_blast_dust = null
	_outro_active = false
	_outro_timer = 0.0
	_just_won_pending = false
	_victory_ready = false
	_clear_contract_zone()
	_contract_notice_toast = ""
	_clear_cargo_pickups()
	_cargo_toast = ""
	_cargo_toast_t = 0.0
	_reset_story_director()

	for container: Node3D in [_zones_container, _worms_root, _hub_root]:
		if container != null and is_instance_valid(container):
			var parent := container.get_parent()
			if parent != null:
				parent.remove_child(container)
			container.queue_free()
	_zones_container = null
	_worms_root = null
	_hub_root = null

	if _track != null:
		_track.clear_mission_obstacles()


func update(
	delta: float,
	buggy_pos: Vector3,
	buggy_fwd: Vector3,
	speed: float,
	boosting: bool,
	input: InputController,
	campaign: CampaignRules = null
) -> Dictionary:
	_elapsed += delta
	_step_radio(delta)

	var max_hp := _max_hp(campaign)
	var step_events := {}
	if campaign != null and not _outro_active:
		var pos2 := Vector2(buggy_pos.x, buggy_pos.z)
		step_events = campaign.step_position(pos2, player_hp, max_hp)
		for zno: int in step_events.get("preload_zones", []):
			ensure_zone_built(zno, campaign)
		var act_no := int(step_events.get("activated_mission", 0))
		if act_no > 0:
			activate_zone(act_no, campaign)
		if bool(step_events.get("activated_contract", false)):
			_activate_contract(campaign)
		var rep := step_events.get("reported_contract", {}) as Dictionary
		var repaired := bool(step_events.get("garage_repaired", false))
		if not rep.is_empty():
			player_hp = _max_hp(campaign)
			_decoy_cooldown = 0.0
			active = false
			completed = false
			_hide_all_worms()
			worms.clear()
			_clear_contract_zone()
			var r_val := int(rep.get("reward", 0))
			var tot := int(rep.get("credits_total", 0))
			_contract_notice_toast = "Контракт закрыт: +%d кр. (счёт: %d кр.)" % [r_val, tot]
			_queue_radio_entry("earl", "Отчёт принят, Барсук! +%d кр., на счёте %d кр. На доске новые заказы ([E])." % [r_val, tot], RADIO_LINE_DURATION)
			if input != null:
				input.rumble(0.22, 0.42, 0.18)
		elif repaired:
			player_hp = _max_hp(campaign)
			_decoy_cooldown = 0.0
			_queue_dialog_beat("garage_repair", RADIO_LINE_DURATION)
			if input != null:
				input.rumble(0.20, 0.35, 0.16)
		var sold := step_events.get("cargo_delivered", {}) as Dictionary
		if int(sold.get("earned", 0)) > 0:
			var s_earn := int(sold.get("earned", 0))
			var s_cnt := int(sold.get("items_sold", 0))
			var s_tot := int(sold.get("credits", campaign.credits))
			_cargo_toast = "Груз сдан (%d): +%d кр. · счёт %d кр." % [s_cnt, s_earn, s_tot]
			_cargo_toast_t = 3.6
			if rep.is_empty() and not repaired:
				_queue_radio_entry("earl", "Трофеи приняты, Барсук! +%d кр., всего %d кр. Загляни в мастерскую ([E])." % [s_earn, s_tot], RADIO_LINE_DURATION)
			if input != null:
				input.rumble(0.18, 0.32, 0.14)

	if _outro_active:
		_outro_timer += delta
		var radio_done := not _is_radio_busy()
		if _outro_timer >= BossRules.OUTRO_DURATION and (radio_done or _outro_timer >= 45.0):
			_finish_outro()

	_update_hub_and_scars_visuals(campaign)
	_step_decoys_logic(delta, buggy_pos, buggy_fwd, input)
	_sync_turret_targets_in()

	var is_contract := campaign != null and campaign.is_contract_mode()
	var c_rules := campaign.active_contract.get("rules", {}) as Dictionary if is_contract else {}
	var fx := CargoRules.hold_effects(campaign.cargo_hold, campaign.earl_upgrades) if campaign != null else CargoRules.hold_effects(CargoRules.make_hold(), {})
	var noise := WormRules.noise_radius(speed, boosting) * WorldRules.tunnel_noise_multiplier(buggy_pos.x, buggy_pos.z)
	if is_contract:
		noise *= float(c_rules.get("noise_mult", 1.0))
	if campaign != null:
		noise *= float(fx["noise_mult"])
	var bump_positions: Dictionary = {}
	var just_hit := false
	var just_exploded := false
	var just_completed_no := 0
	_snapshot_worm_positions()

	var cleanup_combat := not _outro_active and campaign != null and campaign.mode == CampaignRules.MODE_CLEANUP
	var heat_spd_mult := DirectorRules.worm_speed_mult(int(_director.get("tier", 0))) if (active or cleanup_combat) else 1.0
	if active and is_contract and not failed:
		var spd_mult := float(c_rules.get("worm_speed_mult", 1.0)) * heat_spd_mult
		just_hit = _step_contract_worms(delta * spd_mult, buggy_pos, speed, boosting, noise, c_rules, input, campaign)
		if not _acid_spits.is_empty() or not _acid_pools.is_empty():
			if _step_m4_acid(delta, buggy_pos, input, campaign):
				just_hit = true
	elif active and not failed:
		if _mission_no == 6:
			just_hit = _step_mission6_combat(delta, buggy_pos, speed, boosting, noise, input, campaign)
		elif _mission_no == 3:
			just_hit = _step_mission3(delta, buggy_pos, speed, input, campaign)
		else:
			just_hit = _step_standard_worms(delta * heat_spd_mult, buggy_pos, speed, boosting, noise, input, campaign)
		if _mission_no == 4 or _mission_no == 6 or not _acid_spits.is_empty() or not _acid_pools.is_empty():
			if _step_m4_acid(delta, buggy_pos, input, campaign):
				just_hit = true
	elif cleanup_combat and not failed:
		just_hit = _step_standard_worms(delta * heat_spd_mult, buggy_pos, speed, boosting, noise, input, campaign)
		if _step_m4_acid(delta, buggy_pos, input, campaign):
			just_hit = true

	_update_worm_headings()
	_poll_solo_worm_kills()
	_step_cargo_pickups(delta, buggy_pos, input, campaign)
	_sync_worm_visuals(delta, buggy_pos, bump_positions)
	_sync_m4_acid_fx()
	_sync_decoy_fx()
	_step_sand_trails(delta)

	var alive_count := _count_alive_worms()
	var epilogue_active := not _outro_active and campaign != null and campaign.mode == CampaignRules.MODE_EPILOGUE
	if cleanup_combat and not failed:
		_step_finale_cleanup(alive_count, campaign, input)
	elif epilogue_active and not failed:
		_step_epilogue(delta, buggy_pos, speed, input, campaign)
	elif active and is_contract and not failed:
		var c_res := _step_contract_active(delta, buggy_pos, speed, noise, alive_count, input, campaign)
		just_exploded = bool(c_res.get("exploded", false))
		if bool(c_res.get("blast_hit", false)):
			just_hit = true
	elif active:
		if _mission_no == 6:
			var m6_res := _step_mission6_bomb(delta, buggy_pos, speed, input, campaign)
			just_exploded = bool(m6_res["exploded"])
			if bool(m6_res["blast_hit"]):
				just_hit = true
		elif _mission_no == 5:
			var m5_res := _step_mission5(delta, buggy_pos, speed, alive_count, input, campaign)
			just_exploded = bool(m5_res["exploded"])
			if bool(m5_res["blast_hit"]):
				just_hit = true
		elif _mission_no == 4:
			var m4_res := _step_mission4(delta, buggy_pos, speed, alive_count, input, campaign)
			just_exploded = bool(m4_res["exploded"])
			if bool(m4_res["blast_hit"]):
				just_hit = true
		elif _mission_no == 2:
			var m2_res := _step_mission2(delta, buggy_pos, speed, alive_count, input, campaign)
			just_exploded = bool(m2_res["exploded"])
			if bool(m2_res["blast_hit"]):
				just_hit = true
		elif _mission_no == 1:
			_step_mission1(delta, alive_count, buggy_pos, speed, input)

		alive_count = _count_alive_worms()
		if completed and campaign != null and campaign.mode == CampaignRules.MODE_ACTIVE:
			just_completed_no = _mission_no
			_on_campaign_mission_finished(just_completed_no, campaign)

	if (active or cleanup_combat) and not failed and not _outro_active and not completed:
		_step_solo_director(delta, noise, buggy_pos, is_contract, c_rules)

	var jam := MineRules.jam_level(_m5_generator) if (active and not is_contract and _mission_no == 5) else 0.0
	var base_radar_range := float(c_rules.get("radar_range_m", RADAR_MAX_RANGE)) if is_contract else RADAR_MAX_RANGE
	if is_contract:
		jam = clampf(float(c_rules.get("jam_level", 0.0)), 0.0, 1.0)
	var eff_radar_range := MineRules.active_radar_range(jam, base_radar_range)
	var pings := WormRules.radar_pings(worms, buggy_pos, buggy_fwd, base_radar_range)
	_attach_ping_headings(pings, buggy_fwd)
	pings = MineRules.apply_radar_jam(pings, jam, _elapsed)
	var buggy_pos2 := Vector2(buggy_pos.x, buggy_pos.z)
	var buggy_fwd2 := Vector2(buggy_fwd.x, buggy_fwd.z)
	var waypoint := campaign.get_transit_waypoint(buggy_pos2, buggy_fwd2) if campaign != null else {"active": false}
	var st_id := String(_story_step_info.get("stage_id", ""))
	var m2_done := (campaign != null and bool(campaign.completed_zones.get(2, false))) or (_mission_no == 2 and completed)
	var m3_done := (campaign != null and bool(campaign.completed_zones.get(3, false))) or (_mission_no == 3 and (completed or st_id == "m3_debrief"))
	var m4_done := (campaign != null and campaign.has_armor_upgrade()) or (_mission_no == 4 and (completed or st_id == "m4_intercept"))
	var m5_done := (campaign != null and campaign.has_geotec_upgrade()) or (_mission_no == 5 and (completed or st_id == "m5_debrief"))
	max_hp = _max_hp(campaign)
	var bomb_st := _m4_bomb_state_hud if (not is_contract and _mission_no == 4) else String((_contract_bomb if is_contract else (_m6_bomb if _mission_no == 6 else _bomb)).get("state", BombRules.STATE_IDLE))
	var nav_payload := _build_navigation_payload(buggy_pos2, buggy_fwd2, alive_count, bomb_st, max_hp, m4_done, waypoint, campaign)
	var objective_str := _current_objective(alive_count, buggy_pos, campaign, waypoint)
	var turret_targets := _build_turret_targets(bump_positions)
	var reward_dmg := (MineRules.M5_TURRET_DAMAGE_MULT if m5_done else (M2_TURRET_DAMAGE_MULT if m2_done else 1.0)) * float(fx["turret_dmg_mult"])
	var boost_cd_mult := (MineRules.M5_BOOST_COOLDOWN_MULT if m5_done else 1.0) * float(fx["boost_cd_mult"])

	var sp_title := DialogRules.speaker_title(_radio_speaker)
	sp_title = MineRules.glitch_speaker_title(sp_title, jam, _elapsed)
	var outro_cam := BossRules.sample_outro_camera(_outro_timer) if _outro_active else {}
	var is_epilogue_mode := campaign != null and campaign.mode == CampaignRules.MODE_EPILOGUE
	var active_story_info := _epilogue_step_info if is_epilogue_mode else _story_step_info

	return {
		"mission_no": _mission_no,
		"mission_title": _hud_title(campaign),
		"campaign_mode": campaign.mode if campaign != null else CampaignRules.MODE_ACTIVE,
		"worms": worms,
		"turret_targets": turret_targets,
		"bump_positions": bump_positions,
		"pings": pings,
		"waypoint": waypoint,
		"max_range": eff_radar_range,
		"radar_jam": jam,
		"m5_generator_hp": float(_m5_generator.get("hp", 0.0)),
		"m5_generator_max_hp": float(_m5_generator.get("max_hp", MineRules.GENERATOR_HP)),
		"m5_generator_destroyed": bool(_m5_generator.get("destroyed", false)),
		"noise_radius": noise,
		"player_hp": player_hp,
		"player_max_hp": max_hp,
		"worms_alive": alive_count,
		"worms_total": worms.size(),
		"objective": objective_str,
		"nav_markers": nav_payload["nav_markers"],
		"player_heading_deg": nav_payload["player_heading_deg"],
		"map_state": _make_map_state(nav_payload, buggy_pos2, max_hp, m4_done, objective_str, campaign),
		"notice": _radio_text,
		"radio_speaker": _radio_speaker,
		"radio_speaker_title": sp_title,
		"radio_body": _radio_body,
		"radio_clip_id": _radio_clip_id,
		"radio_playing": _radio_player != null and _radio_player.playing,
		"radio_progress": clampf(_radio_timer / maxf(_radio_duration, 0.1), 0.0, 1.0) if not _radio_body.is_empty() else 0.0,
		"radio_queue_remaining": _radio_queue.size(),
		"completed": completed,
		"failed": failed,
		"just_hit": just_hit,
		"just_exploded": just_exploded,
		"just_completed_mission": just_completed_no,
		"bomb_state": bomb_st,
		"bomb_progress": _bomb_progress,
		"bomb_fuse_remaining": _bomb_fuse_remaining,
		"m4_bombs_placed": _m4_bombs_placed_count,
		"m4_bombs_total": 2,
		"buggy_on_rock": active and ((_mission_no == 4 and WorldRules.is_buggy_on_rock(buggy_pos.x, buggy_pos.z)) or (_mission_no == 6 and _is_m6_rock_cover(buggy_pos.x, buggy_pos.z))),
		"damage_mult_reward": reward_dmg,
		"boost_cooldown_mult": boost_cd_mult,
		"station_hp": float(_station.get("hp", StationRules.STATION_HP)),
		"station_max_hp": float(_station.get("max_hp", StationRules.STATION_HP)),
		"wave_num": _current_wave_index + 1,
		"wave_total": StationRules.WAVE_SIZES.size(),
		"radar_upgrade": m3_done,
		"armor_upgrade": m4_done,
		"geotec_upgrade": m5_done,
		"decoys": _decoys,
		"decoy_pings": HudRules.relative_radar_pings(_decoys, buggy_pos, buggy_fwd, eff_radar_range),
		"decoy_cooldown": _decoy_cooldown,
		"decoy_max_cooldown": WormRules.DECOY_COOLDOWN,
		"decoy_active": not _decoys.is_empty(),
		"garage_repair_ready": campaign != null and campaign.garage_repair_ready and player_hp < max_hp - 0.1,
		"m6_stage": _m6_stage,
		"m6_guard_wave": mini(int(_m6_guard_state.get("wave", 1)), BossRules.GUARD_WAVE_SIZES.size()),
		"m6_guard_waves_total": BossRules.GUARD_WAVE_SIZES.size(),
		"m6_boss_hp": _m6_boss_hp,
		"m6_boss_max_hp": BossRules.BOSS_HP,
		"m6_boss_alert": _m6_boss_alert,
		"outro_active": _outro_active,
		"outro_camera": outro_cam,
		"cleanup_remaining": campaign.cleanup_remaining if campaign != null else 0,
		"cleanup_total": CampaignRules.CLEANUP_TOTAL,
		"campaign_won": campaign != null and campaign.campaign_won,
		"credits": campaign.credits if campaign != null else 0,
		"contracts_completed": campaign.contracts_completed if campaign != null else 0,
		"contract_archetype": String(campaign.active_contract.get("archetype", "")) if is_contract else "",
		"contract_recon_progress": _contract_recon_progress,
		"contract_defense_remaining": _contract_defense_timer,
		"contract_station_hp": _contract_station_hp,
		"contract_too_loud": _contract_too_loud,
		"contract_reward": int(campaign.active_contract.get("reward", 0)) if is_contract else 0,
		"last_contract_report": campaign.last_contract_report if campaign != null else {},
		"reported_contract": not (step_events.get("reported_contract", {}) as Dictionary).is_empty(),
		"cargo_weight_kg": float(fx["weight_kg"]),
		"cargo_capacity_kg": float(fx["capacity_kg"]),
		"cargo_value": int(fx["total_value"]),
		"cargo_items": int(fx["item_count"]),
		"cargo_heavy": bool(fx["heavy"]),
		"cargo_overloaded": bool(fx["overloaded"]),
		"cargo_speed_mult": float(fx["speed_mult"]),
		"cargo_noise_mult": float(fx["noise_mult"]),
		"cargo_toast": _cargo_toast,
		"cargo_pickups": _pickup_positions_payload(),
		"heat": float(_director.get("heat", 0.0)),
		"heat_tier": int(_director.get("tier", 0)),
		"heat_hunter": bool(_director.get("hunter_active", false)),
		"heat_label": DirectorRules.tier_label(int(_director.get("tier", 0))),
		"story_stage_id": String(active_story_info.get("stage_id", "")),
		"story_step_index": int(active_story_info.get("step_num", 0)),
		"story_steps_total": int(active_story_info.get("steps_total", 0)),
		"story_inspect_progress": float(active_story_info.get("progress", 0.0)),
		"story_inspecting": String(active_story_info.get("prompt_code", "")) == StoryRules.PROMPT_INSPECTING,
		"context_prompt": _context_prompt_code(buggy_pos, speed, bomb_st, campaign),
	}


func _context_prompt_code(
	buggy_pos: Vector3,
	speed: float,
	bomb_st: String,
	campaign: CampaignRules
) -> String:
	var code := ""
	if _outro_active:
		code = "skip_outro"
	elif failed:
		code = "restart"
	elif bomb_st == BombRules.STATE_PLACING:
		code = "placing_bomb"
	elif campaign != null and campaign.mode == CampaignRules.MODE_CONTRACT_ACTIVE:
		code = _contract_context_prompt_code(buggy_pos, speed, campaign)
	elif campaign != null and campaign.mode == CampaignRules.MODE_EPILOGUE and not String(_epilogue_step_info.get("prompt_code", "")).is_empty():
		code = String(_epilogue_step_info.get("prompt_code", ""))
	elif active and not completed and StoryRules.has_story_stages(_mission_no) and not String(_story_step_info.get("prompt_code", "")).is_empty():
		code = String(_story_step_info.get("prompt_code", ""))
	elif _is_in_unplanted_bomb_zone(buggy_pos):
		code = "stop_to_plant" if absf(speed) > BombRules.SAFE_SPEED else "place_bomb"
	elif campaign != null and not campaign.is_contract_mode() and WorldRules.is_in_garage_pad(Vector2(buggy_pos.x, buggy_pos.z)) and (campaign.mode == CampaignRules.MODE_FREEROAM or campaign.mode == CampaignRules.MODE_TRANSIT or campaign.mode == CampaignRules.MODE_CLEANUP):
		code = "open_contract_board"
	elif campaign != null and (campaign.mode == CampaignRules.MODE_TRANSIT or campaign.mode == CampaignRules.MODE_CONTRACT_TRANSIT or campaign.mode == CampaignRules.MODE_CONTRACT_RETURN):
		code = "transit_route"
	return code


func _contract_context_prompt_code(buggy_pos: Vector3, speed: float, campaign: CampaignRules) -> String:
	var arch := String(campaign.active_contract.get("archetype", ""))
	if arch == ContractRules.ARCH_RECON and _xz_distance(buggy_pos, _contract_center_pos) <= ContractRules.RECON_SCAN_RADIUS:
		return "recon_too_loud" if _contract_too_loud else "scan_recon"
	if (arch == ContractRules.ARCH_BOMB or arch == ContractRules.ARCH_NEST) and String(_contract_bomb.get("state", BombRules.STATE_IDLE)) == BombRules.STATE_IDLE and _xz_distance(buggy_pos, _contract_center_pos) <= BombRules.ZONE_RADIUS:
		return "stop_to_plant" if absf(speed) > BombRules.SAFE_SPEED else "place_bomb"
	return ""


func _is_in_unplanted_bomb_zone(buggy_pos: Vector3) -> bool:
	if not active or completed or failed:
		return false
	if _mission_no == 2:
		if String(_story_step_info.get("stage_id", "")) != "m2_plant_bomb":
			return false
		return String(_bomb.get("state", BombRules.STATE_IDLE)) == BombRules.STATE_IDLE and _xz_distance(buggy_pos, _cave_zone_pos) <= BombRules.ZONE_RADIUS
	if _mission_no == 4:
		if String(_story_step_info.get("stage_id", "")) != "m4_bombs_assault":
			return false
		for i in _m4_bombs.size():
			if i >= _m4_bomb_positions.size():
				continue
			if String(_m4_bombs[i].get("state", BombRules.STATE_IDLE)) == BombRules.STATE_IDLE and _xz_distance(buggy_pos, _m4_bomb_positions[i]) <= BombRules.ZONE_RADIUS:
				return true
		return false
	if _mission_no == 6 and _m6_stage == BossRules.STAGE_BOMB:
		return String(_m6_bomb.get("state", BombRules.STATE_IDLE)) == BombRules.STATE_IDLE and _xz_distance(buggy_pos, _m6_bomb_pos) <= BombRules.ZONE_RADIUS
	return false


func get_bump_positions() -> Dictionary:
	var out: Dictionary = {}
	for i in worms.size():
		if i < _visuals.size():
			out[String(worms[i]["id"])] = _visuals[i].get_bump_world_position()
	return out


func _nearest_alive_worm_xz(pos_xz: Vector2) -> Dictionary:
	var best_d2 := 1e12
	var best_xz := Vector2.ZERO
	var found := false
	for w in worms:
		if bool(w.get("dead", false)) or float(w.get("hp", WormRules.WORM_HP)) <= 0.0:
			continue
		var wp := w.get("pos", Vector3.ZERO) as Vector3
		var w2 := Vector2(wp.x, wp.z)
		var d2 := pos_xz.distance_squared_to(w2)
		if d2 < best_d2:
			best_d2 = d2
			best_xz = w2
			found = true
	return {"has": found, "pos_xz": best_xz}


func _build_navigation_payload(
	pos_xz: Vector2,
	fwd_xz: Vector2,
	alive_count: int,
	bomb_st: String,
	max_hp: float,
	m4_done: bool,
	waypoint: Dictionary,
	campaign: CampaignRules
) -> Dictionary:
	var near := _nearest_alive_worm_xz(pos_xz)
	var m4_list: Array[Dictionary] = []
	for i in _m4_bombs.size():
		var b_pos := _m4_bomb_positions[i] if i < _m4_bomb_positions.size() else Vector3.ZERO
		m4_list.append({
			"state": String(_m4_bombs[i].get("state", BombRules.STATE_IDLE)),
			"pos_xz": Vector2(b_pos.x, b_pos.z),
		})
	var camp_mode := campaign.mode if campaign != null else CampaignRules.MODE_ACTIVE
	var cleanup_targets: Array[Dictionary] = []
	if camp_mode == CampaignRules.MODE_CLEANUP:
		for w in worms:
			if bool(w.get("dead", false)) or float(w.get("hp", 0.0)) <= 0.0:
				continue
			var wp3 := w.get("pos", Vector3.ZERO) as Vector3
			cleanup_targets.append({
				"id": String(w.get("id", "")),
				"label": String(w.get("label", "Оторвавшаяся особь")),
				"short": String(w.get("cleanup_short", "ОСТАТОК")),
				"world_xz": Vector2(wp3.x, wp3.z),
			})
	var door_xz := Vector2(_station_door_pos.x, _station_door_pos.z)
	var stage_id := String(_story_step_info.get("stage_id", ""))
	var outside := _mission_no == 3 and active and stage_id == "m3_defend_waves" and pos_xz.distance_to(door_xz) > StationRules.LEASH_RADIUS
	var c_arch := String(campaign.active_contract.get("archetype", "")) if (campaign != null and campaign.is_contract_mode()) else ""
	var c_center := campaign.active_contract.get("center_xz", Vector2.ZERO) as Vector2 if (campaign != null and campaign.is_contract_mode()) else Vector2.ZERO
	var story_marker: Dictionary = {}
	if camp_mode == CampaignRules.MODE_ACTIVE and not completed and not failed and StoryRules.has_story_stages(_mission_no) and stage_id != "m4_bombs_assault" and stage_id != "m6_quarry_battle":
		story_marker = StoryRules.get_nav_marker(_story_state, {
			"bomb_state": bomb_st,
			"has_nearest_worm": bool(near["has"]),
			"nearest_worm_xz": near["pos_xz"],
			"outside_leash": outside,
			"station_door_xz": door_xz,
			"generator_destroyed": bool(_m5_generator.get("destroyed", false)),
		})
	var markers := NavigationRules.build_nav_markers({
		"mode": camp_mode,
		"mission_no": _mission_no,
		"target_mission_no": campaign.target_mission_no if campaign != null else _mission_no,
		"completed": completed,
		"failed": failed,
		"pos_xz": pos_xz,
		"fwd_xz": fwd_xz,
		"worms_alive": alive_count,
		"has_nearest_worm": bool(near["has"]),
		"nearest_worm_xz": near["pos_xz"],
		"bomb_state": bomb_st,
		"m4_bombs": m4_list,
		"outside_leash": outside,
		"station_door_xz": door_xz,
		"garage_repair_ready": campaign != null and campaign.garage_repair_ready,
		"player_hp": player_hp,
		"max_hp": max_hp,
		"m4_done": m4_done,
		"m5_generator_destroyed": bool(_m5_generator.get("destroyed", false)),
		"m6_stage": _m6_stage,
		"cleanup_targets": cleanup_targets,
		"waypoint": waypoint,
		"contract_archetype": c_arch,
		"contract_center_xz": c_center,
		"contract_approach_xz": _contract_approach_xz,
		"story_marker": story_marker,
	})
	return {
		"nav_markers": markers,
		"player_heading_deg": NavigationRules.heading_deg_from_fwd(fwd_xz),
		"m4_list": m4_list,
	}


func _make_map_state(
	nav_payload: Dictionary,
	pos_xz: Vector2,
	max_hp: float,
	m4_done: bool,
	objective_str: String,
	campaign: CampaignRules
) -> Dictionary:
	return {
		"player_xz": pos_xz,
		"player_heading_deg": float(nav_payload["player_heading_deg"]),
		"campaign_mode": campaign.mode if campaign != null else CampaignRules.MODE_ACTIVE,
		"active_mission_no": _mission_no,
		"target_mission_no": campaign.target_mission_no if campaign != null else _mission_no,
		"completed_zones": campaign.completed_zones.duplicate() if campaign != null else {},
		"m4_blockade_open": m4_done,
		"m5_generator_destroyed": bool(_m5_generator.get("destroyed", false)),
		"garage_repair_ready": campaign != null and campaign.garage_repair_ready and player_hp < max_hp - 0.1,
		"m4_bombs": nav_payload["m4_list"],
		"decoys": _decoys,
		"nav_markers": nav_payload["nav_markers"],
		"sector_title": _hud_title(campaign),
		"objective": objective_str,
	}


func is_failed() -> bool:
	return failed


func _init_shared_roots(track: DesertTrack, world_parent: Node3D) -> void:
	_track = track
	_world_parent = world_parent

	_zones_container = Node3D.new()
	_zones_container.name = "MissionZones"
	world_parent.add_child(_zones_container)

	_worms_root = Node3D.new()
	_worms_root.name = "ActiveWorms"
	world_parent.add_child(_worms_root)

	_hub_root = Node3D.new()
	_hub_root.name = "PssHub"
	world_parent.add_child(_hub_root)

	_build_worm_visuals()
	_build_acid_fx()
	_build_decoy_fx()
	_build_sand_trails()
	_build_garage_repair_ring()
	_build_epilogue_report_ring()


func _build_garage_repair_ring() -> void:
	var rp := WorldRules.GARAGE_REPAIR_XZ
	var ry := _sample_y(rp.x, rp.y)
	_garage_ring = _make_ground_ring(
		"GarageRepairRing",
		WorldRules.GARAGE_REPAIR_RADIUS - 0.35,
		WorldRules.GARAGE_REPAIR_RADIUS,
		Color(0.32, 0.95, 0.52, 0.72),
		Vector3(rp.x, ry + 0.10, rp.y),
		true,
		_hub_root
	)
	_garage_ring.visible = false


func _build_epilogue_report_ring() -> void:
	var ep := WorldRules.EPILOGUE_REPORT_XZ
	_register_inspect_point(
		"epilogue_hq",
		Vector3(ep.x, _sample_y(ep.x, ep.y), ep.y),
		WorldRules.EPILOGUE_REPORT_RADIUS,
		_hub_root,
		"Штаб PSS · Финальный доклад",
		3.2,
		INSPECT_STATE_HIDDEN
	)


func _update_hub_and_scars_visuals(campaign: CampaignRules) -> void:
	var max_hp := _max_hp(campaign)
	if _garage_ring != null:
		var has_cargo := campaign != null and not (campaign.cargo_hold.get("items", []) as Array).is_empty()
		var show_repair := (
			campaign != null
			and (
				campaign.mode == CampaignRules.MODE_CONTRACT_RETURN
				or campaign.mode == CampaignRules.MODE_FREEROAM
				or campaign.mode == CampaignRules.MODE_EPILOGUE
				or has_cargo
				or (campaign.mode == CampaignRules.MODE_TRANSIT and campaign.garage_repair_ready and player_hp < max_hp - 0.1)
			)
		)
		_garage_ring.visible = show_repair
		if show_repair:
			var pulse := 0.96 + 0.04 * sin(_elapsed * 4.2)
			_garage_ring.scale = Vector3(pulse, 1.0, pulse)

	if _station_beacon_mat != null and campaign != null:
		var m3_done := bool(campaign.completed_zones.get(3, false))
		var m3_alarm := (campaign.mode == CampaignRules.MODE_TRANSIT and campaign.target_mission_no == 3) or (active and _mission_no == 3)
		if m3_done:
			_station_beacon_mat.albedo_color = Color(0.24, 0.90, 0.84)
			_station_beacon_mat.emission = Color(0.20, 0.88, 0.82)
			_station_beacon_mat.emission_energy_multiplier = 2.4
		elif m3_alarm:
			var destroyed := float(_station.get("hp", 0.0)) <= 0.0
			var blink := 0.5 + 0.5 * sin(_elapsed * 6.0)
			_station_beacon_mat.albedo_color = Color(1.0, 0.18, 0.12)
			_station_beacon_mat.emission = Color(1.0, 0.14, 0.08)
			_station_beacon_mat.emission_energy_multiplier = 0.2 if destroyed else lerpf(1.2, 6.2, blink)
		else:
			_station_beacon_mat.albedo_color = Color(0.90, 0.48, 0.16)
			_station_beacon_mat.emission = Color(0.90, 0.42, 0.14)
			_station_beacon_mat.emission_energy_multiplier = 1.2

	_step_m1_probe_fx()
	_step_inspect_points()


func _reset_zone_gameplay(mission_no: int, is_retry: bool) -> void:
	_elapsed = 0.0
	_prev_worm_positions.clear()
	_worm_headings.clear()
	_decoys.clear()
	_decoy_cooldown = 0.0
	_sync_decoy_fx()
	_clear_sand_trails()
	_m5_turret_targets.clear()
	_dropped_worm_ids.clear()
	_reset_story_director()
	if not is_retry:
		_radio_queue.clear()

	_acid_spits.clear()
	_acid_pools.clear()
	_acid_pool_sfx_timer = 0.0
	_sync_m4_acid_fx()
	_story_state.clear()
	_story_step_info.clear()
	_epilogue_state.clear()
	_epilogue_step_info.clear()
	if StoryRules.has_story_stages(mission_no):
		_hide_all_worms()
		worms.clear()
		_init_story_zone(mission_no)
		return

	_spawn_zone_worms(mission_no)

	if mission_no == 5:
		_reset_mission5()
	elif mission_no == 4:
		_reset_mission4()


func _spawn_zone_worms(mission_no: int) -> void:
	worms.clear()
	var is_m4 := mission_no == 4
	var spawns := _worm_spawns()
	for i in spawns.size():
		var sp := spawns[i]
		var y := _sample_y(sp.x, sp.y)
		var base_hp := WormRules.SPITTER_HP if is_m4 else WormRules.WORM_HP
		var w := {
			"id": "worm_%d" % i,
			"label": ("Кислотный страж %d" % (i + 1)) if is_m4 else ("Грабоид %d" % (i + 1)),
			"variant": WormRules.VARIANT_SPITTER if is_m4 else WormRules.VARIANT_NORMAL,
			"pos": Vector3(sp.x, y, sp.y),
			"phase": WormRules.PHASE_DORMANT,
			"hp": base_hp,
			"max_hp": base_hp,
			"dead": false,
			"just_attacked": false,
		}
		if is_m4:
			w["spit_cd"] = 0.4 + float(i) * 0.9
		worms.append(w)
		if i < _visuals.size():
			_visuals[i].visible = true
			_visuals[i].set_variant(String(w["variant"]))
			_visuals[i].reset()
			_visuals[i].update(w, 0.0)
	for j in range(worms.size(), _visuals.size()):
		_visuals[j].visible = false


func _init_story_zone(mission_no: int) -> void:
	_story_state = StoryRules.make_state(mission_no)
	var first_stage := StoryRules.current_stage(_story_state)
	var total := StoryRules.get_mission_stages(mission_no).size()
	_story_step_info = {
		"active": true,
		"stage_id": String(first_stage.get("id", "")),
		"kind": String(first_stage.get("kind", "")),
		"step_num": 1,
		"steps_total": total,
		"progress": 0.0,
		"prompt_code": "",
		"inspect_id": String(first_stage.get("inspect_id", "")),
		"inspect_state": INSPECT_STATE_ACTIVE,
		"objective": String(first_stage.get("objective", "")),
	}
	if mission_no == 1:
		if _report_ring != null:
			_report_ring.visible = false
		_set_m1_probe_activated(false)
		_sync_story_inspect_points(1, "m1_val", INSPECT_STATE_ACTIVE)
	elif mission_no == 2:
		_reset_mission2()
		_sync_story_inspect_points(2, "m2_relay", INSPECT_STATE_ACTIVE)
	elif mission_no == 3:
		_reset_mission3()
		_sync_story_inspect_points(3, "m3_terminal", INSPECT_STATE_ACTIVE)
	elif mission_no == 4:
		_reset_mission4()
		_sync_story_inspect_points(4, "m4_recon", INSPECT_STATE_ACTIVE)
	elif mission_no == 5:
		_reset_mission5()
		_sync_story_inspect_points(5, "m5_archive", INSPECT_STATE_ACTIVE)
	elif mission_no == 6:
		_reset_mission6()
		_sync_story_inspect_points(6, "m6_lab", INSPECT_STATE_ACTIVE)
	var enter_beat := String(first_stage.get("on_enter_beat", ""))
	if not enter_beat.is_empty():
		_clear_radio_state()
		_queue_dialog_beat(enter_beat, RADIO_LINE_DURATION)


func _step_story_common(
	delta: float,
	buggy_pos: Vector3,
	speed: float,
	alive_count: int,
	input: InputController,
	extra_ctx: Dictionary
) -> Dictionary:
	if _story_state.is_empty():
		return {}
	var ctx := {
		"buggy_xz": Vector2(buggy_pos.x, buggy_pos.z),
		"speed": absf(speed),
		"use_held": input != null and input.use_held,
		"worms_alive": alive_count,
		"radio_busy": _is_radio_busy(),
		"bomb_state": String(extra_ctx.get("bomb_state", BombRules.STATE_IDLE)),
		"bomb_exploded": bool(extra_ctx.get("bomb_exploded", false)),
		"defense_done": bool(extra_ctx.get("defense_done", false)),
		"outside_leash": bool(extra_ctx.get("outside_leash", false)),
		"station_door_xz": extra_ctx.get("station_door_xz", Vector2.ZERO),
		"generator_destroyed": bool(extra_ctx.get("generator_destroyed", false)),
	}
	_story_step_info = StoryRules.step_stage(_story_state, ctx, delta)
	var inspect_id := String(_story_step_info.get("inspect_id", ""))
	var inspect_st := String(_story_step_info.get("inspect_state", INSPECT_STATE_HIDDEN))
	_sync_story_inspect_points(_mission_no, inspect_id, inspect_st)
	var enter_beat := String(_story_step_info.get("entered_beat", ""))
	if not enter_beat.is_empty():
		_clear_radio_state()
		_queue_dialog_beat(enter_beat, RADIO_LINE_DURATION)
	return _story_step_info


func _sync_story_inspect_points(mission_no: int, active_id: String, active_state: String) -> void:
	var ids: Array[String] = []
	if mission_no == 1:
		ids = ["m1_val", "m1_probe"]
	elif mission_no == 2:
		ids = ["m2_relay"]
	elif mission_no == 3:
		ids = ["m3_terminal"]
	elif mission_no == 4:
		ids = ["m4_recon", "m4_breach"]
	elif mission_no == 5:
		ids = ["m5_archive", "m5_wreck"]
	elif mission_no == 6:
		ids = ["m6_lab"]
	for pid: String in ids:
		var target_st := active_state if pid == active_id else INSPECT_STATE_HIDDEN
		if _inspect_points.has(pid):
			var cur := String((_inspect_points[pid] as Dictionary).get("state", ""))
			if cur != target_st:
				_set_inspect_point_state(pid, target_st)


func _is_radio_busy() -> bool:
	return not _radio_body.is_empty() or not _radio_queue.is_empty() or _radio_timer > 0.0


func _apply_zone_scar(zone_no: int) -> void:
	if zone_no == 1:
		if _report_ring != null:
			_report_ring.visible = false
		_set_m1_probe_activated(false)
		_sync_story_inspect_points(1, "", INSPECT_STATE_HIDDEN)
	elif zone_no == 2:
		if _cave_slab != null:
			_cave_slab.position = SLAB_DROP_LOCAL
			_cave_slab.rotation = Vector3(0.16, 0.08, -0.14)
		if _bomb_zone_ring != null:
			_bomb_zone_ring.visible = false
		if _bomb_mesh != null:
			_bomb_mesh.visible = false
		if _crater_ring != null:
			_crater_ring.visible = true
		if _clutch_glow_light != null:
			_clutch_glow_light.visible = false
		_sync_story_inspect_points(2, "", INSPECT_STATE_HIDDEN)
	elif zone_no == 3:
		if _door_ring != null:
			_door_ring.visible = false
		_sync_story_inspect_points(3, "", INSPECT_STATE_HIDDEN)
	elif zone_no == 4:
		if _track != null:
			_track.clear_zone_obstacles(WorldRules.M4_BLOCKADE_ZONE_ID)
		if _m4_barricade != null:
			_m4_barricade.position.y = _m4_barricade_base_y - 6.6
			_m4_barricade.rotation = Vector3(0.18, 0.06, -0.14)
		for ring in _m4_bomb_rings:
			if ring != null:
				ring.visible = false
		for mesh in _m4_bomb_meshes:
			if mesh != null:
				mesh.visible = false
		if _m4_crater_ring != null:
			_m4_crater_ring.visible = true
		_sync_story_inspect_points(4, "", INSPECT_STATE_HIDDEN)
	elif zone_no == 5:
		if _m5_gen_mesh != null:
			_m5_gen_mesh.visible = false
		if _m5_gen_wreck != null:
			_m5_gen_wreck.visible = true
		if _m5_gen_light != null:
			_m5_gen_light.visible = false
		if _m5_crater_ring != null:
			_m5_crater_ring.visible = true
		_sync_story_inspect_points(5, "", INSPECT_STATE_HIDDEN)
	elif zone_no == 6:
		if _m6_nest_mesh != null:
			_m6_nest_mesh.visible = false
		if _m6_nest_collapsed != null:
			_m6_nest_collapsed.visible = true
		if _m6_nest_light != null:
			_m6_nest_light.visible = false
		if _m6_bomb_zone_ring != null:
			_m6_bomb_zone_ring.visible = false
		if _m6_bomb_mesh != null:
			_m6_bomb_mesh.visible = false
		if _m6_crater_ring != null:
			_m6_crater_ring.visible = true
		_sync_story_inspect_points(6, "", INSPECT_STATE_HIDDEN)


func _on_campaign_mission_finished(finished_no: int, campaign: CampaignRules) -> void:
	_apply_zone_scar(finished_no)
	var trans := campaign.complete_active_mission()
	active = false
	_hide_all_worms()
	worms.clear()
	_reset_story_director()
	_acid_spits.clear()
	_acid_pools.clear()
	_decoys.clear()
	_decoy_cooldown = 0.0
	_sync_m4_acid_fx()
	_sync_decoy_fx()
	_clear_sand_trails()
	_m5_turret_targets.clear()
	_story_state.clear()
	_story_step_info.clear()
	_sync_story_inspect_points(finished_no, "", INSPECT_STATE_HIDDEN)

	if finished_no == 4 and campaign.has_armor_upgrade():
		player_hp = minf(_max_hp(campaign), player_hp + CampaignRules.ARMOR_HP_BONUS)

	if bool(trans.get("cleanup", false)):
		_spawn_cleanup_stragglers()
		_queue_dialog_beat("m6_cleanup", RADIO_COMPLETE_DURATION)
		return

	var next_no := int(trans.get("next_mission_no", 0))
	if next_no > 0:
		ensure_zone_built(next_no, campaign)
	_clear_radio_state()
	if finished_no == 1:
		_queue_dialog_beat("m1_to_m2", RADIO_COMPLETE_DURATION)
	elif finished_no == 2:
		_queue_dialog_beat("m2_to_m3", RADIO_COMPLETE_DURATION)
	elif finished_no == 3:
		_queue_dialog_beat("m3_to_m4", RADIO_COMPLETE_DURATION)
	elif finished_no == 4:
		_queue_dialog_beat("m4_to_m5", RADIO_COMPLETE_DURATION)
	elif finished_no == 5:
		_queue_dialog_beat("m5_victory", RADIO_COMPLETE_DURATION)


func _hide_all_worms() -> void:
	for vis in _visuals:
		vis.reset()
		vis.visible = false
	_acid_spits.clear()
	_acid_pools.clear()
	_decoys.clear()
	_decoy_cooldown = 0.0
	_sync_m4_acid_fx()
	_sync_decoy_fx()
	_clear_sand_trails()
	_m5_turret_targets.clear()


func _step_standard_worms(
	delta: float,
	buggy_pos: Vector3,
	speed: float,
	boosting: bool,
	noise: float,
	input: InputController,
	campaign: CampaignRules = null
) -> bool:
	var just_hit := false
	var rock_check := Callable()
	var player_on_rock := false
	if _mission_no == 4:
		rock_check = Callable(self, "_is_worm_rock_blocked")
		player_on_rock = WorldRules.is_buggy_on_rock(buggy_pos.x, buggy_pos.z)
	elif _mission_no == 6:
		rock_check = Callable(self, "_is_m6_rock_cover")
		player_on_rock = _is_m6_rock_cover(buggy_pos.x, buggy_pos.z)
	var player_state := {
		"pos": buggy_pos,
		"speed": speed,
		"boosting": boosting,
		"noise_radius": noise,
		"on_rock": player_on_rock,
		"decoys": _decoys,
	}
	for i in worms.size():
		var next_w := WormRules.step_worm(worms[i], player_state, delta, rock_check, _decoys)
		if not completed and bool(next_w.get("just_attacked", false)):
			if _apply_worm_attack(next_w.get("last_attack", {}) as Dictionary, next_w, buggy_pos, input, campaign):
				just_hit = true
		worms[i] = next_w
	return just_hit


func _apply_worm_attack(
	atk: Dictionary,
	next_w: Dictionary,
	buggy_pos: Vector3,
	input: InputController,
	campaign: CampaignRules
) -> bool:
	var hit := false
	if String(atk.get("kind", "bite")) == "acid_spit":
		var origin := atk.get("origin_pos", next_w.get("pos", Vector3.ZERO)) as Vector3
		var tgt := atk.get("target_pos", buggy_pos) as Vector3
		var dmg := float(atk.get("damage", WormRules.ACID_SPIT_DAMAGE))
		_acid_spits.append(WormRules.make_acid_spit(origin, tgt, dmg))
	elif bool(atk.get("hit", false)):
		_apply_player_damage(float(atk.get("damage", WormRules.DAMAGE_PER_HIT)), campaign, input)
		hit = true
	_consume_decoy_ids(atk.get("consumed_decoy_ids", []) as Array)
	return hit


func _sync_worm_visuals(delta: float, buggy_pos: Vector3, bump_positions: Dictionary) -> void:
	for i in _visuals.size():
		if i < worms.size():
			_visuals[i].visible = true
			var w_cur: Dictionary = worms[i]
			var wid := String(w_cur.get("id", ""))
			var w_pos := w_cur.get("pos", Vector3.ZERO) as Vector3
			var face_dir := (w_cur.get("target_pos", buggy_pos) as Vector3 - w_pos) if bool(w_cur.get("targeting_decoy", false)) else _worm_face_dir(wid, w_pos, buggy_pos)
			_visuals[i].update(w_cur, delta, face_dir)
			bump_positions[wid] = _visuals[i].get_bump_world_position()
		else:
			_visuals[i].visible = false


func _build_mission1(parent_root: Node3D) -> void:
	var res := build_clear_site(parent_root, GATE_POS_XZ, FUNNEL_POS_XZ, true, 1)
	_report_ring = res["report_ring"] as MeshInstance3D


func _build_mission2(parent_root: Node3D) -> void:
	var res := build_bomb_site(parent_root, CAVE_ZONE_XZ, M2_APPROACH_XZ, 2)
	_cave_zone_pos = res["zone_pos"] as Vector3
	_cave_root = res["cave_root"] as Node3D
	_cave_slab = res["cave_slab"] as MeshInstance3D
	_clutch_glow_light = res["glow"] as OmniLight3D
	_bomb_zone_ring = res["ring"] as MeshInstance3D
	_bomb_mesh = res["bomb_mesh"] as MeshInstance3D
	_bomb_mat = res["bomb_mat"] as StandardMaterial3D
	var fx := res["fx"] as Dictionary
	_blast_light = fx["light"] as OmniLight3D
	_blast_dust = fx["dust"] as GPUParticles3D
	_crater_ring = fx["crater"] as MeshInstance3D


func _build_mission3(parent_root: Node3D) -> void:
	var res := build_defense_site(parent_root, STATION_POS_XZ, STATION_DOOR_OFFSET_Z, 3)
	_station_root = res["root"] as Node3D
	_station_pos = res["station_pos"] as Vector3
	_station_door_pos = res["door_pos"] as Vector3
	_station_beacon_mat = res["beacon_mat"] as StandardMaterial3D
	_door_ring = res["door_ring"] as MeshInstance3D
	_door_ring_mat = res["door_ring_mat"] as StandardMaterial3D


func _build_mission4(parent_root: Node3D) -> void:
	var res := build_canyon_bomb_site(parent_root, WorldRules.ZONE_CANYON_XZ, 4, WorldRules.M4_BLOCKADE_ZONE_ID)
	_m4_root = res["root"] as Node3D
	_m4_barricade_base_y = float(res["barricade_base_y"])
	_m4_blockade_pos = res["blockade_pos"] as Vector3
	_m4_barricade = res["barricade"] as MeshInstance3D
	_m4_bomb_positions = res["bomb_positions"] as Array[Vector3]
	_m4_bomb_rings = res["bomb_rings"] as Array[MeshInstance3D]
	_m4_bomb_ring_mats = res["bomb_ring_mats"] as Array[StandardMaterial3D]
	_m4_bomb_meshes = res["bomb_meshes"] as Array[MeshInstance3D]
	_m4_bomb_mats = res["bomb_mats"] as Array[StandardMaterial3D]
	var fx := res["fx"] as Dictionary
	_m4_blast_light = fx["light"] as OmniLight3D
	_m4_blast_dust = fx["dust"] as GPUParticles3D
	_m4_crater_ring = fx["crater"] as MeshInstance3D


func build_canyon_bomb_site(
	parent_root: Node3D,
	center_xz: Vector2,
	zone_id: int = 4,
	blockade_zone_id: int = WorldRules.M4_BLOCKADE_ZONE_ID
) -> Dictionary:
	var delta := center_xz - WorldRules.ZONE_CANYON_XZ
	var m4_root := Node3D.new()
	m4_root.name = "CanyonZone"
	parent_root.add_child(m4_root)

	for shelf: Dictionary in WorldRules.get_m4_rock_shelves():
		var c := (shelf["center"] as Vector2) + delta
		var sy := _sample_y(c.x, c.y) + 0.06
		_make_prop_node("RockShelfPlate", "canyon", Vector3(c.x, sy, c.y), float(shelf["yaw"]), Vector3.ONE, m4_root, true)

	for struct_cfg: Dictionary in WorldRules.get_m4_canyon_structures(center_xz, zone_id == 4):
		var p := struct_cfg["pos"] as Vector2
		var pyaw := float(struct_cfg["yaw"])
		var psc := struct_cfg["scale"] as Vector3
		var mesh_name := String(struct_cfg["mesh"])
		var skind := String(struct_cfg["kind"])
		if skind == "arch":
			var ay := _sample_y(p.x, p.y) - 0.35
			_make_prop_node(mesh_name, "canyon", Vector3(p.x, ay, p.y), pyaw, psc, m4_root, true)
			if _track != null:
				var arch_dir := Vector2(cos(pyaw), -sin(pyaw))
				var pier_off := float(struct_cfg["pier_offset"])
				var pier_r := float(struct_cfg["pier_r"])
				for sign_side: float in [-1.0, 1.0]:
					var pier_p := p + arch_dir * (sign_side * pier_off)
					_track.register_mission_circle(pier_p.x, pier_p.y, pier_r, zone_id)
					_track.register_mission_obstacle(Vector3(pier_p.x, ay + 4.0, pier_p.y), pier_r, zone_id)
		else:
			var obs_r := float(struct_cfg["obs_r"])
			var py := _sample_footprint_min(p.x, p.y, obs_r * 0.65) - 0.35
			_make_prop_node(mesh_name, "canyon", Vector3(p.x, py, p.y), pyaw, psc, m4_root, true)
			if _track != null:
				_track.register_mission_obb(p.x, p.y, float(struct_cfg["hx"]), float(struct_cfg["hz"]), pyaw, zone_id)
				_track.register_mission_obstacle(Vector3(p.x, py + 4.8, p.y), obs_r, zone_id)

	var bx := WorldRules.M4_BLOCKADE_XZ.x + delta.x
	var bz := WorldRules.M4_BLOCKADE_XZ.y + delta.y
	var barricade_base_y := _sample_footprint_min(bx, bz, 6.5, 2.5) - 0.10
	var blockade_pos := Vector3(bx, _sample_y(bx, bz), bz)
	var barricade := _make_prop_node("CanyonRockBarricade", "canyon", Vector3(bx, barricade_base_y, bz), 0.0, Vector3.ONE, m4_root, true)
	if _track != null:
		_track.register_mission_obb(bx, bz, 8.0, 3.0, 0.0, blockade_zone_id)
		_track.register_mission_obstacle(Vector3(bx, barricade_base_y + 2.8, bz), 6.2, blockade_zone_id)

	var recon_xz := WorldRules.M4_RECON_XZ + delta
	var probe_y := _sample_footprint_min(recon_xz.x, recon_xz.y, 0.7) - 0.02
	_make_prop_node("GeoTecProbe", "lore", Vector3(recon_xz.x, probe_y, recon_xz.y), 0.35, Vector3.ONE, m4_root, true)
	if _track != null:
		_track.register_mission_circle(recon_xz.x, recon_xz.y, 0.70, zone_id)
	if zone_id == 4:
		var acid_xz := recon_xz + Vector2(-2.3, 0.8)
		var acid_y := _sample_footprint_min(acid_xz.x, acid_xz.y, 1.1) - 0.02
		_make_prop_node("AcidReconSet", "landmarks", Vector3(acid_xz.x, acid_y, acid_xz.y), 0.42, Vector3.ONE, m4_root, true)
		var eq_xz := recon_xz + Vector2(2.0, -0.4)
		var eq_y := _sample_footprint_min(eq_xz.x, eq_xz.y, 0.85) - 0.02
		_make_prop_node("GeoTecEquipmentPack", "lore", Vector3(eq_xz.x, eq_y, eq_xz.y), -0.55, Vector3.ONE, m4_root, true)
		var acid_glow := OmniLight3D.new()
		acid_glow.name = "M4AcidReconGlow"
		acid_glow.light_color = Color(0.45, 0.96, 0.28)
		acid_glow.omni_range = 10.0
		acid_glow.light_energy = 1.45
		acid_glow.shadow_enabled = false
		acid_glow.position = Vector3(acid_xz.x, acid_y + 1.2, acid_xz.y)
		m4_root.add_child(acid_glow)
		var recon_lamp := OmniLight3D.new()
		recon_lamp.name = "M4ReconWorkLight"
		recon_lamp.light_color = Color(0.88, 0.96, 0.80)
		recon_lamp.omni_range = 12.0
		recon_lamp.light_energy = 1.25
		recon_lamp.shadow_enabled = false
		recon_lamp.position = Vector3(recon_xz.x + 0.6, probe_y + 2.4, recon_xz.y + 0.6)
		m4_root.add_child(recon_lamp)
		if _track != null:
			_track.register_mission_circle(acid_xz.x, acid_xz.y, 1.05, zone_id)
			_track.register_mission_circle(eq_xz.x, eq_xz.y, 0.85, zone_id)
		for shelf: Dictionary in WorldRules.get_m4_rock_shelves():
			var sc_xz := (shelf["center"] as Vector2) + delta
			var syaw := float(shelf["yaw"])
			var s_hx := float(shelf["hx"])
			var s_hz := float(shelf["hz"])
			var sb := Basis(Vector3.UP, syaw)
			for corner: Vector2 in [Vector2(s_hx - 0.55, -(s_hz - 0.45)), Vector2(-(s_hx - 0.55), s_hz - 0.45)]:
				var mw := sb * Vector3(corner.x, 0.0, corner.y)
				var mx := sc_xz.x + mw.x
				var mz := sc_xz.y + mw.z
				var my := _sample_footprint_min(mx, mz, 0.35) - 0.02
				_make_prop_node("RockRouteMarker", "landmarks", Vector3(mx, my, mz), syaw, Vector3.ONE, m4_root, true)
				if _track != null:
					_track.register_mission_circle(mx, mz, 0.32, zone_id)
		_register_inspect_point("m4_recon", Vector3(recon_xz.x, _sample_y(recon_xz.x, recon_xz.y), recon_xz.y), 4.2, m4_root, "Химпробы «ГеоТек»", 3.1)
		var breach_xz := WorldRules.M4_BREACH_XZ + delta
		_register_inspect_point("m4_breach", Vector3(breach_xz.x, _sample_y(breach_xz.x, breach_xz.y), breach_xz.y), 5.0, m4_root, "Пробитый проход к шахте", 3.4)

	var bomb_positions: Array[Vector3] = []
	var bomb_rings: Array[MeshInstance3D] = []
	var bomb_ring_mats: Array[StandardMaterial3D] = []
	var bomb_meshes: Array[MeshInstance3D] = []
	var bomb_mats: Array[StandardMaterial3D] = []
	var site_idx := 0
	for b_base: Vector2 in [WorldRules.M4_BOMB_A_XZ, WorldRules.M4_BOMB_B_XZ]:
		var b_xz := b_base + delta
		var bp := Vector3(b_xz.x, _sample_y(b_xz.x, b_xz.y), b_xz.y)
		bomb_positions.append(bp)
		var ring := _make_ground_ring(
			"M4BombZoneRing_%d" % site_idx,
			BombRules.ZONE_RADIUS - 0.35,
			BombRules.ZONE_RADIUS,
			Color(1.0, 0.72, 0.20, 0.76),
			bp + Vector3(0.0, 0.10, 0.0),
			true,
			m4_root
		)
		bomb_rings.append(ring)
		bomb_ring_mats.append(ring.material_override as StandardMaterial3D)
		var b_ground := Vector3(b_xz.x, _sample_footprint_min(b_xz.x, b_xz.y, 0.7) - 0.02, b_xz.y)
		var bomb_node := _make_bomb_mesh_node("M4ArmedBomb_%d" % site_idx, b_ground, m4_root, false, 0.65)
		bomb_meshes.append(bomb_node["mesh"] as MeshInstance3D)
		bomb_mats.append(bomb_node["mat"] as StandardMaterial3D)
		site_idx += 1

	var fx := _make_blast_fx_bundle("M4", blockade_pos, m4_root, 4.6, 8.4)
	return {
		"root": m4_root,
		"barricade_base_y": barricade_base_y,
		"blockade_pos": blockade_pos,
		"barricade": barricade,
		"bomb_positions": bomb_positions,
		"bomb_rings": bomb_rings,
		"bomb_ring_mats": bomb_ring_mats,
		"bomb_meshes": bomb_meshes,
		"bomb_mats": bomb_mats,
		"fx": fx,
	}


func _build_mission5(parent_root: Node3D) -> void:
	var res := build_jammer_site(parent_root, MineRules.GENERATOR_XZ, MineRules.MINE_PORTAL_XZ, MineRules.DRILL_RIG_XZ, 5)
	_m5_root = res["root"] as Node3D
	_m5_gen_pos = res["gen_pos"] as Vector3
	_m5_gen_mesh = res["gen_mesh"] as MeshInstance3D
	_m5_gen_wreck = res["gen_wreck"] as MeshInstance3D
	_m5_gen_light = res["gen_light"] as OmniLight3D
	var m5_fx := res["fx"] as Dictionary
	_m5_blast_light = m5_fx["light"] as OmniLight3D
	_m5_blast_dust = m5_fx["dust"] as GPUParticles3D
	_m5_crater_ring = m5_fx["crater"] as MeshInstance3D


func build_jammer_site(
	parent_root: Node3D,
	gen_xz: Vector2,
	portal_xz: Vector2,
	drill_xz: Vector2,
	zone_id: int = 5
) -> Dictionary:
	var m5_root := Node3D.new()
	m5_root.name = "GeoTecMineZone"
	parent_root.add_child(m5_root)

	# 1. Mine portal entrance facing South (+Z) toward plateau arena
	var mpx := portal_xz.x
	var mpz := portal_xz.y
	var mpy := _sample_footprint_min(mpx, mpz, 5.5, 4.0) - 0.15
	_make_prop_node("MinePortal", "mine", Vector3(mpx, mpy, mpz), 0.0, Vector3.ONE, m5_root, true)
	if _track != null:
		_track.register_mission_obb(mpx, mpz + 1.2, 6.2, 4.2, 0.0, zone_id)
		_track.register_mission_obstacle(Vector3(mpx, mpy + 3.2, mpz + 1.2), 5.6, zone_id)

	# 2. Corporate drill derrick on west flank
	var drx := drill_xz.x
	var drz := drill_xz.y
	var dry := _sample_footprint_min(drx, drz, 2.8, 2.8) - 0.08
	_make_prop_node("GeoTecDrillRig", "mine", Vector3(drx, dry, drz), 0.45, Vector3.ONE, m5_root, true)
	if _track != null:
		_track.register_mission_circle(drx, drz, 2.7, zone_id)
		_track.register_mission_obstacle(Vector3(drx, dry + 4.5, drz), 2.5, zone_id)

	# 3. Supporting mine perimeter props (crates, probes, plateau rocks)
	for crate_cfg: Array in [
		[gen_xz + Vector2(13.0, -10.0), 0.4],
		[gen_xz + Vector2(-11.0, 13.0), -0.6],
	]:
		var cp := crate_cfg[0] as Vector2
		var cy := _sample_footprint_min(cp.x, cp.y, 0.9) - 0.05
		_make_prop_node("BarrelCrate", "props", Vector3(cp.x, cy, cp.y), float(crate_cfg[1]), Vector3.ONE * 1.15, m5_root, true)
		if _track != null:
			_track.register_mission_circle(cp.x, cp.y, 1.0, zone_id)
	for pr_xz: Vector2 in [gen_xz + Vector2(7.0, -7.0), gen_xz + Vector2(-8.0, -10.0)]:
		var py := _sample_footprint_min(pr_xz.x, pr_xz.y, 0.7) - 0.04
		_make_prop_node("GeoTecProbe", "lore", Vector3(pr_xz.x, py, pr_xz.y), 0.25, Vector3.ONE, m5_root, true)
		if _track != null:
			_track.register_mission_circle(pr_xz.x, pr_xz.y, 0.70, zone_id)

	if zone_id == 5:
		var arch_xz := WorldRules.M5_ARCHIVE_XZ
		var arch_y := _sample_footprint_min(arch_xz.x, arch_xz.y, 2.2, 1.5) - 0.02
		var arch_yaw := 0.55
		_make_prop_node("GeoTecArchiveContainer", "landmarks", Vector3(arch_xz.x, arch_y, arch_xz.y), arch_yaw, Vector3.ONE, m5_root, true)
		var arch_pack_xz := arch_xz + Vector2(2.8, 1.2)
		var arch_pack_y := _sample_footprint_min(arch_pack_xz.x, arch_pack_xz.y, 0.85) - 0.02
		_make_prop_node("GeoTecEquipmentPack", "lore", Vector3(arch_pack_xz.x, arch_pack_y, arch_pack_xz.y), -0.35, Vector3.ONE, m5_root, true)
		var arch_light := OmniLight3D.new()
		arch_light.name = "M5ArchiveWorkLight"
		arch_light.light_color = Color(0.55, 0.88, 1.0)
		arch_light.omni_range = 14.0
		arch_light.light_energy = 1.65
		arch_light.shadow_enabled = false
		arch_light.position = Vector3(arch_xz.x + 1.2, arch_y + 2.6, arch_xz.y + 1.6)
		m5_root.add_child(arch_light)
		if _track != null:
			_track.register_mission_obb(arch_xz.x, arch_xz.y, 2.25, 1.35, arch_yaw, zone_id)
			_track.register_mission_obstacle(Vector3(arch_xz.x, arch_y + 1.5, arch_xz.y), 2.8, zone_id)
			_track.register_mission_circle(arch_pack_xz.x, arch_pack_xz.y, 0.85, zone_id)
		_build_terrain_cable_path(m5_root, [arch_xz + Vector2(1.4, -1.5), gen_xz + Vector2(-4.5, 12.0), gen_xz + Vector2(-1.8, 2.2)], "M5ArchiveCable")
		_build_terrain_cable_path(m5_root, [drill_xz + Vector2(2.2, 1.0), gen_xz + Vector2(-7.0, -1.5), gen_xz + Vector2(-2.2, -0.6)], "M5DrillCable")
		var arch_inspect_xz := WorldRules.M5_ARCHIVE_INSPECT_XZ
		_register_inspect_point("m5_archive", Vector3(arch_inspect_xz.x, _sample_y(arch_inspect_xz.x, arch_inspect_xz.y), arch_inspect_xz.y), 4.4, m5_root, "Архив «ГеоТек»", 3.3)
		_register_inspect_point("m5_wreck", Vector3(gen_xz.x, _sample_y(gen_xz.x, gen_xz.y), gen_xz.y), 5.2, m5_root, "Обломки генератора", 2.8)

	# 4. Central destructible SeismicGenerator (jammer) + wreck + blast FX
	var gx := gen_xz.x
	var gz := gen_xz.y
	var gy := _sample_footprint_min(gx, gz, 2.6, 2.4) - 0.04
	var gen_pos := Vector3(gx, gy, gz)
	var gen_mesh := _make_prop_node("SeismicGenerator", "mine", gen_pos, 0.0, Vector3.ONE, m5_root, true)
	var gen_wreck := _make_prop_node("SeismicGeneratorWreck", "mine", gen_pos, 0.0, Vector3.ONE, m5_root, true)
	gen_wreck.visible = false
	if _track != null:
		_track.register_mission_circle(gx, gz, 2.8, zone_id)

	var gen_light := OmniLight3D.new()
	gen_light.name = "GeoTekJammerLight"
	gen_light.light_color = Color(1.0, 0.26, 0.12)
	gen_light.omni_range = 18.0
	gen_light.light_energy = 2.4
	gen_light.shadow_enabled = false
	gen_light.position = gen_pos + Vector3(0.0, 4.9, 0.0)
	m5_root.add_child(gen_light)

	var fx := _make_blast_fx_bundle("M5", gen_pos, m5_root, 3.8, 7.2)
	return {
		"root": m5_root,
		"gen_pos": gen_pos,
		"gen_mesh": gen_mesh,
		"gen_wreck": gen_wreck,
		"gen_light": gen_light,
		"fx": fx,
	}


func _reset_mission5() -> void:
	if _m5_flash_tween != null and _m5_flash_tween.is_valid():
		_m5_flash_tween.kill()
	_m5_generator = MineRules.make_generator()
	_m5_turret_targets.clear()
	if _m5_gen_mesh != null:
		_m5_gen_mesh.visible = true
	if _m5_gen_wreck != null:
		_m5_gen_wreck.visible = false
	if _m5_gen_light != null:
		_m5_gen_light.visible = true
		_m5_gen_light.light_energy = 2.4
	if _m5_crater_ring != null:
		_m5_crater_ring.visible = false
	if _m5_blast_light != null:
		_m5_blast_light.visible = false
		_m5_blast_light.light_energy = 0.0
	if _m5_blast_dust != null:
		_m5_blast_dust.restart()
		_m5_blast_dust.emitting = false


func _step_mission5(
	delta: float,
	buggy_pos: Vector3,
	speed: float,
	alive_count: int,
	input: InputController,
	campaign: CampaignRules = null
) -> Dictionary:
	var exploded := false
	var blast_hit := false
	if _m5_gen_light != null and _m5_gen_light.visible:
		_m5_gen_light.light_energy = lerpf(1.4, 3.6, 0.5 + 0.5 * sin(_elapsed * 7.5))

	if not active or failed or completed:
		return {"exploded": false, "blast_hit": false}

	var stage_id := String(_story_step_info.get("stage_id", ""))
	if stage_id == "m5_assault_mine" and bool(_m5_generator.get("just_destroyed", false)):
		_m5_generator["just_destroyed"] = false
		_trigger_m5_explosion()
		exploded = true
		var blast_dmg := MineRules.blast_damage_from_generator(buggy_pos, _m5_gen_pos)
		if blast_dmg > 0.0:
			_apply_player_damage(blast_dmg, campaign, input)
			blast_hit = true
		if input != null:
			input.rumble(0.75, 0.95, 0.35)
		if not failed and alive_count > 0:
			_clear_radio_state()
			_queue_dialog_beat("m5_gen_down", RADIO_LINE_DURATION)

	if failed:
		return {"exploded": exploded, "blast_hit": blast_hit}

	var gen_destroyed := bool(_m5_generator.get("destroyed", false))
	var step := _step_story_common(delta, buggy_pos, speed, alive_count, input, {
		"generator_destroyed": gen_destroyed,
	})
	var comp_id := String(step.get("completed_stage_id", ""))
	if comp_id == "m5_inspect_archive":
		_spawn_zone_worms(5)
		if input != null:
			input.rumble(0.35, 0.65, 0.25)
	elif not comp_id.is_empty():
		if input != null:
			input.rumble(0.25, 0.45, 0.20)
	if bool(step.get("mission_done", false)):
		completed = true
		_sync_story_inspect_points(5, "", INSPECT_STATE_HIDDEN)
		if input != null:
			input.rumble(0.35, 0.65, 0.25)

	return {"exploded": exploded, "blast_hit": blast_hit}


func _trigger_m5_explosion() -> void:
	if _m5_gen_mesh != null:
		_m5_gen_mesh.visible = false
	if _m5_gen_wreck != null:
		_m5_gen_wreck.visible = true
	if _m5_gen_light != null:
		_m5_gen_light.visible = false
	if _m5_crater_ring != null:
		_m5_crater_ring.visible = true

	if _m5_blast_light != null:
		_m5_blast_light.visible = true
		_m5_blast_light.light_energy = 16.0
		if _m5_flash_tween != null and _m5_flash_tween.is_valid():
			_m5_flash_tween.kill()
		_m5_flash_tween = create_tween()
		_m5_flash_tween.tween_property(_m5_blast_light, "light_energy", 0.0, 0.28)
		_m5_flash_tween.tween_callback(func() -> void:
			if _m5_blast_light != null:
				_m5_blast_light.visible = false
		)

	if _m5_blast_dust != null:
		_m5_blast_dust.restart()
		_m5_blast_dust.emitting = true


func _build_mission6(parent_root: Node3D) -> void:
	var res := build_nest_site(parent_root, BossRules.QUARRY_CENTER_XZ, 6)
	_m6_root = res["root"] as Node3D
	_m6_bomb_pos = res["bomb_pos"] as Vector3
	_m6_nest_pos = res["nest_pos"] as Vector3
	_m6_nest_mesh = res["nest_mesh"] as MeshInstance3D
	_m6_nest_collapsed = res["nest_collapsed"] as MeshInstance3D
	_m6_nest_light = res["nest_light"] as OmniLight3D
	_m6_bomb_zone_ring = res["bomb_zone_ring"] as MeshInstance3D
	_m6_bomb_mesh = res["bomb_mesh"] as MeshInstance3D
	_m6_bomb_mat = res["bomb_mat"] as StandardMaterial3D
	var fx := res["fx"] as Dictionary
	_m6_blast_light = fx["light"] as OmniLight3D
	_m6_blast_dust = fx["dust"] as GPUParticles3D
	_m6_crater_ring = fx["crater"] as MeshInstance3D


func build_nest_site(parent_root: Node3D, quarry_xz: Vector2, zone_id: int = 6) -> Dictionary:
	var m6_root := Node3D.new()
	m6_root.name = "WesternQuarryNestZone"
	parent_root.add_child(m6_root)

	var bx := quarry_xz.x
	var bz := quarry_xz.y
	var by := _sample_footprint_min(bx, bz, 0.9) - 0.02
	var bomb_pos := Vector3(bx, by, bz)

	var nest_tf := BossRules.get_quarry_nest_transform(quarry_xz)
	var nest_xz := nest_tf["pos"] as Vector2
	var nest_yaw := float(nest_tf["yaw"])
	var ny := _sample_footprint_min(nest_xz.x, nest_xz.y, 4.8, 3.8) - 0.12
	var nest_pos := Vector3(nest_xz.x, ny, nest_xz.y)
	var nest_mesh := _make_prop_node("MatriarchNest", "quarry", nest_pos, nest_yaw, Vector3.ONE, m6_root, true)
	var nest_collapsed := _make_prop_node("MatriarchNestCollapsed", "quarry", nest_pos, nest_yaw, Vector3.ONE, m6_root, true)
	nest_collapsed.visible = false
	if _track != null:
		_track.register_mission_circle(nest_xz.x, nest_xz.y, 5.2, zone_id)
		_track.register_mission_obstacle(Vector3(nest_xz.x, ny + 3.2, nest_xz.y), 4.8, zone_id)

	for cover_cfg: Dictionary in BossRules.get_quarry_cover_pads(quarry_xz):
		var cp := cover_cfg["center"] as Vector2
		var cy := _sample_y(cp.x, cp.y) - 0.16
		_make_prop_node("QuarryCoverSlab", "quarry", Vector3(cp.x, cy, cp.y), float(cover_cfg["yaw"]), Vector3.ONE, m6_root, true)

	for cocoon_cfg: Array in [
		[quarry_xz + Vector2(-9.5, -13.5), 0.35],
		[quarry_xz + Vector2(6.5, -14.2), -0.45],
		[quarry_xz + Vector2(-13.8, -11.5), 1.05],
	]:
		var cp := cocoon_cfg[0] as Vector2
		var cy := _sample_footprint_min(cp.x, cp.y, 1.1) - 0.05
		_make_prop_node("NestCocoon", "quarry", Vector3(cp.x, cy, cp.y), float(cocoon_cfg[1]), Vector3.ONE, m6_root, true)
		if _track != null:
			_track.register_mission_circle(cp.x, cp.y, 1.2, zone_id)

	for st: Dictionary in BossRules.get_quarry_structures(quarry_xz, zone_id == 6):
		var sp := st["pos"] as Vector2
		var syaw := float(st["yaw"])
		var ssc := st["scale"] as Vector3
		var mesh_name := String(st["mesh"])
		var pack := String(st["pack"])
		var sy := _sample_y(sp.x, sp.y) - 0.15 if mesh_name == "QuarryConveyorTrestle" else _sample_footprint_min(sp.x, sp.y, 2.2) - 0.15
		_make_prop_node(mesh_name, pack, Vector3(sp.x, sy, sp.y), syaw, ssc, m6_root, true)
		if mesh_name == "QuarryFloodlight":
			var mast_light := OmniLight3D.new()
			mast_light.name = "M6FloodlightGlow"
			mast_light.light_color = Color(1.0, 0.84, 0.54)
			mast_light.omni_range = 24.0
			mast_light.light_energy = 2.0
			mast_light.shadow_enabled = false
			mast_light.position = Vector3(sp.x + sin(syaw) * 1.4, sy + 5.8, sp.y + cos(syaw) * 1.4)
			m6_root.add_child(mast_light)
		if _track != null:
			var kind := String(st["kind"])
			var obs_r := float(st["obs_r"])
			if kind == "obb":
				_track.register_mission_obb(sp.x, sp.y, float(st["hx"]), float(st["hz"]), syaw, zone_id)
			else:
				_track.register_mission_circle(sp.x, sp.y, float(st["radius"]), zone_id)
			_track.register_mission_obstacle(Vector3(sp.x, sy + 3.0, sp.y), obs_r, zone_id)

	if zone_id == 6:
		var lab_xz := WorldRules.M6_LAB_XZ
		var lab_y := _sample_footprint_min(lab_xz.x, lab_xz.y, 2.8, 1.5) - 0.02
		var lab_yaw := -0.35
		_make_prop_node("GeoTecMobileLab", "landmarks", Vector3(lab_xz.x, lab_y, lab_xz.y), lab_yaw, Vector3.ONE, m6_root, true)
		var lab_pack_xz := lab_xz + Vector2(4.2, 2.2)
		var lab_pack_y := _sample_footprint_min(lab_pack_xz.x, lab_pack_xz.y, 0.85) - 0.02
		_make_prop_node("GeoTecEquipmentPack", "lore", Vector3(lab_pack_xz.x, lab_pack_y, lab_pack_xz.y), 0.4, Vector3.ONE, m6_root, true)
		var lab_light := OmniLight3D.new()
		lab_light.name = "M6MobileLabLight"
		lab_light.light_color = Color(1.0, 0.72, 0.28)
		lab_light.omni_range = 15.0
		lab_light.light_energy = 1.55
		lab_light.shadow_enabled = false
		lab_light.position = Vector3(lab_xz.x + 0.8, lab_y + 3.6, lab_xz.y + 1.6)
		m6_root.add_child(lab_light)
		if _track != null:
			_track.register_mission_obb(lab_xz.x, lab_xz.y, 2.9, 1.4, lab_yaw, zone_id)
			_track.register_mission_obstacle(Vector3(lab_xz.x, lab_y + 1.8, lab_xz.y), 3.2, zone_id)
			_track.register_mission_circle(lab_pack_xz.x, lab_pack_xz.y, 0.85, zone_id)
		for rub_cfg: Array in [
			[quarry_xz + Vector2(-12.5, -12.5), 0.45, 1.05],
			[quarry_xz + Vector2(-12.0, 12.8), -0.75, 1.0],
			[quarry_xz + Vector2(8.0, -15.5), 1.15, 0.95],
		]:
			var rp := rub_cfg[0] as Vector2
			var ry := _sample_footprint_min(rp.x, rp.y, 1.8) - 0.05
			_make_prop_node("QuarryRubble", "landmarks", Vector3(rp.x, ry, rp.y), float(rub_cfg[1]), Vector3.ONE * float(rub_cfg[2]), m6_root, true)
			if _track != null:
				_track.register_mission_circle(rp.x, rp.y, 1.8, zone_id)
		for ex_cocoon: Array in [
			[quarry_xz + Vector2(8.5, 15.2), 0.8],
			[quarry_xz + Vector2(-18.5, 13.5), -1.1],
		]:
			var ecp := ex_cocoon[0] as Vector2
			var ecy := _sample_footprint_min(ecp.x, ecp.y, 1.1) - 0.05
			_make_prop_node("NestCocoon", "quarry", Vector3(ecp.x, ecy, ecp.y), float(ex_cocoon[1]), Vector3.ONE * 0.95, m6_root, true)
			if _track != null:
				_track.register_mission_circle(ecp.x, ecp.y, 1.15, zone_id)
		var lab_inspect_xz := WorldRules.M6_LAB_INSPECT_XZ
		_register_inspect_point("m6_lab", Vector3(lab_inspect_xz.x, _sample_y(lab_inspect_xz.x, lab_inspect_xz.y), lab_inspect_xz.y), 4.6, m6_root, "Лаборатория «ГеоТек»", 3.5)

	var nest_light := OmniLight3D.new()
	nest_light.name = "QuarryNestGlow"
	nest_light.light_color = Color(1.0, 0.30, 0.14)
	nest_light.omni_range = 24.0
	nest_light.light_energy = 2.6
	nest_light.shadow_enabled = false
	nest_light.position = nest_pos + Vector3(sin(nest_yaw) * 2.8, 2.8, cos(nest_yaw) * 2.8)
	m6_root.add_child(nest_light)

	var bomb_zone_ring := _make_ground_ring(
		"M6ThermoBombRing",
		BombRules.ZONE_RADIUS - 0.35,
		BombRules.ZONE_RADIUS,
		Color(1.0, 0.42, 0.12, 0.78),
		bomb_pos + Vector3(0.0, 0.10, 0.0),
		false,
		m6_root
	)

	var bnode := _make_bomb_mesh_node("M6ThermoBombMesh", bomb_pos, m6_root, true, PI * 0.5)
	var bomb_mesh := bnode["mesh"] as MeshInstance3D
	var bomb_mat := bnode["mat"] as StandardMaterial3D
	var fx := _make_blast_fx_bundle("M6", bomb_pos, m6_root, 4.8, 8.8)
	return {
		"root": m6_root,
		"bomb_pos": bomb_pos,
		"nest_pos": nest_pos,
		"nest_mesh": nest_mesh,
		"nest_collapsed": nest_collapsed,
		"nest_light": nest_light,
		"bomb_zone_ring": bomb_zone_ring,
		"bomb_mesh": bomb_mesh,
		"bomb_mat": bomb_mat,
		"fx": fx,
	}


func _reset_mission6() -> void:
	if _m6_flash_tween != null and _m6_flash_tween.is_valid():
		_m6_flash_tween.kill()
	_acid_spits.clear()
	_acid_pools.clear()
	_acid_pool_sfx_timer = 0.0
	_sync_m4_acid_fx()
	_m6_stage = BossRules.STAGE_GUARDS
	_m6_guard_state = BossRules.make_guard_state()
	_m6_boss_alert = "listening"
	_m6_boss_hp = BossRules.BOSS_HP
	_m6_bomb = BombRules.make_bomb()
	_bomb_progress = 0.0
	_bomb_fuse_remaining = 0.0
	_outro_active = false
	_outro_timer = 0.0
	_just_won_pending = false
	_victory_ready = false
	_clear_contract_zone()
	_contract_notice_toast = ""

	if _m6_nest_mesh != null:
		_m6_nest_mesh.visible = true
	if _m6_nest_collapsed != null:
		_m6_nest_collapsed.visible = false
	if _m6_nest_light != null:
		_m6_nest_light.visible = true
		_m6_nest_light.light_energy = 2.6
	if _m6_bomb_zone_ring != null:
		_m6_bomb_zone_ring.visible = false
	if _m6_bomb_mesh != null:
		_m6_bomb_mesh.visible = false
	if _m6_crater_ring != null:
		_m6_crater_ring.visible = false
	if _m6_blast_light != null:
		_m6_blast_light.visible = false
		_m6_blast_light.light_energy = 0.0
	if _m6_blast_dust != null:
		_m6_blast_dust.restart()
		_m6_blast_dust.emitting = false


func _start_quarry_combat() -> void:
	_m6_stage = BossRules.STAGE_GUARDS
	_m6_guard_state = BossRules.make_guard_state()
	var init_wave := BossRules.step_guard_waves(_m6_guard_state, 0, 0.0)
	_spawn_quarry_wave(int(init_wave.get("wave_index", 0)), int(init_wave.get("spawn", 2)))


func _ensure_visual_pool(needed: int) -> void:
	if _worms_root == null:
		return
	while _visuals.size() < needed:
		var idx := _visuals.size()
		var vis := WormVisual.new()
		vis.name = "WormVisual_%d" % idx
		vis.set_terrain(_track)
		vis.visible = false
		_worms_root.add_child(vis)
		_visuals.append(vis)


func _spawn_worm_batch(list: Array[Dictionary]) -> void:
	_ensure_visual_pool(list.size())
	worms.clear()
	_prev_worm_positions.clear()
	_worm_headings.clear()
	for i in list.size():
		var w := list[i]
		worms.append(w)
		if i < _visuals.size():
			_visuals[i].visible = true
			_visuals[i].set_variant(String(w.get("variant", WormRules.VARIANT_NORMAL)))
			_visuals[i].reset()
			_visuals[i].update(w, 0.0)
	for j in range(worms.size(), _visuals.size()):
		_visuals[j].visible = false


func _make_patrol_worm_dict(
	wid: String,
	label: String,
	variant: String,
	sp_xz: Vector2,
	spit_delay: float = 0.0
) -> Dictionary:
	var is_spitter := variant == WormRules.VARIANT_SPITTER
	var hp := WormRules.SPITTER_HP if is_spitter else WormRules.WORM_HP
	var w := {
		"id": wid,
		"label": label,
		"variant": variant,
		"pos": Vector3(sp_xz.x, _sample_y(sp_xz.x, sp_xz.y), sp_xz.y),
		"phase": WormRules.PHASE_DORMANT,
		"hp": hp,
		"max_hp": hp,
		"dead": false,
		"just_attacked": false,
	}
	if is_spitter:
		w["spit_cd"] = spit_delay
	return w


func _spawn_quarry_wave(wave_idx: int, count: int) -> void:
	var list: Array[Dictionary] = []
	_poll_solo_worm_kills()
	var c_xz := BossRules.QUARRY_CENTER_XZ
	var max_ext := WorldRules.WORLD_HALF_EXTENT - 40.0
	for i in count:
		var ang := lerpf(-1.05, 1.05, float(i) / float(maxi(count - 1, 1)))
		var r := 15.0 + 3.5 * float((wave_idx + i) % 2)
		var sp_xz := Vector2(
			clampf(c_xz.x + cos(ang) * r, -max_ext, max_ext),
			clampf(c_xz.y + sin(ang) * r, -max_ext, max_ext)
		)
		if _is_m6_rock_cover(sp_xz.x, sp_xz.y):
			sp_xz = Vector2(clampf(c_xz.x + 12.0, -max_ext, max_ext), clampf(c_xz.y + 3.0 * float(i % 2), -max_ext, max_ext))
		var is_spitter := wave_idx >= 1 and i == 0
		var variant := WormRules.VARIANT_SPITTER if is_spitter else WormRules.VARIANT_NORMAL
		var label := ("Кислотный страж %d" % (i + 1)) if is_spitter else ("Страж карьера %d" % (i + 1))
		list.append(_make_patrol_worm_dict("m6_w%d_%d" % [wave_idx, i], label, variant, sp_xz, 0.5 + float(i) * 0.7))
	_spawn_worm_batch(list)


func _step_mission6_combat(
	delta: float,
	buggy_pos: Vector3,
	speed: float,
	boosting: bool,
	noise: float,
	input: InputController,
	campaign: CampaignRules = null
) -> bool:
	if String(_story_step_info.get("stage_id", "")) != "m6_quarry_battle":
		return false
	if _m6_stage == BossRules.STAGE_GUARDS:
		var hit := _step_standard_worms(delta, buggy_pos, speed, boosting, noise, input, campaign)
		var g_res := BossRules.step_guard_waves(_m6_guard_state, _count_alive_worms(), delta)
		if int(g_res.get("spawn", 0)) > 0:
			_spawn_quarry_wave(int(g_res["wave_index"]), int(g_res["spawn"]))
		elif bool(g_res.get("done", false)) and _count_alive_worms() == 0:
			_m6_stage = BossRules.STAGE_BOSS
			var bx := BossRules.QUARRY_CENTER_XZ.x - 4.0
			var bz := BossRules.QUARRY_CENTER_XZ.y
			var boss_dict := BossRules.make_boss(Vector3(bx, _sample_y(bx, bz), bz))
			_m6_boss_hp = BossRules.BOSS_HP
			_m6_boss_alert = "listening"
			_spawn_worm_batch([boss_dict])
			_queue_dialog_beat("m6_boss", RADIO_LINE_DURATION)
		return hit

	if _m6_stage == BossRules.STAGE_BOSS:
		if worms.is_empty():
			_m6_stage = BossRules.STAGE_BOMB
			return false
		var pstate := {
			"pos": buggy_pos,
			"speed": speed,
			"boosting": boosting,
			"noise_radius": noise,
			"on_rock": _is_m6_rock_cover(buggy_pos.x, buggy_pos.z),
			"decoys": _decoys,
		}
		var next_boss := BossRules.step_boss_worm(worms[0], pstate, delta, Callable(self, "_is_m6_rock_cover"), _decoys)
		var hit_b := false
		if not completed and bool(next_boss.get("just_attacked", false)):
			if _apply_worm_attack(next_boss.get("last_attack", {}) as Dictionary, next_boss, buggy_pos, input, campaign):
				hit_b = true
		worms[0] = next_boss
		_m6_boss_hp = maxf(0.0, float(next_boss.get("hp", 0.0)))
		_m6_boss_alert = String(next_boss.get("alert_state", "listening"))
		if bool(next_boss.get("dead", false)) or _m6_boss_hp <= 0.0:
			worms[0] = next_boss
			_poll_solo_worm_kills()
			_m6_stage = BossRules.STAGE_BOMB
			_hide_all_worms()
			worms.clear()
			_m6_bomb = BombRules.make_bomb()
			_bomb_progress = 0.0
			_bomb_fuse_remaining = 0.0
			if _m6_bomb_zone_ring != null:
				_m6_bomb_zone_ring.visible = true
			_queue_dialog_beat("m6_bomb", RADIO_LINE_DURATION)
		return hit_b

	return false


func _step_mission6_bomb(
	delta: float,
	buggy_pos: Vector3,
	speed: float,
	input: InputController,
	campaign: CampaignRules = null
) -> Dictionary:
	if _m6_nest_light != null and _m6_nest_light.visible:
		_m6_nest_light.light_energy = lerpf(1.6, 3.8, 0.5 + 0.5 * sin(_elapsed * 4.5))
	if _m6_bomb_zone_ring != null and _m6_bomb_zone_ring.visible:
		var pulse := 0.96 + 0.04 * sin(_elapsed * 4.2)
		_m6_bomb_zone_ring.scale = Vector3(pulse, 1.0, pulse)

	if not active or failed or completed:
		return {"exploded": false, "blast_hit": false}

	var stage_id := String(_story_step_info.get("stage_id", ""))
	var exploded := false
	var blast_hit := false

	if stage_id == "m6_quarry_battle" and _m6_stage == BossRules.STAGE_BOMB:
		var st := String(_m6_bomb.get("state", BombRules.STATE_IDLE))
		if st == BombRules.STATE_IDLE:
			_bomb_progress = 0.0
			_bomb_fuse_remaining = 0.0
			if input != null and input.use_held:
				if BombRules.start_place(_m6_bomb, buggy_pos, _m6_bomb_pos, absf(speed)):
					input.rumble(0.18, 0.28, 0.08)
		elif st == BombRules.STATE_PLACING:
			if input == null or not input.use_held:
				BombRules.cancel_place(_m6_bomb)
				_bomb_progress = 0.0
			else:
				var place_res := BombRules.step_place(_m6_bomb, buggy_pos, _m6_bomb_pos, delta, absf(speed))
				var p_status := String(place_res.get("status", BombRules.STATUS_CANCELLED))
				if p_status == BombRules.STATUS_ARMED:
					_m6_bomb["timer"] = BossRules.THERMO_FUSE_SEC
					_bomb_progress = 1.0
					_bomb_fuse_remaining = BossRules.THERMO_FUSE_SEC
					if _m6_bomb_zone_ring != null:
						_m6_bomb_zone_ring.visible = false
					if _m6_bomb_mesh != null:
						_m6_bomb_mesh.visible = true
					_queue_dialog_beat("m6_bomb_armed", RADIO_LINE_DURATION)
					if input != null:
						input.rumble(0.38, 0.65, 0.22)
				elif p_status == BombRules.STATUS_CANCELLED:
					_bomb_progress = 0.0
				else:
					_bomb_progress = float(place_res.get("progress", 0.0))
		elif st == BombRules.STATE_ARMED:
			var fuse_res := BombRules.step_fuse(_m6_bomb, delta)
			_bomb_fuse_remaining = float(fuse_res.get("remaining", 0.0))
			_pulse_bomb_visual(_m6_bomb_mesh, _m6_bomb_mat, 16.0, 1.4, 5.2, _bomb_fuse_remaining)
			if bool(fuse_res.get("exploded", false)):
				_trigger_m6_explosion()
				exploded = true
				var dist := _xz_distance(buggy_pos, _m6_bomb_pos)
				blast_hit = dist < BossRules.THERMO_BLAST_RADIUS
				if blast_hit:
					var dmg := lerpf(85.0, 25.0, clampf(dist / BossRules.THERMO_BLAST_RADIUS, 0.0, 1.0))
					_apply_player_damage(dmg, campaign, input)
					if input != null:
						input.rumble(0.95, 1.0, 0.5)
				if failed:
					return {"exploded": true, "blast_hit": blast_hit}

	var step := _step_story_common(delta, buggy_pos, speed, _count_alive_worms(), input, {
		"bomb_state": String(_m6_bomb.get("state", BombRules.STATE_IDLE)),
		"bomb_exploded": exploded,
	})
	var comp_id := String(step.get("completed_stage_id", ""))
	if comp_id == "m6_inspect_lab":
		_start_quarry_combat()
		if input != null:
			input.rumble(0.35, 0.65, 0.25)
	if bool(step.get("mission_done", false)):
		completed = true
		_sync_story_inspect_points(6, "", INSPECT_STATE_HIDDEN)
		if input != null and not blast_hit:
			input.rumble(0.42, 0.72, 0.35)

	return {"exploded": exploded, "blast_hit": blast_hit}


func _trigger_m6_explosion() -> void:
	if _m6_nest_mesh != null:
		_m6_nest_mesh.visible = false
	if _m6_nest_collapsed != null:
		_m6_nest_collapsed.visible = true
	if _m6_nest_light != null:
		_m6_nest_light.visible = false
	if _m6_bomb_zone_ring != null:
		_m6_bomb_zone_ring.visible = false
	if _m6_bomb_mesh != null:
		_m6_bomb_mesh.visible = false
	if _m6_crater_ring != null:
		_m6_crater_ring.visible = true

	if _m6_blast_light != null:
		_m6_blast_light.visible = true
		_m6_blast_light.light_energy = 20.0
		if _m6_flash_tween != null and _m6_flash_tween.is_valid():
			_m6_flash_tween.kill()
		_m6_flash_tween = create_tween()
		_m6_flash_tween.tween_property(_m6_blast_light, "light_energy", 0.0, 0.36)
		_m6_flash_tween.tween_callback(func() -> void:
			if _m6_blast_light != null:
				_m6_blast_light.visible = false
		)

	if _m6_blast_dust != null:
		_m6_blast_dust.restart()
		_m6_blast_dust.emitting = true
	var p1 := Vector2(_m6_bomb_pos.x, _m6_bomb_pos.z) + Vector2(11.0, 9.0)
	var p2 := Vector2(_m6_bomb_pos.x, _m6_bomb_pos.z) + Vector2(9.0, -9.5)
	_spawn_cargo_pickup(Vector3(p1.x, 0.0, p1.y), CargoRules.make_loot(CargoRules.LOOT_NEST_ORGAN, p1))
	_spawn_cargo_pickup(Vector3(p2.x, 0.0, p2.y), CargoRules.make_loot(CargoRules.LOOT_CLUTCH_EGG, p2))


func _spawn_cleanup_stragglers() -> void:
	_acid_spits.clear()
	_acid_pools.clear()
	_sync_m4_acid_fx()
	var list: Array[Dictionary] = []
	var specs := BossRules.get_cleanup_stragglers()
	for i in specs.size():
		var sp := specs[i]
		var w := _make_patrol_worm_dict(
			String(sp["id"]),
			String(sp["label"]),
			String(sp["variant"]),
			sp["xz"] as Vector2,
			0.5 + float(i) * 0.7
		)
		w["cleanup_short"] = String(sp.get("short", "%d/3" % (i + 1)))
		list.append(w)
	_spawn_worm_batch(list)


func _step_finale_cleanup(alive_count: int, campaign: CampaignRules, input: InputController) -> void:
	if campaign == null or campaign.mode != CampaignRules.MODE_CLEANUP:
		return
	var res := campaign.update_cleanup_count(alive_count)
	if not bool(res.get("epilogue", false)):
		return
	_poll_solo_worm_kills()
	_hide_all_worms()
	worms.clear()
	_acid_spits.clear()
	_acid_pools.clear()
	_sync_m4_acid_fx()
	player_hp = _max_hp(campaign)
	active = false
	_start_epilogue_report(true)
	if input != null:
		input.rumble(0.32, 0.60, 0.25)


func _start_epilogue_report(announce: bool) -> void:
	_epilogue_state = StoryRules.make_epilogue_state()
	var st := StoryRules.current_stage(_epilogue_state)
	_epilogue_step_info = {
		"active": true,
		"stage_id": String(st.get("id", "epilogue_report")),
		"kind": String(st.get("kind", StoryRules.KIND_INSPECT)),
		"step_num": 1,
		"steps_total": 1,
		"progress": 0.0,
		"prompt_code": "",
		"inspect_id": "epilogue_hq",
		"inspect_state": INSPECT_STATE_ACTIVE,
		"objective": String(st.get("objective", "Вернись к штабу PSS и передай досье [E]")),
	}
	_set_inspect_point_state("epilogue_hq", INSPECT_STATE_ACTIVE)
	if announce:
		_clear_radio_state()
		_queue_dialog_beat("m6_cleanup_done", RADIO_COMPLETE_DURATION)


func _step_epilogue(
	delta: float,
	buggy_pos: Vector3,
	speed: float,
	input: InputController,
	campaign: CampaignRules
) -> void:
	if _epilogue_state.is_empty():
		_start_epilogue_report(false)
	var ctx := {
		"buggy_xz": Vector2(buggy_pos.x, buggy_pos.z),
		"speed": absf(speed),
		"use_held": input != null and input.use_held,
		"radio_busy": _is_radio_busy(),
	}
	_epilogue_step_info = StoryRules.step_stage(_epilogue_state, ctx, delta)
	var ist := String(_epilogue_step_info.get("inspect_state", INSPECT_STATE_ACTIVE))
	if _inspect_points.has("epilogue_hq") and String((_inspect_points["epilogue_hq"] as Dictionary).get("state", "")) != ist:
		_set_inspect_point_state("epilogue_hq", ist)
	if not bool(_epilogue_step_info.get("mission_done", false)):
		return
	_set_inspect_point_state("epilogue_hq", INSPECT_STATE_HIDDEN)
	_epilogue_state.clear()
	_epilogue_step_info.clear()
	campaign.complete_epilogue_report()
	_outro_active = true
	_outro_timer = 0.0
	_just_won_pending = true
	_victory_ready = false
	_clear_radio_state()
	_queue_dialog_beat("m6_finale", 4.2)
	if input != null:
		input.rumble(0.45, 0.80, 0.35)


func _sync_turret_targets_in() -> void:
	if not active or _mission_no != 5 or _m5_turret_targets.is_empty():
		return
	for t: Dictionary in _m5_turret_targets:
		var tid := String(t.get("id", ""))
		if tid == MineRules.GENERATOR_ID:
			_m5_generator = MineRules.sync_generator_from_target(_m5_generator, t)
			continue
		for wi in worms.size():
			if String(worms[wi].get("id", "")) == tid:
				worms[wi] = t
				break


func _build_turret_targets(bump_positions: Dictionary) -> Array[Dictionary]:
	if _mission_no != 5 or not active or String(_story_step_info.get("stage_id", "")) == "m5_inspect_archive":
		_m5_turret_targets.clear()
		return worms
	var list: Array[Dictionary] = worms.duplicate()
	if not bool(_m5_generator.get("destroyed", false)):
		var aim_pos := _m5_gen_pos + Vector3(0.0, 2.2, 0.0)
		bump_positions[MineRules.GENERATOR_ID] = aim_pos
		list.append(MineRules.make_generator_target(_m5_generator, aim_pos))
	_m5_turret_targets = list
	return _m5_turret_targets


func _build_sand_trails() -> void:
	_trail_pos.resize(MAX_TRAIL_MARKS)
	_trail_yaw.resize(MAX_TRAIL_MARKS)
	_trail_life.resize(MAX_TRAIL_MARKS)
	_trail_life.fill(0.0)
	_trail_head = 0
	_trail_last_by_worm.clear()

	var mound := SphereMesh.new()
	mound.radius = 0.72
	mound.height = 1.44
	mound.radial_segments = 8
	mound.rings = 4
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = Color(0.55, 0.40, 0.24)
	tmat.roughness = 0.98
	mound.material = tmat

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mound
	mm.instance_count = MAX_TRAIL_MARKS

	_trail_mm = MultiMeshInstance3D.new()
	_trail_mm.name = "WormSandTrails"
	_trail_mm.multimesh = mm
	_trail_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_worms_root.add_child(_trail_mm)
	_clear_sand_trails()


func _clear_sand_trails() -> void:
	_trail_life.fill(0.0)
	_trail_last_by_worm.clear()
	if _trail_mm == null or _trail_mm.multimesh == null:
		return
	var mm := _trail_mm.multimesh
	var hidden := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0.0, -100.0, 0.0))
	for i in MAX_TRAIL_MARKS:
		mm.set_instance_transform(i, hidden)


func _step_sand_trails(delta: float) -> void:
	if _trail_mm == null or _trail_mm.multimesh == null:
		return
	if active and not failed:
		for w: Dictionary in worms:
			if bool(w.get("dead", false)) or float(w.get("hp", WormRules.WORM_HP)) <= 0.0:
				continue
			var phase := String(w.get("phase", WormRules.PHASE_DORMANT))
			if phase != WormRules.PHASE_APPROACH and phase != WormRules.PHASE_RETREAT:
				continue
			var wid := String(w.get("id", ""))
			var wp := w.get("pos", Vector3.ZERO) as Vector3
			var cur_xz := Vector2(wp.x, wp.z)
			if not _trail_last_by_worm.has(wid) or cur_xz.distance_to(_trail_last_by_worm[wid] as Vector2) >= TRAIL_STEP_DIST:
				var hdir := _worm_headings.get(wid, Vector3.FORWARD) as Vector3
				var hyaw := atan2(-hdir.x, -hdir.z)
				_trail_pos[_trail_head] = Vector3(cur_xz.x, _sample_y(cur_xz.x, cur_xz.y) + 0.04, cur_xz.y)
				_trail_yaw[_trail_head] = hyaw
				_trail_life[_trail_head] = TRAIL_LIFE_SEC
				_trail_head = (_trail_head + 1) % MAX_TRAIL_MARKS
				_trail_last_by_worm[wid] = cur_xz

	var mm := _trail_mm.multimesh
	var step_dt := maxf(delta, 0.0)
	for i in MAX_TRAIL_MARKS:
		var life := _trail_life[i]
		if life <= 0.0:
			continue
		life -= step_dt
		_trail_life[i] = life
		if life <= 0.0:
			mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0.0, -100.0, 0.0)))
			continue
		var frac := clampf(life / TRAIL_LIFE_SEC, 0.0, 1.0)
		var sc := smoothstep(0.0, 1.0, frac)
		var b := Basis(Vector3.UP, _trail_yaw[i]).scaled(Vector3(1.15 * sc, 0.34 * sc, 1.45 * sc))
		mm.set_instance_transform(i, Transform3D(b, _trail_pos[i]))


func _reset_mission4() -> void:
	for tw: Tween in [_m4_barricade_tween, _m4_flash_tween]:
		if tw != null and tw.is_valid():
			tw.kill()
	_m4_bombs = [BombRules.make_bomb(), BombRules.make_bomb()]
	_m4_bomb_state_hud = BombRules.STATE_IDLE
	_m4_bombs_placed_count = 0
	_m4_one_bomb_announced = false
	_m4_both_armed_announced = false
	_bomb_progress = 0.0
	_bomb_fuse_remaining = 0.0
	if _m4_barricade != null:
		_m4_barricade.position.y = _m4_barricade_base_y
		_m4_barricade.rotation = Vector3.ZERO
	if _track != null and _m4_barricade != null:
		_track.clear_zone_obstacles(WorldRules.M4_BLOCKADE_ZONE_ID)
		_track.register_mission_obb(
			WorldRules.M4_BLOCKADE_XZ.x,
			WorldRules.M4_BLOCKADE_XZ.y,
			8.0,
			3.0,
			0.0,
			WorldRules.M4_BLOCKADE_ZONE_ID
		)
		_track.register_mission_obstacle(
			Vector3(WorldRules.M4_BLOCKADE_XZ.x, _m4_barricade_base_y + 2.8, WorldRules.M4_BLOCKADE_XZ.y),
			6.2,
			WorldRules.M4_BLOCKADE_ZONE_ID
		)
	for i in _m4_bomb_rings.size():
		if _m4_bomb_rings[i] != null:
			_m4_bomb_rings[i].visible = false
	for i in _m4_bomb_meshes.size():
		if _m4_bomb_meshes[i] != null:
			_m4_bomb_meshes[i].visible = false
	if _m4_crater_ring != null:
		_m4_crater_ring.visible = false
	if _m4_blast_light != null:
		_m4_blast_light.visible = false
		_m4_blast_light.light_energy = 0.0
	if _m4_blast_dust != null:
		_m4_blast_dust.restart()
		_m4_blast_dust.emitting = false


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


func _start_station_first_wave() -> void:
	_wave_state = {"wave": 0, "timer": 0.0, "active": false}
	var first_wave := StationRules.step_waves(_wave_state, 0, 0.0)
	_current_wave_index = int(first_wave.get("wave_index", 0))
	var count := int(first_wave.get("spawn", 0))
	if count > 0:
		_spawn_station_wave(_current_wave_index, count)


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
		_bomb_zone_ring.visible = false
	if _bomb_mesh != null:
		_bomb_mesh.visible = false
	if _crater_ring != null:
		_crater_ring.visible = false
	if _clutch_glow_light != null:
		_clutch_glow_light.visible = true
	if _blast_light != null:
		_blast_light.visible = false
		_blast_light.light_energy = 0.0
	if _blast_dust != null:
		_blast_dust.restart()
		_blast_dust.emitting = false


func _step_mission1(delta: float, alive_count: int, buggy_pos: Vector3, speed: float, input: InputController) -> void:
	if _report_ring != null:
		_report_ring.visible = false
	var step := _step_story_common(delta, buggy_pos, speed, alive_count, input, {})
	if step.is_empty():
		return
	var comp_id := String(step.get("completed_stage_id", ""))
	if comp_id == "m1_probe_scan2":
		_set_m1_probe_activated(true)
		_spawn_zone_worms(1)
		if input != null:
			input.rumble(0.45, 0.75, 0.32)
	elif not comp_id.is_empty():
		if input != null:
			input.rumble(0.18, 0.35, 0.16)
	if bool(step.get("mission_done", false)):
		completed = true
		_sync_story_inspect_points(1, "", INSPECT_STATE_HIDDEN)


func _step_mission2(
	delta: float,
	buggy_pos: Vector3,
	speed: float,
	alive_count: int,
	input: InputController,
	campaign: CampaignRules = null
) -> Dictionary:
	var res := {"exploded": false, "blast_hit": false}
	var stage_id := String(_story_step_info.get("stage_id", ""))
	if stage_id == "m2_plant_bomb":
		var was_armed := String(_bomb.get("state", BombRules.STATE_IDLE)) == BombRules.STATE_ARMED
		res = _step_single_bomb_site(
			_bomb,
			_cave_zone_pos,
			_bomb_zone_ring,
			_bomb_mesh,
			_bomb_mat,
			delta,
			buggy_pos,
			speed,
			input,
			campaign
		)
		if not was_armed and String(_bomb.get("state", BombRules.STATE_IDLE)) == BombRules.STATE_ARMED:
			_queue_dialog_beat("m2_bomb_armed", RADIO_LINE_DURATION)
	var exploded := bool(res.get("exploded", false))
	if exploded:
		_trigger_m2_explosion()
		if failed:
			return res
	var step := _step_story_common(delta, buggy_pos, speed, alive_count, input, {
		"bomb_state": String(_bomb.get("state", BombRules.STATE_IDLE)),
		"bomb_exploded": exploded,
	})
	if step.is_empty():
		return res
	var comp_id := String(step.get("completed_stage_id", ""))
	if comp_id == "m2_inspect_relay":
		_spawn_zone_worms(2)
		if input != null:
			input.rumble(0.42, 0.70, 0.28)
	elif comp_id == "m2_clear_guards":
		if _bomb_zone_ring != null:
			_bomb_zone_ring.visible = true
		if input != null:
			input.rumble(0.20, 0.38, 0.18)
	elif comp_id == "m2_plant_bomb":
		if _bomb_zone_ring != null:
			_bomb_zone_ring.visible = false
	if bool(step.get("mission_done", false)):
		completed = true
		_sync_story_inspect_points(2, "", INSPECT_STATE_HIDDEN)
		if input != null:
			input.rumble(0.30, 0.55, 0.25)
	return res


func _step_single_bomb_site(
	bomb_dict: Dictionary,
	target_pos: Vector3,
	zone_ring: MeshInstance3D,
	bomb_mesh: MeshInstance3D,
	bomb_mat: StandardMaterial3D,
	delta: float,
	buggy_pos: Vector3,
	speed: float,
	input: InputController,
	campaign: CampaignRules
) -> Dictionary:
	if zone_ring != null and zone_ring.visible:
		var pulse := 0.97 + 0.03 * sin(_elapsed * 4.0)
		zone_ring.scale = Vector3(pulse, 1.0, pulse)

	if not active or failed or completed:
		return {"exploded": false, "blast_hit": false}

	var state := String(bomb_dict.get("state", BombRules.STATE_IDLE))
	if state == BombRules.STATE_IDLE:
		_bomb_progress = 0.0
		_bomb_fuse_remaining = 0.0
		if input != null and input.use_held:
			if BombRules.start_place(bomb_dict, buggy_pos, target_pos, absf(speed)):
				input.rumble(0.15, 0.22, 0.08)
		return {"exploded": false, "blast_hit": false}

	if state == BombRules.STATE_PLACING:
		if input == null or not input.use_held:
			BombRules.cancel_place(bomb_dict)
			_bomb_progress = 0.0
			return {"exploded": false, "blast_hit": false}

		var place_res := BombRules.step_place(bomb_dict, buggy_pos, target_pos, delta, absf(speed))
		var status := String(place_res.get("status", BombRules.STATUS_CANCELLED))
		if status == BombRules.STATUS_ARMED:
			_bomb_progress = 1.0
			_bomb_fuse_remaining = BombRules.FUSE_SEC
			if zone_ring != null:
				zone_ring.visible = false
			if bomb_mesh != null:
				bomb_mesh.visible = true
			if input != null:
				input.rumble(0.32, 0.55, 0.18)
		elif status == BombRules.STATUS_CANCELLED:
			_bomb_progress = 0.0
		else:
			_bomb_progress = float(place_res.get("progress", 0.0))
		return {"exploded": false, "blast_hit": false}

	if state == BombRules.STATE_ARMED:
		var fuse_res := BombRules.step_fuse(bomb_dict, delta)
		_bomb_fuse_remaining = float(fuse_res.get("remaining", 0.0))
		_pulse_bomb_visual(bomb_mesh, bomb_mat, 14.0, 1.2, 4.6, _bomb_fuse_remaining)
		if bool(fuse_res.get("exploded", false)):
			var blast_dmg := BombRules.blast_damage(buggy_pos, target_pos)
			var blast_hit := blast_dmg > 0.0
			if blast_hit:
				_apply_player_damage(blast_dmg, campaign, input)
				if input != null:
					input.rumble(0.85, 1.0, 0.45)
			return {"exploded": true, "blast_hit": blast_hit}

	return {"exploded": false, "blast_hit": false}


func _contract_bomb_ring() -> MeshInstance3D:
	if _contract_site.has("ring"):
		return _contract_site["ring"] as MeshInstance3D
	return _contract_site.get("bomb_zone_ring", null) as MeshInstance3D


func _step_contract_worms(
	step_dt: float,
	buggy_pos: Vector3,
	speed: float,
	boosting: bool,
	noise: float,
	c_rules: Dictionary,
	input: InputController,
	campaign: CampaignRules
) -> bool:
	var just_hit := false
	var noise_limit := float(c_rules.get("noise_limit_m", 0.0))
	_contract_too_loud = noise_limit > 0.0 and noise > noise_limit
	var arch := String(campaign.active_contract.get("archetype", "")) if campaign != null else ""
	var focus_target := _contract_center_pos if arch == ContractRules.ARCH_DEFENSE else buggy_pos
	var player_state := {
		"pos": focus_target if arch == ContractRules.ARCH_DEFENSE else buggy_pos,
		"speed": speed,
		"boosting": boosting,
		"noise_radius": noise,
		"on_rock": WorldRules.is_buggy_on_rock(buggy_pos.x, buggy_pos.z),
		"decoys": _decoys,
	}
	for i in worms.size():
		if _contract_too_loud and String(worms[i].get("phase", "")) == WormRules.PHASE_DORMANT:
			worms[i]["phase"] = WormRules.PHASE_APPROACH
		var next_w := WormRules.step_worm(worms[i], player_state, step_dt, Callable(), _decoys)
		if not completed and bool(next_w.get("just_attacked", false)):
			var atk := next_w.get("last_attack", {}) as Dictionary
			if arch == ContractRules.ARCH_DEFENSE and String(atk.get("kind", "bite")) != "acid_spit":
				_contract_station_hp = maxf(0.0, _contract_station_hp - 16.0)
				if _contract_station_hp <= 0.0:
					failed = true
			elif _apply_worm_attack(atk, next_w, buggy_pos, input, campaign):
				just_hit = true
		worms[i] = next_w
	return just_hit


func _step_contract_active(
	delta: float,
	buggy_pos: Vector3,
	speed: float,
	noise: float,
	alive_count: int,
	input: InputController,
	campaign: CampaignRules
) -> Dictionary:
	if campaign == null or campaign.active_contract.is_empty():
		return {"exploded": false, "blast_hit": false}
	var arch := String(campaign.active_contract.get("archetype", ContractRules.ARCH_CLEAR))
	var res := {"exploded": false, "blast_hit": false}
	if arch == ContractRules.ARCH_BOMB or arch == ContractRules.ARCH_NEST:
		res = _step_single_bomb_site(
			_contract_bomb,
			_contract_center_pos,
			_contract_bomb_ring(),
			_contract_site.get("bomb_mesh", null) as MeshInstance3D,
			_contract_site.get("bomb_mat", null) as StandardMaterial3D,
			delta,
			buggy_pos,
			speed,
			input,
			campaign
		)
		if bool(res.get("exploded", false)):
			_trigger_contract_blast(arch)
			if not failed:
				_finish_contract_objective(campaign, input)
		return res

	if arch == ContractRules.ARCH_DEFENSE:
		_contract_defense_timer = maxf(0.0, _contract_defense_timer - delta)
		if _contract_station_hp <= 0.0:
			failed = true
			return res
		if _contract_defense_timer <= 0.0 or alive_count == 0:
			_finish_contract_objective(campaign, input)
		return res

	if arch == ContractRules.ARCH_RECON:
		var rules := campaign.active_contract.get("rules", {}) as Dictionary
		var limit := float(rules.get("noise_limit_m", 32.0))
		var in_ring := _xz_distance(buggy_pos, _contract_center_pos) <= ContractRules.RECON_SCAN_RADIUS
		if in_ring and (limit <= 0.0 or noise <= limit):
			_contract_recon_progress = minf(1.0, _contract_recon_progress + delta / ContractRules.RECON_SCAN_SEC)
		if _contract_recon_progress >= 1.0:
			_finish_contract_objective(campaign, input)
		return res

	if alive_count == 0:
		_finish_contract_objective(campaign, input)
	return res


func _trigger_contract_blast(arch: String) -> void:
	var b_mesh := _contract_site.get("bomb_mesh", null) as MeshInstance3D
	if b_mesh != null:
		b_mesh.visible = false
	var fx := _contract_site.get("fx", {}) as Dictionary
	var crater := fx.get("crater", null) as MeshInstance3D
	if crater != null:
		crater.visible = true
	var dust := fx.get("dust", null) as GPUParticles3D
	if dust != null:
		dust.restart()
		dust.emitting = true
	if arch == ContractRules.ARCH_NEST:
		var nm := _contract_site.get("nest_mesh", null) as MeshInstance3D
		var nc := _contract_site.get("nest_collapsed", null) as MeshInstance3D
		if nm != null:
			nm.visible = false
		if nc != null:
			nc.visible = true
	var c2 := Vector2(_contract_center_pos.x, _contract_center_pos.z)
	var out_dir := (_contract_approach_xz - c2).normalized()
	if out_dir.length_squared() < 0.01:
		out_dir = Vector2(0.0, 1.0)
	var drop_xz := c2 + out_dir * 11.5
	var loot_kind := CargoRules.LOOT_NEST_ORGAN if arch == ContractRules.ARCH_NEST else CargoRules.LOOT_CLUTCH_EGG
	_spawn_cargo_pickup(Vector3(drop_xz.x, 0.0, drop_xz.y), CargoRules.make_loot(loot_kind, drop_xz))


func _finish_contract_objective(campaign: CampaignRules, input: InputController) -> void:
	_poll_solo_worm_kills()
	completed = true
	active = false
	_hide_all_worms()
	worms.clear()
	_reset_story_director()
	var res := campaign.complete_contract_objective()
	var reward := int(res.get("reward", 0))
	_queue_radio_entry("rhonda", "Цель контракта выполнена! Возвращайся в Гараж PSS за наградой (%d кр.)." % reward, RADIO_LINE_DURATION)
	if input != null:
		input.rumble(0.28, 0.50, 0.24)


func _step_mission4(
	delta: float,
	buggy_pos: Vector3,
	speed: float,
	alive_count: int,
	input: InputController,
	campaign: CampaignRules = null
) -> Dictionary:
	if not active or failed or completed:
		return {"exploded": false, "blast_hit": false}

	var stage_id := String(_story_step_info.get("stage_id", ""))
	var exploded := false
	var blast_hit := false

	if stage_id == "m4_bombs_assault":
		var placing_idx := -1
		for i in _m4_bombs.size():
			if String(_m4_bombs[i].get("state", BombRules.STATE_IDLE)) == BombRules.STATE_PLACING:
				placing_idx = i
				break

		if placing_idx >= 0:
			if input == null or not input.use_held:
				BombRules.cancel_place(_m4_bombs[placing_idx])
				_bomb_progress = 0.0
			else:
				var p_res := BombRules.step_place(
					_m4_bombs[placing_idx],
					buggy_pos,
					_m4_bomb_positions[placing_idx],
					delta,
					absf(speed),
					true
				)
				var p_status := String(p_res.get("status", BombRules.STATUS_CANCELLED))
				if p_status == BombRules.STATUS_ARMED:
					_bomb_progress = 1.0
					if input != null:
						input.rumble(0.32, 0.55, 0.18)
				elif p_status == BombRules.STATUS_CANCELLED:
					_bomb_progress = 0.0
				else:
					_bomb_progress = float(p_res.get("progress", 0.0))
		elif input != null and input.use_held:
			for i in _m4_bombs.size():
				if String(_m4_bombs[i].get("state", BombRules.STATE_IDLE)) == BombRules.STATE_IDLE:
					if BombRules.start_place(_m4_bombs[i], buggy_pos, _m4_bomb_positions[i], absf(speed)):
						input.rumble(0.15, 0.22, 0.08)
						break

		var twin := BombRules.step_twin_bombs(_m4_bombs, delta, BombRules.SYNC_FUSE_SEC)
		var placed := int(twin["placed_count"])
		var all_armed := bool(twin["all_armed"])
		_m4_bombs_placed_count = placed
		if placed == 1 and not all_armed and not _m4_one_bomb_announced:
			_m4_one_bomb_announced = true
			_queue_dialog_beat("m4_one_bomb", RADIO_LINE_DURATION)
		if all_armed and not bool(twin["exploded"]) and not _m4_both_armed_announced:
			_m4_both_armed_announced = true
			_queue_dialog_beat("m4_both_armed", RADIO_LINE_DURATION)
			if input != null:
				input.rumble(0.42, 0.72, 0.25)

		_sync_m4_bomb_visuals(all_armed)
		_bomb_fuse_remaining = float(twin["remaining"]) if all_armed else 0.0
		if all_armed:
			_m4_bomb_state_hud = BombRules.STATE_ARMED
			_bomb_progress = 1.0
		elif placing_idx >= 0 and String(_m4_bombs[placing_idx].get("state", BombRules.STATE_IDLE)) == BombRules.STATE_PLACING:
			_m4_bomb_state_hud = BombRules.STATE_PLACING
		elif placed > 0:
			_m4_bomb_state_hud = BombRules.STATE_ARMED_WAIT
			_bomb_progress = 0.0
		else:
			_m4_bomb_state_hud = BombRules.STATE_IDLE
			_bomb_progress = 0.0

		if bool(twin["exploded"]):
			exploded = true
			_m4_bomb_state_hud = BombRules.STATE_EXPLODED
			_bomb_fuse_remaining = 0.0
			_bomb_progress = 0.0
			_trigger_m4_explosion()
			var raw_blast := 0.0
			for bp in _m4_bomb_positions:
				raw_blast = maxf(raw_blast, BombRules.blast_damage(buggy_pos, bp))
			blast_hit = raw_blast > 0.0
			if blast_hit:
				_apply_player_damage(raw_blast, campaign, input)
				if input != null:
					input.rumble(0.85, 1.0, 0.45)
			if failed:
				return {"exploded": true, "blast_hit": blast_hit}
			_hide_all_worms()
			worms.clear()

	var step := _step_story_common(delta, buggy_pos, speed, alive_count, input, {
		"bomb_state": _m4_bomb_state_hud,
		"bomb_exploded": exploded,
	})
	var comp_id := String(step.get("completed_stage_id", ""))
	if comp_id == "m4_inspect_recon":
		_spawn_zone_worms(4)
		for ring in _m4_bomb_rings:
			if ring != null:
				ring.visible = true
		if input != null:
			input.rumble(0.35, 0.65, 0.25)
	elif not comp_id.is_empty():
		if input != null:
			input.rumble(0.22, 0.42, 0.20)
	if bool(step.get("mission_done", false)):
		completed = true
		_sync_story_inspect_points(4, "", INSPECT_STATE_HIDDEN)
		if input != null:
			input.rumble(0.45, 0.78, 0.35)

	return {"exploded": exploded, "blast_hit": blast_hit}


func _sync_m4_bomb_visuals(all_armed: bool) -> void:
	var ring_pulse := 0.97 + 0.03 * sin(_elapsed * 4.0)
	for i in _m4_bombs.size():
		var st := String(_m4_bombs[i].get("state", BombRules.STATE_IDLE))
		var armed := st == BombRules.STATE_ARMED_WAIT or st == BombRules.STATE_ARMED
		if i < _m4_bomb_rings.size() and _m4_bomb_rings[i] != null:
			_m4_bomb_rings[i].visible = not armed and st != BombRules.STATE_EXPLODED
			_m4_bomb_rings[i].scale = Vector3(ring_pulse, 1.0, ring_pulse)
		var b_mesh: MeshInstance3D = _m4_bomb_meshes[i] if i < _m4_bomb_meshes.size() else null
		var b_mat: StandardMaterial3D = _m4_bomb_mats[i] if i < _m4_bomb_mats.size() else null
		if b_mesh != null:
			b_mesh.visible = armed
		if armed:
			var rem := maxf(0.0, BombRules.SYNC_FUSE_SEC - float(_m4_bombs[i].get("fuse_t", 0.0))) if all_armed else -1.0
			_pulse_bomb_visual(b_mesh, b_mat, 14.0 if all_armed else 4.5, 1.2, 4.6 if all_armed else 2.4, rem)


func _trigger_m4_explosion() -> void:
	if _track != null:
		_track.clear_zone_obstacles(WorldRules.M4_BLOCKADE_ZONE_ID)
	for i in _m4_bomb_meshes.size():
		if _m4_bomb_meshes[i] != null:
			_m4_bomb_meshes[i].visible = false
	for i in _m4_bomb_rings.size():
		if _m4_bomb_rings[i] != null:
			_m4_bomb_rings[i].visible = false
	if _m4_crater_ring != null:
		_m4_crater_ring.visible = true

	if _m4_blast_light != null:
		_m4_blast_light.visible = true
		_m4_blast_light.light_energy = 18.0
		if _m4_flash_tween != null and _m4_flash_tween.is_valid():
			_m4_flash_tween.kill()
		_m4_flash_tween = create_tween()
		_m4_flash_tween.tween_property(_m4_blast_light, "light_energy", 0.0, 0.28)
		_m4_flash_tween.tween_callback(func() -> void:
			if _m4_blast_light != null:
				_m4_blast_light.visible = false
		)

	if _m4_blast_dust != null:
		_m4_blast_dust.restart()
		_m4_blast_dust.emitting = true

	if _m4_barricade != null:
		if _m4_barricade_tween != null and _m4_barricade_tween.is_valid():
			_m4_barricade_tween.kill()
		_m4_barricade_tween = create_tween().set_parallel(true)
		_m4_barricade_tween.tween_property(
			_m4_barricade,
			"position:y",
			_m4_barricade_base_y - 6.6,
			0.55
		).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_m4_barricade_tween.tween_property(
			_m4_barricade,
			"rotation",
			Vector3(0.18, 0.06, -0.14),
			0.55
		).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


func _step_m4_acid(
	delta: float,
	buggy_pos: Vector3,
	input: InputController,
	campaign: CampaignRules = null
) -> bool:
	var hit := false
	if _acid_pool_sfx_timer > 0.0:
		_acid_pool_sfx_timer = maxf(0.0, _acid_pool_sfx_timer - delta)

	var spit_res := WormRules.step_acid_spits(_acid_spits, buggy_pos, delta)
	_acid_spits = spit_res["spits"]
	var new_pools: Array = spit_res["new_pools"]
	for np: Dictionary in new_pools:
		if _acid_pools.size() >= MAX_ACID_POOL_FX:
			_acid_pools.pop_front()
		_acid_pools.append(np)
	var imp_dmg := float(spit_res["impact_damage"])
	if imp_dmg > 0.0:
		_apply_player_damage(imp_dmg, campaign, input)
		hit = true

	var pool_res := WormRules.step_acid_pools(_acid_pools, buggy_pos, delta)
	_acid_pools = pool_res["pools"]
	var p_dmg := float(pool_res["pool_damage"])
	if p_dmg > 0.0:
		_apply_player_damage(p_dmg, campaign, input, false)
		if _acid_pool_sfx_timer <= 0.0:
			_acid_pool_sfx_timer = 0.45
			hit = true
			if input != null:
				input.rumble(0.28, 0.40, 0.14)
	return hit


func _build_acid_fx() -> void:
	var spit_sphere := SphereMesh.new()
	spit_sphere.radius = 0.42
	spit_sphere.height = 0.84
	spit_sphere.radial_segments = 8
	spit_sphere.rings = 4
	var spit_mat := StandardMaterial3D.new()
	spit_mat.albedo_color = Color(0.42, 1.0, 0.28)
	spit_mat.emission_enabled = true
	spit_mat.emission = Color(0.32, 1.0, 0.22)
	spit_mat.emission_energy_multiplier = 2.6
	spit_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	for i in MAX_ACID_SPIT_FX:
		var mi := MeshInstance3D.new()
		mi.name = "AcidSpit_%d" % i
		mi.mesh = spit_sphere
		mi.material_override = spit_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		_worms_root.add_child(mi)
		_acid_spit_fx.append(mi)

	var pool_cyl := CylinderMesh.new()
	pool_cyl.top_radius = 1.0
	pool_cyl.bottom_radius = 1.04
	pool_cyl.height = 0.07
	pool_cyl.radial_segments = 16

	for i in MAX_ACID_POOL_FX:
		var pmat := StandardMaterial3D.new()
		pmat.albedo_color = Color(0.30, 0.94, 0.20, 0.68)
		pmat.emission_enabled = true
		pmat.emission = Color(0.26, 0.96, 0.18)
		pmat.emission_energy_multiplier = 1.8
		pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		pmat.roughness = 0.35
		var pmi := MeshInstance3D.new()
		pmi.name = "AcidPool_%d" % i
		pmi.mesh = pool_cyl
		pmi.material_override = pmat
		pmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pmi.visible = false
		_worms_root.add_child(pmi)
		_acid_pool_fx.append(pmi)


func _sync_m4_acid_fx() -> void:
	for i in _acid_spit_fx.size():
		var fx := _acid_spit_fx[i]
		if fx == null:
			continue
		if i < _acid_spits.size():
			var pos := _acid_spits[i].get("pos", Vector3.ZERO) as Vector3
			fx.visible = true
			fx.global_position = pos
			var sc := 1.0 + 0.16 * sin(_elapsed * 18.0 + float(i))
			fx.scale = Vector3.ONE * sc
		else:
			fx.visible = false

	for i in _acid_pool_fx.size():
		var pfx := _acid_pool_fx[i]
		if pfx == null:
			continue
		if i < _acid_pools.size():
			var pool := _acid_pools[i]
			var pc := pool.get("pos", Vector3.ZERO) as Vector3
			var pr := float(pool.get("radius", WormRules.ACID_SPLASH_RADIUS))
			var dur := maxf(float(pool.get("max_life", pool.get("duration", WormRules.ACID_POOL_DURATION))), 0.1)
			var frac := clampf(float(pool.get("life", pool.get("remaining", dur))) / dur, 0.0, 1.0)
			pfx.visible = true
			pfx.global_position = Vector3(pc.x, _sample_y(pc.x, pc.z) + 0.06, pc.z)
			pfx.scale = Vector3(pr, 1.0, pr)
			var pmat := pfx.material_override as StandardMaterial3D
			if pmat != null:
				var fade := minf(frac * 2.0, 1.0)
				pmat.albedo_color.a = 0.68 * fade
				pmat.emission_energy_multiplier = 1.8 * fade
		else:
			pfx.visible = false


func _step_decoys_logic(
	delta: float,
	buggy_pos: Vector3,
	buggy_fwd: Vector3,
	input: InputController
) -> void:
	_decoy_cooldown = maxf(0.0, _decoy_cooldown - delta)
	if active and not failed and not completed and input != null and input.decoy_pressed and _decoy_cooldown <= 0.0:
		var fwd2 := Vector2(buggy_fwd.x, buggy_fwd.z)
		var land_raw := WormRules.compute_decoy_throw_pos(buggy_pos, fwd2)
		var landing := Vector3(land_raw.x, _sample_y(land_raw.x, land_raw.z), land_raw.z)
		var launch := buggy_pos + Vector3(0.0, 1.15, 0.0)
		_decoy_seq += 1
		if _decoys.size() >= MAX_ACTIVE_DECOYS:
			_decoys.pop_front()
		_decoys.append(WormRules.make_decoy("decoy_%d" % _decoy_seq, landing, launch))
		_decoy_cooldown = WormRules.DECOY_COOLDOWN
		input.rumble(0.25, 0.45, 0.16)
	_decoys = WormRules.step_decoys(_decoys, delta)


func _consume_decoy_ids(consumed_ids: Array) -> void:
	if consumed_ids.is_empty():
		return
	for did_var: Variant in consumed_ids:
		var did := String(did_var)
		for i in _decoys.size():
			if String(_decoys[i].get("id", "")) == did:
				_decoys[i]["destroyed"] = true
	_decoys = WormRules.step_decoys(_decoys, 0.0)


func _build_decoy_fx() -> void:
	var packed := load(DECOY_MODEL_PATH) as PackedScene
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.85
	ring_mesh.outer_radius = 1.0
	ring_mesh.rings = 24
	ring_mesh.ring_segments = 6

	for i in MAX_ACTIVE_DECOYS:
		var slot := Node3D.new()
		slot.name = "VibroDecoySlot_%d" % i
		slot.visible = false
		_worms_root.add_child(slot)

		var body: Node3D = null
		if packed != null:
			body = packed.instantiate() as Node3D
			body.scale = Vector3.ONE * 1.35
			for node in body.find_children("*", "MeshInstance3D", true, false):
				var mi := node as MeshInstance3D
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				if mi.mesh != null:
					for s in mi.mesh.get_surface_count():
						var mat := mi.get_active_material(s)
						if mat is BaseMaterial3D:
							(mat as BaseMaterial3D).vertex_color_use_as_albedo = true
			slot.add_child(body)

		var rmat := StandardMaterial3D.new()
		rmat.albedo_color = Color(0.24, 0.96, 0.90, 0.78)
		rmat.emission_enabled = true
		rmat.emission = Color(0.24, 0.96, 0.90)
		rmat.emission_energy_multiplier = 2.0
		rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

		var ring := MeshInstance3D.new()
		ring.name = "DecoyPulseRing"
		ring.mesh = ring_mesh
		ring.material_override = rmat
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.position = Vector3(0.0, 0.10, 0.0)
		slot.add_child(ring)

		_decoy_nodes.append({
			"slot": slot,
			"body": body,
			"ring": ring,
			"ring_mat": rmat,
		})


func _sync_decoy_fx() -> void:
	for i in _decoy_nodes.size():
		var entry := _decoy_nodes[i]
		var slot := entry.get("slot", null) as Node3D
		if slot == null:
			continue
		if i < _decoys.size():
			var d := _decoys[i]
			var pos := d.get("pos", Vector3.ZERO) as Vector3
			var landed := float(d.get("flight_t", 0.0)) <= 0.0
			slot.visible = true
			slot.global_position = pos
			var body := entry.get("body", null) as Node3D
			if body != null:
				body.position.y = 0.06 * absf(sin(_elapsed * 14.0)) if landed else 0.0
			var ring := entry.get("ring", null) as MeshInstance3D
			var rmat := entry.get("ring_mat", null) as StandardMaterial3D
			if ring != null:
				ring.visible = landed
				if landed:
					var cyc := fposmod(_elapsed * 1.25 + float(i) * 0.4, 1.0)
					var r_sc := lerpf(0.8, 6.2, cyc)
					ring.scale = Vector3(r_sc, 0.16, r_sc)
					if rmat != null:
						rmat.albedo_color.a = (1.0 - cyc) * 0.78
						rmat.emission_energy_multiplier = (1.0 - cyc) * 2.2
		else:
			slot.visible = false


func _apply_player_damage(
	raw_dmg: float,
	campaign: CampaignRules,
	input: InputController,
	rumble_heavy: bool = true
) -> float:
	if raw_dmg <= 0.0:
		return 0.0
	var mult := campaign.get_damage_multiplier() if campaign != null else 1.0
	var final_dmg := raw_dmg * mult
	player_hp = maxf(0.0, player_hp - final_dmg)
	if rumble_heavy and input != null:
		input.rumble(0.65, 0.90, 0.28)
	if player_hp <= 0.0 and not failed:
		failed = true
		_clear_radio_state()
		if campaign != null:
			var lost := campaign.lose_cargo_on_death()
			if int(lost.get("lost_value", 0)) > 0:
				_cargo_toast = "Груз потерян при гибели (-%d кр.)" % int(lost.get("lost_value", 0))
				_cargo_toast_t = 4.0
	return final_dmg


func _max_hp(campaign: CampaignRules) -> float:
	return campaign.get_max_hp() if campaign != null else PLAYER_MAX_HP


func _is_worm_rock_blocked(x: float, z: float) -> bool:
	return WorldRules.is_rock_blocked_for_worm(x, z)


func _is_m6_rock_cover(x: float, z: float) -> bool:
	var q_xz := Vector2(_m6_bomb_pos.x, _m6_bomb_pos.z) if _m6_bomb_pos != Vector3.ZERO else BossRules.QUARRY_CENTER_XZ
	return BossRules.is_point_on_quarry_cover(x, z, q_xz, 0.55) or WorldRules.quarry_rim_rock_mask(x, z) >= 0.76


func _trigger_m2_explosion() -> void:
	if _bomb_mesh != null:
		_bomb_mesh.visible = false
	if _crater_ring != null:
		_crater_ring.visible = true
	if _clutch_glow_light != null:
		_clutch_glow_light.visible = false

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
	var c1 := Vector2(_cave_zone_pos.x, _cave_zone_pos.z) + Vector2(9.0, 10.0)
	var c2 := Vector2(_cave_zone_pos.x, _cave_zone_pos.z) + Vector2(-8.0, 11.5)
	_spawn_cargo_pickup(Vector3(c1.x, 0.0, c1.y), CargoRules.make_loot(CargoRules.LOOT_CLUTCH_EGG, c1))
	_spawn_cargo_pickup(Vector3(c2.x, 0.0, c2.y), CargoRules.make_loot(CargoRules.LOOT_CLUTCH_EGG, c2))


func _step_mission3(
	delta: float,
	buggy_pos: Vector3,
	speed: float,
	input: InputController,
	campaign: CampaignRules = null
) -> bool:
	if not active or failed or completed:
		return false

	var stage_id := String(_story_step_info.get("stage_id", ""))
	var player_hit := false
	var defense_done := false
	var alive_positions: Array[Vector3] = []

	if stage_id == "m3_defend_waves":
		for i in worms.size():
			var w := worms[i]
			if bool(w.get("dead", false)) or float(w.get("hp", WormRules.WORM_HP)) <= 0.0:
				continue

			var w_pos := w.get("pos", Vector3.ZERO) as Vector3
			var target_kind := StationRules.pick_target(w_pos, buggy_pos, _station_door_pos)
			if String(w.get("phase", "")) == WormRules.PHASE_DORMANT:
				w["phase"] = WormRules.PHASE_APPROACH
			if target_kind == StationRules.TARGET_STATION and not bool(w.get("targeting_decoy", false)) and String(w.get("phase", "")) == WormRules.PHASE_APPROACH:
				w["target_pos"] = _station_door_pos

			var target_pos := _station_door_pos if target_kind == StationRules.TARGET_STATION else buggy_pos
			var target_state := {
				"pos": target_pos,
				"speed": 0.0,
				"noise_radius": 30.0,
				"decoys": _decoys,
			}
			var next_w := WormRules.step_worm(w, target_state, delta, Callable(), _decoys)
			if bool(next_w.get("just_attacked", false)):
				var atk: Dictionary = next_w.get("last_attack", {})
				if target_kind == StationRules.TARGET_PLAYER and bool(atk.get("hit", false)):
					_apply_player_damage(float(atk.get("damage", WormRules.DAMAGE_PER_HIT)), campaign, input)
					player_hit = true
				_consume_decoy_ids(atk.get("consumed_decoy_ids", []) as Array)
			worms[i] = next_w
			if not bool(next_w.get("dead", false)) and float(next_w.get("hp", WormRules.WORM_HP)) > 0.0:
				alive_positions.append(next_w.get("pos", Vector3.ZERO) as Vector3)

		var st_res := StationRules.step_station(_station, worms, _station_door_pos, buggy_pos, delta)
		if _door_ring != null:
			var ring_pulse := 0.97 + 0.03 * sin(_elapsed * 4.0)
			_door_ring.scale = Vector3(ring_pulse, 1.0, ring_pulse)
			if _door_ring_mat != null:
				var chewing := int(st_res.get("chewing", 0)) > 0
				var ring_col := Color(1.0, 0.30, 0.16, 0.86) if chewing else Color(0.28, 0.82, 1.0, 0.72)
				_door_ring_mat.albedo_color = ring_col
				_door_ring_mat.emission = Color(ring_col.r, ring_col.g, ring_col.b)

		if bool(st_res.get("destroyed", false)):
			failed = true
			_clear_radio_state()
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
				_queue_dialog_beat("m3_wave2", RADIO_LINE_DURATION)
			elif _current_wave_index == 2:
				_queue_dialog_beat("m3_wave3", RADIO_LINE_DURATION)
		elif bool(wave_res.get("done", false)):
			defense_done = true
	else:
		if _door_ring != null and _door_ring_mat != null:
			_door_ring_mat.albedo_color = Color(0.28, 0.82, 1.0, 0.72)
			_door_ring_mat.emission = Color(0.28, 0.82, 1.0)

	var door_xz := Vector2(_station_door_pos.x, _station_door_pos.z)
	var outside := stage_id == "m3_defend_waves" and Vector2(buggy_pos.x, buggy_pos.z).distance_to(door_xz) > StationRules.LEASH_RADIUS
	var step := _step_story_common(delta, buggy_pos, speed, alive_positions.size(), input, {
		"defense_done": defense_done,
		"outside_leash": outside,
		"station_door_xz": door_xz,
	})
	var comp_id := String(step.get("completed_stage_id", ""))
	if comp_id == "m3_activate_terminal":
		_start_station_first_wave()
		if input != null:
			input.rumble(0.35, 0.65, 0.25)
	elif comp_id == "m3_defend_waves":
		_hide_all_worms()
		worms.clear()
		if input != null:
			input.rumble(0.22, 0.40, 0.18)
	elif not comp_id.is_empty():
		if input != null:
			input.rumble(0.25, 0.45, 0.20)
	if bool(step.get("mission_done", false)):
		completed = true
		_sync_story_inspect_points(3, "", INSPECT_STATE_HIDDEN)
		if input != null:
			input.rumble(0.30, 0.55, 0.25)

	return player_hit


func _spawn_station_wave(wave_idx: int, count: int) -> void:
	_poll_solo_worm_kills()
	worms.clear()
	_prev_worm_positions.clear()
	_worm_headings.clear()
	var arc := WorldRules.compute_front_arc(Vector2(0.0, -1.0))
	var arc_min := arc.x
	var arc_max := arc.y
	var span := arc_max - arc_min
	var avoid_origin := M3_SPAWN_XZ if wave_idx == 0 else Vector2(_station_door_pos.x, _station_door_pos.z)

	var max_ext := WorldRules.WORLD_HALF_EXTENT - 40.0
	for i in count:
		var t0 := float(i) / float(maxi(count, 1))
		var t1 := float(i + 1) / float(maxi(count, 1))
		var sp_xz := Vector2.ZERO
		for _attempt in 8:
			var ang := _wave_rng.randf_range(arc_min + span * t0, arc_min + span * t1)
			var dist := _wave_rng.randf_range(WAVE_SPAWN_MIN_R, WAVE_SPAWN_MAX_R)
			var cx := _station_pos.x + cos(ang) * dist
			var cz := _station_pos.z + sin(ang) * dist
			if absf(cx) > max_ext or absf(cz) > max_ext:
				continue
			if wave_idx == 0 and Vector2(cx, cz).distance_to(avoid_origin) < 30.0:
				continue
			sp_xz = Vector2(cx, cz)
			break
		if sp_xz == Vector2.ZERO:
			var fallback_ang := arc_min + span * ((t0 + t1) * 0.5)
			var fallback_r := (WAVE_SPAWN_MIN_R + WAVE_SPAWN_MAX_R) * 0.5
			sp_xz = Vector2(
				clampf(_station_pos.x + cos(fallback_ang) * fallback_r, -max_ext, max_ext),
				clampf(_station_pos.z + sin(fallback_ang) * fallback_r, -max_ext, max_ext)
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
	if _mission_no == 5:
		return M5_WORM_SPAWNS
	if _mission_no == 4:
		return M4_WORM_SPAWNS
	return WORM_SPAWNS_M2_XZ if _mission_no == 2 else WORM_SPAWNS_M1_XZ


func _hud_title(campaign: CampaignRules) -> String:
	if campaign != null and campaign.is_contract_mode():
		var c := campaign.active_contract
		return "Контракт · %s (%s)" % [String(c.get("archetype_title", "Заказ")), String(c.get("difficulty_title", ""))]
	if campaign != null and campaign.mode == CampaignRules.MODE_TRANSIT:
		var cfg := WorldRules.get_zone_config(campaign.target_mission_no)
		return "Перегон → Миссия %d: %s" % [campaign.target_mission_no, String(cfg["title"])]
	if campaign != null and campaign.mode == CampaignRules.MODE_CLEANUP:
		return "Финал · Зачистка долины (6/6)"
	if campaign != null and campaign.mode == CampaignRules.MODE_EPILOGUE:
		return "Финал · База PSS в Перфекшне"
	if campaign != null and campaign.mode == CampaignRules.MODE_FREEROAM:
		if campaign.credits > 0:
			return "Гараж PSS · Кредиты: %d кр." % campaign.credits
		return "Долина Перфекшн · Зачищено 100%"
	var cur_cfg := WorldRules.get_zone_config(_mission_no)
	return "Миссия %d: %s" % [_mission_no, String(cur_cfg["title"])]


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


func _current_objective(
	alive_count: int,
	buggy_pos: Vector3,
	campaign: CampaignRules,
	waypoint: Dictionary
) -> String:
	var txt := ""
	if failed:
		var station_lost := _mission_no == 3 and float(_station.get("hp", 0.0)) <= 0.0
		txt = "Станция разрушена" if station_lost else "Багги уничтожен"
	elif campaign != null and campaign.is_contract_mode():
		txt = _contract_objective(campaign, waypoint)
	elif campaign != null and campaign.mode == CampaignRules.MODE_TRANSIT:
		var dist := roundi(float(waypoint.get("distance", 0.0)))
		var sector := String(waypoint.get("sector", ""))
		var repair_hint := " · Гараж PSS: ремонт" if (campaign.garage_repair_ready and player_hp < _max_hp(campaign) - 0.1) else ""
		txt = "Доберись до зоны (%s, %d м)%s" % [sector, dist, repair_hint]
	elif campaign != null and campaign.mode == CampaignRules.MODE_CLEANUP:
		txt = "Добить последних оторвавшихся особей: осталось %d/%d" % [alive_count, CampaignRules.CLEANUP_TOTAL]
	elif campaign != null and campaign.mode == CampaignRules.MODE_EPILOGUE:
		txt = String(_epilogue_step_info.get("objective", "Вернись к штабу PSS и передай досье [E]"))
	elif campaign != null and campaign.mode == CampaignRules.MODE_FREEROAM:
		if _outro_active:
			txt = "Долина зачищена на 100%! ([Enter] — к экрану победы)"
		elif not _contract_notice_toast.is_empty():
			txt = "%s · [E] у Гаража PSS — Доска заказов" % _contract_notice_toast
		else:
			txt = "Свободная охота · [E] у Гаража PSS или [Esc] — Доска заказов"
	elif completed:
		txt = "Миссия выполнена"
	else:
		txt = _active_mission_objective(alive_count, buggy_pos)
	return txt


func _contract_objective(campaign: CampaignRules, waypoint: Dictionary) -> String:
	if campaign.mode == CampaignRules.MODE_CONTRACT_TRANSIT:
		var dist := roundi(float(waypoint.get("distance", 0.0)))
		var zname := String(campaign.active_contract.get("zone_title", ""))
		return "Выезд к зоне контракта (%s, %d м)" % [zname, dist]
	if campaign.mode == CampaignRules.MODE_CONTRACT_RETURN:
		var rdist := roundi(float(waypoint.get("distance", 0.0)))
		var reward := int(campaign.active_contract.get("reward", 0))
		return "Сдай отчёт в Гараже PSS (%d м · +%d кр.)" % [rdist, reward]
	return String(campaign.active_contract.get("objective_hint", "Выполни условия контракта"))


func _m6_objective(alive_count: int) -> String:
	var msg := ""
	if _m6_stage == BossRules.STAGE_GUARDS:
		var wv := mini(int(_m6_guard_state.get("wave", 1)), BossRules.GUARD_WAVE_SIZES.size())
		msg = "Волна стражи %d/%d (%d) · держи вибро-колышки [G]" % [wv, BossRules.GUARD_WAVE_SIZES.size(), alive_count]
	elif _m6_stage == BossRules.STAGE_BOSS:
		var pct := roundi((_m6_boss_hp / maxf(BossRules.BOSS_HP, 1.0)) * 100.0)
		msg = "Слепой роющий (%d%%) · замани [G] и бей в пасть!" % pct
	else:
		var b_armed := String(_m6_bomb.get("state", BombRules.STATE_IDLE)) == BombRules.STATE_ARMED
		msg = "Уезжай из карьера! Подрыв %.0f с" % maxf(_bomb_fuse_remaining, 0.0) if b_armed else "Установи термобарический заряд [E] у логова"
	return msg


func _active_mission_objective(alive_count: int, buggy_pos: Vector3) -> String:
	var msg := "Вернись к воротам ранчо" if alive_count == 0 else "Уничтожь грабоидов у воронки"
	if StoryRules.has_story_stages(_mission_no) and not _story_step_info.is_empty():
		var st_id := String(_story_step_info.get("stage_id", ""))
		if _mission_no == 2 and String(_bomb.get("state", BombRules.STATE_IDLE)) == BombRules.STATE_ARMED:
			return "БЕГИ ИЗ ЗОНЫ ВЗРЫВА! Бомба %.0f с" % maxf(_bomb_fuse_remaining, 0.0)
		if st_id == "m3_defend_waves" and active and _xz_distance(buggy_pos, _station_door_pos) > StationRules.LEASH_RADIUS:
			return "Вернись к станции!"
		if st_id == "m4_bombs_assault":
			return "Уезжай на восток! Подрыв %.0f с" % maxf(_bomb_fuse_remaining, 0.0) if _m4_bomb_state_hud == BombRules.STATE_ARMED else "Заложи заряды A и B [E] (%d/2)" % _m4_bombs_placed_count
		if st_id == "m5_assault_mine":
			if not bool(_m5_generator.get("destroyed", false)):
				var gen_pct := roundi((float(_m5_generator.get("hp", 0.0)) / maxf(float(_m5_generator.get("max_hp", MineRules.GENERATOR_HP)), 1.0)) * 100.0)
				return "Уничтожь сейсмогенератор «ГеоТек» (%d%%)" % gen_pct
			return "Добей оставшихся грабоидов (%d)" % alive_count
		if st_id == "m6_quarry_battle":
			return _m6_objective(alive_count)
		var story_obj := String(_story_step_info.get("objective", ""))
		if not story_obj.is_empty():
			return story_obj
	if _mission_no == 6:
		msg = _m6_objective(alive_count)
	elif _mission_no == 5:
		if not bool(_m5_generator.get("destroyed", false)):
			var hp_pct := roundi((float(_m5_generator.get("hp", 0.0)) / maxf(float(_m5_generator.get("max_hp", MineRules.GENERATOR_HP)), 1.0)) * 100.0)
			msg = "Уничтожь сейсмогенератор «ГеоТек» (%d%%)" % hp_pct
		else:
			msg = "Добей оставшихся грабоидов (%d)" % alive_count
	elif _mission_no == 4:
		if _m4_bomb_state_hud == BombRules.STATE_ARMED:
			msg = "Уезжай из каньона! Подрыв %.0f с" % maxf(_bomb_fuse_remaining, 0.0)
		else:
			msg = "Заложи 2 заряда [E] в каньоне (%d/2)" % _m4_bombs_placed_count
	elif _mission_no == 3:
		var outside_leash := active and _xz_distance(buggy_pos, _station_door_pos) > StationRules.LEASH_RADIUS
		msg = "Вернись к станции!" if outside_leash else "Защити станцию от волн грабоидов"
	elif _mission_no == 2:
		var armed := String(_bomb.get("state", BombRules.STATE_IDLE)) == BombRules.STATE_ARMED
		msg = "Уезжай! Бомба %.0f с" % maxf(_bomb_fuse_remaining, 0.0) if armed else "Поставь бомбу у кладки [E]"
	return msg


func _worm_face_dir(wid: String, w_pos: Vector3, buggy_pos: Vector3) -> Vector3:
	if _mission_no == 3 and StationRules.pick_target(w_pos, buggy_pos, _station_door_pos) == StationRules.TARGET_STATION:
		var to_door := _station_door_pos - w_pos
		if to_door.length_squared() > 0.001:
			return to_door
	var to_buggy := buggy_pos - w_pos
	if to_buggy.length_squared() > 0.001:
		return to_buggy
	if _worm_headings.has(wid):
		return _worm_headings[wid] as Vector3
	return Vector3.FORWARD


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


func _queue_dialog_beat(beat_id: String, duration: float, interrupt: bool = true) -> void:
	var entries := DialogRules.get_beat(beat_id)
	if entries.is_empty():
		return
	if interrupt:
		_clear_radio_state()
	_radio_queue = DialogRules.enqueue_beat(_radio_queue, beat_id, duration, interrupt)
	if _radio_timer <= 0.0 and _radio_body.is_empty() and not _radio_queue.is_empty():
		advance_radio()


func _queue_radio_entry(speaker: String, body: String, duration: float, c_id: String = "", interrupt: bool = true) -> void:
	if body.is_empty():
		return
	if interrupt:
		_clear_radio_state()
	_radio_queue = DialogRules.enqueue_entry(_radio_queue, speaker, body, duration, c_id, interrupt)
	if _radio_timer <= 0.0 and _radio_body.is_empty() and not _radio_queue.is_empty():
		advance_radio()


func _ensure_radio_player() -> void:
	if _radio_player == null:
		_radio_player = AudioStreamPlayer.new()
		_radio_player.name = "RadioVoicePlayer"
		_radio_player.volume_db = -1.5
		add_child(_radio_player)


func _play_radio_entry(speaker: String, body: String, duration: float, c_id: String = "") -> void:
	var sp_name := String((DialogRules.SPEAKER_PROFILES.get(speaker, {}) as Dictionary).get("name", speaker))
	_radio_speaker = speaker
	_radio_body = body
	_radio_clip_id = c_id
	_radio_text = "%s: «%s»" % [sp_name, body] if not sp_name.is_empty() else body

	var audio_len := 0.0
	_ensure_radio_player()
	_radio_player.stop()
	var audio_path := DialogRules.clip_path(c_id)
	if not audio_path.is_empty() and ResourceLoader.exists(audio_path):
		var stream := load(audio_path) as AudioStream
		if stream != null:
			audio_len = stream.get_length()
			_radio_player.stream = stream
			_radio_player.stream_paused = _radio_paused
			_radio_player.play()
		else:
			_radio_player.stream = null
	else:
		_radio_player.stream = null

	_radio_duration = DialogRules.resolve_voiced_duration(duration, audio_len)
	_radio_timer = _radio_duration


func _step_radio(delta: float) -> void:
	if _radio_timer <= 0.0 or _radio_paused:
		return
	_radio_timer = DialogRules.step_timer(_radio_timer, delta, _radio_paused)
	if _radio_timer <= 0.0:
		advance_radio()


func _build_worm_visuals() -> void:
	for i in MAX_SHARED_WORMS:
		var vis := WormVisual.new()
		vis.name = "WormVisual_%d" % i
		vis.set_terrain(_track)
		vis.visible = false
		_worms_root.add_child(vis)
		_visuals.append(vis)


func build_defense_site(
	parent_root: Node3D,
	station_xz: Vector2,
	door_offset_z: float = STATION_DOOR_OFFSET_Z,
	zone_id: int = 3
) -> Dictionary:
	var st_pos := Vector3(station_xz.x, _sample_y(station_xz.x, station_xz.y), station_xz.y)
	var door_z := station_xz.y - door_offset_z
	var door_pos := Vector3(station_xz.x, _sample_y(station_xz.x, door_z), door_z)
	var st_root := Node3D.new()
	st_root.name = "SeismicStation"
	st_root.position = st_pos
	st_root.rotation.y = PI
	parent_root.add_child(st_root)

	var bunker := _make_prop_node("StationBunker", "landmarks", Vector3(0.0, -0.15, 0.0), 0.0, Vector3.ONE, st_root, true)
	bunker.name = "StationBlock"

	var door := _make_prop_node("StationAirlockDoor", "landmarks", Vector3(0.0, 1.82, door_offset_z - 0.12), 0.0, Vector3.ONE, st_root, true)
	door.name = "StationDoor"

	var pedestal_mesh := BoxMesh.new()
	pedestal_mesh.size = Vector3(2.2, 0.85, 2.2)
	var pedestal_mat := StandardMaterial3D.new()
	pedestal_mat.albedo_color = Color(0.28, 0.30, 0.32)
	pedestal_mat.roughness = 0.85
	var pedestal := MeshInstance3D.new()
	pedestal.name = "DishPedestal"
	pedestal.mesh = pedestal_mesh
	pedestal.material_override = pedestal_mat
	pedestal.position = Vector3(3.2, 4.95, -1.4)
	st_root.add_child(pedestal)

	var dish := _make_prop_node("StationDishTower", "landmarks", Vector3(3.2, 5.15, -1.4), 0.3, Vector3(1.12, 1.0, 1.12), st_root, true)
	dish.name = "AntennaMast"

	var beacon_mesh := SphereMesh.new()
	beacon_mesh.radius = 0.45
	beacon_mesh.height = 0.90
	beacon_mesh.radial_segments = 10
	beacon_mesh.rings = 6

	var beacon_mat := StandardMaterial3D.new()
	beacon_mat.albedo_color = Color(1.0, 0.18, 0.12)
	beacon_mat.emission_enabled = true
	beacon_mat.emission = Color(1.0, 0.14, 0.08)
	beacon_mat.emission_energy_multiplier = 2.0
	beacon_mat.roughness = 0.30

	var beacon := MeshInstance3D.new()
	beacon.name = "AntennaBeacon"
	beacon.mesh = beacon_mesh
	beacon.material_override = beacon_mat
	beacon.position = Vector3(3.2, 13.95, -1.4)
	st_root.add_child(beacon)

	var pad_light := OmniLight3D.new()
	pad_light.name = "PadFloodLight"
	pad_light.light_color = Color(1.0, 0.83, 0.56)
	pad_light.omni_range = 28.0
	pad_light.light_energy = 2.6
	pad_light.shadow_enabled = false
	pad_light.position = Vector3(0.0, 4.4, 6.2)
	st_root.add_child(pad_light)

	var side_light := OmniLight3D.new()
	side_light.name = "CompoundCoolLight"
	side_light.light_color = Color(0.55, 0.78, 1.0)
	side_light.omni_range = 20.0
	side_light.light_energy = 1.5
	side_light.shadow_enabled = false
	side_light.position = Vector3(-5.2, 3.8, -1.8)
	st_root.add_child(side_light)

	var st_basis := Basis(Vector3.UP, PI)
	if _track != null:
		_track.register_mission_obb(st_pos.x, st_pos.z, 6.3, 4.9, PI, zone_id)
		_track.register_mission_obstacle(st_pos + Vector3(0.0, 2.5, 0.0), 5.6, zone_id)

	for entry: Array in [
		[Vector3(-9.5, 0.0, 7.6), -0.45],
		[Vector3(-6.2, 0.0, 9.2), -0.18],
		[Vector3(6.2, 0.0, 9.2), 0.18],
		[Vector3(9.5, 0.0, 7.6), 0.45],
	]:
		var bp: Vector3 = entry[0]
		var b_yaw := float(entry[1])
		var world_b := st_pos + st_basis * bp
		var ground_y := _sample_footprint_min(world_b.x, world_b.z, 1.4, 0.6)
		var by := ground_y - st_pos.y - 0.06
		_make_prop_node("ConcreteBarrier", "landmarks", Vector3(bp.x, by, bp.z), b_yaw, Vector3.ONE, st_root, true)
		if _track != null:
			_track.register_mission_obb(world_b.x, world_b.z, 1.45, 0.48, PI + b_yaw, zone_id)

	for entry: Array in [
		[Vector3(-7.4, 0.0, 1.6), 0.5],
		[Vector3(7.4, 0.0, -2.2), -0.7],
	]:
		var dp: Vector3 = entry[0]
		var world_d := st_pos + st_basis * dp
		var dy := _sample_footprint_min(world_d.x, world_d.z, 0.9) - st_pos.y - 0.06
		_make_prop_node("BarrelCrate", "props", Vector3(dp.x, dy, dp.z), float(entry[1]), Vector3.ONE * 1.1, st_root, true)
		if _track != null:
			_track.register_mission_circle(world_d.x, world_d.z, 1.0, zone_id)

	for sx: float in [-11.5, 11.5]:
		var world_p := st_pos + st_basis * Vector3(sx, 0.0, 10.8)
		var py := _sample_footprint_min(world_p.x, world_p.z, 0.4) - st_pos.y - 0.08
		_make_prop_node("PowerPole", "props", Vector3(sx, py, 10.8), 0.0, Vector3.ONE, st_root, true)
		if _track != null:
			_track.register_mission_circle(world_p.x, world_p.z, 0.40, zone_id)

	if zone_id == 3:
		var term_local := Vector3(-2.65, 0.0, 5.45)
		var term_w := st_pos + st_basis * term_local
		var term_y := _sample_footprint_min(term_w.x, term_w.z, 0.6) - st_pos.y - 0.02
		_make_prop_node("PssLogTerminal", "landmarks", Vector3(term_local.x, term_y, term_local.z), 0.25, Vector3.ONE, st_root, true)
		var term_cable_node := _make_prop_node("CableRun", "lore", Vector3(-2.0, maxf(term_y + 0.05, 0.16), 4.88), atan2(1.1, -0.8), Vector3(1.0, 1.0, 0.26), st_root, false)
		term_cable_node.name = "M3TerminalCable_0"
		term_cable_node.rotation.x = -0.14
		var ammo_local := Vector3(4.3, 0.0, 5.6)
		var ammo_w := st_pos + st_basis * ammo_local
		var ammo_y := _sample_footprint_min(ammo_w.x, ammo_w.z, 0.85) - st_pos.y - 0.02
		_make_prop_node("EarlAmmoCrate", "landmarks", Vector3(ammo_local.x, ammo_y, ammo_local.z), -0.35, Vector3.ONE, st_root, true)
		if _track != null:
			_track.register_mission_circle(term_w.x, term_w.z, 0.65, zone_id)
			_track.register_mission_circle(ammo_w.x, ammo_w.z, 0.90, zone_id)
		_register_inspect_point("m3_terminal", Vector3(term_w.x, _sample_y(term_w.x, term_w.z), term_w.z), 4.2, parent_root, "Терминал логов PSS", 2.5)

	var door_ring := _make_ground_ring(
		"StationDoorRing",
		StationRules.DOOR_RADIUS - 0.35,
		StationRules.DOOR_RADIUS,
		Color(0.28, 0.82, 1.0, 0.72),
		door_pos + Vector3(0.0, 0.10, 0.0),
		true,
		parent_root
	)
	return {
		"root": st_root,
		"station_pos": st_pos,
		"door_pos": door_pos,
		"beacon_mat": beacon_mat,
		"door_ring": door_ring,
		"door_ring_mat": door_ring.material_override as StandardMaterial3D,
	}


func build_bomb_site(
	parent_root: Node3D,
	cave_xz: Vector2,
	approach_xz: Vector2,
	zone_id: int = 2
) -> Dictionary:
	var zone_pos := Vector3(cave_xz.x, _sample_y(cave_xz.x, cave_xz.y), cave_xz.y)
	var into_cave := Vector3(cave_xz.x - approach_xz.x, 0.0, cave_xz.y - approach_xz.y)
	if into_cave.length_squared() < 0.01:
		into_cave = Vector3(1.0, 0.0, -1.0)
	into_cave = into_cave.normalized()
	var yaw := atan2(-into_cave.x, -into_cave.z)
	var cave_basis := Basis(Vector3.UP, yaw)

	var cave_root := Node3D.new()
	cave_root.name = "CaveProp"
	cave_root.position = zone_pos
	cave_root.rotation.y = yaw
	parent_root.add_child(cave_root)

	_make_prop_node("CaveCliffArch", "landmarks", Vector3(0.0, -0.45, 0.0), 0.0, Vector3(1.02, 1.02, 1.02), cave_root, true)
	if _track != null:
		var l_wall := zone_pos + cave_basis * Vector3(-10.0, 0.0, -4.0)
		var r_wall := zone_pos + cave_basis * Vector3(10.0, 0.0, -4.0)
		var back_wall := zone_pos + cave_basis * Vector3(0.0, 0.0, -10.8)
		_track.register_mission_obb(l_wall.x, l_wall.z, 4.6, 5.8, yaw, zone_id)
		_track.register_mission_obb(r_wall.x, r_wall.z, 4.6, 5.8, yaw, zone_id)
		_track.register_mission_obb(back_wall.x, back_wall.z, 9.6, 3.4, yaw, zone_id)

	var cave_slab := _make_prop_node("CaveCollapseRock", "landmarks", SLAB_REST_LOCAL, 0.0, Vector3.ONE, cave_root, true)
	cave_slab.name = "CaveSlabRoof"

	for egg_cfg: Array in [[Vector3(0.0, -0.05, -4.4), 0.25, 1.15], [Vector3(3.1, -0.05, -5.8), 1.9, 0.85]]:
		var ep: Vector3 = egg_cfg[0]
		var ew := zone_pos + cave_basis * ep
		var ey := _sample_footprint_min(ew.x, ew.z, 1.4) - zone_pos.y - 0.05
		var esc := float(egg_cfg[2])
		_make_prop_node("EggClutch", "landmarks", Vector3(ep.x, ey, ep.z), float(egg_cfg[1]), Vector3.ONE * esc, cave_root, true)
		if _track != null:
			_track.register_mission_circle(ew.x, ew.z, 1.5 * esc, zone_id)

	var glow := OmniLight3D.new()
	glow.name = "ClutchGlowLight"
	glow.light_color = Color(1.0, 0.56, 0.18)
	glow.omni_range = 10.0
	glow.light_energy = 1.25
	glow.shadow_enabled = false
	glow.position = Vector3(0.0, 1.0, -5.2)
	cave_root.add_child(glow)

	if zone_id == 2:
		var cache_local := Vector3(-8.8, 0.0, 5.4)
		var cache_w := zone_pos + cave_basis * cache_local
		_make_prop_node("BarrelCrate", "props", Vector3(cache_local.x, _sample_footprint_min(cache_w.x, cache_w.z, 0.9) - zone_pos.y - 0.06, cache_local.z), 0.65, Vector3.ONE * 1.15, cave_root, true)
		var relay_local := Vector3(-7.2, 0.0, 8.2)
		var relay_w := zone_pos + cave_basis * relay_local
		var relay_y := _sample_footprint_min(relay_w.x, relay_w.z, 0.95) - zone_pos.y - 0.02
		_make_prop_node("GeoTecRelay", "lore", Vector3(relay_local.x, relay_y, relay_local.z), 0.45, Vector3.ONE, cave_root, true)
		var eq_local := Vector3(-9.0, 0.0, 7.6)
		var eq_w := zone_pos + cave_basis * eq_local
		var eq_y := _sample_footprint_min(eq_w.x, eq_w.z, 0.85) - zone_pos.y - 0.02
		_make_prop_node("GeoTecEquipmentPack", "lore", Vector3(eq_local.x, eq_y, eq_local.z), 0.85, Vector3.ONE, cave_root, true)
		var c0 := zone_pos + cave_basis * Vector3(-7.0, 0.0, 7.6)
		var c1 := zone_pos + cave_basis * Vector3(-6.2, 0.0, 4.0)
		var c2 := zone_pos + cave_basis * Vector3(-4.6, 0.0, -0.5)
		var c3 := zone_pos + cave_basis * Vector3(-2.4, 0.0, -4.0)
		_build_terrain_cable_path(parent_root, [Vector2(c0.x, c0.z), Vector2(c1.x, c1.z), Vector2(c2.x, c2.z), Vector2(c3.x, c3.z)], "M2CaveCable")
		if _track != null:
			_track.register_mission_circle(cache_w.x, cache_w.z, 1.05, zone_id)
			_track.register_mission_circle(relay_w.x, relay_w.z, 0.95, zone_id)
			_track.register_mission_circle(eq_w.x, eq_w.z, 0.90, zone_id)
		_register_inspect_point("m2_relay", Vector3(relay_w.x, _sample_y(relay_w.x, relay_w.z), relay_w.z), 4.0, parent_root, "Ретранслятор «ГеоТек»", 3.4)
	else:
		var cache_w := zone_pos + cave_basis * Vector3(-7.6, 0.0, 4.8)
		_make_prop_node("BarrelCrate", "props", Vector3(-7.6, _sample_footprint_min(cache_w.x, cache_w.z, 0.9) - zone_pos.y - 0.06, 4.8), 0.65, Vector3.ONE * 1.15, cave_root, true)
		var relay_w := zone_pos + cave_basis * Vector3(-5.6, 0.0, 5.2)
		_make_prop_node("GeoTecProbe", "lore", Vector3(-5.6, _sample_footprint_min(relay_w.x, relay_w.z, 0.7) - zone_pos.y - 0.04, 5.2), 0.25, Vector3.ONE, cave_root, true)
		if _track != null:
			_track.register_mission_circle(cache_w.x, cache_w.z, 1.05, zone_id)
			_track.register_mission_circle(relay_w.x, relay_w.z, 0.70, zone_id)

	var surrounds := WorldRules.get_m2_cave_surrounds()
	for wing: Dictionary in surrounds["wings"]:
		var lp: Vector3 = wing["local_pos"]
		var sc: Vector3 = wing["scale"]
		var wyaw := float(wing["yaw"])
		var wr := float(wing["r"])
		var wpos := zone_pos + cave_basis * lp
		var ly := _sample_footprint_min(wpos.x, wpos.z, wr * 0.65) - zone_pos.y - 0.35
		_make_prop_node(String(wing["mesh"]), "landmarks", Vector3(lp.x, ly, lp.z), wyaw, sc, cave_root, true)
		if _track != null:
			_track.register_mission_circle(wpos.x, wpos.z, wr, zone_id)
			_track.register_mission_obstacle(Vector3(wpos.x, _sample_y(wpos.x, wpos.z) + 4.5, wpos.z), wr * 0.9, zone_id)

	for scree: Dictionary in surrounds["scree"]:
		var sp_loc: Vector3 = scree["local_pos"]
		var sw := zone_pos + cave_basis * sp_loc
		var sy := _sample_footprint_min(sw.x, sw.z, 1.2) - zone_pos.y - 0.02
		_make_prop_node(String(scree["mesh"]), "landmarks", Vector3(sp_loc.x, sy, sp_loc.z), float(scree["yaw"]), scree["scale"] as Vector3, cave_root, false)

	for boulder: Array in [
		[Vector3(-13.5, 0.0, 2.5), "RockBoulderA", 1.35, 0.4],
		[Vector3(13.8, 0.0, 1.8), "RockBoulderB", 1.45, -0.7],
		[Vector3(-16.0, 0.0, 22.0), "RockBoulderB", 1.30, 1.2],
		[Vector3(16.5, 0.0, 24.0), "RockBoulderA", 1.25, 2.1],
	]:
		var bp: Vector3 = boulder[0]
		var bsc := float(boulder[2])
		var bw := zone_pos + cave_basis * bp
		var by := _sample_footprint_min(bw.x, bw.z, bsc * 1.2) - zone_pos.y - 0.10
		_make_prop_node(String(boulder[1]), "props", Vector3(bp.x, by, bp.z), float(boulder[3]), Vector3.ONE * bsc, cave_root, true)
		if _track != null:
			_track.register_mission_circle(bw.x, bw.z, bsc * 1.2, zone_id)

	var ring := _make_ground_ring(
		"BombZoneRing",
		BombRules.ZONE_RADIUS - 0.35,
		BombRules.ZONE_RADIUS,
		Color(1.0, 0.72, 0.20, 0.76),
		zone_pos + Vector3(0.0, 0.10, 0.0),
		true,
		parent_root
	)
	var bomb_ground := Vector3(zone_pos.x, _sample_footprint_min(zone_pos.x, zone_pos.z, 0.7) - 0.02, zone_pos.z)
	var bres := _make_bomb_mesh_node("ArmedBomb", bomb_ground, parent_root, false, yaw)
	var fx := _make_blast_fx_bundle("", zone_pos, parent_root, 4.2, 7.4)
	return {
		"zone_pos": zone_pos,
		"cave_root": cave_root,
		"cave_slab": cave_slab,
		"glow": glow,
		"ring": ring,
		"bomb_mesh": bres["mesh"] as MeshInstance3D,
		"bomb_mat": bres["mat"] as StandardMaterial3D,
		"fx": fx,
	}


func _make_bomb_mesh_node(
	node_name: String,
	pos: Vector3,
	parent_root: Node3D,
	thermo: bool = false,
	yaw: float = 0.0
) -> Dictionary:
	var mesh_name := "ThermoBombCharge" if thermo else "BombCharge"
	var prop_mesh := _track.get_landmark_mesh(mesh_name) if _track != null else null
	var beacon_col := Color(1.0, 0.36, 0.10) if thermo else Color(1.0, 0.28, 0.10)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = beacon_col
	mat.emission_enabled = true
	mat.emission = beacon_col
	mat.emission_energy_multiplier = 2.4
	mat.roughness = 0.25

	var mesh_node := MeshInstance3D.new()
	mesh_node.name = node_name
	if prop_mesh != null:
		mesh_node.mesh = prop_mesh
		if _track != null:
			if prop_mesh.get_surface_count() > 1:
				mesh_node.set_surface_override_material(0, _track.get_vcol_material())
				mesh_node.set_surface_override_material(1, mat)
			else:
				mesh_node.material_override = _track.get_vcol_material()
	else:
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.42
		cyl.bottom_radius = 0.48
		cyl.height = 0.85
		cyl.radial_segments = 10
		mesh_node.mesh = cyl
		mesh_node.material_override = mat

	mesh_node.position = pos
	mesh_node.rotation.y = yaw
	mesh_node.scale = Vector3.ONE * (1.18 if thermo else 1.15)
	mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mesh_node.visible = false
	parent_root.add_child(mesh_node)

	var light := OmniLight3D.new()
	light.name = "BombBeaconLight"
	light.light_color = beacon_col
	light.omni_range = 11.0 if thermo else 8.5
	light.light_energy = 1.8
	light.shadow_enabled = false
	light.position = Vector3(0.0, 1.35 if thermo else 1.08, 0.0)
	mesh_node.add_child(light)
	return {"mesh": mesh_node, "mat": mat}


func _pulse_bomb_visual(
	bomb_mesh: MeshInstance3D,
	bomb_mat: StandardMaterial3D,
	base_rate: float,
	min_energy: float,
	max_energy: float,
	remaining_sec: float = -1.0
) -> void:
	var rate := base_rate * 1.85 if (remaining_sec >= 0.0 and remaining_sec < 3.5) else base_rate
	var blink := 0.5 + 0.5 * sin(_elapsed * rate)
	if bomb_mat != null:
		bomb_mat.emission_energy_multiplier = lerpf(min_energy, max_energy, blink)
	if bomb_mesh != null:
		var light := bomb_mesh.get_node_or_null("BombBeaconLight") as OmniLight3D
		if light != null:
			light.light_energy = lerpf(0.6, 3.2 if (remaining_sec >= 0.0 and remaining_sec < 3.5) else 2.3, blink)


func _make_blast_fx_bundle(
	prefix: String,
	pos: Vector3,
	parent_root: Node3D,
	crater_inner: float,
	crater_outer: float
) -> Dictionary:
	var light := OmniLight3D.new()
	light.name = prefix + "BlastFlash"
	light.light_color = Color.WHITE
	light.omni_range = 65.0
	light.omni_attenuation = 1.2
	light.light_energy = 0.0
	light.shadow_enabled = false
	light.visible = false
	light.position = pos + Vector3(0.0, 2.5, 0.0)
	parent_root.add_child(light)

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

	var dust := GPUParticles3D.new()
	dust.name = prefix + "BlastDust"
	dust.amount = 48
	dust.lifetime = 1.6
	dust.one_shot = true
	dust.explosiveness = 0.92
	dust.emitting = false
	dust.process_material = pmat
	dust.draw_pass_1 = puff_mesh
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dust.position = pos + Vector3(0.0, 0.5, 0.0)
	parent_root.add_child(dust)

	var crater := _make_ground_ring(
		prefix + "BlastCraterRing",
		crater_inner,
		crater_outer,
		Color(0.32, 0.24, 0.16, 1.0),
		pos + Vector3(0.0, 0.06, 0.0),
		false,
		parent_root
	)
	crater.scale = Vector3(1.0, 1.0, 1.0)
	return {"light": light, "dust": dust, "crater": crater}


func build_clear_site(
	parent_root: Node3D,
	gate_xz: Vector2,
	funnel_xz: Vector2,
	with_gate: bool = true,
	zone_id: int = 1
) -> Dictionary:
	if with_gate:
		_build_ranch_gate_at(parent_root, gate_xz, zone_id)
	_build_field_funnel_at(parent_root, funnel_xz, zone_id)
	var report_ring := _build_report_ring_at(parent_root, gate_xz)
	return {
		"funnel_xz": funnel_xz,
		"report_ring": report_ring,
	}


func _build_recon_site(parent_root: Node3D, center_xz: Vector2, zone_id: int = 100) -> Dictionary:
	var root := Node3D.new()
	root.name = "ReconSurveySite"
	parent_root.add_child(root)

	var probes: Array[Vector3] = []
	for p_off: Vector2 in [Vector2(-6.0, -5.0), Vector2(6.5, 4.5)]:
		var p_xz := center_xz + p_off
		var py := _sample_footprint_min(p_xz.x, p_xz.y, 0.7) - 0.04
		var p3 := Vector3(p_xz.x, py, p_xz.y)
		probes.append(p3)
		_make_prop_node("GeoTecProbe", "lore", p3, p_off.angle(), Vector3.ONE, root, true)
		if _track != null:
			_track.register_mission_circle(p_xz.x, p_xz.y, 0.70, zone_id)

	var c_xz := center_xz + Vector2(-9.5, 3.0)
	var cy := _sample_footprint_min(c_xz.x, c_xz.y, 0.9) - 0.05
	_make_prop_node("BarrelCrate", "props", Vector3(c_xz.x, cy, c_xz.y), 0.4, Vector3.ONE * 1.1, root, true)
	if _track != null:
		_track.register_mission_circle(c_xz.x, c_xz.y, 1.0, zone_id)

	var ring_pos := Vector3(center_xz.x, _sample_y(center_xz.x, center_xz.y) + 0.10, center_xz.y)
	var scan_ring := _make_ground_ring("ReconScanRing", 9.6, 10.0, Color(0.28, 0.88, 0.96, 0.75), ring_pos, true, root)
	return {
		"root": root,
		"probe_positions": probes,
		"ring": scan_ring,
	}


func build_contract_site(
	archetype: String,
	center_xz: Vector2,
	parent_root: Node3D,
	zone_id: int = 100
) -> Dictionary:
	match archetype:
		ContractRules.ARCH_CLEAR:
			return build_clear_site(parent_root, center_xz, center_xz + Vector2(12.0, -32.0), false, zone_id)
		ContractRules.ARCH_BOMB:
			return build_bomb_site(parent_root, center_xz, center_xz + Vector2(-36.0, 36.0), zone_id)
		ContractRules.ARCH_DEFENSE:
			return build_defense_site(parent_root, center_xz, STATION_DOOR_OFFSET_Z, zone_id)
		ContractRules.ARCH_RECON:
			return _build_recon_site(parent_root, center_xz, zone_id)
		ContractRules.ARCH_NEST:
			return build_nest_site(parent_root, center_xz, zone_id)
		ContractRules.ARCH_ELITE:
			return build_jammer_site(parent_root, center_xz, center_xz + Vector2(0.0, -40.0), center_xz + Vector2(-24.0, 18.0), zone_id)
	return build_clear_site(parent_root, center_xz, center_xz + Vector2(12.0, -32.0), false, zone_id)


func build_contract_worms(
	center_xz: Vector2,
	count: int,
	spitter_share: float = 0.25,
	hp_mult: float = 1.0,
	elite_count: int = 0
) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	var max_ext := WorldRules.WORLD_HALF_EXTENT - 40.0
	var spitter_budget := roundi(float(count) * clampf(spitter_share, 0.0, 1.0))
	for i in count:
		var ang := (float(i) / float(maxi(count, 1))) * TAU + 0.35
		var rad := 26.0 + 10.0 * float(i % 3)
		var sp_xz := Vector2(
			clampf(center_xz.x + cos(ang) * rad, -max_ext, max_ext),
			clampf(center_xz.y + sin(ang) * rad, -max_ext, max_ext)
		)
		var is_spitter := i < spitter_budget
		var variant := WormRules.VARIANT_SPITTER if is_spitter else WormRules.VARIANT_NORMAL
		var is_elite := i < elite_count
		var label := "Элитный страж" if is_elite else ("Кислотный страж %d" % (i + 1) if is_spitter else ("Грабоид %d" % (i + 1)))
		var w := _make_patrol_worm_dict("contract_w_%d" % i, label, variant, sp_xz, 0.5 + float(i) * 0.6)
		var scaled_hp := float(w["hp"]) * hp_mult * (1.25 if is_elite else 1.0)
		w["hp"] = scaled_hp
		w["max_hp"] = scaled_hp
		w["elite"] = is_elite
		list.append(w)
	return list


func _build_ranch_gate_at(parent_root: Node3D, gate_xz: Vector2, zone_id: int) -> void:
	var gx := gate_xz.x
	var gz := gate_xz.y
	var gy_center := _sample_footprint_min(gx, gz, 6.2, 0.5)
	_make_prop_node("RanchArch", "landmarks", Vector3(gx, gy_center - 0.06, gz), 0.0, Vector3.ONE, parent_root, true)
	if _track != null:
		_track.register_mission_circle(gx - 6.2, gz, 0.85, zone_id)
		_track.register_mission_circle(gx + 6.2, gz, 0.85, zone_id)
		_track.register_mission_obstacle(Vector3(gx - 6.2, gy_center + 2.5, gz), 0.85, zone_id)
		_track.register_mission_obstacle(Vector3(gx + 6.2, gy_center + 2.5, gz), 0.85, zone_id)

	var barn_pos := gate_xz + Vector2(-19.5, -16.0)
	_make_prop_node("RanchBarn", "landmarks", Vector3(barn_pos.x, _sample_y(barn_pos.x, barn_pos.y) - 0.08, barn_pos.y), 0.42, Vector3.ONE, parent_root, true)
	var mill_pos := gate_xz + Vector2(-10.8, -22.5)
	_make_prop_node("RanchWindmill", "landmarks", Vector3(mill_pos.x, _sample_footprint_min(mill_pos.x, mill_pos.y, 1.4) - 0.08, mill_pos.y), 0.25, Vector3.ONE, parent_root, true)
	if _track != null:
		_track.register_mission_obb(barn_pos.x, barn_pos.y, 5.4, 4.1, 0.42, zone_id)
		var porch := barn_pos + Vector2(cos(0.42), -sin(0.42)) * 6.2
		_track.register_mission_obb(porch.x, porch.y, 1.5, 3.4, 0.42, zone_id)
		_track.register_mission_obstacle(Vector3(barn_pos.x, _sample_y(barn_pos.x, barn_pos.y) + 2.5, barn_pos.y), 5.0, zone_id)
		_track.register_mission_circle(mill_pos.x, mill_pos.y, 1.65, zone_id)
		_track.register_mission_obstacle(Vector3(mill_pos.x, _sample_y(mill_pos.x, mill_pos.y) + 3.0, mill_pos.y), 1.4, zone_id)

	for supply: Array in [
		[gate_xz + Vector2(-14.0, -11.2), 0.55],
		[gate_xz + Vector2(7.6, -1.5), -0.4],
	]:
		var sp: Vector2 = supply[0]
		_make_prop_node("BarrelCrate", "props", Vector3(sp.x, _sample_footprint_min(sp.x, sp.y, 0.8) - 0.05, sp.y), float(supply[1]), Vector3.ONE, parent_root, true)
		if _track != null:
			_track.register_mission_circle(sp.x, sp.y, 0.95, zone_id)

	if zone_id == 1:
		var pickup_xz := WorldRules.M1_VAL_PICKUP_XZ
		var pickup_y := _sample_footprint_min(pickup_xz.x, pickup_xz.y, 1.3, 2.2) - 0.02
		var pickup_yaw := 0.58
		_make_prop_node("ValPickup", "landmarks", Vector3(pickup_xz.x, pickup_y, pickup_xz.y), pickup_yaw, Vector3.ONE, parent_root, true)
		var val_xz := gate_xz + Vector2(-11.4, -10.8)
		var val_y := _sample_footprint_min(val_xz.x, val_xz.y, 0.45) - 0.02
		var to_yard := gate_xz - val_xz
		var val_yaw := atan2(to_yard.x, to_yard.y)
		_make_prop_node("FarmerVal", "landmarks", Vector3(val_xz.x, val_y, val_xz.y), val_yaw, Vector3.ONE, parent_root, true)
		var porch_lamp := OmniLight3D.new()
		porch_lamp.name = "RanchValLanternLight"
		porch_lamp.light_color = Color(1.0, 0.78, 0.42)
		porch_lamp.omni_range = 16.0
		porch_lamp.light_energy = 1.85
		porch_lamp.shadow_enabled = false
		porch_lamp.position = Vector3(val_xz.x + 0.35, val_y + 1.35, val_xz.y + 0.25)
		parent_root.add_child(porch_lamp)
		if _track != null:
			_track.register_mission_obb(pickup_xz.x, pickup_xz.y, 1.15, 2.35, pickup_yaw, zone_id)
			_track.register_mission_obstacle(Vector3(pickup_xz.x, pickup_y + 1.1, pickup_xz.y), 2.4, zone_id)
			_track.register_mission_circle(val_xz.x, val_xz.y, 0.55, zone_id)
		var v_insp := WorldRules.M1_VAL_INSPECT_XZ
		_register_inspect_point("m1_val", Vector3(v_insp.x, _sample_y(v_insp.x, v_insp.y), v_insp.y), 4.4, parent_root, "Фермер Вэл", 2.6)

	var half_span := 6.2
	var section_len := 4.0
	for side: float in [-1.0, 1.0]:
		for s in 3:
			var x0 := gx + side * (half_span + float(s) * section_len)
			var x1 := gx + side * (half_span + float(s + 1) * section_len)
			var mid_x := (x0 + x1) * 0.5
			if side > 0.0 and s == 1:
				var y1 := _sample_y(x1, gz)
				_make_prop_node("ChewedPost", "landmarks", Vector3(x1, y1 - 0.05, gz), 0.7, Vector3.ONE, parent_root, true)
				if _track != null:
					_track.register_mission_circle(x1, gz, 0.32, zone_id)
				continue
			var fy := _sample_footprint_min(mid_x, gz, 1.8, 0.28) - 0.04
			_make_prop_node("CorralFence", "landmarks", Vector3(mid_x, fy, gz), 0.0, Vector3.ONE, parent_root, true)
			if _track != null:
				_track.register_mission_obb(mid_x, gz, section_len * 0.5, 0.34, 0.0, zone_id)

	if zone_id == 1:
		for seg: Dictionary in WorldRules.get_ranch_corral_segments(gate_xz):
			var sp := seg["pos"] as Vector2
			var syaw := float(seg["yaw"])
			var mesh_name := "CorralFenceBroken" if bool(seg["broken"]) else "CorralFence"
			var sy := _sample_footprint_min(sp.x, sp.y, 1.8, 0.35) - 0.04
			_make_prop_node(mesh_name, "landmarks", Vector3(sp.x, sy, sp.y), syaw, Vector3.ONE, parent_root, true)
			if _track != null:
				_track.register_mission_obb(sp.x, sp.y, 1.95, 0.34, syaw, zone_id)

		for prop: Dictionary in WorldRules.get_ranch_farm_props(gate_xz):
			var pp := prop["pos"] as Vector2
			var pyaw := float(prop["yaw"])
			var obs_r := float(prop["obs_r"])
			var obs_h := float(prop["obs_h"])
			var py := _sample_footprint_min(pp.x, pp.y, obs_r * 0.75) - 0.04
			_make_prop_node(String(prop["mesh"]), "landmarks", Vector3(pp.x, py, pp.y), pyaw, Vector3.ONE, parent_root, true)
			if _track == null:
				continue
			if String(prop["kind"]) == "obb":
				_track.register_mission_obb(pp.x, pp.y, float(prop["hx"]), float(prop["hz"]), pyaw, zone_id)
			else:
				_track.register_mission_circle(pp.x, pp.y, float(prop["r"]), zone_id)
			_track.register_mission_obstacle(Vector3(pp.x, py + obs_h, pp.y), obs_r, zone_id)

		for cow: Dictionary in WorldRules.get_ranch_cattle_layout(gate_xz):
			var cp := cow["pos"] as Vector2
			var cyaw := float(cow["yaw"])
			var cow_r := float(cow["radius"])
			var cy := _sample_footprint_min(cp.x, cp.y, 0.85) - 0.03
			_make_prop_node(String(cow["mesh"]), "cattle", Vector3(cp.x, cy, cp.y), cyaw, cow["scale"] as Vector3, parent_root, true)
			if _track != null:
				_track.register_mission_circle(cp.x, cp.y, cow_r, zone_id)
				_track.register_mission_obstacle(Vector3(cp.x, cy + 0.75, cp.y), cow_r, zone_id)


func _build_field_funnel_at(parent_root: Node3D, funnel_xz: Vector2, zone_id: int) -> void:
	var fx := funnel_xz.x
	var fz := funnel_xz.y
	var fy := _sample_y(fx, fz)

	var funnel := _make_ground_ring(
		"FieldFunnelRim",
		2.1,
		4.6,
		Color(0.54, 0.41, 0.26),
		Vector3(fx, fy, fz),
		false,
		parent_root
	)
	funnel.visible = true

	var pit := _make_ground_disk(
		"FieldFunnelPit",
		2.3,
		Color(0.24, 0.18, 0.12),
		Vector3(fx, fy, fz),
		parent_root
	)
	pit.visible = true

	for bone_info: Array in [
		[Vector2(fx - 3.6, fz - 2.4), 0.4, 1.15],
		[Vector2(fx + 4.1, fz - 1.5), 2.1, 1.0],
		[Vector2(fx + 1.1, fz + 4.4), -0.9, 1.1],
	]:
		var bp: Vector2 = bone_info[0]
		var bsc := float(bone_info[2])
		var by := _sample_footprint_min(bp.x, bp.y, 0.7 * bsc)
		_make_prop_node("CattleBones", "props", Vector3(bp.x, by - 0.03, bp.y), float(bone_info[1]), Vector3.ONE * bsc, parent_root, true)

	for skel_info: Array in [
		[Vector2(fx + 2.2, fz + 1.8), -0.55, 1.05],
		[Vector2(fx - 2.5, fz + 3.0), 1.35, 0.95],
	]:
		var sp2: Vector2 = skel_info[0]
		var ssc := float(skel_info[2])
		var sy2 := _sample_footprint_min(sp2.x, sp2.y, 0.9 * ssc) - 0.02
		_make_prop_node("CattleSkeletonCluster", "landmarks", Vector3(sp2.x, sy2, sp2.y), float(skel_info[1]), Vector3.ONE * ssc, parent_root, true)

	for post_off: Vector2 in [Vector2(-5.2, 2.2), Vector2(4.9, -4.5)]:
		var px := fx + post_off.x
		var pz := fz + post_off.y
		_make_prop_node("ChewedPost", "landmarks", Vector3(px, _sample_y(px, pz) - 0.06, pz), post_off.x, Vector3.ONE * 1.1, parent_root, true)
		if _track != null:
			_track.register_mission_circle(px, pz, 0.34, zone_id)

	var sx := fx - 6.2
	var sz := fz - 3.0
	_make_prop_node("BarrelCrate", "props", Vector3(sx, _sample_footprint_min(sx, sz, 0.8) - 0.05, sz), 0.85, Vector3.ONE, parent_root, true)
	if _track != null:
		_track.register_mission_circle(sx, sz, 0.95, zone_id)

	# First GeoTec lore clue planted on the edge of the ranch funnel
	var prx := fx + 3.8
	var prz := fz + 3.2
	var pry := _sample_footprint_min(prx, prz, 0.65) - 0.02
	var clue := _make_prop_node("GeoTecProbe", "lore", Vector3(prx, pry, prz), -0.4, Vector3.ONE, parent_root, true)
	clue.rotation.x = 0.08
	if _track != null:
		_track.register_mission_circle(prx, prz, 0.65, zone_id)
	if zone_id == 1:
		_m1_probe_node = clue
		_m1_probe_base_pos = clue.position
		_m1_probe_beacon_mat = clue.get_surface_override_material(1) as StandardMaterial3D
		var p_light := OmniLight3D.new()
		p_light.name = "M1ProbeLight"
		p_light.light_color = Color(1.0, 0.72, 0.16)
		p_light.omni_range = 10.0
		p_light.light_energy = 0.6
		p_light.shadow_enabled = false
		p_light.position = Vector3(0.0, 2.85, 0.0)
		clue.add_child(p_light)
		_m1_probe_light = p_light
		var pr_ring := _make_ground_ring(
			"M1ProbePulseRing",
			1.1,
			1.45,
			Color(1.0, 0.62, 0.14, 0.80),
			Vector3(prx, _sample_y(prx, prz) + 0.10, prz),
			true,
			parent_root
		)
		_m1_probe_pulse_ring = pr_ring
		_m1_probe_pulse_mat = pr_ring.material_override as StandardMaterial3D
		_set_m1_probe_activated(false)
		_register_inspect_point("m1_probe", Vector3(prx, _sample_y(prx, prz), prz), 4.2, parent_root, "Установка «ГеоТек»", 3.3)


func _make_prop_node(
	mesh_name: String,
	pack: String,
	pos: Vector3,
	yaw: float,
	sc: Vector3,
	parent: Node3D,
	cast_shadows: bool
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = mesh_name
	if _track != null:
		if pack == "landmarks":
			mi.mesh = _track.get_landmark_mesh(mesh_name)
		elif pack == "lore":
			mi.mesh = _track.get_lore_mesh(mesh_name)
		elif pack == "cattle":
			mi.mesh = _track.get_cattle_mesh(mesh_name)
		elif pack in ["canyon", "mine", "quarry"]:
			mi.mesh = _track.get_world_pack_mesh(pack, mesh_name)
		else:
			mi.mesh = _track.get_prop_mesh(mesh_name)
		if pack != "cattle":
			if mi.mesh != null and mi.mesh.get_surface_count() > 1:
				mi.set_surface_override_material(0, _track.get_vcol_material())
				_apply_prop_glow_surface(mi, mesh_name)
			else:
				mi.material_override = _track.get_vcol_material()
	mi.position = pos
	mi.rotation.y = yaw
	mi.scale = sc
	mi.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if cast_shadows
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	parent.add_child(mi)
	return mi


func _apply_prop_glow_surface(mi: MeshInstance3D, mesh_name: String) -> void:
	var col := Color(1.0, 0.56, 0.16)
	var energy := 2.2
	match mesh_name:
		"GeoTecRelay", "GeoTecEquipmentPack", "PssLogTerminal", "RockRouteMarker", "GeoTecArchiveContainer":
			col = Color(0.24, 0.88, 1.0)
			energy = 2.4
		"AcidReconSet":
			col = Color(0.46, 0.98, 0.28)
			energy = 2.6
		"EarlAmmoCrate":
			col = Color(0.32, 0.95, 0.45)
			energy = 2.1
		"FarmerVal":
			col = Color(1.0, 0.80, 0.36)
			energy = 2.4
		"GeoTecProbe":
			col = Color(1.0, 0.68, 0.14)
			energy = 1.6
		"GeoTecMobileLab":
			col = Color(1.0, 0.62, 0.16)
			energy = 2.2
		"QuarryFloodlight":
			col = Color(1.0, 0.88, 0.56)
			energy = 3.2
	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = col
	glow_mat.emission_enabled = true
	glow_mat.emission = col
	glow_mat.emission_energy_multiplier = energy
	glow_mat.roughness = 0.25
	mi.set_surface_override_material(1, glow_mat)


func _build_terrain_cable_path(parent_root: Node3D, points_xz: Array[Vector2], prefix: String) -> void:
	var seg_idx := 0
	for i in points_xz.size() - 1:
		var a := points_xz[i]
		var b := points_xz[i + 1]
		var total := a.distance_to(b)
		if total < 0.2:
			continue
		var steps := maxi(1, ceili(total / 5.5))
		for s in steps:
			var t0 := float(s) / float(steps)
			var t1 := float(s + 1) / float(steps)
			var p0 := a.lerp(b, t0)
			var p1 := a.lerp(b, t1)
			var mid := (p0 + p1) * 0.5
			var seg_len := p0.distance_to(p1)
			var y0 := _sample_y(p0.x, p0.y)
			var y1 := _sample_y(p1.x, p1.y)
			var ym := _sample_y(mid.x, mid.y) - 0.015
			var yaw := atan2(p1.x - p0.x, p1.y - p0.y)
			var pitch := -atan2(y1 - y0, maxf(seg_len, 0.1))
			var cable := _make_prop_node("CableRun", "lore", Vector3(mid.x, ym, mid.y), yaw, Vector3(1.0, 1.0, seg_len / 6.0), parent_root, false)
			cable.name = "%s_%d" % [prefix, seg_idx]
			cable.rotation.x = pitch
			seg_idx += 1


func _set_m1_probe_activated(activated: bool) -> void:
	_m1_probe_activated = activated
	if _m1_probe_node != null:
		_m1_probe_node.position = _m1_probe_base_pos
	if _m1_probe_pulse_ring != null:
		_m1_probe_pulse_ring.visible = activated
	_step_m1_probe_fx()


func _step_m1_probe_fx() -> void:
	if _m1_probe_node == null:
		return
	if _m1_probe_activated:
		var flash := 0.5 + 0.5 * sin(_elapsed * 11.0)
		var col := Color(1.0, 0.78, 0.14).lerp(Color(1.0, 0.18, 0.08), flash)
		if _m1_probe_beacon_mat != null:
			_m1_probe_beacon_mat.albedo_color = col
			_m1_probe_beacon_mat.emission = col
			_m1_probe_beacon_mat.emission_energy_multiplier = lerpf(1.8, 4.8, flash)
		if _m1_probe_light != null:
			_m1_probe_light.light_color = col
			_m1_probe_light.light_energy = lerpf(0.8, 2.8, flash)
		_m1_probe_node.position = _m1_probe_base_pos + Vector3(sin(_elapsed * 44.0) * 0.025, 0.0, cos(_elapsed * 37.0) * 0.025)
		if _m1_probe_pulse_ring != null:
			_m1_probe_pulse_ring.visible = true
			var phase := fposmod(_elapsed * 1.35, 1.0)
			var ring_sc := 1.0 + phase * 2.5
			_m1_probe_pulse_ring.scale = Vector3(ring_sc, 1.0, ring_sc)
			if _m1_probe_pulse_mat != null:
				_m1_probe_pulse_mat.albedo_color = Color(col.r, col.g, col.b, (1.0 - phase) * 0.85)
				_m1_probe_pulse_mat.emission = col
	else:
		var standby := 0.5 + 0.5 * sin(_elapsed * 2.2)
		var dim_col := Color(0.95, 0.66, 0.16)
		if _m1_probe_beacon_mat != null:
			_m1_probe_beacon_mat.albedo_color = dim_col
			_m1_probe_beacon_mat.emission = dim_col
			_m1_probe_beacon_mat.emission_energy_multiplier = lerpf(0.45, 0.95, standby)
		if _m1_probe_light != null:
			_m1_probe_light.light_color = dim_col
			_m1_probe_light.light_energy = lerpf(0.25, 0.65, standby)
		_m1_probe_node.position = _m1_probe_base_pos
		if _m1_probe_pulse_ring != null:
			_m1_probe_pulse_ring.visible = false


func _register_inspect_point(
	point_id: String,
	pos: Vector3,
	radius: float,
	parent_root: Node3D,
	label: String = "",
	beacon_height: float = 2.8,
	initial_state: String = INSPECT_STATE_HIDDEN
) -> Dictionary:
	var point_root := Node3D.new()
	point_root.name = "InspectPoint_%s" % point_id
	parent_root.add_child(point_root)

	var ring := _make_ground_ring(
		"InspectRing_%s" % point_id,
		maxf(radius - 0.30, 0.4),
		radius,
		INSPECT_COLOR_ACTIVE,
		pos + Vector3(0.0, 0.12, 0.0),
		true,
		point_root
	)
	var ring_mat := ring.material_override as StandardMaterial3D

	var beacon_mesh := PrismMesh.new()
	beacon_mesh.size = Vector3(0.42, 0.56, 0.42)
	var beacon_mat := StandardMaterial3D.new()
	beacon_mat.albedo_color = INSPECT_COLOR_ACTIVE
	beacon_mat.emission_enabled = true
	beacon_mat.emission = Color(INSPECT_COLOR_ACTIVE.r, INSPECT_COLOR_ACTIVE.g, INSPECT_COLOR_ACTIVE.b)
	beacon_mat.emission_energy_multiplier = 2.4
	beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var beacon := MeshInstance3D.new()
	beacon.name = "InspectBeacon_%s" % point_id
	beacon.mesh = beacon_mesh
	beacon.material_override = beacon_mat
	beacon.position = pos + Vector3(0.0, beacon_height, 0.0)
	beacon.rotation.x = PI
	beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	point_root.add_child(beacon)

	var light := OmniLight3D.new()
	light.name = "InspectLight_%s" % point_id
	light.light_color = Color(INSPECT_COLOR_ACTIVE.r, INSPECT_COLOR_ACTIVE.g, INSPECT_COLOR_ACTIVE.b)
	light.omni_range = radius * 1.9
	light.light_energy = 1.1
	light.shadow_enabled = false
	light.position = pos + Vector3(0.0, beacon_height - 0.4, 0.0)
	point_root.add_child(light)

	var bundle := {
		"id": point_id,
		"label": label,
		"pos": pos,
		"radius": radius,
		"state": initial_state,
		"root": point_root,
		"ring": ring,
		"ring_mat": ring_mat,
		"beacon": beacon,
		"beacon_mat": beacon_mat,
		"light": light,
		"beacon_base_y": pos.y + beacon_height,
	}
	_inspect_points[point_id] = bundle
	_set_inspect_point_state(point_id, initial_state)
	return bundle


func _set_inspect_point_state(point_id: String, state: String) -> void:
	if not _inspect_points.has(point_id):
		return
	var pt := _inspect_points[point_id] as Dictionary
	pt["state"] = state
	var show := state == INSPECT_STATE_ACTIVE or state == INSPECT_STATE_SCANNING
	var col := INSPECT_COLOR_SCAN if state == INSPECT_STATE_SCANNING else INSPECT_COLOR_ACTIVE
	var ring := pt.get("ring", null) as MeshInstance3D
	var ring_mat := pt.get("ring_mat", null) as StandardMaterial3D
	var beacon := pt.get("beacon", null) as MeshInstance3D
	var beacon_mat := pt.get("beacon_mat", null) as StandardMaterial3D
	var light := pt.get("light", null) as OmniLight3D
	if ring != null:
		ring.visible = show
	if ring_mat != null:
		ring_mat.albedo_color = col
		ring_mat.emission = Color(col.r, col.g, col.b)
	if beacon != null:
		beacon.visible = show
	if beacon_mat != null:
		beacon_mat.albedo_color = col
		beacon_mat.emission = Color(col.r, col.g, col.b)
	if light != null:
		light.visible = show
		light.light_color = Color(col.r, col.g, col.b)


func _step_inspect_points() -> void:
	for pid: String in _inspect_points.keys():
		var pt := _inspect_points[pid] as Dictionary
		var st := String(pt.get("state", INSPECT_STATE_HIDDEN))
		if st != INSPECT_STATE_ACTIVE and st != INSPECT_STATE_SCANNING:
			continue
		var rate := 8.5 if st == INSPECT_STATE_SCANNING else 4.2
		var pulse := 0.96 + 0.045 * sin(_elapsed * rate)
		var ring := pt.get("ring", null) as MeshInstance3D
		if ring != null:
			ring.scale = Vector3(pulse, 1.0, pulse)
		var beacon := pt.get("beacon", null) as MeshInstance3D
		if beacon != null:
			beacon.rotation.y = _elapsed * (3.4 if st == INSPECT_STATE_SCANNING else 1.8)
			beacon.position.y = float(pt.get("beacon_base_y", 2.8)) + 0.16 * sin(_elapsed * 3.2)


func _build_report_ring_at(parent_root: Node3D, center_xz: Vector2) -> MeshInstance3D:
	var gy := _sample_y(center_xz.x, center_xz.y)
	return _make_ground_ring(
		"ReportZoneRing",
		REPORT_RADIUS - 0.35,
		REPORT_RADIUS,
		Color(0.32, 0.95, 0.45, 0.72),
		Vector3(center_xz.x, gy + 0.10, center_xz.y),
		true,
		parent_root
	)


func _make_ground_ring(
	node_name: String,
	inner_r: float,
	outer_r: float,
	color: Color,
	pos: Vector3,
	unshaded_emissive: bool,
	parent_root: Node3D
) -> MeshInstance3D:
	const SEGS := 36
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var indices := PackedInt32Array()
	var lift := 0.08 if unshaded_emissive else 0.04
	for i in SEGS + 1:
		var ang := (float(i) / float(SEGS)) * TAU
		var ca := cos(ang)
		var sa := sin(ang)
		for r: float in [inner_r, outer_r]:
			var dx := ca * r
			var dz := sa * r
			var wy := _sample_y(pos.x + dx, pos.z + dz) - pos.y + lift
			verts.append(Vector3(dx, wy, dz))
			norms.append(Vector3.UP)
	for i in SEGS:
		var b := i * 2
		indices.append_array([b, b + 1, b + 2, b + 1, b + 3, b + 2])

	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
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
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.visible = false
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent_root.add_child(mi)
	return mi


func _make_ground_disk(
	node_name: String,
	radius: float,
	color: Color,
	pos: Vector3,
	parent_root: Node3D
) -> MeshInstance3D:
	const SEGS := 24
	var verts := PackedVector3Array([Vector3(0.0, 0.03, 0.0)])
	var norms := PackedVector3Array([Vector3.UP])
	var indices := PackedInt32Array()
	for i in SEGS + 1:
		var ang := (float(i) / float(SEGS)) * TAU
		var dx := cos(ang) * radius
		var dz := sin(ang) * radius
		var wy := _sample_y(pos.x + dx, pos.z + dz) - pos.y + 0.03
		verts.append(Vector3(dx, wy, dz))
		norms.append(Vector3.UP)
	for i in SEGS:
		indices.append_array([0, i + 1, i + 2])

	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent_root.add_child(mi)
	return mi


func _sample_footprint_min(x: float, z: float, rx: float, rz: float = -1.0) -> float:
	if _track != null:
		return _track.sample_footprint_min_y(x, z, rx, rz)
	return _sample_y(x, z)


func _sample_y(x: float, z: float) -> float:
	if _track != null:
		return _track.sample_height(x, z)
	return 0.0


func _clear_cargo_pickups() -> void:
	for p in _cargo_pickups:
		var node := p.get("node", null) as Node3D
		if node != null and is_instance_valid(node):
			var par := node.get_parent()
			if par != null:
				par.remove_child(node)
			node.queue_free()
	_cargo_pickups.clear()
	_dropped_worm_ids.clear()


func _poll_solo_worm_kills() -> void:
	for w in worms:
		var wid := String(w.get("id", ""))
		if wid.is_empty():
			continue
		var dead := bool(w.get("dead", false)) or float(w.get("hp", 0.0)) <= 0.0
		if not dead:
			_dropped_worm_ids.erase(wid)
		elif not _dropped_worm_ids.has(wid):
			_dropped_worm_ids[wid] = true
			_director_kills += 1
			var wp := w.get("pos", Vector3.ZERO) as Vector3
			var origin := Vector2(wp.x, wp.z)
			var is_elite := bool(w.get("elite", false)) or String(w.get("variant", "")) == WormRules.VARIANT_BOSS
			_spawn_cargo_pickup(wp, CargoRules.loot_for_worm(String(w.get("variant", "")), origin, is_elite))


func _spawn_cargo_pickup(raw_pos: Vector3, item: Dictionary) -> void:
	if _hub_root == null:
		return
	_cargo_pickup_seq += 1
	var px := raw_pos.x
	var pz := raw_pos.z
	var py := _sample_y(px, pz)
	var pos := Vector3(px, py, pz)

	var root := Node3D.new()
	root.name = "CargoPickup_%d" % _cargo_pickup_seq
	root.position = pos
	_hub_root.add_child(root)

	var rare := String(item.get("kind", "")) == CargoRules.LOOT_NEST_ORGAN or String(item.get("kind", "")) == CargoRules.LOOT_CLUTCH_EGG
	var accent := Color(0.32, 0.96, 0.58) if rare else Color(1.0, 0.78, 0.22)

	var box_mat := StandardMaterial3D.new()
	box_mat.albedo_color = Color(0.68, 0.44, 0.14) if not rare else Color(0.18, 0.56, 0.34)
	box_mat.metallic = 0.25
	box_mat.roughness = 0.55
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3(1.15, 0.72, 0.85)
	var box := MeshInstance3D.new()
	box.name = "CrateBody"
	box.mesh = box_mesh
	box.material_override = box_mat
	box.position = Vector3(0.0, 0.42, 0.0)
	root.add_child(box)

	var orb_mat := StandardMaterial3D.new()
	orb_mat.albedo_color = accent
	orb_mat.emission_enabled = true
	orb_mat.emission = accent
	orb_mat.emission_energy_multiplier = 2.6
	orb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var orb_mesh := BoxMesh.new()
	orb_mesh.size = Vector3(0.32, 0.32, 0.32)
	var orb := MeshInstance3D.new()
	orb.name = "BeaconOrb"
	orb.mesh = orb_mesh
	orb.material_override = orb_mat
	orb.position = Vector3(0.0, 1.25, 0.0)
	orb.rotation = Vector3(0.5, 0.7, 0.0)
	root.add_child(orb)

	var ring := _make_ground_ring("PickupRing", 2.0, 2.35, Color(accent.r, accent.g, accent.b, 0.85), Vector3(0.0, 0.12, 0.0), true, root)
	_cargo_pickups.append({
		"id": _cargo_pickup_seq,
		"item": item,
		"pos": pos,
		"node": root,
		"orb": orb,
		"ring": ring,
	})


func _step_cargo_pickups(delta: float, buggy_pos: Vector3, input: InputController, campaign: CampaignRules) -> void:
	_cargo_toast_t = maxf(0.0, _cargo_toast_t - delta)
	if _cargo_toast_t <= 0.0:
		_cargo_toast = ""
	var b2 := Vector2(buggy_pos.x, buggy_pos.z)
	for i in range(_cargo_pickups.size() - 1, -1, -1):
		var p := _cargo_pickups[i]
		var orb := p.get("orb", null) as MeshInstance3D
		if orb != null:
			orb.rotation.y += delta * 1.4
			orb.position.y = 1.25 + 0.14 * sin(_elapsed * 3.8 + float(i))
		var ring := p.get("ring", null) as MeshInstance3D
		if ring != null:
			var sc := 0.94 + 0.06 * sin(_elapsed * 4.5 + float(i))
			ring.scale = Vector3(sc, 1.0, sc)
		if campaign == null or failed or _outro_active:
			continue
		var p3 := p.get("pos", Vector3.ZERO) as Vector3
		if b2.distance_to(Vector2(p3.x, p3.z)) <= CargoRules.PICKUP_RADIUS:
			var item := p.get("item", {}) as Dictionary
			var res := campaign.collect_cargo_item(item)
			var node := p.get("node", null) as Node3D
			if node != null and is_instance_valid(node):
				var par := node.get_parent()
				if par != null:
					par.remove_child(node)
				node.queue_free()
			_cargo_pickups.remove_at(i)
			_cargo_toast = "Трофей: %s (+%d кг, +%d кр.)" % [
				String(item.get("title", "Груз")),
				roundi(float(item.get("weight_kg", 0.0))),
				int(item.get("value", 0)),
			]
			if bool(res.get("overloaded", false)):
				_cargo_toast += " · ПЕРЕГРУЗ!"
			_cargo_toast_t = 3.2
			if input != null:
				if bool(res.get("overloaded", false)):
					input.rumble(0.45, 0.28, 0.18)
				else:
					input.rumble(0.16, 0.12, 0.08)


func _pickup_positions_payload() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p in _cargo_pickups:
		out.append({
			"pos": p.get("pos", Vector3.ZERO),
			"item": p.get("item", {}),
		})
	return out


func _reset_story_director() -> void:
	_director = DirectorRules.reset_for_contract({}, 1, 3, 0, false)
	_director_kills = 0


func _reset_contract_director(arch: String, c_rules: Dictionary, base_worms: int) -> void:
	var allow_zero := (
		arch == ContractRules.ARCH_BOMB
		or arch == ContractRules.ARCH_NEST
		or arch == ContractRules.ARCH_RECON
	)
	var max_extra := maxi(1, int(c_rules.get("director_max_extra", 2)))
	var max_reinf := max_extra + (1 if allow_zero else 0)
	_director = DirectorRules.reset_for_contract(c_rules, 1, maxi(1, base_worms), max_reinf, allow_zero)
	_director_kills = 0


func _step_solo_director(
	delta: float,
	noise: float,
	buggy_pos: Vector3,
	is_contract: bool,
	c_rules: Dictionary
) -> void:
	var alive_n := _count_alive_worms()
	var res := DirectorRules.step_heat(_director, noise, delta, _director_kills, alive_n, 1)
	_director = res["state"] as Dictionary
	_director_kills = 0
	if not is_contract:
		return
	var req := String(res.get("spawn_request", DirectorRules.SPAWN_NONE))
	if req == DirectorRules.SPAWN_NONE:
		return
	_spawn_director_reinforcement(req, buggy_pos, is_contract, c_rules)


func _spawn_director_reinforcement(
	kind: String,
	buggy_pos: Vector3,
	is_contract: bool,
	c_rules: Dictionary
) -> void:
	var n_seq := worms.size()
	var spawned_count := int(_director.get("reinforcements_spawned", 1))
	var max_ext := WorldRules.WORLD_HALF_EXTENT - 40.0
	var ang := float(spawned_count) * 1.9 + _elapsed
	var sp_xz := Vector2(buggy_pos.x + cos(ang) * 40.0, buggy_pos.z + sin(ang) * 40.0)
	sp_xz = Vector2(clampf(sp_xz.x, -max_ext, max_ext), clampf(sp_xz.y, -max_ext, max_ext))
	if _mission_no == 4 and _is_worm_rock_blocked(sp_xz.x, sp_xz.y):
		sp_xz = Vector2(clampf(buggy_pos.x, -max_ext, max_ext), clampf(buggy_pos.z + 36.0, -max_ext, max_ext))
	var use_spitter := (
		(is_contract or _mission_no >= 4)
		and (kind == DirectorRules.SPAWN_ELITE or kind == DirectorRules.SPAWN_HUNTER)
		and (spawned_count % 2 == 1)
	)
	var variant := WormRules.VARIANT_SPITTER if use_spitter else WormRules.VARIANT_NORMAL
	var wid := "dir_w_%d_%d" % [spawned_count, n_seq]
	var w := _make_patrol_worm_dict(wid, "Грабоид", variant, sp_xz, 0.4)
	w = DirectorRules.apply_director_to_worm(w, kind, 1)
	var hp_mult := maxf(float(c_rules.get("worm_hp_mult", 1.0)), 1.0)
	if hp_mult > 1.01:
		w["hp"] = float(w["hp"]) * hp_mult
		w["max_hp"] = float(w["max_hp"]) * hp_mult
	worms.append(w)
	_ensure_visual_pool(worms.size())
	var idx := worms.size() - 1
	if idx >= 0 and idx < _visuals.size():
		_visuals[idx].visible = true
		_visuals[idx].set_variant(variant)
		_visuals[idx].reset()
		_visuals[idx].update(w, 0.0)
	var heat_pct := roundi(float(_director.get("heat", 0.0)))
	if kind == DirectorRules.SPAWN_HUNTER:
		_cargo_toast = "ЖАРА %d%%: вышел ОХОТНИК!" % heat_pct
		_cargo_toast_t = 3.8
		_queue_dialog_beat("director_hunter", 4.2)
	elif kind == DirectorRules.SPAWN_ELITE:
		_cargo_toast = "ЖАРА %d%%: элитный червь!" % heat_pct
		_cargo_toast_t = 3.2
	else:
		_cargo_toast = "ЖАРА %d%%: подкрепление стаи!" % heat_pct
		_cargo_toast_t = 2.8
