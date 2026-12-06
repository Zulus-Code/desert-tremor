extends SceneTree
## Headless unit tests for NavigationRules (compass heading/projection, map coordinates, and contextual markers).

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)


func _init() -> void:
	_test_heading_and_compass_ticks()
	_test_compass_projection_and_clamping()
	_test_world_to_map_norm()
	_test_contextual_nav_markers()
	_test_contract_nav_markers()
	_test_story_stage_markers()
	if _fails == 0:
		print("ALL NAVIGATION RULE TESTS PASSED")
	quit(1 if _fails > 0 else 0)


func _test_heading_and_compass_ticks() -> void:
	_check(is_equal_approx(NavigationRules.heading_deg_from_fwd(Vector2(0.0, -1.0)), 0.0), "facing -Z is North (0 deg)")
	_check(is_equal_approx(NavigationRules.heading_deg_from_fwd(Vector2(1.0, 0.0)), 90.0), "facing +X is East (90 deg)")
	_check(is_equal_approx(NavigationRules.heading_deg_from_fwd(Vector2(0.0, 1.0)), 180.0), "facing +Z is South (180 deg)")
	_check(is_equal_approx(NavigationRules.heading_deg_from_fwd(Vector2(-1.0, 0.0)), 270.0), "facing -X is West (270 deg)")
	_check(NavigationRules.heading_label(355.0) == "С", "heading near 360 wraps to North 'С'")
	_check(NavigationRules.heading_label(92.0) == "В", "heading 92 maps to East 'В'")

	# Crossing North seam (heading 350 deg) keeps both 315 ('СЗ'), 0 ('С'), and 45 ('СВ') visible cleanly.
	var ticks := NavigationRules.compass_ticks(350.0, 75.0)
	var labels := {}
	for t in ticks:
		if not String(t["label"]).is_empty():
			labels[String(t["label"])] = float(t["norm_x"])
	_check(labels.has("С") and absf(float(labels["С"]) - (10.0 / 75.0)) < 0.02, "North tick wraps smoothly across 360->0 seam")
	_check(labels.has("СЗ") and float(labels["СЗ"]) < 0.0, "NW lies left of 350 heading")
	_check(labels.has("СВ") and float(labels["СВ"]) > 0.0, "NE lies right of 350 heading")


func _test_compass_projection_and_clamping() -> void:
	var ahead := NavigationRules.project_compass_offset(0.0)
	_check(int(ahead["edge"]) == 0 and is_equal_approx(float(ahead["norm_x"]), 0.0), "target dead ahead sits at center")

	var half_right := NavigationRules.project_compass_offset(37.5)
	_check(int(half_right["edge"]) == 0 and absf(float(half_right["norm_x"]) - 0.5) < 0.01, "target +37.5 deg maps to +0.5 on 75 FOV strip")

	var behind_left := NavigationRules.project_compass_offset(-135.0)
	_check(int(behind_left["edge"]) == -1 and is_equal_approx(float(behind_left["norm_x"]), -1.0), "target far left/behind pins left edge (-1)")

	var behind_right := NavigationRules.project_compass_offset(140.0)
	_check(int(behind_right["edge"]) == 1 and is_equal_approx(float(behind_right["norm_x"]), 1.0), "target far right/behind pins right edge (+1)")


func _test_world_to_map_norm() -> void:
	var center := NavigationRules.world_to_map_norm(Vector2.ZERO)
	_check(center.is_equal_approx(Vector2(0.5, 0.5)), "origin maps to center of 4096x4096 map")
	var north_gate := NavigationRules.world_to_map_norm(Vector2(0.0, -1024.0))
	_check(is_equal_approx(north_gate.x, 0.5) and north_gate.y < 0.3, "north coordinates map toward top (low Y)")
	var south_east := NavigationRules.world_to_map_norm(Vector2(1024.0, 1024.0))
	_check(south_east.x > 0.7 and south_east.y > 0.7, "southeast maps to lower-right quadrant")


