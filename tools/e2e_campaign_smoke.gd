extends SceneTree
## Headless E2E runtime campaign smoke test inside res://scenes/main.tscn.
## Walks from title menu through M1-M6 mini-stages, 3-straggler cleanup, PSS HQ epilogue,
## outro -> freeroam victory, contract cycle, cargo sale, garage repair and Earl shop upgrade.
## Run: godot --headless --path . --script res://tools/e2e_campaign_smoke.gd

const DT := 0.1

var _main: Node
var _mission: Mission
var _campaign: CampaignRules
var _hud: GpuHud
var _menu: GameMenu
var _input: InputController
var _pos_xz := Vector2.ZERO
var _fails := 0
var _started := false


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("E2E FAIL: %s" % msg)


func _initialize() -> void:
	var packed := load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		_fails += 1
		push_error("E2E FAIL: failed to load res://scenes/main.tscn")
		quit(1)
		return
	_main = packed.instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run_suite()
	if _fails == 0:
		print("PASS: e2e_campaign_smoke (M1-M6 + cleanup + epilogue + contract + HUD OK)")
	else:
		push_error("e2e_campaign_smoke: %d failure(s)" % _fails)
	quit(1 if _fails > 0 else 0)
	return false


func _step(dt: float = DT, use_held: bool = false, decoy: bool = false) -> Dictionary:
	_input.use_held = use_held
	_input.decoy_pressed = decoy
	var pos3 := Vector3(_pos_xz.x, _main.track.sample_height(_pos_xz.x, _pos_xz.y), _pos_xz.y)
	var info := _mission.update(dt, pos3, Vector3.FORWARD, 0.0, false, _input, _campaign)
	_input.decoy_pressed = false
	if _hud != null and not info.is_empty():
		_hud.set_combat_status(
			int(info.get("worms_alive", 0)),
			int(info.get("worms_total", 0)),
			float(info.get("player_hp", 100.0)),
			float(info.get("noise_radius", 0.0)),
			String(info.get("objective", "")),
			String(info.get("notice", "")),
			bool(info.get("completed", false)),
			bool(info.get("failed", false)),
			_input.active_device,
			info
		)
	return info


func _hold_use_until(max_sec: float, target_stage: String, use_fn: Callable = Callable()) -> Dictionary:
	var elapsed := 0.0
	var info: Dictionary = {}
	while elapsed < max_sec:
		info = _step(DT, true)
		elapsed += DT
		if not target_stage.is_empty() and String(info.get("story_stage_id", "")) == target_stage:
			break
		if use_fn.is_valid() and bool(use_fn.call(info)):
			break
	_step(DT, false)
	return info


func _kill_all_worms() -> Dictionary:
	var targets: Array = _mission.get(&"_m5_turret_targets") as Array
	for ti in targets.size():
		var td := targets[ti] as Dictionary
		if bool(td.get("is_structure", false)):
			continue
		td["phase"] = WormRules.PHASE_VULNERABLE
		targets[ti] = WormRules.damage_worm(td, 9999.0, true)
	for i in _mission.worms.size():
		var w := _mission.worms[i]
		w["phase"] = WormRules.PHASE_VULNERABLE
		w = WormRules.damage_worm(w, 9999.0, true)
		_mission.worms[i] = w
	return _step(0.15, false)


func _flush_dialog_stage(expected_next_mode: String = "", next_mission_no: int = 0) -> Dictionary:
	var info := _step(DT, false)
	for _guard in range(40):
		var mode_ok := expected_next_mode.is_empty() or _campaign.mode == expected_next_mode
		var no_ok := next_mission_no == 0 or _campaign.target_mission_no == next_mission_no
		if not expected_next_mode.is_empty() and mode_ok and no_ok:
			break
		_mission.advance_radio()
		info = _step(0.35, false)
		if expected_next_mode.is_empty() and String(info.get("radio_body", "")).is_empty() and int(info.get("radio_queue_remaining", 0)) == 0:
			break
	return info


func _enter_zone(mission_no: int) -> Dictionary:
	var cfg := WorldRules.get_zone_config(mission_no)
	_pos_xz = cfg["trigger_center"] as Vector2
	return _step(DT, false)


func _pause_text() -> String:
	return String(_main.call(&"_menu_status_text"))


