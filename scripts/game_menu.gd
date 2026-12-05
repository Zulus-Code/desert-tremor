class_name GameMenu
extends CanvasLayer
## Player-facing start, pause, controls & victory overlay (with optional --dev launcher).

signal action_triggered(action: Dictionary)

const HINT_KBM := "W/S или ↑/↓ — выбор  ·  Enter / Пробел / Клик — запуск  ·  Esc — пауза / назад"
const HINT_PAD := "LS / D-Pad — выбор  ·  A — запуск  ·  B / Start — пауза / назад"
const NET_CONFIG_PATH := "user://net.cfg"
const POSTER_PATH := "res://assets/ui/main_menu_poster.png"

var rules := MenuRules.new()

var _root: Control
var _poster_rect: TextureRect
var _poster_fx: Control
var _pause_scrim: ColorRect
var _dock: MarginContainer
var _left_spacer: Control
var _right_spacer: Control
var _panel: PanelContainer
var _card_style_hero: StyleBoxFlat
var _card_style_modal: StyleBoxFlat
var _badge_panel: PanelContainer
var _badge_style: StyleBoxFlat
var _badge_lbl: Label
var _title_lbl: Label
var _subtitle_lbl: Label
var _status_label: Label
var _buttons_scroll: ScrollContainer
var _buttons_box: VBoxContainer
var _hint_label: Label
var _buttons: Array[Button] = []
var _device := "kbm"
var _net_panel: PanelContainer
var _net_box: VBoxContainer
var _addr_edit: LineEdit
var _name_edit: LineEdit
var _relay_edit: LineEdit