func _test_contextual_nav_markers() -> void:
	# 1. Transit mode with damaged buggy and ready garage repair -> primary destination + secondary repair marker.
	var m_transit := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_TRANSIT,
		"target_mission_no": 2,
		"pos_xz": Vector2(0.0, -10.0),
		"fwd_xz": Vector2(0.0, -1.0),
		"waypoint": {"active": true, "mission_no": 2, "title": "Кладка в пещере", "world_xz": Vector2(98.0, -52.0)},
		"garage_repair_ready": true,
		"player_hp": 60.0,
		"max_hp": 100.0,
	})
	_check(m_transit.size() == 2, "transit shows zone destination + PSS repair when damaged")
	_check(String(m_transit[0]["id"]) == "transit_zone" and String(m_transit[1]["id"]) == "garage_repair", "transit lists target first then garage")

	# 2. Active M1 switches from worms to green Ranch Gate report when all worms dead.
	var m1_done := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_ACTIVE,
		"mission_no": 1,
		"worms_alive": 0,
		"pos_xz": WorldRules.M1_FUNNEL_XZ,
		"fwd_xz": Vector2(0.0, -1.0),
	})
	_check(m1_done.size() == 1 and String(m1_done[0]["kind"]) == NavigationRules.KIND_RETURN, "M1 returns green report marker after worms cleared")

	# 3. Active M2 switches to urgent escape when bomb is armed.
	var m2_armed := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_ACTIVE,
		"mission_no": 2,
		"bomb_state": BombRules.STATE_ARMED,
		"pos_xz": WorldRules.ZONE_CANYON_EAST_XZ,
		"fwd_xz": Vector2(0.0, -1.0),
	})
	_check(m2_armed.size() == 1 and String(m2_armed[0]["kind"]) == NavigationRules.KIND_URGENT, "M2 armed bomb flips compass to urgent canyon escape")

	# 4. Active M4 prioritizes remaining unplaced bomb site, then flips to east exit once armed.
	var m4_one_left := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_ACTIVE,
		"mission_no": 4,
		"pos_xz": WorldRules.ZONE_CANYON_XZ + Vector2(6.0, 0.0),
		"fwd_xz": Vector2(-1.0, 0.0),
		"m4_bombs": [
			{"state": BombRules.STATE_ARMED_WAIT, "pos_xz": WorldRules.M4_BOMB_A_XZ},
			{"state": BombRules.STATE_IDLE, "pos_xz": WorldRules.M4_BOMB_B_XZ},
		],
	})
	_check(m4_one_left.size() == 1 and String(m4_one_left[0]["short_label"]) == "B", "M4 drops placed bomb A and points to remaining bomb B")

	var m4_escape := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_ACTIVE,
		"mission_no": 4,
		"pos_xz": WorldRules.M4_BOMB_B_XZ,
		"fwd_xz": Vector2(-1.0, 0.0),
		"m4_bombs": [
			{"state": BombRules.STATE_ARMED, "pos_xz": WorldRules.M4_BOMB_A_XZ},
			{"state": BombRules.STATE_ARMED, "pos_xz": WorldRules.M4_BOMB_B_XZ},
		],
	})
	_check(m4_escape.size() == 1 and String(m4_escape[0]["kind"]) == NavigationRules.KIND_URGENT, "M4 synchronized timer points east exit out of canyon blast")
	_check(int(m4_escape[0]["edge"]) == 1 or absf(float(m4_escape[0]["angle_deg"])) > 90.0, "facing West makes East escape sit behind player")

	# 5. Active M5 targets GeoTek generator first, then shifts to remaining mine patrol once destroyed.
	var m5_gen := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_ACTIVE,
		"mission_no": 5,
		"pos_xz": WorldRules.ZONE_MINE_XZ + Vector2(2.0, 34.0),
		"fwd_xz": Vector2(0.0, -1.0),
		"m5_generator_destroyed": false,
		"worms_alive": 2,
	})
	_check(m5_gen.size() == 1 and String(m5_gen[0]["id"]) == "m5_generator", "M5 targets GeoTek generator while jammer active")
	var m5_cleanup := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_ACTIVE,
		"mission_no": 5,
		"pos_xz": MineRules.GENERATOR_XZ,
		"fwd_xz": Vector2(0.0, -1.0),
		"m5_generator_destroyed": true,
		"worms_alive": 1,
		"has_nearest_worm": true,
		"nearest_worm_xz": MineRules.GENERATOR_XZ + Vector2(-12.0, -8.0),
	})
	_check(m5_cleanup.size() == 1 and String(m5_cleanup[0]["id"]) == "m5_patrol", "M5 targets remaining patrol worm once generator destroyed")

	# 6. Active M6 targets Boss during boss stage and thermobaric nest bomb / escape during bomb stage.
	var m6_boss := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_ACTIVE,
		"mission_no": 6,
		"m6_stage": BossRules.STAGE_BOSS,
		"pos_xz": BossRules.QUARRY_CENTER_XZ + Vector2(28.0, 2.0),
		"fwd_xz": Vector2(-1.0, 0.0),
		"has_nearest_worm": true,
		"nearest_worm_xz": BossRules.QUARRY_CENTER_XZ,
	})
	_check(m6_boss.size() == 1 and String(m6_boss[0]["id"]) == "m6_boss" and String(m6_boss[0]["kind"]) == NavigationRules.KIND_URGENT, "M6 marks Blind Burrower boss urgently")
	var m6_escape := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_ACTIVE,
		"mission_no": 6,
		"m6_stage": BossRules.STAGE_BOMB,
		"bomb_state": BombRules.STATE_ARMED,
		"pos_xz": BossRules.QUARRY_CENTER_XZ,
		"fwd_xz": Vector2(-1.0, 0.0),
	})
	_check(m6_escape.size() == 1 and String(m6_escape[0]["id"]) == "m6_escape", "M6 armed thermobaric bomb flips compass to East escape")

	# 7. Cleanup mode prioritizes nearest of the remaining stragglers; post-victory freeroam stays peaceful.
	var cleanup_nav := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_CLEANUP,
		"pos_xz": Vector2(15.0, -60.0),
		"fwd_xz": Vector2(0.0, -1.0),
		"cleanup_targets": [
			{"id": "s1", "label": "Восток", "short": "2/3", "world_xz": Vector2(54.0, -14.0)},
			{"id": "s0", "label": "Ранчо", "short": "1/3", "world_xz": Vector2(14.0, -64.0)},
		],
	})
	_check(cleanup_nav.size() == 2 and String(cleanup_nav[0]["id"]) == "s0", "cleanup sorts nearest surviving straggler first")
	var peace_nav := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_FREEROAM,
		"pos_xz": Vector2.ZERO,
		"fwd_xz": Vector2(0.0, -1.0),
	})
	_check(peace_nav.is_empty(), "peaceful post-victory freeroam adds no threat markers")


