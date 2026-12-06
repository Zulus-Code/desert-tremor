extends SceneTree
## Headless unit tests for StoryRules (M1-M2 mini-stages, anti-carryover & nav).

var _failed := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failed += 1
		push_error("FAIL: %s" % msg)


func _initialize() -> void:
	_test_stage_availability()
	_test_m1_full_progression()
	_test_m1_dialog_timeout_and_reset()
	_test_m2_full_progression()
	_test_m3_full_progression()
	_test_m4_full_progression()

	if _failed > 0:
		push_error("test_story_rules: %d failure(s)" % _failed)
		quit(1)
		return
	print("PASS: test_story_rules (all checks passed)")
	quit(0)


func _test_stage_availability() -> void:
	_check(StoryRules.has_story_stages(1), "M1 uses StoryRules stages")
	_check(StoryRules.has_story_stages(2), "M2 uses StoryRules stages")
	_check(StoryRules.has_story_stages(3), "M3 uses StoryRules stages")
	_check(StoryRules.has_story_stages(4), "M4 uses StoryRules stages")
	for mno: int in [0, 5, 6]:
		_check(not StoryRules.has_story_stages(mno), "M%d does not use StoryRules" % mno)
		_check(StoryRules.get_mission_stages(mno).is_empty(), "M%d stages empty" % mno)
	_check(StoryRules.get_mission_stages(1).size() == 6, "M1 has 6 active stages")
	_check(StoryRules.get_mission_stages(2).size() == 4, "M2 has 4 active stages")
	_check(StoryRules.get_mission_stages(3).size() == 4, "M3 has 4 active stages")
	_check(StoryRules.get_mission_stages(4).size() == 4, "M4 has 4 active stages")


