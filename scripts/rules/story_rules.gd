class_name StoryRules
extends RefCounted
## Pure state-machine rules for multi-step story missions (M1–M4).
## Zero Node/SceneTree dependencies so headless tests can exercise all steps.

const KIND_APPROACH := "approach"
const KIND_INSPECT := "inspect"
const KIND_COMBAT := "combat"
const KIND_DEFENSE := "defense"
const KIND_BOMB := "bomb"
const KIND_DIALOG := "dialog"

const INSPECT_STATE_HIDDEN := "hidden"
const INSPECT_STATE_ACTIVE := "active"
const INSPECT_STATE_SCANNING := "scanning"
const INSPECT_STATE_DONE := "done"

const SAFE_SPEED := 1.0
const DEFAULT_INSPECT_RADIUS := 4.8
const DEFAULT_APPROACH_RADIUS := 8.5
const DEFAULT_HOLD_SEC := 1.35
const DIALOG_MIN_WAIT_SEC := 0.35
const DIALOG_MAX_WAIT_SEC := 24.0

const PROMPT_INSPECT_HOLD := "inspect_hold"
const PROMPT_INSPECTING := "inspecting"
const PROMPT_STOP_TO_INSPECT := "stop_to_inspect"
const PROMPT_RELEASE_USE := "release_use"


## Returns true when the given campaign mission number uses StoryRules mini-stages.
static func has_story_stages(mission_no: int) -> bool:
	return mission_no >= 1 and mission_no <= 4


## Returns the ordered list of active story stages for mission_no.
static func get_mission_stages(mission_no: int) -> Array[Dictionary]:
	if mission_no == 1:
		return _build_m1_stages()
	if mission_no == 2:
		return _build_m2_stages()
	if mission_no == 3:
		return _build_m3_stages()
	if mission_no == 4:
		return _build_m4_stages()
	return []


## Allocates a fresh, deterministic runtime state for mission_no.
static func make_state(mission_no: int) -> Dictionary:
	var stages := get_mission_stages(mission_no)
	var first_id := String(stages[0].get("id", "")) if not stages.is_empty() else ""
	return {
		"mission_no": mission_no,
		"stages": stages,
		"index": 0,
		"hold_t": 0.0,
		"dialog_t": 0.0,
		"seen_radio_busy": false,
		"wait_release": false,
		"done": stages.is_empty(),
		"last_entered_id": first_id,
	}


## Returns the active stage dictionary, or empty dictionary when completed/inactive.
static func current_stage(state: Dictionary) -> Dictionary:
	if bool(state.get("done", true)):
		return {}
	var stages: Array = state.get("stages", [])
	var idx := int(state.get("index", 0))
	if idx < 0 or idx >= stages.size():
		return {}
	return stages[idx]


