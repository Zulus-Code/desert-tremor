class_name WorldRules
extends RefCounted
## Pure spatial zone table, rocky terrain masks, unified sun-arc atmospheres, and bearing math.

const HUB_ZONE_ID := 0
const PLAYABLE_MISSION_COUNT := 6
const TOTAL_ZONE_COUNT := 6

const GARAGE_POS_XZ := Vector2(-12.2, 8.0)
const GARAGE_REPAIR_XZ := Vector2(-5.8, 8.0)
const GARAGE_REPAIR_RADIUS := 4.8

const M4_BOMB_A_XZ := Vector2(-56.0, 74.0)
const M4_BOMB_B_XZ := Vector2(-60.0, 46.0)
const M4_BLOCKADE_XZ := Vector2(-56.0, 34.0)
const M4_BLOCKADE_ZONE_ID := 40

const DEFAULT_ATMO_SMOOTH_RATE := 0.72
const MAX_SUN_PITCH_STEP_DEG := 12.0
const MAX_SUN_YAW_STEP_DEG := 28.0


static func facing_yaw(from_xz: Vector2, to_xz: Vector2) -> float:
	var delta := to_xz - from_xz
	if delta.length_squared() < 1e-6:
		return 0.0
	return atan2(-delta.x, -delta.y)


static func compute_front_arc(front_dir_xz: Vector2, half_span_rad: float = 0.64 * PI) -> Vector2:
	var dir := front_dir_xz.normalized() if front_dir_xz.length_squared() > 1e-6 else Vector2(0.0, 1.0)
	var center_ang := atan2(dir.y, dir.x)
	return Vector2(center_ang - half_span_rad, center_ang + half_span_rad)


static func bearing_and_distance(from_xz: Vector2, fwd_xz: Vector2, target_xz: Vector2) -> Dictionary:
	var delta := target_xz - from_xz
	var dist := delta.length()
	if dist <= 0.0001:
		return {"angle_deg": 0.0, "distance": 0.0}
	var fwd := fwd_xz.normalized() if fwd_xz.length_squared() > 1e-6 else Vector2(0.0, -1.0)
	var right := Vector2(-fwd.y, fwd.x)
	var dir := delta / dist
	var angle_deg := rad_to_deg(atan2(dir.dot(right), dir.dot(fwd)))
	if is_equal_approx(absf(angle_deg), 180.0):
		angle_deg = 180.0
	return {"angle_deg": angle_deg, "distance": dist}


static func terrain_zone_rockiness(x: float, z: float) -> float:
	# East red-rock canyon corridor + NW sandstone shelf + SW canyon ridge/pass + outer valley rim
	var canyon_dist := Vector2(x - 98.0, z + 52.0).length()
	var approach_dist := _point_segment_dist(Vector2(x, z), Vector2(62.0, -18.0), Vector2(98.0, -52.0))
	var canyon := 1.0 - smoothstep(10.0, 36.0, minf(canyon_dist * 0.85, approach_dist))

	var nw_mesa := 1.0 - smoothstep(14.0, 34.0, Vector2(x + 48.0, z + 42.0).length())
	var sw_corridor := _point_segment_dist(Vector2(x, z), Vector2(-44.0, 62.0), Vector2(-56.0, 34.0))
	var sw_basin := Vector2(x + 62.0, z - 60.0).length()
	var sw_ridge := 1.0 - smoothstep(10.0, 32.0, minf(sw_corridor, sw_basin))
	var quarry := 1.0 - smoothstep(14.0, 34.0, Vector2(x + 78.0, z - 10.0).length())
	var rim := smoothstep(124.0, 165.0, Vector2(x, z).length())
	return clampf(maxf(maxf(canyon * 0.92, nw_mesa * 0.78), maxf(maxf(sw_ridge * 0.62, quarry * 0.68), rim)), 0.0, 1.0)


static func get_m4_rock_shelves() -> Array[Dictionary]:
	# Elevated flat stone shelf OBBs across the SW canyon: safe from worm burrowing.
	return [
		{"center": Vector2(-45.0, 62.0), "hx": 6.2, "hz": 3.1, "yaw": 0.0},
		{"center": Vector2(-54.0, 66.0), "hx": 6.2, "hz": 3.1, "yaw": -0.55},
		{"center": Vector2(-54.0, 52.0), "hx": 6.2, "hz": 3.1, "yaw": 0.45},
		{"center": Vector2(-68.0, 60.0), "hx": 6.0, "hz": 3.1, "yaw": 1.45},
	]


