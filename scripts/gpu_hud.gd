class_name GpuHud
extends CanvasLayer
## Minimalist HUD: top-right GPU metrics and bottom-left driving telemetry/control hints.

signal dialog_skip_requested

const UPDATE_INTERVAL := 0.5
const HINTS_KBM := "WASD — езда  ·  Shift — рывок  ·  F/ПКМ — захват  ·  ЛКМ/Пробел — огонь  ·  E — заряд  ·  Q/Tab — далее  ·  Backspace — рестарт  ·  Esc — меню"
const HINTS_PAD := "LS — руль  ·  RT/LT — газ/тормоз  ·  RB — рывок  ·  A — захват  ·  Y — огонь  ·  X — заряд  ·  B — далее  ·  Back — рестарт  ·  Start — меню"
const PORTRAIT_PATHS := {
	"rhonda": "res://assets/portraits/rhonda.png",
	"earl": "res://assets/portraits/earl.png",
	"val": "res://assets/portraits/val.png",
	"tech": "res://assets/portraits/tech.png",
}

var _label: Label
var _mission_box: VBoxContainer
var _mission_panel: PanelContainer
var _mission_label: Label
var _bomb_bar: ProgressBar
var _notice_label: Label
var _drive_box: VBoxContainer
var _drive_label: Label
var _hint_label: Label
var _reticle: _ReticleOverlay
var _radar: _RadarWidget

var _dialog_panel: PanelContainer
var _dialog_style: StyleBoxFlat
var _portrait_frame: PanelContainer
var _portrait_style: StyleBoxFlat
var _portrait_rect: TextureRect
var _dialog_speaker_lbl: Label
var _dialog_queue_lbl: Label
var _dialog_body_lbl: Label
var _dialog_timer_bar: ProgressBar
var _dialog_timer_fill: StyleBoxFlat
var _dialog_next_btn: Button
var _portraits: Dictionary = {}

var _busy_path := ""
var _temp_path := ""
var _gfx_fdinfo_path := ""
var _prev_gfx_ns := -1
var _prev_time_usec := 0
var _accum := 0.0
var _proc_gfx_pct := -1


class _ReticleOverlay extends Control:
	var has_marker := false
	var marker_pos := Vector2.ZERO
	var marker_color := Color.WHITE
	var marker_size := 22.0
	var marker_text := ""
	var hp_ratio := -1.0

	func _draw() -> void:
		if not has_marker:
			return
		var half := marker_size
		var corner := maxf(6.0, half * 0.42)
		var p := marker_pos
		var w := 2.4
		draw_line(p + Vector2(-half, -half), p + Vector2(-half + corner, -half), marker_color, w)
		draw_line(p + Vector2(-half, -half), p + Vector2(-half, -half + corner), marker_color, w)
		draw_line(p + Vector2(half, -half), p + Vector2(half - corner, -half), marker_color, w)
		draw_line(p + Vector2(half, -half), p + Vector2(half, -half + corner), marker_color, w)
		draw_line(p + Vector2(-half, half), p + Vector2(-half + corner, half), marker_color, w)
		draw_line(p + Vector2(-half, half), p + Vector2(-half, half - corner), marker_color, w)
		draw_line(p + Vector2(half, half), p + Vector2(half - corner, half), marker_color, w)
		draw_line(p + Vector2(half, half), p + Vector2(half, half - corner), marker_color, w)

		if hp_ratio >= 0.0:
			var bw := half * 2.0
			var bx := p.x - half
			var by := p.y - half - 9.0
			draw_rect(Rect2(bx, by, bw, 4.0), Color(0.08, 0.08, 0.08, 0.78))
			draw_rect(Rect2(bx, by, bw * clampf(hp_ratio, 0.0, 1.0), 4.0), marker_color)

		if not marker_text.is_empty():
			var font := ThemeDB.fallback_font
			if font != null:
				var fsize := 15
				var tsize := font.get_string_size(marker_text, HORIZONTAL_ALIGNMENT_CENTER, -1, fsize)
				var tx := p.x - tsize.x * 0.5
				var ty := p.y + half + 18.0
				draw_rect(Rect2(tx - 6.0, ty - fsize, tsize.x + 12.0, fsize + 7.0), Color(0.05, 0.06, 0.07, 0.76))
				draw_string(font, Vector2(tx, ty), marker_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, marker_color)