## Advances the active mini-stage using player pose, input, worms, bomb and radio context.
## Mutates `state` in place and returns HUD/mission feedback for this tick.
static func step_stage(state: Dictionary, ctx: Dictionary, delta: float) -> Dictionary:
	var dt := maxf(delta, 0.0)
	var stages: Array = state.get("stages", [])
	var total := stages.size()
	if bool(state.get("done", true)) or stages.is_empty():
		return _empty_step_result(total)

	var idx := clampi(int(state.get("index", 0)), 0, total - 1)
	var stage: Dictionary = stages[idx]
	var stage_id := String(stage.get("id", ""))
	var kind := String(stage.get("kind", ""))
	var buggy_xz: Vector2 = ctx.get("buggy_xz", Vector2.ZERO)
	var speed := absf(float(ctx.get("speed", 0.0)))
	var use_held := bool(ctx.get("use_held", false))

	if bool(state.get("wait_release", false)) and not use_held:
		state["wait_release"] = false

	var prompt_code := ""
	var inspect_state := INSPECT_STATE_ACTIVE
	var inspect_progress := 0.0
	var stage_completed := false

	if kind == KIND_APPROACH:
		var target_xz: Vector2 = stage.get("target_xz", Vector2.ZERO)
		var radius := float(stage.get("radius", DEFAULT_APPROACH_RADIUS))
		if buggy_xz.distance_to(target_xz) <= radius:
			stage_completed = true
	elif kind == KIND_INSPECT:
		var res := _step_inspect_stage(state, stage, buggy_xz, speed, use_held, dt)
		prompt_code = String(res.get("prompt_code", ""))
		inspect_state = String(res.get("inspect_state", INSPECT_STATE_ACTIVE))
		inspect_progress = float(res.get("progress", 0.0))
		stage_completed = bool(res.get("completed", false))
	elif kind == KIND_COMBAT:
		if int(ctx.get("worms_alive", 0)) <= 0:
			stage_completed = true
	elif kind == KIND_DEFENSE:
		if bool(ctx.get("defense_done", false)):
			stage_completed = true
	elif kind == KIND_BOMB:
		if bool(ctx.get("bomb_exploded", false)):
			stage_completed = true
	elif kind == KIND_DIALOG:
		var dialog_t := float(state.get("dialog_t", 0.0)) + dt
		state["dialog_t"] = dialog_t
		var radio_busy := bool(ctx.get("radio_busy", false))
		if radio_busy:
			state["seen_radio_busy"] = true
		var max_wait := float(stage.get("max_wait_sec", DIALOG_MAX_WAIT_SEC))
		var radio_done := (bool(state.get("seen_radio_busy", false)) or dialog_t >= DIALOG_MIN_WAIT_SEC) and not radio_busy
		if radio_done or dialog_t >= max_wait:
			stage_completed = true

	var completed_id := ""
	var entered_id := ""
	var entered_beat := ""
	var mission_done := false

	if stage_completed:
		completed_id = stage_id
		inspect_state = INSPECT_STATE_DONE
		inspect_progress = 0.0
		prompt_code = ""
		idx += 1
		state["index"] = idx
		state["hold_t"] = 0.0
		state["dialog_t"] = 0.0
		state["seen_radio_busy"] = false
		state["wait_release"] = use_held
		if idx >= total:
			state["done"] = true
			mission_done = true
		else:
			var next_stage: Dictionary = stages[idx]
			entered_id = String(next_stage.get("id", ""))
			entered_beat = String(next_stage.get("on_enter_beat", ""))
			state["last_entered_id"] = entered_id
			stage = next_stage
			stage_id = entered_id
			inspect_state = INSPECT_STATE_ACTIVE

	return {
		"active": not bool(state.get("done", false)),
		"stage_id": stage_id,
		"kind": String(stage.get("kind", "")),
		"step_num": mini(idx + 1, total),
		"steps_total": total,
		"completed_stage_id": completed_id,
		"entered_stage_id": entered_id,
		"entered_beat": entered_beat,
		"mission_done": mission_done,
		"progress": inspect_progress,
		"prompt_code": prompt_code,
		"inspect_id": String(stage.get("inspect_id", "")),
		"inspect_state": inspect_state,
		"objective": _resolve_objective(stage, ctx),
	}


## Builds the compass/minimap marker matching the active StoryRules stage.
static func get_nav_marker(state: Dictionary, ctx: Dictionary) -> Dictionary:
	var stage := current_stage(state)
	if stage.is_empty():
		return {}
	if String(stage.get("kind", "")) == KIND_BOMB and String(ctx.get("bomb_state", "")) == BombRules.STATE_ARMED:
		return {
			"id": "%s_escape" % String(stage.get("id", "bomb")),
			"label": String(stage.get("escape_label", "ОТХОД ИЗ КАНЬОНА")),
			"short_label": String(stage.get("escape_short", "БЕГИ!")),
			"kind": "urgent",
			"world_xz": stage.get("escape_xz", WorldRules.M2_APPROACH_XZ) as Vector2,
			"priority": 0,
		}
	if String(stage.get("kind", "")) == KIND_DEFENSE and bool(ctx.get("outside_leash", false)):
		return {
			"id": "m3_station",
			"label": "ВЕРНИСЬ К СТАНЦИИ",
			"short_label": "СТАНЦ.",
			"kind": "urgent",
			"world_xz": ctx.get("station_door_xz", stage.get("target_xz", Vector2.ZERO)) as Vector2,
			"priority": 0,
		}
	var target_xz: Vector2 = stage.get("target_xz", Vector2.ZERO)
	if bool(stage.get("track_worm", false)) and bool(ctx.get("has_nearest_worm", false)):
		target_xz = ctx.get("nearest_worm_xz", target_xz) as Vector2
	return {
		"id": String(stage.get("id", "story_target")),
		"label": String(stage.get("nav_label", "Цель")),
		"short_label": String(stage.get("nav_short", "ЦЕЛЬ")),
		"kind": String(stage.get("nav_kind", "objective")),
		"world_xz": target_xz,
		"priority": 0,
	}


