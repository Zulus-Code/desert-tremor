extends SceneTree

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)


func _init() -> void:
	_test_initial_menu_state()
	_test_start_from_beginning_resets_upgrades()
	_test_test_mission_selection_any_mission()
	_test_cyclic_navigation_and_toggle_guards()
	_test_campaign_progression_preserves_upgrades()
	_test_victory_screen_and_peaceful_resume()
	_test_net_hunt_entries()
	if _fails == 0:
		print("ALL MENU RULE TESTS PASSED")
	quit(1 if _fails > 0 else 0)


func _test_initial_menu_state() -> void:
	var menu := MenuRules.new()
	_check(menu.is_open, "menu starts open at launch")
	_check(not menu.has_active_mission, "no active mission on fresh boot")
	var entries := menu.build_entries()
	_check(entries.size() == 9, "fresh menu lists Start New + 6 test missions + 2 network entries (got %d)" % entries.size())
	_check(String(entries[0]["kind"]) == "start_new", "first option is start from Mission 1")
	_check(int(entries[0]["mission_no"]) == 1, "start_new targets Mission 1")
	_check(String(entries[1]["id"]) == "test_1" and int(entries[1]["mission_no"]) == 1, "includes Mission 1 test entry")
	_check(String(entries[2]["id"]) == "test_2" and int(entries[2]["mission_no"]) == 2, "includes Mission 2 test entry")
	_check(String(entries[3]["id"]) == "test_3" and int(entries[3]["mission_no"]) == 3, "includes Mission 3 test entry")
	_check(String(entries[4]["id"]) == "test_4" and int(entries[4]["mission_no"]) == 4, "includes Mission 4 test entry")
	_check(String(entries[5]["id"]) == "test_5" and int(entries[5]["mission_no"]) == 5, "includes Mission 5 test entry")
	_check(String(entries[6]["id"]) == "test_6" and int(entries[6]["mission_no"]) == 6, "includes Mission 6 test entry")
	_check(String(entries[7]["kind"]) == "net_host", "network host entry follows the mission list")
	_check(String(entries[8]["kind"]) == "net_join", "network join entry is last")
	_check(MenuRules.get_missions().size() == MenuRules.MISSION_COUNT, "mission catalog matches count")


func _test_start_from_beginning_resets_upgrades() -> void:
	var menu := MenuRules.new()
	var res := menu.activate_selected()
	_check(String(res["action"]) == "start_mission", "activating start_new launches mission")
	_check(String(res["mode"]) == "campaign", "start_new launches in seamless campaign mode")
	_check(int(res["mission_no"]) == 1, "playing from beginning starts Mission 1")
	_check(bool(res["reset_upgrades"]), "playing from beginning resets upgrades")
	_check(not menu.is_open and menu.has_active_mission, "menu closes and tracks active mission")
	_check(menu.active_mission_no == 1, "active mission recorded as 1")


func _test_test_mission_selection_any_mission() -> void:
	var menu := MenuRules.new()
	for target in [1, 2, 3, 4, 5, 6]:
		menu.open_menu()
		var entries := menu.build_entries()
		var test_idx := -1
		for i in range(entries.size()):
			var entry := entries[i]
			if String(entry["kind"]) == "test" and int(entry["mission_no"]) == target:
				test_idx = i
				break
		_check(test_idx >= 0, "found test menu item for mission %d" % target)
		var res := menu.activate_entry(test_idx)
		_check(String(res["action"]) == "start_mission", "test entry launches mission %d" % target)
		_check(String(res["mode"]) == "debug", "test entry launches in debug teleport mode")
		_check(int(res["mission_no"]) == target, "launched requested test mission %d" % target)
		_check(bool(res["reset_upgrades"]), "direct test launch resets upgrades for clean test")
		_check(menu.active_mission_no == target and not menu.is_open, "active mission %d and menu closed" % target)

	var clamped_low := menu.start_mission_direct(0, true)
	var clamped_high := menu.start_mission_direct(99, true)
	_check(int(clamped_low["mission_no"]) == 1, "mission number clamps low to 1")
	_check(int(clamped_high["mission_no"]) == 6, "mission number clamps high to 6")


func _test_cyclic_navigation_and_toggle_guards() -> void:
	var menu := MenuRules.new()
	# Cannot close menu with Esc before starting a mission.
	_check(menu.toggle_menu(), "toggle_menu keeps menu open when no mission is active")
	_check(menu.move_selection(-1) == 8, "up from top wraps to last entry")
	_check(menu.move_selection(1) == 0, "down from bottom wraps back to top")

	# Start Mission 2, reopen pause menu -> Resume appears at index 0.
	menu.start_mission_direct(2, true)
	_check(menu.toggle_menu(), "toggle_menu opens pause menu during gameplay")
	var paused_entries := menu.build_entries()
	_check(paused_entries.size() == 10, "paused menu adds Resume entry")
	_check(String(paused_entries[0]["kind"]) == "resume", "first paused entry is Resume")
	_check(menu.selected_index == 0, "reopening menu resets cursor to Resume")
	var resume_res := menu.activate_selected()
	_check(String(resume_res["action"]) == "resume", "activating index 0 resumes active mission")
	_check(not bool(resume_res["reset_upgrades"]), "resuming keeps upgrades and state")
	_check(not menu.is_open and menu.active_mission_no == 2, "resuming closes menu and stays in Mission 2")

	# Opening and toggling again closes back into Mission 2.
	_check(menu.toggle_menu(), "Esc opens menu")
	_check(not menu.toggle_menu(), "Esc closes paused menu")


