class_name GpuHud
extends CanvasLayer
## Clean gameplay HUD: mission objective, driving telemetry, radar, compass and contextual prompts.

signal dialog_skip_requested

const PORTRAIT_PATHS := {
	"rhonda": "res://assets/portraits/rhonda.png",
	"earl": "res://assets/portraits/earl.png",
	"badger": "res://assets/portraits/badger.png",
	"val": "res://assets/portraits/val.png",
	"tech": "res://assets/portraits/tech.png",
	"geotec_agent": "res://assets/portraits/geotec_agent.png",
}
const HUD_BLUR_SHADER_PATH := "res://shaders/hud_blur.gdshader"
const MISSION_PANEL_WIDTH := 336.0

var _corner_hint_panel: PanelContainer
var _corner_hint_label: Label
var _mission_box: VBoxContainer
var _mission_panel: PanelContainer
var _mission_tag_label: Label
var _mission_title_label: Label
var _mission_label: Label
var _bomb_bar: ProgressBar
var _notice_panel: PanelContainer
var _notice_style: StyleBoxFlat
var _notice_blur_mat: ShaderMaterial
var _notice_label: Label
var _context_center: CenterContainer
var _context_panel: PanelContainer
var _context_label: Label
var _drive_box: VBoxContainer
var _buggy_panel: PanelContainer
var _gear_panel: PanelContainer
var _gear_style: StyleBoxFlat
var _gear_lbl: Label
var _speed_val_lbl: Label
var _surface_panel: PanelContainer
var _surface_style: StyleBoxFlat
var _surface_lbl: Label
var _armor_val_lbl: Label
var _armor_bar: ProgressBar
var _armor_fill: StyleBoxFlat
var _noise_val_lbl: Label
var _noise_bar: ProgressBar
var _noise_fill: StyleBoxFlat
var _cargo_val_lbl: Label
var _cargo_bar: ProgressBar
var _cargo_fill: StyleBoxFlat
var _heat_val_lbl: Label
var _heat_bar: ProgressBar
var _heat_fill: StyleBoxFlat
var _boost_slot_panel: PanelContainer
var _boost_slot_style: StyleBoxFlat
var _boost_slot_lbl: Label
var _boost_slot_bar: ProgressBar
var _boost_slot_fill: StyleBoxFlat
var _decoy_slot_panel: PanelContainer
var _decoy_slot_style: StyleBoxFlat
var _decoy_slot_lbl: Label
var _decoy_slot_bar: ProgressBar
var _decoy_slot_fill: StyleBoxFlat
var _reticle: _ReticleOverlay
var _radar: _RadarWidget
var _compass_panel: PanelContainer
var _compass: _CompassWidget
var _map_panel: PanelContainer
var _map_canvas: _WorldMapCanvas
var _map_info_lbl: Label
var _map_close_btn: Button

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

var _outro_hud_hidden := false
var _last_on_rock := false
var _last_in_tunnel := false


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


