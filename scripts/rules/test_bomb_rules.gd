extends SceneTree
## Headless unit tests for BombRules.

var _failures := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		push_error("FAIL: " + msg)
		_failures += 1


func _initialize() -> void:
	_test_place_outside_zone_refused()
	_test_place_while_moving_refused()
	_test_placement_completes_in_2_5_s()
	_test_leaving_zone_cancels()
	_test_fuse_counts_down_and_explodes_at_10_s()
	_test_blast_damage_inside_outside_radius()
	_test_damage_below_player_hp()
	_test_twin_bombs_require_both_and_sync_detonate()

	if _failures == 0:
		print("ALL BOMB RULE TESTS PASSED")
		quit(0)
	else:
		print("TESTS FAILED: ", _failures)
		quit(1)


func _test_place_outside_zone_refused() -> void:
	var zone := Vector3(20.0, 0.0, -98.0)
	var outside := zone + Vector3(BombRules.ZONE_RADIUS + 0.5, 0.0, 0.0)
	var bomb := BombRules.make_bomb()

	var ok := BombRules.start_place(bomb, outside, zone)
	_check(not ok, "start_place outside ZONE_RADIUS must be refused")
	_check(bomb["state"] == BombRules.STATE_IDLE, "refused start_place must leave bomb idle")
	_check(is_equal_approx(float(bomb["place_t"]), 0.0), "refused start_place must leave place_t at 0")

	var armed_bomb := {"state": BombRules.STATE_ARMED, "place_t": BombRules.PLACE_SEC, "fuse_t": 0.0}
	var ok_armed := BombRules.start_place(armed_bomb, zone, zone)
	_check(not ok_armed, "start_place on non-idle bomb must be refused")


func _test_place_while_moving_refused() -> void:
	var zone := Vector3(20.0, 0.0, -98.0)
	var bomb := BombRules.make_bomb()

	var ok_fast := BombRules.start_place(bomb, zone, zone, BombRules.SAFE_SPEED + 0.5)
	_check(not ok_fast, "start_place above SAFE_SPEED must be refused")
	_check(bomb["state"] == BombRules.STATE_IDLE, "moving start_place must keep bomb idle")

	var bomb_move := BombRules.make_bomb()
	var ok_start := BombRules.start_place(bomb_move, zone, zone)
	_check(ok_start, "stationary start_place inside zone must succeed")
	var step_moved := BombRules.step_place(bomb_move, zone + Vector3(2.0, 0.0, 0.0), zone, 0.5)
	_check(step_moved["status"] == BombRules.STATUS_CANCELLED, "moving faster than SAFE_SPEED during placement must cancel")
	_check(is_equal_approx(float(step_moved["progress"]), 0.0), "cancelled placement must reset progress to 0")
	_check(bomb_move["state"] == BombRules.STATE_IDLE, "cancelled placement must return bomb state to idle")
	_check(is_equal_approx(float(bomb_move["place_t"]), 0.0), "cancelled placement must reset place_t")

	var bomb_spd := BombRules.make_bomb()
	_check(BombRules.start_place(bomb_spd, zone, zone), "stationary start_place must succeed before speed test")
	var step_fast := BombRules.step_place(bomb_spd, zone, zone, 0.5, BombRules.SAFE_SPEED + 0.25)
	_check(step_fast["status"] == BombRules.STATUS_CANCELLED, "explicit speed above SAFE_SPEED must cancel placement")


