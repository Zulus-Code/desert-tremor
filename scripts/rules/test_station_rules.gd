extends SceneTree
## Headless unit tests for StationRules.

var _failures := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		push_error("FAIL: " + msg)
		_failures += 1


func _initialize() -> void:
	_test_no_chewers_no_damage()
	_test_one_chewer_inside_radius()
	_test_only_surfaced_worms_chew_station()
	_test_chewer_outside_no_damage()
	_test_player_far_multiplies_damage()
	_test_destruction_at_zero_hp()
	_test_wave_sizes_and_pause()
	_test_waves_done_after_last_wave()

	if _failures == 0:
		print("ALL STATION RULE TESTS PASSED")
		quit(0)
	else:
		print("TESTS FAILED: ", _failures)
		quit(1)


func _test_no_chewers_no_damage() -> void:
	_check(is_equal_approx(StationRules.STATION_HP, 300.0), "STATION_HP must be 300.0")
	_check(is_equal_approx(StationRules.DOOR_RADIUS, 8.0), "DOOR_RADIUS must be 8.0")
	_check(is_equal_approx(StationRules.CHEW_DPS, 8.0), "CHEW_DPS must be 8.0")
	_check(is_equal_approx(StationRules.LEASH_RADIUS, 70.0), "LEASH_RADIUS must be 70.0")
	_check(is_equal_approx(StationRules.LEASH_MULT, 1.6), "LEASH_MULT must be 1.6")
	_check(is_equal_approx(StationRules.WAVE_PAUSE, 4.0), "WAVE_PAUSE must be 4.0")
	_check(StationRules.WAVE_SIZES == [2, 3, 3], "WAVE_SIZES must be [2, 3, 3]")

	var door := Vector3(0.0, 0.0, -100.0)
	var player := Vector3(0.0, 0.0, -80.0)
	var station := StationRules.make_station()
	_check(is_equal_approx(float(station["hp"]), StationRules.STATION_HP), "make_station hp must equal STATION_HP")
	_check(is_equal_approx(float(station["max_hp"]), StationRules.STATION_HP), "make_station max_hp must equal STATION_HP")

	var res := StationRules.step_station(station, [], door, player, 1.0)
	_check(is_equal_approx(float(res["damage"]), 0.0), "no chewers must deal 0 damage")
	_check(not bool(res["destroyed"]), "station must not be destroyed with no chewers")
	_check(int(res["chewing"]) == 0, "no chewers must report chewing 0")
	_check(is_equal_approx(float(station["hp"]), StationRules.STATION_HP), "station HP must stay full")

	_check(
		StationRules.pick_target(door + Vector3(10.0, 0.0, 0.0), door + Vector3(34.0, 0.0, 0.0), door) == "player",
		"player closer than 25m to worm must be targeted"
	)
	_check(
		StationRules.pick_target(door + Vector3(10.0, 0.0, 0.0), door + Vector3(35.0, 0.0, 0.0), door) == "station",
		"player 25m or farther from worm must fall back to station target"
	)


func _test_one_chewer_inside_radius() -> void:
	var door := Vector3(0.0, 0.0, -100.0)
	var player := door + Vector3(20.0, 0.0, 0.0)
	var inside_worm := door + Vector3(StationRules.DOOR_RADIUS - 1.5, 4.0, 0.0)
	var station := StationRules.make_station()

	var res := StationRules.step_station(station, [inside_worm], door, player, 1.5)
	var expected := StationRules.CHEW_DPS * 1.5
	_check(int(res["chewing"]) == 1, "one worm inside DOOR_RADIUS must count as 1 chewer")
	_check(is_equal_approx(float(res["damage"]), expected), "one chewer inside leash must deal CHEW_DPS * delta")
	_check(not bool(res["destroyed"]), "station must remain standing after 1.5s")
	_check(is_equal_approx(float(station["hp"]), StationRules.STATION_HP - expected), "station HP must subtract dealt damage")


func _test_only_surfaced_worms_chew_station() -> void:
	var door := Vector3(0.0, 0.0, -100.0)
	var player := door + Vector3(20.0, 0.0, 0.0)
	var at_door := door + Vector3(2.0, 0.0, 0.0)
	var station := StationRules.make_station()

	var burrowed: Array[Dictionary] = [
		{"pos": at_door, "phase": WormRules.PHASE_DORMANT, "hp": 100.0, "dead": false},
		{"pos": at_door, "phase": WormRules.PHASE_APPROACH, "hp": 100.0, "dead": false},
		{"pos": at_door, "phase": WormRules.PHASE_ATTACK, "hp": 100.0, "dead": false},
		{"pos": at_door, "phase": WormRules.PHASE_RETREAT, "hp": 100.0, "dead": false},
	]
	var res_burrowed := StationRules.step_station(station, burrowed, door, player, 1.0)
	_check(int(res_burrowed["chewing"]) == 0, "underground worms must not chew station")
	_check(is_equal_approx(float(res_burrowed["damage"]), 0.0), "underground worms must deal 0 station damage")

	var surfaced: Array[Dictionary] = [
		{"pos": at_door, "phase": WormRules.PHASE_VULNERABLE, "hp": 100.0, "dead": false},
	]
	var res_surfaced := StationRules.step_station(station, surfaced, door, player, 1.0)
	_check(int(res_surfaced["chewing"]) == 1, "emerged worm in vulnerable phase must chew station")
	_check(is_equal_approx(float(res_surfaced["damage"]), StationRules.CHEW_DPS), "emerged worm must deal CHEW_DPS")