class _CompassWidget extends Control:
	var heading_deg := 0.0
	var markers: Array = []
	var pulse_time := 0.0

	func _draw() -> void:
		var font := ThemeDB.fallback_font
		var w := size.x
		var h := size.y
		var cx := w * 0.5
		var pad_x := 22.0
		var half_w := maxf((w - pad_x * 2.0) * 0.5, 40.0)
		var track_y := 22.0

		draw_line(Vector2(pad_x, track_y), Vector2(w - pad_x, track_y), Color(0.65, 0.72, 0.68, 0.34), 1.0)
		var ticks := NavigationRules.compass_ticks(heading_deg)
		for t in ticks:
			var nx := float(t["norm_x"])
			var tx := cx + nx * half_w
			var major := bool(t["major"])
			var tick_len := 7.0 if major else 4.0
			var tick_col := Color(0.88, 0.90, 0.84, 0.72) if major else Color(0.66, 0.70, 0.68, 0.36)
			draw_line(Vector2(tx, track_y - tick_len), Vector2(tx, track_y), tick_col, 1.5 if major else 1.0)
			var lbl := String(t["label"])
			if major and not lbl.is_empty() and font != null:
				var col := Color(1.0, 0.52, 0.34, 0.96) if lbl == "С" else Color(0.88, 0.92, 0.88, 0.88)
				var ts := font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_CENTER, -1, 12)
				draw_string(font, Vector2(tx - ts.x * 0.5, 13.0), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)

		var lubber := PackedVector2Array([
			Vector2(cx, track_y + 2.0),
			Vector2(cx - 4.0, track_y + 8.0),
			Vector2(cx + 4.0, track_y + 8.0),
		])
		draw_colored_polygon(lubber, Color(0.95, 0.96, 0.94, 0.82))

		var sorted := markers.duplicate()
		sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return int(a.get("priority", 0)) > int(b.get("priority", 0))
		)

		var primary: Dictionary = {}
		var secondary_repair: Dictionary = {}
		for item in sorted:
			if not (item is Dictionary):
				continue
			var m := item as Dictionary
			var kind := String(m.get("kind", NavigationRules.KIND_OBJECTIVE))
			var col := GpuHud.nav_kind_color(kind)
			var edge := int(m.get("edge", 0))
			var prio := int(m.get("priority", 0))
			if prio == 0:
				primary = m
			elif kind == NavigationRules.KIND_REPAIR:
				secondary_repair = m

			var pulse := 1.0 + 0.16 * sin(pulse_time * 7.0) if kind == NavigationRules.KIND_URGENT else 1.0
			if edge == 0:
				var mx := cx + float(m.get("norm_x", 0.0)) * half_w
				var r := (6.0 if prio == 0 else 4.5) * pulse
				var icon_y := track_y - 4.0
				var pip := PackedVector2Array([
					Vector2(mx, icon_y + r),
					Vector2(mx + r, icon_y - r * 0.55),
					Vector2(mx - r, icon_y - r * 0.55),
				])
				draw_colored_polygon(pip, col)
				var short_txt := String(m.get("short_label", ""))
				if not short_txt.is_empty() and font != null and prio > 0:
					var st_sz := font.get_string_size(short_txt, HORIZONTAL_ALIGNMENT_CENTER, -1, 10)
					draw_string(font, Vector2(mx - st_sz.x * 0.5, 11.0), short_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col)
			else:
				var ax := 9.0 if edge < 0 else (w - 9.0)
				var dir_s := -1.0 if edge < 0 else 1.0
				var tip := PackedVector2Array([
					Vector2(ax + dir_s * 6.0 * pulse, 17.0),
					Vector2(ax - dir_s * 3.0 * pulse, 11.0),
					Vector2(ax - dir_s * 3.0 * pulse, 23.0),
				])
				draw_colored_polygon(tip, col)

		if font != null:
			var hdg_str := "%s %03d°" % [NavigationRules.heading_label(heading_deg), roundi(fposmod(heading_deg, 360.0)) % 360]
			draw_string(font, Vector2(pad_x, h - 4.0), hdg_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.75, 0.80, 0.78, 0.84))
			if not primary.is_empty():
				var p_col := GpuHud.nav_kind_color(String(primary.get("kind", "")))
				var arrow_pfx := "◄ " if int(primary.get("edge", 0)) < 0 else ("► " if int(primary.get("edge", 0)) > 0 else "▾ ")
				var p_txt := "%s%s · %d м" % [arrow_pfx, String(primary.get("label", "")), roundi(float(primary.get("distance", 0.0)))]
				var psz := font.get_string_size(p_txt, HORIZONTAL_ALIGNMENT_CENTER, -1, 12)
				draw_string(font, Vector2(cx - psz.x * 0.5, h - 3.0), p_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, p_col)
			if not secondary_repair.is_empty():
				var rep_col := GpuHud.nav_kind_color(NavigationRules.KIND_REPAIR)
				var r_txt := "PSS %dм" % roundi(float(secondary_repair.get("distance", 0.0)))
				var rsz := font.get_string_size(r_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
				draw_string(font, Vector2(w - pad_x - rsz.x, h - 4.0), r_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, rep_col)


class _WorldMapCanvas extends Control:
	var backdrop: Dictionary = {}
	var map_state: Dictionary = {}
	var pulse_time := 0.0

	func _draw() -> void:
		var font := ThemeDB.fallback_font
		var map_size := minf(size.x, size.y)
		var origin := (size - Vector2(map_size, map_size)) * 0.5
		var map_rect := Rect2(origin, Vector2(map_size, map_size))
		draw_rect(map_rect, Color(0.08, 0.08, 0.07, 1.0))

		var tex := backdrop.get("terrain_tex", null) as Texture2D
		if tex != null:
			draw_texture_rect(tex, map_rect, false)

		var half_w := float(backdrop.get("half_world", NavigationRules.WORLD_HALF_EXTENT))
		for g_idx in range(1, 4):
			var frac := float(g_idx) * 0.25
			var gx := origin.x + map_size * frac
			var gy := origin.y + map_size * frac
			draw_line(Vector2(gx, origin.y), Vector2(gx, origin.y + map_size), Color(0.55, 0.62, 0.56, 0.14), 1.0)
			draw_line(Vector2(origin.x, gy), Vector2(origin.x + map_size, gy), Color(0.55, 0.62, 0.56, 0.14), 1.0)

		var roads: Array = backdrop.get("roads", [])
		if not roads.is_empty():
			_draw_road_network(roads, origin, map_size, half_w, font)
		else:
			var road_pts := backdrop.get("road_pts", PackedVector2Array()) as PackedVector2Array
			if road_pts.size() >= 3:
				var mapped := PackedVector2Array()
				for rp in road_pts:
					mapped.append(origin + NavigationRules.world_to_map_norm(rp, half_w) * map_size)
				mapped.append(mapped[0])
				draw_polyline(mapped, Color(0.16, 0.13, 0.09, 0.85), 5.0, true)
				draw_polyline(mapped, Color(0.66, 0.55, 0.36, 0.90), 2.4, true)

		_draw_town_layout(origin, map_size, half_w, font)
		_draw_m4_canyon_features(origin, map_size, half_w, font)
		_draw_garage_and_zones(origin, map_size, half_w, font)
		_draw_nav_vectors_and_player(origin, map_size, half_w, font)
		draw_rect(map_rect, Color(0.70, 0.78, 0.72, 0.45), false, 1.5)

		if font != null:
			for c_entry: Array in [
				["С", Vector2(origin.x + map_size * 0.5 - 4.0, origin.y + 14.0)],
				["Ю", Vector2(origin.x + map_size * 0.5 - 4.0, origin.y + map_size - 6.0)],
				["З", Vector2(origin.x + 6.0, origin.y + map_size * 0.5 + 4.0)],
				["В", Vector2(origin.x + map_size - 16.0, origin.y + map_size * 0.5 + 4.0)],
			]:
				draw_string(font, c_entry[1] as Vector2, String(c_entry[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.90, 0.92, 0.86, 0.75))

	func _draw_road_network(roads: Array, origin: Vector2, map_size: float, half_w: float, font: Font = null) -> void:
		for item in roads:
			if not (item is Dictionary):
				continue
			var r := item as Dictionary
			var pts := r.get("points", PackedVector2Array()) as PackedVector2Array
			if pts.size() < 2:
				continue
			var mapped := PackedVector2Array()
			for rp in pts:
				mapped.append(origin + NavigationRules.world_to_map_norm(rp, half_w) * map_size)
			if bool(r.get("closed", false)):
				mapped.append(mapped[0])
			var kind := String(r.get("kind", WorldRules.ROAD_KIND_BRANCH))
			if kind == WorldRules.ROAD_KIND_SAND_SHORTCUT:
				_draw_dashed_polyline(mapped, Color(0.92, 0.78, 0.36, 0.78), 1.8, 7.0, 5.0)
			elif kind == WorldRules.ROAD_KIND_ROCK_DETOUR:
				draw_polyline(mapped, Color(0.22, 0.12, 0.08, 0.85), 4.2, true)
				draw_polyline(mapped, Color(0.82, 0.46, 0.28, 0.90), 2.0, true)
			elif kind == WorldRules.ROAD_KIND_TUNNEL:
				draw_polyline(mapped, Color(0.10, 0.20, 0.22, 0.90), 5.6, true)
				draw_polyline(mapped, Color(0.32, 0.90, 0.88, 0.95), 2.6, true)
				var pa := mapped[0]
				var pb := mapped[mapped.size() - 1]
				var tdir := (pb - pa).normalized()
				var tperp := Vector2(-tdir.y, tdir.x) * 4.5
				draw_line(pa - tperp, pa + tperp, Color(0.36, 0.96, 0.92, 0.95), 2.2)
				draw_line(pb - tperp, pb + tperp, Color(0.36, 0.96, 0.92, 0.95), 2.2)
				if font != null:
					var tmid := (pa + pb) * 0.5 + Vector2(0.0, 14.0)
					var tlbl := "ТУННЕЛЬ · ТИХО (×0.35)"
					var tsz := font.get_string_size(tlbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 10)
					var pill := Rect2(tmid - Vector2(tsz.x * 0.5 + 5.0, 10.0), Vector2(tsz.x + 10.0, 13.0))
					draw_rect(pill, Color(0.05, 0.10, 0.12, 0.82))
					draw_rect(pill, Color(0.32, 0.90, 0.88, 0.45), false, 1.0)
					draw_string(font, tmid - Vector2(tsz.x * 0.5, 0.0), tlbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.38, 0.96, 0.92, 0.96))
			else:
				var w := 4.4 if kind == WorldRules.ROAD_KIND_RING else 3.4
				draw_polyline(mapped, Color(0.16, 0.13, 0.09, 0.82), w, true)
				draw_polyline(mapped, Color(0.68, 0.56, 0.36, 0.88), w * 0.52, true)

	func _draw_town_layout(origin: Vector2, map_size: float, half_w: float, font: Font = null) -> void:
		var px_per_m := map_size / maxf(half_w * 2.0, 1.0)
		for street: Dictionary in WorldRules.get_town_streets():
			var pts := street["points"] as Array
			if pts.size() < 2:
				continue
			var a := _to_canvas(pts[0] as Vector2, origin, map_size, half_w)
			var b := _to_canvas(pts[pts.size() - 1] as Vector2, origin, map_size, half_w)
			var w := maxf(float(street["width"]) * px_per_m, 1.6)
			draw_line(a, b, Color(0.14, 0.13, 0.11, 0.85), w + 1.2, true)
			draw_line(a, b, Color(0.62, 0.60, 0.55, 0.92), w, true)
		for b_cfg: Dictionary in WorldRules.get_town_buildings():
			var bp := _to_canvas(b_cfg["pos"] as Vector2, origin, map_size, half_w)
			var half_px := 1.2 if String(b_cfg["kind"]) == "circle" else 1.5
			draw_rect(Rect2(bp - Vector2(half_px, half_px), Vector2(half_px * 2.0, half_px * 2.0)), Color(0.78, 0.58, 0.36, 0.92))
		for npc_cfg: Dictionary in WorldRules.get_town_npcs():
			var np := _to_canvas(npc_cfg["pos"] as Vector2, origin, map_size, half_w)
			draw_circle(np, 1.4, Color(0.96, 0.82, 0.48, 0.95))
		if font != null:
			var anchor := _to_canvas(Vector2(0.0, -82.0), origin, map_size, half_w)
			var lbl := "ПЕРФЕКШН"
			var fs := 10
			var tsz := font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
			var pill := Rect2(anchor + Vector2(-tsz.x * 0.5 - 5.0, -20.0), Vector2(tsz.x + 10.0, 15.0))
			draw_rect(pill, Color(0.10, 0.09, 0.07, 0.86))
			draw_rect(pill, Color(0.94, 0.74, 0.36, 0.70), false, 1.0)
			draw_string(font, pill.position + Vector2(5.0, 11.0), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.98, 0.88, 0.62, 0.96))

	func _draw_dashed_polyline(pts: PackedVector2Array, col: Color, width: float, dash_len: float, gap_len: float) -> void:
		for i in range(pts.size() - 1):
			var a := pts[i]
			var b := pts[i + 1]
			var seg_len := a.distance_to(b)
			if seg_len < 0.5:
				continue
			var d := 0.0
			while d < seg_len:
				var t0 := d / seg_len
				var t1 := minf(1.0, (d + dash_len) / seg_len)
				draw_line(a.lerp(b, t0), a.lerp(b, t1), col, width)
				d += dash_len + gap_len

	func _to_canvas(world_xz: Vector2, origin: Vector2, map_size: float, half_w: float) -> Vector2:
		return origin + NavigationRules.world_to_map_norm(world_xz, half_w) * map_size

	func _draw_rot_pad(
		box: Dictionary,
		origin: Vector2,
		map_size: float,
		half_w: float,
		px_per_m: float,
		col: Color
	) -> void:
		var c := box["center"] as Vector2
		var mc := _to_canvas(c, origin, map_size, half_w)
		var hx := maxf(float(box["hx"]) * px_per_m, 2.2)
		var hz := maxf(float(box["hz"]) * px_per_m, 1.4)
		var yaw := float(box["yaw"])
		var cy := cos(yaw)
		var sy := sin(yaw)
		var corners := PackedVector2Array()
		for local_v: Vector2 in [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(hx, hz), Vector2(-hx, hz)]:
			var rx := local_v.x * cy + local_v.y * sy
			var rz := -local_v.x * sy + local_v.y * cy
			corners.append(mc + Vector2(rx, rz))
		draw_colored_polygon(corners, col)

	func _draw_m4_canyon_features(origin: Vector2, map_size: float, half_w: float, font: Font) -> void:
		var px_per_m := map_size / maxf(half_w * 2.0, 1.0)
		for shelf: Dictionary in WorldRules.get_m4_rock_shelves():
			_draw_rot_pad(shelf, origin, map_size, half_w, px_per_m, Color(0.62, 0.66, 0.70, 0.72))
		for cover: Dictionary in BossRules.get_quarry_cover_pads():
			_draw_rot_pad(cover, origin, map_size, half_w, px_per_m, Color(0.56, 0.60, 0.65, 0.74))

		var b_center := _to_canvas(WorldRules.M4_BLOCKADE_XZ, origin, map_size, half_w)
		var b_half_w := maxf(8.0 * px_per_m, 4.0)
		var open := bool(map_state.get("m4_blockade_open", false))
		var b_col := Color(0.32, 0.92, 0.48, 0.88) if open else Color(0.95, 0.34, 0.22, 0.92)
		if open:
			draw_line(b_center + Vector2(-b_half_w, 0.0), b_center + Vector2(-b_half_w * 0.45, 0.0), b_col, 2.5)
			draw_line(b_center + Vector2(b_half_w * 0.45, 0.0), b_center + Vector2(b_half_w, 0.0), b_col, 2.5)
		else:
			draw_line(b_center + Vector2(-b_half_w, 0.0), b_center + Vector2(b_half_w, 0.0), b_col, 4.0)

		var q_pos := _to_canvas(BossRules.QUARRY_CENTER_XZ, origin, map_size, half_w)
		var q_done := bool((map_state.get("completed_zones", {}) as Dictionary).get(6, false))
		var q_col := Color(0.45, 0.72, 0.50, 0.72) if q_done else Color(0.95, 0.28, 0.18, 0.88)
		draw_arc(q_pos, 10.0, 0.0, TAU, 16, q_col, 1.6)

		var target_no := int(map_state.get("target_mission_no", 1))
		if target_no == 4 and String(map_state.get("campaign_mode", "")) == CampaignRules.MODE_ACTIVE:
			var m4_bombs: Array = map_state.get("m4_bombs", [])
			var labels: Array[String] = ["A", "B"]
			var pts: Array[Vector2] = [WorldRules.M4_BOMB_A_XZ, WorldRules.M4_BOMB_B_XZ]
			for i in pts.size():
				var st := BombRules.STATE_IDLE
				if i < m4_bombs.size() and m4_bombs[i] is Dictionary:
					st = String((m4_bombs[i] as Dictionary).get("state", BombRules.STATE_IDLE))
				var mp := _to_canvas(pts[i], origin, map_size, half_w)
				var is_idle := st == BombRules.STATE_IDLE or st == BombRules.STATE_PLACING
				var bc := Color(1.0, 0.78, 0.22, 0.95) if is_idle else Color(1.0, 0.30, 0.18, 0.95)
				draw_circle(mp, 5.0, bc)
				if font != null:
					draw_string(font, mp + Vector2(7.0, 4.0), labels[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, bc)

	func _draw_garage_and_zones(origin: Vector2, map_size: float, half_w: float, font: Font) -> void:
		var px_per_m := map_size / maxf(half_w * 2.0, 1.0)
		for nz: Dictionary in WorldRules.get_named_zones():
			var nid := String(nz.get("id", ""))
			if nid == "town":
				continue
			var npos := _to_canvas(nz.get("center", Vector2.ZERO) as Vector2, origin, map_size, half_w)
			var nrad := maxf(float(nz.get("radius", 100.0)) * px_per_m, 13.0)
			var surf := String(nz.get("surface", "sand"))
			var zcol := Color(0.86, 0.78, 0.62, 0.26)
			if surf == "rock":
				zcol = Color(0.86, 0.50, 0.32, 0.32)
			elif surf == "salt":
				zcol = Color(0.92, 0.94, 0.88, 0.30)
			draw_arc(npos, nrad, 0.0, TAU, 24, zcol, 1.2)
			if font != null:
				var zlbl := String(nz.get("short", ""))
				var zsz := font.get_string_size(zlbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 10)
				draw_string(font, npos + Vector2(-zsz.x * 0.5, -nrad - 5.0), zlbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.92, 0.94, 0.88, 0.82))

		var mode := String(map_state.get("campaign_mode", CampaignRules.MODE_TRANSIT))
		var gp := _to_canvas(WorldRules.GARAGE_POS_XZ, origin, map_size, half_w)
		var rep_ready := bool(map_state.get("garage_repair_ready", false))
		var g_col := Color(0.36, 0.96, 0.58, 0.98) if rep_ready else Color(0.45, 0.86, 0.86, 0.92)
		draw_rect(Rect2(gp - Vector2(5.0, 5.0), Vector2(10.0, 10.0)), g_col)
		if rep_ready:
			var rp := 8.5 + 2.0 * sin(pulse_time * 5.0)
			draw_arc(gp, rp, 0.0, TAU, 24, g_col, 1.5)
		var hq_pos := _to_canvas(WorldRules.PSS_HQ_POS_XZ, origin, map_size, half_w)
		var ep_active := mode == CampaignRules.MODE_EPILOGUE
		var hq_col := Color(1.0, 0.84, 0.28, 0.98) if ep_active else Color(0.96, 0.72, 0.34, 0.88)
		draw_rect(Rect2(hq_pos - Vector2(4.0, 4.0), Vector2(8.0, 8.0)), hq_col)
		if ep_active:
			var hp_ring := 9.0 + 2.0 * sin(pulse_time * 5.0)
			draw_arc(hq_pos, hp_ring, 0.0, TAU, 24, hq_col, 1.6)
		if font != null:
			draw_string(font, gp + Vector2(-58.0, 18.0), "Гараж PSS", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, g_col)
			draw_string(font, hq_pos + Vector2(6.0, -7.0), "Штаб PSS", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, hq_col)

		var completed: Dictionary = map_state.get("completed_zones", {})
		var target_no := int(map_state.get("target_mission_no", 1))
		for z: Dictionary in WorldRules.get_all_zones():
			var zid := int(z.get("zone_id", 0))
			var wp := z.get("waypoint_xz", Vector2.ZERO) as Vector2
			var mp := _to_canvas(wp, origin, map_size, half_w)
			var is_done := bool(completed.get(zid, false))
			var is_impl := bool(z.get("implemented", false))
			var is_target := (mode != CampaignRules.MODE_FREEROAM and zid == target_no) or (mode == CampaignRules.MODE_FREEROAM and zid == WorldRules.PLAYABLE_MISSION_COUNT + 1)
			var col := Color(0.55, 0.56, 0.52, 0.65)
			if is_done:
				col = Color(0.32, 0.86, 0.48, 0.88)
			elif is_target:
				col = Color(0.35, 0.90, 0.84, 0.95) if not is_impl else Color(1.0, 0.82, 0.24, 0.98)
			elif not is_impl:
				col = Color(0.42, 0.58, 0.60, 0.58)
			draw_circle(mp, 5.5 if is_target else 4.5, col)
			if is_target:
				var ring_r := 9.5 + 2.2 * sin(pulse_time * 4.5)
				draw_arc(mp, ring_r, 0.0, TAU, 24, col, 1.8)
			elif is_done:
				draw_line(mp + Vector2(-2.5, 0.2), mp + Vector2(-0.4, 2.4), Color(0.06, 0.12, 0.08, 0.95), 1.8)
				draw_line(mp + Vector2(-0.4, 2.4), mp + Vector2(3.0, -2.0), Color(0.06, 0.12, 0.08, 0.95), 1.8)
			if font != null:
				draw_string(font, mp + Vector2(8.0, 11.0), "M%d" % zid, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)

	func _draw_nav_vectors_and_player(origin: Vector2, map_size: float, half_w: float, font: Font) -> void:
		var p_xz := map_state.get("player_xz", Vector2.ZERO) as Vector2
		var pm := _to_canvas(p_xz, origin, map_size, half_w)
		var navs: Array = map_state.get("nav_markers", [])
		for item in navs:
			if not (item is Dictionary):
				continue
			var m := item as Dictionary
			var tm := _to_canvas(m.get("world_xz", Vector2.ZERO) as Vector2, origin, map_size, half_w)
			var col := GpuHud.nav_kind_color(String(m.get("kind", "")))
			draw_line(pm, tm, Color(col.r, col.g, col.b, 0.45), 1.6)
			if int(m.get("priority", 0)) == 0:
				draw_arc(tm, 8.0, 0.0, TAU, 20, col, 1.8)

		var decoys: Array = map_state.get("decoys", [])
		for d_item in decoys:
			if not (d_item is Dictionary):
				continue
			var dd := d_item as Dictionary
			var d_pos := dd.get("pos", Vector3.ZERO) as Vector3
			var dm := _to_canvas(Vector2(d_pos.x, d_pos.z), origin, map_size, half_w)
			var d_col := Color(0.24, 0.96, 0.90, 0.95)
			var d_pulse := 6.0 + 4.0 * fposmod(pulse_time * 1.4, 1.0)
			draw_arc(dm, d_pulse, 0.0, TAU, 20, Color(d_col.r, d_col.g, d_col.b, 0.72), 1.5)
			draw_circle(dm, 3.8, d_col)
			if font != null:
				draw_string(font, dm + Vector2(7.0, 4.0), "ПРИМАНКА", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, d_col)

		var hdg_rad := deg_to_rad(float(map_state.get("player_heading_deg", 0.0)))
		var fwd := Vector2(sin(hdg_rad), -cos(hdg_rad))
		var side := Vector2(-fwd.y, fwd.x)
		var arrow := PackedVector2Array([
			pm + fwd * 9.5,
			pm - fwd * 5.5 + side * 6.0,
			pm - fwd * 3.0,
			pm - fwd * 5.5 - side * 6.0,
		])
		draw_colored_polygon(arrow, Color(0.96, 0.98, 1.0, 0.98))
		draw_polyline(arrow + PackedVector2Array([arrow[0]]), Color(0.05, 0.08, 0.10, 0.95), 1.4, true)
		if font != null:
			draw_string(font, pm + Vector2(9.0, -7.0), "БАГГИ", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.95, 0.98, 1.0, 0.92))