static func is_point_on_rock_shelf(x: float, z: float, pad: float = 0.0) -> bool:
	for shelf in get_m4_rock_shelves():
		var c := shelf["center"] as Vector2
		var hx := float(shelf["hx"]) + pad
		var hz := float(shelf["hz"]) + pad
		var yaw := float(shelf["yaw"])
		var cos_y := cos(yaw)
		var sin_y := sin(yaw)
		var dx := x - c.x
		var dz := z - c.y
		var lx := dx * cos_y - dz * sin_y
		var lz := dx * sin_y + dz * cos_y
		if absf(lx) <= hx and absf(lz) <= hz:
			return true
	return false


static func is_rock_blocked_for_worm(x: float, z: float) -> bool:
	return is_point_on_rock_shelf(x, z, 0.55) or terrain_zone_rockiness(x, z) >= 0.76


static func is_buggy_on_rock(x: float, z: float) -> bool:
	return is_point_on_rock_shelf(x, z, 0.20) or terrain_zone_rockiness(x, z) >= 0.60


static func get_all_zones() -> Array[Dictionary]:
	var zones: Array[Dictionary] = []
	for no in range(1, TOTAL_ZONE_COUNT + 1):
		zones.append(get_zone_config(no))
	return zones


static func get_zone_config(mission_no: int) -> Dictionary:
	match mission_no:
		1:
			return {
				"zone_id": 1,
				"implemented": true,
				"title": "Пропавший скот",
				"sector": "Северное ранчо Вэла",
				"spawn_pos": Vector2(0.0, 6.0),
				"spawn_yaw": facing_yaw(Vector2(0.0, 6.0), Vector2(0.0, -26.0)),
				"trigger_center": Vector2(0.0, -26.0),
				"trigger_radius": 22.0,
				"build_radius": 90.0,
				"waypoint_xz": Vector2(0.0, -26.0),
				"checkpoint_xz": Vector2(0.0, 6.0),
				"checkpoint_yaw": facing_yaw(Vector2(0.0, 6.0), Vector2(0.0, -26.0)),
			}
		2:
			return {
				"zone_id": 2,
				"implemented": true,
				"title": "Кладка в пещере",
				"sector": "Красный каньон (восток)",
				"spawn_pos": Vector2(58.0, -12.0),
				"spawn_yaw": facing_yaw(Vector2(58.0, -12.0), Vector2(98.0, -52.0)),
				"trigger_center": Vector2(78.0, -34.0),
				"trigger_radius": 31.0,
				"build_radius": 82.0,
				"waypoint_xz": Vector2(98.0, -52.0),
				"checkpoint_xz": Vector2(58.0, -12.0),
				"checkpoint_yaw": facing_yaw(Vector2(58.0, -12.0), Vector2(98.0, -52.0)),
			}
		3:
			return {
				"zone_id": 3,
				"implemented": true,
				"title": "Сейсмостанция под угрозой",
				"sector": "Южная сейсмостанция PSS",
				"spawn_pos": Vector2(18.0, 28.0),
				"spawn_yaw": facing_yaw(Vector2(18.0, 28.0), Vector2(18.0, 92.0)),
				"trigger_center": Vector2(18.0, 74.0),
				"trigger_radius": 48.0,
				"build_radius": 80.0,
				"waypoint_xz": Vector2(18.0, 87.45),
				"checkpoint_xz": Vector2(18.0, 28.0),
				"checkpoint_yaw": facing_yaw(Vector2(18.0, 28.0), Vector2(18.0, 92.0)),
			}
		4:
			return {
				"zone_id": 4,
				"implemented": true,
				"title": "Каньон",
				"sector": "Юго-западный каньон",
				"spawn_pos": Vector2(-30.0, 62.0),
				"spawn_yaw": facing_yaw(Vector2(-30.0, 62.0), Vector2(-56.0, 62.0)),
				"trigger_center": Vector2(-52.0, 62.0),
				"trigger_radius": 26.0,
				"build_radius": 95.0,
				"waypoint_xz": Vector2(-54.0, 62.0),
				"checkpoint_xz": Vector2(-30.0, 62.0),
				"checkpoint_yaw": facing_yaw(Vector2(-30.0, 62.0), Vector2(-56.0, 62.0)),
			}
		5:
			return {
				"zone_id": 5,
				"implemented": true,
				"title": "Шахта «ГеоТек»",
				"sector": "Северо-западное плато",
				"spawn_pos": Vector2(-46.0, -8.0),
				"spawn_yaw": facing_yaw(Vector2(-46.0, -8.0), Vector2(-48.0, -42.0)),
				"trigger_center": Vector2(-48.0, -42.0),
				"trigger_radius": 35.0,
				"build_radius": 120.0,
				"waypoint_xz": Vector2(-48.0, -42.0),
				"checkpoint_xz": Vector2(-46.0, -8.0),
				"checkpoint_yaw": facing_yaw(Vector2(-46.0, -8.0), Vector2(-48.0, -42.0)),
			}
		6:
			return {
				"zone_id": 6,
				"implemented": true,
				"title": "Охота на матку",
				"sector": "Западный карьер",
				"spawn_pos": Vector2(-40.0, 12.0),
				"spawn_yaw": facing_yaw(Vector2(-40.0, 12.0), Vector2(-78.0, 10.0)),
				"trigger_center": Vector2(-78.0, 10.0),
				"trigger_radius": 40.0,
				"build_radius": 120.0,
				"waypoint_xz": Vector2(-78.0, 10.0),
				"checkpoint_xz": Vector2(-40.0, 12.0),
				"checkpoint_yaw": facing_yaw(Vector2(-40.0, 12.0), Vector2(-78.0, 10.0)),
			}
	return get_zone_config(1)