func _test_placement_completes_in_2_5_s() -> void:
	var zone := Vector3(20.0, 0.0, -98.0)
	var bomb := BombRules.make_bomb()
	_check(BombRules.start_place(bomb, zone, zone), "start_place inside zone must return true")
	_check(bomb["state"] == BombRules.STATE_PLACING, "bomb state must transition to placing")

	var res := {}
	for _i in 24:
		res = BombRules.step_place(bomb, zone, zone, 0.1)
	_check(res["status"] == BombRules.STATUS_PLACING, "bomb must remain placing before 2.5s elapses")
	_check(bomb["state"] == BombRules.STATE_PLACING, "bomb dict state must remain placing at 2.4s")
	_check(is_equal_approx(float(bomb["place_t"]), 2.4), "place_t must track elapsed placement seconds")
	_check(is_equal_approx(float(res["progress"]), 2.4 / BombRules.PLACE_SEC), "progress must match place_t / PLACE_SEC")

	res = BombRules.step_place(bomb, zone, zone, 0.1)
	_check(res["status"] == BombRules.STATUS_ARMED, "placement must complete and arm at 2.5s")
	_check(is_equal_approx(float(res["progress"]), 1.0), "armed placement must report progress 1.0")
	_check(bomb["state"] == BombRules.STATE_ARMED, "bomb dict state must become armed")
	_check(is_equal_approx(float(bomb["place_t"]), BombRules.PLACE_SEC), "place_t must equal PLACE_SEC on completion")
	_check(is_equal_approx(float(bomb["fuse_t"]), 0.0), "fuse_t must initialize at 0.0 when armed")


func _test_leaving_zone_cancels() -> void:
	var zone := Vector3(20.0, 0.0, -98.0)
	var inside_edge := zone + Vector3(BombRules.ZONE_RADIUS - 0.3, 0.0, 0.0)
	var outside_edge := zone + Vector3(BombRules.ZONE_RADIUS + 0.2, 0.0, 0.0)
	var bomb := BombRules.make_bomb()

	_check(BombRules.start_place(bomb, inside_edge, zone), "start_place near zone edge must succeed")
	var mid := BombRules.step_place(bomb, inside_edge, zone, 0.5)
	_check(mid["status"] == BombRules.STATUS_PLACING, "stationary inside edge must keep placing")

	var left := BombRules.step_place(bomb, outside_edge, zone, 1.0)
	_check(left["status"] == BombRules.STATUS_CANCELLED, "leaving ZONE_RADIUS must cancel placement even at low speed")
	_check(is_equal_approx(float(left["progress"]), 0.0), "leaving zone must reset progress")
	_check(bomb["state"] == BombRules.STATE_IDLE, "leaving zone must reset state to idle")
	_check(is_equal_approx(float(bomb["place_t"]), 0.0), "leaving zone must reset place_t")


func _test_fuse_counts_down_and_explodes_at_10_s() -> void:
	var bomb := {"state": BombRules.STATE_ARMED, "place_t": BombRules.PLACE_SEC, "fuse_t": 0.0}
	var res := {}
	for _i in 99:
		res = BombRules.step_fuse(bomb, 0.1)
	_check(not bool(res["exploded"]), "fuse must not explode before 10.0s")
	_check(is_equal_approx(float(res["remaining"]), 0.1), "remaining fuse time must be 0.1s at 9.9s")
	_check(bomb["state"] == BombRules.STATE_ARMED, "bomb state must stay armed before detonation")
	_check(is_equal_approx(float(bomb["fuse_t"]), 9.9), "fuse_t must track elapsed fuse time")

	res = BombRules.step_fuse(bomb, 0.1)
	_check(bool(res["exploded"]), "fuse must explode at 10.0s")
	_check(is_equal_approx(float(res["remaining"]), 0.0), "remaining fuse time must be 0.0s on explosion")
	_check(bomb["state"] == BombRules.STATE_EXPLODED, "bomb state must transition to exploded")
	_check(is_equal_approx(float(bomb["fuse_t"]), BombRules.FUSE_SEC), "fuse_t must equal FUSE_SEC on explosion")

	var post := BombRules.step_fuse(bomb, 0.5)
	_check(not bool(post["exploded"]) and is_equal_approx(float(post["remaining"]), 0.0), "post-explosion step_fuse must not re-explode")