static func nav_kind_color(kind: String) -> Color:
	if kind == NavigationRules.KIND_URGENT:
		return Color(1.0, 0.28, 0.18, 0.98)
	if kind == NavigationRules.KIND_RETURN:
		return Color(0.32, 0.96, 0.52, 0.96)
	if kind == NavigationRules.KIND_REPAIR:
		return Color(0.38, 0.94, 0.58, 0.96)
	if kind == NavigationRules.KIND_TEASER:
		return Color(0.35, 0.90, 0.84, 0.96)
	return Color(1.0, 0.82, 0.24, 0.98)


class _RadarWidget extends Control:
	var pings: Array = []
	var decoy_pings: Array = []
	var waypoint: Dictionary = {}
	var max_range := 60.0
	var noise_m := 0.0
	var on_rock := false
	var pulse_time := 0.0
	var upgrade_enabled := false
	var jam_level := 0.0
	var heat := 0.0
	var heat_tier := 0
	var heat_hunter := false

	func _draw() -> void:
		var radius := minf(size.x, size.y - 20.0) * 0.5 - 15.0
		var center := Vector2(size.x * 0.5, (size.y - 20.0) * 0.5 + 1.0)
		var jammed := jam_level > 0.01
		_draw_casing(center, radius, jammed)
		_draw_sonar_sweep(center, radius, jammed)
		_draw_noise_overlay(center, radius)
		if jammed:
			_draw_jam_fx(center, radius)
		_draw_decoy_pings(center, radius)
		_draw_worm_pings(center, radius, jammed)
		_draw_center_buggy(center, jammed)
		_draw_waypoint(center, radius)

	func _draw_casing(center: Vector2, radius: float, jammed: bool) -> void:
		var outer_r := radius + 8.0
		draw_circle(center, outer_r, Color(0.05, 0.07, 0.08, 0.90))
		var casing_col := Color(1.0, 0.34, 0.20, 0.80) if jammed else (Color(0.32, 0.90, 0.84, 0.72) if upgrade_enabled else Color(0.84, 0.68, 0.32, 0.62))
		draw_arc(center, outer_r, 0.0, TAU, 56, casing_col, 2.2)

		var dial_bg := Color(0.09, 0.04, 0.04, 0.90) if jammed else Color(0.04, 0.08, 0.07, 0.88)
		draw_circle(center, radius, dial_bg)
		draw_arc(center, radius, 0.0, TAU, 56, Color(casing_col.r, casing_col.g, casing_col.b, 0.45), 1.4)

		for idx in 12:
			var ang := float(idx) * (TAU / 12.0)
			var dir := Vector2(sin(ang), -cos(ang))
			var inner_len := 6.0 if idx % 3 == 0 else 3.2
			var tick_col := Color(casing_col.r, casing_col.g, casing_col.b, 0.82 if idx % 3 == 0 else 0.42)
			draw_line(center + dir * (radius - inner_len), center + dir * (radius + 2.0), tick_col, 1.8 if idx % 3 == 0 else 1.1)

		for ring_m: float in [20.0, 40.0, 60.0]:
			if ring_m <= max_range:
				var rr := (ring_m / max_range) * radius
				var r_alpha := 0.20 if ring_m < max_range else 0.34
				draw_arc(center, rr, 0.0, TAU, 48, Color(0.46, 0.80, 0.68, r_alpha), 1.0)

		draw_line(center + Vector2(-radius, 0.0), center + Vector2(radius, 0.0), Color(0.46, 0.80, 0.68, 0.14), 1.0)
		draw_line(center + Vector2(0.0, -radius), center + Vector2(0.0, radius), Color(0.46, 0.80, 0.68, 0.14), 1.0)

		var font := ThemeDB.fallback_font
		if font != null:
			var scale_txt := "%d м%s" % [roundi(max_range), " · PSS+" if upgrade_enabled else ""]
			var badge_col := Color(0.38, 0.94, 0.88, 0.88) if upgrade_enabled else Color(0.84, 0.82, 0.72, 0.80)
			if not jammed:
				var ssz := font.get_string_size(scale_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10)
				draw_string(font, Vector2(center.x - ssz.x * 0.5, 13.0), scale_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, badge_col)
			var h_col := DirectorRules.tier_color(heat_tier)
			var h_ratio := DirectorRules.heat_ratio(heat)
			if h_ratio > 0.01:
				var arc_col := Color(h_col.r, h_col.g, h_col.b, 0.92 if not heat_hunter else (0.65 + 0.35 * sin(pulse_time * 9.0)))
				draw_arc(center, outer_r + 3.0, -PI * 0.5, -PI * 0.5 + TAU * h_ratio, 40, arc_col, 2.4)
			var h_txt := "ЖАРА %d%% · %s" % [roundi(heat), DirectorRules.tier_label(heat_tier)]
			var hsz := font.get_string_size(h_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
			var pill_w := hsz.x + 14.0
			var pill_rect := Rect2(center.x - pill_w * 0.5, size.y - 17.0, pill_w, 16.0)
			draw_rect(pill_rect, Color(0.05, 0.07, 0.08, 0.92))
			draw_rect(pill_rect, Color(h_col.r, h_col.g, h_col.b, 0.72), false, 1.0)
			draw_string(font, Vector2(center.x - hsz.x * 0.5, size.y - 5.0), h_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, h_col)

	func _draw_sonar_sweep(center: Vector2, radius: float, jammed: bool) -> void:
		var sweep_ang := fmod(pulse_time * 1.45, TAU)
		var base_col := Color(1.0, 0.34, 0.18) if jammed else (Color(0.32, 0.94, 0.88) if upgrade_enabled else Color(0.42, 0.90, 0.56))
		for s in 5:
			var a0 := sweep_ang - float(s + 1) * 0.14
			var a1 := sweep_ang - float(s) * 0.14
			var alpha := 0.16 * (1.0 - float(s) / 5.0)
			var pts := PackedVector2Array([center])
			for k in 5:
				var ak := lerpf(a0, a1, float(k) / 4.0) - PI * 0.5
				pts.append(center + Vector2(cos(ak), sin(ak)) * radius)
			draw_colored_polygon(pts, Color(base_col.r, base_col.g, base_col.b, alpha))
		var ray_dir := Vector2(sin(sweep_ang), -cos(sweep_ang))
		draw_line(center, center + ray_dir * radius, Color(base_col.r, base_col.g, base_col.b, 0.52), 1.6)

	func _draw_noise_overlay(center: Vector2, radius: float) -> void:
		var n_norm := HudRules.radar_noise_radius_norm(noise_m, max_range, on_rock)
		if on_rock:
			draw_arc(center, 11.0, 0.0, TAU, 18, Color(0.36, 0.94, 0.72, 0.65), 1.4)
			return
		if n_norm <= 0.01:
			return
		var tier := HudRules.noise_tier(noise_m, false)
		var n_col := HudRules.noise_color(tier)
		var rr := clampf(n_norm, 0.05, 1.0) * radius
		draw_circle(center, rr, Color(n_col.r, n_col.g, n_col.b, 0.09))
		for seg in 16:
			var a0 := float(seg) * (TAU / 16.0) + pulse_time * 0.25
			draw_arc(center, rr, a0, a0 + (TAU / 32.0), 4, Color(n_col.r, n_col.g, n_col.b, 0.72), 1.4)

	func _draw_jam_fx(center: Vector2, radius: float) -> void:
		for j_idx in 4:
			var a0 := pulse_time * (2.6 if j_idx % 2 == 0 else -1.9) + float(j_idx) * 1.6
			var j_r := radius * (0.38 + 0.17 * float(j_idx))
			draw_arc(center, j_r, a0, a0 + 0.85, 16, Color(1.0, 0.36, 0.18, 0.45 * jam_level), 2.0)
		for band in 3:
			var y_off := fmod(pulse_time * 42.0 + float(band) * 44.0, radius * 1.6) - radius * 0.8
			var half_w := sqrt(maxf(radius * radius - y_off * y_off, 0.0)) * 0.9
			draw_line(
				center + Vector2(-half_w, y_off),
				center + Vector2(half_w, y_off),
				Color(1.0, 0.40, 0.20, 0.28 * jam_level),
				1.5
			)
		var jfont := ThemeDB.fallback_font
		if jfont != null:
			var jtxt := "ЭМ-ПОМЕХИ"
			var jsz := jfont.get_string_size(jtxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10)
			draw_string(jfont, Vector2(center.x - jsz.x * 0.5, 13.0), jtxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1.0, 0.44, 0.24, 0.95))

	func _draw_decoy_pings(center: Vector2, radius: float) -> void:
		for item in decoy_pings:
			if not (item is Dictionary):
				continue
			var dp := item as Dictionary
			var dist := float(dp.get("distance", max_range))
			var r_norm := clampf(dist / maxf(max_range, 1.0), 0.0, 1.0)
			var ang_rad := deg_to_rad(float(dp.get("angle_deg", 0.0)))
			var p := center + Vector2(sin(ang_rad), -cos(ang_rad)) * (r_norm * radius)
			var d_col := Color(0.24, 0.96, 0.90, 0.95)
			var wave := fposmod(pulse_time * 1.35, 1.0)
			draw_arc(p, 4.0 + 7.5 * wave, 0.0, TAU, 18, Color(d_col.r, d_col.g, d_col.b, 0.72 * (1.0 - wave)), 1.5)
			var dia := PackedVector2Array([
				p + Vector2(0.0, -4.5),
				p + Vector2(4.5, 0.0),
				p + Vector2(0.0, 4.5),
				p + Vector2(-4.5, 0.0),
			])
			draw_colored_polygon(dia, d_col)

	func _draw_worm_pings(center: Vector2, radius: float, jammed: bool) -> void:
		for item in pings:
			if not (item is Dictionary):
				continue
			var ping: Dictionary = item
			var dist := float(ping.get("distance", max_range))
			var r_norm := clampf(dist / maxf(max_range, 1.0), 0.0, 1.0)
			var ang_rad := deg_to_rad(float(ping.get("angle_deg", 0.0)))
			var dot_pos := center + Vector2(sin(ang_rad), -cos(ang_rad)) * (r_norm * radius)
			var strength := clampf(float(ping.get("strength", 0.0)), 0.0, 1.0)
			if bool(ping.get("phantom", false)):
				var p_col := Color(1.0, 0.38, 0.22, 0.45 + 0.35 * sin(pulse_time * 16.0))
				draw_arc(dot_pos, 4.2, 0.0, TAU, 14, p_col, 1.5)
				continue
			var col := Color(1.0, 0.88, 0.24).lerp(Color(1.0, 0.22, 0.14), strength)
			var dot_r := lerpf(3.0, 6.4, strength)
			var phase := String(ping.get("phase", WormRules.PHASE_DORMANT))
			if phase != WormRules.PHASE_DORMANT:
				var pulse := 1.0 + 0.24 * sin(pulse_time * 7.0)
				dot_r *= pulse
				if phase == WormRules.PHASE_ATTACK or phase == WormRules.PHASE_VULNERABLE:
					draw_arc(dot_pos, dot_r + 3.6, 0.0, TAU, 20, Color(1.0, 0.26, 0.14, 0.82), 1.6)
			if bool(ping.get("hunter", false)):
				var h_pulse := 1.0 + 0.25 * sin(pulse_time * 10.0)
				draw_arc(dot_pos, (dot_r + 5.2) * h_pulse, 0.0, TAU, 20, Color(1.0, 0.18, 0.14, 0.96), 2.0)
			elif bool(ping.get("elite", false)):
				draw_arc(dot_pos, dot_r + 3.8, 0.0, TAU, 18, Color(1.0, 0.80, 0.22, 0.88), 1.5)
			if upgrade_enabled and not jammed and ping.has("heading"):
				var h_rad := deg_to_rad(float(ping["heading"]))
				var h_dir := Vector2(sin(h_rad), -cos(h_rad))
				draw_line(dot_pos - h_dir * dot_r, dot_pos - h_dir * (dot_r + 6.5), col, 2.0)
			draw_circle(dot_pos, dot_r, col)

	func _draw_center_buggy(center: Vector2, jammed: bool) -> void:
		var tri := PackedVector2Array([
			center + Vector2(0.0, -6.5),
			center + Vector2(4.4, 4.5),
			center + Vector2(-4.4, 4.5),
		])
		draw_colored_polygon(tri, Color(0.95, 0.72, 0.56) if jammed else Color(0.90, 0.98, 0.94, 0.96))

	func _draw_waypoint(center: Vector2, radius: float) -> void:
		if not bool(waypoint.get("active", false)):
			return
		var wp_dist := float(waypoint.get("distance", 0.0))
		var wp_ang := deg_to_rad(float(waypoint.get("angle_deg", 0.0)))
		var wp_dir := Vector2(sin(wp_ang), -cos(wp_ang))
		var wp_perp := Vector2(-wp_dir.y, wp_dir.x)
		var wp_r := clampf(wp_dist / maxf(max_range, 1.0), 0.16, 1.0) * (radius + 3.0)
		var wp_tip := center + wp_dir * wp_r
		var wp_col := Color(0.35, 0.90, 0.84, 0.94) if String(waypoint.get("kind", "zone")) == "sector_teaser" else Color(1.0, 0.82, 0.24, 0.98)
		var wp_pulse := 1.0 + 0.16 * sin(pulse_time * 5.0)
		var chev := PackedVector2Array([
			wp_tip + wp_dir * (5.0 * wp_pulse),
			wp_tip - wp_dir * (4.0 * wp_pulse) + wp_perp * (5.0 * wp_pulse),
			wp_tip - wp_dir * (4.0 * wp_pulse) - wp_perp * (5.0 * wp_pulse),
		])
		draw_colored_polygon(chev, wp_col)
		var font := ThemeDB.fallback_font
		if font != null:
			var d_txt := "%d м" % roundi(wp_dist)
			var tsize := font.get_string_size(d_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10)
			var dy := center.y + radius - 6.0
			draw_rect(Rect2(center.x - tsize.x * 0.5 - 4.0, dy - 10.0, tsize.x + 8.0, 12.0), Color(0.03, 0.05, 0.05, 0.85))
			draw_string(font, Vector2(center.x - tsize.x * 0.5, dy), d_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, wp_col)


