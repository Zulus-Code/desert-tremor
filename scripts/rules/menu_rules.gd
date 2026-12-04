class_name MenuRules
extends RefCounted
## Pure state machine for the start/mission-select menu and campaign flow.

const MISSION_COUNT := 6

var is_open := true
var has_active_mission := false
var active_mission_no := 1
var selected_index := 0
var campaign_won := false
var victory_screen := false
var net_active := false


static func get_missions() -> Array[Dictionary]:
	return [
		{
			"no": 1,
			"title": "Пропавший скот",
			"subtitle": "Северное ранчо Вэла: тихо отследить нору грабоидов и воронку",
		},
		{
			"no": 2,
			"title": "Кладка в пещере",
			"subtitle": "Красный каньон: подрыв кладки у ретранслятора (+50% урон турели)",
		},
		{
			"no": 3,
			"title": "Сейсмостанция под угрозой",
			"subtitle": "Южная станция PSS: оборона двери от волн стаи (апгрейд радара)",
		},
		{
			"no": 4,
			"title": "Каньон",
			"subtitle": "Юго-западный каньон: кислотные стражи, скальный маршрут и две бомбы (броня багги)",
		},
		{
			"no": 5,
			"title": "Шахта «ГеоТек»",
			"subtitle": "Северо-западное плато: сбой радара, следы на песке и снос сейсмогенератора (x2 урон + форсаж)",
		},
		{
			"no": 6,
			"title": "Охота на матку",
			"subtitle": "Западный карьер: охрана, босс «Слепой роющий» (тишина + [G] приманка), подрыв логова и финал",
		},
	]


static func clamp_mission_no(mission_no: int) -> int:
	return clampi(mission_no, 1, MISSION_COUNT)


static func has_next_mission(mission_no: int) -> bool:
	return mission_no >= 1 and mission_no < MISSION_COUNT


static func next_mission_no(mission_no: int) -> int:
	if has_next_mission(mission_no):
		return mission_no + 1
	return 0


static func get_mission_info(mission_no: int) -> Dictionary:
	var target := clamp_mission_no(mission_no)
	for entry in get_missions():
		if int(entry["no"]) == target:
			return entry
	return {}


func build_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if victory_screen:
		entries.append({
			"id": "explore_freeroam",
			"kind": "freeroam_explore",
			"mission_no": MISSION_COUNT,
			"label": "Свободная езда по тихой долине",
			"subtitle": "Долина зачищена на 100% — осмотреть шрамы всех 6 секторов",
		})
	elif has_active_mission:
		var res_label := "Продолжить свободную езду (100%)" if campaign_won else ("Продолжить (Миссия %d)" % active_mission_no)
		var res_sub := "Долина полностью чиста — вернуться за руль" if campaign_won else "Вернуться в текущую миссию без сброса прогресса"
		if net_active:
			res_label = "Вернуться в сетевую охоту"
			res_sub = "Мир не на паузе — пока открыто меню, черви продолжают охоту"
		entries.append({
			"id": "resume",
			"kind": "resume",
			"mission_no": active_mission_no,
			"label": res_label,
			"subtitle": res_sub,
		})
	if net_active:
		# Campaign launches would fight the shared hunt; leaving the session comes first.
		_append_net_entries(entries)
		return entries
	entries.append({
		"id": "start_new",
		"kind": "start_new",
		"mission_no": 1,
		"label": "Начать кампанию (Гараж PSS)",
		"subtitle": "Единый мир без телепортов: от Гаража PSS до логова Матки в Западном карьере",
	})
	for mission_info in get_missions():
		var m_no := int(mission_info["no"])
		entries.append({
			"id": "test_%d" % m_no,
			"kind": "test",
			"mission_no": m_no,
			"label": "Миссия %d: %s" % [m_no, String(mission_info["title"])],
			"subtitle": String(mission_info["subtitle"]),
		})
	_append_net_entries(entries)
	return entries