class _RadarWidget extends Control:
	var pings: Array = []
	var waypoint: Dictionary = {}
	var max_range := 60.0
	var pulse_time := 0.0
	var upgrade_enabled := false

	func _draw() -> void:
		var radius := minf(size.x, size.y) * 0.5 - 6.0
		var center := size * 0.5
		draw_circle(center, radius, Color(0.05, 0.07, 0.08, 0.70))
		draw_arc(center, radius, 0.0, TAU, 48, Color(0.70, 0.76, 0.72, 0.38), 1.5)

		for ring_m: float in [20.0, 40.0, 60.0]:
			if ring_m <= max_range:
				var rr := (ring_m / max_range) * radius
				var alpha := 0.24 if ring_m < max_range else 0.40
				draw_arc(center, rr, 0.0, TAU, 48, Color(0.58, 0.72, 0.62, alpha), 1.0)

		draw_line(center + Vector2(-radius, 0.0), center + Vector2(radius, 0.0), Color(0.58, 0.72, 0.62, 0.14), 1.0)
		draw_line(center + Vector2(0.0, -radius), center + Vector2(0.0, radius), Color(0.58, 0.72, 0.62, 0.14), 1.0)

		var tri := PackedVector2Array([
			center + Vector2(0.0, -6.0),
			center + Vector2(4.2, 4.0),
			center + Vector2(-4.2, 4.0),
		])
		draw_colored_polygon(tri, Color(0.88, 0.96, 0.90, 0.90))

		for item in pings:
			if not (item is Dictionary):
				continue
			var ping: Dictionary = item
			var dist := float(ping.get("distance", max_range))
			var r_norm := clampf(dist / maxf(max_range, 1.0), 0.0, 1.0)
			var ang_rad := deg_to_rad(float(ping.get("angle_deg", 0.0)))
			var dot_pos := center + Vector2(sin(ang_rad), -cos(ang_rad)) * (r_norm * radius)
			var strength := clampf(float(ping.get("strength", 0.0)), 0.0, 1.0)
			var col := Color(1.0, 0.88, 0.22).lerp(Color(1.0, 0.20, 0.14), strength)
			var dot_r := lerpf(3.2, 7.2, strength)
			var phase := String(ping.get("phase", WormRules.PHASE_DORMANT))
			if phase != WormRules.PHASE_DORMANT:
				var pulse := 1.0 + 0.26 * sin(pulse_time * 7.0)
				dot_r *= pulse
				if phase == WormRules.PHASE_ATTACK:
					draw_arc(dot_pos, dot_r + 3.5, 0.0, TAU, 20, Color(1.0, 0.25, 0.12, 0.75), 1.5)
			if upgrade_enabled and ping.has("heading"):
				var h_rad := deg_to_rad(float(ping["heading"]))
				var h_dir := Vector2(sin(h_rad), -cos(h_rad))
				draw_line(dot_pos - h_dir * dot_r, dot_pos - h_dir * (dot_r + 6.0), col, 2.0)
			draw_circle(dot_pos, dot_r, col)

		if bool(waypoint.get("active", false)):
			var wp_dist := float(waypoint.get("distance", 0.0))
			var wp_ang := deg_to_rad(float(waypoint.get("angle_deg", 0.0)))
			var wp_dir := Vector2(sin(wp_ang), -cos(wp_ang))
			var wp_perp := Vector2(-wp_dir.y, wp_dir.x)
			var wp_r := clampf(wp_dist / maxf(max_range, 1.0), 0.14, 1.0) * radius
			var wp_tip := center + wp_dir * (wp_r + 2.0)
			var wp_col := Color(0.35, 0.90, 0.84, 0.92) if String(waypoint.get("kind", "zone")) == "sector_teaser" else Color(1.0, 0.80, 0.24, 0.96)
			var wp_pulse := 1.0 + 0.18 * sin(pulse_time * 5.0)
			var chev := PackedVector2Array([
				wp_tip + wp_dir * (4.5 * wp_pulse),
				wp_tip - wp_dir * (4.5 * wp_pulse) + wp_perp * (5.0 * wp_pulse),
				wp_tip - wp_dir * (4.5 * wp_pulse) - wp_perp * (5.0 * wp_pulse),
			])
			draw_colored_polygon(chev, wp_col)
			var font := ThemeDB.fallback_font
			if font != null:
				var d_txt := "%d м" % roundi(wp_dist)
				var tsize := font.get_string_size(d_txt, HORIZONTAL_ALIGNMENT_CENTER, -1, 12)
				draw_string(font, Vector2(center.x - tsize.x * 0.5, size.y - 10.0), d_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, wp_col)


func _ready() -> void:
	layer = 10
	_load_portraits()
	_build_ui()
	_discover_sensors()
	_sample_proc_gfx()
	_refresh()


func _load_portraits() -> void:
	for sp_id: String in PORTRAIT_PATHS.keys():
		var path := String(PORTRAIT_PATHS[sp_id])
		if ResourceLoader.exists(path):
			var tex := load(path) as Texture2D
			if tex != null:
				_portraits[sp_id] = tex