func _ready() -> void:
	layer = 10
	_load_portraits()
	_build_ui()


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
		_radar.queue_redraw()
	if _compass != null and _compass_panel != null and _compass_panel.visible:
		_compass.pulse_time += delta
		if not _compass.markers.is_empty():
			_compass.queue_redraw()
	if _map_canvas != null and _map_panel != null and _map_panel.visible:
		_map_canvas.pulse_time += delta
		_map_canvas.queue_redraw()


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

	_corner_hint_panel = PanelContainer.new()
	_corner_hint_panel.name = "CornerHintPanel"
	var corner_style := style.duplicate() as StyleBoxFlat
	corner_style.bg_color = Color(0.07, 0.08, 0.09, 0.56)
	corner_style.border_color = Color(1.0, 1.0, 1.0, 0.12)
	corner_style.content_margin_left = 10
	corner_style.content_margin_right = 10
	corner_style.content_margin_top = 5
	corner_style.content_margin_bottom = 5
	_corner_hint_panel.add_theme_stylebox_override("panel", corner_style)
	_corner_hint_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	_corner_hint_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_corner_hint_panel.grow_vertical = Control.GROW_DIRECTION_END
	_corner_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_corner_hint_panel)

	_corner_hint_label = Label.new()
	_corner_hint_label.name = "CornerHintLabel"
	_corner_hint_label.add_theme_font_size_override("font_size", 13)
	_corner_hint_label.add_theme_color_override("font_color", Color(0.84, 0.82, 0.76))
	_corner_hint_label.text = "[M] Карта  ·  [Esc] Меню"
	_corner_hint_panel.add_child(_corner_hint_label)

	_mission_box = VBoxContainer.new()
	_mission_box.name = "MissionBox"
	_mission_box.custom_minimum_size = Vector2(MISSION_PANEL_WIDTH, 0.0)
	_mission_box.add_theme_constant_override("separation", 6)
	_mission_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	_mission_box.offset_right = 16.0 + MISSION_PANEL_WIDTH
	_mission_box.grow_horizontal = Control.GROW_DIRECTION_END
	_mission_box.grow_vertical = Control.GROW_DIRECTION_END
	_mission_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_mission_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_mission_box)

	var blur_shader: Shader = null
	if ResourceLoader.exists(HUD_BLUR_SHADER_PATH):
		blur_shader = load(HUD_BLUR_SHADER_PATH) as Shader

	var m_card := _make_frosted_panel("MissionPanel", Vector4(13.0, 11.0, 7.0, 8.0), Color(0.98, 0.75, 0.32, 0.90), blur_shader)
	_mission_panel = m_card["panel"] as PanelContainer
	_mission_box.add_child(_mission_panel)

	var mission_content := VBoxContainer.new()
	mission_content.name = "MissionContent"
	mission_content.add_theme_constant_override("separation", 3)
	(m_card["body"] as MarginContainer).add_child(mission_content)

	var mission_tag_row := HBoxContainer.new()
	mission_tag_row.name = "MissionTagRow"
	mission_tag_row.add_theme_constant_override("separation", 5)
	mission_content.add_child(mission_tag_row)

	var mission_tag_diamond := Label.new()
	mission_tag_diamond.name = "MissionTagDiamond"
	mission_tag_diamond.text = "◆"
	mission_tag_diamond.add_theme_font_size_override("font_size", 9)
	mission_tag_diamond.add_theme_color_override("font_color", Color(0.98, 0.74, 0.32, 0.95))
	mission_tag_row.add_child(mission_tag_diamond)

	_mission_tag_label = Label.new()
	_mission_tag_label.name = "MissionTagLabel"
	_mission_tag_label.text = "ЗАДАНИЕ"
	_mission_tag_label.add_theme_font_size_override("font_size", 10)
	_mission_tag_label.add_theme_color_override("font_color", Color(0.84, 0.80, 0.68))
	_apply_mission_label_contrast(_mission_tag_label)
	mission_tag_row.add_child(_mission_tag_label)

	_mission_title_label = Label.new()
	_mission_title_label.name = "MissionTitleLabel"
	_mission_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mission_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mission_title_label.add_theme_font_size_override("font_size", 15)
	_mission_title_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.48))
	_mission_title_label.add_theme_constant_override("line_spacing", 1)
	_apply_mission_label_contrast(_mission_title_label)
	mission_content.add_child(_mission_title_label)

	_mission_label = Label.new()
	_mission_label.name = "MissionLabel"
	_mission_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mission_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mission_label.add_theme_font_size_override("font_size", 14)
	_mission_label.add_theme_color_override("font_color", Color(0.95, 0.94, 0.90))
	_mission_label.add_theme_constant_override("line_spacing", 3)
	_apply_mission_label_contrast(_mission_label)
	mission_content.add_child(_mission_label)

	_bomb_bar = ProgressBar.new()
	_bomb_bar.name = "BombPlaceBar"
	_bomb_bar.min_value = 0.0
	_bomb_bar.max_value = 1.0
	_bomb_bar.value = 0.0
	_bomb_bar.show_percentage = false
	_bomb_bar.custom_minimum_size = Vector2(0.0, 5.0)
	_bomb_bar.visible = false
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.16, 0.17, 0.19, 0.82)
	bar_bg.set_corner_radius_all(3)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = Color(1.0, 0.72, 0.20, 0.95)
	bar_fill.set_corner_radius_all(3)
	_bomb_bar.add_theme_stylebox_override("background", bar_bg)
	_bomb_bar.add_theme_stylebox_override("fill", bar_fill)
	mission_content.add_child(_bomb_bar)

	var n_card := _make_frosted_panel("NoticePanel", Vector4(13.0, 11.0, 6.0, 7.0), Color(1.0, 0.76, 0.32, 0.90), blur_shader)
	_notice_panel = n_card["panel"] as PanelContainer
	_notice_style = n_card["style"] as StyleBoxFlat
	_notice_blur_mat = n_card["mat"] as ShaderMaterial
	_mission_box.add_child(_notice_panel)

	_notice_label = Label.new()
	_notice_label.name = "NoticeLabel"
	_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notice_label.add_theme_font_size_override("font_size", 13)
	_notice_label.add_theme_color_override("font_color", Color(1.0, 0.76, 0.32))
	_notice_label.add_theme_constant_override("line_spacing", 2)
	_notice_label.text = ""
	_apply_mission_label_contrast(_notice_label)
	(n_card["body"] as MarginContainer).add_child(_notice_label)

	_drive_box = VBoxContainer.new()
	_drive_box.name = "DriveBox"
	_drive_box.add_theme_constant_override("separation", 6)
	_drive_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 16)
	_drive_box.grow_horizontal = Control.GROW_DIRECTION_END
	_drive_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_drive_box)

	_build_buggy_cluster(style)

	_context_center = CenterContainer.new()
	_context_center.name = "ContextPromptCenter"
	_context_center.anchor_left = 0.0
	_context_center.anchor_right = 1.0
	_context_center.anchor_top = 1.0
	_context_center.anchor_bottom = 1.0
	_context_center.offset_top = -84.0
	_context_center.offset_bottom = -28.0
	_context_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_context_center)

	_context_panel = PanelContainer.new()
	_context_panel.name = "ContextPromptPanel"
	_context_panel.visible = false
	_context_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ctx_style := StyleBoxFlat.new()
	ctx_style.bg_color = Color(0.07, 0.08, 0.10, 0.86)
	ctx_style.border_color = Color(1.0, 0.78, 0.32, 0.75)
	ctx_style.set_border_width_all(1)
	ctx_style.set_corner_radius_all(8)
	ctx_style.content_margin_left = 16
	ctx_style.content_margin_right = 16
	ctx_style.content_margin_top = 7
	ctx_style.content_margin_bottom = 7
	_context_panel.add_theme_stylebox_override("panel", ctx_style)
	_context_center.add_child(_context_panel)

	_context_label = Label.new()
	_context_label.name = "ContextPromptLabel"
	_context_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_context_label.add_theme_font_size_override("font_size", 16)
	_context_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.44))
	_context_panel.add_child(_context_label)

	_build_dialog_box()
	_build_compass_bar(style)
	_build_world_map_overlay()

	_radar = _RadarWidget.new()
	_radar.name = "SeismicRadar"
	_radar.custom_minimum_size = Vector2(204.0, 224.0)
	_radar.size = Vector2(204.0, 224.0)
	_radar.anchor_left = 1.0
	_radar.anchor_top = 1.0
	_radar.anchor_right = 1.0
	_radar.anchor_bottom = 1.0
	_radar.offset_left = -220.0
	_radar.offset_top = -240.0
	_radar.offset_right = -16.0
	_radar.offset_bottom = -16.0
	_radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_radar.visible = false
	add_child(_radar)


