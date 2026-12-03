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
	var at_m1 := c.step_position(Vector2(0.0, -20.0), 100.0)
	_check(int(at_m1["activated_mission"]) == 1 and c.mode == CampaignRules.MODE_ACTIVE, "entering M1 trigger activates Mission 1")

	# Completing M1 transitions smoothly into transit toward M2 (no teleport).
	var done1 := c.complete_active_mission()
	_check(int(done1["next_mission_no"]) == 2 and not bool(done1["freeroam"]), "M1 completion transitions to transit M2")
	_check(c.mode == CampaignRules.MODE_TRANSIT and bool(c.completed_zones.get(1, false)), "M1 marked completed")

	var wp2 := c.get_transit_waypoint(Vector2(0.0, -26.0), Vector2(0.0, -1.0))
	_check(bool(wp2["active"]) and int(wp2["mission_no"]) == 2, "transit waypoint targets Mission 2")

	# Entering M2 canyon activates Mission 2.
	var at_m2 := c.step_position(Vector2(58.0, -12.0), 80.0)
	_check(int(at_m2["activated_mission"]) == 2 and c.mode == CampaignRules.MODE_ACTIVE, "entering M2 approach activates Mission 2")

	var done2 := c.complete_active_mission()
	_check(int(done2["next_mission_no"]) == 3 and c.mode == CampaignRules.MODE_TRANSIT, "M2 completion transitions to transit M3")

	var at_m3 := c.step_position(Vector2(18.0, 28.0), 90.0)
	_check(int(at_m3["activated_mission"]) == 3 and c.mode == CampaignRules.MODE_ACTIVE, "entering M3 perimeter activates Mission 3")

	var done3 := c.complete_active_mission()
	_check(int(done3["next_mission_no"]) == 4 and not bool(done3["freeroam"]) and c.mode == CampaignRules.MODE_TRANSIT, "M3 completion transitions to transit M4")
	_check(not c.has_armor_upgrade() and is_equal_approx(c.get_max_hp(), 100.0), "buggy armor is locked before M4 completion")

	var at_m4 := c.step_position(Vector2(-32.0, 62.0), 100.0)
	_check(int(at_m4["activated_mission"]) == 4 and c.mode == CampaignRules.MODE_ACTIVE, "entering M4 canyon activates Mission 4")

	var done4 := c.complete_active_mission()
	_check(int(done4["next_mission_no"]) == 5 and not bool(done4["freeroam"]) and c.mode == CampaignRules.MODE_TRANSIT, "M4 completion transitions to transit M5")
	_check(c.has_armor_upgrade() and is_equal_approx(c.get_max_hp(), 150.0) and c.get_damage_multiplier() < 0.7, "M4 completion unlocks Buggy Armor (+50 HP & damage reduction)")
	_check(not c.has_geotec_upgrade(), "GeoTek upgrade locked before M5 completion")

	var at_m5 := c.step_position(Vector2(-46.0, -10.0), 150.0, 150.0)
	_check(int(at_m5["activated_mission"]) == 5 and c.mode == CampaignRules.MODE_ACTIVE, "entering M5 plateau activates Mission 5")

	var done5 := c.complete_active_mission()
	_check(bool(done5["freeroam"]) and c.mode == CampaignRules.MODE_FREEROAM, "M5 completion enters freeroam across the scarred valley")
	_check(c.has_geotec_upgrade(), "M5 completion unlocks GeoTek trophy upgrade")
	var wp6 := c.get_transit_waypoint(Vector2(-48.0, -42.0), Vector2(-1.0, 0.0))
	_check(bool(wp6["active"]) and int(wp6["mission_no"]) == 6 and String(wp6["kind"]) == "sector_teaser", "freeroam points toward future M6 Western Quarry boss")


func _test_out_of_order_zone_is_ignored() -> void:
	var c := CampaignRules.new()
	c.start_campaign()
	# Drive straight to M3 Station and M2 Cave before doing M1.
	var s3 := c.step_position(Vector2(18.0, 92.0), 100.0)
	var s2 := c.step_position(Vector2(98.0, -52.0), 100.0)
	_check(int(s3["activated_mission"]) == 0 and int(s2["activated_mission"]) == 0, "future zones stay silent out of campaign order")
	_check(c.mode == CampaignRules.MODE_TRANSIT and c.target_mission_no == 1, "target mission stays Mission 1")


func _test_garage_repair_and_checkpoint_restart() -> void:
	var c := CampaignRules.new()
	c.start_campaign()
	c.step_position(Vector2(0.0, -24.0), 100.0)
	c.complete_active_mission()

	# Damaged buggy visits PSS garage apron during transit -> repairs once.
	var repair := c.step_position(WorldRules.GARAGE_REPAIR_XZ, 60.0)
	_check(bool(repair["garage_repaired"]), "PSS garage pad repairs damaged buggy during transit")
	var repeat := c.step_position(WorldRules.GARAGE_REPAIR_XZ, 60.0)
	_check(not bool(repeat["garage_repaired"]), "garage repair does not trigger twice for same mission leg")

	# Advance to M3, then restart checkpoint -> returns to M3 entry, NOT M1!
	c.step_position(Vector2(58.0, -12.0), 100.0)
	c.complete_active_mission()
	c.step_position(Vector2(18.0, 28.0), 100.0)
	var cp := c.restart_checkpoint()
	_check(int(cp["mission_no"]) == 3, "checkpoint restart stays in active Mission 3")
	_check((cp["spawn_pos"] as Vector2).is_equal_approx(Vector2(18.0, 28.0)), "checkpoint spawns at M3 entry, not M1")


func _test_debug_launch_keeps_teleport_and_history() -> void:
	var c := CampaignRules.new()
	var dbg := c.start_debug_mission(4)
	_check(bool(dbg["teleport"]) and c.mode == CampaignRules.MODE_ACTIVE, "debug menu launch keeps intentional teleport")
	_check(c.target_mission_no == 4 and bool(c.completed_zones.get(1, false)) and bool(c.completed_zones.get(2, false)) and bool(c.completed_zones.get(3, false)), "debug M4 marks M1-M3 complete for world consistency")
	_check(not c.has_armor_upgrade(), "debug M4 starts without M4 armor reward until finished")