func _process(delta: float) -> void:
	if _radar != null and _radar.visible:
		_radar.pulse_time += delta
		if not _radar.pings.is_empty() or bool(_radar.waypoint.get("active", false)):
			_radar.queue_redraw()
	_accum += delta
	if _accum >= UPDATE_INTERVAL:
		_accum = 0.0
		_sample_proc_gfx()
		_refresh()


func _build_ui() -> void:
	_reticle = _ReticleOverlay.new()
	_reticle.name = "TargetReticle"
	_reticle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_reticle)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.08, 0.09, 0.74)
	style.border_color = Color(1.0, 1.0, 1.0, 0.16)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8

	var gpu_panel := PanelContainer.new()
	gpu_panel.name = "GpuPanel"
	gpu_panel.add_theme_stylebox_override("panel", style)
	gpu_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	gpu_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	gpu_panel.grow_vertical = Control.GROW_DIRECTION_END
	add_child(gpu_panel)

	_label = Label.new()
	_label.name = "GpuLabel"
	_label.add_theme_font_size_override("font_size", 18)
	_label.add_theme_color_override("font_color", Color(0.95, 0.94, 0.90))
	_label.add_theme_constant_override("line_spacing", 2)
	gpu_panel.add_child(_label)

	_mission_box = VBoxContainer.new()
	_mission_box.name = "MissionBox"
	_mission_box.add_theme_constant_override("separation", 6)
	_mission_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	add_child(_mission_box)

	_mission_panel = PanelContainer.new()
	_mission_panel.name = "MissionPanel"
	_mission_panel.visible = false
	_mission_panel.add_theme_stylebox_override("panel", style.duplicate())
	_mission_box.add_child(_mission_panel)

	var mission_content := VBoxContainer.new()
	mission_content.name = "MissionContent"
	mission_content.add_theme_constant_override("separation", 5)
	_mission_panel.add_child(mission_content)

	_mission_label = Label.new()
	_mission_label.name = "MissionLabel"
	_mission_label.add_theme_font_size_override("font_size", 17)
	_mission_label.add_theme_color_override("font_color", Color(0.95, 0.94, 0.90))
	_mission_label.add_theme_constant_override("line_spacing", 3)
	mission_content.add_child(_mission_label)

	_bomb_bar = ProgressBar.new()
	_bomb_bar.name = "BombPlaceBar"
	_bomb_bar.min_value = 0.0
	_bomb_bar.max_value = 1.0
	_bomb_bar.value = 0.0
	_bomb_bar.show_percentage = false
	_bomb_bar.custom_minimum_size = Vector2(0.0, 6.0)
	_bomb_bar.visible = false
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.16, 0.17, 0.19, 0.90)
	bar_bg.set_corner_radius_all(3)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = Color(1.0, 0.72, 0.20, 0.95)
	bar_fill.set_corner_radius_all(3)
	_bomb_bar.add_theme_stylebox_override("background", bar_bg)
	_bomb_bar.add_theme_stylebox_override("fill", bar_fill)
	mission_content.add_child(_bomb_bar)

	_notice_label = Label.new()
	_notice_label.name = "NoticeLabel"
	_notice_label.custom_minimum_size = Vector2(480.0, 0.0)
	_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice_label.add_theme_font_size_override("font_size", 17)
	_notice_label.add_theme_color_override("font_color", Color(1.0, 0.76, 0.32))
	_notice_label.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.06, 0.92))
	_notice_label.add_theme_constant_override("outline_size", 4)
	_notice_label.text = ""
	_mission_box.add_child(_notice_label)

	_drive_box = VBoxContainer.new()
	_drive_box.name = "DriveBox"
	_drive_box.add_theme_constant_override("separation", 6)
	_drive_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	_drive_box.grow_horizontal = Control.GROW_DIRECTION_END
	_drive_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_drive_box)

	var drive_panel := PanelContainer.new()
	drive_panel.name = "DrivePanel"
	drive_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	drive_panel.add_theme_stylebox_override("panel", style.duplicate())
	_drive_box.add_child(drive_panel)

	_drive_label = Label.new()
	_drive_label.name = "DriveLabel"
	_drive_label.add_theme_font_size_override("font_size", 18)
	_drive_label.add_theme_color_override("font_color", Color(0.95, 0.94, 0.90))
	_drive_label.text = "0 км/ч · ТРАССА"
	drive_panel.add_child(_drive_label)

	var hint_panel := PanelContainer.new()
	hint_panel.name = "HintPanel"
	var hint_style := style.duplicate() as StyleBoxFlat
	hint_style.bg_color = Color(0.07, 0.08, 0.09, 0.65)
	hint_style.content_margin_top = 5
	hint_style.content_margin_bottom = 5
	hint_panel.add_theme_stylebox_override("panel", hint_style)
	_drive_box.add_child(hint_panel)

	_hint_label = Label.new()
	_hint_label.name = "HintLabel"
	_hint_label.add_theme_font_size_override("font_size", 13)
	_hint_label.add_theme_color_override("font_color", Color(0.88, 0.86, 0.80))
	_hint_label.text = HINTS_KBM
	hint_panel.add_child(_hint_label)

	_build_dialog_box()

	_radar = _RadarWidget.new()
	_radar.name = "SeismicRadar"
	_radar.custom_minimum_size = Vector2(172.0, 172.0)
	_radar.size = Vector2(172.0, 172.0)
	_radar.anchor_left = 1.0
	_radar.anchor_top = 1.0
	_radar.anchor_right = 1.0
	_radar.anchor_bottom = 1.0
	_radar.offset_left = -188.0
	_radar.offset_top = -188.0
	_radar.offset_right = -16.0
	_radar.offset_bottom = -16.0
	_radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_radar.visible = false
	add_child(_radar)