func _test_blast_damage_inside_outside_radius() -> void:
	var bomb_pos := Vector3(20.0, 1.0, -98.0)
	var at_center := BombRules.blast_damage(bomb_pos, bomb_pos)
	var inside_edge := BombRules.blast_damage(bomb_pos + Vector3(BombRules.BLAST_RADIUS - 0.5, 0.0, 0.0), bomb_pos)
	var outside_edge := BombRules.blast_damage(bomb_pos + Vector3(BombRules.BLAST_RADIUS + 0.5, 0.0, 0.0), bomb_pos)

	_check(is_equal_approx(at_center, BombRules.BLAST_DAMAGE), "center blast must deal BLAST_DAMAGE")
	_check(is_equal_approx(inside_edge, BombRules.BLAST_DAMAGE), "inside BLAST_RADIUS must deal BLAST_DAMAGE")
	_check(is_equal_approx(outside_edge, 0.0), "outside BLAST_RADIUS must deal 0 damage")


func _test_damage_below_player_hp() -> void:
	_check(is_equal_approx(BombRules.PLACE_SEC, 2.5), "PLACE_SEC must be 2.5")
	_check(is_equal_approx(BombRules.FUSE_SEC, 10.0), "FUSE_SEC must be 10.0")
	_check(is_equal_approx(BombRules.BLAST_RADIUS, 35.0), "BLAST_RADIUS must be 35.0")
	_check(is_equal_approx(BombRules.BLAST_DAMAGE, 50.0), "BLAST_DAMAGE must be 50.0")
	_check(is_equal_approx(BombRules.ZONE_RADIUS, 6.0), "ZONE_RADIUS must be 6.0")
	_check(is_equal_approx(BombRules.SAFE_SPEED, 1.0), "SAFE_SPEED must be 1.0")

	var dmg := BombRules.blast_damage(Vector3.ZERO, Vector3.ZERO)
	_check(dmg > 0.0 and dmg < 100.0, "blast damage must be positive and below full player HP (100)")


func _test_twin_bombs_require_both_and_sync_detonate() -> void:
	var z_a := Vector3(-56.0, 0.0, 74.0)
	var z_b := Vector3(-60.0, 0.0, 46.0)
	var bombs: Array[Dictionary] = [BombRules.make_bomb(), BombRules.make_bomb()]

	BombRules.start_place(bombs[0], z_a, z_a)
	BombRules.step_place(bombs[0], z_a, z_a, BombRules.PLACE_SEC, 0.0, true)
	_check(String(bombs[0]["state"]) == BombRules.STATE_ARMED_WAIT, "first twin bomb waits in armed_wait")

	# Advancing 5s with only 1 bomb placed must NOT start countdown or explode.
	var wait_res := BombRules.step_twin_bombs(bombs, 5.0)
	_check(int(wait_res["placed_count"]) == 1 and not bool(wait_res["all_armed"]) and not bool(wait_res["exploded"]), "twin fuse holds until second bomb is placed")

	# Place second bomb -> both become armed simultaneously and count down SYNC_FUSE_SEC.
	BombRules.start_place(bombs[1], z_b, z_b)
	BombRules.step_place(bombs[1], z_b, z_b, BombRules.PLACE_SEC, 0.0, true)
	var armed_res := BombRules.step_twin_bombs(bombs, 0.1)
	_check(bool(armed_res["all_armed"]) and int(armed_res["placed_count"]) == 2, "both placed bombs arm together")
	_check(String(bombs[0]["state"]) == BombRules.STATE_ARMED and String(bombs[1]["state"]) == BombRules.STATE_ARMED, "both bomb states transition to armed")

	var boom_res := BombRules.step_twin_bombs(bombs, BombRules.SYNC_FUSE_SEC)
	_check(bool(boom_res["exploded"]), "synchronized twin bombs explode together")
	_check(String(bombs[0]["state"]) == BombRules.STATE_EXPLODED and String(bombs[1]["state"]) == BombRules.STATE_EXPLODED, "both twin bombs reach exploded state")