func _make_frosted_panel(
	panel_name: String,
	margins: Vector4,
	accent: Color,
	blur_shader: Shader
) -> Dictionary:
	var panel := PanelContainer.new()
	panel.name = panel_name
	panel.custom_minimum_size = Vector2(MISSION_PANEL_WIDTH, 0.0)
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	panel.visible = false
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var body := MarginContainer.new()
	body.name = panel_name + "Margin"
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_theme_constant_override("margin_left", int(margins.x))
	body.add_theme_constant_override("margin_right", int(margins.y))
	body.add_theme_constant_override("margin_top", int(margins.z))
	body.add_theme_constant_override("margin_bottom", int(margins.w))

	var fallback_style := StyleBoxFlat.new()
	fallback_style.bg_color = Color(0.035, 0.05, 0.075, 0.50)
	fallback_style.border_color = Color(accent.r, accent.g, accent.b, 0.65)
	fallback_style.set_border_width_all(0)
	fallback_style.border_width_left = 2
	fallback_style.set_corner_radius_all(7)

	var mat: ShaderMaterial = null
	if blur_shader != null:
		panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		mat = ShaderMaterial.new()
		mat.shader = blur_shader
		mat.set_shader_parameter("tint_color", Color(0.035, 0.05, 0.075, 0.46))
		mat.set_shader_parameter("border_color", Color(1.0, 1.0, 1.0, 0.13))
		mat.set_shader_parameter("accent_color", accent)
		mat.set_shader_parameter("box_size", Vector2(MISSION_PANEL_WIDTH, 72.0))
		var blur_bg := ColorRect.new()
		blur_bg.name = "FrostedBg"
		blur_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		blur_bg.material = mat
		panel.add_child(blur_bg)
		panel.resized.connect(_sync_frosted_box_size.bind(panel, mat))
	else:
		panel.add_theme_stylebox_override("panel", fallback_style)

	panel.add_child(body)
	return {"panel": panel, "body": body, "mat": mat, "style": fallback_style}


func _sync_frosted_box_size(panel: PanelContainer, mat: ShaderMaterial) -> void:
	if is_instance_valid(panel) and is_instance_valid(mat):
		mat.set_shader_parameter("box_size", panel.size)


func _apply_mission_label_contrast(lbl: Label) -> void:
	lbl.add_theme_color_override("font_shadow_color", Color(0.01, 0.02, 0.03, 0.80))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.04, 0.58))
	lbl.add_theme_constant_override("outline_size", 1)


func _build_buggy_cluster(base_style: StyleBoxFlat) -> void:
	_buggy_panel = PanelContainer.new()
	_buggy_panel.name = "BuggyClusterPanel"
	_buggy_panel.custom_minimum_size = Vector2(348.0, 0.0)
	var cluster_st := base_style.duplicate() as StyleBoxFlat
	cluster_st.bg_color = Color(0.06, 0.08, 0.10, 0.86)
	cluster_st.border_color = Color(0.96, 0.74, 0.34, 0.36)
	cluster_st.set_corner_radius_all(8)
	cluster_st.content_margin_left = 14
	cluster_st.content_margin_right = 14
	cluster_st.content_margin_top = 10
	cluster_st.content_margin_bottom = 10
	_buggy_panel.add_theme_stylebox_override("panel", cluster_st)
	_drive_box.add_child(_buggy_panel)

	var col := VBoxContainer.new()
	col.name = "BuggyClusterCol"
	col.add_theme_constant_override("separation", 7)
	_buggy_panel.add_child(col)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	col.add_child(top_row)

	_gear_panel = PanelContainer.new()
	_gear_panel.name = "GearBadge"
	_gear_panel.custom_minimum_size = Vector2(32.0, 30.0)
	_gear_style = StyleBoxFlat.new()
	_gear_style.bg_color = Color(0.12, 0.15, 0.20, 0.95)
	_gear_style.border_color = Color(0.98, 0.78, 0.34, 0.55)
	_gear_style.set_border_width_all(1)
	_gear_style.set_corner_radius_all(5)
	_gear_panel.add_theme_stylebox_override("panel", _gear_style)
	top_row.add_child(_gear_panel)

	_gear_lbl = Label.new()
	_gear_lbl.text = "N"
	_gear_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gear_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_gear_lbl.add_theme_font_size_override("font_size", 17)
	_gear_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.44))
	_gear_panel.add_child(_gear_lbl)

	_speed_val_lbl = Label.new()
	_speed_val_lbl.name = "SpeedValueLabel"
	_speed_val_lbl.text = "0"
	_speed_val_lbl.add_theme_font_size_override("font_size", 26)
	_speed_val_lbl.add_theme_color_override("font_color", Color(0.96, 0.96, 0.92))
	top_row.add_child(_speed_val_lbl)

	var unit_lbl := Label.new()
	unit_lbl.text = "км/ч"
	unit_lbl.size_flags_vertical = Control.SIZE_SHRINK_END
	unit_lbl.add_theme_font_size_override("font_size", 12)
	unit_lbl.add_theme_color_override("font_color", Color(0.72, 0.74, 0.70))
	top_row.add_child(unit_lbl)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(spacer)

	_surface_panel = PanelContainer.new()
	_surface_panel.name = "SurfaceBadge"
	_surface_style = StyleBoxFlat.new()
	_surface_style.bg_color = Color(0.11, 0.16, 0.22, 0.92)
	_surface_style.border_color = Color(0.62, 0.82, 0.96, 0.55)
	_surface_style.set_border_width_all(1)
	_surface_style.set_corner_radius_all(5)
	_surface_style.content_margin_left = 10
	_surface_style.content_margin_right = 10
	_surface_style.content_margin_top = 3
	_surface_style.content_margin_bottom = 3
	_surface_panel.add_theme_stylebox_override("panel", _surface_style)
	top_row.add_child(_surface_panel)

	_surface_lbl = Label.new()
	_surface_lbl.name = "SurfaceLabel"
	_surface_lbl.text = "ТРАССА"
	_surface_lbl.add_theme_font_size_override("font_size", 13)
	_surface_lbl.add_theme_color_override("font_color", Color(0.62, 0.82, 0.96))
	_surface_panel.add_child(_surface_lbl)

	var armor_row := _make_gauge_row("ArmorGauge", "БРОНЯ", 7.0)
	_armor_val_lbl = armor_row["val"] as Label
	_armor_bar = armor_row["bar"] as ProgressBar
	_armor_fill = armor_row["fill"] as StyleBoxFlat
	_armor_val_lbl.text = "100/100"
	_armor_bar.value = 1.0
	col.add_child(armor_row["root"] as Control)

	var noise_row := _make_gauge_row("NoiseGauge", "ВИБРАЦИЯ", 6.0)
	_noise_val_lbl = noise_row["val"] as Label
	_noise_bar = noise_row["bar"] as ProgressBar
	_noise_fill = noise_row["fill"] as StyleBoxFlat
	_noise_val_lbl.text = "0 м · ТИХО"
	_noise_bar.value = 0.05
	col.add_child(noise_row["root"] as Control)

	var cargo_row := _make_gauge_row("CargoGauge", "ГРУЗ", 6.0)
	_cargo_val_lbl = cargo_row["val"] as Label
	_cargo_bar = cargo_row["bar"] as ProgressBar
	_cargo_fill = cargo_row["fill"] as StyleBoxFlat
	_cargo_val_lbl.text = "0/120 кг · шум +0%"
	_cargo_bar.value = 0.0
	col.add_child(cargo_row["root"] as Control)

	var heat_row := _make_gauge_row("HeatGauge", "ЖАРА ЗОНЫ", 6.0)
	_heat_val_lbl = heat_row["val"] as Label
	_heat_bar = heat_row["bar"] as ProgressBar
	_heat_fill = heat_row["fill"] as StyleBoxFlat
	_heat_val_lbl.text = "0% · НОРМА"
	_heat_bar.value = 0.0
	col.add_child(heat_row["root"] as Control)

	var slots_row := HBoxContainer.new()
	slots_row.name = "ModuleSlotsRow"
	slots_row.add_theme_constant_override("separation", 8)
	col.add_child(slots_row)

	var boost_slot := _make_module_tile("BoostSlot", "[Shift] РЫВОК")
	_boost_slot_panel = boost_slot["panel"] as PanelContainer
	_boost_slot_style = boost_slot["style"] as StyleBoxFlat
	_boost_slot_lbl = boost_slot["label"] as Label
	_boost_slot_bar = boost_slot["bar"] as ProgressBar
	_boost_slot_fill = boost_slot["fill"] as StyleBoxFlat
	slots_row.add_child(_boost_slot_panel)

	var decoy_slot := _make_module_tile("DecoySlot", "[G] ПРИМАНКА")
	_decoy_slot_panel = decoy_slot["panel"] as PanelContainer
	_decoy_slot_style = decoy_slot["style"] as StyleBoxFlat
	_decoy_slot_lbl = decoy_slot["label"] as Label
	_decoy_slot_bar = decoy_slot["bar"] as ProgressBar
	_decoy_slot_fill = decoy_slot["fill"] as StyleBoxFlat
	slots_row.add_child(_decoy_slot_panel)


func _make_gauge_row(row_name: String, caption: String, bar_height: float) -> Dictionary:
	var box := VBoxContainer.new()
	box.name = row_name
	box.add_theme_constant_override("separation", 2)

	var hdr := HBoxContainer.new()
	box.add_child(hdr)

	var cap_lbl := Label.new()
	cap_lbl.text = caption
	cap_lbl.add_theme_font_size_override("font_size", 11)
	cap_lbl.add_theme_color_override("font_color", Color(0.72, 0.74, 0.70))
	hdr.add_child(cap_lbl)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(sp)

	var val_lbl := Label.new()
	val_lbl.name = row_name + "Value"
	val_lbl.add_theme_font_size_override("font_size", 12)
	val_lbl.add_theme_color_override("font_color", Color(0.94, 0.94, 0.90))
	hdr.add_child(val_lbl)

	var bar := ProgressBar.new()
	bar.name = row_name + "Bar"
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0.0, bar_height)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.14, 0.16, 0.19, 0.92)
	bg.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.36, 0.90, 0.56, 0.95)
	fill.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	box.add_child(bar)

	return {"root": box, "val": val_lbl, "bar": bar, "fill": fill}