func set_radar(pings: Array, max_range: float, waypoint: Dictionary = {}) -> void:
	if _radar == null:
		return
	_radar.visible = true
	_radar.pings = pings
	_radar.waypoint = waypoint
	_radar.max_range = maxf(max_range, 1.0)
	_radar.queue_redraw()


func set_radar_visible(show_radar: bool) -> void:
	if _radar != null:
		_radar.visible = show_radar


func set_radar_upgrade(enabled: bool) -> void:
	if _radar != null and _radar.upgrade_enabled != enabled:
		_radar.upgrade_enabled = enabled
		_radar.queue_redraw()


func set_menu_mode(menu_open: bool) -> void:
	if _mission_box != null:
		_mission_box.visible = not menu_open
	if _drive_box != null:
		_drive_box.visible = not menu_open
	if menu_open:
		if _dialog_panel != null:
			_dialog_panel.visible = false
		set_radar_visible(false)
		if _reticle != null:
			_reticle.has_marker = false
			_reticle.queue_redraw()


func is_dialog_pointer_blocked() -> bool:
	if _dialog_panel == null or not _dialog_panel.visible:
		return false
	var vp := get_viewport()
	if vp == null:
		return false
	return _dialog_panel.get_global_rect().has_point(vp.get_mouse_position())


