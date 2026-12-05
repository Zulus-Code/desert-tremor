class_name GameMenu
extends CanvasLayer
## Player-facing start, pause, controls & victory overlay (with optional --dev launcher).

signal action_triggered(action: Dictionary)

const HINT_KBM := "W/S или ↑/↓ — выбор  ·  Enter / Пробел / Клик — запуск  ·  Esc — пауза / назад"
const HINT_PAD := "LS / D-Pad — выбор  ·  A — запуск  ·  B / Start — пауза / назад"
const NET_CONFIG_PATH := "user://net.cfg"

var rules := MenuRules.new()

var _root: Control
var _panel: PanelContainer
var _status_label: Label
var _buttons_box: VBoxContainer
var _hint_label: Label
var _buttons: Array[Button] = []
var _device := "kbm"
var _net_box: VBoxContainer
var _addr_edit: LineEdit
var _name_edit: LineEdit
var _relay_edit: LineEdit

var _style_normal: StyleBoxFlat
var _style_primary: StyleBoxFlat
var _style_selected: StyleBoxFlat


func _ready() -> void:
	layer = 20
	if "--dev" in OS.get_cmdline_user_args() or "--dev" in OS.get_cmdline_args():
		rules.dev_mode = true
	_init_styles()
	_build_ui()
	_rebuild_buttons()
	_sync_visibility()


func set_dev_mode(enabled: bool) -> void:
	rules.dev_mode = enabled
	_rebuild_buttons()


func handle_back() -> bool:
	if not rules.is_open:
		return false
	if rules.subpage == "controls":
		rules.subpage = ""
		rules.selected_index = 0
		_rebuild_buttons()
		_sync_visibility()
		return true
	if rules.subpage == "earl_shop":
		rules.subpage = "contract_board"
		rules.selected_index = 0
		_rebuild_buttons()
		_sync_visibility()
		return true
	if rules.subpage == "contract_board":
		_emit_action(rules.activate_entry(maxi(0, rules.build_entries().size() - 1)))
		return true
	return false


func sync_contract_state(campaign: CampaignRules) -> void:
	if campaign == null:
		return
	rules.set_contract_state(
		campaign.get_contract_board(),
		campaign.credits,
		campaign.contracts_completed,
		campaign.last_contract_report,
		campaign.is_contract_mode(),
		campaign.earl_upgrades,
		campaign.last_cargo_sale
	)
	if rules.is_open:
		_rebuild_buttons()


func open_contract_board(campaign: CampaignRules, from_world: bool = false, status_text: String = "") -> void:
	sync_contract_state(campaign)
	rules.open_contract_board(from_world)
	_rebuild_buttons()
	set_status(status_text)
	_sync_visibility()


func is_open() -> bool:
	return rules.is_open


## True while a text field owns the keyboard, so W/S/Space must not drive the menu.
func is_text_editing() -> bool:
	var vp := get_viewport()
	if vp == null:
		return false
	var focus := vp.gui_get_focus_owner()
	return focus != null and (focus == _addr_edit or focus == _name_edit or focus == _relay_edit)


func get_join_address() -> String:
	return _addr_edit.text if _addr_edit != null else ""


func get_player_name() -> String:
	return _name_edit.text if _name_edit != null else ""


func get_relay_spec() -> String:
	return _relay_edit.text if _relay_edit != null else ""


## Remembers the last address and name between launches.
func save_net_fields() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("net", "address", get_join_address())
	cfg.set_value("net", "name", get_player_name())
	cfg.set_value("net", "relay", get_relay_spec())
	cfg.save(NET_CONFIG_PATH)


func enter_net() -> void:
	rules.enter_net()
	set_status("")
	_rebuild_buttons()
	_sync_visibility()


func leave_net(status_text: String = "", is_error: bool = false) -> void:
	rules.leave_net()
	_rebuild_buttons()
	set_status(status_text, is_error)
	_sync_visibility()


func set_status(text: String, is_error: bool = false) -> void:
	if _status_label == null:
		return
	_status_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.36) if is_error else Color(0.55, 0.92, 0.56))
	_status_label.text = text
	_status_label.visible = not text.is_empty()