func _make_module_tile(tile_name: String, initial_txt: String) -> Dictionary:
	var panel := PanelContainer.new()
	panel.name = tile_name
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.10, 0.12, 0.15, 0.92)
	st.border_color = Color(0.96, 0.78, 0.34, 0.45)
	st.set_border_width_all(1)
	st.set_corner_radius_all(5)
	st.content_margin_left = 8
	st.content_margin_right = 8
	st.content_margin_top = 4
	st.content_margin_bottom = 5
	panel.add_theme_stylebox_override("panel", st)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	panel.add_child(col)

	var lbl := Label.new()
	lbl.text = initial_txt
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.95, 0.94, 0.88))
	col.add_child(lbl)

	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.value = 1.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0.0, 4.0)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.16, 0.18, 0.22, 0.92)
	bg.set_corner_radius_all(2)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(1.0, 0.78, 0.28, 0.95)
	fill.set_corner_radius_all(2)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	col.add_child(bar)

	return {"panel": panel, "style": st, "label": lbl, "bar": bar, "fill": fill}


func set_radar(
	pings: Array,
	max_range: float,
	waypoint: Dictionary = {},
	jam_level: float = 0.0,
	noise_m: float = 0.0,
	on_rock: bool = false,
	decoy_pings: Array = [],
	heat_info: Dictionary = {}
) -> void:
	if _radar == null:
		return
	_radar.visible = not _outro_hud_hidden
	_radar.pings = pings
	_radar.decoy_pings = decoy_pings
	_radar.waypoint = waypoint
	_radar.max_range = maxf(max_range, 1.0)
	_radar.noise_m = maxf(noise_m, 0.0)
	_radar.on_rock = on_rock
	_radar.jam_level = clampf(jam_level, 0.0, 1.0)
	_radar.heat = float(heat_info.get("heat", 0.0))
	_radar.heat_tier = int(heat_info.get("heat_tier", 0))
	_radar.heat_hunter = bool(heat_info.get("heat_hunter", false))
	_radar.queue_redraw()


func set_radar_visible(show_radar: bool) -> void:
	if _radar != null:
		_radar.visible = show_radar


func set_radar_upgrade(enabled: bool) -> void:
	if _radar != null and _radar.upgrade_enabled != enabled:
		_radar.upgrade_enabled = enabled
		_radar.queue_redraw()


func set_menu_mode(menu_open: bool) -> void:
	if _corner_hint_panel != null:
		_corner_hint_panel.visible = not menu_open and not _outro_hud_hidden
	if _mission_box != null:
		_mission_box.visible = not menu_open
	if _drive_box != null:
		_drive_box.visible = not menu_open
	if _compass_panel != null:
		_compass_panel.visible = not menu_open
	if menu_open:
		if _context_panel != null:
			_context_panel.visible = false
		if _dialog_panel != null:
			_dialog_panel.visible = false
		if _map_panel != null:
			_map_panel.visible = false
		set_radar_visible(false)
		if _reticle != null:
			_reticle.has_marker = false
			_reticle.queue_redraw()


func toggle_world_map() -> bool:
	if _map_panel == null:
		return false
	_map_panel.visible = not _map_panel.visible
	if _map_panel.visible and _map_canvas != null:
		_map_canvas.queue_redraw()
	return _map_panel.visible


func is_world_map_open() -> bool:
	return _map_panel != null and _map_panel.visible


func set_world_map_open(opened: bool) -> void:
	if _map_panel != null:
		_map_panel.visible = opened
		if opened and _map_canvas != null:
			_map_canvas.queue_redraw()


func set_compass_and_map(
	nav_markers: Array,
	heading_deg: float,
	map_state: Dictionary,
	backdrop: Dictionary
) -> void:
	if _compass != null and _compass_panel != null:
		_compass_panel.visible = not _outro_hud_hidden
		_compass.heading_deg = heading_deg
		_compass.markers = nav_markers
		_compass.queue_redraw()
	if _map_canvas != null:
		_map_canvas.backdrop = backdrop
		_map_canvas.map_state = map_state
		if _map_panel != null and _map_panel.visible:
			_map_canvas.queue_redraw()
	_refresh_map_sidebar(map_state, nav_markers)


func is_dialog_pointer_blocked() -> bool:
	var vp := get_viewport()
	if vp == null:
		return false
	var mpos := vp.get_mouse_position()
	if _dialog_panel != null and _dialog_panel.visible and _dialog_panel.get_global_rect().has_point(mpos):
		return true
	if _map_panel != null and _map_panel.visible and _map_panel.get_global_rect().has_point(mpos):
		return true
	return false


func _build_compass_bar(base_style: StyleBoxFlat) -> void:
	var cstyle := base_style.duplicate() as StyleBoxFlat
	cstyle.bg_color = Color(0.06, 0.07, 0.09, 0.78)
	cstyle.border_color = Color(0.75, 0.80, 0.74, 0.34)
	cstyle.content_margin_left = 10
	cstyle.content_margin_right = 10
	cstyle.content_margin_top = 4
	cstyle.content_margin_bottom = 4

	_compass_panel = PanelContainer.new()
	_compass_panel.name = "CompassPanel"
	_compass_panel.anchor_left = 0.5
	_compass_panel.anchor_right = 0.5
	_compass_panel.anchor_top = 0.0
	_compass_panel.anchor_bottom = 0.0
	_compass_panel.offset_left = -210.0
	_compass_panel.offset_right = 210.0
	_compass_panel.offset_top = 12.0
	_compass_panel.offset_bottom = 66.0
	_compass_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_compass_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_compass_panel.visible = false
	_compass_panel.add_theme_stylebox_override("panel", cstyle)
	add_child(_compass_panel)

	_compass = _CompassWidget.new()
	_compass.name = "CompassWidget"
	_compass.custom_minimum_size = Vector2(396.0, 44.0)
	_compass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_compass_panel.add_child(_compass)


func _build_world_map_overlay() -> void:
	var mstyle := StyleBoxFlat.new()
	mstyle.bg_color = Color(0.05, 0.06, 0.08, 0.94)
	mstyle.border_color = Color(0.45, 0.82, 0.80, 0.78)
	mstyle.set_border_width_all(2)
	mstyle.set_corner_radius_all(8)
	mstyle.content_margin_left = 14
	mstyle.content_margin_right = 14
	mstyle.content_margin_top = 12
	mstyle.content_margin_bottom = 12

	_map_panel = PanelContainer.new()
	_map_panel.name = "WorldMapPanel"
	_map_panel.anchor_left = 0.5
	_map_panel.anchor_right = 0.5
	_map_panel.anchor_top = 0.5
	_map_panel.anchor_bottom = 0.5
	_map_panel.offset_left = -360.0
	_map_panel.offset_right = 360.0
	_map_panel.offset_top = -270.0
	_map_panel.offset_bottom = 270.0
	_map_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_map_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_map_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_map_panel.visible = false
	_map_panel.add_theme_stylebox_override("panel", mstyle)
	add_child(_map_panel)

	var root_vbox := VBoxContainer.new()
	root_vbox.name = "MapVBox"
	root_vbox.add_theme_constant_override("separation", 10)
	_map_panel.add_child(root_vbox)

	var header := HBoxContainer.new()
	root_vbox.add_child(header)
	var title_lbl := Label.new()
	title_lbl.text = "КАРТА ДОЛИНЫ ПЕРФЕКШН · 4096×4096 м"
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.add_theme_font_size_override("font_size", 16)
	title_lbl.add_theme_color_override("font_color", Color(0.88, 0.94, 0.92))
	header.add_child(title_lbl)

	_map_close_btn = Button.new()
	_map_close_btn.name = "MapCloseButton"
	_map_close_btn.text = "Закрыть [M / Esc]"
	_map_close_btn.focus_mode = Control.FOCUS_NONE
	_map_close_btn.pressed.connect(func() -> void: set_world_map_open(false))
	header.add_child(_map_close_btn)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	root_vbox.add_child(body)

	_map_canvas = _WorldMapCanvas.new()
	_map_canvas.name = "WorldMapCanvas"
	_map_canvas.custom_minimum_size = Vector2(460.0, 460.0)
	_map_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(_map_canvas)

	_map_info_lbl = Label.new()
	_map_info_lbl.name = "MapInfoLabel"
	_map_info_lbl.custom_minimum_size = Vector2(215.0, 460.0)
	_map_info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_map_info_lbl.add_theme_font_size_override("font_size", 13)
	_map_info_lbl.add_theme_color_override("font_color", Color(0.90, 0.90, 0.86))
	_map_info_lbl.add_theme_constant_override("line_spacing", 4)
	body.add_child(_map_info_lbl)


func _refresh_map_sidebar(map_state: Dictionary, nav_markers: Array) -> void:
	if _map_info_lbl == null:
		return
	var sec := String(map_state.get("sector_title", "Долина Перфекшн"))
	var obj := String(map_state.get("objective", ""))
	var p_xz := map_state.get("player_xz", Vector2.ZERO) as Vector2
	var hdg := roundi(fposmod(float(map_state.get("player_heading_deg", 0.0)), 360.0)) % 360
	var nav_lines := ""
	for item in nav_markers:
		if item is Dictionary:
			var m := item as Dictionary
			nav_lines += "• %s (%d м)\n" % [String(m.get("label", "")), roundi(float(m.get("distance", 0.0)))]
	if nav_lines.is_empty():
		nav_lines = "• Свободный маршрут\n"
	var barrier_st := "Проход открыт к М5" if bool(map_state.get("m4_blockade_open", false)) else "Завал в каньоне М4"
	_map_info_lbl.text = (
		"%s\n\nЦель:\n%s\n\nКурс: %s (%03d°)\nКоорд.: %.0f, %.0f\n\nОриентиры:\n%s\nЛегенда:\n▲ Багги · ● Миссия\n■ Гараж PSS\n● Перфекшн: городок и NPC\n━ Трасса · ┈ Срезка\n━ Скалы · ━ Туннель\n▬ %s"
		% [sec, obj, NavigationRules.heading_label(float(hdg)), hdg, p_xz.x, p_xz.y, nav_lines, barrier_st]
	)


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
	boosting: bool = false,
	boost_max_cd: float = 2.5,
	on_rock: bool = false,
	in_tunnel: bool = false
) -> void:
	_last_on_rock = on_rock
	_last_in_tunnel = in_tunnel
	if _corner_hint_label != null:
		_corner_hint_label.text = "[LB] Карта  ·  [Start] Меню" if device == "gamepad" else "[M] Карта  ·  [Esc] Меню"
	var kmh := roundi(absf(speed_mps) * 3.6)
	var gear := "R" if speed_mps < -0.3 else ("D" if speed_mps > 0.3 else "N")
	if _gear_lbl != null:
		_gear_lbl.text = gear
		var gcol := Color(1.0, 0.44, 0.32) if gear == "R" else (Color(0.45, 0.96, 0.62) if gear == "D" else Color(0.84, 0.86, 0.88))
		_gear_lbl.add_theme_color_override("font_color", gcol)
	if _speed_val_lbl != null:
		_speed_val_lbl.text = "%d" % kmh

	var surf := HudRules.surface_tag(on_track, on_rock, in_tunnel)
	var surf_col := HudRules.surface_color(surf)
	if _surface_lbl != null:
		_surface_lbl.text = surf
		_surface_lbl.add_theme_color_override("font_color", surf_col)
	if _surface_style != null:
		_surface_style.border_color = Color(surf_col.r, surf_col.g, surf_col.b, 0.70)

	var boost_key := "RB" if device == "gamepad" else "Shift"
	var st := HudRules.module_slot_state(boosting, boost_cd, boost_max_cd)
	var boost_txt := "[%s] ГОТОВ" % boost_key
	var b_col := Color(1.0, 0.82, 0.32)
	if bool(st["active"]):
		boost_txt = "[%s] АКТИВЕН" % boost_key
		b_col = Color(0.38, 0.96, 0.92)
	elif not bool(st["ready"]):
		boost_txt = "[%s] %.1f с" % [boost_key, float(st["cooldown"])]
		b_col = Color(0.68, 0.72, 0.76)
	_apply_module_tile(_boost_slot_lbl, _boost_slot_bar, _boost_slot_fill, _boost_slot_style, boost_txt, float(st["fill_ratio"]), b_col)