static func _step_inspect_stage(
	state: Dictionary,
	stage: Dictionary,
	buggy_xz: Vector2,
	speed: float,
	use_held: bool,
	dt: float
) -> Dictionary:
	var target_xz: Vector2 = stage.get("target_xz", Vector2.ZERO)
	var radius := float(stage.get("radius", DEFAULT_INSPECT_RADIUS))
	var hold_sec := maxf(float(stage.get("hold_sec", DEFAULT_HOLD_SEC)), 0.1)
	var idle_prompt := String(stage.get("prompt_code", PROMPT_INSPECT_HOLD))
	var in_range := buggy_xz.distance_to(target_xz) <= radius
	var wait_release := bool(state.get("wait_release", false))

	if not in_range:
		state["hold_t"] = 0.0
		return {
			"prompt_code": "",
			"inspect_state": INSPECT_STATE_ACTIVE,
			"progress": 0.0,
			"completed": false,
		}

	if wait_release:
		state["hold_t"] = 0.0
		return {
			"prompt_code": PROMPT_RELEASE_USE,
			"inspect_state": INSPECT_STATE_ACTIVE,
			"progress": 0.0,
			"completed": false,
		}

	if speed > SAFE_SPEED:
		state["hold_t"] = 0.0
		return {
			"prompt_code": PROMPT_STOP_TO_INSPECT,
			"inspect_state": INSPECT_STATE_ACTIVE,
			"progress": 0.0,
			"completed": false,
		}

	if not use_held:
		state["hold_t"] = 0.0
		return {
			"prompt_code": idle_prompt,
			"inspect_state": INSPECT_STATE_ACTIVE,
			"progress": 0.0,
			"completed": false,
		}

	var hold_t := float(state.get("hold_t", 0.0)) + dt
	state["hold_t"] = hold_t
	var progress := clampf(hold_t / hold_sec, 0.0, 1.0)
	return {
		"prompt_code": PROMPT_INSPECTING,
		"inspect_state": INSPECT_STATE_SCANNING,
		"progress": progress,
		"completed": hold_t >= hold_sec,
	}


static func _resolve_objective(stage: Dictionary, ctx: Dictionary) -> String:
	var kind := String(stage.get("kind", ""))
	if kind == KIND_BOMB and String(ctx.get("bomb_state", "")) == BombRules.STATE_ARMED:
		return "БЕГИ ИЗ ЗОНЫ ВЗРЫВА!"
	return String(stage.get("objective", ""))


static func _empty_step_result(total: int) -> Dictionary:
	return {
		"active": false,
		"stage_id": "",
		"kind": "",
		"step_num": total,
		"steps_total": total,
		"completed_stage_id": "",
		"entered_stage_id": "",
		"entered_beat": "",
		"mission_done": false,
		"progress": 0.0,
		"prompt_code": "",
		"inspect_id": "",
		"inspect_state": INSPECT_STATE_HIDDEN,
		"objective": "",
	}


