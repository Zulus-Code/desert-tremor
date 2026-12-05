class_name MenuRules
extends RefCounted
## Pure state machine for the player-facing start/pause/victory menu and optional --dev mission launcher.

const MISSION_COUNT := 6
const _RESUME_ACTIONS := {
	"resume": "resume",
	"freeroam_explore": "explore_freeroam",
	"restart_checkpoint": "restart_checkpoint",
}

## Доска заказов открывается:
## 1) После победы в Миссии 6 (freeroam / campaign_won) пунктом меню «Доска заказов PSS»;
## 2) Непосредственно у площадки Гаража PSS в мире клавишей [E] (также в --dev меню),
##    при этом индексы корневого (5), победного (4) и паузы активной кампании (8) из #15 не меняются.
var is_open := true
var has_active_mission := false
var active_mission_no := 1
var selected_index := 0
var campaign_won := false
var victory_screen := false
var dev_mode := false
var subpage := ""
var net_active := false
var board_contracts: Array[Dictionary] = []
var credits := 0
var contracts_completed := 0
var last_contract_report: Dictionary = {}
var earl_upgrades: Dictionary = {}
var last_cargo_sale: Dictionary = {}
var in_contract := false
var _opened_board_from_world := false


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


func build_entries(allow_debug: bool = dev_mode) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if subpage == "controls":
		entries.append({
			"id": "controls_back",
			"kind": "controls_back",
			"mission_no": active_mission_no,
			"label": "Назад",
			"subtitle": "Вернуться в меню",
		})
		return entries

	if subpage == "contract_board":
		if board_contracts.is_empty():
			board_contracts = ContractRules.generate_board(2301)
		for i in board_contracts.size():
			var c := board_contracts[i]
			var mods: Array = c.get("modifier_titles", [])
			var mod_txt := ", ".join(mods) if not mods.is_empty() else "Стандарт"
			entries.append({
				"id": "contract_%d" % i,
				"kind": "contract_accept",
				"contract_idx": i,
				"contract": c,
				"mission_no": active_mission_no,
				"difficulty": String(c.get("difficulty", ContractRules.DIFF_GREEN)),
				"reward": int(c.get("reward", 0)),
				"label": "[%s] %s · %s (+%d кр.)" % [
					String(c.get("difficulty_title", "")),
					String(c.get("archetype_title", "")),
					String(c.get("zone_short", "")),
					int(c.get("reward", 0)),
				],
				"subtitle": "%s · %d м · Мод.: %s" % [
					String(c.get("zone_title", "")),
					int(c.get("distance_m", 0)),
					mod_txt,
				],
			})
		entries.append({
			"id": "contract_reroll",
			"kind": "contract_reroll",
			"mission_no": active_mission_no,
			"label": "Обновить доску заказов",
			"subtitle": "Запросить 3 новых контракта PSS",
		})
		entries.append({
			"id": "earl_shop",
			"kind": "earl_shop",
			"mission_no": active_mission_no,
			"label": "Мастерская Эрла (%d кр.)" % credits,
			"subtitle": "Багажник +40 кг, тихий протектор, турбина и БК турели за трофеи",
		})
		entries.append({
			"id": "contract_back",
			"kind": "contract_back",
			"mission_no": active_mission_no,
			"label": "Назад",
			"subtitle": "Вернуться в гараж" if _opened_board_from_world else "Вернуться в меню",
		})
		return entries
	if subpage == "earl_shop":
		return _build_shop_entries()
	if victory_screen:
		entries.append({
			"id": "explore_freeroam",
			"kind": "freeroam_explore",
			"mission_no": MISSION_COUNT,
			"label": "Свободная езда по тихой долине",
			"subtitle": "Долина зачищена на 100% — осмотреть места всех 6 операций",
		})
		entries.append({
			"id": "start_new",
			"kind": "start_new",
			"mission_no": 1,
			"label": "Начать новую кампанию",
			"subtitle": "Пройти путь от Гаража PSS с начала",
		})
	elif has_active_mission:
		var res_label := "Продолжить свободную езду" if campaign_won else "Продолжить"
		var res_sub := "Долина чиста на 100% — вернуться за руль" if campaign_won else "Вернуться за руль без сброса прогресса"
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
		if not net_active and (campaign_won or in_contract):
			entries.append({
				"id": "contract_board",
				"kind": "contract_board",
				"mission_no": active_mission_no,
				"label": "Доска заказов PSS",
				"subtitle": "Выбрать контракт на выезд · Счёт: %d кр." % credits,
			})
		if not net_active:
			if not campaign_won and not in_contract:
				entries.append({
					"id": "restart_checkpoint",
					"kind": "restart_checkpoint",
					"mission_no": active_mission_no,
					"label": "Перезапустить этап",
					"subtitle": "Вернуться к контрольной точке с полной бронёй",
				})
			entries.append({
				"id": "start_new",
				"kind": "start_new",
				"mission_no": 1,
				"label": "Начать кампанию заново",
				"subtitle": "Сбросить прогресс и стартовать из Гаража PSS",
			})
	else:
		entries.append({
			"id": "start_new",
			"kind": "start_new",
			"mission_no": 1,
			"label": "Начать игру",
			"subtitle": "От Гаража PSS через 6 секторов долины Перфекшн",
		})

	if net_active:
		# Campaign launches would fight the shared hunt; leaving the session comes right after resume.
		_append_net_entries(entries)

	entries.append({
		"id": "controls",
		"kind": "controls",
		"mission_no": active_mission_no,
		"label": "Управление",
		"subtitle": "Клавиатура + мышь, геймпад и правила «Тремор»",
	})
	if has_active_mission and not victory_screen and not net_active:
		entries.append({
			"id": "main_menu",
			"kind": "main_menu",
			"mission_no": 1,
			"label": "В главное меню",
			"subtitle": "Завершить текущий выезд",
		})
	if not net_active:
		_append_net_entries(entries)

	if allow_debug and not net_active:
		if not (has_active_mission and (campaign_won or in_contract)):
			entries.append({
				"id": "contract_board",
				"kind": "contract_board",
				"mission_no": active_mission_no,
				"label": "Доска заказов PSS (тест)",
				"subtitle": "3 детерминированных контракта · Счёт: %d кр." % credits,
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
	entries.append({
		"id": "quit",
		"kind": "quit",
		"mission_no": 0,
		"label": "Выход из игры",
		"subtitle": "Закрыть «Дрожь пустыни»",
	})
	return entries


func _build_shop_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for item in CargoRules.get_shop_catalog():
		var uid := String(item["id"])
		var price := int(item["price"])
		var owned := bool(earl_upgrades.get(uid, false))
		var affordable := credits >= price
		var lbl := "[УСТАНОВЛЕНО] %s" % String(item["title"]) if owned else "%s — %d кр." % [String(item["title"]), price]
		var sub := "Установлено на багги · %s" % String(item["subtitle"]) if owned else String(item["subtitle"])
		if not owned and not affordable:
			sub = "Нужно %d кр. · %s" % [price, String(item["subtitle"])]
		entries.append({
			"id": "shop_" + uid,
			"kind": "shop_buy",
			"upgrade_id": uid,
			"price": price,
			"owned": owned,
			"affordable": affordable,
			"mission_no": active_mission_no,
			"label": lbl,
			"subtitle": sub,
		})
	entries.append({
		"id": "shop_back",
		"kind": "shop_back",
		"mission_no": active_mission_no,
		"label": "Назад к доске заказов",
		"subtitle": "Вернуться на доску PSS",
	})
	return entries


## Net connection fields are shown only on root menu pages that expose Host/Join buttons.
func shows_net_fields() -> bool:
	return not net_active and subpage == "" and not victory_screen


## Main poster backdrop is shown exclusively on boot/main menu, never on in-game pause/victory.
func is_title_mode() -> bool:
	return is_open and not has_active_mission and not net_active and not victory_screen


## Symbolic surface mode used by GameMenu layout/chrome switching and unit tests.
func menu_surface_mode() -> String:
	if not is_open:
		return "closed"
	if subpage == "controls":
		return "controls"
	if subpage == "earl_shop":
		return "shop"
	if subpage == "contract_board":
		return "board"
	if victory_screen:
		return "victory"
	if is_title_mode():
		return "title"
	return "pause"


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
	subpage = ""
	is_open = false
	selected_index = 0


## Back to the boot menu after leaving or losing a session.
func leave_net() -> void:
	net_active = false
	has_active_mission = false
	is_open = true
	victory_screen = false
	subpage = ""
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


func set_contract_state(
	contracts: Array[Dictionary],
	cur_credits: int,
	completed_cnt: int,
	report: Dictionary,
	contract_active: bool,
	upgrades: Dictionary = {},
	cargo_sale: Dictionary = {}
) -> void:
	board_contracts = contracts.duplicate(true)
	credits = cur_credits
	contracts_completed = completed_cnt
	last_contract_report = report.duplicate(true)
	in_contract = contract_active
	earl_upgrades = upgrades.duplicate()
	last_cargo_sale = cargo_sale.duplicate()


func open_contract_board(from_world: bool = false) -> void:
	is_open = true
	victory_screen = false
	subpage = "contract_board"
	_opened_board_from_world = from_world
	selected_index = 0


func open_menu() -> void:
	is_open = true
	victory_screen = false
	subpage = ""
	_opened_board_from_world = false
	selected_index = 0


func open_victory() -> void:
	is_open = true
	has_active_mission = true
	campaign_won = true
	victory_screen = true
	subpage = ""
	_opened_board_from_world = false
	selected_index = 0


func set_campaign_won(won: bool) -> void:
	campaign_won = won
	if not won:
		victory_screen = false


func return_to_main_menu() -> void:
	is_open = true
	has_active_mission = false
	active_mission_no = 1
	campaign_won = false
	in_contract = false
	victory_screen = false
	subpage = ""
	_opened_board_from_world = false
	selected_index = 0


func toggle_menu() -> bool:
	if not is_open:
		open_menu()
		return is_open
	if subpage == "controls":
		subpage = ""
		selected_index = 0
		return is_open
	if subpage == "earl_shop":
		subpage = "contract_board"
		selected_index = 0
		return is_open
	if subpage == "contract_board":
		subpage = ""
		selected_index = 0
		if _opened_board_from_world and has_active_mission:
			_opened_board_from_world = false
			is_open = false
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
	subpage = ""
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
	var chosen := entries[clampi(index, 0, entries.size() - 1)]
	var kind := String(chosen["kind"])
	if _RESUME_ACTIONS.has(kind):
		is_open = false
		victory_screen = false
		return {
			"action": String(_RESUME_ACTIONS[kind]),
			"mission_no": active_mission_no,
			"reset_upgrades": false,
		}
	if kind.begins_with("contract_") or kind == "earl_shop" or kind.begins_with("shop_"):
		return _activate_garage_entry(kind, chosen)
	if kind == "controls" or kind == "controls_back":
		subpage = "controls" if kind == "controls" else ""
		selected_index = 0
		return {"action": "subpage", "subpage": subpage}
	if kind == "main_menu":
		return_to_main_menu()
		return {"action": "main_menu"}
	if kind == "quit":
		return {"action": "quit"}
	if kind == "net_host" or kind == "net_join" or kind == "net_leave":
		return {"action": kind, "mission_no": active_mission_no, "reset_upgrades": false}
	var launch_mode := "campaign" if kind == "start_new" else "debug"
	return start_mission_direct(int(chosen["mission_no"]), true, launch_mode)


func _activate_garage_entry(kind: String, chosen: Dictionary) -> Dictionary:
	if kind == "contract_board" or kind == "earl_shop" or kind == "shop_back":
		if kind == "contract_board":
			_opened_board_from_world = false
		subpage = "earl_shop" if kind == "earl_shop" else "contract_board"
		selected_index = 0
		return {"action": "subpage", "subpage": subpage}
	if kind == "contract_back":
		var from_world := _opened_board_from_world
		_opened_board_from_world = false
		subpage = ""
		selected_index = 0
		if from_world and has_active_mission:
			is_open = false
			return {"action": "resume", "mission_no": active_mission_no, "reset_upgrades": false}
		return {"action": "subpage", "subpage": ""}
	if kind == "contract_reroll":
		return {"action": "reroll_contracts"}
	if kind == "shop_buy":
		return {"action": "buy_upgrade", "upgrade_id": String(chosen.get("upgrade_id", ""))}
	var c_dict := (chosen.get("contract", {}) as Dictionary).duplicate(true)
	is_open = false
	has_active_mission = true
	in_contract = true
	victory_screen = false
	subpage = ""
	_opened_board_from_world = false
	selected_index = 0
	return {"action": "start_contract", "contract": c_dict}