func _run_suite() -> void:
	_mission = _main.get("mission") as Mission
	_campaign = _main.get("campaign") as CampaignRules
	_hud = _main.get("hud") as GpuHud
	_menu = _main.get("game_menu") as GameMenu
	_input = _main.get("input") as InputController
	_check(_mission != null and _campaign != null and _hud != null and _menu != null and _input != null, "Main scene dependencies initialized")
	if _fails > 0:
		return

	_check(_menu.is_open() and _menu.rules.is_title_mode(), "boot starts in open title menu")
	_check(_campaign.mode == CampaignRules.MODE_MENU, "campaign starts in menu mode")

	_main.call(&"_start_mission", 1, true, "campaign")
	_check(_campaign.mode == CampaignRules.MODE_TRANSIT and _campaign.target_mission_no == 1, "campaign launch enters transit to M1")
	_pos_xz = Vector2(0.0, 6.0)
	var info := _step(DT, false)
	_check(String(info.get("radio_clip_id", "")).begins_with("campaign_dispatch"), "campaign launch plays campaign_dispatch radio clip")
	_check("Перегон к Миссии 1" in _pause_text(), "pause status reports M1 transit")

	_run_m1()
	_check_garage_repair()
	_run_m2()
	_run_m3()
	_run_m4()
	_run_m5()
	_run_m6_cleanup_and_epilogue()
	_run_post_campaign_contract_and_shop()


func _run_m1() -> void:
	var info := _enter_zone(1)
	_check(_campaign.mode == CampaignRules.MODE_ACTIVE and String(info.get("story_stage_id", "")) == "m1_meet_val", "M1 activates at m1_meet_val")
	_check("Шаг 1/6" in _pause_text(), "M1 pause text shows Шаг 1/6")

	_pos_xz = WorldRules.M1_VAL_INSPECT_XZ
	info = _step(DT, false)
	_check(String(info.get("story_stage_id", "")) == "m1_probe_scan1", "meeting Val opens m1_probe_scan1")
	_check(String(info.get("radio_clip_id", "")).begins_with("m1_val_briefing"), "m1_val_briefing interrupts cleanly without queue leak")
	_check("Шаг 2/6" in _pause_text(), "M1 pause text updates to Шаг 2/6")

	_pos_xz = WorldRules.M1_PROBE_XZ
	info = _hold_use_until(2.5, "m1_probe_scan2")
	_check(String(info.get("story_stage_id", "")) == "m1_probe_scan2", "first probe scan opens deep plate inspect")

	info = _hold_use_until(2.5, "m1_combat")
	_check(String(info.get("story_stage_id", "")) == "m1_combat" and int(info.get("worms_alive", 0)) >= 2, "second probe inspect triggers M1 worm wave")
	var m_lbl := _hud.get(&"_mission_label") as Label
	_check(m_lbl != null and "Шаг 4/6" in m_lbl.text, "HUD displays Шаг 4/6 during M1 combat")
	_menu.open_menu(_pause_text())
	_menu.close_menu()

	info = _kill_all_worms()
	_check(String(info.get("story_stage_id", "")) == "m1_return_val", "clearing M1 worms prompts return to Val")

	_pos_xz = WorldRules.M1_VAL_INSPECT_XZ
	info = _step(DT, false)
	_check(String(info.get("story_stage_id", "")) == "m1_team_report", "returning to Val enters m1_team_report radio beat")

	_flush_dialog_stage(CampaignRules.MODE_TRANSIT, 2)
	_check(_campaign.mode == CampaignRules.MODE_TRANSIT and _campaign.target_mission_no == 2, "M1 finishes cleanly into M2 transit")
	_check(_campaign.garage_repair_ready, "garage repair activates after M1")


func _check_garage_repair() -> void:
	_mission.player_hp = 55.0
	_pos_xz = WorldRules.GARAGE_REPAIR_XZ
	var info := _step(DT, false)
	_check(is_equal_approx(_mission.player_hp, 100.0), "Perfection garage pad repairs hull to 100 HP")
	_check(String(info.get("radio_clip_id", "")).begins_with("garage_repair"), "garage repair triggers garage_repair radio beat")


