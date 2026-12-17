class_name GameMenu
extends CanvasLayer
## Player-facing start, pause, controls & victory overlay (with optional --dev launcher).

signal action_triggered(action: Dictionary)

const HINT_KBM := "W/S или ↑/↓ — выбор  ·  Enter / Пробел / Клик — запуск  ·  Esc — пауза / назад"
const HINT_PAD := "LS / D-Pad — выбор  ·  A — запуск  ·  B / Start — пауза / назад"
const NET_CONFIG_PATH := "user://net.cfg"
const POSTER_PATH := "res://assets/ui/main_menu_poster.png"
const ATMOSPHERE_SHADER_PATH := "res://shaders/menu_atmosphere.gdshader"
const BLUR_SHADER_PATH := "res://shaders/hud_blur.gdshader"
const SAND_TEXT := Color(0.88, 0.81, 0.70)
const SAND_TEXT_ACTIVE := Color(0.97, 0.91, 0.79)
const SAND_TEXT_MUTED := Color(0.74, 0.68, 0.58)
const SAND_ACCENT := Color(0.90, 0.79, 0.58)

var rules := MenuRules.new()

var _root: Control
var _poster_rect: TextureRect
var _poster_fx: Control
var _pause_scrim: ColorRect
var _dock: MarginContainer
var _left_spacer: Control
var _right_spacer: Control
var _panel: PanelContainer
var _panel_margin: MarginContainer
var _modal_blur_bg: ColorRect
var _modal_blur_mat: ShaderMaterial
var _card_style_modal: StyleBoxFlat
var _badge_panel: PanelContainer
var _badge_style: StyleBoxFlat
var _badge_lbl: Label
var _seismic_wave: _SeismicWaveWidget
var _title_lbl: Label
var _subtitle_lbl: Label
var _accent_rule: Control
var _sep_top: HSeparator
var _status_label: Label
var _buttons_scroll: ScrollContainer
var _buttons_box: VBoxContainer
var _net_dock: VBoxContainer
var _hint_label: Label
var _stamp_lbl: Label
var _buttons: Array[Button] = []
var _device := "kbm"
var _net_panel: PanelContainer
var _net_box: VBoxContainer
var _addr_edit: LineEdit
var _name_edit: LineEdit
var _relay_edit: LineEdit

var _style_hero_idle: StyleBoxFlat
var _style_modal_idle: StyleBoxFlat
var _style_primary: StyleBoxFlat
var _style_selected: StyleBoxFlat
var _style_input_normal: StyleBoxFlat
var _style_input_focus: StyleBoxFlat
var _fx_time := 0.0
var _is_hero_title := true


class _SeismicWaveWidget extends Control:
	var anim_time := 0.0

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w <= 8.0 or h <= 4.0:
			return
		var mid_y := h * 0.5
		draw_line(Vector2(0.0, mid_y), Vector2(w - 58.0, mid_y), Color(0.88, 0.81, 0.70, 0.16), 1.0)

		var trace_w := maxf(w - 64.0, 24.0)
		var pts := PackedVector2Array()
		var burst_phase := fposmod(anim_time * 0.32, 1.0)
		var burst_center := 0.22 + burst_phase * 0.65
		var steps := 36
		for i in range(steps + 1):
			var t := float(i) / float(steps)
			var x := t * trace_w
			var carrier := sin(t * 20.0 - anim_time * 5.2) * 0.35 + sin(t * 43.0 + anim_time * 8.4) * 0.20
			var env := exp(-pow((t - burst_center) * 7.5, 2.0))
			var spike := sin(t * 72.0 - anim_time * 16.0) * env * 0.95
			var amp := clampf((carrier * 0.35 + spike) * (h * 0.42), -h * 0.44, h * 0.44)
			pts.append(Vector2(x, mid_y + amp))
		draw_polyline(pts, Color(0.90, 0.79, 0.58, 0.74), 1.3, true)

		var pulse := 0.55 + 0.45 * sin(anim_time * 4.5)
		var dot_pos := Vector2(trace_w + 8.0, mid_y)
		draw_circle(dot_pos, 2.8, Color(0.86, 0.77, 0.56, 0.88 * pulse))
		var font := ThemeDB.fallback_font
		if font != null:
			draw_string(font, Vector2(dot_pos.x + 7.0, mid_y + 4.0), "14.2 Гц", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.78, 0.72, 0.62, 0.78))


