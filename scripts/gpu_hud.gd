class_name GpuHud
extends CanvasLayer
## Compact top-right overlay showing FPS, GPU utilization (total + process), and GPU temperature.

const UPDATE_INTERVAL := 0.5

var _label: Label
var _drive_label: Label
var _hint_label: Label
var _busy_path := ""
var _temp_path := ""
var _gfx_fdinfo_path := ""
var _prev_gfx_ns := -1
var _prev_time_usec := 0
var _accum := 0.0
var _proc_gfx_pct := -1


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
	var panel := PanelContainer.new()
	panel.name = "GpuPanel"
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.08, 0.09, 0.74)
	style.border_color = Color(1.0, 1.0, 1.0, 0.16)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.grow_vertical = Control.GROW_DIRECTION_END
	add_child(panel)

	_label = Label.new()
	_label.name = "GpuLabel"
	_label.add_theme_font_size_override("font_size", 18)
	_label.add_theme_color_override("font_color", Color(0.95, 0.94, 0.90))
	_label.add_theme_constant_override("line_spacing", 2)
	panel.add_child(_label)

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
	_drive_label.text = "0 км/ч · ТРАССА · Погоня"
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
	_hint_label.text = "WASD / Стрелки — газ и руль · Пробел — тормоз · Q/E/R/F — турель · Мышь — обзор · V — назад · C — камера · H — фары · T — камуфляж · Backspace — старт"
	hint_panel.add_child(_hint_label)


func set_drive_status(speed_mps: float, on_track: bool, cam_name: String) -> void:
	if _drive_label == null:
		return
	var kmh := roundi(absf(speed_mps) * 3.6)
	var gear := "R" if speed_mps < -0.3 else ("D" if speed_mps > 0.3 else "N")
	var surface := "ТРАССА" if on_track else "ПЕСОК"
	_drive_label.text = "%s · %d км/ч · %s · %s" % [gear, kmh, surface, cam_name]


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