func _test_m1_full_progression() -> void:
	var st := StoryRules.make_state(1)
	_check(String(StoryRules.current_stage(st).get("id", "")) == "m1_meet_val", "M1 starts at m1_meet_val")

	var nav0 := StoryRules.get_nav_marker(st, {})
	_check(nav0.get("world_xz", Vector2.ZERO) == WorldRules.M1_VAL_INSPECT_XZ, "M1 step 1 marker points to Val")

	# Far from Val: stays in m1_meet_val
	var res := StoryRules.step_stage(st, {"buggy_xz": WorldRules.M1_VAL_INSPECT_XZ + Vector2(20.0, 0.0)}, 0.1)
	_check(String(res.get("stage_id", "")) == "m1_meet_val", "far from Val stays at step 1")
	_check(int(res.get("step_num", 0)) == 1 and int(res.get("steps_total", 0)) == 6, "step counter 1/6")

	# Approach Val -> enters m1_probe_scan1
	res = StoryRules.step_stage(st, {"buggy_xz": WorldRules.M1_VAL_INSPECT_XZ + Vector2(2.0, 0.0)}, 0.1)
	_check(String(res.get("completed_stage_id", "")) == "m1_meet_val", "Val approach completed")
	_check(String(res.get("entered_stage_id", "")) == "m1_probe_scan1", "entered m1_probe_scan1")
	_check(String(res.get("entered_beat", "")) == "m1_val_briefing", "m1_val_briefing queued")
	_check(int(res.get("step_num", 0)) == 2, "step counter advances to 2")

	var nav1 := StoryRules.get_nav_marker(st, {})
	_check(nav1.get("world_xz", Vector2.ZERO) == WorldRules.M1_PROBE_XZ, "scan1 marker points to GeoTecProbe")

	# Inspect cancel guards: too fast resets hold_t
	res = StoryRules.step_stage(st, {"buggy_xz": WorldRules.M1_PROBE_XZ, "speed": 0.0, "use_held": true}, 0.8)
	_check(String(res.get("prompt_code", "")) == StoryRules.PROMPT_INSPECTING, "scan1 shows inspecting")
	_check(float(res.get("progress", 0.0)) > 0.5, "scan1 progress > 0.5 while held")

	res = StoryRules.step_stage(st, {"buggy_xz": WorldRules.M1_PROBE_XZ, "speed": 4.2, "use_held": true}, 0.2)
	_check(String(res.get("prompt_code", "")) == StoryRules.PROMPT_STOP_TO_INSPECT, "speed > SAFE_SPEED prompts stop")
	_check(is_zero_approx(float(res.get("progress", 1.0))), "moving cancels hold progress")

	# Idle prompt when stationary without E
	res = StoryRules.step_stage(st, {"buggy_xz": WorldRules.M1_PROBE_XZ, "speed": 0.0, "use_held": false}, 0.1)
	_check(String(res.get("prompt_code", "")) == "inspect_probe", "idle prompt is inspect_probe")

	# Complete first scan while holding [E]
	res = StoryRules.step_stage(st, {"buggy_xz": WorldRules.M1_PROBE_XZ, "speed": 0.0, "use_held": true}, 1.4)
	_check(String(res.get("completed_stage_id", "")) == "m1_probe_scan1", "scan1 completed")
	_check(String(res.get("entered_stage_id", "")) == "m1_probe_scan2", "entered scan2")
	_check(String(res.get("entered_beat", "")) == "m1_probe_bones", "scan2 queues m1_probe_bones")

	# Anti-carryover guard: continuing to hold E must not progress scan2 until released
	res = StoryRules.step_stage(st, {"buggy_xz": WorldRules.M1_PROBE_XZ, "speed": 0.0, "use_held": true}, 2.0)
	_check(String(res.get("stage_id", "")) == "m1_probe_scan2", "carryover E cannot complete scan2")
	_check(String(res.get("prompt_code", "")) == StoryRules.PROMPT_RELEASE_USE, "prompts release E")
	_check(is_zero_approx(float(res.get("progress", 1.0))), "carryover hold progress stays 0")

	# Release E, then hold E to complete scan2 -> activates probe & starts m1_combat
	StoryRules.step_stage(st, {"buggy_xz": WorldRules.M1_PROBE_XZ, "speed": 0.0, "use_held": false}, 0.05)
	res = StoryRules.step_stage(st, {"buggy_xz": WorldRules.M1_PROBE_XZ, "speed": 0.0, "use_held": true}, 1.5)
	_check(String(res.get("completed_stage_id", "")) == "m1_probe_scan2", "scan2 completed")
	_check(String(res.get("entered_stage_id", "")) == "m1_combat", "entered m1_combat")
	_check(String(res.get("entered_beat", "")) == "m1_probe_activated", "m1_probe_activated queued")

	# Combat tracks nearest worm and stays blocked while worms_alive > 0
	var worm_xz := WorldRules.M1_FUNNEL_XZ + Vector2(18.0, -12.0)
	res = StoryRules.step_stage(st, {"buggy_xz": WorldRules.M1_FUNNEL_XZ, "worms_alive": 3}, 0.5)
	_check(String(res.get("stage_id", "")) == "m1_combat", "combat stays active with 3 worms")
	var nav_combat := StoryRules.get_nav_marker(st, {"has_nearest_worm": true, "nearest_worm_xz": worm_xz})
	_check(nav_combat.get("world_xz", Vector2.ZERO) == worm_xz, "combat marker tracks nearest worm")

	# Killing all worms advances to m1_return_val
	res = StoryRules.step_stage(st, {"buggy_xz": WorldRules.M1_FUNNEL_XZ, "worms_alive": 0}, 0.1)
	_check(String(res.get("completed_stage_id", "")) == "m1_combat", "combat finishes when worms_alive == 0")
	_check(String(res.get("entered_stage_id", "")) == "m1_return_val", "entered m1_return_val")
	_check(String(res.get("entered_beat", "")) == "m1_worms_cleared", "m1_worms_cleared queued")

	# Return to Val enters team debrief radio stage
	res = StoryRules.step_stage(st, {"buggy_xz": WorldRules.M1_VAL_INSPECT_XZ}, 0.1)
	_check(String(res.get("completed_stage_id", "")) == "m1_return_val", "return_val completed")
	_check(String(res.get("entered_stage_id", "")) == "m1_team_report", "entered m1_team_report")
	_check(String(res.get("entered_beat", "")) == "m1_report_val", "m1_report_val queued")

	# Wait while radio busy, finish once radio ends
	res = StoryRules.step_stage(st, {"buggy_xz": WorldRules.M1_VAL_INSPECT_XZ, "radio_busy": true}, 1.0)
	_check(not bool(res.get("mission_done", true)), "team debrief waits while radio plays")
	res = StoryRules.step_stage(st, {"buggy_xz": WorldRules.M1_VAL_INSPECT_XZ, "radio_busy": false}, 0.1)
	_check(bool(res.get("mission_done", false)), "team debrief completes M1 when radio finishes")
	_check(StoryRules.current_stage(st).is_empty(), "current_stage empty after M1 completion")


func _test_m1_dialog_timeout_and_reset() -> void:
	var st := StoryRules.make_state(1)
	st["index"] = 5
	var res := StoryRules.step_stage(st, {"radio_busy": true}, StoryRules.DIALOG_MAX_WAIT_SEC + 0.5)
	_check(bool(res.get("mission_done", false)), "stuck radio still times out safely to complete M1")

	var fresh := StoryRules.make_state(1)
	_check(int(fresh.get("index", -1)) == 0, "make_state resets index to 0")
	_check(not bool(fresh.get("wait_release", true)), "make_state resets wait_release")
	_check(not bool(fresh.get("done", true)), "make_state resets done flag")


