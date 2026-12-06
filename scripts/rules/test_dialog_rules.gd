extends SceneTree
## Headless unit tests for DialogRules (catalog integrity, audio files on disk, interruption queue, and timing math).

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)


func _init() -> void:
	_test_catalog_completeness_and_files()
	_test_interruption_and_queue_rules()
	_test_duration_and_timer_rules()
	if _fails == 0:
		print("ALL DIALOG RULE TESTS PASSED")
	quit(1 if _fails > 0 else 0)


func _test_catalog_completeness_and_files() -> void:
	var seen_ids := {}
	var total := 0
	for beat_key: String in DialogRules.RAW_BEATS.keys():
		var beat := DialogRules.get_beat(beat_key)
		_check(not beat.is_empty(), "beat non-empty: %s" % beat_key)
		for entry: Dictionary in beat:
			var cid := String(entry.get("id", ""))
			var sp := String(entry.get("speaker", ""))
			var txt := String(entry.get("text", ""))
			var path := DialogRules.clip_path(cid)
			_check(not cid.is_empty() and not seen_ids.has(cid), "unique clip_id %s" % cid)
			seen_ids[cid] = true
			_check(DialogRules.SPEAKER_PROFILES.has(sp), "valid speaker profile: %s" % sp)
			_check(not DialogRules.speaker_title(sp).is_empty(), "speaker title formatted for %s" % sp)
			_check(not txt.is_empty(), "dialog text present for %s" % cid)
			_check(path == "res://assets/audio/dialogs/%s.ogg" % cid, "clip path format")
			_check(FileAccess.file_exists(path), "voiced .ogg exists on disk for %s" % cid)
			total += 1

	_check(DialogRules.SPEAKER_PROFILES.has("badger"), "badger speaker profile exists")
	_check(total == 86, "catalog matches all 86 campaign dialog lines (got %d)" % total)
	_check(not bool(DialogRules.get_beat("m4_victory")[0].get("jammed", true)), "m4_victory badger line is clean")
	_check(bool(DialogRules.get_beat("m4_victory")[2].get("jammed", false)), "geotec_agent line on m4_victory preserves jammed flag")
	_check(bool(DialogRules.get_beat("m5_arrival")[0].get("jammed", false)), "m5_arrival lines carry jammed flag")
	_check(bool(DialogRules.get_beat("m5_start")[0].get("jammed", false)), "m5_start lines carry jammed flag")
	_check(not bool(DialogRules.get_beat("m5_gen_down")[0].get("jammed", true)), "m5_gen_down clears jammed flag")
	_check(DialogRules.clip_path("").is_empty(), "empty clip ID yields empty audio path")


func _test_interruption_and_queue_rules() -> void:
	var q: Array[Dictionary] = DialogRules.enqueue_beat([], "m1_val_briefing", 6.5, true)
	_check(q.size() == 3, "m1_val_briefing queues 3 lines")
	_check(String(q[0].get("clip_id", "")) == "m1_val_briefing_00", "first queued clip matches beat start")

	# Interrupting an ongoing beat with a new action must drop old lines so scenes never mix.
	var q_interrupted := DialogRules.enqueue_beat(q, "m2_bomb_armed", 6.5, true)
	_check(q_interrupted.size() == 1, "interrupting clears previous beat lines")
	_check(String(q_interrupted[0].get("clip_id", "")) == "m2_bomb_armed_00", "interrupted queue holds only new beat")

	var q_dyn := DialogRules.enqueue_entry(q, "rhonda", "Контракт закрыт", 6.5, "", true)
	_check(q_dyn.size() == 1 and String(q_dyn[0].get("body", "")) == "Контракт закрыт", "dynamic entry interrupts old queue")

	var q_unknown := DialogRules.enqueue_beat(q, "no_such_beat", 6.5, true)
	_check(q_unknown.size() == 3, "unknown beat does not wipe active queue")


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
		is_equal_approx(DialogRules.resolve_voiced_duration(6.5, 0.0), 6.5),
		"unvoiced dynamic radio line keeps fallback reading duration"
	)
	_check(
		is_equal_approx(DialogRules.resolve_voiced_duration(6.5, 2.5), DialogRules.MIN_VOICED_DURATION),
		"short voiced clip clamps to crisp minimum voiced duration"
	)
	_check(
		is_equal_approx(DialogRules.resolve_voiced_duration(6.5, 5.2), 5.75),
		"normal voiced clip ends right after audio + trailing pad"
	)
	_check(
		is_equal_approx(DialogRules.step_timer(4.0, 1.5, true), 4.0),
		"paused menu freezes radio dialog countdown"
	)
	_check(
		is_equal_approx(DialogRules.step_timer(4.0, 1.5, false), 2.5),
		"unpaused gameplay decrements dialog timer cleanly"
	)