func _test_contract_nav_markers() -> void:
	var transit := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_CONTRACT_TRANSIT,
		"pos_xz": WorldRules.GARAGE_REPAIR_XZ,
		"fwd_xz": Vector2(0.0, -1.0),
		"waypoint": {"active": true, "title": "Разведка", "sector": "Соляные равнины", "world_xz": WorldRules.ZONE_SALT_FLATS_XZ},
	})
	_check(transit.size() == 1 and String(transit[0]["id"]) == "contract_zone", "contract transit points to contract zone")

	var recon := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_CONTRACT_ACTIVE,
		"contract_archetype": ContractRules.ARCH_RECON,
		"contract_center_xz": WorldRules.ZONE_MINE_XZ,
		"pos_xz": WorldRules.ZONE_MINE_XZ + Vector2(0.0, 20.0),
		"fwd_xz": Vector2(0.0, -1.0),
	})
	_check(recon.size() == 1 and String(recon[0]["short_label"]) == "СКАН", "active recon points to scan center")

	var ret := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_CONTRACT_RETURN,
		"pos_xz": WorldRules.ZONE_RANCH_XZ,
		"fwd_xz": Vector2(0.0, 1.0),
	})
	_check(ret.size() == 1 and String(ret[0]["kind"]) == NavigationRules.KIND_RETURN and String(ret[0]["short_label"]) == "ОТЧЁТ", "contract return guides green marker back to PSS Garage")