func _test_campaign_progression_preserves_upgrades() -> void:
	var menu := MenuRules.new()
	menu.start_mission_direct(1, true)
	var next2 := menu.advance_mission()
	_check(String(next2["action"]) == "start_mission", "Mission 1 advances to Mission 2")
	_check(int(next2["mission_no"]) == 2, "next mission after 1 is 2")
	_check(not bool(next2["reset_upgrades"]), "advancing campaign preserves earned upgrades")

	var next3 := menu.advance_mission()
	_check(String(next3["action"]) == "start_mission" and int(next3["mission_no"]) == 3, "Mission 2 advances to Mission 3")
	_check(not bool(next3["reset_upgrades"]), "advancing to Mission 3 preserves M2 damage upgrade")

	var next4 := menu.advance_mission()
	_check(String(next4["action"]) == "start_mission" and int(next4["mission_no"]) == 4, "Mission 3 advances to Mission 4")
	_check(not bool(next4["reset_upgrades"]), "advancing to Mission 4 preserves upgrades")

	var next5 := menu.advance_mission()
	_check(String(next5["action"]) == "start_mission" and int(next5["mission_no"]) == 5, "Mission 4 advances to Mission 5")
	_check(not bool(next5["reset_upgrades"]), "advancing to Mission 5 preserves armor upgrade")

	var next6 := menu.advance_mission()
	_check(String(next6["action"]) == "start_mission" and int(next6["mission_no"]) == 6, "Mission 5 advances to Mission 6")
	_check(not bool(next6["reset_upgrades"]), "advancing to Mission 6 preserves GeoTek upgrade")

	_check(not MenuRules.has_next_mission(6) and MenuRules.next_mission_no(6) == 0, "no mission after Mission 6")
	var none_res := menu.advance_mission()
	_check(String(none_res["action"]) == "none", "advance_mission at final mission returns none")


func _test_victory_screen_and_peaceful_resume() -> void:
	var menu := MenuRules.new()
	menu.start_mission_direct(6, false, "campaign")
	menu.open_victory()
	var entries := menu.build_entries()
	_check(String(entries[0]["kind"]) == "freeroam_explore", "victory screen puts peaceful freeroam explore first")
	var explore := menu.activate_selected()
	_check(String(explore["action"]) == "explore_freeroam" and not menu.is_open, "activating explore closes victory screen cleanly")

	menu.open_menu()
	var paused := menu.build_entries()
	_check(String(paused[0]["label"]).contains("свободную езду"), "pause after victory labels resume as peaceful free drive instead of M6")


func _test_net_hunt_entries() -> void:
	var menu := MenuRules.new()
	var entries := menu.build_entries()
	var host_idx := -1
	var join_idx := -1
	for i in entries.size():
		if String(entries[i]["kind"]) == "net_host":
			host_idx = i
		elif String(entries[i]["kind"]) == "net_join":
			join_idx = i
	_check(host_idx >= 0 and join_idx >= 0, "boot menu offers host and join")
	var host_res := menu.activate_entry(host_idx)
	_check(String(host_res["action"]) == "net_host", "host entry asks main to open a session")
	_check(menu.is_open and not menu.has_active_mission, "menu waits for the session before closing")
	_check(String(menu.activate_entry(join_idx)["action"]) == "net_join", "join entry asks main to connect")

	menu.enter_net()
	_check(not menu.is_open and menu.has_active_mission and menu.net_active, "live session closes the menu")
	_check(menu.toggle_menu(), "Esc opens the menu over the shared hunt")
	var live := menu.build_entries()
	_check(live.size() == 2, "live session offers only resume and leave (got %d)" % live.size())
	_check(String(live[0]["kind"]) == "resume" and String(live[0]["label"]).contains("сетевую"), "resume returns to the hunt")
	_check(String(live[1]["kind"]) == "net_leave", "leave entry is offered")
	for e in live:
		_check(String(e["kind"]) != "test" and String(e["kind"]) != "start_new", "no campaign launches inside a session")
	_check(String(menu.activate_entry(1)["action"]) == "net_leave", "leave entry asks main to disconnect")

	menu.leave_net()
	_check(menu.is_open and not menu.has_active_mission and not menu.net_active, "leaving returns to the boot menu")
	_check(menu.build_entries().size() == 9, "boot menu is back to full size")

	menu.start_mission_direct(6, false, "campaign")
	menu.open_victory()
	for e in menu.build_entries():
		_check(not String(e["kind"]).begins_with("net_"), "victory screen stays focused on the ending")