func open_menu(status_text: String = "") -> void:
	rules.open_menu()
	_rebuild_buttons()
	set_status(status_text)
	_sync_visibility()


func open_victory(status_text: String = "") -> void:
	rules.open_victory()
	_rebuild_buttons()
	set_status(status_text)
	_sync_visibility()


func close_menu() -> void:
	rules.is_open = false
	_sync_visibility()


func toggle_menu(status_text: String = "") -> bool:
	var now_open := rules.toggle_menu()
	if now_open:
		_rebuild_buttons()
		set_status(status_text)
	_sync_visibility()
	return now_open


func mark_mission_started(mission_no: int, reset_campaign: bool = false) -> void:
	rules.start_mission_direct(mission_no, reset_campaign)
	set_status("")
	_sync_visibility()


func move_selection(delta: int) -> void:
	if not rules.is_open:
		return
	rules.move_selection(delta)
	_refresh_selection_visuals()


func activate_selected() -> void:
	if not rules.is_open:
		return
	_emit_action(rules.activate_selected())


func set_device_hint(device: String) -> void:
	if device == _device:
		return
	_device = device
	if _hint_label != null:
		_hint_label.text = HINT_PAD if _device == "gamepad" else HINT_KBM


func _init_styles() -> void:
	_style_normal = StyleBoxFlat.new()
	_style_normal.bg_color = Color(0.11, 0.12, 0.14, 0.88)
	_style_normal.border_color = Color(1.0, 1.0, 1.0, 0.16)
	_style_normal.set_border_width_all(1)
	_style_normal.set_corner_radius_all(6)
	_style_normal.content_margin_left = 14
	_style_normal.content_margin_right = 14
	_style_normal.content_margin_top = 8
	_style_normal.content_margin_bottom = 8

	_style_primary = _style_normal.duplicate() as StyleBoxFlat
	_style_primary.bg_color = Color(0.18, 0.15, 0.10, 0.94)
	_style_primary.border_color = Color(0.98, 0.72, 0.28, 0.45)

	_style_selected = _style_normal.duplicate() as StyleBoxFlat
	_style_selected.bg_color = Color(0.26, 0.21, 0.12, 0.98)
	_style_selected.border_color = Color(1.0, 0.78, 0.34, 0.95)
	_style_selected.set_border_width_all(2)


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "MenuRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var scrim := ColorRect.new()
	scrim.name = "Scrim"
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.03, 0.03, 0.04, 0.56)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(scrim)

	var center := CenterContainer.new()
	center.name = "MenuCenter"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	_root.add_child(center)

	_panel = PanelContainer.new()
	_panel.name = "MenuPanel"
	_panel.custom_minimum_size = Vector2(620.0, 0.0)
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.06, 0.07, 0.09, 0.92)
	card_style.border_color = Color(1.0, 0.76, 0.32, 0.42)
	card_style.set_border_width_all(2)
	card_style.set_corner_radius_all(10)
	card_style.content_margin_left = 26
	card_style.content_margin_right = 26
	card_style.content_margin_top = 22
	card_style.content_margin_bottom = 20
	_panel.add_theme_stylebox_override("panel", card_style)
	center.add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.name = "MenuContent"
	vbox.add_theme_constant_override("separation", 10)
	_panel.add_child(vbox)

	var title := Label.new()
	title.name = "TitleLabel"
	title.text = "ДРОЖЬ ПУСТЫНИ"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	title.add_theme_color_override("font_color", Color(1.0, 0.78, 0.34))
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.name = "SubtitleLabel"
	subtitle.text = "ЧАБОРЗ М-3 PSS · ОХОТА НА ШАИ-ХУЛУДА"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 14)
	subtitle.add_theme_color_override("font_color", Color(0.82, 0.80, 0.74))
	vbox.add_child(subtitle)

	_status_label = Label.new()
	_status_label.name = "StatusLabel"
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", 15)
	_status_label.add_theme_color_override("font_color", Color(0.55, 0.92, 0.56))
	_status_label.visible = false
	vbox.add_child(_status_label)

	var sep_top := HSeparator.new()
	sep_top.modulate = Color(1.0, 1.0, 1.0, 0.20)
	vbox.add_child(sep_top)

	_buttons_box = VBoxContainer.new()
	_buttons_box.name = "ButtonsBox"
	_buttons_box.add_theme_constant_override("separation", 8)
	vbox.add_child(_buttons_box)

	_build_net_fields(vbox)

	var sep_bottom := HSeparator.new()
	sep_bottom.modulate = Color(1.0, 1.0, 1.0, 0.16)
	vbox.add_child(sep_bottom)

	_hint_label = Label.new()
	_hint_label.name = "HintLabel"
	_hint_label.text = HINT_KBM
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.add_theme_font_size_override("font_size", 13)
	_hint_label.add_theme_color_override("font_color", Color(0.76, 0.74, 0.68))
	vbox.add_child(_hint_label)