func _test_story_stage_markers() -> void:
	var st1 := StoryRules.make_state(1)
	var m1_val := StoryRules.get_nav_marker(st1, {})
	var nav1 := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_ACTIVE,
		"mission_no": 1,
		"pos_xz": WorldRules.ZONE_RANCH_XZ,
		"fwd_xz": Vector2(0.0, -1.0),
		"story_marker": m1_val,
	})
	_check(nav1.size() == 1 and String(nav1[0]["id"]) == "m1_meet_val", "story_marker overrides default M1 marker")
	_check(nav1[0]["world_xz"] == WorldRules.M1_VAL_INSPECT_XZ, "M1 step 1 nav marker targets Val")

	var st2 := StoryRules.make_state(2)
	var m2_relay := StoryRules.get_nav_marker(st2, {})
	var nav2 := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_ACTIVE,
		"mission_no": 2,
		"pos_xz": WorldRules.M2_APPROACH_XZ,
		"fwd_xz": Vector2(0.0, -1.0),
		"story_marker": m2_relay,
	})
	_check(nav2.size() == 1 and String(nav2[0]["id"]) == "m2_inspect_relay", "M2 step 1 nav marker points to GeoTecRelay")
	_check(nav2[0]["world_xz"] == WorldRules.m2_relay_xz(), "M2 step 1 world_xz matches relay position")

	var st3 := StoryRules.make_state(3)
	var m3_term := StoryRules.get_nav_marker(st3, {})
	var nav3 := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_ACTIVE,
		"mission_no": 3,
		"pos_xz": WorldRules.M3_APPROACH_XZ,
		"fwd_xz": Vector2(0.0, 1.0),
		"story_marker": m3_term,
	})
	_check(nav3.size() == 1 and String(nav3[0]["id"]) == "m3_activate_terminal", "M3 step 1 marker points to PssLogTerminal")
	_check(nav3[0]["world_xz"] == WorldRules.m3_terminal_xz(), "M3 step 1 world_xz matches terminal")

	var st4 := StoryRules.make_state(4)
	var m4_rec := StoryRules.get_nav_marker(st4, {})
	var nav4 := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_ACTIVE,
		"mission_no": 4,
		"pos_xz": WorldRules.ZONE_CANYON_XZ + Vector2(26.0, 0.0),
		"fwd_xz": Vector2(-1.0, 0.0),
		"story_marker": m4_rec,
	})
	_check(nav4.size() == 1 and String(nav4[0]["id"]) == "m4_inspect_recon", "M4 step 1 marker points to M4_RECON_XZ")
	_check(nav4[0]["world_xz"] == WorldRules.M4_RECON_XZ, "M4 step 1 world_xz matches field recon spot")

	var st5 := StoryRules.make_state(5)
	var nav5 := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_ACTIVE,
		"mission_no": 5,
		"pos_xz": WorldRules.ZONE_MINE_XZ + Vector2(2.0, 34.0),
		"fwd_xz": Vector2(0.0, -1.0),
		"story_marker": StoryRules.get_nav_marker(st5, {}),
	})
	_check(nav5.size() == 1 and String(nav5[0]["id"]) == "m5_inspect_archive", "M5 step 1 points to archive container")

	var st6 := StoryRules.make_state(6)
	var nav6 := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_ACTIVE,
		"mission_no": 6,
		"pos_xz": WorldRules.ZONE_NESTS_XZ + Vector2(38.0, 2.0),
		"fwd_xz": Vector2(-1.0, 0.0),
		"story_marker": StoryRules.get_nav_marker(st6, {}),
	})
	_check(nav6.size() == 1 and String(nav6[0]["id"]) == "m6_inspect_lab", "M6 step 1 points to mobile lab")

	var nav_epi := NavigationRules.build_nav_markers({
		"mode": CampaignRules.MODE_EPILOGUE,
		"pos_xz": WorldRules.ZONE_NESTS_XZ,
		"fwd_xz": Vector2(1.0, 0.0),
	})
	_check(nav_epi.size() >= 1 and String(nav_epi[0]["id"]) == "epilogue_report" and String(nav_epi[0]["kind"]) == NavigationRules.KIND_RETURN, "epilogue guides green return marker back to PSS HQ")