func _ready() -> void:
	layer = 20
	if "--dev" in OS.get_cmdline_user_args() or "--dev" in OS.get_cmdline_args():
		rules.dev_mode = true
	_init_styles()
	_build_ui()
	_rebuild_buttons()
	_sync_visibility()


func _process(delta: float) -> void:
	if not rules.is_open:
		return
	_fx_time += delta
	if _seismic_wave != null and _seismic_wave.visible:
		_seismic_wave.anim_time = _fx_time
		_seismic_wave.queue_redraw()
	if _poster_rect != null and _poster_rect.visible and _poster_rect.size.x > 1.0:
		_poster_rect.pivot_offset = _poster_rect.size * 0.5
		var zoom := 1.016 + 0.012 * sin(_fx_time * 0.18)
		_poster_rect.scale = Vector2(zoom, zoom)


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
	_style_hero_idle = StyleBoxFlat.new()
	_style_hero_idle.bg_color = Color(0.03, 0.04, 0.06, 0.0)
	_style_hero_idle.border_color = Color(1.0, 1.0, 1.0, 0.0)
	_style_hero_idle.set_border_width_all(0)
	_style_hero_idle.set_corner_radius_all(6)
	_style_hero_idle.content_margin_left = 10
	_style_hero_idle.content_margin_right = 12
	_style_hero_idle.content_margin_top = 6
	_style_hero_idle.content_margin_bottom = 6

	_style_modal_idle = _style_hero_idle.duplicate() as StyleBoxFlat
	_style_modal_idle.bg_color = Color(0.07, 0.09, 0.12, 0.56)
	_style_modal_idle.border_color = Color(1.0, 1.0, 1.0, 0.09)
	_style_modal_idle.set_border_width_all(1)

	_style_primary = _style_hero_idle.duplicate() as StyleBoxFlat
	_style_primary.bg_color = Color(0.14, 0.11, 0.08, 0.54)
	_style_primary.border_color = Color(0.90, 0.79, 0.58, 0.40)
	_style_primary.set_border_width_all(1)

	_style_selected = _style_hero_idle.duplicate() as StyleBoxFlat
	_style_selected.bg_color = Color(0.19, 0.15, 0.10, 0.78)
	_style_selected.border_color = Color(0.94, 0.83, 0.62, 0.82)
	_style_selected.set_border_width_all(1)

	_card_style_modal = StyleBoxFlat.new()
	_card_style_modal.bg_color = Color(0.055, 0.05, 0.045, 0.78)
	_card_style_modal.border_color = Color(0.90, 0.79, 0.58, 0.45)
	_card_style_modal.set_border_width_all(1)
	_card_style_modal.border_width_left = 3
	_card_style_modal.set_corner_radius_all(10)

	_style_input_normal = StyleBoxFlat.new()
	_style_input_normal.bg_color = Color(0.04, 0.04, 0.045, 0.72)
	_style_input_normal.border_color = Color(0.86, 0.76, 0.60, 0.24)
	_style_input_normal.set_border_width_all(1)
	_style_input_normal.set_corner_radius_all(5)
	_style_input_normal.content_margin_left = 8
	_style_input_normal.content_margin_right = 8
	_style_input_normal.content_margin_top = 4
	_style_input_normal.content_margin_bottom = 4

	_style_input_focus = _style_input_normal.duplicate() as StyleBoxFlat
	_style_input_focus.bg_color = Color(0.07, 0.06, 0.05, 0.88)
	_style_input_focus.border_color = Color(0.92, 0.81, 0.60, 0.85)


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "MenuRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.clip_contents = true
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	_build_poster_layers()

	_pause_scrim = ColorRect.new()
	_pause_scrim.name = "Scrim"
	_pause_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_scrim.color = Color(0.02, 0.03, 0.04, 0.56)
	_pause_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_pause_scrim)

	_dock = MarginContainer.new()
	_dock.name = "MenuDock"
	_dock.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dock.add_theme_constant_override("margin_left", 56)
	_dock.add_theme_constant_override("margin_right", 40)
	_dock.add_theme_constant_override("margin_top", 28)
	_dock.add_theme_constant_override("margin_bottom", 24)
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
	_panel.custom_minimum_size = Vector2(456.0, 0.0)
	_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	v_center.add_child(_panel)

	if ResourceLoader.exists(BLUR_SHADER_PATH):
		var blur_sh := load(BLUR_SHADER_PATH) as Shader
		if blur_sh != null:
			_modal_blur_mat = ShaderMaterial.new()
			_modal_blur_mat.shader = blur_sh
			_modal_blur_mat.set_shader_parameter("tint_color", Color(0.035, 0.05, 0.075, 0.62))
			_modal_blur_mat.set_shader_parameter("border_color", Color(1.0, 1.0, 1.0, 0.14))
			_modal_blur_mat.set_shader_parameter("accent_color", Color(1.0, 0.78, 0.34, 0.90))
			_modal_blur_mat.set_shader_parameter("blur_radius", 12.0)
			_modal_blur_mat.set_shader_parameter("corner_radius", 10.0)
			_modal_blur_mat.set_shader_parameter("accent_width", 3.0)
			_modal_blur_mat.set_shader_parameter("box_size", Vector2(580.0, 460.0))
			_modal_blur_bg = ColorRect.new()
			_modal_blur_bg.name = "FrostedModalBg"
			_modal_blur_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_modal_blur_bg.material = _modal_blur_mat
			_modal_blur_bg.visible = false
			_panel.add_child(_modal_blur_bg)
			_panel.resized.connect(_sync_modal_blur_size)

	_panel_margin = MarginContainer.new()
	_panel_margin.name = "MenuContentMargin"
	_panel_margin.mouse_filter = Control.MOUSE_FILTER_PASS
	_panel.add_child(_panel_margin)

	var vbox := VBoxContainer.new()
	vbox.name = "MenuContent"
	vbox.add_theme_constant_override("separation", 8)
	_panel_margin.add_child(vbox)

	var badge_row := HBoxContainer.new()
	badge_row.add_theme_constant_override("separation", 10)
	vbox.add_child(badge_row)

	_badge_panel = PanelContainer.new()
	_badge_panel.name = "BadgePill"
	_badge_style = StyleBoxFlat.new()
	_badge_style.bg_color = Color(0.08, 0.07, 0.06, 0.58)
	_badge_style.border_color = Color(0.88, 0.78, 0.60, 0.36)
	_badge_style.set_border_width_all(1)
	_badge_style.set_corner_radius_all(4)
	_badge_style.content_margin_left = 9
	_badge_style.content_margin_right = 9
	_badge_style.content_margin_top = 3
	_badge_style.content_margin_bottom = 3
	_badge_panel.add_theme_stylebox_override("panel", _badge_style)
	badge_row.add_child(_badge_panel)

	_badge_lbl = Label.new()
	_badge_lbl.name = "BadgeLabel"
	_badge_lbl.text = "PSS DIVISION · ПЕРФЕКШН 4×4 КМ"
	_badge_lbl.add_theme_font_size_override("font_size", 11)
	_badge_lbl.add_theme_color_override("font_color", SAND_TEXT)
	_badge_panel.add_child(_badge_lbl)

	_seismic_wave = _SeismicWaveWidget.new()
	_seismic_wave.name = "SeismicWave"
	_seismic_wave.custom_minimum_size = Vector2(180.0, 20.0)
	_seismic_wave.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seismic_wave.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge_row.add_child(_seismic_wave)

	_title_lbl = Label.new()
	_title_lbl.name = "TitleLabel"
	_title_lbl.text = "ДРОЖЬ ПУСТЫНИ"
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_title_lbl.add_theme_font_size_override("font_size", 44)
	_title_lbl.add_theme_color_override("font_color", Color(0.95, 0.85, 0.64))
	_title_lbl.add_theme_color_override("font_shadow_color", Color(0.01, 0.02, 0.03, 0.88))
	_title_lbl.add_theme_constant_override("shadow_offset_x", 2)
	_title_lbl.add_theme_constant_override("shadow_offset_y", 3)
	vbox.add_child(_title_lbl)

	_subtitle_lbl = Label.new()
	_subtitle_lbl.name = "SubtitleLabel"
	_subtitle_lbl.text = "ЧАБОРЗ М-3 PSS  ·  ОХОТА НА ШАИ-ХУЛУДА"
	_subtitle_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_subtitle_lbl.add_theme_font_size_override("font_size", 12)
	_subtitle_lbl.add_theme_color_override("font_color", SAND_TEXT_MUTED)
	_apply_text_shadow(_subtitle_lbl)
	vbox.add_child(_subtitle_lbl)

	_accent_rule = _build_accent_rule()
	vbox.add_child(_accent_rule)

	_status_label = Label.new()
	_status_label.name = "StatusLabel"
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", 13)
	_status_label.add_theme_color_override("font_color", Color(0.55, 0.92, 0.56))
	_status_label.visible = false
	_apply_text_shadow(_status_label)
	vbox.add_child(_status_label)

	_sep_top = HSeparator.new()
	_sep_top.modulate = Color(1.0, 0.84, 0.44, 0.22)
	vbox.add_child(_sep_top)

	_buttons_scroll = ScrollContainer.new()
	_buttons_scroll.name = "ButtonsScroll"
	_buttons_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_buttons_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(_buttons_scroll)

	_buttons_box = VBoxContainer.new()
	_buttons_box.name = "ButtonsBox"
	_buttons_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_buttons_box.add_theme_constant_override("separation", 5)
	_buttons_scroll.add_child(_buttons_box)

	_net_dock = VBoxContainer.new()
	_net_dock.name = "NetDock"
	_net_dock.visible = false
	vbox.add_child(_net_dock)
	_build_net_fields(_net_dock)

	var sep_bottom := HSeparator.new()
	sep_bottom.modulate = Color(1.0, 1.0, 1.0, 0.12)
	vbox.add_child(sep_bottom)

	_hint_label = Label.new()
	_hint_label.name = "HintLabel"
	_hint_label.text = HINT_KBM
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.add_theme_font_size_override("font_size", 11)
	_hint_label.add_theme_color_override("font_color", Color(0.74, 0.74, 0.70, 0.88))
	_apply_text_shadow(_hint_label)
	vbox.add_child(_hint_label)

	_stamp_lbl = Label.new()
	_stamp_lbl.name = "PosterWatermark"
	_stamp_lbl.text = "PSS FIELD TELEMETRY  ·  ЧАБОРЗ М-3  ·  СЕКТОРЫ 01–06"
	_stamp_lbl.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 26)
	_stamp_lbl.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_stamp_lbl.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_stamp_lbl.add_theme_font_size_override("font_size", 11)
	_stamp_lbl.add_theme_color_override("font_color", Color(0.90, 0.86, 0.76, 0.48))
	_apply_text_shadow(_stamp_lbl)
	_root.add_child(_stamp_lbl)


