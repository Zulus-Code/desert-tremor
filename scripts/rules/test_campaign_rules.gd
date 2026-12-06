extends SceneTree
## Headless unit tests for CampaignRules (seamless zone progression, out-of-order guard, and garage pit-stop).

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)


func _init() -> void:
	_test_seamless_campaign_progression()
	_test_out_of_order_zone_is_ignored()
	_test_garage_repair_and_checkpoint_restart()
	_test_debug_launch_keeps_teleport_and_history()
	_test_contract_lifecycle_transit_active_return_report()
	_test_cargo_delivery_death_loss_and_earl_shop()
	if _fails == 0:
		print("ALL CAMPAIGN RULE TESTS PASSED")
	quit(1 if _fails > 0 else 0)


func _test_seamless_campaign_progression() -> void:
	var c := CampaignRules.new()
	var start := c.start_campaign()
	_check(not bool(start["teleport"]), "campaign start does not teleport beyond PSS hub")
	_check(c.mode == CampaignRules.MODE_TRANSIT and c.target_mission_no == 1, "campaign begins in transit to Mission 1")

	# Standing at PSS garage (0, 6) does not activate M1 yet.
	var at_hub := c.step_position(Vector2(0.0, 6.0), 100.0)
	_check(int(at_hub["activated_mission"]) == 0, "hub start waits until buggy reaches Ranch Gate")

	# Arriving at Ranch Gate triggers Mission 1.
	var at_m1 := c.step_position(WorldRules.get_zone_config(1)["trigger_center"] as Vector2, 100.0)
	_check(int(at_m1["activated_mission"]) == 1 and c.mode == CampaignRules.MODE_ACTIVE, "entering M1 trigger activates Mission 1")

	# Completing M1 transitions smoothly into transit toward M2 (no teleport).
	var done1 := c.complete_active_mission()
	_check(int(done1["next_mission_no"]) == 2 and not bool(done1["freeroam"]), "M1 completion transitions to transit M2")
	_check(c.mode == CampaignRules.MODE_TRANSIT and bool(c.completed_zones.get(1, false)), "M1 marked completed")

	var wp2 := c.get_transit_waypoint(WorldRules.ZONE_RANCH_XZ, Vector2(0.0, -1.0))
	_check(bool(wp2["active"]) and int(wp2["mission_no"]) == 2, "transit waypoint targets Mission 2")

	# Entering M2 canyon activates Mission 2.
	var at_m2 := c.step_position(WorldRules.get_zone_config(2)["trigger_center"] as Vector2, 80.0)
	_check(int(at_m2["activated_mission"]) == 2 and c.mode == CampaignRules.MODE_ACTIVE, "entering M2 approach activates Mission 2")

	var done2 := c.complete_active_mission()
	_check(int(done2["next_mission_no"]) == 3 and c.mode == CampaignRules.MODE_TRANSIT, "M2 completion transitions to transit M3")

	var at_m3 := c.step_position(WorldRules.get_zone_config(3)["trigger_center"] as Vector2, 90.0)
	_check(int(at_m3["activated_mission"]) == 3 and c.mode == CampaignRules.MODE_ACTIVE, "entering M3 perimeter activates Mission 3")

	var done3 := c.complete_active_mission()
	_check(int(done3["next_mission_no"]) == 4 and not bool(done3["freeroam"]) and c.mode == CampaignRules.MODE_TRANSIT, "M3 completion transitions to transit M4")
	_check(not c.has_armor_upgrade() and is_equal_approx(c.get_max_hp(), 100.0), "buggy armor is locked before M4 completion")

	var at_m4 := c.step_position(WorldRules.get_zone_config(4)["trigger_center"] as Vector2, 100.0)
	_check(int(at_m4["activated_mission"]) == 4 and c.mode == CampaignRules.MODE_ACTIVE, "entering M4 canyon activates Mission 4")

	var done4 := c.complete_active_mission()
	_check(int(done4["next_mission_no"]) == 5 and not bool(done4["freeroam"]) and c.mode == CampaignRules.MODE_TRANSIT, "M4 completion transitions to transit M5")
	_check(c.has_armor_upgrade() and is_equal_approx(c.get_max_hp(), 150.0) and c.get_damage_multiplier() < 0.7, "M4 completion unlocks Buggy Armor (+50 HP & damage reduction)")
	_check(not c.has_geotec_upgrade(), "GeoTek upgrade locked before M5 completion")

	var at_m5 := c.step_position(WorldRules.get_zone_config(5)["trigger_center"] as Vector2, 150.0, 150.0)
	_check(int(at_m5["activated_mission"]) == 5 and c.mode == CampaignRules.MODE_ACTIVE, "entering M5 plateau activates Mission 5")

	var done5 := c.complete_active_mission()
	_check(int(done5["next_mission_no"]) == 6 and not bool(done5["freeroam"]) and c.mode == CampaignRules.MODE_TRANSIT, "M5 completion transitions to transit M6")
	_check(c.has_geotec_upgrade(), "M5 completion unlocks GeoTek trophy upgrade")

	var at_m6 := c.step_position(WorldRules.get_zone_config(6)["trigger_center"] as Vector2, 150.0, 150.0)
	_check(int(at_m6["activated_mission"]) == 6 and c.mode == CampaignRules.MODE_ACTIVE, "entering M6 quarry activates final Mission 6")

	var done6 := c.complete_active_mission()
	_check(bool(done6["cleanup"]) and not bool(done6["freeroam"]) and c.mode == CampaignRules.MODE_CLEANUP, "M6 completion enters finite 3-straggler cleanup")
	_check(c.cleanup_remaining == CampaignRules.CLEANUP_TOTAL and not c.campaign_won, "cleanup tracks 3 remaining stragglers before victory")

	var step_mid := c.update_cleanup_count(1)
	_check(not bool(step_mid["just_won"]) and c.mode == CampaignRules.MODE_CLEANUP and c.cleanup_remaining == 1, "partial cleanup updates count without premature win")

	var cp_clean := c.restart_checkpoint()
	_check(bool(cp_clean.get("cleanup", false)) and c.mode == CampaignRules.MODE_CLEANUP, "retry during cleanup stays in cleanup instead of resetting M6")

	var step_win := c.update_cleanup_count(0)
	_check(not bool(step_win["just_won"]) and bool(step_win["epilogue"]) and c.mode == CampaignRules.MODE_EPILOGUE, "killing last straggler moves campaign into HQ epilogue report")
	_check(not c.campaign_won, "campaign awaits HQ report before victory")

	var cp_epi := c.restart_checkpoint()
	_check(bool(cp_epi.get("epilogue", false)) and c.mode == CampaignRules.MODE_EPILOGUE, "retry during epilogue keeps player in Perfection report stage")

	var rep_done := c.complete_epilogue_report()
	_check(bool(rep_done["just_won"]) and c.mode == CampaignRules.MODE_FREEROAM and c.campaign_won, "submitting epilogue dossiers at PSS HQ completes campaign 100% into freeroam")
	var wp_peace := c.get_transit_waypoint(Vector2.ZERO, Vector2(0.0, -1.0))
	_check(not bool(wp_peace["active"]), "peaceful post-victory freeroam has zero new threat waypoints")