var _style_normal: StyleBoxFlat
var _style_primary: StyleBoxFlat
var _style_selected: StyleBoxFlat
var _style_input_normal: StyleBoxFlat
var _style_input_focus: StyleBoxFlat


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
	_style_normal.bg_color = Color(0.08, 0.09, 0.12, 0.84)
	_style_normal.border_color = Color(1.0, 1.0, 1.0, 0.13)
	_style_normal.set_border_width_all(1)
	_style_normal.set_corner_radius_all(7)
	_style_normal.content_margin_left = 12
	_style_normal.content_margin_right = 12
	_style_normal.content_margin_top = 6
	_style_normal.content_margin_bottom = 6

	_style_primary = _style_normal.duplicate() as StyleBoxFlat
	_style_primary.bg_color = Color(0.16, 0.13, 0.08, 0.90)
	_style_primary.border_color = Color(1.0, 0.76, 0.30, 0.50)

	_style_selected = _style_normal.duplicate() as StyleBoxFlat
	_style_selected.bg_color = Color(0.24, 0.18, 0.09, 0.96)
	_style_selected.border_color = Color(1.0, 0.80, 0.34, 0.96)
	_style_selected.set_border_width_all(2)

	_card_style_hero = StyleBoxFlat.new()
	_card_style_hero.bg_color = Color(0.05, 0.06, 0.08, 0.80)
	_card_style_hero.border_color = Color(1.0, 0.78, 0.32, 0.45)
	_card_style_hero.set_border_width_all(1)
	_card_style_hero.border_width_left = 3
	_card_style_hero.set_corner_radius_all(12)
	_card_style_hero.content_margin_left = 22
	_card_style_hero.content_margin_right = 22
	_card_style_hero.content_margin_top = 18
	_card_style_hero.content_margin_bottom = 16

	_card_style_modal = _card_style_hero.duplicate() as StyleBoxFlat
	_card_style_modal.bg_color = Color(0.06, 0.07, 0.09, 0.94)
	_card_style_modal.set_border_width_all(2)
	_card_style_modal.content_margin_left = 24
	_card_style_modal.content_margin_right = 24
	_card_style_modal.content_margin_top = 18
	_card_style_modal.content_margin_bottom = 16

	_style_input_normal = StyleBoxFlat.new()
	_style_input_normal.bg_color = Color(0.04, 0.05, 0.07, 0.92)
	_style_input_normal.border_color = Color(0.45, 0.78, 0.82, 0.30)
	_style_input_normal.set_border_width_all(1)
	_style_input_normal.set_corner_radius_all(5)
	_style_input_normal.content_margin_left = 8
	_style_input_normal.content_margin_right = 8
	_style_input_normal.content_margin_top = 4
	_style_input_normal.content_margin_bottom = 4

	_style_input_focus = _style_input_normal.duplicate() as StyleBoxFlat
	_style_input_focus.border_color = Color(1.0, 0.80, 0.36, 0.92)


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "MenuRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	_build_poster_layers()

	_pause_scrim = ColorRect.new()
	_pause_scrim.name = "Scrim"
	_pause_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_scrim.color = Color(0.02, 0.03, 0.04, 0.62)
	_pause_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_pause_scrim)

	_dock = MarginContainer.new()
	_dock.name = "MenuDock"
	_dock.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dock.add_theme_constant_override("margin_left", 40)
	_dock.add_theme_constant_override("margin_right", 40)
	_dock.add_theme_constant_override("margin_top", 20)
	_dock.add_theme_constant_override("margin_bottom", 20)
	_dock.mouse_filter = Control.MOUSE_FILTER_PASS
	_root.add_child(_dock)

	var hbox := HBoxContainer.new()
	hbox.name = "MenuAlignRow"
	hbox.mouse_filter = Control.MOUSE_FILTER_PASS
	_dock.add_child(hbox)

	_left_spacer = Control.new()
	_left_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(_left_spacer)

	var v_center := CenterContainer.new()
	v_center.name = "MenuPanelHolder"
	v_center.mouse_filter = Control.MOUSE_FILTER_PASS
	hbox.add_child(v_center)

	_right_spacer = Control.new()
	_right_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(_right_spacer)

	_panel = PanelContainer.new()
	_panel.name = "MenuPanel"
	_panel.custom_minimum_size = Vector2(468.0, 0.0)
	_panel.add_theme_stylebox_override("panel", _card_style_hero)
	v_center.add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.name = "MenuContent"
	vbox.add_theme_constant_override("separation", 8)
	_panel.add_child(vbox)

	var badge_row := HBoxContainer.new()
	vbox.add_child(badge_row)

	_badge_panel = PanelContainer.new()
	_badge_panel.name = "BadgePill"
	_badge_style = StyleBoxFlat.new()
	_badge_style.bg_color = Color(0.14, 0.11, 0.06, 0.90)
	_badge_style.border_color = Color(1.0, 0.78, 0.34, 0.55)
	_badge_style.set_border_width_all(1)
	_badge_style.set_corner_radius_all(4)
	_badge_style.content_margin_left = 10
	_badge_style.content_margin_right = 10
	_badge_style.content_margin_top = 2
	_badge_style.content_margin_bottom = 2
	_badge_panel.add_theme_stylebox_override("panel", _badge_style)
	badge_row.add_child(_badge_panel)

	_badge_lbl = Label.new()
	_badge_lbl.name = "BadgeLabel"
	_badge_lbl.text = "PSS DIVISION · ДОЛИНА ПЕРФЕКШН 4×4 КМ"
	_badge_lbl.add_theme_font_size_override("font_size", 11)
	_badge_lbl.add_theme_color_override("font_color", Color(1.0, 0.84, 0.44))
	_badge_panel.add_child(_badge_lbl)

	_title_lbl = Label.new()
	_title_lbl.name = "TitleLabel"
	_title_lbl.text = "ДРОЖЬ ПУСТЫНИ"
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_title_lbl.add_theme_font_size_override("font_size", 36)
	_title_lbl.add_theme_color_override("font_color", Color(1.0, 0.82, 0.38))
	_title_lbl.add_theme_color_override("font_outline_color", Color(0.03, 0.03, 0.04, 0.95))
	_title_lbl.add_theme_constant_override("outline_size", 4)
	vbox.add_child(_title_lbl)

	_subtitle_lbl = Label.new()
	_subtitle_lbl.name = "SubtitleLabel"
	_subtitle_lbl.text = "ЧАБОРЗ М-3 PSS · ОХОТА НА ШАИ-ХУЛУДА"
	_subtitle_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_subtitle_lbl.add_theme_font_size_override("font_size", 13)
	_subtitle_lbl.add_theme_color_override("font_color", Color(0.86, 0.83, 0.76))
	vbox.add_child(_subtitle_lbl)

	_status_label = Label.new()
	_status_label.name = "StatusLabel"
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", 14)
	_status_label.add_theme_color_override("font_color", Color(0.55, 0.92, 0.56))
	_status_label.visible = false
	vbox.add_child(_status_label)

	var sep_top := HSeparator.new()
	sep_top.modulate = Color(1.0, 0.84, 0.44, 0.25)
	vbox.add_child(sep_top)

	_buttons_scroll = ScrollContainer.new()
	_buttons_scroll.name = "ButtonsScroll"
	_buttons_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_buttons_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(_buttons_scroll)

	_buttons_box = VBoxContainer.new()
	_buttons_box.name = "ButtonsBox"
	_buttons_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_buttons_box.add_theme_constant_override("separation", 6)
	_buttons_scroll.add_child(_buttons_box)

	_build_net_fields(vbox)

	var sep_bottom := HSeparator.new()
	sep_bottom.modulate = Color(1.0, 1.0, 1.0, 0.14)
	vbox.add_child(sep_bottom)

	_hint_label = Label.new()
	_hint_label.name = "HintLabel"
	_hint_label.text = HINT_KBM
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.add_theme_font_size_override("font_size", 11)
	_hint_label.add_theme_color_override("font_color", Color(0.76, 0.74, 0.68))
	vbox.add_child(_hint_label)


