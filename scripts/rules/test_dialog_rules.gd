extends SceneTree
## Headless unit tests for DialogRules (catalog integrity, clip IDs, duration sync, and timer pause math).

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)


func _init() -> void:
	_test_catalog_completeness_and_ids()
	_test_duration_and_timer_rules()
	if _fails == 0:
		print("ALL DIALOG RULE TESTS PASSED")
	quit(1 if _fails > 0 else 0)


func _test_catalog_completeness_and_ids() -> void:
	var seen_ids := {}
	var total := 0
	for beat_key: String in DialogRules.RAW_BEATS.keys():
		var beat := DialogRules.get_beat(beat_key)
		_check(not beat.is_empty(), "beat non-empty: %s" % beat_key)
		for entry: Dictionary in beat:
			var cid := String(entry.get("id", ""))
			var sp := String(entry.get("speaker", ""))
			var txt := String(entry.get("text", ""))
			_check(not cid.is_empty() and not seen_ids.has(cid), "unique clip_id %s" % cid)
			seen_ids[cid] = true
			_check(DialogRules.SPEAKER_PROFILES.has(sp), "valid speaker profile: %s" % sp)
			_check(not DialogRules.speaker_title(sp).is_empty(), "speaker title formatted for %s" % sp)
			_check(not txt.is_empty(), "dialog text present for %s" % cid)
			_check(DialogRules.clip_path(cid) == "res://assets/audio/dialogs/%s.ogg" % cid, "clip path format")
			total += 1
	_check(DialogRules.SPEAKER_PROFILES.has("badger"), "badger speaker profile exists")
	_check(total == 71, "catalog matches all 71 campaign dialog lines (got %d)" % total)
	_check(bool(DialogRules.get_beat("m4_victory")[2].get("jammed", false)), "geotec_agent line on m4_victory preserves jammed flag")
	_check(DialogRules.clip_path("").is_empty(), "empty clip ID yields empty audio path")


func _test_duration_and_timer_rules() -> void:
	_check(
		is_equal_approx(DialogRules.resolve_line_duration(6.5, 0.0), 6.5),
		"missing audio preserves base duration"
	)
	_check(
		is_equal_approx(DialogRules.resolve_line_duration(6.5, 3.0), 6.5),
		"short audio keeps at least base reading duration"
	)
	_check(
		is_equal_approx(DialogRules.resolve_line_duration(6.5, 10.2), 10.75),
		"long audio extends timer with 0.55s trailing pad so speech never clips"
	)
	_check(
		is_equal_approx(DialogRules.step_timer(4.0, 1.5, true), 4.0),
		"paused menu freezes radio dialog countdown"
	)
	_check(
		is_equal_approx(DialogRules.step_timer(4.0, 1.5, false), 2.5),
		"unpaused gameplay decrements dialog timer cleanly"
	)