func _test_out_of_order_zone_is_ignored() -> void:
	var c := CampaignRules.new()
	c.start_campaign()
	# Drive straight to M3 Station and M2 Cave before doing M1.
	var s3 := c.step_position(WorldRules.get_zone_config(3)["trigger_center"] as Vector2, 100.0)
	var s2 := c.step_position(WorldRules.get_zone_config(2)["trigger_center"] as Vector2, 100.0)
	_check(int(s3["activated_mission"]) == 0 and int(s2["activated_mission"]) == 0, "future zones stay silent out of campaign order")
	_check(c.mode == CampaignRules.MODE_TRANSIT and c.target_mission_no == 1, "target mission stays Mission 1")


func _test_garage_repair_and_checkpoint_restart() -> void:
	var c := CampaignRules.new()
	c.start_campaign()
	c.step_position(WorldRules.get_zone_config(1)["trigger_center"] as Vector2, 100.0)
	c.complete_active_mission()

	# Damaged buggy visits PSS garage apron during transit -> repairs once.
	var repair := c.step_position(WorldRules.GARAGE_REPAIR_XZ, 60.0)
	_check(bool(repair["garage_repaired"]), "PSS garage pad repairs damaged buggy during transit")
	var repeat := c.step_position(WorldRules.GARAGE_REPAIR_XZ, 60.0)
	_check(not bool(repeat["garage_repaired"]), "garage repair does not trigger twice for same mission leg")

	# Advance to M3, then restart checkpoint -> returns to M3 entry, NOT M1!
	c.step_position(WorldRules.get_zone_config(2)["trigger_center"] as Vector2, 100.0)
	c.complete_active_mission()
	c.step_position(WorldRules.get_zone_config(3)["trigger_center"] as Vector2, 100.0)
	var cp := c.restart_checkpoint()
	_check(int(cp["mission_no"]) == 3, "checkpoint restart stays in active Mission 3")
	_check((cp["spawn_pos"] as Vector2).is_equal_approx(WorldRules.get_zone_config(3)["checkpoint_xz"] as Vector2), "checkpoint spawns at M3 entry, not M1")