func _build_dialog_box() -> void:
	_dialog_style = StyleBoxFlat.new()
	_dialog_style.bg_color = Color(0.05, 0.06, 0.09, 0.92)
	_dialog_style.border_color = Color(0.48, 0.92, 0.90, 0.88)
	_dialog_style.set_border_width_all(2)
	_dialog_style.set_corner_radius_all(8)
	_dialog_style.content_margin_left = 12
	_dialog_style.content_margin_right = 12
	_dialog_style.content_margin_top = 10
	_dialog_style.content_margin_bottom = 10

	_dialog_panel = PanelContainer.new()
	_dialog_panel.name = "DialogPanel"
	_dialog_panel.anchor_left = 0.5
	_dialog_panel.anchor_right = 0.5
	_dialog_panel.anchor_top = 1.0
	_dialog_panel.anchor_bottom = 1.0
	_dialog_panel.offset_left = -340.0
	_dialog_panel.offset_right = 340.0
	_dialog_panel.offset_top = -186.0
	_dialog_panel.offset_bottom = -64.0
	_dialog_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_dialog_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_dialog_panel.custom_minimum_size = Vector2(680.0, 114.0)
	_dialog_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_dialog_panel.visible = false
	_dialog_panel.add_theme_stylebox_override("panel", _dialog_style)
	add_child(_dialog_panel)

	var hbox := HBoxContainer.new()
	hbox.name = "DialogRow"
	hbox.add_theme_constant_override("separation", 12)
	_dialog_panel.add_child(hbox)

	_portrait_style = StyleBoxFlat.new()
	_portrait_style.bg_color = Color(0.09, 0.12, 0.16, 1.0)
	_portrait_style.border_color = Color(0.48, 0.92, 0.90, 0.85)
	_portrait_style.set_border_width_all(2)
	_portrait_style.set_corner_radius_all(6)
	_portrait_style.content_margin_left = 2
	_portrait_style.content_margin_right = 2
	_portrait_style.content_margin_top = 2
	_portrait_style.content_margin_bottom = 2

	_portrait_frame = PanelContainer.new()
	_portrait_frame.name = "PortraitFrame"
	_portrait_frame.custom_minimum_size = Vector2(88.0, 88.0)
	_portrait_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_portrait_frame.add_theme_stylebox_override("panel", _portrait_style)
	hbox.add_child(_portrait_frame)

	_portrait_rect = TextureRect.new()
	_portrait_rect.name = "PortraitTexture"
	_portrait_rect.custom_minimum_size = Vector2(82.0, 82.0)
	_portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait_frame.add_child(_portrait_rect)

	var mid := VBoxContainer.new()
	mid.name = "DialogTextCol"
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 5)
	hbox.add_child(mid)

	var hdr := HBoxContainer.new()
	hdr.name = "DialogHeader"
	mid.add_child(hdr)

	_dialog_speaker_lbl = Label.new()
	_dialog_speaker_lbl.name = "SpeakerLabel"
	_dialog_speaker_lbl.add_theme_font_size_override("font_size", 15)
	_dialog_speaker_lbl.add_theme_color_override("font_color", Color(0.48, 0.92, 0.90))
	hdr.add_child(_dialog_speaker_lbl)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(spacer)

	_dialog_queue_lbl = Label.new()
	_dialog_queue_lbl.name = "QueueLabel"
	_dialog_queue_lbl.add_theme_font_size_override("font_size", 12)
	_dialog_queue_lbl.add_theme_color_override("font_color", Color(0.76, 0.78, 0.82))
	hdr.add_child(_dialog_queue_lbl)

	_dialog_body_lbl = Label.new()
	_dialog_body_lbl.name = "DialogBody"
	_dialog_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dialog_body_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_dialog_body_lbl.add_theme_font_size_override("font_size", 16)
	_dialog_body_lbl.add_theme_color_override("font_color", Color(0.96, 0.95, 0.91))
	_dialog_body_lbl.add_theme_constant_override("line_spacing", 2)
	mid.add_child(_dialog_body_lbl)

	_dialog_timer_bar = ProgressBar.new()
	_dialog_timer_bar.name = "DialogTimerBar"
	_dialog_timer_bar.min_value = 0.0
	_dialog_timer_bar.max_value = 1.0
	_dialog_timer_bar.value = 1.0
	_dialog_timer_bar.show_percentage = false
	_dialog_timer_bar.custom_minimum_size = Vector2(0.0, 3.0)
	var t_bg := StyleBoxFlat.new()
	t_bg.bg_color = Color(0.14, 0.16, 0.20, 0.90)
	_dialog_timer_fill = StyleBoxFlat.new()
	_dialog_timer_fill.bg_color = Color(0.48, 0.92, 0.90, 0.92)
	_dialog_timer_bar.add_theme_stylebox_override("background", t_bg)
	_dialog_timer_bar.add_theme_stylebox_override("fill", _dialog_timer_fill)
	mid.add_child(_dialog_timer_bar)

	var btn_box := VBoxContainer.new()
	btn_box.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_child(btn_box)

	var btn_normal := StyleBoxFlat.new()
	btn_normal.bg_color = Color(0.12, 0.15, 0.20, 0.95)
	btn_normal.border_color = Color(1.0, 0.80, 0.34, 0.65)
	btn_normal.set_border_width_all(1)
	btn_normal.set_corner_radius_all(6)
	btn_normal.content_margin_left = 10
	btn_normal.content_margin_right = 10
	btn_normal.content_margin_top = 8
	btn_normal.content_margin_bottom = 8
	var btn_hover := btn_normal.duplicate() as StyleBoxFlat
	btn_hover.bg_color = Color(0.22, 0.24, 0.28, 0.98)
	btn_hover.border_color = Color(1.0, 0.84, 0.38, 1.0)

	_dialog_next_btn = Button.new()
	_dialog_next_btn.name = "DialogNextButton"
	_dialog_next_btn.text = "Далее →\n[Q / Tab]"
	_dialog_next_btn.focus_mode = Control.FOCUS_NONE
	_dialog_next_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_dialog_next_btn.custom_minimum_size = Vector2(96.0, 62.0)
	_dialog_next_btn.add_theme_font_size_override("font_size", 14)
	_dialog_next_btn.add_theme_color_override("font_color", Color(1.0, 0.86, 0.44))
	_dialog_next_btn.add_theme_stylebox_override("normal", btn_normal)
	_dialog_next_btn.add_theme_stylebox_override("hover", btn_hover)
	_dialog_next_btn.add_theme_stylebox_override("pressed", btn_hover)
	_dialog_next_btn.pressed.connect(func() -> void: dialog_skip_requested.emit())
	btn_box.add_child(_dialog_next_btn)