func _build_poster_layers() -> void:
	_poster_rect = TextureRect.new()
	_poster_rect.name = "TitlePoster"
	_poster_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_poster_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_poster_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_poster_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists(POSTER_PATH):
		_poster_rect.texture = load(POSTER_PATH) as Texture2D
	_root.add_child(_poster_rect)

	_poster_fx = Control.new()
	_poster_fx.name = "PosterFx"
	_poster_fx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_poster_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_poster_fx)

	var left_tex := GradientTexture2D.new()
	left_tex.width = 256
	left_tex.height = 16
	left_tex.fill_from = Vector2(0.0, 0.5)
	left_tex.fill_to = Vector2(1.0, 0.5)
	var left_grad := Gradient.new()
	left_grad.colors = PackedColorArray([
		Color(0.03, 0.03, 0.05, 0.86),
		Color(0.03, 0.03, 0.05, 0.42),
		Color(0.03, 0.03, 0.05, 0.0),
	])
	left_grad.offsets = PackedFloat32Array([0.0, 0.38, 0.72])
	left_tex.gradient = left_grad
	var left_scrim := TextureRect.new()
	left_scrim.name = "ScrimLeft"
	left_scrim.texture = left_tex
	left_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	left_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	left_scrim.stretch_mode = TextureRect.STRETCH_SCALE
	left_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_poster_fx.add_child(left_scrim)

	var bot_tex := GradientTexture2D.new()
	bot_tex.width = 16
	bot_tex.height = 256
	bot_tex.fill_from = Vector2(0.5, 0.0)
	bot_tex.fill_to = Vector2(0.5, 1.0)
	var bot_grad := Gradient.new()
	bot_grad.colors = PackedColorArray([
		Color(0.02, 0.02, 0.03, 0.14),
		Color(0.02, 0.02, 0.03, 0.0),
		Color(0.02, 0.02, 0.03, 0.84),
	])
	bot_grad.offsets = PackedFloat32Array([0.0, 0.46, 1.0])
	bot_tex.gradient = bot_grad
	var bot_scrim := TextureRect.new()
	bot_scrim.name = "ScrimBottom"
	bot_scrim.texture = bot_tex
	bot_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bot_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bot_scrim.stretch_mode = TextureRect.STRETCH_SCALE
	bot_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_poster_fx.add_child(bot_scrim)

	var vig_tex := GradientTexture2D.new()
	vig_tex.width = 256
	vig_tex.height = 256
	vig_tex.fill = GradientTexture2D.FILL_RADIAL
	vig_tex.fill_from = Vector2(0.54, 0.48)
	vig_tex.fill_to = Vector2(1.0, 1.0)
	var vig_grad := Gradient.new()
	vig_grad.colors = PackedColorArray([
		Color(0.02, 0.02, 0.03, 0.0),
		Color(0.02, 0.02, 0.03, 0.62),
	])
	vig_grad.offsets = PackedFloat32Array([0.42, 1.0])
	vig_tex.gradient = vig_grad
	var vig_rect := TextureRect.new()
	vig_rect.name = "ScrimVignette"
	vig_rect.texture = vig_tex
	vig_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vig_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vig_rect.stretch_mode = TextureRect.STRETCH_SCALE
	vig_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_poster_fx.add_child(vig_rect)