func _run_m2() -> void:
	var info := _enter_zone(2)
	_check(String(info.get("story_stage_id", "")) == "m2_inspect_relay", "M2 starts at relay inspect")

	_pos_xz = WorldRules.m2_relay_xz()
	info = _hold_use_until(2.5, "m2_clear_guards")
	_check(String(info.get("story_stage_id", "")) == "m2_clear_guards" and int(info.get("worms_alive", 0)) >= 2, "relay inspect spawns M2 clutch guards")

	info = _kill_all_worms()
	_check(String(info.get("story_stage_id", "")) == "m2_plant_bomb", "clearing M2 guards unlocks bomb plant")

	_pos_xz = WorldRules.ZONE_CANYON_EAST_XZ
	info = _hold_use_until(4.0, "", func(d: Dictionary) -> bool:
		return String(d.get("bomb_state", "")) == BombRules.STATE_ARMED
	)
	_check(String(info.get("bomb_state", "")) == BombRules.STATE_ARMED, "M2 cave bomb arms on [E] hold")
	_check(String(info.get("radio_clip_id", "")).begins_with("m2_bomb_armed"), "M2 armed bomb plays m2_bomb_armed beat")

	_pos_xz = WorldRules.M2_APPROACH_XZ
	for _tick in range(120):
		info = _step(0.15, false)
		if String(info.get("story_stage_id", "")) == "m2_post_scan":
			break
	_check(String(info.get("story_stage_id", "")) == "m2_post_scan", "M2 explosion opens m2_post_scan stage")

	_pos_xz = WorldRules.m2_relay_xz()
	_hold_use_until(2.5, "")
	_check(_campaign.mode == CampaignRules.MODE_TRANSIT and _campaign.target_mission_no == 3, "M2 post-scan completes into M3 transit")


func _run_m3() -> void:
	var info := _enter_zone(3)
	_check(String(info.get("story_stage_id", "")) == "m3_activate_terminal", "M3 starts at bunker terminal activation")

	_pos_xz = WorldRules.m3_terminal_xz()
	info = _hold_use_until(2.5, "m3_defend_waves")
	_check(String(info.get("story_stage_id", "")) == "m3_defend_waves", "M3 terminal starts wave defense")

	for _w in range(40):
		if String(info.get("story_stage_id", "")) == "m3_collect_logs":
			break
		if int(info.get("worms_alive", 0)) > 0:
			info = _kill_all_worms()
		else:
			info = _step(0.5, false)
	_check(String(info.get("story_stage_id", "")) == "m3_collect_logs", "clearing 3 waves opens M3 log extraction")

	_pos_xz = WorldRules.m3_terminal_xz()
	info = _hold_use_until(2.5, "m3_debrief")
	_check(String(info.get("story_stage_id", "")) == "m3_debrief", "M3 logs unlock debrief stage")

	_flush_dialog_stage(CampaignRules.MODE_TRANSIT, 4)
	_check(_campaign.mode == CampaignRules.MODE_TRANSIT and _campaign.target_mission_no == 4, "M3 debrief finishes into M4 transit")


func _run_m4() -> void:
	var info := _enter_zone(4)
	_check(String(info.get("story_stage_id", "")) == "m4_inspect_recon", "M4 starts at acid recon inspection")

	_pos_xz = WorldRules.M4_RECON_XZ
	info = _hold_use_until(2.5, "m4_bombs_assault")
	_check(String(info.get("story_stage_id", "")) == "m4_bombs_assault", "M4 recon enters twin-bomb assault")

	_pos_xz = WorldRules.M4_BOMB_A_XZ
	info = _hold_use_until(4.0, "", func(d: Dictionary) -> bool:
		return int(d.get("m4_bombs_placed", 0)) >= 1
	)
	_check(int(info.get("m4_bombs_placed", 0)) == 1, "M4 bomb A arms")

	_pos_xz = WorldRules.M4_BOMB_B_XZ
	info = _hold_use_until(4.0, "", func(d: Dictionary) -> bool:
		return String(d.get("bomb_state", "")) == BombRules.STATE_ARMED
	)
	_check(String(info.get("bomb_state", "")) == BombRules.STATE_ARMED and int(info.get("m4_bombs_placed", 0)) == 2, "M4 bomb B arms both charges")
	_check(String(info.get("radio_clip_id", "")).begins_with("m4_both_armed"), "M4 plays m4_both_armed beat")

	_pos_xz = WorldRules.M4_ESCAPE_XZ
	for _tick in range(100):
		info = _step(0.15, false)
		if String(info.get("story_stage_id", "")) == "m4_inspect_breach":
			break
	_check(String(info.get("story_stage_id", "")) == "m4_inspect_breach", "M4 twin blast opens north breach inspect")

	_pos_xz = WorldRules.M4_BREACH_XZ
	info = _hold_use_until(2.5, "m4_intercept")
	_check(String(info.get("story_stage_id", "")) == "m4_intercept", "M4 breach inspect opens GeoTec intercept dialog")

	_flush_dialog_stage(CampaignRules.MODE_TRANSIT, 5)
	_check(_campaign.mode == CampaignRules.MODE_TRANSIT and _campaign.target_mission_no == 5, "M4 finishes into M5 transit")
	_check(_campaign.has_armor_upgrade(), "M4 unlocks 150 HP armor upgrade")