func set_drive_status(
	speed_mps: float,
	on_track: bool,
	device: String = "kbm",
	boost_cd: float = 0.0,
	boosting: bool = false
) -> void:
	if _drive_label != null:
		var kmh := roundi(absf(speed_mps) * 3.6)
		var gear := "R" if speed_mps < -0.3 else ("D" if speed_mps > 0.3 else "N")
		var surface := "ТРАССА" if on_track else "ПЕСОК"
		var boost_key := "[RB]" if device == "gamepad" else "[Shift]"
		var boost_line := "\nРывок: ГОТОВ %s" % boost_key
		if boosting:
			boost_line = "\nРывок: АКТИВЕН (шум++)"
		elif boost_cd > 0.05:
			boost_line = "\nРывок: %.1f с" % boost_cd
		_drive_label.text = "%s · %d км/ч · %s%s" % [gear, kmh, surface, boost_line]
	if _hint_label != null:
		_hint_label.text = HINTS_PAD if device == "gamepad" else HINTS_KBM


func set_combat_status(
	worms_alive: int,
	worms_total: int,
	player_hp: float,
	noise_m: float,
	objective: String,
	notice: String,
	victory: bool,
	defeat: bool,
	device: String = "kbm",
	extra: Dictionary = {}
) -> void:
	if _mission_label == null:
		return
	if _mission_panel != null:
		_mission_panel.visible = true
	var max_hp := maxf(float(extra.get("player_max_hp", 100.0)), 1.0)
	var hp_cur := clampi(roundi(player_hp), 0, roundi(max_hp))
	var max_hp_i := roundi(max_hp)
	var has_armor := bool(extra.get("armor_upgrade", false))
	var armor_tag := " [+БРОНЯ]" if has_armor else ""
	var armor_str := "%d/%d%s" % [hp_cur, max_hp_i, armor_tag] if max_hp_i > 100 else "%d%%%s" % [clampi(roundi(player_hp), 0, 100), armor_tag]
	var title := String(extra.get("mission_title", "Миссия 1: Пропавший скот"))
	var mission_no := int(extra.get("mission_no", 1))
	var campaign_mode := String(extra.get("campaign_mode", CampaignRules.MODE_ACTIVE))
	var bomb_state := String(extra.get("bomb_state", ""))
	var bomb_line := ""
	if campaign_mode == CampaignRules.MODE_ACTIVE and bomb_state == BombRules.STATE_ARMED:
		if mission_no == 4:
			bomb_line = "\nБомбы: 2/2 · %.1f с" % float(extra.get("bomb_fuse_remaining", 0.0))
		else:
			bomb_line = "\nБомба: %.1f с" % float(extra.get("bomb_fuse_remaining", 0.0))
	elif campaign_mode == CampaignRules.MODE_ACTIVE and mission_no == 4:
		var m4_placed := int(extra.get("m4_bombs_placed", 0))
		var m4_total := int(extra.get("m4_bombs_total", 2))
		bomb_line = "\nЗаряды: %d/%d" % [m4_placed, m4_total]
	var rock_tag := " · НА СКАЛЕ" if (campaign_mode == CampaignRules.MODE_ACTIVE and bool(extra.get("buggy_on_rock", false))) else ""
	var station_line := ""
	if campaign_mode == CampaignRules.MODE_ACTIVE and mission_no == 3:
		var st_hp := float(extra.get("station_hp", StationRules.STATION_HP))
		var st_max := maxf(float(extra.get("station_max_hp", StationRules.STATION_HP)), 1.0)
		var st_pct := clampi(roundi((st_hp / st_max) * 100.0), 0, 100)
		var wave_num := int(extra.get("wave_num", 1))
		var wave_total := int(extra.get("wave_total", StationRules.WAVE_SIZES.size()))
		station_line = "\nВолна %d/%d · Станция %d%%" % [wave_num, wave_total, st_pct]
	var status_row := ""
	if campaign_mode == CampaignRules.MODE_ACTIVE:
		status_row = "Черви: %d/%d · Броня: %s · Шум: %d м%s%s%s" % [
			worms_alive, worms_total, armor_str, roundi(noise_m), rock_tag, bomb_line, station_line
		]
	else:
		status_row = "Броня: %s · Шум: %d м" % [armor_str, roundi(noise_m)]
	_mission_label.text = "%s\nЦель: %s\n%s" % [title, objective, status_row]
	if _bomb_bar != null:
		var placing := campaign_mode == CampaignRules.MODE_ACTIVE and bomb_state == BombRules.STATE_PLACING
		_bomb_bar.visible = placing
		_bomb_bar.value = clampf(float(extra.get("bomb_progress", 0.0)), 0.0, 1.0)

	var restart_btn := "[Back]" if device == "gamepad" else "[Backspace]"
	var radio_body := String(extra.get("radio_body", ""))
	var speaker_id := String(extra.get("radio_speaker", ""))
	var speaker_title := String(extra.get("radio_speaker_title", ""))
	var radio_progress := float(extra.get("radio_progress", 0.0))
	var queue_rem := int(extra.get("radio_queue_remaining", 0))

	if defeat:
		_notice_label.add_theme_color_override("font_color", Color(1.0, 0.32, 0.25))
		var station_broken := mission_no == 3 and float(extra.get("station_hp", 1.0)) <= 0.0
		var defeat_title := "СТАНЦИЯ РАЗРУШЕНА" if station_broken else "БАГГИ УНИЧТОЖЕН"
		_notice_label.text = "%s — %s для рестарта зоны · [Esc] — меню" % [defeat_title, restart_btn]
	elif victory and campaign_mode == CampaignRules.MODE_ACTIVE:
		_notice_label.add_theme_color_override("font_color", Color(0.45, 0.95, 0.48))
		_notice_label.text = "МИССИЯ ВЫПОЛНЕНА! [Enter] — цель на радаре · [Esc] — меню"
	elif radio_body.is_empty() and not notice.is_empty():
		_notice_label.add_theme_color_override("font_color", _speaker_id_color(speaker_id))
		_notice_label.text = notice
	else:
		_notice_label.text = ""

	_update_dialog_panel(speaker_id, speaker_title, radio_body, radio_progress, queue_rem, device)