func _build_net_fields(parent: VBoxContainer) -> void:
	_net_panel = PanelContainer.new()
	_net_panel.name = "NetFieldsCard"
	var net_st := StyleBoxFlat.new()
	net_st.bg_color = Color(0.04, 0.06, 0.08, 0.78)
	net_st.border_color = Color(0.36, 0.80, 0.84, 0.28)
	net_st.set_border_width_all(1)
	net_st.set_corner_radius_all(7)
	net_st.content_margin_left = 10
	net_st.content_margin_right = 10
	net_st.content_margin_top = 8
	net_st.content_margin_bottom = 8
	_net_panel.add_theme_stylebox_override("panel", net_st)
	parent.add_child(_net_panel)

	_net_box = VBoxContainer.new()
	_net_box.name = "NetFields"
	_net_box.add_theme_constant_override("separation", 6)
	_net_panel.add_child(_net_box)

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
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.78, 0.80, 0.76))
	row.add_child(lbl)
	var edit := LineEdit.new()
	edit.text = value
	edit.placeholder_text = placeholder
	edit.max_length = 96
	edit.custom_minimum_size = Vector2(0.0 if expand else 112.0, 28.0)
	edit.add_theme_font_size_override("font_size", 12)
	edit.add_theme_stylebox_override("normal", _style_input_normal)
	edit.add_theme_stylebox_override("focus", _style_input_focus)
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

	var entries := rules.build_entries()
	var compact_btns := entries.size() >= 7
	var added_test_header := false
	var added_net_header := false
	for i in entries.size():
		var entry := entries[i]
		var kind := String(entry["kind"])
		if kind.begins_with("net_") and not added_net_header:
			added_net_header = true
			var net_header := Label.new()
			net_header.text = "СЕТЕВАЯ ОХОТА · ДО %d ИГРОКОВ" % CoopRules.MAX_PLAYERS
			net_header.add_theme_font_size_override("font_size", 11)
			net_header.add_theme_color_override("font_color", Color(0.45, 0.92, 0.90, 0.92))
			_buttons_box.add_child(net_header)
		if kind == "test" and not added_test_header:
			added_test_header = true
			var header := Label.new()
			header.text = "ВЫБОР МИССИИ (ТЕСТ · --dev)"
			header.add_theme_font_size_override("font_size", 11)
			header.add_theme_color_override("font_color", Color(0.95, 0.74, 0.34, 0.92))
			_buttons_box.add_child(header)

		var btn := _create_entry_button(entry, i, compact_btns)
		_buttons_box.add_child(btn)
		_buttons.append(btn)

	if _net_panel != null:
		_net_panel.visible = rules.shows_net_fields()
	elif _net_box != null:
		_net_box.visible = rules.shows_net_fields()
	_apply_layout_mode(entries.size())
	_refresh_selection_visuals()


func _apply_layout_mode(entry_count: int) -> void:
	var surface := rules.menu_surface_mode()
	var on_title := rules.is_title_mode()
	var hero_title := on_title and rules.subpage == "" and not rules.dev_mode
	var wide_sub := rules.subpage == "contract_board" or rules.subpage == "earl_shop"
	if _poster_rect != null:
		_poster_rect.visible = on_title
	if _poster_fx != null:
		_poster_fx.visible = on_title
	if _pause_scrim != null:
		_pause_scrim.visible = not on_title or rules.subpage != ""
		_pause_scrim.color = Color(0.02, 0.03, 0.04, 0.50 if on_title else 0.64)
	if _left_spacer != null:
		_left_spacer.visible = not hero_title
	if _right_spacer != null:
		_right_spacer.visible = true
	if _panel != null:
		_panel.add_theme_stylebox_override("panel", _card_style_hero if hero_title else _card_style_modal)
		var target_w := 496.0 if hero_title else (700.0 if wide_sub else (640.0 if rules.subpage == "controls" else 580.0))
		_panel.custom_minimum_size = Vector2(target_w, 0.0)
	if _buttons_scroll != null:
		var use_scroll := entry_count > 9
		_buttons_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if use_scroll else ScrollContainer.SCROLL_MODE_DISABLED
		_buttons_scroll.custom_minimum_size = Vector2(0.0, 320.0) if use_scroll else Vector2.ZERO
	_sync_header_chrome(surface, hero_title)


func _sync_header_chrome(surface: String, hero_title: bool) -> void:
	var badge_txt := "PSS DIVISION · ДОЛИНА ПЕРФЕКШН 4×4 КМ"
	var badge_col := Color(1.0, 0.84, 0.44)
	var sub_txt := "ЧАБОРЗ М-3 PSS · ОХОТА НА ШАИ-ХУЛУДА"
	if surface == "pause":
		badge_txt = "КОНТРАКТ PSS" if rules.in_contract else "ВЫЕЗД · СЕКТОР %d" % rules.active_mission_no
		badge_col = Color(0.48, 0.94, 0.90) if rules.in_contract else Color(1.0, 0.82, 0.38)
	elif surface == "board":
		badge_txt = "ЦЕНТР ЗАКАЗОВ PSS"
		badge_col = Color(0.45, 0.92, 0.90)
	elif surface == "shop":
		badge_txt = "ГАРАЖНЫЙ ТЮНИНГ ЭРЛА"
		badge_col = Color(1.0, 0.80, 0.34)
	elif surface == "controls":
		badge_txt = "СПРАВОЧНИК ОПЕРАТОРА"
		badge_col = Color(0.56, 0.88, 1.0)
	elif surface == "victory":
		badge_txt = "КАМПАНИЯ ПРОЙДЕНА НА 100%"
		badge_col = Color(0.45, 0.96, 0.62)
		sub_txt = "ДОЛИНА ЗАЧИЩЕНА · ОТКРЫТА ДОСКА ЗАКАЗОВ PSS"

	if _badge_lbl != null:
		_badge_lbl.text = badge_txt
		_badge_lbl.add_theme_color_override("font_color", badge_col)
	if _badge_style != null:
		_badge_style.border_color = Color(badge_col.r, badge_col.g, badge_col.b, 0.58)
	if _title_lbl != null:
		_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if hero_title else HORIZONTAL_ALIGNMENT_CENTER
		_title_lbl.add_theme_font_size_override("font_size", 36 if hero_title else 30)
	if _subtitle_lbl != null:
		_subtitle_lbl.text = sub_txt
		_subtitle_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if hero_title else HORIZONTAL_ALIGNMENT_CENTER
	if _status_label != null:
		_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if hero_title else HORIZONTAL_ALIGNMENT_CENTER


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