static func _build_m1_stages() -> Array[Dictionary]:
	return [
		{
			"id": "m1_meet_val",
			"kind": KIND_APPROACH,
			"target_xz": WorldRules.M1_VAL_INSPECT_XZ,
			"radius": DEFAULT_APPROACH_RADIUS,
			"inspect_id": "m1_val",
			"objective": "Подъедь к фермеру Вэлу у ворот ранчо",
			"nav_label": "Фермер Вэл",
			"nav_short": "ВЭЛ",
			"nav_kind": "objective",
			"on_enter_beat": "m1_arrival",
		},
		{
			"id": "m1_probe_scan1",
			"kind": KIND_INSPECT,
			"target_xz": WorldRules.M1_PROBE_XZ,
			"radius": DEFAULT_INSPECT_RADIUS,
			"hold_sec": 1.35,
			"prompt_code": "inspect_probe",
			"inspect_id": "m1_probe",
			"objective": "Осмотри жёлтый зонд у северной воронки [E]",
			"nav_label": "Зонд у воронки",
			"nav_short": "ЗОНД",
			"nav_kind": "objective",
			"on_enter_beat": "m1_val_briefing",
		},
		{
			"id": "m1_probe_scan2",
			"kind": KIND_INSPECT,
			"target_xz": WorldRules.M1_PROBE_XZ,
			"radius": DEFAULT_INSPECT_RADIUS,
			"hold_sec": 1.45,
			"prompt_code": "inspect_probe_deep",
			"inspect_id": "m1_probe",
			"objective": "Проверь маркировку корпуса зонда вплотную [E]",
			"nav_label": "Маркировка зонда",
			"nav_short": "ЗОНД",
			"nav_kind": "objective",
			"on_enter_beat": "m1_probe_bones",
		},
		{
			"id": "m1_combat",
			"kind": KIND_COMBAT,
			"target_xz": WorldRules.M1_FUNNEL_XZ,
			"track_worm": true,
			"inspect_id": "",
			"objective": "Уничтожь грабоидов у воронки",
			"nav_label": "Воронка / цели",
			"nav_short": "ЦЕЛЬ",
			"nav_kind": "objective",
			"on_enter_beat": "m1_probe_activated",
		},
		{
			"id": "m1_return_val",
			"kind": KIND_APPROACH,
			"target_xz": WorldRules.M1_VAL_INSPECT_XZ,
			"radius": DEFAULT_APPROACH_RADIUS,
			"inspect_id": "m1_val",
			"objective": "Вернись к фермеру Вэлу и доложи обстановку",
			"nav_label": "Ворота ранчо",
			"nav_short": "ОТЧЁТ",
			"nav_kind": "return",
			"on_enter_beat": "m1_worms_cleared",
		},
		{
			"id": "m1_team_report",
			"kind": KIND_DIALOG,
			"target_xz": WorldRules.M1_VAL_INSPECT_XZ,
			"inspect_id": "",
			"max_wait_sec": DIALOG_MAX_WAIT_SEC,
			"objective": "Доложи Вэлу и свяжись с командой PSS",
			"nav_label": "Ворота ранчо",
			"nav_short": "РАДИО",
			"nav_kind": "return",
			"on_enter_beat": "m1_report_val",
		},
	]


static func _build_m2_stages() -> Array[Dictionary]:
	var relay_xz := WorldRules.m2_relay_xz()
	return [
		{
			"id": "m2_inspect_relay",
			"kind": KIND_INSPECT,
			"target_xz": relay_xz,
			"radius": 5.0,
			"hold_sec": 1.35,
			"prompt_code": "inspect_relay",
			"inspect_id": "m2_relay",
			"objective": "Осмотри ретранслятор «ГеоТек» у входа в грот [E]",
			"nav_label": "Ретранслятор",
			"nav_short": "ЗОНД",
			"nav_kind": "objective",
			"on_enter_beat": "m2_start",
		},
		{
			"id": "m2_clear_guards",
			"kind": KIND_COMBAT,
			"target_xz": WorldRules.ZONE_CANYON_EAST_XZ,
			"track_worm": true,
			"inspect_id": "",
			"objective": "Отбей стражей кладки у грота",
			"nav_label": "Стражи кладки",
			"nav_short": "БОЙ",
			"nav_kind": "objective",
			"on_enter_beat": "m2_relay_alarm",
		},
		{
			"id": "m2_plant_bomb",
			"kind": KIND_BOMB,
			"target_xz": WorldRules.ZONE_CANYON_EAST_XZ,
			"inspect_id": "",
			"objective": "Установи заряд [E] у свода грота и отъедь",
			"nav_label": "Кладка у грота",
			"nav_short": "БОМБА",
			"nav_kind": "objective",
			"on_enter_beat": "m2_guards_down",
		},
		{
			"id": "m2_post_scan",
			"kind": KIND_INSPECT,
			"target_xz": relay_xz,
			"radius": 5.0,
			"hold_sec": 1.35,
			"prompt_code": "inspect_relay_scan",
			"inspect_id": "m2_relay",
			"objective": "Считай аварийный импульс уцелевшего ретранслятора [E]",
			"nav_label": "Уцелевший маяк",
			"nav_short": "СКАН",
			"nav_kind": "objective",
			"on_enter_beat": "m2_after_blast",
		},
	]