func _update_dialog_panel(
	speaker_id: String,
	speaker_title: String,
	body: String,
	progress: float,
	queue_rem: int,
	device: String
) -> void:
	if _dialog_panel == null:
		return
	if body.is_empty():
		_dialog_panel.visible = false
		return

	_dialog_panel.visible = true
	var col := _speaker_id_color(speaker_id)
	if _dialog_style != null:
		_dialog_style.border_color = Color(col.r, col.g, col.b, 0.88)
	if _portrait_style != null:
		_portrait_style.border_color = Color(col.r, col.g, col.b, 0.85)
	if _dialog_timer_fill != null:
		_dialog_timer_fill.bg_color = Color(col.r, col.g, col.b, 0.92)
	if _dialog_speaker_lbl != null:
		_dialog_speaker_lbl.text = speaker_title if not speaker_title.is_empty() else "РАЦИЯ PSS"
		_dialog_speaker_lbl.add_theme_color_override("font_color", col)
	if _dialog_queue_lbl != null:
		_dialog_queue_lbl.text = "Ещё %d репл." % queue_rem if queue_rem > 0 else "РАЦИЯ PSS"
	if _dialog_body_lbl != null:
		_dialog_body_lbl.text = body
	if _dialog_timer_bar != null:
		_dialog_timer_bar.value = clampf(progress, 0.0, 1.0)
	if _portrait_rect != null:
		_portrait_rect.texture = _portraits.get(speaker_id, null) as Texture2D
	if _dialog_next_btn != null:
		_dialog_next_btn.text = "Далее →\n[B]" if device == "gamepad" else "Далее →\n[Q / Tab]"


func _speaker_id_color(speaker_id: String) -> Color:
	if speaker_id == "rhonda":
		return Color(0.45, 0.92, 0.90)
	if speaker_id == "val":
		return Color(1.0, 0.80, 0.36)
	if speaker_id == "earl":
		return Color(1.0, 0.60, 0.30)
	if speaker_id == "tech":
		return Color(0.56, 0.84, 1.0)
	return Color(1.0, 0.76, 0.32)