func _test_m2_full_progression() -> void:
	var st := StoryRules.make_state(2)
	var relay_xz := WorldRules.m2_relay_xz()
	_check(String(StoryRules.current_stage(st).get("id", "")) == "m2_inspect_relay", "M2 starts at relay inspect")
	var nav0 := StoryRules.get_nav_marker(st, {})
	_check(nav0.get("world_xz", Vector2.ZERO) == relay_xz, "M2 step 1 marker points to GeoTecRelay")

	# Inspect relay -> wakes 3 guards
	var res := StoryRules.step_stage(st, {"buggy_xz": relay_xz, "speed": 0.0, "use_held": true}, 1.4)
	_check(String(res.get("completed_stage_id", "")) == "m2_inspect_relay", "relay inspect completed")
	_check(String(res.get("entered_stage_id", "")) == "m2_clear_guards", "entered m2_clear_guards")
	_check(String(res.get("entered_beat", "")) == "m2_relay_alarm", "alarm beat queued")

	# Guards defeated -> unlocks bomb stage
	res = StoryRules.step_stage(st, {"buggy_xz": WorldRules.ZONE_CANYON_EAST_XZ, "worms_alive": 0}, 0.1)
	_check(String(res.get("completed_stage_id", "")) == "m2_clear_guards", "guards defeated")
	_check(String(res.get("entered_stage_id", "")) == "m2_plant_bomb", "entered m2_plant_bomb")
	_check(String(res.get("entered_beat", "")) == "m2_guards_down", "bomb unlock beat queued")

	# Armed bomb overrides nav marker to escape M2_APPROACH_XZ
	var nav_armed := StoryRules.get_nav_marker(st, {"bomb_state": BombRules.STATE_ARMED})
	_check(String(nav_armed.get("kind", "")) == "urgent", "armed bomb marker kind is urgent")
	_check(nav_armed.get("world_xz", Vector2.ZERO) == WorldRules.M2_APPROACH_XZ, "armed bomb escapes toward canyon entrance")

	# Bomb explosion transitions to final post-blast relay scan instead of instant completion
	res = StoryRules.step_stage(st, {"buggy_xz": WorldRules.M2_APPROACH_XZ, "bomb_exploded": true}, 0.1)
	_check(String(res.get("completed_stage_id", "")) == "m2_plant_bomb", "bomb stage completed")
	_check(String(res.get("entered_stage_id", "")) == "m2_post_scan", "entered m2_post_scan")
	_check(String(res.get("entered_beat", "")) == "m2_after_blast", "m2_after_blast queued")
	_check(not bool(res.get("mission_done", true)), "M2 not done before post-scan")

	# Scan surviving relay -> M2 complete
	res = StoryRules.step_stage(st, {"buggy_xz": relay_xz, "speed": 0.0, "use_held": true}, 1.4)
	_check(String(res.get("completed_stage_id", "")) == "m2_post_scan", "post scan completed")
	_check(bool(res.get("mission_done", false)), "M2 done after post scan")