func _build_net_fields(parent: VBoxContainer) -> void:
	_net_box = VBoxContainer.new()
	_net_box.name = "NetFields"
	_net_box.add_theme_constant_override("separation", 6)
	parent.add_child(_net_box)

	var cfg := ConfigFile.new()
	cfg.load(NET_CONFIG_PATH)
	var row1 := _make_net_row()
	_addr_edit = _make_net_field(
		row1,
		"Адрес хоста:",
		String(cfg.get_value("net", "address", "127.0.0.1:%d" % CoopRules.DEFAULT_PORT)),
		"IP или IP:порт хоста / relay",
		true
	)
	_name_edit = _make_net_field(row1, "Имя:", String(cfg.get_value("net", "name", "")), "Охотник", false)
	var row2 := _make_net_row()
	_relay_edit = _make_net_field(
		row2,
		"Relay (для хоста):",
		String(cfg.get_value("net", "relay", "")),
		"ключ@IP-сервера — пусто = без relay",
		true
	)


func _make_net_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_net_box.add_child(row)
	return row


func _make_net_field(row: HBoxContainer, caption: String, value: String, placeholder: String, expand: bool) -> LineEdit:
	var lbl := Label.new()
	lbl.text = caption
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(0.80, 0.78, 0.72))
	row.add_child(lbl)
	var edit := LineEdit.new()
	edit.text = value
	edit.placeholder_text = placeholder
	edit.max_length = 96
	edit.custom_minimum_size = Vector2(0.0 if expand else 130.0, 30.0)
	if expand:
		edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.text_submitted.connect(func(_t: String) -> void: edit.release_focus())
	row.add_child(edit)
	return edit


func _rebuild_buttons() -> void:
	if _buttons_box == null:
		return
	for child in _buttons_box.get_children():
		child.queue_free()
	_buttons.clear()

	if rules.subpage == "controls":
		_buttons_box.add_child(_build_controls_card())
	elif rules.subpage == "contract_board":
		_buttons_box.add_child(_build_contract_board_header())
	elif rules.subpage == "earl_shop":
		_buttons_box.add_child(_build_earl_shop_header())
	if _panel != null:
		var wide := rules.subpage == "contract_board" or rules.subpage == "earl_shop"
		_panel.custom_minimum_size = Vector2(700.0, 0.0) if wide else Vector2(620.0, 0.0)

	var entries := rules.build_entries()
	var added_test_header := false
	var added_net_header := false
	for i in entries.size():
		var entry := entries[i]
		var kind := String(entry["kind"])
		if kind.begins_with("net_") and not added_net_header:
			added_net_header = true
			var net_header := Label.new()
			net_header.text = "СЕТЕВАЯ ОХОТА (ДО %d ИГРОКОВ)" % CoopRules.MAX_PLAYERS
			net_header.add_theme_font_size_override("font_size", 12)
			net_header.add_theme_color_override("font_color", Color(0.45, 0.92, 0.90, 0.90))
			_buttons_box.add_child(net_header)
		if kind == "test" and not added_test_header:
			added_test_header = true
			var header := Label.new()
			header.text = "ВЫБОР МИССИИ (ТЕСТ · --dev)"
			header.add_theme_font_size_override("font_size", 12)
			header.add_theme_color_override("font_color", Color(0.95, 0.74, 0.34, 0.90))
			_buttons_box.add_child(header)

		var btn := _create_entry_button(entry, i)
		_buttons_box.add_child(btn)
		_buttons.append(btn)

	if _net_box != null:
		_net_box.visible = rules.shows_net_fields()
	_refresh_selection_visuals()