static func is_in_zone_trigger(mission_no: int, pos_xz: Vector2) -> bool:
	var cfg := get_zone_config(mission_no)
	var center := cfg["trigger_center"] as Vector2
	var radius := float(cfg["trigger_radius"])
	return pos_xz.distance_to(center) <= radius


static func is_in_build_radius(mission_no: int, pos_xz: Vector2) -> bool:
	var cfg := get_zone_config(mission_no)
	var center := cfg["waypoint_xz"] as Vector2
	var radius := float(cfg["build_radius"])
	return pos_xz.distance_to(center) <= radius


static func is_in_garage_pad(pos_xz: Vector2) -> bool:
	return pos_xz.distance_to(GARAGE_REPAIR_XZ) <= GARAGE_REPAIR_RADIUS


static func get_zone_clear_spots() -> Array[Dictionary]:
	# Reserve building footprints, approach mouths, and future M4-M6 sectors against random boulder scatter.
	return [
		{"pos": Vector2(0.0, 6.0), "radius": 11.0},
		{"pos": GARAGE_POS_XZ, "radius": 10.5},
		{"pos": Vector2(0.0, -26.0), "radius": 13.0},
		{"pos": Vector2(-12.0, -26.0), "radius": 11.0},
		{"pos": Vector2(12.0, -26.0), "radius": 11.0},
		{"pos": Vector2(-19.5, -42.0), "radius": 12.0},
		{"pos": Vector2(-10.8, -48.5), "radius": 9.5},
		{"pos": Vector2(16.0, -86.0), "radius": 15.0},
		{"pos": Vector2(34.0, -36.0), "radius": 7.0},
		{"pos": Vector2(58.0, -12.0), "radius": 13.5},
		{"pos": Vector2(78.0, -34.0), "radius": 20.0},
		{"pos": Vector2(98.0, -52.0), "radius": 28.0},
		{"pos": Vector2(54.0, 32.0), "radius": 7.0},
		{"pos": Vector2(18.0, 28.0), "radius": 13.0},
		{"pos": Vector2(18.0, 92.0), "radius": 22.0},
		{"pos": Vector2(-30.0, 62.0), "radius": 11.0},
		{"pos": Vector2(-58.0, 60.0), "radius": 26.0},
		{"pos": M4_BLOCKADE_XZ, "radius": 16.0},
		{"pos": Vector2(-48.0, -42.0), "radius": 28.0},
		{"pos": Vector2(-48.0, -64.0), "radius": 14.0},
		{"pos": Vector2(-63.0, -46.0), "radius": 12.0},
		{"pos": Vector2(-40.0, 12.0), "radius": 14.0},
		{"pos": Vector2(-78.0, 10.0), "radius": 28.0},
	]