func _test_m3_full_progression() -> void:
	var st := StoryRules.make_state(3)
	var term_xz := WorldRules.m3_terminal_xz()
	_check(String(StoryRules.current_stage(st).get("id", "")) == "m3_activate_terminal", "M3 starts at terminal activation")
	_check(StoryRules.get_nav_marker(st, {}).get("world_xz", Vector2.ZERO) == term_xz, "M3 step 1 marker points to PssLogTerminal")

	# Hold E at terminal -> activates counter-jammer & wave defense
	var res := StoryRules.step_stage(st, {"buggy_xz": term_xz, "speed": 0.0, "use_held": true}, 1.4)
	_check(String(res.get("completed_stage_id", "")) == "m3_activate_terminal", "M3 terminal start completed")
	_check(String(res.get("entered_stage_id", "")) == "m3_defend_waves", "entered m3_defend_waves")
	_check(String(res.get("entered_beat", "")) == "m3_start", "m3_start beat queued")

	# Defense waves stay open even if worms_alive == 0 between waves until defense_done is true
	res = StoryRules.step_stage(st, {"buggy_xz": term_xz, "worms_alive": 0, "defense_done": false}, 0.2)
	_check(String(res.get("stage_id", "")) == "m3_defend_waves", "defense stage does not exit early between waves")
	var nav_outside := StoryRules.get_nav_marker(st, {"outside_leash": true, "station_door_xz": WorldRules.ZONE_SALT_FLATS_XZ})
	_check(String(nav_outside.get("kind", "")) == "urgent", "outside leash shows urgent return marker on M3")

	# Waves finished -> unlocks final terminal log pickup
	res = StoryRules.step_stage(st, {"buggy_xz": term_xz, "worms_alive": 0, "defense_done": true}, 0.1)
	_check(String(res.get("completed_stage_id", "")) == "m3_defend_waves", "defense completed")
	_check(String(res.get("entered_stage_id", "")) == "m3_collect_logs", "entered m3_collect_logs")
	_check(String(res.get("entered_beat", "")) == "m3_waves_cleared", "m3_waves_cleared queued")

	# Collect logs -> team debrief
	res = StoryRules.step_stage(st, {"buggy_xz": term_xz, "speed": 0.0, "use_held": true}, 1.4)
	_check(String(res.get("completed_stage_id", "")) == "m3_collect_logs", "logs collected")
	_check(String(res.get("entered_stage_id", "")) == "m3_debrief", "entered m3_debrief")
	_check(String(res.get("entered_beat", "")) == "m3_debrief", "m3_debrief queued")
	_check(not bool(res.get("mission_done", true)), "M3 waits on radio debrief")

	res = StoryRules.step_stage(st, {"radio_busy": false}, 0.4)
	_check(bool(res.get("mission_done", false)), "M3 finishes after radio debrief")

	var reset_st := StoryRules.make_state(3)
	_check(int(reset_st.get("index", -1)) == 0, "M3 make_state resets to step 0")


func _test_m4_full_progression() -> void:
	var st := StoryRules.make_state(4)
	_check(String(StoryRules.current_stage(st).get("id", "")) == "m4_inspect_recon", "M4 starts at m4_inspect_recon")
	_check(StoryRules.get_nav_marker(st, {}).get("world_xz", Vector2.ZERO) == WorldRules.M4_RECON_XZ, "M4 step 1 points to M4_RECON_XZ")

	# Inspect field recon station -> unlocks twin bombs + acid spitters
	var res := StoryRules.step_stage(st, {"buggy_xz": WorldRules.M4_RECON_XZ, "speed": 0.0, "use_held": true}, 1.4)
	_check(String(res.get("completed_stage_id", "")) == "m4_inspect_recon", "M4 recon completed")
	_check(String(res.get("entered_stage_id", "")) == "m4_bombs_assault", "entered m4_bombs_assault")
	_check(String(res.get("entered_beat", "")) == "m4_recon_done", "m4_recon_done queued")

	# Armed twin bombs escape points toward M4_ESCAPE_XZ
	var nav_armed := StoryRules.get_nav_marker(st, {"bomb_state": BombRules.STATE_ARMED})
	_check(String(nav_armed.get("kind", "")) == "urgent", "M4 armed bombs marker is urgent")
	_check(nav_armed.get("world_xz", Vector2.ZERO) == WorldRules.M4_ESCAPE_XZ, "M4 armed bombs escape to M4_ESCAPE_XZ")

	# Twin bomb explosion advances to breach inspection instead of instant mission completion
	res = StoryRules.step_stage(st, {"buggy_xz": WorldRules.M4_ESCAPE_XZ, "bomb_exploded": true}, 0.1)
	_check(String(res.get("completed_stage_id", "")) == "m4_bombs_assault", "M4 twin bombs exploded")
	_check(String(res.get("entered_stage_id", "")) == "m4_inspect_breach", "entered m4_inspect_breach")
	_check(String(res.get("entered_beat", "")) == "m4_breach_clear", "m4_breach_clear queued")
	_check(not bool(res.get("mission_done", true)), "M4 stays open for north breach inspect")

	# Inspect breach -> intercept dialog
	res = StoryRules.step_stage(st, {"buggy_xz": WorldRules.M4_BREACH_XZ, "speed": 0.0, "use_held": true}, 1.1)
	_check(String(res.get("completed_stage_id", "")) == "m4_inspect_breach", "M4 breach inspect completed")
	_check(String(res.get("entered_stage_id", "")) == "m4_intercept", "entered m4_intercept")
	_check(String(res.get("entered_beat", "")) == "m4_victory", "m4_victory queued")

	res = StoryRules.step_stage(st, {"radio_busy": true}, 0.2)
	_check(not bool(res.get("mission_done", true)), "M4 intercept waits while radio busy")
	res = StoryRules.step_stage(st, {"radio_busy": false}, 0.2)
	_check(bool(res.get("mission_done", false)), "M4 completes after GeoTec intercept dialog")

	var reset_st := StoryRules.make_state(4)
	_check(int(reset_st.get("index", -1)) == 0, "M4 make_state resets to step 0")