static func _build_m3_stages() -> Array[Dictionary]:
	var term_xz := WorldRules.m3_terminal_xz()
	var door_xz := WorldRules.ZONE_SALT_FLATS_XZ + Vector2(0.0, -4.55)
	return [
		{
			"id": "m3_activate_terminal",
			"kind": KIND_INSPECT,
			"target_xz": term_xz,
			"radius": 5.0,
			"hold_sec": 1.35,
			"prompt_code": "inspect_m3_terminal_start",
			"inspect_id": "m3_terminal",
			"objective": "Включи глушилку на терминале бункера [E]",
			"nav_label": "Терминал PSS",
			"nav_short": "ПУСК",
			"nav_kind": "objective",
			"on_enter_beat": "m3_arrival",
		},
		{
			"id": "m3_defend_waves",
			"kind": KIND_DEFENSE,
			"target_xz": door_xz,
			"track_worm": true,
			"inspect_id": "",
			"objective": "Защити станцию от 3 волн грабоидов",
			"nav_label": "Станция PSS",
			"nav_short": "PSS",
			"nav_kind": "objective",
			"on_enter_beat": "m3_start",
		},
		{
			"id": "m3_collect_logs",
			"kind": KIND_INSPECT,
			"target_xz": term_xz,
			"radius": 5.0,
			"hold_sec": 1.35,
			"prompt_code": "inspect_m3_terminal_logs",
			"inspect_id": "m3_terminal",
			"objective": "Забери логи и радар на терминале [E]",
			"nav_label": "Терминал логов",
			"nav_short": "ЛОГИ",
			"nav_kind": "objective",
			"on_enter_beat": "m3_waves_cleared",
		},
		{
			"id": "m3_debrief",
			"kind": KIND_DIALOG,
			"target_xz": door_xz,
			"inspect_id": "",
			"max_wait_sec": DIALOG_MAX_WAIT_SEC,
			"objective": "Расшифровка данных «ГеоТек» по рации",
			"nav_label": "Станция PSS",
			"nav_short": "РАДИО",
			"nav_kind": "return",
			"on_enter_beat": "m3_debrief",
		},
	]


static func _build_m4_stages() -> Array[Dictionary]:
	return [
		{
			"id": "m4_inspect_recon",
			"kind": KIND_INSPECT,
			"target_xz": WorldRules.M4_RECON_XZ,
			"radius": 4.8,
			"hold_sec": 1.35,
			"prompt_code": "inspect_m4_recon",
			"inspect_id": "m4_recon",
			"objective": "Осмотри химпробы «ГеоТек» у входа [E]",
			"nav_label": "Химпробы «ГеоТек»",
			"nav_short": "ПРОБЫ",
			"nav_kind": "objective",
			"on_enter_beat": "m4_arrival",
		},
		{
			"id": "m4_bombs_assault",
			"kind": KIND_BOMB,
			"target_xz": WorldRules.M4_BOMB_A_XZ,
			"escape_xz": WorldRules.M4_ESCAPE_XZ,
			"escape_label": "ВЫЕЗД ИЗ КАНЬОНА",
			"escape_short": "ВЫХОД!",
			"inspect_id": "",
			"objective": "Заложи заряды A и B [E] (держись на скалах)",
			"nav_label": "Заряд A",
			"nav_short": "A",
			"nav_kind": "objective",
			"on_enter_beat": "m4_recon_done",
		},
		{
			"id": "m4_inspect_breach",
			"kind": KIND_INSPECT,
			"target_xz": WorldRules.M4_BREACH_XZ,
			"radius": 5.4,
			"hold_sec": 1.0,
			"prompt_code": "inspect_m4_breach",
			"inspect_id": "m4_breach",
			"objective": "Осмотри пробитый проход к северу [E]",
			"nav_label": "Проход к шахте",
			"nav_short": "ПРОХОД",
			"nav_kind": "objective",
			"on_enter_beat": "m4_breach_clear",
		},
		{
			"id": "m4_intercept",
			"kind": KIND_DIALOG,
			"target_xz": WorldRules.M4_BREACH_XZ,
			"inspect_id": "",
			"max_wait_sec": DIALOG_MAX_WAIT_SEC,
			"objective": "Доложи Эрлу и проверь перехват канала",
			"nav_label": "Проход к шахте",
			"nav_short": "РАДИО",
			"nav_kind": "return",
			"on_enter_beat": "m4_victory",
		},
	]
