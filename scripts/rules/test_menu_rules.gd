extends SceneTree
## Headless unit tests for MenuRules (clean release menu, controls subpage, pause/main-menu flow, optional dev mode).

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)


func _init() -> void:
	_test_release_menu_hides_debug_missions()
	_test_start_and_pause_and_controls_flow()
	_test_dev_mode_optional_mission_launch()
	_test_cyclic_navigation_and_toggle_guards()
	_test_victory_screen_and_peaceful_resume()
	_test_campaign_progression_preserves_upgrades()
	_test_net_hunt_entries()
	_test_contract_board_navigation_preserves_indices()
	_test_title_mode_poster_and_surface_transitions()
	_test_campaign_subtitles()
	if _fails == 0:
		print("ALL MENU RULE TESTS PASSED")
	quit(1 if _fails > 0 else 0)


func _test_release_menu_hides_debug_missions() -> void:
	var menu := MenuRules.new()
	_check(menu.is_open and not menu.dev_mode, "menu starts open with dev_mode disabled by default")
	var entries := menu.build_entries()
	_check(entries.size() == 5, "clean title menu has Start Game, Controls, 2 network entries, and Quit (got %d)" % entries.size())
	_check(String(entries[0]["kind"]) == "start_new", "first title entry starts campaign")
	_check(String(entries[1]["kind"]) == "controls", "second title entry opens controls")
	_check(String(entries[2]["kind"]) == "net_host", "third title entry hosts network hunt")
	_check(String(entries[3]["kind"]) == "net_join", "fourth title entry joins network hunt")
	_check(String(entries[4]["kind"]) == "quit", "fifth title entry quits game at the bottom")
	for e in entries:
		_check(String(e["kind"]) != "test", "release menu exposes zero debug test entries")
	_check(MenuRules.get_missions().size() == MenuRules.MISSION_COUNT, "mission catalog matches count")


func _test_start_and_pause_and_controls_flow() -> void:
	var menu := MenuRules.new()
	_check(menu.toggle_menu(), "Esc keeps title menu open when no mission is active")

	# Open controls subpage and back cleanly via Esc/toggle or button.
	var open_ctrl := menu.activate_entry(1)
	_check(String(open_ctrl["action"]) == "subpage" and menu.subpage == "controls" and menu.is_open, "Controls opens subpage inside menu")
	var ctrl_entries := menu.build_entries()
	_check(ctrl_entries.size() == 1 and String(ctrl_entries[0]["kind"]) == "controls_back", "Controls subpage exposes only Back")
	_check(not menu.shows_net_fields(), "Controls subpage hides net connection fields")
	_check(menu.toggle_menu() and menu.subpage == "", "Esc inside Controls returns cleanly to menu list")
	_check(menu.shows_net_fields(), "Root menu shows net connection fields")
	menu.activate_entry(1)
	var back_btn := menu.activate_entry(0)
	_check(String(back_btn["action"]) == "subpage" and menu.subpage == "", "Back button inside Controls returns to menu list")

	# Start campaign from index 0.
	var start_res := menu.activate_selected()
	_check(String(start_res["action"]) == "start_mission" and String(start_res["mode"]) == "campaign", "Start Game launches campaign")
	_check(int(start_res["mission_no"]) == 1 and bool(start_res["reset_upgrades"]), "campaign starts clean at M1")
	_check(not menu.is_open and menu.has_active_mission, "menu closes on launch")

	# Reopen pause -> Resume, Restart Checkpoint, Start Over, Controls, Main Menu, Net Host, Net Join, Quit.
	_check(menu.toggle_menu(), "Esc opens pause menu during gameplay")
	var paused := menu.build_entries()
	_check(paused.size() == 8, "pause menu exposes 6 player entries + 2 network entries (got %d)" % paused.size())
	_check(String(paused[0]["kind"]) == "resume", "Resume is first in pause menu")
	_check(String(paused[1]["kind"]) == "restart_checkpoint", "Restart Checkpoint available during active campaign")
	_check(String(paused[4]["kind"]) == "main_menu", "Main Menu exit option available during active campaign")
	_check(String(paused[5]["kind"]) == "net_host", "Net Host available when not in network session")
	_check(String(paused[6]["kind"]) == "net_join", "Net Join available when not in network session")
	_check(String(paused[7]["kind"]) == "quit", "Quit is last in pause menu")

	var res_cp := menu.activate_entry(1)
	_check(String(res_cp["action"]) == "restart_checkpoint" and not menu.is_open, "Restart Checkpoint emits action and unpauses")

	menu.toggle_menu()
	var back_title := menu.activate_entry(4)
	_check(String(back_title["action"]) == "main_menu" and menu.is_open and not menu.has_active_mission, "Main Menu returns cleanly to title menu")
	var quit_res := menu.activate_entry(4)
	_check(String(quit_res["action"]) == "quit", "Quit emits quit action")