func _run_m5() -> void:
	var info := _enter_zone(5)
	_check(String(info.get("story_stage_id", "")) == "m5_inspect_archive", "M5 starts at archive inspect")
	_check(float(info.get("radar_jam", 0.0)) > 0.5, "M5 jammer jams radar while generator stands")

	_pos_xz = WorldRules.M5_ARCHIVE_INSPECT_XZ
	info = _hold_use_until(2.5, "m5_assault_mine")
	_check(String(info.get("story_stage_id", "")) == "m5_assault_mine" and int(info.get("worms_alive", 0)) >= 2, "M5 archive alarm opens mine assault and guards")

	var gen_var: Variant = _mission.get(&"_m5_generator")
	var gen := gen_var as Dictionary if gen_var is Dictionary else {}
	gen = MineRules.sync_generator_from_target(gen, {"hp": 0.0, "dead": true})
	_mission.set(&"_m5_generator", gen)
	_pos_xz = MineRules.MINE_PORTAL_XZ
	info = _step(DT, false)
	_check(bool(info.get("m5_generator_destroyed", false)), "destroying M5 generator clears jammer")
	_check(is_equal_approx(float(info.get("radar_jam", 1.0)), 0.0), "M5 radar jam drops to 0 after generator blast")

	info = _kill_all_worms()
	_check(String(info.get("story_stage_id", "")) == "m5_scan_wreck", "clearing M5 guards opens black-box scan")

	_pos_xz = MineRules.GENERATOR_XZ
	info = _hold_use_until(2.5, "m5_debrief")
	_check(String(info.get("story_stage_id", "")) == "m5_debrief", "M5 wreck scan opens debrief dialog")

	_flush_dialog_stage(CampaignRules.MODE_TRANSIT, 6)
	_check(_campaign.mode == CampaignRules.MODE_TRANSIT and _campaign.target_mission_no == 6, "M5 finishes into M6 transit")
	_check(_campaign.has_geotec_upgrade(), "M5 unlocks GeoTec x2 damage + boost cooldown upgrade")


