class_name WorldRules
extends RefCounted
## Pure spatial profiles, rocky terrain zones, and time-of-day atmosphere presets per scene/mission.


static func facing_yaw(from_xz: Vector2, to_xz: Vector2) -> float:
	var delta := to_xz - from_xz
	if delta.length_squared() < 1e-6:
		return 0.0
	return atan2(-delta.x, -delta.y)


static func compute_front_arc(front_dir_xz: Vector2, half_span_rad: float = 0.64 * PI) -> Vector2:
	var dir := front_dir_xz.normalized() if front_dir_xz.length_squared() > 1e-6 else Vector2(0.0, 1.0)
	var center_ang := atan2(dir.y, dir.x)
	return Vector2(center_ang - half_span_rad, center_ang + half_span_rad)


static func terrain_zone_rockiness(x: float, z: float) -> float:
	# East red-rock canyon corridor + NW sandstone shelf + outer valley rim
	var canyon_dist := Vector2(x - 98.0, z + 52.0).length()
	var approach_dist := _point_segment_dist(Vector2(x, z), Vector2(62.0, -18.0), Vector2(98.0, -52.0))
	var canyon := 1.0 - smoothstep(10.0, 36.0, minf(canyon_dist * 0.85, approach_dist))

	var nw_mesa := 1.0 - smoothstep(14.0, 34.0, Vector2(x + 48.0, z + 42.0).length())
	var sw_ridge := 1.0 - smoothstep(12.0, 32.0, Vector2(x + 46.0, z - 66.0).length())
	var rim := smoothstep(124.0, 165.0, Vector2(x, z).length())
	return clampf(maxf(maxf(canyon * 0.92, nw_mesa * 0.78), maxf(sw_ridge * 0.72, rim)), 0.0, 1.0)


static func get_scene_profile(mission_no: int, in_menu: bool = false) -> Dictionary:
	if in_menu:
		return {
			"spawn_pos": Vector2(0.0, 6.0),
			"spawn_yaw": 0.0,
			"sky_top": Color(0.24, 0.45, 0.70),
			"sky_horizon": Color(0.86, 0.74, 0.56),
			"ground_bottom": Color(0.60, 0.49, 0.34),
			"fog_color": Color(0.85, 0.75, 0.58),
			"fog_density": 0.0036,
			"sun_pitch_deg": -28.0,
			"sun_yaw_deg": -48.0,
			"sun_color": Color(1.0, 0.92, 0.78),
			"sun_energy": 1.65,
			"ambient_energy": 0.56,
		}
	if mission_no == 2:
		# East Red-Rock Canyon: warm terracotta late-afternoon low sun
		return {
			"spawn_pos": Vector2(58.0, -12.0),
			"spawn_yaw": facing_yaw(Vector2(58.0, -12.0), Vector2(98.0, -52.0)),
			"sky_top": Color(0.22, 0.33, 0.54),
			"sky_horizon": Color(0.92, 0.58, 0.36),
			"ground_bottom": Color(0.56, 0.37, 0.25),
			"fog_color": Color(0.86, 0.58, 0.40),
			"fog_density": 0.0044,
			"sun_pitch_deg": -20.0,
			"sun_yaw_deg": 52.0,
			"sun_color": Color(1.0, 0.76, 0.52),
			"sun_energy": 1.75,
			"ambient_energy": 0.48,
		}
	if mission_no == 3:
		# South High-Desert Seismic Outpost: twilight dusk contrast with station floodlights
		return {
			"spawn_pos": Vector2(18.0, 28.0),
			"spawn_yaw": facing_yaw(Vector2(18.0, 28.0), Vector2(18.0, 92.0)),
			"sky_top": Color(0.08, 0.14, 0.28),
			"sky_horizon": Color(0.52, 0.42, 0.48),
			"ground_bottom": Color(0.26, 0.24, 0.26),
			"fog_color": Color(0.36, 0.33, 0.42),
			"fog_density": 0.0046,
			"sun_pitch_deg": -14.0,
			"sun_yaw_deg": 135.0,
			"sun_color": Color(0.95, 0.68, 0.50),
			"sun_energy": 1.18,
			"ambient_energy": 0.44,
		}
	# Mission 1: Perfection Ranch morning daylight
	return {
		"spawn_pos": Vector2(0.0, 6.0),
		"spawn_yaw": facing_yaw(Vector2(0.0, 6.0), Vector2(0.0, -26.0)),
		"sky_top": Color(0.28, 0.52, 0.76),
		"sky_horizon": Color(0.86, 0.80, 0.67),
		"ground_bottom": Color(0.64, 0.54, 0.38),
		"fog_color": Color(0.86, 0.78, 0.64),
		"fog_density": 0.0034,
		"sun_pitch_deg": -42.0,
		"sun_yaw_deg": -32.0,
		"sun_color": Color(1.0, 0.94, 0.84),
		"sun_energy": 1.35,
		"ambient_energy": 0.54,
	}


static func _point_segment_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var ab2 := ab.length_squared()
	if ab2 < 1e-6:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / ab2, 0.0, 1.0)
	return p.distance_to(a + ab * t)
