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
	_test_victory_screen_and_peaceful_resume()
	_test_campaign_progression_preserves_upgrades()
	if _fails == 0:
		print("ALL MENU RULE TESTS PASSED")
	quit(1 if _fails > 0 else 0)


func _test_release_menu_hides_debug_missions() -> void:
	var menu := MenuRules.new()
	_check(menu.is_open and not menu.dev_mode, "menu starts open with dev_mode disabled by default")
	var entries := menu.build_entries()
	_check(entries.size() == 3, "clean title menu has Start Game, Controls, and Quit (got %d)" % entries.size())
	_check(String(entries[0]["kind"]) == "start_new", "first title entry starts campaign")
	_check(String(entries[1]["kind"]) == "controls", "second title entry opens controls")
	_check(String(entries[2]["kind"]) == "quit", "third title entry quits game")
	for e in entries:
		_check(String(e["kind"]) != "test", "release menu exposes zero debug test entries")


func _test_start_and_pause_and_controls_flow() -> void:
	var menu := MenuRules.new()
	_check(menu.toggle_menu(), "Esc keeps title menu open when no mission is active")

	# Open controls subpage and back cleanly via Esc/toggle or button.
	var open_ctrl := menu.activate_entry(1)
	_check(String(open_ctrl["action"]) == "subpage" and menu.subpage == "controls" and menu.is_open, "Controls opens subpage inside menu")
	_check(menu.toggle_menu() and menu.subpage == "", "Esc inside Controls returns cleanly to menu list")

	# Start campaign from index 0.
	var start_res := menu.activate_selected()
	_check(String(start_res["action"]) == "start_mission" and String(start_res["mode"]) == "campaign", "Start Game launches campaign")
	_check(int(start_res["mission_no"]) == 1 and bool(start_res["reset_upgrades"]), "campaign starts clean at M1")
	_check(not menu.is_open and menu.has_active_mission, "menu closes on launch")

	# Reopen pause -> Resume, Restart Checkpoint, Start Over, Controls, Main Menu, Quit.
	_check(menu.toggle_menu(), "Esc opens pause menu during gameplay")
	var paused := menu.build_entries()
	_check(paused.size() == 6, "pause menu exposes 6 player entries (got %d)" % paused.size())
	_check(String(paused[0]["kind"]) == "resume", "Resume is first in pause menu")
	_check(String(paused[1]["kind"]) == "restart_checkpoint", "Restart Checkpoint available during active campaign")
	_check(String(paused[4]["kind"]) == "main_menu", "Main Menu exit option available during active campaign")

	var res_cp := menu.activate_entry(1)
	_check(String(res_cp["action"]) == "restart_checkpoint" and not menu.is_open, "Restart Checkpoint emits action and unpauses")

	menu.toggle_menu()
	var back_title := menu.activate_entry(4)
	_check(String(back_title["action"]) == "main_menu" and menu.is_open and not menu.has_active_mission, "Main Menu returns cleanly to title menu")
	var quit_res := menu.activate_entry(2)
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
	_check(int(next2["mission_no"]) == 2 and not bool(next2["reset_upgrades"]), "M1->M2 preserves upgrades")
	var next6 := menu.start_mission_direct(5, false)
	_check(int(next6["mission_no"]) == 5, "direct launch sets active mission")
	_check(not MenuRules.has_next_mission(6) and MenuRules.next_mission_no(6) == 0, "no mission after M6")
