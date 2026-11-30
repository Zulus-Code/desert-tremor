class_name GpuHud
extends CanvasLayer
## Compact HUD: top-right GPU metrics, top-left combat/stealth state, bottom-left telemetry, and 3D lock-on reticle.

const UPDATE_INTERVAL := 0.5
const HINTS_KBM := "WASD — газ/руль · Space — тормоз · F/Tab — захват · Q/E — цель · ЛКМ — огонь · ПКМ — обзор · V — назад · C — камера · H — фары · Backspace — старт"
const HINTS_PAD := "RT/LT — газ/тормоз · LS — руль · LB — ручник · A — захват · D-Pad L/R — цель · RB — огонь · RS — обзор · B — назад · Y — камера · X — фары · Back — старт"

var _label: Label
var _mission_label: Label
var _notice_label: Label
var _drive_label: Label
var _hint_label: Label
var _reticle: _ReticleOverlay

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
		# Corner brackets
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
				var fsize := 14
				var tsize := font.get_string_size(marker_text, HORIZONTAL_ALIGNMENT_CENTER, -1, fsize)
				var tx := p.x - tsize.x * 0.5
				var ty := p.y + half + 17.0
				draw_rect(Rect2(tx - 5.0, ty - fsize, tsize.x + 10.0, fsize + 6.0), Color(0.05, 0.06, 0.07, 0.72))
				draw_string(font, Vector2(tx, ty), marker_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, marker_color)


func _ready() -> void:
	layer = 10
	_build_ui()
	_discover_sensors()
	_sample_proc_gfx()
	_refresh()


func _process(delta: float) -> void:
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

	# Top-right: GPU metrics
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

	# Top-left: Mission, Armor, Heat, Stealth
	var mission_box := VBoxContainer.new()
	mission_box.name = "MissionBox"
	mission_box.add_theme_constant_override("separation", 6)
	mission_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	add_child(mission_box)

	var mission_panel := PanelContainer.new()
	mission_panel.name = "MissionPanel"
	mission_panel.add_theme_stylebox_override("panel", style.duplicate())
	mission_box.add_child(mission_panel)

	_mission_label = Label.new()
	_mission_label.name = "MissionLabel"
	_mission_label.add_theme_font_size_override("font_size", 16)
	_mission_label.add_theme_color_override("font_color", Color(0.95, 0.94, 0.90))
	_mission_label.add_theme_constant_override("line_spacing", 3)
	mission_panel.add_child(_mission_label)

	_notice_label = Label.new()
	_notice_label.name = "NoticeLabel"
	_notice_label.add_theme_font_size_override("font_size", 16)
	_notice_label.add_theme_color_override("font_color", Color(1.0, 0.56, 0.24))
	_notice_label.text = ""
	mission_box.add_child(_notice_label)

	# Bottom-left: Speed & controls
	var drive_box := VBoxContainer.new()
	drive_box.name = "DriveBox"
	drive_box.add_theme_constant_override("separation", 6)
	drive_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	drive_box.grow_horizontal = Control.GROW_DIRECTION_END
	drive_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(drive_box)

	var drive_panel := PanelContainer.new()
	drive_panel.name = "DrivePanel"
	drive_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	drive_panel.add_theme_stylebox_override("panel", style.duplicate())
	drive_box.add_child(drive_panel)

	_drive_label = Label.new()
	_drive_label.name = "DriveLabel"
	_drive_label.add_theme_font_size_override("font_size", 18)
	_drive_label.add_theme_color_override("font_color", Color(0.95, 0.94, 0.90))
	_drive_label.text = "N · 0 км/ч · ТРАССА · Погоня"
	drive_panel.add_child(_drive_label)

	var hint_panel := PanelContainer.new()
	hint_panel.name = "HintPanel"
	var hint_style := style.duplicate() as StyleBoxFlat
	hint_style.bg_color = Color(0.07, 0.08, 0.09, 0.62)
	hint_style.content_margin_top = 5
	hint_style.content_margin_bottom = 5
	hint_panel.add_theme_stylebox_override("panel", hint_style)
	drive_box.add_child(hint_panel)

	_hint_label = Label.new()
	_hint_label.name = "HintLabel"
	_hint_label.add_theme_font_size_override("font_size", 14)
	_hint_label.add_theme_color_override("font_color", Color(0.84, 0.82, 0.76))
	_hint_label.text = HINTS_KBM
	hint_panel.add_child(_hint_label)


func set_drive_status(speed_mps: float, on_track: bool, cam_name: String, device: String = "kbm") -> void:
	if _drive_label != null:
		var kmh := roundi(absf(speed_mps) * 3.6)
		var gear := "R" if speed_mps < -0.3 else ("D" if speed_mps > 0.3 else "N")
		var surface := "ТРАССА" if on_track else "ПЕСОК"
		_drive_label.text = "%s · %d км/ч · %s · %s" % [gear, kmh, surface, cam_name]
	if _hint_label != null:
		_hint_label.text = HINTS_PAD if device == "gamepad" else HINTS_KBM


func set_combat_status(
	loco_hp: float,
	loco_max: float,
	attached_cars: int,
	player_hp: float,
	heat: float,
	overheated: bool,
	vis: float,
	headlights: bool,
	notice: String,
	victory: bool,
	defeat: bool
) -> void:
	if _mission_label == null:
		return
	var loco_pct := clampi(roundi(loco_hp * 100.0 / maxf(loco_max, 1.0)), 0, 100)
	var hp_pct := clampi(roundi(player_hp), 0, 100)
	var heat_pct := clampi(roundi(heat * 100.0), 0, 100)
	var stealth := "ОБНАРУЖЕН" if vis >= 0.42 else ("В ЛУЧЕ" if vis >= 0.16 else "ТЕНЬ")
	var lights := "ФАРЫ ВКЛ" if headlights else "ФАРЫ ВЫКЛ"
	var heat_tag := "ПЕРЕГРЕВ!" if overheated else ("%d%%" % heat_pct)
	_mission_label.text = "Локомотив: %d%% · Вагонов в сцепке: %d/4\nБроня: %d%% · Ствол: %s\nСкрытность: %s (%s)" % [
		loco_pct, attached_cars, hp_pct, heat_tag, stealth, lights
	]

	if victory:
		_notice_label.add_theme_color_override("font_color", Color(0.45, 0.95, 0.48))
		_notice_label.text = "ПОБЕДА! МЕГАПОЕЗД ОСТАНОВЛЕН — [Back] / [Backspace] для нового рейда"
	elif defeat:
		_notice_label.add_theme_color_override("font_color", Color(1.0, 0.32, 0.25))
		_notice_label.text = "БАГГИ ПОДБИТ — [Back] / [Backspace] для рестарта"
	else:
		_notice_label.add_theme_color_override("font_color", Color(1.0, 0.62, 0.24))
		_notice_label.text = notice


func update_reticle(camera: Camera3D, weapon_info: Dictionary, device: String) -> void:
	if _reticle == null or camera == null:
		return
	var locked: Dictionary = weapon_info.get("locked_target", {})
	var hover: Dictionary = weapon_info.get("hover_target", {})
	var nearest: Dictionary = weapon_info.get("nearest_target", {})
	var lock_key := "[A]" if device == "gamepad" else "[F]"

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
		_reticle.marker_text = "ЗАХВАТ: %s · %d м" % [target["label"], roundi(d_lock)]
	elif mode == "ready":
		var d_ready := camera.global_position.distance_to(wpos)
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
		else:
			_reticle.marker_text = "ПОДЪЕДЬ (<= %d м) · %s" % [int(LockRules.ACQUIRE_RANGE), target["label"]]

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