func _build_accent_rule() -> Control:
	var row := HBoxContainer.new()
	row.name = "TitleAccentRule"
	row.add_theme_constant_override("separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var seg_amber := ColorRect.new()
	seg_amber.custom_minimum_size = Vector2(54.0, 2.0)
	seg_amber.color = Color(0.90, 0.79, 0.58, 0.85)
	seg_amber.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(seg_amber)

	var seg_cyan := ColorRect.new()
	seg_cyan.custom_minimum_size = Vector2(18.0, 2.0)
	seg_cyan.color = Color(0.72, 0.65, 0.54, 0.62)
	seg_cyan.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(seg_cyan)

	var seg_line := ColorRect.new()
	seg_line.custom_minimum_size = Vector2(0.0, 1.0)
	seg_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seg_line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	seg_line.color = Color(0.88, 0.81, 0.70, 0.16)
	seg_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(seg_line)
	return row


func _apply_text_shadow(lbl: Label) -> void:
	lbl.add_theme_color_override("font_shadow_color", Color(0.01, 0.02, 0.03, 0.82))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)


func _sync_modal_blur_size() -> void:
	if is_instance_valid(_panel) and is_instance_valid(_modal_blur_mat):
		_modal_blur_mat.set_shader_parameter("box_size", _panel.size)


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

	if ResourceLoader.exists(ATMOSPHERE_SHADER_PATH):
		var atmo_sh := load(ATMOSPHERE_SHADER_PATH) as Shader
		if atmo_sh != null:
			var atmo_rect := ColorRect.new()
			atmo_rect.name = "PosterAtmosphere"
			atmo_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			atmo_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var atmo_mat := ShaderMaterial.new()
			atmo_mat.shader = atmo_sh
			atmo_rect.material = atmo_mat
			_poster_fx.add_child(atmo_rect)

	var left_tex := GradientTexture2D.new()
	left_tex.width = 256
	left_tex.height = 16
	left_tex.fill_from = Vector2(0.0, 0.5)
	left_tex.fill_to = Vector2(1.0, 0.5)
	var left_grad := Gradient.new()
	left_grad.colors = PackedColorArray([
		Color(0.025, 0.03, 0.045, 0.88),
		Color(0.025, 0.03, 0.045, 0.58),
		Color(0.025, 0.03, 0.045, 0.0),
	])
	left_grad.offsets = PackedFloat32Array([0.0, 0.34, 0.62])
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
		Color(0.02, 0.025, 0.035, 0.24),
		Color(0.02, 0.025, 0.035, 0.0),
		Color(0.02, 0.025, 0.035, 0.78),
	])
	bot_grad.offsets = PackedFloat32Array([0.0, 0.44, 1.0])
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
	vig_tex.fill_from = Vector2(0.58, 0.46)
	vig_tex.fill_to = Vector2(1.0, 1.0)
	var vig_grad := Gradient.new()
	vig_grad.colors = PackedColorArray([
		Color(0.02, 0.02, 0.03, 0.0),
		Color(0.02, 0.02, 0.03, 0.56),
	])
	vig_grad.offsets = PackedFloat32Array([0.46, 1.0])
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
	net_st.bg_color = Color(0.045, 0.045, 0.05, 0.68)
	net_st.border_color = Color(0.86, 0.76, 0.60, 0.22)
	net_st.set_border_width_all(1)
	net_st.set_corner_radius_all(6)
	net_st.content_margin_left = 10
	net_st.content_margin_right = 10
	net_st.content_margin_top = 7
	net_st.content_margin_bottom = 7
	_net_panel.add_theme_stylebox_override("panel", net_st)
	parent.add_child(_net_panel)

	_net_box = VBoxContainer.new()
	_net_box.name = "NetFields"
	_net_box.add_theme_constant_override("separation", 5)
	_net_panel.add_child(_net_box)

	var cfg := ConfigFile.new()
	cfg.load(NET_CONFIG_PATH)
	var row1 := _make_net_row()
	_addr_edit = _make_net_field(
		row1,
		"Адрес:",
		String(cfg.get_value("net", "address", "127.0.0.1:%d" % CoopRules.DEFAULT_PORT)),
		"IP или IP:порт хоста / relay",
		true
	)
	_name_edit = _make_net_field(row1, "Имя:", String(cfg.get_value("net", "name", "")), "Охотник", false)
	var row2 := _make_net_row()
	_relay_edit = _make_net_field(
		row2,
		"Relay:",
		String(cfg.get_value("net", "relay", "")),
		"ключ@IP-сервера (для хоста, опц.)",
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
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", SAND_TEXT_MUTED)
	row.add_child(lbl)
	var edit := LineEdit.new()
	edit.text = value
	edit.placeholder_text = placeholder
	edit.max_length = 96
	edit.custom_minimum_size = Vector2(0.0 if expand else 112.0, 26.0)
	edit.add_theme_font_size_override("font_size", 12)
	edit.add_theme_stylebox_override("normal", _style_input_normal)
	edit.add_theme_stylebox_override("focus", _style_input_focus)
	if expand:
		edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.text_submitted.connect(func(_t: String) -> void: edit.release_focus())
	row.add_child(edit)
	return edit


func _park_net_panel() -> void:
	if _net_panel == null or _net_dock == null:
		return
	var cur := _net_panel.get_parent()
	if cur != _net_dock:
		if cur != null:
			cur.remove_child(_net_panel)
		_net_dock.add_child(_net_panel)


func _rebuild_buttons() -> void:
	if _buttons_box == null:
		return
	_park_net_panel()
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
	var use_scroll := entries.size() > 9
	var compact_btns := entries.size() >= 7
	var show_net := rules.shows_net_fields()
	var placed_net := false
	var added_test_header := false
	var added_net_header := false

	for i in entries.size():
		var entry := entries[i]
		var kind := String(entry["kind"])
		if kind.begins_with("net_") and not added_net_header:
			added_net_header = true
			_buttons_box.add_child(_make_section_label("СЕТЕВАЯ ОХОТА · ДО %d ИГРОКОВ" % CoopRules.MAX_PLAYERS, SAND_TEXT_MUTED))
		if kind == "test" and not added_test_header:
			added_test_header = true
			_buttons_box.add_child(_make_section_label("ВЫБОР МИССИИ (ТЕСТ · --dev)", SAND_TEXT_MUTED))

		if show_net and not use_scroll and not placed_net and kind == "quit":
			_place_net_panel_in(_buttons_box)
			placed_net = true

		var btn := _create_entry_button(entry, i, compact_btns)
		_buttons_box.add_child(btn)
		_buttons.append(btn)

	if show_net and not use_scroll and not placed_net:
		_place_net_panel_in(_buttons_box)
		placed_net = true

	if _net_dock != null:
		_net_dock.visible = show_net and not placed_net
	if _net_panel != null:
		_net_panel.visible = show_net

	_apply_layout_mode(entries.size())
	_refresh_selection_visuals()


func _place_net_panel_in(target: VBoxContainer) -> void:
	if _net_panel == null or target == null:
		return
	var cur := _net_panel.get_parent()
	if cur != target:
		if cur != null:
			cur.remove_child(_net_panel)
		target.add_child(_net_panel)


func _make_section_label(title: String, col: Color) -> Control:
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_top", 6)
	pad.add_theme_constant_override("margin_bottom", 1)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(row)

	var lbl := Label.new()
	lbl.text = title
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", col)
	_apply_text_shadow(lbl)
	row.add_child(lbl)

	var line := ColorRect.new()
	line.custom_minimum_size = Vector2(0.0, 1.0)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.color = Color(col.r, col.g, col.b, 0.22)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(line)
	return pad


func _apply_layout_mode(entry_count: int) -> void:
	var surface := rules.menu_surface_mode()
	var on_title := rules.is_title_mode()
	var hero_title := on_title and rules.subpage == "" and not rules.dev_mode
	_is_hero_title = hero_title
	var wide_sub := rules.subpage == "contract_board" or rules.subpage == "earl_shop"

	if _poster_rect != null:
		_poster_rect.visible = on_title
	if _poster_fx != null:
		_poster_fx.visible = on_title
	if _pause_scrim != null:
		_pause_scrim.visible = not on_title or rules.subpage != ""
		_pause_scrim.color = Color(0.02, 0.03, 0.04, 0.44 if on_title else 0.54)
	if _left_spacer != null:
		_left_spacer.visible = not hero_title
	if _right_spacer != null:
		_right_spacer.visible = true
	if _dock != null:
		_dock.add_theme_constant_override("margin_left", 56 if hero_title else 40)
	if _seismic_wave != null:
		_seismic_wave.visible = hero_title
	if _accent_rule != null:
		_accent_rule.visible = hero_title
	if _sep_top != null:
		_sep_top.visible = not hero_title
	if _stamp_lbl != null:
		_stamp_lbl.visible = hero_title

	if _panel != null:
		var target_w := 456.0 if hero_title else (720.0 if wide_sub else (740.0 if rules.subpage == "controls" else 560.0))
		_panel.custom_minimum_size = Vector2(target_w, 0.0)
		if hero_title:
			_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
			if _modal_blur_bg != null:
				_modal_blur_bg.visible = false
		else:
			if _modal_blur_bg != null:
				_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
				_modal_blur_bg.visible = true
			else:
				_panel.add_theme_stylebox_override("panel", _card_style_modal)

	if _panel_margin != null:
		var h_pad := 0 if hero_title else 24
		var t_pad := 4 if hero_title else 18
		var b_pad := 4 if hero_title else 16
		_panel_margin.add_theme_constant_override("margin_left", h_pad)
		_panel_margin.add_theme_constant_override("margin_right", h_pad)
		_panel_margin.add_theme_constant_override("margin_top", t_pad)
		_panel_margin.add_theme_constant_override("margin_bottom", b_pad)

	if _buttons_scroll != null:
		var use_scroll := entry_count > 9
		_buttons_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if use_scroll else ScrollContainer.SCROLL_MODE_DISABLED
		_buttons_scroll.custom_minimum_size = Vector2(0.0, 320.0) if use_scroll else Vector2.ZERO
	_sync_header_chrome(surface, hero_title)
	call_deferred(&"_sync_modal_blur_size")


func _sync_header_chrome(surface: String, hero_title: bool) -> void:
	var badge_txt := "PSS DIVISION · ПЕРФЕКШН 4×4 КМ"
	var badge_col := SAND_TEXT
	var sub_txt := "ЧАБОРЗ М-3 PSS  ·  ОХОТА НА ШАИ-ХУЛУДА"
	if surface == "pause":
		badge_txt = "КОНТРАКТ PSS" if rules.in_contract else "ВЫЕЗД · СЕКТОР %d" % rules.active_mission_no
		badge_col = SAND_ACCENT
	elif surface == "board":
		badge_txt = "ЦЕНТР ЗАКАЗОВ PSS"
		badge_col = SAND_ACCENT
	elif surface == "shop":
		badge_txt = "ГАРАЖНЫЙ ТЮНИНГ ЭРЛА"
		badge_col = SAND_ACCENT
	elif surface == "controls":
		badge_txt = "СПРАВОЧНИК ОПЕРАТОРА"
		badge_col = SAND_ACCENT
	elif surface == "victory":
		badge_txt = "КАМПАНИЯ ПРОЙДЕНА НА 100%"
		badge_col = SAND_TEXT_ACTIVE
		sub_txt = "ДОЛИНА ЗАЧИЩЕНА · ОТКРЫТА ДОСКА ЗАКАЗОВ PSS"

	if _badge_lbl != null:
		_badge_lbl.text = badge_txt
		_badge_lbl.add_theme_color_override("font_color", badge_col)
	if _badge_style != null:
		_badge_style.border_color = Color(badge_col.r, badge_col.g, badge_col.b, 0.48)
	if _modal_blur_mat != null:
		_modal_blur_mat.set_shader_parameter("accent_color", Color(badge_col.r, badge_col.g, badge_col.b, 0.90))
	if _card_style_modal != null:
		_card_style_modal.border_color = Color(badge_col.r, badge_col.g, badge_col.b, 0.55)
	if _title_lbl != null:
		_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if hero_title else HORIZONTAL_ALIGNMENT_CENTER
		_title_lbl.add_theme_font_size_override("font_size", 44 if hero_title else 30)
	if _subtitle_lbl != null:
		_subtitle_lbl.text = sub_txt
		_subtitle_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if hero_title else HORIZONTAL_ALIGNMENT_CENTER
	if _status_label != null:
		_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if hero_title else HORIZONTAL_ALIGNMENT_CENTER
	if _hint_label != null:
		_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if hero_title else HORIZONTAL_ALIGNMENT_CENTER


func _build_controls_card() -> Control:
	var card := PanelContainer.new()
	card.name = "ControlsCard"
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.05, 0.045, 0.04, 0.58)
	st.border_color = Color(0.86, 0.76, 0.60, 0.24)
	st.set_border_width_all(1)
	st.set_corner_radius_all(8)
	st.content_margin_left = 16
	st.content_margin_right = 16
	st.content_margin_top = 12
	st.content_margin_bottom = 12
	card.add_theme_stylebox_override("panel", st)

	var root_col := VBoxContainer.new()
	root_col.add_theme_constant_override("separation", 10)
	card.add_child(root_col)

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 18)
	root_col.add_child(cols)

	var kbm_col := _make_controls_section(
		"КЛАВИАТУРА И МЫШЬ",
		SAND_ACCENT,
		[
			"W A S D / Стрелки — вождение",
			"Shift — форсаж  ·  G — приманка",
			"ЛКМ / Пробел — огонь  ·  F / ПКМ — захват",
			"СКМ / Колесо — камера  ·  M — карта  ·  Esc — меню",
			"E — действие  ·  Q / Tab — пропуск радио",
			"Enter — маршрут  ·  Backspace — рестарт",
		]
	)
	kbm_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(kbm_col)

	var pad_col := _make_controls_section(
		"ГЕЙМПАД",
		SAND_ACCENT,
		[
			"LT / RT и LS — тормоз, газ и руль",
			"RB — форсаж  ·  RS — обзор камерой",
			"Y — огонь  ·  A — захват  ·  X — действие",
			"D-Pad Вниз — приманка  ·  LB — карта",
			"B — пропуск / назад  ·  Start — меню",
			"Back — рестарт этапа",
		]
	)
	pad_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(pad_col)

	var sep := HSeparator.new()
	sep.modulate = Color(0.88, 0.81, 0.70, 0.16)
	root_col.add_child(sep)

	var rules_sec := _make_controls_section(
		"ПРАВИЛА «ДРОЖЬ ПУСТЫНИ»",
		SAND_ACCENT,
		[
			"Асфальт и скалы гасят шум. На песке снижайте скорость — иначе стая накроет.",
			"При тревоге сбросьте приманку на песок и отъезжайте в сторону.",
		]
	)
	root_col.add_child(rules_sec)
	return card