func _test_dev_mode_optional_mission_launch() -> void:
	var menu := MenuRules.new()
	menu.dev_mode = true
	for target in [1, 2, 3, 4, 5, 6]:
		menu.open_menu()
		var entries := menu.build_entries()
		var test_idx := -1
		for i in range(entries.size()):
			var entry := entries[i]
			if String(entry["kind"]) == "test" and int(entry["mission_no"]) == target:
				test_idx = i
				break
		_check(test_idx >= 0, "dev mode reveals test item for mission %d" % target)
		var res := menu.activate_entry(test_idx)
		_check(String(res["action"]) == "start_mission" and String(res["mode"]) == "debug", "dev test item launches debug teleport")
		_check(int(res["mission_no"]) == target, "launched requested mission %d" % target)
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
	_check(menu.move_selection(-1) == 4, "up from top wraps to last entry")
	_check(menu.move_selection(1) == 0, "down from bottom wraps back to top")

	# Start Mission 2, reopen pause menu -> Resume appears at index 0.
	menu.start_mission_direct(2, true)
	_check(menu.toggle_menu(), "toggle_menu opens pause menu during gameplay")
	var paused_entries := menu.build_entries()
	_check(paused_entries.size() == 8, "paused menu keeps Resume and network entries")
	_check(String(paused_entries[0]["kind"]) == "resume", "first paused entry is Resume")
	_check(menu.selected_index == 0, "reopening menu resets cursor to Resume")
	var resume_res := menu.activate_selected()
	_check(String(resume_res["action"]) == "resume", "activating index 0 resumes active mission")
	_check(not bool(resume_res["reset_upgrades"]), "resuming keeps upgrades and state")
	_check(not menu.is_open and menu.active_mission_no == 2, "resuming closes menu and stays in Mission 2")

	# Opening and toggling again closes back into Mission 2.
	_check(menu.toggle_menu(), "Esc opens menu")
	_check(not menu.toggle_menu(), "Esc closes paused menu")


func _test_victory_screen_and_peaceful_resume() -> void:
	var menu := MenuRules.new()
	menu.start_mission_direct(6, false, "campaign")
	menu.open_victory()
	var entries := menu.build_entries()
	_check(String(entries[0]["kind"]) == "freeroam_explore", "victory screen puts peaceful freeroam explore first")
	_check(entries.size() == 4, "victory screen offers Explore, New Campaign, Controls, Quit")
	var explore := menu.activate_selected()
	_check(String(explore["action"]) == "explore_freeroam" and not menu.is_open, "activating explore closes victory screen cleanly")

	menu.open_menu()
	var paused := menu.build_entries()
	_check(String(paused[0]["label"]).contains("свободную езду"), "pause after victory labels resume cleanly")
	var has_restart := false
	for e in paused:
		if String(e["kind"]) == "restart_checkpoint":
			has_restart = true
	_check(not has_restart, "won peaceful valley omits Restart Checkpoint entry")


func _test_campaign_progression_preserves_upgrades() -> void:
	var menu := MenuRules.new()
	menu.start_mission_direct(1, true)
	var next2 := menu.advance_mission()
	_check(String(next2["action"]) == "start_mission" and int(next2["mission_no"]) == 2 and not bool(next2["reset_upgrades"]), "M1->M2 preserves upgrades")
	var next3 := menu.advance_mission()
	_check(String(next3["action"]) == "start_mission" and int(next3["mission_no"]) == 3 and not bool(next3["reset_upgrades"]), "M2->M3 preserves M2 damage upgrade")
	var next4 := menu.advance_mission()
	_check(String(next4["action"]) == "start_mission" and int(next4["mission_no"]) == 4 and not bool(next4["reset_upgrades"]), "M3->M4 preserves upgrades")
	var next5 := menu.advance_mission()
	_check(String(next5["action"]) == "start_mission" and int(next5["mission_no"]) == 5 and not bool(next5["reset_upgrades"]), "M4->M5 preserves armor upgrade")
	var next6 := menu.advance_mission()
	_check(String(next6["action"]) == "start_mission" and int(next6["mission_no"]) == 6 and not bool(next6["reset_upgrades"]), "M5->M6 preserves GeoTek upgrade")
	_check(not MenuRules.has_next_mission(6) and MenuRules.next_mission_no(6) == 0, "no mission after M6")
	var none_res := menu.advance_mission()
	_check(String(none_res["action"]) == "none", "advance_mission at final mission returns none")