func _apply_module_tile(
	lbl: Label,
	bar: ProgressBar,
	fill_st: StyleBoxFlat,
	box_st: StyleBoxFlat,
	text_val: String,
	fill_ratio: float,
	col: Color
) -> void:
	if lbl != null:
		lbl.text = text_val
		lbl.add_theme_color_override("font_color", col)
	if bar != null:
		bar.value = fill_ratio
	if fill_st != null:
		fill_st.bg_color = Color(col.r, col.g, col.b, 0.95)
	if box_st != null:
		box_st.border_color = Color(col.r, col.g, col.b, 0.65 if fill_ratio >= 0.99 else 0.24)


func _format_context_prompt(code: String, device: String) -> String:
	var use_btn := "[X]" if device == "gamepad" else "[E]"
	var restart_btn := "[Back]" if device == "gamepad" else "[Backspace]"
	var menu_btn := "[Start]" if device == "gamepad" else "[Esc]"
	var msg := ""
	match code:
		"open_contract_board":
			msg = "Нажмите %s — Доска PSS и мастерская Эрла" % use_btn
		"scan_recon":
			msg = "Сканирование зоны: удерживайтесь в кольце без лишнего шума..."
		"recon_too_loud":
			msg = "ШУМ ПРЕВЫШЕН — снизьте скорость для сканирования!"
		"place_bomb":
			msg = "Удерживайте %s — установить заряд" % use_btn
		"placing_bomb":
			msg = "Идёт установка заряда (%s)..." % use_btn
		"stop_to_plant":
			msg = "Остановите багги в зоне, чтобы установить заряд %s" % use_btn
		"inspect_hold":
			msg = "Удерживайте %s — осмотреть объект" % use_btn
		"inspect_probe":
			msg = "Удерживайте %s — осмотреть жёлтый зонд" % use_btn
		"inspect_probe_deep":
			msg = "Удерживайте %s — проверить маркировку зонда" % use_btn
		"inspect_relay":
			msg = "Удерживайте %s — осмотреть ретранслятор «ГеоТек»" % use_btn
		"inspect_relay_scan":
			msg = "Удерживайте %s — считать сигнал ретранслятора" % use_btn
		"inspect_m3_terminal_start":
			msg = "Удерживайте %s — запустить глушилку и перехват логов" % use_btn
		"inspect_m3_terminal_logs":
			msg = "Удерживайте %s — забрать ключ-пакет и апгрейд радара" % use_btn
		"inspect_m4_recon":
			msg = "Удерживайте %s — осмотреть химпробы и зонд «ГеоТек»" % use_btn
		"inspect_m4_breach":
			msg = "Удерживайте %s — осмотреть пробитый проход к шахте" % use_btn
		"inspect_m5_archive":
			msg = "Удерживайте %s — скачать документы архива «ГеоТек»" % use_btn
		"inspect_m5_wreck":
			msg = "Удерживайте %s — просканировать чёрный ящик обломков" % use_btn
		"inspect_m6_lab":
			msg = "Удерживайте %s — обыскать лабораторию «ГеоТек»" % use_btn
		"inspect_epilogue":
			msg = "Удерживайте %s — передать досье «ГеоТек» в штаб PSS" % use_btn
		"inspecting":
			msg = "Идёт сканирование (%s)..." % use_btn
		"stop_to_inspect":
			msg = "Остановите багги в зоне, чтобы осмотреть %s" % use_btn
		"release_use":
			msg = "Отпустите %s и нажмите снова для повторного осмотра" % use_btn
		"transit_route":
			msg = "[Enter] Отметить цель на радаре" if device != "gamepad" else ""
		"skip_outro":
			msg = "[Enter] К экрану победы" if device != "gamepad" else ""
		"restart":
			msg = "%s — рестарт этапа  ·  %s — меню" % [restart_btn, menu_btn]
	return msg


func _contract_progress_detail(
	campaign_mode: String,
	worms_alive: int,
	worms_total: int,
	bomb_state: String,
	extra: Dictionary
) -> String:
	if campaign_mode == CampaignRules.MODE_CONTRACT_TRANSIT:
		return "Выезд по контракту · Награда: +%d кр." % int(extra.get("contract_reward", 0))
	if campaign_mode == CampaignRules.MODE_CONTRACT_RETURN:
		return "Контракт выполнен · Сдай отчёт в Гараже PSS (+%d кр.)" % int(extra.get("contract_reward", 0))
	var arch := String(extra.get("contract_archetype", ""))
	if arch == ContractRules.ARCH_RECON:
		var pct := clampi(roundi(float(extra.get("contract_recon_progress", 0.0)) * 100.0), 0, 100)
		var loud := " · ШУМ ПРЕВЫШЕН!" if bool(extra.get("contract_too_loud", false)) else ""
		return "Скан: %d%%%s" % [pct, loud]
	if arch == ContractRules.ARCH_DEFENSE:
		var sec_rem := maxi(0, ceili(float(extra.get("contract_defense_remaining", 0.0))))
		var st_hp := float(extra.get("contract_station_hp", StationRules.STATION_HP))
		var st_pct := clampi(roundi((st_hp / maxf(StationRules.STATION_HP, 1.0)) * 100.0), 0, 100)
		return "Оборона: %d с · Периметр %d%%" % [sec_rem, st_pct]
	if arch == ContractRules.ARCH_BOMB or arch == ContractRules.ARCH_NEST:
		if bomb_state == BombRules.STATE_ARMED:
			return "Бомба: %.1f с" % float(extra.get("bomb_fuse_remaining", 0.0))
		return "Черви: %d/%d · Установи заряд [E]" % [worms_alive, worms_total]
	return "Цели: %d/%d" % [worms_alive, worms_total]


func _mission_tag_text(campaign_mode: String, is_outro: bool) -> String:
	if is_outro:
		return "ИТОГ КАМПАНИИ"
	if campaign_mode == CoopRules.MODE_NET_HUNT:
		return "СЕТЕВАЯ ОХОТА"
	if campaign_mode == CampaignRules.MODE_CONTRACT_ACTIVE or campaign_mode == CampaignRules.MODE_CONTRACT_TRANSIT or campaign_mode == CampaignRules.MODE_CONTRACT_RETURN:
		return "КОНТРАКТ PSS"
	if campaign_mode == CampaignRules.MODE_FREEROAM:
		return "СВОБОДНАЯ ОХОТА"
	if campaign_mode == CampaignRules.MODE_TRANSIT:
		return "ПЕРЕГОН"
	if campaign_mode == CampaignRules.MODE_EPILOGUE:
		return "ФИНАЛ"
	if campaign_mode == CampaignRules.MODE_CLEANUP:
		return "ЗАЧИСТКА"
	return "ЗАДАНИЕ"