func _build_controls_card() -> Control:
	var card := PanelContainer.new()
	card.name = "ControlsCard"
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.09, 0.10, 0.12, 0.92)
	st.border_color = Color(0.42, 0.78, 0.94, 0.35)
	st.set_border_width_all(1)
	st.set_corner_radius_all(8)
	st.content_margin_left = 16
	st.content_margin_right = 16
	st.content_margin_top = 12
	st.content_margin_bottom = 12
	card.add_theme_stylebox_override("panel", st)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	card.add_child(col)

	var sections: Array[Dictionary] = [
		{
			"title": "КЛАВИАТУРА И МЫШЬ",
			"color": Color(1.0, 0.84, 0.44),
			"lines": [
				"W A S D / Стрелки — вождение   ·   Shift — форсаж   ·   G — приманка",
				"ЛКМ / Пробел — огонь М2   ·   F / ПКМ — захват   ·   СКМ / Колесо — камера",
				"E — действие (заряд / доклад)   ·   M — карта   ·   Backspace — рестарт",
				"Q / Tab — пропустить реплику   ·   Enter — маршрут   ·   Esc — меню / назад",
			],
		},
		{
			"title": "ГЕЙМПАД",
			"color": Color(0.54, 0.88, 1.0),
			"lines": [
				"LT / RT и LS — тормоз, газ и руль   ·   RB — форсаж   ·   RS — обзор",
				"Y — огонь М2   ·   A — захват цели   ·   X — заряд   ·   D-Pad Вниз — приманка",
				"LB — карта   ·   B — пропустить / назад   ·   Back — рестарт   ·   Start — меню",
			],
		},
		{
			"title": "ПРАВИЛА «ДРОЖЬ ПУСТЫНИ»",
			"color": Color(0.58, 0.94, 0.62),
			"lines": [
				"Асфальт и скалы гасят шум. На песке снижайте скорость — иначе стая накроет.",
				"При тревоге сбросьте [G] приманку на песок и отъезжайте в сторону.",
			],
		},
	]

	for sec in sections:
		var hdr := Label.new()
		hdr.text = String(sec["title"])
		hdr.add_theme_font_size_override("font_size", 13)
		hdr.add_theme_color_override("font_color", sec["color"] as Color)
		col.add_child(hdr)
		for line in (sec["lines"] as Array):
			var lbl := Label.new()
			lbl.text = String(line)
			lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			lbl.add_theme_font_size_override("font_size", 13)
			lbl.add_theme_color_override("font_color", Color(0.88, 0.87, 0.82))
			col.add_child(lbl)

	return card