func _append_net_entries(entries: Array[Dictionary]) -> void:
	if victory_screen:
		return
	if net_active:
		entries.append({
			"id": "net_leave",
			"kind": "net_leave",
			"mission_no": active_mission_no,
			"label": "Покинуть сетевую охоту",
			"subtitle": "Отключиться и вернуться в главное меню",
		})
		return
	entries.append({
		"id": "net_host",
		"kind": "net_host",
		"mission_no": active_mission_no,
		"label": "Сетевая охота: создать игру",
		"subtitle": "Вы — хост; с полем Relay — через ваш сервер, без проброса портов",
	})
	entries.append({
		"id": "net_join",
		"kind": "net_join",
		"mission_no": active_mission_no,
		"label": "Сетевая охота: подключиться",
		"subtitle": "Подключиться к хосту по адресу из поля ниже",
	})


## Session is live: the menu closes and Esc behaves like a pause toggle over the shared hunt.
func enter_net() -> void:
	net_active = true
	has_active_mission = true
	campaign_won = false
	victory_screen = false
	is_open = false
	selected_index = 0


## Back to the boot menu after leaving or losing a session.
func leave_net() -> void:
	net_active = false
	has_active_mission = false
	is_open = true
	victory_screen = false
	selected_index = 0


func move_selection(delta: int) -> int:
	var entries := build_entries()
	var count := entries.size()
	if count <= 0:
		selected_index = 0
		return 0
	selected_index = posmod(selected_index + delta, count)
	return selected_index


func set_selected_index(index: int) -> int:
	var entries := build_entries()
	if entries.is_empty():
		selected_index = 0
		return 0
	selected_index = clampi(index, 0, entries.size() - 1)
	return selected_index


func open_menu() -> void:
	is_open = true
	victory_screen = false
	selected_index = 0


func open_victory() -> void:
	is_open = true
	has_active_mission = true
	campaign_won = true
	victory_screen = true
	selected_index = 0


func set_campaign_won(won: bool) -> void:
	campaign_won = won
	if not won:
		victory_screen = false


func toggle_menu() -> bool:
	if not is_open:
		open_menu()
		return is_open
	# Stay in the menu when no mission has started yet so Esc cannot drop into empty desert.
	if has_active_mission:
		is_open = false
		victory_screen = false
	return is_open


func start_mission_direct(mission_no: int, reset_upgrades: bool = true, launch_mode: String = "debug") -> Dictionary:
	var target := clamp_mission_no(mission_no)
	is_open = false
	has_active_mission = true
	active_mission_no = target
	selected_index = 0
	if reset_upgrades:
		campaign_won = false
		victory_screen = false
	return {
		"action": "start_mission",
		"mission_no": target,
		"reset_upgrades": reset_upgrades,
		"mode": launch_mode,
	}


func advance_mission() -> Dictionary:
	if has_active_mission and has_next_mission(active_mission_no):
		return start_mission_direct(active_mission_no + 1, false, "campaign")
	return {
		"action": "none",
		"mission_no": active_mission_no,
		"reset_upgrades": false,
		"mode": "campaign",
	}


func activate_selected() -> Dictionary:
	return activate_entry(selected_index)


func activate_entry(index: int) -> Dictionary:
	var entries := build_entries()
	if entries.is_empty():
		return {"action": "none", "mission_no": active_mission_no, "reset_upgrades": false}
	var clamped := clampi(index, 0, entries.size() - 1)
	var chosen := entries[clamped]
	var kind := String(chosen["kind"])
	if kind == "resume":
		is_open = false
		victory_screen = false
		return {
			"action": "resume",
			"mission_no": active_mission_no,
			"reset_upgrades": false,
		}
	if kind == "freeroam_explore":
		is_open = false
		victory_screen = false
		return {
			"action": "explore_freeroam",
			"mission_no": active_mission_no,
			"reset_upgrades": false,
		}
	if kind == "net_host" or kind == "net_join" or kind == "net_leave":
		return {"action": kind, "mission_no": active_mission_no, "reset_upgrades": false}
	var launch_mode := "campaign" if kind == "start_new" else "debug"
	return start_mission_direct(int(chosen["mission_no"]), true, launch_mode)