func _test_debug_launch_keeps_teleport_and_history() -> void:
	var c := CampaignRules.new()
	var dbg := c.start_debug_mission(4)
	_check(bool(dbg["teleport"]) and c.mode == CampaignRules.MODE_ACTIVE, "debug menu launch keeps intentional teleport")
	_check(c.target_mission_no == 4 and bool(c.completed_zones.get(1, false)) and bool(c.completed_zones.get(2, false)) and bool(c.completed_zones.get(3, false)), "debug M4 marks M1-M3 complete for world consistency")
	_check(not c.has_armor_upgrade(), "debug M4 starts without M4 armor reward until finished")


func _test_contract_lifecycle_transit_active_return_report() -> void:
	var c := CampaignRules.new()
	var start_seed := c.board_seed
	var board := c.get_contract_board()
	_check(board.size() == 3, "campaign board generates 3 contracts")
	var picked := board[1]
	var reward := int(picked["reward"])
	var center := picked["center_xz"] as Vector2

	var sc := c.start_contract(picked)
	_check(c.mode == CampaignRules.MODE_CONTRACT_TRANSIT and c.is_contract_mode(), "start_contract enters contract transit mode")
	_check((sc["spawn_pos"] as Vector2).is_equal_approx(WorldRules.GARAGE_REPAIR_XZ), "contract departure spawns at PSS Garage")

	var wp_out := c.get_transit_waypoint(WorldRules.GARAGE_REPAIR_XZ, Vector2(0.0, -1.0))
	_check(bool(wp_out["active"]) and (wp_out["world_xz"] as Vector2).is_equal_approx(center), "transit waypoint points to contract zone center")

	var s_enter := c.step_position(center, 100.0)
	_check(bool(s_enter["activated_contract"]) and c.mode == CampaignRules.MODE_CONTRACT_ACTIVE, "entering contract zone activates encounter")

	var obj_done := c.complete_contract_objective()
	_check(int(obj_done["reward"]) == reward and c.mode == CampaignRules.MODE_CONTRACT_RETURN, "completing contract transitions to garage return")
	var wp_back := c.get_transit_waypoint(center, Vector2(0.0, 1.0))
	_check(bool(wp_back["active"]) and (wp_back["world_xz"] as Vector2).is_equal_approx(WorldRules.GARAGE_REPAIR_XZ), "return waypoint guides back to PSS Garage")

	var s_rep := c.step_position(WorldRules.GARAGE_REPAIR_XZ, 75.0, 100.0)
	var rep := s_rep["reported_contract"] as Dictionary
	_check(int(rep.get("reward", 0)) == reward and c.credits == reward, "reporting at PSS Garage credits exact contract reward")
	_check(c.contracts_completed == 1 and c.board_seed == start_seed + 1, "report advances board seed and completed counter")
	_check(c.mode == CampaignRules.MODE_FREEROAM and c.active_contract.is_empty(), "reporting cleanly returns player to garage freeroam")


func _test_cargo_delivery_death_loss_and_earl_shop() -> void:
	var c := CampaignRules.new()
	c.start_campaign()
	for _i in range(4):
		c.collect_cargo_item(CargoRules.make_loot(CargoRules.LOOT_CLUTCH_EGG, Vector2(950.0, 200.0)))
	var fx_over := CargoRules.hold_effects(c.cargo_hold, c.earl_upgrades)
	_check(bool(fx_over["overloaded"]), "collecting 4 clutch eggs overloads base 120 kg hold")
	_check(float(fx_over["speed_mult"]) < 0.75 and float(fx_over["noise_mult"]) > 1.4, "overload reduces speed and increases noise")

	var at_pad := c.step_position(WorldRules.GARAGE_REPAIR_XZ, 100.0)
	var sold := at_pad.get("cargo_delivered", {}) as Dictionary
	_check(int(sold.get("earned", 0)) > 0 and c.credits == int(sold.get("earned", 0)), "entering garage pad auto-delivers cargo into credits")
	_check(float(c.cargo_hold["weight_kg"]) == 0.0, "delivered cargo clears buggy hold")

	var buy_rack := c.buy_earl_upgrade("chassis_rack")
	_check(bool(buy_rack["bought"]) and is_equal_approx(float(buy_rack["capacity_kg"]), 160.0), "buying chassis rack expands hold to 160 kg")

	c.collect_cargo_item(CargoRules.make_loot(CargoRules.LOOT_NEST_ORGAN, Vector2(-900.0, -400.0)))
	var loss := c.lose_cargo_on_death()
	_check(int(loss["lost_value"]) > 0 and float(c.cargo_hold["weight_kg"]) == 0.0, "solo death wipes undelivered cargo")