static func get_scene_profile(mission_no: int, in_menu: bool = false) -> Dictionary:
	# Single coherent sun arc across the day: East-SE morning -> afternoon -> West dusk.
	if in_menu:
		return {
			"spawn_pos": Vector2(0.0, 6.0),
			"spawn_yaw": 0.0,
			"sky_top": Color(0.25, 0.47, 0.72),
			"sky_horizon": Color(0.86, 0.76, 0.59),
			"ground_bottom": Color(0.60, 0.49, 0.34),
			"fog_color": Color(0.85, 0.76, 0.60),
			"fog_density": 0.0035,
			"sun_pitch_deg": -36.0,
			"sun_yaw_deg": -72.0,
			"sun_color": Color(1.0, 0.93, 0.80),
			"sun_energy": 1.55,
			"ambient_energy": 0.56,
		}
	var cfg := get_zone_config(mission_no)
	var sp := cfg["spawn_pos"] as Vector2
	var syaw := float(cfg["spawn_yaw"])
	match mission_no:
		2:
			return {
				"spawn_pos": sp,
				"spawn_yaw": syaw,
				"sky_top": Color(0.22, 0.34, 0.56),
				"sky_horizon": Color(0.92, 0.58, 0.36),
				"ground_bottom": Color(0.56, 0.37, 0.25),
				"fog_color": Color(0.86, 0.58, 0.40),
				"fog_density": 0.0043,
				"sun_pitch_deg": -24.0,
				"sun_yaw_deg": -115.0,
				"sun_color": Color(1.0, 0.78, 0.54),
				"sun_energy": 1.65,
				"ambient_energy": 0.49,
			}
		3:
			return {
				"spawn_pos": sp,
				"spawn_yaw": syaw,
				"sky_top": Color(0.09, 0.15, 0.30),
				"sky_horizon": Color(0.55, 0.42, 0.47),
				"ground_bottom": Color(0.26, 0.24, 0.26),
				"fog_color": Color(0.38, 0.34, 0.43),
				"fog_density": 0.0046,
				"sun_pitch_deg": -13.0,
				"sun_yaw_deg": -148.0,
				"sun_color": Color(0.96, 0.68, 0.50),
				"sun_energy": 1.15,
				"ambient_energy": 0.44,
			}
		4:
			return {
				"spawn_pos": sp,
				"spawn_yaw": syaw,
				"sky_top": Color(0.07, 0.11, 0.24),
				"sky_horizon": Color(0.42, 0.32, 0.40),
				"ground_bottom": Color(0.20, 0.18, 0.22),
				"fog_color": Color(0.30, 0.27, 0.36),
				"fog_density": 0.0050,
				"sun_pitch_deg": -9.0,
				"sun_yaw_deg": -162.0,
				"sun_color": Color(0.92, 0.60, 0.46),
				"sun_energy": 0.95,
				"ambient_energy": 0.40,
			}
		5:
			return {
				"spawn_pos": sp,
				"spawn_yaw": syaw,
				"sky_top": Color(0.05, 0.08, 0.18),
				"sky_horizon": Color(0.32, 0.26, 0.34),
				"ground_bottom": Color(0.16, 0.15, 0.18),
				"fog_color": Color(0.24, 0.22, 0.30),
				"fog_density": 0.0056,
				"sun_pitch_deg": -7.0,
				"sun_yaw_deg": -170.0,
				"sun_color": Color(0.86, 0.56, 0.46),
				"sun_energy": 0.80,
				"ambient_energy": 0.38,
			}
		6:
			return {
				"spawn_pos": sp,
				"spawn_yaw": syaw,
				"sky_top": Color(0.06, 0.10, 0.20),
				"sky_horizon": Color(0.46, 0.34, 0.38),
				"ground_bottom": Color(0.22, 0.18, 0.20),
				"fog_color": Color(0.32, 0.26, 0.32),
				"fog_density": 0.0052,
				"sun_pitch_deg": -15.0,
				"sun_yaw_deg": -176.0,
				"sun_color": Color(0.95, 0.72, 0.54),
				"sun_energy": 1.02,
				"ambient_energy": 0.42,
			}
	return {
		"spawn_pos": sp,
		"spawn_yaw": syaw,
		"sky_top": Color(0.28, 0.52, 0.76),
		"sky_horizon": Color(0.86, 0.80, 0.67),
		"ground_bottom": Color(0.64, 0.54, 0.38),
		"fog_color": Color(0.86, 0.78, 0.64),
		"fog_density": 0.0034,
		"sun_pitch_deg": -42.0,
		"sun_yaw_deg": -65.0,
		"sun_color": Color(1.0, 0.94, 0.84),
		"sun_energy": 1.45,
		"ambient_energy": 0.54,
	}