func _make_controls_section(title: String, col: Color, lines: Array[String]) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var hdr := Label.new()
	hdr.text = title
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", col)
	box.add_child(hdr)
	for line in lines:
		var lbl := Label.new()
		lbl.text = line
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", Color(0.88, 0.88, 0.84))
		box.add_child(lbl)
	return box


func _build_contract_board_header() -> Control:
	var card := PanelContainer.new()
	card.name = "ContractBoardHeader"
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.05, 0.08, 0.11, 0.68)
	st.border_color = Color(0.40, 0.86, 0.84, 0.42)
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
	st.bg_color = Color(0.08, 0.07, 0.05, 0.68)
	st.border_color = Color(1.0, 0.78, 0.30, 0.44)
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


func _entry_label_color(kind: String, entry: Dictionary = {}, selected: bool = false) -> Color:
	if kind == "shop_buy" and not bool(entry.get("owned", false)) and not bool(entry.get("affordable", false)):
		return Color(0.62, 0.57, 0.50)
	if selected or kind == "start_new" or kind == "resume":
		return SAND_TEXT_ACTIVE
	return SAND_TEXT


func _create_entry_button(entry: Dictionary, index: int, compact: bool = false) -> Button:
	var btn := Button.new()
	btn.name = "Btn_" + String(entry["id"])
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var kind := String(entry["kind"])
	var is_cta := kind == "start_new" or kind == "resume"
	var sub_text := String(entry.get("subtitle", ""))
	var show_sub := (kind == "contract_accept" or kind == "shop_buy") and not sub_text.is_empty()
	var btn_h := 46.0 if show_sub else (42.0 if is_cta else (36.0 if compact else 38.0))
	btn.custom_minimum_size = Vector2(420.0, btn_h)
	btn.flat = false

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_theme_constant_override("margin_left", 14)
	pad.add_theme_constant_override("margin_right", 14)
	pad.add_theme_constant_override("margin_top", 4 if compact else 5)
	pad.add_theme_constant_override("margin_bottom", 4 if compact else 5)
	btn.add_child(pad)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	pad.add_child(row)

	var text_col := _entry_label_color(kind, entry, false)

	var text_box := VBoxContainer.new()
	text_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_box.alignment = BoxContainer.ALIGNMENT_CENTER
	text_box.add_theme_constant_override("separation", 1)
	row.add_child(text_box)

	var main_lbl := Label.new()
	main_lbl.name = "MainLabel"
	main_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_lbl.text = String(entry["label"])
	main_lbl.add_theme_font_size_override("font_size", 15 if compact else (17 if is_cta else 16))
	main_lbl.add_theme_color_override("font_color", text_col)
	_apply_text_shadow(main_lbl)
	text_box.add_child(main_lbl)

	if show_sub:
		var sub_lbl := Label.new()
		sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sub_lbl.text = sub_text
		sub_lbl.add_theme_font_size_override("font_size", 11)
		sub_lbl.add_theme_color_override("font_color", SAND_TEXT_MUTED)
		_apply_text_shadow(sub_lbl)
		text_box.add_child(sub_lbl)

	var tag := Label.new()
	tag.name = "RightTag"
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tag.add_theme_font_size_override("font_size", 11)
	tag.add_theme_color_override("font_color", SAND_TEXT_ACTIVE)
	tag.text = "›"
	row.add_child(tag)

	btn.mouse_entered.connect(_on_button_hovered.bind(index))
	btn.pressed.connect(_on_button_pressed.bind(index))
	return btn


func _refresh_selection_visuals() -> void:
	var entries := rules.build_entries()
	var idle_style := _style_hero_idle if _is_hero_title else _style_modal_idle
	for i in _buttons.size():
		var btn := _buttons[i]
		var entry := entries[i] if i < entries.size() else {}
		var kind := String(entry.get("kind", "test"))
		var selected := i == rules.selected_index
		var is_primary := kind == "resume" or (kind == "start_new" and not rules.has_active_mission)
		var base_style := _style_primary if is_primary else idle_style
		var active_style := _style_selected if selected else base_style
		btn.add_theme_stylebox_override("normal", active_style)
		btn.add_theme_stylebox_override("hover", _style_selected)
		btn.add_theme_stylebox_override("pressed", _style_selected)
		var main_lbl := btn.find_child("MainLabel", true, false) as Label
		if main_lbl != null:
			main_lbl.add_theme_color_override("font_color", _entry_label_color(kind, entry, selected))
		var tag := btn.find_child("RightTag", true, false) as Label
		if tag != null:
			tag.visible = selected or kind == "start_new" or kind == "resume"
			tag.text = "[ENTER]" if selected and (kind == "start_new" or kind == "resume") else ("›" if selected else "")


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