func update_reticle(camera: Camera3D, weapon_info: Dictionary, device: String) -> void:
	if _reticle == null or camera == null:
		return
	var locked: Dictionary = weapon_info.get("locked_target", {})
	var hover: Dictionary = weapon_info.get("hover_target", {})
	var nearest: Dictionary = weapon_info.get("nearest_target", {})
	var lock_key := "[A]" if device == "gamepad" else "[F / ПКМ]"
	var fire_key := "[Y]" if device == "gamepad" else "[ЛКМ / Пробел]"

	var target := {}
	var mode := ""
	if not locked.is_empty():
		target = locked
		mode = "locked"
	elif not hover.is_empty():
		target = hover
		mode = "ready"
	elif not nearest.is_empty():
		target = nearest
		mode = "far"

	if target.is_empty():
		_reticle.has_marker = false
		_reticle.queue_redraw()
		return

	var wpos: Vector3 = target["pos"]
	if camera.is_position_behind(wpos):
		_reticle.has_marker = false
		_reticle.queue_redraw()
		return

	var screen_p := camera.unproject_position(wpos)
	var dist := camera.global_position.distance_to(wpos)
	_reticle.has_marker = true
	_reticle.marker_pos = screen_p

	if mode == "locked":
		var d_lock := float(target.get("distance", dist))
		_reticle.marker_color = Color(1.0, 0.34, 0.16)
		_reticle.marker_size = 26.0
		_reticle.hp_ratio = float(target["hp"]) / maxf(float(target["max_hp"]), 1.0)
		_reticle.marker_text = "%s · %d м · Огонь %s" % [target["label"], roundi(d_lock), fire_key]
	elif mode == "ready":
		_reticle.marker_color = Color(1.0, 0.86, 0.26)
		_reticle.marker_size = 22.0
		_reticle.hp_ratio = -1.0
		_reticle.marker_text = "%s ЗАХВАТ · %s" % [lock_key, target["label"]]
	else:
		var reason := String(weapon_info.get("nearest_reason", ""))
		_reticle.marker_color = Color(0.75, 0.78, 0.80, 0.75)
		_reticle.marker_size = 16.0
		_reticle.hp_ratio = -1.0
		if reason == "blocked":
			_reticle.marker_text = "ПРЕПЯТСТВИЕ · %s" % target["label"]
		elif reason == "out_of_angle":
			_reticle.marker_text = "ВНЕ УГЛА ТУРЕЛИ · %s" % target["label"]
		else:
			_reticle.marker_text = "ПОДЪЕДЬ (<= %d м)" % int(LockRules.ACQUIRE_RANGE)

	_reticle.queue_redraw()


func _discover_sensors() -> void:
	if DirAccess.dir_exists_absolute("/sys/class/drm"):
		for d in DirAccess.get_directories_at("/sys/class/drm"):
			if not d.begins_with("card") or d.contains("-"):
				continue
			var busy := "/sys/class/drm/%s/device/gpu_busy_percent" % d
			if not FileAccess.file_exists(busy):
				continue
			_busy_path = busy
			var hwmon_dir := "/sys/class/drm/%s/device/hwmon" % d
			if DirAccess.dir_exists_absolute(hwmon_dir):
				for h in DirAccess.get_directories_at(hwmon_dir):
					var tp := "%s/%s/temp1_input" % [hwmon_dir, h]
					if FileAccess.file_exists(tp):
						_temp_path = tp
						break
			break

	if DirAccess.dir_exists_absolute("/proc/self/fdinfo"):
		for fn in DirAccess.get_files_at("/proc/self/fdinfo"):
			var p := "/proc/self/fdinfo/" + fn
			if _read_fdinfo_gfx_ns(p) >= 0:
				_gfx_fdinfo_path = p
				break


func _sample_proc_gfx() -> void:
	if _gfx_fdinfo_path.is_empty():
		return
	var cur_ns := _read_fdinfo_gfx_ns(_gfx_fdinfo_path)
	var cur_usec := Time.get_ticks_usec()
	if cur_ns >= 0 and _prev_gfx_ns >= 0 and cur_usec > _prev_time_usec:
		var dt_ns := float(cur_usec - _prev_time_usec) * 1000.0
		_proc_gfx_pct = clampi(roundi(float(cur_ns - _prev_gfx_ns) * 100.0 / dt_ns), 0, 100)
	_prev_gfx_ns = cur_ns
	_prev_time_usec = cur_usec


func _refresh() -> void:
	var fps := roundi(Engine.get_frames_per_second())

	var gpu_str := "—"
	if not _busy_path.is_empty():
		var raw_busy := _read_sysfs_line(_busy_path)
		if raw_busy.is_valid_int():
			gpu_str = "%d%%" % raw_busy.to_int()
			if _proc_gfx_pct >= 0:
				gpu_str += " (игра %d%%)" % _proc_gfx_pct

	var temp_str := "—"
	if not _temp_path.is_empty():
		var raw_temp := _read_sysfs_line(_temp_path)
		if raw_temp.is_valid_int():
			temp_str = "%d °C" % roundi(float(raw_temp.to_int()) / 1000.0)

	_label.text = "FPS: %d\nGPU: %s\nТемп: %s" % [fps, gpu_str, temp_str]


func _read_sysfs_line(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var line := f.get_line().strip_edges()
	f.close()
	return line


func _read_fdinfo_gfx_ns(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return -1
	var res := -1
	while not f.eof_reached():
		var line := f.get_line()
		if line.begins_with("drm-engine-gfx:"):
			var parts := line.split(":", false)
			if parts.size() >= 2:
				var num_str := parts[1].strip_edges().split(" ")[0]
				if num_str.is_valid_int():
					res = num_str.to_int()
			break
	f.close()
	return res