static func compute_target_atmosphere(
	target_mission: int,
	pos_xz: Vector2,
	in_transit: bool,
	in_menu: bool = false
) -> Dictionary:
	if in_menu:
		return get_scene_profile(1, true)
	var clamped_no := clampi(target_mission, 1, TOTAL_ZONE_COUNT)
	var target_prof := get_scene_profile(clamped_no, false)
	if not in_transit or clamped_no <= 1:
		return target_prof

	var prev_no := clamped_no - 1
	var prev_prof := get_scene_profile(prev_no, false)
	var prev_wp := get_zone_config(prev_no)["waypoint_xz"] as Vector2
	var next_wp := get_zone_config(clamped_no)["waypoint_xz"] as Vector2
	var span := prev_wp.distance_to(next_wp)
	var progress := 0.5
	if span > 1.0:
		var seg_dir := (next_wp - prev_wp) / span
		var along := clampf((pos_xz - prev_wp).dot(seg_dir) / span, 0.0, 1.0)
		var by_dist := 1.0 - clampf(pos_xz.distance_to(next_wp) / span, 0.0, 1.0)
		progress = clampf(0.25 + maxf(along, by_dist) * 0.70, 0.25, 0.95)
	return blend_atmosphere(prev_prof, target_prof, progress)


static func blend_atmosphere(a: Dictionary, b: Dictionary, weight: float) -> Dictionary:
	var t := clampf(weight, 0.0, 1.0)
	return {
		"sky_top": (a["sky_top"] as Color).lerp(b["sky_top"] as Color, t),
		"sky_horizon": (a["sky_horizon"] as Color).lerp(b["sky_horizon"] as Color, t),
		"ground_bottom": (a["ground_bottom"] as Color).lerp(b["ground_bottom"] as Color, t),
		"fog_color": (a["fog_color"] as Color).lerp(b["fog_color"] as Color, t),
		"fog_density": lerpf(float(a["fog_density"]), float(b["fog_density"]), t),
		"sun_pitch_deg": lerpf(float(a["sun_pitch_deg"]), float(b["sun_pitch_deg"]), t),
		"sun_yaw_deg": _lerp_angle_deg(float(a["sun_yaw_deg"]), float(b["sun_yaw_deg"]), t),
		"sun_color": (a["sun_color"] as Color).lerp(b["sun_color"] as Color, t),
		"sun_energy": lerpf(float(a["sun_energy"]), float(b["sun_energy"]), t),
		"ambient_energy": lerpf(float(a["ambient_energy"]), float(b["ambient_energy"]), t),
	}


static func smooth_atmosphere(
	current: Dictionary,
	target: Dictionary,
	dt: float,
	rate: float = DEFAULT_ATMO_SMOOTH_RATE
) -> Dictionary:
	if current.is_empty():
		return target.duplicate()
	var step_dt := maxf(dt, 0.0)
	if step_dt <= 0.0:
		return current.duplicate()
	var k := 1.0 - exp(-maxf(rate, 0.01) * step_dt)
	var blended := blend_atmosphere(current, target, k)
	var cur_pitch := float(current["sun_pitch_deg"])
	var max_pitch := MAX_SUN_PITCH_STEP_DEG * step_dt
	blended["sun_pitch_deg"] = move_toward(cur_pitch, float(blended["sun_pitch_deg"]), max_pitch)
	var cur_yaw := float(current["sun_yaw_deg"])
	var delta_yaw := wrapf(float(blended["sun_yaw_deg"]) - cur_yaw, -180.0, 180.0)
	var max_yaw := MAX_SUN_YAW_STEP_DEG * step_dt
	blended["sun_yaw_deg"] = wrapf(cur_yaw + clampf(delta_yaw, -max_yaw, max_yaw), -180.0, 180.0)
	return blended


static func _lerp_angle_deg(from_deg: float, to_deg: float, t: float) -> float:
	var delta := wrapf(to_deg - from_deg, -180.0, 180.0)
	return wrapf(from_deg + delta * t, -180.0, 180.0)


static func _point_segment_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var ab2 := ab.length_squared()
	if ab2 < 1e-6:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / ab2, 0.0, 1.0)
	return p.distance_to(a + ab * t)