func _build_contract_board_header() -> Control:
	var card := PanelContainer.new()
	card.name = "ContractBoardHeader"
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.08, 0.11, 0.14, 0.96)
	st.border_color = Color(0.40, 0.86, 0.84, 0.55)
	st.set_border_width_all(1)
	st.set_corner_radius_all(8)
	st.content_margin_left = 16
	st.content_margin_right = 16
	st.content_margin_top = 12
	st.content_margin_bottom = 12
	card.add_theme_stylebox_override("panel", st)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	card.add_child(col)

	var top_row := HBoxContainer.new()
	col.add_child(top_row)

	var hdr := Label.new()
	hdr.text = "ДОСКА ЗАКАЗОВ PSS · ГАРАЖ"
	hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_theme_font_size_override("font_size", 15)
	hdr.add_theme_color_override("font_color", Color(0.45, 0.92, 0.90))
	top_row.add_child(hdr)

	var bank_lbl := Label.new()
	bank_lbl.name = "ContractCreditsLabel"
	bank_lbl.text = "Счёт: %d кр.  ·  Закрыто: %d" % [rules.credits, rules.contracts_completed]
	bank_lbl.add_theme_font_size_override("font_size", 14)
	bank_lbl.add_theme_color_override("font_color", Color(1.0, 0.84, 0.36))
	top_row.add_child(bank_lbl)

	if not rules.last_contract_report.is_empty():
		var rep := rules.last_contract_report
		var rep_lbl := Label.new()
		rep_lbl.name = "ContractReportLabel"
		rep_lbl.text = "Отчёт принят: %s (%s) · +%d кр." % [
			String(rep.get("title", "Контракт")),
			String(rep.get("zone_title", "")),
			int(rep.get("reward", 0)),
		]
		rep_lbl.add_theme_font_size_override("font_size", 13)
		rep_lbl.add_theme_color_override("font_color", Color(0.42, 0.96, 0.56))
		col.add_child(rep_lbl)

	var sub_lbl := Label.new()
	sub_lbl.text = "Выберите заказ (сложность: зелёный / жёлтый / красный). Возврат в Гараж PSS закрывает отчёт."
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_lbl.add_theme_font_size_override("font_size", 12)
	sub_lbl.add_theme_color_override("font_color", Color(0.80, 0.82, 0.78))
	col.add_child(sub_lbl)
	return card


func _build_earl_shop_header() -> Control:
	var card := PanelContainer.new()
	card.name = "EarlShopHeader"
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.11, 0.10, 0.08, 0.96)
	st.border_color = Color(1.0, 0.78, 0.30, 0.55)
	st.set_border_width_all(1)
	st.set_corner_radius_all(8)
	st.content_margin_left = 16
	st.content_margin_right = 16
	st.content_margin_top = 12
	st.content_margin_bottom = 12
	card.add_theme_stylebox_override("panel", st)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	card.add_child(col)

	var top_row := HBoxContainer.new()
	col.add_child(top_row)

	var hdr := Label.new()
	hdr.text = "МАСТЕРСКАЯ ЭРЛА · ГАРАЖ PSS"
	hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_theme_font_size_override("font_size", 15)
	hdr.add_theme_color_override("font_color", Color(1.0, 0.82, 0.34))
	top_row.add_child(hdr)

	var bank_lbl := Label.new()
	bank_lbl.name = "ShopCreditsLabel"
	bank_lbl.text = "Баланс: %d кр." % rules.credits
	bank_lbl.add_theme_font_size_override("font_size", 14)
	bank_lbl.add_theme_color_override("font_color", Color(0.48, 0.96, 0.62))
	top_row.add_child(bank_lbl)

	if not rules.last_cargo_sale.is_empty():
		var sale := rules.last_cargo_sale
		var sale_lbl := Label.new()
		sale_lbl.name = "LastCargoSaleLabel"
		sale_lbl.text = "Последний заезд: сдано трофеев %d · +%d кр." % [
			int(sale.get("items_sold", 0)),
			int(sale.get("earned", 0)),
		]
		sale_lbl.add_theme_font_size_override("font_size", 13)
		sale_lbl.add_theme_color_override("font_color", Color(0.56, 0.92, 0.88))
		col.add_child(sale_lbl)

	var sub_lbl := Label.new()
	sub_lbl.text = "«Привёз трофеи из пустыни? Потрать кредиты с умом — пока не порвали мосты.»"
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_lbl.add_theme_font_size_override("font_size", 12)
	sub_lbl.add_theme_color_override("font_color", Color(0.84, 0.80, 0.72))
	col.add_child(sub_lbl)
	return card