func _run_m6_cleanup_and_epilogue() -> void:
	var info := _enter_zone(6)
	_check(String(info.get("story_stage_id", "")) == "m6_inspect_lab", "M6 starts at GeoTec mobile lab inspect")

	_pos_xz = WorldRules.M6_LAB_INSPECT_XZ
	info = _hold_use_until(2.5, "m6_quarry_battle")
	_check(String(info.get("story_stage_id", "")) == "m6_quarry_battle", "M6 lab inspect enters quarry battle")

	for _w in range(30):
		if String(info.get("m6_stage", "")) == BossRules.STAGE_BOSS:
			break
		if int(info.get("worms_alive", 0)) > 0:
			info = _kill_all_worms()
		else:
			info = _step(0.5, false)
	_check(String(info.get("m6_stage", "")) == BossRules.STAGE_BOSS and _mission.worms.size() == 1, "clearing quarry guard waves spawns Blind Burrower boss")
	_check(String(info.get("radio_clip_id", "")).begins_with("m6_boss"), "Blind Burrower spawn plays m6_boss radio beat")

	_pos_xz = BossRules.QUARRY_CENTER_XZ
	info = _step(DT, false, true)
	_check(bool(info.get("decoy_active", false)), "firing [G] decoy deploys active decoy during M6 boss")

	_kill_all_worms()
	info = _step(DT, false)
	_check(String(info.get("m6_stage", "")) == BossRules.STAGE_BOMB, "defeating Blind Burrower opens thermobaric bomb phase")

	_pos_xz = BossRules.QUARRY_CENTER_XZ
	info = _hold_use_until(4.0, "", func(d: Dictionary) -> bool:
		return String(d.get("bomb_state", "")) == BombRules.STATE_ARMED
	)
	_check(String(info.get("bomb_state", "")) == BombRules.STATE_ARMED, "M6 thermobaric bomb arms")
	_check(String(info.get("radio_clip_id", "")).begins_with("m6_bomb_armed"), "M6 bomb arming plays m6_bomb_armed beat")

	_pos_xz = BossRules.NEST_ESCAPE_XZ
	for _tick in range(120):
		info = _step(0.15, false)
		if _campaign.mode == CampaignRules.MODE_CLEANUP:
			break
	_check(_campaign.mode == CampaignRules.MODE_CLEANUP and _campaign.cleanup_remaining == 3, "M6 blast enters 3-straggler cleanup mode")

	info = _kill_all_worms()
	_check(_campaign.mode == CampaignRules.MODE_EPILOGUE, "killing 3 stragglers opens PSS HQ epilogue")
	_check(String(info.get("radio_clip_id", "")).begins_with("m6_cleanup_done"), "cleanup completion plays m6_cleanup_done")
	_check("Финал" in _pause_text(), "epilogue pause summary includes Финал")

	_pos_xz = WorldRules.EPILOGUE_REPORT_XZ
	info = _hold_use_until(2.5, "", func(_d: Dictionary) -> bool:
		return _campaign.mode == CampaignRules.MODE_FREEROAM
	)
	_check(_campaign.mode == CampaignRules.MODE_FREEROAM and _campaign.campaign_won, "holding [E] at PSS HQ finishes campaign into freeroam")
	_check(_mission.is_outro_active() and String(info.get("radio_clip_id", "")).begins_with("m6_finale"), "epilogue report starts outro and m6_finale dialog")

	_mission.skip_outro()
	_step(DT, false)
	_check(not _mission.is_outro_active() and _mission.consume_victory_prompt(), "skip_outro unlocks victory prompt cleanly")


func _run_post_campaign_contract_and_shop() -> void:
	var board := ContractRules.generate_board(707)
	var chosen: Dictionary = {}
	for c: Dictionary in board:
		if String(c.get("archetype", "")) == ContractRules.ARCH_CLEAR:
			chosen = c
			break
	if chosen.is_empty():
		var fallback_zone := ContractRules.get_contract_zones()[0]
		chosen = ContractRules.build_contract(707, 0, ContractRules.ARCH_CLEAR, fallback_zone, [], ContractRules.DIFF_GREEN)

	_main.call(&"_start_contract", chosen)
	_check(_campaign.mode == CampaignRules.MODE_CONTRACT_TRANSIT, "contract starts in transit mode")
	_check("Выезд на контракт" in _pause_text(), "pause text shows active contract transit")

	_pos_xz = chosen["center_xz"] as Vector2
	var info := _step(DT, false)
	_check(_campaign.mode == CampaignRules.MODE_CONTRACT_ACTIVE and int(info.get("worms_alive", 0)) >= 1, "arriving at contract center spawns worms")

	info = _kill_all_worms()
	_check(_campaign.mode == CampaignRules.MODE_CONTRACT_RETURN, "clearing contract worms enters return-to-garage mode")
	var pickups: Array = _mission.get(&"_cargo_pickups") as Array
	_check(not pickups.is_empty(), "clearing contract worms spawns trophy cargo pickup")
	if not pickups.is_empty():
		var first_p := (pickups[0] as Dictionary).get("pos", Vector3.ZERO) as Vector3
		_pos_xz = Vector2(first_p.x, first_p.z)
		info = _step(DT, false)
		_check(int(info.get("cargo_items", 0)) >= 1, "driving over trophy pickup loads cargo hold")

	_pos_xz = WorldRules.GARAGE_REPAIR_XZ
	info = _step(DT, false)
	_check(_campaign.mode == CampaignRules.MODE_FREEROAM and _campaign.credits > int(chosen["reward"]), "returning to garage awards contract + cargo credits into freeroam")
	_check(_campaign.contracts_completed == 1, "contracts_completed increments to 1")

	if _campaign.credits < 120:
		_campaign.credits = 120
	var shop_res := _campaign.buy_earl_upgrade("chassis_rack")
	_check(bool(shop_res.get("bought", false)), "Earl shop purchases chassis_rack upgrade")
	_check(is_equal_approx(CargoRules.effective_capacity(_campaign.earl_upgrades), 160.0), "chassis_rack expands hold capacity to 160 kg")