func _test_chewer_outside_no_damage() -> void:
	var door := Vector3(0.0, 0.0, -100.0)
	var player := door + Vector3(15.0, 0.0, 0.0)
	var outside_worm := door + Vector3(StationRules.DOOR_RADIUS + 0.5, 0.0, 0.0)
	var station := StationRules.make_station()

	var res := StationRules.step_station(station, [outside_worm], door, player, 2.0)
	_check(int(res["chewing"]) == 0, "worm outside DOOR_RADIUS must not chew")
	_check(is_equal_approx(float(res["damage"]), 0.0), "worm outside DOOR_RADIUS must deal 0 damage")
	_check(not bool(res["destroyed"]), "station must not be destroyed by outside worm")
	_check(is_equal_approx(float(station["hp"]), StationRules.STATION_HP), "station HP must remain untouched")


func _test_player_far_multiplies_damage() -> void:
	var door := Vector3(0.0, 0.0, -100.0)
	var far_player := door + Vector3(StationRules.LEASH_RADIUS + 5.0, 0.0, 0.0)
	var chewer1 := door + Vector3(2.0, 0.0, 0.0)
	var chewer2 := door + Vector3(0.0, 0.0, 5.0)
	var outside := door + Vector3(StationRules.DOOR_RADIUS + 3.0, 0.0, 0.0)
	var station := StationRules.make_station()

	var res := StationRules.step_station(station, [chewer1, chewer2, outside], door, far_player, 1.0)
	var expected := 2.0 * StationRules.CHEW_DPS * StationRules.LEASH_MULT
	_check(int(res["chewing"]) == 2, "must count only worms inside DOOR_RADIUS")
	_check(is_equal_approx(float(res["damage"]), expected), "player beyond LEASH_RADIUS must multiply chew damage by LEASH_MULT")
	_check(is_equal_approx(float(station["hp"]), StationRules.STATION_HP - expected), "station HP must reflect leashed damage")


func _test_destruction_at_zero_hp() -> void:
	var door := Vector3(0.0, 0.0, -100.0)
	var player := door + Vector3(10.0, 0.0, 0.0)
	var chewer := door + Vector3(1.0, 0.0, 0.0)
	var station := {"hp": 10.0, "max_hp": StationRules.STATION_HP}

	var res := StationRules.step_station(station, [chewer], door, player, 2.0)
	_check(bool(res["destroyed"]), "station reaching 0 HP must report destroyed")
	_check(is_equal_approx(float(station["hp"]), 0.0), "station HP must clamp at 0.0")
	_check(is_equal_approx(float(res["damage"]), 10.0), "final damage must match remaining HP")

	var post := StationRules.step_station(station, [chewer], door, player, 1.0)
	_check(bool(post["destroyed"]) and is_equal_approx(float(post["damage"]), 0.0), "destroyed station must take no further damage")


func _test_wave_sizes_and_pause() -> void:
	var state := {"wave": 0, "timer": 0.0, "active": false}

	var w1 := StationRules.step_waves(state, 0, 0.0)
	_check(int(w1["spawn"]) == 2 and int(w1["wave_index"]) == 0 and not bool(w1["done"]), "wave 1 must spawn 2 worms at index 0")

	var active1 := StationRules.step_waves(state, 2, 1.0)
	_check(int(active1["spawn"]) == 0 and not bool(active1["done"]), "no new spawn while wave 1 worms are alive")

	# Wave 1 clears -> enters WAVE_PAUSE.
	var cleared1 := StationRules.step_waves(state, 0, 0.1)
	_check(int(cleared1["spawn"]) == 0 and not bool(cleared1["done"]), "clearing wave 1 must enter pause before wave 2")

	var res := {}
	for _i in 39:
		res = StationRules.step_waves(state, 0, 0.1)
	_check(int(res["spawn"]) == 0 and not bool(res["done"]), "wave 2 must not spawn before WAVE_PAUSE elapses")

	var w2 := StationRules.step_waves(state, 0, 0.1)
	_check(int(w2["spawn"]) == 3 and int(w2["wave_index"]) == 1 and not bool(w2["done"]), "wave 2 must spawn 3 worms after WAVE_PAUSE")

	# Wave 2 clears -> pause -> wave 3.
	var cleared2 := StationRules.step_waves(state, 0, 0.1)
	_check(int(cleared2["spawn"]) == 0, "clearing wave 2 must enter pause before wave 3")
	var w3 := StationRules.step_waves(state, 0, StationRules.WAVE_PAUSE)
	_check(int(w3["spawn"]) == 3 and int(w3["wave_index"]) == 2 and not bool(w3["done"]), "wave 3 must spawn 3 worms after WAVE_PAUSE")


func _test_waves_done_after_last_wave() -> void:
	var state := {"wave": 0, "timer": 0.0, "active": false}
	var w1 := StationRules.step_waves(state, 0, 0.0)
	_check(int(w1["spawn"]) == 2, "wave 1 must spawn")
	StationRules.step_waves(state, 0, 0.1)
	var w2 := StationRules.step_waves(state, 0, StationRules.WAVE_PAUSE)
	_check(int(w2["spawn"]) == 3, "wave 2 must spawn")
	StationRules.step_waves(state, 0, 0.1)
	var w3 := StationRules.step_waves(state, 0, StationRules.WAVE_PAUSE)
	_check(int(w3["spawn"]) == 3, "wave 3 must spawn")

	var mid_w3 := StationRules.step_waves(state, 1, 2.0)
	_check(not bool(mid_w3["done"]) and int(mid_w3["spawn"]) == 0, "must not finish while wave 3 worm is alive")

	var done_res := StationRules.step_waves(state, 0, 0.1)
	_check(bool(done_res["done"]) and int(done_res["spawn"]) == 0, "clearing last wave must mark waves done")

	var post_done := StationRules.step_waves(state, 0, 5.0)
	_check(bool(post_done["done"]) and int(post_done["spawn"]) == 0, "subsequent steps after done must stay done without spawning")