func _mission_progress_detail(
	campaign_mode: String,
	mission_no: int,
	worms_alive: int,
	worms_total: int,
	extra: Dictionary
) -> String:
	var bomb_state := String(extra.get("bomb_state", ""))
	if campaign_mode == CoopRules.MODE_NET_HUNT:
		return "Черви: %d · %s" % [worms_alive, String(extra.get("net_status", ""))]
	if campaign_mode == CampaignRules.MODE_CLEANUP:
		var c_tot := int(extra.get("cleanup_total", CampaignRules.CLEANUP_TOTAL))
		return "Осталось особей: %d/%d" % [worms_alive, c_tot]
	if campaign_mode == CampaignRules.MODE_EPILOGUE:
		return "Все беглецы добиты (3/3) · База PSS"
	if campaign_mode == CampaignRules.MODE_FREEROAM:
		var cr := int(extra.get("credits", 0))
		var cnt := int(extra.get("contracts_completed", 0))
		if cr > 0 or cnt > 0:
			return "Закрыто контрактов: %d · Счёт: %d кр." % [cnt, cr]
		return "Секторы: 6/6 · Долина чиста на 100%"
	if campaign_mode == CampaignRules.MODE_CONTRACT_TRANSIT or campaign_mode == CampaignRules.MODE_CONTRACT_RETURN or campaign_mode == CampaignRules.MODE_CONTRACT_ACTIVE:
		return _contract_progress_detail(campaign_mode, worms_alive, worms_total, bomb_state, extra)
	if campaign_mode != CampaignRules.MODE_ACTIVE:
		return ""

	var parts: Array[String] = []
	var story_total := int(extra.get("story_steps_total", 0))
	if story_total > 0:
		parts.append("Шаг %d/%d" % [int(extra.get("story_step_index", 1)), story_total])
	if worms_total > 0 and mission_no != 3 and mission_no != 6:
		parts.append("Черви: %d/%d" % [worms_alive, worms_total])
	var story_stage := String(extra.get("story_stage_id", ""))
	if bomb_state == BombRules.STATE_ARMED:
		var fuse := float(extra.get("bomb_fuse_remaining", 0.0))
		parts.append("Бомбы: 2/2 · %.1f с" % fuse if mission_no == 4 else "Бомба: %.1f с" % fuse)
	elif mission_no == 4 and (story_stage == "m4_bombs_assault" or story_stage.is_empty()):
		parts.append("Заряды: %d/%d" % [int(extra.get("m4_bombs_placed", 0)), int(extra.get("m4_bombs_total", 2))])

	if mission_no == 3:
		var st_hp := float(extra.get("station_hp", StationRules.STATION_HP))
		var st_max := maxf(float(extra.get("station_max_hp", StationRules.STATION_HP)), 1.0)
		var st_pct := clampi(roundi((st_hp / st_max) * 100.0), 0, 100)
		if story_stage == "m3_defend_waves" or story_stage.is_empty():
			var wave_num := int(extra.get("wave_num", 1))
			var wave_total := int(extra.get("wave_total", StationRules.WAVE_SIZES.size()))
			parts.append("Волна %d/%d · Станция %d%%" % [wave_num, wave_total, st_pct])
		else:
			parts.append("Станция %d%%" % st_pct)
	elif mission_no == 5:
		if story_stage == "m5_inspect_archive":
			parts.append("Радар: ПОМЕХИ")
		elif bool(extra.get("m5_generator_destroyed", false)):
			parts.append("Генератор СНЕСЁН · Радар ЧИСТ")
		else:
			var g_hp := float(extra.get("m5_generator_hp", MineRules.GENERATOR_HP))
			var g_max := maxf(float(extra.get("m5_generator_max_hp", MineRules.GENERATOR_HP)), 1.0)
			parts.append("Генератор: %d%% · ПОМЕХИ" % clampi(roundi((g_hp / g_max) * 100.0), 0, 100))
	elif mission_no == 6 and story_stage != "m6_inspect_lab":
		var m6_st := String(extra.get("m6_stage", BossRules.STAGE_GUARDS))
		if m6_st == BossRules.STAGE_GUARDS:
			parts.append("Стража логова: волна %d/%d" % [
				int(extra.get("m6_guard_wave", 1)),
				int(extra.get("m6_guard_waves_total", BossRules.GUARD_WAVE_SIZES.size())),
			])
		elif m6_st == BossRules.STAGE_BOSS:
			var b_hp := float(extra.get("m6_boss_hp", BossRules.BOSS_HP))
			var b_max := maxf(float(extra.get("m6_boss_max_hp", BossRules.BOSS_HP)), 1.0)
			var b_pct := clampi(roundi((b_hp / b_max) * 100.0), 0, 100)
			var alert := String(extra.get("m6_boss_alert", "listening"))
			var alert_ru := "ТИШИНА"
			if alert == "exposed":
				alert_ru = "ПАСТЬ ОТКРЫТА — БЕЙ!"
			elif alert == "hunting_decoy":
				alert_ru = "ИДЁТ НА ПРИМАНКУ"
			elif alert == "hunting_noise":
				alert_ru = "ОХОТИТСЯ НА ШУМ"
			parts.append("Слепой роющий: %d%% · %s" % [b_pct, alert_ru])
		else:
			parts.append("Логово: ЗАРЯД ВЗВЕДЁН" if bomb_state == BombRules.STATE_ARMED else "Логово открыто · [E] Заряд")

	return " · ".join(parts)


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
	var is_outro := bool(extra.get("outro_active", false))
	_outro_hud_hidden = is_outro
	if _corner_hint_panel != null:
		_corner_hint_panel.visible = not is_outro
	if _compass_panel != null:
		_compass_panel.visible = not is_outro
	if _drive_box != null:
		_drive_box.visible = not is_outro
	if _radar != null and is_outro:
		_radar.visible = false
	if _mission_panel != null:
		_mission_panel.visible = true

	var max_hp := maxf(float(extra.get("player_max_hp", 100.0)), 1.0)
	var hp_cur := clampi(roundi(player_hp), 0, roundi(max_hp))
	var max_hp_i := roundi(max_hp)
	var has_armor := bool(extra.get("armor_upgrade", false))
	var a_ratio := HudRules.armor_ratio(player_hp, max_hp)
	var a_col := HudRules.armor_color(a_ratio)
	if _armor_val_lbl != null:
		var badge := " · БРОНЯ M4" if has_armor else ""
		_armor_val_lbl.text = "%d/%d%s" % [hp_cur, max_hp_i, badge]
		_armor_val_lbl.add_theme_color_override("font_color", Color(0.56, 0.92, 1.0) if has_armor and a_ratio >= 0.60 else a_col)
	if _armor_bar != null:
		_armor_bar.value = a_ratio
	if _armor_fill != null:
		_armor_fill.bg_color = Color(0.34, 0.86, 0.96, 0.95) if has_armor and a_ratio >= 0.60 else Color(a_col.r, a_col.g, a_col.b, 0.95)

	var campaign_mode := String(extra.get("campaign_mode", CampaignRules.MODE_ACTIVE))
	var on_rock := _last_on_rock or (campaign_mode == CampaignRules.MODE_ACTIVE and bool(extra.get("buggy_on_rock", false)))
	var n_tier := HudRules.noise_tier(noise_m, on_rock)
	var n_col := HudRules.noise_color(n_tier)
	var n_lbl := HudRules.noise_tier_label(n_tier, on_rock, _last_in_tunnel)
	if _noise_val_lbl != null:
		if _last_in_tunnel:
			_noise_val_lbl.text = "%d м · ТУННЕЛЬ ×0.35" % (0 if on_rock else roundi(noise_m))
		else:
			_noise_val_lbl.text = "0 м · СКАЛА" if on_rock else "%d м · %s" % [roundi(noise_m), n_lbl]
		_noise_val_lbl.add_theme_color_override("font_color", Color(0.32, 0.94, 0.90) if _last_in_tunnel else n_col)
	if _noise_bar != null:
		_noise_bar.value = 0.04 if on_rock else maxf(0.04, HudRules.noise_ratio(noise_m, HudRules.RADAR_DEFAULT_RANGE_M))
	if _noise_fill != null:
		_noise_fill.bg_color = Color(n_col.r, n_col.g, n_col.b, 0.95)
	_update_cargo_gauge(extra)
	_update_heat_gauge(extra)

	var decoy_cd := float(extra.get("decoy_cooldown", 0.0))
	var decoy_max_cd := float(extra.get("decoy_max_cooldown", WormRules.DECOY_COOLDOWN))
	var decoy_active := bool(extra.get("decoy_active", false))
	var decoy_btn := "D↓" if device == "gamepad" else "G"
	var d_st := HudRules.module_slot_state(decoy_active, decoy_cd, decoy_max_cd)
	var decoy_txt := "Приманка [%s]" % decoy_btn
	var d_col := Color(0.28, 0.94, 0.88)
	if bool(d_st["active"]):
		decoy_txt = "Приманка: АКТИВНА"
		d_col = Color(0.24, 1.0, 0.90)
	elif not bool(d_st["ready"]):
		decoy_txt = "[%s] %.0f с" % [decoy_btn, ceilf(float(d_st["cooldown"]))]
		d_col = Color(0.68, 0.72, 0.76)
	_apply_module_tile(_decoy_slot_lbl, _decoy_slot_bar, _decoy_slot_fill, _decoy_slot_style, decoy_txt, float(d_st["fill_ratio"]), d_col)

	var title := String(extra.get("mission_title", "Миссия 1: Пропавший скот"))
	var mission_no := int(extra.get("mission_no", 1))
	var bomb_state := String(extra.get("bomb_state", ""))
	if _mission_tag_label != null:
		_mission_tag_label.text = _mission_tag_text(campaign_mode, is_outro)
	if _mission_title_label != null:
		_mission_title_label.text = title
	if is_outro:
		_mission_label.text = "Кампания пройдена (100%%)"
	else:
		var detail := _mission_progress_detail(campaign_mode, mission_no, worms_alive, worms_total, extra)
		if detail.is_empty():
			_mission_label.text = "Цель: %s" % objective
		else:
			_mission_label.text = "Цель: %s\n%s" % [objective, detail]

	if _bomb_bar != null:
		var bomb_hud_active := campaign_mode == CampaignRules.MODE_ACTIVE or campaign_mode == CampaignRules.MODE_CONTRACT_ACTIVE
		var placing := bomb_hud_active and bomb_state == BombRules.STATE_PLACING
		var inspecting := (bomb_hud_active or campaign_mode == CampaignRules.MODE_EPILOGUE) and bool(extra.get("story_inspecting", false))
		_bomb_bar.visible = placing or inspecting
		var bar_val := float(extra.get("story_inspect_progress", 0.0)) if inspecting else float(extra.get("bomb_progress", 0.0))
		_bomb_bar.value = clampf(bar_val, 0.0, 1.0)

	var radio_body := String(extra.get("radio_body", ""))
	var speaker_id := String(extra.get("radio_speaker", ""))
	var speaker_title := String(extra.get("radio_speaker_title", ""))
	var radio_progress := float(extra.get("radio_progress", 0.0))
	var queue_rem := int(extra.get("radio_queue_remaining", 0))

	var notice_text := ""
	var notice_color := Color(1.0, 0.76, 0.32)
	if defeat:
		notice_color = Color(1.0, 0.32, 0.25)
		var station_broken := mission_no == 3 and float(extra.get("station_hp", 1.0)) <= 0.0
		notice_text = "СТАНЦИЯ РАЗРУШЕНА" if station_broken else "БАГГИ УНИЧТОЖЕН"
	elif victory and campaign_mode == CampaignRules.MODE_ACTIVE:
		notice_color = Color(0.45, 0.95, 0.48)
		notice_text = "МИССИЯ ВЫПОЛНЕНА!"
	elif radio_body.is_empty() and not notice.is_empty():
		notice_color = _speaker_id_color(speaker_id)
		notice_text = notice
	elif radio_body.is_empty() and not String(extra.get("cargo_toast", "")).is_empty():
		notice_color = Color(1.0, 0.80, 0.32)
		notice_text = String(extra.get("cargo_toast", ""))
	_notice_label.add_theme_color_override("font_color", notice_color)
	_notice_label.text = notice_text
	if _notice_panel != null:
		_notice_panel.visible = not notice_text.is_empty()
	if _notice_blur_mat != null:
		_notice_blur_mat.set_shader_parameter("accent_color", Color(notice_color.r, notice_color.g, notice_color.b, 0.90))
	if _notice_style != null:
		_notice_style.border_color = Color(notice_color.r, notice_color.g, notice_color.b, 0.65)

	_update_dialog_panel(speaker_id, speaker_title, radio_body, radio_progress, queue_rem, device, float(extra.get("radar_jam", 0.0)))

	var ctx_code := String(extra.get("context_prompt", ""))
	var ctx_msg := _format_context_prompt(ctx_code, device)
	if _context_panel != null and _context_label != null:
		var dialog_up := _dialog_panel != null and _dialog_panel.visible
		if _context_center != null:
			_context_center.offset_top = -236.0 if dialog_up else -84.0
			_context_center.offset_bottom = -194.0 if dialog_up else -28.0
		var show_ctx := not ctx_msg.is_empty() and (not dialog_up or ctx_code != "transit_route")
		_context_label.text = ctx_msg
		_context_panel.visible = show_ctx


func _update_cargo_gauge(extra: Dictionary) -> void:
	if _cargo_val_lbl == null:
		return
	var w_kg := float(extra.get("cargo_weight_kg", 0.0))
	var cap_kg := maxf(float(extra.get("cargo_capacity_kg", CargoRules.CAPACITY_KG)), 1.0)
	var val := int(extra.get("cargo_value", 0))
	var noise_pct := maxi(0, roundi((float(extra.get("cargo_noise_mult", 1.0)) - 1.0) * 100.0))
	var overloaded := bool(extra.get("cargo_overloaded", false))
	var heavy := bool(extra.get("cargo_heavy", false))
	var credits := int(extra.get("credits", 0))
	var txt := "%d/%d кг" % [roundi(w_kg), roundi(cap_kg)]
	if val > 0:
		txt += " (%d кр.)" % val
	elif credits > 0:
		txt += " · %d кр." % credits
	txt += " · шум +%d%%" % noise_pct
	var col := Color(0.56, 0.88, 0.72)
	if overloaded:
		txt += " · ПЕРЕГРУЗ!"
		col = Color(1.0, 0.30, 0.24)
	elif heavy:
		txt += " · ТЯЖЕЛО"
		col = Color(1.0, 0.78, 0.28)
	_cargo_val_lbl.text = txt
	_cargo_val_lbl.add_theme_color_override("font_color", col)
	if _cargo_bar != null:
		_cargo_bar.value = clampf(w_kg / cap_kg, 0.0, 1.0)
	if _cargo_fill != null:
		_cargo_fill.bg_color = Color(col.r, col.g, col.b, 0.95)


func _update_heat_gauge(extra: Dictionary) -> void:
	if _heat_val_lbl == null:
		return
	var h := float(extra.get("heat", 0.0))
	var tier := int(extra.get("heat_tier", 0))
	var hunter := bool(extra.get("heat_hunter", false))
	var s := DirectorRules.hud_summary(h, tier, hunter)
	var col := s["color"] as Color
	_heat_val_lbl.text = String(s["text"])
	_heat_val_lbl.add_theme_color_override("font_color", col)
	if _heat_bar != null:
		_heat_bar.value = float(s["ratio"])
	if _heat_fill != null:
		_heat_fill.bg_color = Color(col.r, col.g, col.b, 0.95)


func _update_dialog_panel(
	speaker_id: String,
	speaker_title: String,
	body: String,
	progress: float,
	queue_rem: int,
	device: String,
	jam_level: float = 0.0
) -> void:
	if _dialog_panel == null:
		return
	if body.is_empty():
		_dialog_panel.visible = false
		return

	_dialog_panel.visible = true
	var col := _speaker_id_color(speaker_id)
	if jam_level > 0.01 and _radar != null:
		var flicker := 0.5 + 0.5 * sin(_radar.pulse_time * 18.0)
		col = col.lerp(Color(1.0, 0.34, 0.16), flicker * 0.45 * jam_level)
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
	if speaker_id == "badger":
		return Color(0.95, 0.74, 0.28)
	if speaker_id == "tech":
		return Color(0.56, 0.84, 1.0)
	if speaker_id == "geotec_agent":
		return Color(1.0, 0.56, 0.16)
	return Color(1.0, 0.76, 0.32)


func update_reticle(camera: Camera3D, weapon_info: Dictionary, device: String) -> void:
	if _reticle == null or camera == null:
		return
	if _outro_hud_hidden:
		_reticle.has_marker = false
		_reticle.queue_redraw()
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