func _entry_label_color(kind: String, entry: Dictionary = {}) -> Color:
	var col := Color(0.95, 0.94, 0.90)
	if kind == "contract_accept":
		var diff := String(entry.get("difficulty", ContractRules.DIFF_GREEN))
		if diff == ContractRules.DIFF_RED:
			col = Color(1.0, 0.44, 0.34)
		elif diff == ContractRules.DIFF_YELLOW:
			col = Color(1.0, 0.84, 0.34)
		else:
			col = Color(0.45, 0.96, 0.58)
	elif kind == "earl_shop":
		col = Color(1.0, 0.80, 0.34)
	elif kind == "shop_buy":
		if bool(entry.get("owned", false)):
			col = Color(0.45, 0.96, 0.58)
		elif bool(entry.get("affordable", false)):
			col = Color(1.0, 0.84, 0.36)
		else:
			col = Color(0.72, 0.62, 0.56)
	elif kind == "contract_board" or kind == "net_host" or kind == "net_join" or kind == "net_leave":
		col = Color(0.45, 0.92, 0.90)
	elif kind == "contract_reroll" or kind == "shop_back" or kind == "controls":
		col = Color(0.56, 0.88, 1.0)
	elif kind == "freeroam_explore":
		col = Color(0.45, 0.96, 0.62)
	elif kind == "start_new" or kind == "resume":
		col = Color(1.0, 0.86, 0.48)
	elif kind == "quit":
		col = Color(0.95, 0.56, 0.50)
	return col


func _create_entry_button(entry: Dictionary, index: int) -> Button:
	var btn := Button.new()
	btn.name = "Btn_" + String(entry["id"])
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.custom_minimum_size = Vector2(520.0, 48.0)
	btn.flat = false

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_theme_constant_override("margin_left", 14)
	pad.add_theme_constant_override("margin_right", 14)
	pad.add_theme_constant_override("margin_top", 6)
	pad.add_theme_constant_override("margin_bottom", 6)
	btn.add_child(pad)

	var text_box := VBoxContainer.new()
	text_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_box.alignment = BoxContainer.ALIGNMENT_CENTER
	text_box.add_theme_constant_override("separation", 1)
	pad.add_child(text_box)

	var main_lbl := Label.new()
	main_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_lbl.text = String(entry["label"])
	main_lbl.add_theme_font_size_override("font_size", 17)
	var kind := String(entry["kind"])
	main_lbl.add_theme_color_override("font_color", _entry_label_color(kind, entry))
	text_box.add_child(main_lbl)

	var sub_text := String(entry.get("subtitle", ""))
	if not sub_text.is_empty():
		var sub_lbl := Label.new()
		sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sub_lbl.text = sub_text
		sub_lbl.add_theme_font_size_override("font_size", 12)
		sub_lbl.add_theme_color_override("font_color", Color(0.75, 0.74, 0.70))
		text_box.add_child(sub_lbl)

	btn.mouse_entered.connect(_on_button_hovered.bind(index))
	btn.pressed.connect(_on_button_pressed.bind(index))
	return btn


func _refresh_selection_visuals() -> void:
	var entries := rules.build_entries()
	for i in _buttons.size():
		var btn := _buttons[i]
		var kind := String(entries[i]["kind"]) if i < entries.size() else "test"
		var base_style := _style_primary if (kind == "start_new" or kind == "resume") else _style_normal
		var active_style := _style_selected if i == rules.selected_index else base_style
		btn.add_theme_stylebox_override("normal", active_style)
		btn.add_theme_stylebox_override("hover", _style_selected)
		btn.add_theme_stylebox_override("pressed", _style_selected)


func _on_button_hovered(index: int) -> void:
	rules.set_selected_index(index)
	_refresh_selection_visuals()


func _on_button_pressed(index: int) -> void:
	_emit_action(rules.activate_entry(index))


func _emit_action(action: Dictionary) -> void:
	var kind := String(action.get("action", "none"))
	if kind == "none":
		return
	if kind == "subpage":
		_rebuild_buttons()
		_sync_visibility()
		return
	if kind == "main_menu":
		_rebuild_buttons()
		set_status("")
	_sync_visibility()
	action_triggered.emit(action)


func _sync_visibility() -> void:
	visible = rules.is_open
	if _root != null:
		_root.visible = rules.is_open
		_root.mouse_filter = Control.MOUSE_FILTER_STOP if rules.is_open else Control.MOUSE_FILTER_IGNORE