func _test_net_hunt_entries() -> void:
	var menu := MenuRules.new()
	menu.dev_mode = true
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
	_check(not menu.shows_net_fields(), "active network session hides net connection fields")
	_check(menu.toggle_menu(), "Esc opens the menu over the shared hunt")
	var live := menu.build_entries()
	_check(String(live[0]["kind"]) == "resume", "resume is first in live network menu")
	_check(String(live[0]["label"]) == "Вернуться в сетевую охоту", "network resume uses net hunt label")
	_check(String(live[0]["subtitle"]).contains("Мир не на паузе"), "network resume uses unpaused hunt subtitle")
	var leave_idx := -1
	for i in live.size():
		var k := String(live[i]["kind"])
		if k == "net_leave":
			leave_idx = i
		_check(
			k != "test" and k != "start_new" and k != "restart_checkpoint" and k != "main_menu" and k != "net_host" and k != "net_join",
			"no campaign or host/join entries inside an active network session (found %s)" % k
		)
	_check(leave_idx >= 0, "leave entry is offered in active network session")
	_check(String(menu.activate_entry(leave_idx)["action"]) == "net_leave", "leave entry asks main to disconnect")

	# Controls subpage works during active net session without losing net_active.
	var ctrl_idx := -1
	for i in live.size():
		if String(live[i]["kind"]) == "controls":
			ctrl_idx = i
	_check(ctrl_idx >= 0, "controls entry stays available in active network session")
	_check(String(menu.activate_entry(ctrl_idx)["action"]) == "subpage" and menu.subpage == "controls", "controls opens subpage in net menu")
	_check(menu.toggle_menu() and menu.subpage == "" and menu.net_active, "Esc returns from controls inside net menu")

	menu.leave_net()
	_check(menu.is_open and not menu.has_active_mission and not menu.net_active, "leaving returns to the boot menu")
	menu.dev_mode = false
	_check(menu.build_entries().size() == 5, "boot menu is back to release size with net entries")

	menu.start_mission_direct(6, false, "campaign")
	menu.open_victory()
	for e in menu.build_entries():
		_check(not String(e["kind"]).begins_with("net_"), "victory screen stays focused on the ending")
	_check(not menu.shows_net_fields(), "victory screen hides net connection fields")