func _create_entry_button(entry: Dictionary, index: int, compact: bool = false) -> Button:
	var btn := Button.new()
	btn.name = "Btn_" + String(entry["id"])
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.custom_minimum_size = Vector2(420.0, 42.0 if compact else 46.0)
	btn.flat = false

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_theme_constant_override("margin_left", 10)
	pad.add_theme_constant_override("margin_right", 12)
	pad.add_theme_constant_override("margin_top", 4 if compact else 5)
	pad.add_theme_constant_override("margin_bottom", 5 if compact else 6)
	btn.add_child(pad)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	pad.add_child(row)

	var kind := String(entry["kind"])
	var accent := _entry_label_color(kind, entry)

	var bar := ColorRect.new()
	bar.name = "AccentBar"
	bar.custom_minimum_size = Vector2(3.0, 0.0)
	bar.color = Color(accent.r, accent.g, accent.b, 0.55)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar)

	var text_box := VBoxContainer.new()
	text_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_box.alignment = BoxContainer.ALIGNMENT_CENTER
	text_box.add_theme_constant_override("separation", 0)
	row.add_child(text_box)

	var main_lbl := Label.new()
	main_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_lbl.text = String(entry["label"])
	main_lbl.add_theme_font_size_override("font_size", 15 if compact else 16)
	main_lbl.add_theme_color_override("font_color", accent)
	text_box.add_child(main_lbl)

	var sub_text := String(entry.get("subtitle", ""))
	if not sub_text.is_empty():
		var sub_lbl := Label.new()
		sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sub_lbl.text = sub_text
		sub_lbl.add_theme_font_size_override("font_size", 11)
		sub_lbl.add_theme_color_override("font_color", Color(0.75, 0.74, 0.70))
		text_box.add_child(sub_lbl)

	var tag := Label.new()
	tag.name = "RightTag"
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tag.add_theme_font_size_override("font_size", 12)
	tag.add_theme_color_override("font_color", accent)
	tag.text = "›"
	row.add_child(tag)

	btn.mouse_entered.connect(_on_button_hovered.bind(index))
	btn.pressed.connect(_on_button_pressed.bind(index))
	return btn


func _refresh_selection_visuals() -> void:
	var entries := rules.build_entries()
	for i in _buttons.size():
		var btn := _buttons[i]
		var entry := entries[i] if i < entries.size() else {}
		var kind := String(entry.get("kind", "test"))
		var selected := i == rules.selected_index
		var is_primary := kind == "resume" or (kind == "start_new" and not rules.has_active_mission)
		var base_style := _style_primary if is_primary else _style_normal
		var active_style := _style_selected if selected else base_style
		btn.add_theme_stylebox_override("normal", active_style)
		btn.add_theme_stylebox_override("hover", _style_selected)
		btn.add_theme_stylebox_override("pressed", _style_selected)
		var bar := btn.find_child("AccentBar", true, false) as ColorRect
		if bar != null:
			var col := _entry_label_color(kind, entry)
			bar.color = Color(col.r, col.g, col.b, 1.0 if selected else 0.42)
		var tag := btn.find_child("RightTag", true, false) as Label
		if tag != null:
			tag.visible = selected or kind == "start_new" or kind == "resume"
			tag.text = "ENTER" if selected and (kind == "start_new" or kind == "resume") else ("›" if selected else "")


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
	if _poster_rect != null:
		_poster_rect.visible = rules.is_title_mode()
	if _poster_fx != null:
		_poster_fx.visible = rules.is_title_mode()