func _test_contract_board_navigation_preserves_indices() -> void:
	var menu := MenuRules.new()
	var board := ContractRules.generate_board(2301)
	menu.set_contract_state(board, 320, 1, {"title": "Зачистка сектора", "zone_title": "Ранчо Вэла", "reward": 320}, false)

	# Post-M6 freeroam opens Contract Board after Resume without disturbing active campaign pause (8 items).
	menu.start_mission_direct(6, false, "campaign")
	menu.open_victory()
	menu.activate_selected()
	menu.open_menu()
	var freeroam_entries := menu.build_entries()
	_check(String(freeroam_entries[0]["kind"]) == "resume", "freeroam pause keeps Resume first")
	_check(String(freeroam_entries[1]["kind"]) == "contract_board", "post-M6 freeroam offers Contract Board right after Resume")

	var sub_act := menu.activate_entry(1)
	_check(String(sub_act["action"]) == "subpage" and menu.subpage == "contract_board", "Contract Board opens subpage cleanly")
	_check(not menu.shows_net_fields(), "Contract Board hides net host/join fields")
	var cards := menu.build_entries()
	_check(cards.size() == 6, "Contract Board shows 3 contracts + Reroll + Earl Shop + Back")
	_check(String(cards[0]["kind"]) == "contract_accept" and String(cards[2]["kind"]) == "contract_accept", "first 3 board items are selectable contracts")
	_check(String(cards[3]["kind"]) == "contract_reroll", "fourth board item rerolls contracts")
	_check(String(cards[4]["kind"]) == "earl_shop", "fifth board item opens Earl's garage shop")
	_check(String(cards[5]["kind"]) == "contract_back", "sixth board item backs out of board")

	var open_shop := menu.activate_entry(4)
	_check(String(open_shop["action"]) == "subpage" and menu.subpage == "earl_shop", "Earl shop opens subpage cleanly")
	var shop_items := menu.build_entries()
	_check(shop_items.size() == 5 and String(shop_items[0]["kind"]) == "shop_buy" and String(shop_items[4]["kind"]) == "shop_back", "Earl shop lists 4 upgrades + Back")
	var buy_act := menu.activate_entry(0)
	_check(String(buy_act["action"]) == "buy_upgrade" and String(buy_act["upgrade_id"]) == "chassis_rack", "activating shop upgrade emits buy_upgrade")
	var shop_back := menu.activate_entry(4)
	_check(String(shop_back["action"]) == "subpage" and menu.subpage == "contract_board", "Shop back returns to Contract Board")

	var reroll := menu.activate_entry(3)
	_check(String(reroll["action"]) == "reroll_contracts", "reroll button emits reroll_contracts action")

	var start_res := menu.activate_entry(1)
	_check(String(start_res["action"]) == "start_contract" and not menu.is_open and menu.in_contract, "picking a contract starts contract mode and closes menu")

	# Direct world access ([E] at Garage PSS) closes straight back to driving on Back / Esc.
	menu.open_contract_board(true)
	_check(menu.is_open and menu.subpage == "contract_board", "world trigger opens Contract Board directly")
	var back_world := menu.activate_entry(5)
	_check(String(back_world["action"]) == "resume" and not menu.is_open, "Back from world-opened board resumes driving cleanly")


func _test_title_mode_poster_and_surface_transitions() -> void:
	var menu := MenuRules.new()
	_check(menu.is_title_mode() and menu.menu_surface_mode() == "title", "boot opens directly in title mode with poster active")
	_check(menu.move_selection(1) == 1 and menu.is_title_mode(), "title navigation stays inside title mode")

	var open_ctrl := menu.activate_selected()
	_check(String(open_ctrl["action"]) == "subpage" and menu.menu_surface_mode() == "controls" and menu.is_title_mode(), "controls from boot keeps title poster behind subpage")
	menu.toggle_menu()
	_check(menu.menu_surface_mode() == "title", "Esc from title controls returns to title screen")

	menu.activate_entry(0)
	_check(not menu.is_title_mode() and menu.menu_surface_mode() == "closed", "starting game hides title screen cleanly")

	menu.toggle_menu()
	_check(not menu.is_title_mode() and menu.menu_surface_mode() == "pause", "in-game pause never enables title poster")

	var to_title := menu.activate_entry(4)
	_check(String(to_title["action"]) == "main_menu" and menu.is_title_mode() and menu.menu_surface_mode() == "title", "Main Menu restores title mode and poster")


func _test_campaign_subtitles() -> void:
	var missions := MenuRules.get_missions()
	_check(missions.size() == MenuRules.MISSION_COUNT, "all 6 campaign missions listed")
	for m: Dictionary in missions:
		var sub := String(m.get("subtitle", ""))
		_check(not sub.is_empty() and sub.length() <= 80, "mission %d subtitle concise and non-empty" % int(m.get("no", 0)))
	_check("зонд" in String(missions[0]["subtitle"]), "M1 subtitle reflects Val probe hunt")
	_check("ретранслятор" in String(missions[1]["subtitle"]), "M2 subtitle reflects GeoTec relay and blast")
	_check("глушилка" in String(missions[2]["subtitle"]) and "логи" in String(missions[2]["subtitle"]), "M3 subtitle reflects PSS terminal & waves")
	_check("химпробы" in String(missions[3]["subtitle"]) and "проход" in String(missions[3]["subtitle"]), "M4 subtitle reflects recon, bombs, breach & intercept")
	_check("архив" in String(missions[4]["subtitle"]) and "чёрный ящик" in String(missions[4]["subtitle"]), "M5 subtitle reflects archive, generator & black box")
	_check("лаба" in String(missions[5]["subtitle"]) and "3 беглеца" in String(missions[5]["subtitle"]), "M6 subtitle reflects mobile lab, boss, 3 stragglers & HQ")
