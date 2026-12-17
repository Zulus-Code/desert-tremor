class_name WorldRules
extends RefCounted
## Pure spatial zone table, rocky terrain masks, unified sun-arc atmospheres, and bearing math.

const HUB_ZONE_ID := 0
const PLAYABLE_MISSION_COUNT := 6
const TOTAL_ZONE_COUNT := 6
const WORLD_HALF_EXTENT := 2048.0

const ZONE_TOWN_XZ := Vector2(0.0, 0.0)
const ZONE_RANCH_XZ := Vector2(0.0, -480.0)
const ZONE_CANYON_EAST_XZ := Vector2(980.0, -420.0)
const ZONE_SALT_FLATS_XZ := Vector2(120.0, 860.0)
const ZONE_CANYON_XZ := Vector2(-880.0, 640.0)
const ZONE_MINE_XZ := Vector2(-760.0, -760.0)
const ZONE_NESTS_XZ := Vector2(-1240.0, 80.0)

const GARAGE_POS_XZ := Vector2(-12.2, 8.0)
const GARAGE_REPAIR_XZ := Vector2(-5.8, 8.0)
const GARAGE_REPAIR_RADIUS := 4.8
const PSS_HQ_POS_XZ := Vector2(15.2, -6.5)
const EPILOGUE_REPORT_XZ := Vector2(9.0, -2.2)
const EPILOGUE_REPORT_RADIUS := 5.2

const M1_FUNNEL_XZ := ZONE_RANCH_XZ + Vector2(16.0, -60.0)
const M1_VAL_PICKUP_XZ := ZONE_RANCH_XZ + Vector2(-9.6, -7.8)
const M1_VAL_INSPECT_XZ := ZONE_RANCH_XZ + Vector2(-9.0, -9.0)
const M1_PROBE_XZ := M1_FUNNEL_XZ + Vector2(3.8, 3.2)
const M1_HAY_SHED_XZ := ZONE_RANCH_XZ + Vector2(-26.2, -9.8)
const M1_WATER_TANK_XZ := ZONE_RANCH_XZ + Vector2(-6.8, -23.4)
const M1_WATER_TROUGH_XZ := ZONE_RANCH_XZ + Vector2(-9.5, -26.8)
const M2_APPROACH_XZ := ZONE_CANYON_EAST_XZ + Vector2(-40.0, 40.0)
const M3_APPROACH_XZ := ZONE_SALT_FLATS_XZ + Vector2(0.0, -64.0)


## Exact world XZ coordinates of the GeoTec relay beside Red Canyon cave vault.
static func m2_relay_xz() -> Vector2:
	var into := (ZONE_CANYON_EAST_XZ - M2_APPROACH_XZ).normalized()
	var yaw := atan2(-into.x, -into.y)
	var b := Basis(Vector3.UP, yaw)
	var off := b * Vector3(-7.2, 0.0, 8.2)
	return ZONE_CANYON_EAST_XZ + Vector2(off.x, off.z)

const M4_RECON_XZ := ZONE_CANYON_XZ + Vector2(16.5, -6.5)
const M4_BOMB_A_XZ := ZONE_CANYON_XZ + Vector2(0.0, 12.0)
const M4_BOMB_B_XZ := ZONE_CANYON_XZ + Vector2(-4.0, -16.0)
const M4_BLOCKADE_XZ := ZONE_CANYON_XZ + Vector2(0.0, -28.0)
const M4_BREACH_XZ := ZONE_CANYON_XZ + Vector2(0.0, -24.0)
const M4_ESCAPE_XZ := ZONE_CANYON_XZ + Vector2(36.0, 0.0)


## Exact world XZ coordinates of the PSS log terminal beside the southern bunker airlock.
static func m3_terminal_xz() -> Vector2:
	var st_basis := Basis(Vector3.UP, PI)
	var off := st_basis * Vector3(-2.65, 0.0, 5.45)
	return ZONE_SALT_FLATS_XZ + Vector2(off.x, off.z)
const M4_BLOCKADE_ZONE_ID := 40
const M5_ARCHIVE_XZ := ZONE_MINE_XZ + Vector2(-8.2, 26.0)
const M5_ARCHIVE_INSPECT_XZ := M5_ARCHIVE_XZ + Vector2(1.8, 1.4)
const M6_LAB_XZ := ZONE_NESTS_XZ + Vector2(24.5, -10.5)
const M6_LAB_INSPECT_XZ := M6_LAB_XZ + Vector2(-0.8, 3.2)
const INSPECT_DEFAULT_RADIUS := 4.2

const MINE_TUNNEL_A_XZ := Vector2(-540.0, -640.0)
const MINE_TUNNEL_B_XZ := Vector2(-960.0, -640.0)
const MINE_TUNNEL_HALF_WIDTH := 6.5
const TUNNEL_NOISE_MULT := 0.35

const ROAD_KIND_RING := "ring"
const ROAD_KIND_BRANCH := "branch"
const ROAD_KIND_SAND_SHORTCUT := "sand_shortcut"
const ROAD_KIND_ROCK_DETOUR := "rock_detour"
const ROAD_KIND_TUNNEL := "tunnel"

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
	var p := Vector2(x, z)
	var rock := 0.0
	if x >= 850.0 and x <= 1130.0 and z >= -555.0 and z <= -290.0:
		var east_canyon_d := p.distance_to(ZONE_CANYON_EAST_XZ)
		var east_approach_d := _point_segment_dist(p, M2_APPROACH_XZ, ZONE_CANYON_EAST_XZ)
		var east_canyon := 1.0 - smoothstep(14.0, 48.0, minf(east_canyon_d * 0.85, east_approach_d))
		var east_mesa_w := east_mesa_rock_mask(x, z)
		rock = maxf(rock, maxf(east_canyon * 0.92, east_mesa_w))

	if x >= -855.0 and x <= -665.0 and z >= -885.0 and z <= -685.0:
		var mine_zone := 1.0 - smoothstep(22.0, 58.0, p.distance_to(ZONE_MINE_XZ))
		var mine_north_wall := smoothstep(783.0, 815.0, -z) * (1.0 - smoothstep(855.0, 882.0, -z)) * (1.0 - smoothstep(32.0, 72.0, absf(x - ZONE_MINE_XZ.x)))
		rock = maxf(rock, maxf(mine_zone * 0.82, mine_north_wall * 0.92))

	if x >= -1210.0 and x <= -640.0 and z >= 550.0 and z <= 840.0:
		var sw_corridor := _point_segment_dist(p, ZONE_CANYON_XZ + Vector2(12.0, 0.0), M4_BLOCKADE_XZ)
		var sw_basin := p.distance_to(ZONE_CANYON_XZ + Vector2(-6.0, -2.0))
		var sw_ridge := 1.0 - smoothstep(14.0, 44.0, minf(sw_corridor, sw_basin))
		var gorge_wall := sw_canyon_wall_rock_mask(x, z)
		rock = maxf(rock, maxf(sw_ridge * 0.68, gorge_wall))

	if x >= -1365.0 and x <= -1115.0 and z >= -45.0 and z <= 205.0:
		var quarry := 1.0 - smoothstep(18.0, 54.0, p.distance_to(ZONE_NESTS_XZ))
		var quarry_rim := quarry_rim_rock_mask(x, z)
		rock = maxf(rock, maxf(quarry * 0.48, quarry_rim))

	if x >= -1515.0 and x <= -725.0 and z >= -755.0 and z <= 675.0:
		var rd_d := _rock_detour_dist(p)
		if rd_d < 26.0:
			rock = maxf(rock, (1.0 - smoothstep(14.0, 26.0, rd_d)) * 0.92)

	if x >= -995.0 and x <= -505.0 and z >= -705.0 and z <= -575.0:
		var tunnel_corridor := 1.0 - smoothstep(14.0, 42.0, _point_segment_dist(p, MINE_TUNNEL_A_XZ, MINE_TUNNEL_B_XZ))
		rock = maxf(rock, tunnel_corridor * 0.92)

	if absf(x) >= 1260.0 or absf(z) >= 1260.0:
		var r2 := x * x + z * z
		if r2 > 1800.0 * 1800.0:
			rock = maxf(rock, smoothstep(1800.0, 1960.0, sqrt(r2)))

	return clampf(rock, 0.0, 1.0)


static func _rock_detour_dist(p: Vector2) -> float:
	const P0 := ZONE_MINE_XZ + Vector2(0.0, 40.0)
	const P1 := Vector2(-1180.0, -560.0)
	const P2 := Vector2(-1480.0, -180.0)
	const P3 := Vector2(-1480.0, 320.0)
	const P4 := Vector2(-1200.0, 580.0)
	const P5 := ZONE_CANYON_XZ + Vector2(30.0, -60.0)
	const P6 := ZONE_CANYON_XZ + Vector2(34.0, 0.0)
	var d := minf(_point_segment_dist(p, P0, P1), _point_segment_dist(p, P1, P2))
	d = minf(d, minf(_point_segment_dist(p, P2, P3), _point_segment_dist(p, P3, P4)))
	d = minf(d, minf(_point_segment_dist(p, P4, P5), _point_segment_dist(p, P5, P6)))
	return d


static func salt_flats_intensity(x: float, z: float) -> float:
	var d := Vector2(x - ZONE_SALT_FLATS_XZ.x, (z - ZONE_SALT_FLATS_XZ.y) * 1.25).length()
	return 1.0 - smoothstep(160.0, 380.0, d)


## Returns normalized pasture grass/loam intensity [0..1] across Farmer Val's ranch.
static func ranch_pasture_intensity(x: float, z: float) -> float:
	if x < -115.0 or x > 125.0 or z < -625.0 or z > -405.0:
		return 0.0
	var er := Vector2((x - 6.0) / 88.0, (z + 514.0) / 76.0).length()
	return 1.0 - smoothstep(0.55, 1.0, er)


## Returns distance in meters from the S-shaped SW Canyon (M4) gorge floor centerline.
static func sw_canyon_gorge_dist(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var c0 := Vector2(-690.0, 648.0)
	var c1 := Vector2(-780.0, 644.0)
	var c2 := ZONE_CANYON_XZ + Vector2(30.0, 0.0)
	var c3 := ZONE_CANYON_XZ + Vector2(-4.0, 2.0)
	var c4 := ZONE_CANYON_XZ + Vector2(-75.0, 36.0)
	var c5 := ZONE_CANYON_XZ + Vector2(-155.0, 56.0)
	var c6 := ZONE_CANYON_XZ + Vector2(-230.0, 98.0)
	var alcove_tip := ZONE_CANYON_XZ + Vector2(-2.0, -28.0)
	var d := minf(_point_segment_dist(p, c0, c1), _point_segment_dist(p, c1, c2))
	d = minf(d, minf(_point_segment_dist(p, c2, c3), _point_segment_dist(p, c3, c4)))
	d = minf(d, minf(_point_segment_dist(p, c4, c5), _point_segment_dist(p, c5, c6)))
	return minf(d, _point_segment_dist(p, c3, alcove_tip))


## Rock blocker intensity on flanking SW canyon walls (keeps central gorge floor & passes diggable sand).
static func sw_canyon_wall_rock_mask(x: float, z: float) -> float:
	if x < -1210.0 or x > -640.0 or z < 550.0 or z > 840.0:
		return 0.0
	var d := sw_canyon_gorge_dist(x, z)
	var wall_band := smoothstep(21.0, 33.0, d) * (1.0 - smoothstep(48.0, 84.0, d))
	var east_mouth := smoothstep(655.0, 715.0, -x)
	var west_mouth := 1.0 - smoothstep(1090.0, 1145.0, -x)
	var north_pass := (1.0 - smoothstep(26.0, 52.0, absf(x + 870.0))) * smoothstep(-630.0, -604.0, -z)
	return clampf(wall_band * east_mouth * west_mouth * (1.0 - north_pass) * 0.96, 0.0, 1.0)


## Rock intensity along the red sandstone mesa curving behind the M2 cave vault.
static func east_mesa_rock_mask(x: float, z: float) -> float:
	if x < 850.0 or x > 1130.0 or z < -555.0 or z > -290.0:
		return 0.0
	var p := Vector2(x, z)
	var into := (ZONE_CANYON_EAST_XZ - M2_APPROACH_XZ).normalized()
	var perp := Vector2(-into.y, into.x)
	var rel := p - ZONE_CANYON_EAST_XZ
	var u := rel.dot(into)
	var v := absf(rel.dot(perp))
	var back_wall := smoothstep(6.0, 22.0, u) * (1.0 - smoothstep(48.0, 92.0, u)) * (1.0 - smoothstep(32.0, 72.0, v))
	var side_wall := smoothstep(-28.0, 0.0, u) * (1.0 - smoothstep(46.0, 88.0, u)) * smoothstep(18.0, 32.0, v) * (1.0 - smoothstep(48.0, 78.0, v))
	return clampf(maxf(back_wall, side_wall) * 0.96, 0.0, 1.0)


## Rock intensity along the western/northern/southern rim of the M6 quarry pit.
static func quarry_rim_rock_mask(x: float, z: float) -> float:
	if x < -1365.0 or x > -1115.0 or z < -45.0 or z > 205.0:
		return 0.0
	var d := Vector2(x, z).distance_to(ZONE_NESTS_XZ)
	var rim_band := smoothstep(32.0, 48.0, d) * (1.0 - smoothstep(70.0, 98.0, d))
	var ramp_open := smoothstep(-10.0, 22.0, x - ZONE_NESTS_XZ.x) * (1.0 - smoothstep(12.0, 28.0, absf(z - ZONE_NESTS_XZ.y)))
	return clampf(rim_band * (1.0 - ramp_open) * 0.88, 0.0, 1.0)


## Pure deterministic terrain elevation across base dunes and distinct valley biome landforms.
static func terrain_height_at(x: float, z: float) -> float:
	var dune1 := sin(x * 0.055 + z * 0.032) * 1.45
	var dune2 := cos(z * 0.048 - x * 0.025) * 1.1
	var ripple := sin(x * 0.19 - z * 0.14) * 0.18
	var h := dune1 + dune2 + ripple

	# Perfection town hub basin: flat street grid with a soft dune rim beyond the outskirts
	if absf(x) < 110.0 and absf(z) < 110.0:
		var hub_w := 1.0 - smoothstep(84.0, 110.0, sqrt(x * x + z * z))
		h = lerpf(h, 0.0, hub_w)

	# M1 Ranch: leveled steppe pasture around barn, windmill & crater
	var pasture_w := ranch_pasture_intensity(x, z)
	if pasture_w > 0.001:
		var pasture_h := 0.12 * sin(x * 0.035) + 0.10 * cos(z * 0.042)
		h = lerpf(h, pasture_h, pasture_w)

	# M2 Red Mesa & Cave Amphitheater
	if x >= 850.0 and x <= 1130.0 and z >= -555.0 and z <= -290.0:
		var p := Vector2(x, z)
		var into := (ZONE_CANYON_EAST_XZ - M2_APPROACH_XZ).normalized()
		var perp := Vector2(-into.y, into.x)
		var rel := p - ZONE_CANYON_EAST_XZ
		var u := rel.dot(into)
		var v := absf(rel.dot(perp))
		var pocket_w := (1.0 - smoothstep(12.0, 24.0, v)) * smoothstep(-64.0, -28.0, u) * (1.0 - smoothstep(4.0, 16.0, u))
		h = lerpf(h, -0.95 + 0.25 * sin(x * 0.11 + z * 0.09), pocket_w)
		var mesa_w := east_mesa_rock_mask(x, z)
		if mesa_w > 0.001:
			var mesa_top := 19.0 + 2.2 * sin(x * 0.07) * cos(z * 0.06)
			h = maxf(h, lerpf(h, mesa_top, mesa_w))

	# M3 Southern Salt Flats: flat alkali lake pan
	if x >= -280.0 and x <= 520.0 and z >= 520.0 and z <= 1220.0:
		var salt_w := salt_flats_intensity(x, z)
		if salt_w > 0.001:
			var pan_h := -0.35 + 0.03 * sin(x * 0.08) * cos(z * 0.08)
			h = lerpf(h, pan_h, smoothstep(0.12, 0.68, salt_w))

	# M4 Extended SW Canyon Gorge (-2.8m floor + 16.5m stratified canyon rims)
	if x >= -1210.0 and x <= -640.0 and z >= 550.0 and z <= 840.0:
		var dg := sw_canyon_gorge_dist(x, z)
		var mouth_w := smoothstep(648.0, 705.0, -x) * (1.0 - smoothstep(1095.0, 1150.0, -x))
		var floor_w := (1.0 - smoothstep(15.0, 26.0, dg)) * mouth_w
		h = lerpf(h, -2.8 + 0.14 * ripple, floor_w)
		var wall_w := sw_canyon_wall_rock_mask(x, z)
		if wall_w > 0.001:
			var rim_h := 16.5 + 2.4 * sin(x * 0.08 - z * 0.07)
			h = maxf(h, lerpf(h, rim_h, wall_w))

	# M5 GeoTec Mine Plateau, North Cliff Wall, & Mountain Ridge Flanking Quiet Tunnel
	if x >= -1050.0 and x <= -490.0 and z >= -885.0 and z <= -565.0:
		var pm := Vector2(x, z)
		var mine_d := pm.distance_to(ZONE_MINE_XZ)
		var mine_pad_w := 1.0 - smoothstep(26.0, 48.0, mine_d)
		h = lerpf(h, 0.35, mine_pad_w)
		var north_wall := smoothstep(783.0, 815.0, -z) * (1.0 - smoothstep(855.0, 882.0, -z)) * (1.0 - smoothstep(32.0, 72.0, absf(x - ZONE_MINE_XZ.x)))
		h = maxf(h, lerpf(h, 13.5 + 1.4 * sin(x * 0.045), north_wall))
		if z >= -705.0 and z <= -575.0:
			var tun_d := _point_segment_dist(pm, MINE_TUNNEL_A_XZ, MINE_TUNNEL_B_XZ)
			var ridge_ends := smoothstep(-962.0, -918.0, x) * (1.0 - smoothstep(-582.0, -538.0, x))
			var ridge_flanks := smoothstep(9.5, 25.0, tun_d) * (1.0 - smoothstep(36.0, 56.0, tun_d))
			var ridge_w := ridge_ends * ridge_flanks
			if ridge_w > 0.001:
				h = maxf(h, lerpf(h, 12.2 + 1.2 * sin(x * 0.032) * cos(z * 0.045), ridge_w))

	# M6 Terraced Western Quarry Pit + Eastern Entry Ramp
	if x >= -1365.0 and x <= -1115.0 and z >= -45.0 and z <= 205.0:
		var dq := Vector2(x, z).distance_to(ZONE_NESTS_XZ)
		var outer_w := 1.0 - smoothstep(68.0, 108.0, dq)
		if outer_w > 0.001:
			var bowl_depth := -4.8 * (1.0 - smoothstep(26.0, 42.0, dq)) - 2.2 * (smoothstep(26.0, 36.0, dq) * (1.0 - smoothstep(46.0, 64.0, dq)))
			var rim_lift := quarry_rim_rock_mask(x, z) * 5.2
			var ramp_t := clampf((x - (ZONE_NESTS_XZ.x + 10.0)) / 30.0, 0.0, 1.0)
			var ramp_w := (1.0 - smoothstep(10.0, 26.0, absf(z - ZONE_NESTS_XZ.y))) * smoothstep(-6.0, 14.0, x - ZONE_NESTS_XZ.x) * (1.0 - smoothstep(48.0, 74.0, x - ZONE_NESTS_XZ.x))
			var target_q := bowl_depth + rim_lift
			target_q = lerpf(target_q, lerpf(-4.5, 0.0, ramp_t), ramp_w)
			h = lerpf(h, target_q, outer_w)

	# Outer 4 km mesa border wall
	if absf(x) >= 1400.0 or absf(z) >= 1400.0:
		var r2 := x * x + z * z
		var rim_start := WORLD_HALF_EXTENT - 60.0
		if r2 > rim_start * rim_start:
			h += smoothstep(rim_start, WORLD_HALF_EXTENT - 5.0, sqrt(r2)) * 5.5
	return h


static func _biome_tint_color(col: Color, as_linear: bool, tint_scale: float) -> Color:
	var c := col * tint_scale
	return c.srgb_to_linear() if as_linear else c


## Localized bedrock/strata color for rocky outcrops, mesas, canyon cliffs, and dark mine slate.
static func terrain_rock_strata_color(
	x: float,
	z: float,
	rock_light: Color,
	rock_dark: Color,
	as_linear: bool = true,
	tint_scale: float = 1.0
) -> Color:
	var strata := 0.5 + 0.5 * sin(x * 0.14 + cos(z * 0.13) * 1.4)
	var r_lo := rock_light
	var r_hi := rock_dark
	if x >= 840.0 and x <= 1130.0 and z >= -555.0 and z <= -290.0:
		r_lo = _biome_tint_color(Color(0.72, 0.36, 0.21), as_linear, tint_scale)
		r_hi = _biome_tint_color(Color(0.46, 0.20, 0.12), as_linear, tint_scale)
	elif x >= -1365.0 and x <= -490.0 and z >= -875.0 and z <= 205.0:
		r_lo = _biome_tint_color(Color(0.36, 0.34, 0.33), as_linear, tint_scale)
		r_hi = _biome_tint_color(Color(0.20, 0.19, 0.20), as_linear, tint_scale)
	return r_lo.lerp(r_hi, strata * 0.72)


## Returns localized biome tint blending pasture, eastern red rock, SW canyon ochre, mine slate, salt flats, and rock strata.
static func terrain_biome_tint(
	x: float,
	z: float,
	base_sand: Color,
	salt_col: Color,
	rock_patch: Color,
	rock_weight: float,
	as_linear: bool = true,
	tint_scale: float = 1.0
) -> Color:
	var c := base_sand
	var pasture := ranch_pasture_intensity(x, z)
	if pasture > 0.001:
		var loam := _biome_tint_color(Color(0.56, 0.44, 0.27), as_linear, tint_scale)
		var grass := _biome_tint_color(Color(0.49, 0.48, 0.24), as_linear, tint_scale)
		var mud := _biome_tint_color(Color(0.28, 0.21, 0.14), as_linear, tint_scale)
		var tuft_n := 0.5 + 0.5 * sin(x * 0.21 + cos(z * 0.17) * 1.6)
		var wind_dist := Vector2(x - (ZONE_RANCH_XZ.x - 10.8), z - (ZONE_RANCH_XZ.y - 22.5)).length()
		var trough_dist := Vector2(x - M1_WATER_TROUGH_XZ.x, z - M1_WATER_TROUGH_XZ.y).length()
		var damp_mud := 1.0 - smoothstep(2.4, 6.2, trough_dist)
		var well_green := clampf((1.0 - smoothstep(6.0, 32.0, wind_dist)) + (smoothstep(3.2, 5.5, trough_dist) * (1.0 - smoothstep(6.5, 13.0, trough_dist))) * 0.55, 0.0, 1.0)
		var ranch_col := loam.lerp(grass, clampf(tuft_n * 0.55 + well_green * 0.45, 0.0, 1.0))
		if damp_mud > 0.001:
			ranch_col = ranch_col.lerp(mud, damp_mud * 0.82)
		c = c.lerp(ranch_col, pasture * 0.80)

	var salt := salt_flats_intensity(x, z)
	if salt > 0.001:
		c = c.lerp(salt_col, salt * 0.90)

	if x >= 840.0 and x <= 1130.0 and z >= -555.0 and z <= -290.0:
		var p_east := Vector2(x, z)
		var east_w := 1.0 - smoothstep(42.0, 115.0, p_east.distance_to(ZONE_CANYON_EAST_XZ))
		var wash_d := _point_segment_dist(p_east, M2_APPROACH_XZ, ZONE_CANYON_EAST_XZ)
		var wash_w := (1.0 - smoothstep(4.5, 14.0, wash_d)) * (1.0 - smoothstep(32.0, 62.0, p_east.distance_to((M2_APPROACH_XZ + ZONE_CANYON_EAST_XZ) * 0.5)))
		if east_w > 0.001:
			c = c.lerp(_biome_tint_color(Color(0.66, 0.36, 0.21), as_linear, tint_scale), east_w * 0.48)
		if wash_w > 0.001:
			c = c.lerp(_biome_tint_color(Color(0.55, 0.34, 0.20), as_linear, tint_scale), wash_w * 0.56)

	if x >= -1210.0 and x <= -640.0 and z >= 550.0 and z <= 840.0:
		var sw_w := 1.0 - smoothstep(46.0, 120.0, sw_canyon_gorge_dist(x, z))
		if sw_w > 0.001:
			c = c.lerp(_biome_tint_color(Color(0.58, 0.34, 0.20), as_linear, tint_scale), sw_w * 0.45)

	if x >= -1365.0 and x <= -490.0 and z >= -875.0 and z <= 205.0:
		var pm := Vector2(x, z)
		var m5_d := minf(pm.distance_to(ZONE_MINE_XZ), _point_segment_dist(pm, MINE_TUNNEL_A_XZ, MINE_TUNNEL_B_XZ) * 1.35)
		var nw_w := maxf(1.0 - smoothstep(65.0, 155.0, m5_d), 1.0 - smoothstep(60.0, 130.0, pm.distance_to(ZONE_NESTS_XZ)))
		if nw_w > 0.001:
			c = c.lerp(_biome_tint_color(Color(0.32, 0.30, 0.29), as_linear, tint_scale), nw_w * 0.46)

	if rock_weight > 0.001:
		c = c.lerp(rock_patch, rock_weight)
	return c


static func is_in_quiet_tunnel(x: float, z: float) -> bool:
	return _point_segment_dist(Vector2(x, z), MINE_TUNNEL_A_XZ, MINE_TUNNEL_B_XZ) <= MINE_TUNNEL_HALF_WIDTH


static func tunnel_noise_multiplier(x: float, z: float) -> float:
	return TUNNEL_NOISE_MULT if is_in_quiet_tunnel(x, z) else 1.0


static func get_named_zones() -> Array[Dictionary]:
	return [
		{
			"id": "town",
			"title": "Городок / Гараж PSS",
			"short": "Гараж PSS",
			"center": ZONE_TOWN_XZ,
			"radius": 90.0,
			"surface": "dirt",
		},
		{
			"id": "ranch",
			"title": "Ранчо Вэла",
			"short": "Ранчо",
			"center": ZONE_RANCH_XZ,
			"radius": 110.0,
			"surface": "sand",
		},
		{
			"id": "canyon",
			"title": "Каньон",
			"short": "Каньон",
			"center": ZONE_CANYON_XZ,
			"radius": 130.0,
			"surface": "rock",
		},
		{
			"id": "mine",
			"title": "Шахта «ГеоТек»",
			"short": "Шахта",
			"center": ZONE_MINE_XZ,
			"radius": 130.0,
			"surface": "rock",
		},
		{
			"id": "salt_flats",
			"title": "Соляные равнины",
			"short": "Солончак",
			"center": ZONE_SALT_FLATS_XZ,
			"radius": 240.0,
			"surface": "salt",
		},
		{
			"id": "nests",
			"title": "Гнёзда · Западный карьер",
			"short": "Гнёзда",
			"center": ZONE_NESTS_XZ,
			"radius": 140.0,
			"surface": "rock",
		},
	]


static func get_road_network() -> Array[Dictionary]:
	return [
		{
			"id": "valley_ring",
			"kind": ROAD_KIND_RING,
			"label": "Кольцо долины",
			"closed": true,
			"on_track": true,
			"points": [
				Vector2(0.0, 18.0),
				ZONE_RANCH_XZ,
				Vector2(460.0, -480.0),
				M2_APPROACH_XZ,
				Vector2(740.0, 320.0),
				M3_APPROACH_XZ,
				Vector2(-480.0, 660.0),
				ZONE_CANYON_XZ + Vector2(30.0, 0.0),
				Vector2(-940.0, 160.0),
				Vector2(-1035.0, -560.0),
				Vector2(-1005.0, -660.0),
				Vector2(-930.0, -705.0),
				ZONE_MINE_XZ + Vector2(0.0, 50.0),
				Vector2(-570.0, -705.0),
				Vector2(-485.0, -630.0),
				Vector2(-320.0, -280.0),
			],
		},
		{
			"id": "hub_south_spur",
			"kind": ROAD_KIND_BRANCH,
			"label": "Тракт на солончак",
			"closed": false,
			"on_track": true,
			"points": [
				Vector2(0.0, 18.0),
				Vector2(60.0, 420.0),
				M3_APPROACH_XZ,
			],
		},
		{
			"id": "hub_east_spur",
			"kind": ROAD_KIND_BRANCH,
			"label": "Восточный тракт",
			"closed": false,
			"on_track": true,
			"points": [
				Vector2(0.0, 18.0),
				Vector2(460.0, -180.0),
				M2_APPROACH_XZ,
				ZONE_CANYON_EAST_XZ,
			],
		},
		{
			"id": "mine_tunnel_approach",
			"kind": ROAD_KIND_BRANCH,
			"label": "Подход к тоннелю",
			"closed": false,
			"on_track": true,
			"points": [
				Vector2(-320.0, -280.0),
				MINE_TUNNEL_A_XZ,
			],
		},
		{
			"id": "mine_tunnel_exit",
			"kind": ROAD_KIND_BRANCH,
			"label": "Выезд из тоннеля к объезду М4",
			"closed": false,
			"on_track": true,
			"points": [
				MINE_TUNNEL_B_XZ,
				Vector2(-1180.0, -560.0),
			],
		},
		{
			"id": "mine_tunnel_to_mine",
			"kind": ROAD_KIND_BRANCH,
			"label": "Перегон из тоннеля к шахте «ГеоТек»",
			"closed": false,
			"on_track": true,
			"points": [
				MINE_TUNNEL_B_XZ,
				Vector2(-1005.0, -660.0),
				Vector2(-930.0, -705.0),
				ZONE_MINE_XZ + Vector2(0.0, 42.0),
			],
		},
		{
			"id": "mine_tunnel",
			"kind": ROAD_KIND_TUNNEL,
			"label": "Тоннель шахты (тихо)",
			"closed": false,
			"on_track": true,
			"points": [
				MINE_TUNNEL_A_XZ,
				MINE_TUNNEL_B_XZ,
			],
		},
		{
			"id": "rock_detour",
			"kind": ROAD_KIND_ROCK_DETOUR,
			"label": "Каменный объезд (безопасно)",
			"closed": false,
			"on_track": true,
			"points": _rock_detour_points(),
		},
		{
			"id": "sand_shortcut",
			"kind": ROAD_KIND_SAND_SHORTCUT,
			"label": "Песчаный срез мимо гнёзд (коротко)",
			"closed": false,
			"on_track": false,
			"points": [
				Vector2(0.0, 18.0),
				Vector2(-560.0, 60.0),
				ZONE_NESTS_XZ + Vector2(60.0, 0.0),
				Vector2(-1060.0, 360.0),
				ZONE_CANYON_XZ + Vector2(26.0, 0.0),
			],
		},
	]


static func _rock_detour_points() -> Array[Vector2]:
	return [
		ZONE_MINE_XZ + Vector2(0.0, 40.0),
		Vector2(-1180.0, -560.0),
		Vector2(-1480.0, -180.0),
		Vector2(-1480.0, 320.0),
		Vector2(-1200.0, 580.0),
		ZONE_CANYON_XZ + Vector2(30.0, -60.0),
		ZONE_CANYON_XZ + Vector2(34.0, 0.0),
	]


static func _min_polyline_dist(p: Vector2, pts: Array[Vector2]) -> float:
	var best := INF
	for i in range(pts.size() - 1):
		best = minf(best, _point_segment_dist(p, pts[i], pts[i + 1]))
	return best


static func get_m4_rock_shelves() -> Array[Dictionary]:
	# Elevated flat stone shelf OBBs across the SW canyon: safe from worm burrowing.
	return [
		{"center": ZONE_CANYON_XZ + Vector2(11.0, 0.0), "hx": 6.2, "hz": 3.1, "yaw": 0.0},
		{"center": ZONE_CANYON_XZ + Vector2(2.0, 4.0), "hx": 6.2, "hz": 3.1, "yaw": -0.55},
		{"center": ZONE_CANYON_XZ + Vector2(2.0, -10.0), "hx": 6.2, "hz": 3.1, "yaw": 0.45},
		{"center": ZONE_CANYON_XZ + Vector2(-12.0, -2.0), "hx": 6.0, "hz": 3.1, "yaw": 1.45},
	]


## Shared oriented 2D rectangle hit check in XZ plane for rock shelves and quarry cover pads.
static func is_point_in_obox_xz(x: float, z: float, box: Dictionary, pad: float = 0.0) -> bool:
	var c := box["center"] as Vector2
	var hx := float(box["hx"]) + pad
	var hz := float(box["hz"]) + pad
	var yaw := float(box["yaw"])
	var cos_y := cos(yaw)
	var sin_y := sin(yaw)
	var dx := x - c.x
	var dz := z - c.y
	var lx := dx * cos_y - dz * sin_y
	var lz := dx * sin_y + dz * cos_y
	return absf(lx) <= hx and absf(lz) <= hz


static func is_point_on_rock_shelf(x: float, z: float, pad: float = 0.0) -> bool:
	for shelf in get_m4_rock_shelves():
		if is_point_in_obox_xz(x, z, shelf, pad):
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
				"spawn_yaw": facing_yaw(Vector2(0.0, 6.0), ZONE_RANCH_XZ),
				"trigger_center": ZONE_RANCH_XZ,
				"trigger_radius": 26.0,
				"build_radius": 140.0,
				"waypoint_xz": ZONE_RANCH_XZ,
				"checkpoint_xz": ZONE_RANCH_XZ + Vector2(0.0, 32.0),
				"checkpoint_yaw": facing_yaw(ZONE_RANCH_XZ + Vector2(0.0, 32.0), ZONE_RANCH_XZ),
			}
		2:
			return {
				"zone_id": 2,
				"implemented": true,
				"title": "Кладка в пещере",
				"sector": "Красный каньон (восток)",
				"spawn_pos": M2_APPROACH_XZ,
				"spawn_yaw": facing_yaw(M2_APPROACH_XZ, ZONE_CANYON_EAST_XZ),
				"trigger_center": ZONE_CANYON_EAST_XZ + Vector2(-20.0, 20.0),
				"trigger_radius": 36.0,
				"build_radius": 140.0,
				"waypoint_xz": ZONE_CANYON_EAST_XZ,
				"checkpoint_xz": M2_APPROACH_XZ,
				"checkpoint_yaw": facing_yaw(M2_APPROACH_XZ, ZONE_CANYON_EAST_XZ),
			}
		3:
			return {
				"zone_id": 3,
				"implemented": true,
				"title": "Сейсмостанция под угрозой",
				"sector": "Соляные равнины · Станция PSS",
				"spawn_pos": M3_APPROACH_XZ,
				"spawn_yaw": facing_yaw(M3_APPROACH_XZ, ZONE_SALT_FLATS_XZ),
				"trigger_center": ZONE_SALT_FLATS_XZ + Vector2(0.0, -18.0),
				"trigger_radius": 52.0,
				"build_radius": 140.0,
				"waypoint_xz": ZONE_SALT_FLATS_XZ + Vector2(0.0, -4.55),
				"checkpoint_xz": M3_APPROACH_XZ,
				"checkpoint_yaw": facing_yaw(M3_APPROACH_XZ, ZONE_SALT_FLATS_XZ),
			}
		4:
			var m4_spawn := ZONE_CANYON_XZ + Vector2(26.0, 0.0)
			return {
				"zone_id": 4,
				"implemented": true,
				"title": "Каньон",
				"sector": "Юго-западный каньон",
				"spawn_pos": m4_spawn,
				"spawn_yaw": facing_yaw(m4_spawn, ZONE_CANYON_XZ),
				"trigger_center": ZONE_CANYON_XZ + Vector2(4.0, 0.0),
				"trigger_radius": 32.0,
				"build_radius": 140.0,
				"waypoint_xz": ZONE_CANYON_XZ + Vector2(2.0, 0.0),
				"checkpoint_xz": m4_spawn,
				"checkpoint_yaw": facing_yaw(m4_spawn, ZONE_CANYON_XZ),
			}
		5:
			var m5_spawn := ZONE_MINE_XZ + Vector2(2.0, 34.0)
			return {
				"zone_id": 5,
				"implemented": true,
				"title": "Шахта «ГеоТек»",
				"sector": "Северо-западное плато · Шахта",
				"spawn_pos": m5_spawn,
				"spawn_yaw": facing_yaw(m5_spawn, ZONE_MINE_XZ),
				"trigger_center": ZONE_MINE_XZ,
				"trigger_radius": 40.0,
				"build_radius": 150.0,
				"waypoint_xz": ZONE_MINE_XZ,
				"checkpoint_xz": m5_spawn,
				"checkpoint_yaw": facing_yaw(m5_spawn, ZONE_MINE_XZ),
			}
		6:
			var m6_spawn := ZONE_NESTS_XZ + Vector2(38.0, 2.0)
			return {
				"zone_id": 6,
				"implemented": true,
				"title": "Охота на матку",
				"sector": "Западный карьер · Гнёзда",
				"spawn_pos": m6_spawn,
				"spawn_yaw": facing_yaw(m6_spawn, ZONE_NESTS_XZ),
				"trigger_center": ZONE_NESTS_XZ,
				"trigger_radius": 44.0,
				"build_radius": 150.0,
				"waypoint_xz": ZONE_NESTS_XZ,
				"checkpoint_xz": m6_spawn,
				"checkpoint_yaw": facing_yaw(m6_spawn, ZONE_NESTS_XZ),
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
	# Reserve building footprints, approach mouths, tunnel ends, and mission sectors against random boulder scatter.
	return [
		{"pos": Vector2(0.0, 6.0), "radius": 24.0},
		{"pos": GARAGE_POS_XZ, "radius": 18.0},
		{"pos": PSS_HQ_POS_XZ, "radius": 18.0},
		{"pos": Vector2(-12.0, -32.0), "radius": 58.0},
		{"pos": ZONE_RANCH_XZ, "radius": 30.0},
		{"pos": ZONE_RANCH_XZ + Vector2(-19.5, -16.0), "radius": 15.0},
		{"pos": ZONE_RANCH_XZ + Vector2(-10.8, -22.5), "radius": 12.0},
		{"pos": M1_HAY_SHED_XZ, "radius": 10.0},
		{"pos": M1_WATER_TROUGH_XZ, "radius": 10.0},
		{"pos": ZONE_RANCH_XZ + Vector2(-12.0, -40.0), "radius": 22.0},
		{"pos": M1_FUNNEL_XZ, "radius": 18.0},
		{"pos": M2_APPROACH_XZ, "radius": 20.0},
		{"pos": ZONE_CANYON_EAST_XZ, "radius": 42.0},
		{"pos": M3_APPROACH_XZ, "radius": 20.0},
		{"pos": ZONE_SALT_FLATS_XZ, "radius": 36.0},
		{"pos": ZONE_CANYON_XZ + Vector2(26.0, 0.0), "radius": 16.0},
		{"pos": ZONE_CANYON_XZ, "radius": 42.0},
		{"pos": M4_BLOCKADE_XZ, "radius": 18.0},
		{"pos": ZONE_MINE_XZ + Vector2(2.0, 34.0), "radius": 18.0},
		{"pos": ZONE_MINE_XZ, "radius": 42.0},
		{"pos": MINE_TUNNEL_A_XZ, "radius": 24.0},
		{"pos": MINE_TUNNEL_B_XZ, "radius": 24.0},
		{"pos": ZONE_NESTS_XZ + Vector2(38.0, 2.0), "radius": 20.0},
		{"pos": ZONE_NESTS_XZ, "radius": 46.0},
	]


## Perfection town streets: logical centerlines with rendered asphalt width and sidewalk band.
static func get_town_streets() -> Array[Dictionary]:
	return [
		{
			"id": "main",
			"label": "Главная улица",
			"width": 6.4,
			"sidewalk": 1.6,
			"dashed": true,
			"points": [Vector2(0.0, 2.0), Vector2(0.0, -60.0)],
		},
		{
			"id": "cross_south",
			"label": "Западный переулок",
			"width": 5.6,
			"sidewalk": 1.6,
			"dashed": false,
			"points": [Vector2(-45.0, -8.0), Vector2(0.0, -8.0)],
		},
		{
			"id": "cross_mid",
			"label": "Рыночная улица",
			"width": 5.6,
			"sidewalk": 1.6,
			"dashed": true,
			"points": [Vector2(-44.0, -36.0), Vector2(15.0, -36.0)],
		},
		{
			"id": "cross_north",
			"label": "Северная улица",
			"width": 5.6,
			"sidewalk": 1.6,
			"dashed": true,
			"points": [Vector2(-45.0, -60.0), Vector2(11.0, -60.0)],
		},
	]


## Perfection town buildings and water tower. Fronts face local +Z (Godot yaw rotates +Z toward the street).
static func get_town_buildings() -> Array[Dictionary]:
	return [
		{"mesh": "TownHouseB", "pos": Vector2(-27.0, 0.63), "yaw": PI, "kind": "obb", "hx": 5.0, "hz": 4.3, "obs_r": 5.2, "obs_y": 2.4},
		{"mesh": "TownHouseA", "pos": Vector2(-38.5, 0.27), "yaw": PI, "kind": "obb", "hx": 4.0, "hz": 4.0, "obs_r": 4.4, "obs_y": 2.0},
		{"mesh": "TownHouseB", "pos": Vector2(-36.3, -16.63), "yaw": 0.0, "kind": "obb", "hx": 5.0, "hz": 4.3, "obs_r": 5.2, "obs_y": 2.4},
		{"mesh": "TownHouseA", "pos": Vector2(-26.2, -16.27), "yaw": 0.0, "kind": "obb", "hx": 4.0, "hz": 4.0, "obs_r": 4.4, "obs_y": 2.0},
		{"mesh": "TownHouseC", "pos": Vector2(-17.6, -16.46), "yaw": 0.0, "kind": "obb", "hx": 3.5, "hz": 4.1, "obs_r": 4.2, "obs_y": 3.2},
		{"mesh": "TownHouseB", "pos": Vector2(-37.0, -27.37), "yaw": PI, "kind": "obb", "hx": 5.0, "hz": 4.3, "obs_r": 5.2, "obs_y": 2.4},
		{"mesh": "TownHouseA", "pos": Vector2(-26.3, -27.73), "yaw": PI, "kind": "obb", "hx": 4.0, "hz": 4.0, "obs_r": 4.4, "obs_y": 2.0},
		{"mesh": "TownHouseC", "pos": Vector2(-17.5, -27.54), "yaw": PI, "kind": "obb", "hx": 3.5, "hz": 4.1, "obs_r": 4.2, "obs_y": 3.2},
		{"mesh": "TownHouseB", "pos": Vector2(-36.0, -44.63), "yaw": 0.0, "kind": "obb", "hx": 5.0, "hz": 4.3, "obs_r": 5.2, "obs_y": 2.4},
		{"mesh": "TownHouseA", "pos": Vector2(-25.5, -44.27), "yaw": 0.0, "kind": "obb", "hx": 4.0, "hz": 4.0, "obs_r": 4.4, "obs_y": 2.0},
		{"mesh": "TownHouseC", "pos": Vector2(-16.0, -44.46), "yaw": 0.0, "kind": "obb", "hx": 3.5, "hz": 4.1, "obs_r": 4.2, "obs_y": 3.2},
		{"mesh": "TownHouseB", "pos": Vector2(-31.0, -68.63), "yaw": 0.0, "kind": "obb", "hx": 5.0, "hz": 4.3, "obs_r": 5.2, "obs_y": 2.4},
		{"mesh": "TownHouseA", "pos": Vector2(-20.0, -68.27), "yaw": 0.0, "kind": "obb", "hx": 4.0, "hz": 4.0, "obs_r": 4.4, "obs_y": 2.0},
		{"mesh": "TownHouseC", "pos": Vector2(-11.0, -68.46), "yaw": 0.0, "kind": "obb", "hx": 3.5, "hz": 4.1, "obs_r": 4.2, "obs_y": 3.2},
		{"mesh": "TownHouseC", "pos": Vector2(-8.86, -25.2), "yaw": PI * 0.5, "kind": "obb", "hx": 3.5, "hz": 4.1, "obs_r": 4.2, "obs_y": 3.2},
		{"mesh": "TownShop", "pos": Vector2(9.0, -24.5), "yaw": -PI * 0.5, "kind": "obb", "hx": 5.0, "hz": 4.3, "obs_r": 5.2, "obs_y": 2.0},
		{"mesh": "TownOfficeA", "pos": Vector2(9.51, -48.0), "yaw": -PI * 0.5, "kind": "obb", "hx": 6.0, "hz": 4.8, "obs_r": 6.4, "obs_y": 3.6},
		{"mesh": "TownOfficeB", "pos": Vector2(0.0, -69.17), "yaw": 0.0, "kind": "obb", "hx": 6.0, "hz": 4.8, "obs_r": 6.4, "obs_y": 4.8},
		{"mesh": "TownWaterTower", "pos": Vector2(19.5, -47.5), "yaw": 0.0, "kind": "circle", "r": 2.4, "obs_r": 2.5, "obs_y": 5.5},
	]


## Sidewalk street lamps: arm points toward the carriageway along local +Z.
static func get_town_lamps() -> Array[Dictionary]:
	return [
		{"pos": Vector2(4.0, -13.0), "yaw": -PI * 0.5, "collider_r": 0.34},
		{"pos": Vector2(4.0, -31.0), "yaw": -PI * 0.5, "collider_r": 0.34},
		{"pos": Vector2(4.0, -45.0), "yaw": -PI * 0.5, "collider_r": 0.34},
		{"pos": Vector2(4.0, -53.0), "yaw": -PI * 0.5, "collider_r": 0.34},
		{"pos": Vector2(-4.0, -16.5), "yaw": PI * 0.5, "collider_r": 0.34},
		{"pos": Vector2(-4.0, -30.0), "yaw": PI * 0.5, "collider_r": 0.34},
		{"pos": Vector2(-4.0, -43.5), "yaw": PI * 0.5, "collider_r": 0.34},
		{"pos": Vector2(-4.0, -52.5), "yaw": PI * 0.5, "collider_r": 0.34},
		{"pos": Vector2(-33.2, -4.4), "yaw": PI, "collider_r": 0.34},
		{"pos": Vector2(-16.0, -4.4), "yaw": PI, "collider_r": 0.34},
		{"pos": Vector2(-34.0, -39.6), "yaw": 0.0, "collider_r": 0.34},
		{"pos": Vector2(-16.0, -39.6), "yaw": 0.0, "collider_r": 0.34},
		{"pos": Vector2(-24.0, -32.4), "yaw": PI, "collider_r": 0.34},
		{"pos": Vector2(10.0, -32.4), "yaw": PI, "collider_r": 0.34},
		{"pos": Vector2(-25.0, -63.6), "yaw": 0.0, "collider_r": 0.34},
		{"pos": Vector2(8.5, -63.6), "yaw": 0.0, "collider_r": 0.34},
	]


## Town entrance arch spanning the main street just north of the spawn forecourt.
static func get_town_entrance_arch() -> Dictionary:
	return {
		"mesh": "TownEntranceArch",
		"pos": Vector2(0.0, -1.5),
		"yaw": 0.0,
		"pillar_x": 4.0,
		"pillar_r": 0.55,
	}


## Concrete utility pads (water tower yard) laid flush with the town ground.
static func get_town_pads() -> Array[Dictionary]:
	return [
		{"pos": Vector2(19.5, -47.5), "size": Vector2(8.6, 9.0)},
	]


## Static Perfection townsfolk: Earl at his garage, Rhonda by PSS HQ, and townsfolk at shop/water tower.
## Model fronts face local +Z (Godot yaw turns +Z along (sin(yaw), cos(yaw))).
static func get_town_npcs() -> Array[Dictionary]:
	return [
		{"mesh": "TownEarl", "pos": Vector2(-8.5, 2.8), "yaw": 1.8, "collider_r": 0.38},
		{"mesh": "TownRhonda", "pos": Vector2(7.46, -8.2), "yaw": -0.549, "collider_r": 0.38},
		{"mesh": "TownVillagerA", "pos": Vector2(4.05, -22.5), "yaw": PI * 0.5, "collider_r": 0.36},
		{"mesh": "TownVillagerB", "pos": Vector2(17.6, -43.8), "yaw": 2.667, "collider_r": 0.36},
	]


## Street life dressing around Perfection: benches, bins, crates, barrels, bollards, signs, fences and flag lines.
static func get_town_decor() -> Array[Dictionary]:
	return [
		# Benches along the main street sidewalks and at the water tower yard.
		{"mesh": "TownBench", "pos": Vector2(4.1, -18.0), "yaw": -PI * 0.5, "kind": "obb", "hx": 0.95, "hz": 0.4, "collider": "obb"},
		{"mesh": "TownBench", "pos": Vector2(-4.05, -20.0), "yaw": PI * 0.5, "kind": "obb", "hx": 0.95, "hz": 0.4, "collider": "obb"},
		{"mesh": "TownBench", "pos": Vector2(4.1, -41.4), "yaw": -PI * 0.5, "kind": "obb", "hx": 0.95, "hz": 0.4, "collider": "obb"},
		{"mesh": "TownBench", "pos": Vector2(21.8, -43.5), "yaw": PI, "kind": "obb", "hx": 0.95, "hz": 0.4, "collider": "obb"},
		# Trash bins at shop corners, the west sidewalk and Earl's garage.
		{"mesh": "TownBin", "pos": Vector2(4.15, -19.6), "yaw": 0.3, "kind": "circle", "r": 0.34, "collider": "circle"},
		{"mesh": "TownBin", "pos": Vector2(-4.15, -22.2), "yaw": -0.5, "kind": "circle", "r": 0.34, "collider": "circle"},
		{"mesh": "TownBin", "pos": Vector2(4.15, -29.9), "yaw": 0.8, "kind": "circle", "r": 0.34, "collider": "circle"},
		{"mesh": "TownBin", "pos": Vector2(-16.7, 10.2), "yaw": 0.0, "kind": "circle", "r": 0.34, "collider": "circle"},
		# Supply crates in the shop alley, garage corner and water tower yard.
		{"mesh": "TownCrate", "pos": Vector2(14.05, -22.4), "yaw": 0.15, "kind": "circle", "r": 0.48, "collider": "circle"},
		{"mesh": "TownCrate", "pos": Vector2(14.15, -23.7), "yaw": -0.3, "kind": "circle", "r": 0.48, "collider": "circle"},
		{"mesh": "TownCrate", "pos": Vector2(-17.9, 12.0), "yaw": 0.4, "kind": "circle", "r": 0.48, "collider": "circle"},
		{"mesh": "TownCrate", "pos": Vector2(16.3, -50.8), "yaw": -0.2, "kind": "circle", "r": 0.48, "collider": "circle"},
		{"mesh": "TownCrate", "pos": Vector2(22.4, -50.6), "yaw": 0.55, "kind": "circle", "r": 0.48, "collider": "circle"},
		# Oil barrels clustered at the garage, shop alley, office corner and tower pad.
		{"mesh": "TownBarrel", "pos": Vector2(-17.4, 1.8), "yaw": 0.2, "kind": "circle", "r": 0.35, "collider": "circle"},
		{"mesh": "TownBarrel", "pos": Vector2(-16.5, 1.9), "yaw": 1.1, "kind": "circle", "r": 0.35, "collider": "circle"},
		{"mesh": "TownBarrel", "pos": Vector2(14.1, -20.5), "yaw": -0.4, "kind": "circle", "r": 0.35, "collider": "circle"},
		{"mesh": "TownBarrel", "pos": Vector2(23.2, -44.7), "yaw": 0.5, "kind": "circle", "r": 0.35, "collider": "circle"},
		{"mesh": "TownBarrel", "pos": Vector2(15.4, -41.2), "yaw": 0.0, "kind": "circle", "r": 0.35, "collider": "circle"},
		# Parking bollards along main street curbs by the shop and office.
		{"mesh": "TownBollard", "pos": Vector2(3.55, -20.0), "yaw": 0.0, "kind": "circle", "r": 0.18, "collider": "circle"},
		{"mesh": "TownBollard", "pos": Vector2(3.55, -23.4), "yaw": 0.0, "kind": "circle", "r": 0.18, "collider": "circle"},
		{"mesh": "TownBollard", "pos": Vector2(3.55, -26.0), "yaw": 0.0, "kind": "circle", "r": 0.18, "collider": "circle"},
		{"mesh": "TownBollard", "pos": Vector2(3.55, -43.6), "yaw": 0.0, "kind": "circle", "r": 0.18, "collider": "circle"},
		{"mesh": "TownBollard", "pos": Vector2(3.55, -47.0), "yaw": 0.0, "kind": "circle", "r": 0.18, "collider": "circle"},
		{"mesh": "TownBollard", "pos": Vector2(3.55, -50.4), "yaw": 0.0, "kind": "circle", "r": 0.18, "collider": "circle"},
		{"mesh": "TownBollard", "pos": Vector2(-3.55, -24.0), "yaw": 0.0, "kind": "circle", "r": 0.18, "collider": "circle"},
		{"mesh": "TownBollard", "pos": Vector2(-3.55, -28.0), "yaw": 0.0, "kind": "circle", "r": 0.18, "collider": "circle"},
		{"mesh": "TownBollard", "pos": Vector2(-3.55, -46.0), "yaw": 0.0, "kind": "circle", "r": 0.18, "collider": "circle"},
		{"mesh": "TownBollard", "pos": Vector2(-3.55, -51.0), "yaw": 0.0, "kind": "circle", "r": 0.18, "collider": "circle"},
		# Notice boards and an A-frame shop sign.
		{"mesh": "TownNoticeBoard", "pos": Vector2(4.35, -28.6), "yaw": -PI * 0.5, "kind": "obb", "hx": 0.78, "hz": 0.16, "collider": "obb"},
		{"mesh": "TownAFrameSign", "pos": Vector2(4.1, -25.0), "yaw": -PI * 0.5 + 0.2, "kind": "circle", "r": 0.35, "collider": "circle"},
		{"mesh": "TownNoticeBoard", "pos": Vector2(23.1, -48.5), "yaw": -PI * 0.5, "kind": "obb", "hx": 0.78, "hz": 0.16, "collider": "obb"},
		{"mesh": "TownNoticeBoard", "pos": Vector2(10.4, -63.5), "yaw": 0.0, "kind": "obb", "hx": 0.78, "hz": 0.16, "collider": "obb"},
		# Backyard picket fences.
		{"mesh": "TownPicketFence", "pos": Vector2(-27.5, 6.5), "yaw": 0.0, "kind": "obb", "hx": 1.8, "hz": 0.12, "collider": "obb"},
		{"mesh": "TownPicketFence", "pos": Vector2(-38.5, 6.0), "yaw": 0.0, "kind": "obb", "hx": 1.8, "hz": 0.12, "collider": "obb"},
		{"mesh": "TownPicketFence", "pos": Vector2(-37.0, -22.0), "yaw": 0.0, "kind": "obb", "hx": 1.8, "hz": 0.12, "collider": "obb"},
		{"mesh": "TownPicketFence", "pos": Vector2(-18.0, -22.0), "yaw": 0.0, "kind": "obb", "hx": 1.8, "hz": 0.12, "collider": "obb"},
		{"mesh": "TownPicketFence", "pos": Vector2(17.5, -53.5), "yaw": 0.0, "kind": "obb", "hx": 1.8, "hz": 0.12, "collider": "obb"},
		# Clothes/flag lines strung across back alleys (poles collide, rope is overhead).
		{"mesh": "TownFlagLine", "pos": Vector2(-27.0, -22.0), "yaw": 0.0, "kind": "obb", "hx": 2.7, "hz": 0.25, "collider": "none", "pole_x": 2.6, "pole_r": 0.18},
		{"mesh": "TownFlagLine", "pos": Vector2(-27.0, -52.0), "yaw": 0.0, "kind": "obb", "hx": 2.7, "hz": 0.25, "collider": "none", "pole_x": 2.6, "pole_r": 0.18},
	]


## Local lights switched on with the town night glow (dusk/night contracts and late missions).
static func get_town_night_lights() -> Array[Dictionary]:
	return [
		{"pos": Vector2(2.84, -13.0), "color": Color(1.0, 0.78, 0.46), "range": 13.0, "energy": 1.4},
		{"pos": Vector2(-2.84, -30.0), "color": Color(1.0, 0.78, 0.46), "range": 13.0, "energy": 1.4},
		{"pos": Vector2(2.84, -45.0), "color": Color(1.0, 0.78, 0.46), "range": 13.0, "energy": 1.4},
		{"pos": Vector2(-2.84, -52.5), "color": Color(1.0, 0.78, 0.46), "range": 13.0, "energy": 1.4},
		{"pos": Vector2(-33.2, -5.56), "color": Color(1.0, 0.78, 0.46), "range": 12.0, "energy": 1.2},
		{"pos": Vector2(-16.0, -5.56), "color": Color(1.0, 0.78, 0.46), "range": 12.0, "energy": 1.2},
		{"pos": Vector2(-34.0, -38.44), "color": Color(1.0, 0.78, 0.46), "range": 12.0, "energy": 1.2},
		{"pos": Vector2(10.0, -33.56), "color": Color(1.0, 0.78, 0.46), "range": 12.0, "energy": 1.2},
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


static func rings_overlap_xz(a_xz: Vector2, a_r: float, b_xz: Vector2, b_r: float, pad: float = 0.0) -> bool:
	return a_xz.distance_to(b_xz) < (maxf(a_r, 0.0) + maxf(b_r, 0.0) + pad)


static func _point_segment_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var ab2 := ab.length_squared()
	if ab2 < 1e-6:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / ab2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Returns 4m corral fence segments forming Val's northern pasture perimeter without blocking roads or worm spawns.
static func get_ranch_corral_segments(gate_xz: Vector2) -> Array[Dictionary]:
	var segs: Array[Dictionary] = []
	for i in 3:
		segs.append({"pos": gate_xz + Vector2(-20.2 - float(i) * 4.0, 0.0), "yaw": 0.0, "broken": false})
	for i in 14:
		segs.append({"pos": gate_xz + Vector2(-30.2, -2.0 - float(i) * 4.0), "yaw": PI * 0.5, "broken": false})
	for i in 9:
		segs.append({"pos": gate_xz + Vector2(-28.2 + float(i) * 4.0, -56.0), "yaw": 0.0, "broken": i >= 7})
	segs.append({"pos": gate_xz + Vector2(31.0, -54.0), "yaw": 0.0, "broken": true})
	segs.append({"pos": gate_xz + Vector2(35.0, -54.0), "yaw": 0.0, "broken": false})
	# Open cattle pen beside Farmer Val's house (x in [-26..-10], z in [-43..-27], open SE onto WaterTrough)
	for i in 4:
		segs.append({"pos": gate_xz + Vector2(-26.0, -29.0 - float(i) * 4.0), "yaw": PI * 0.5, "broken": false})
	for i in 4:
		segs.append({"pos": gate_xz + Vector2(-24.0 + float(i) * 4.0, -43.0), "yaw": 0.0, "broken": false})
	for i in 2:
		segs.append({"pos": gate_xz + Vector2(-10.0, -41.0 + float(i) * 4.0), "yaw": PI * 0.5, "broken": false})
	for i in 3:
		segs.append({"pos": gate_xz + Vector2(-24.0 + float(i) * 4.0, -27.0), "yaw": 0.0, "broken": false})
	return segs


## Returns static ranch cattle placements inside the open cattle pen in distinct breeds and poses.
static func get_ranch_cattle_layout(gate_xz: Vector2) -> Array[Dictionary]:
	return [
		{"mesh": "Cow_Drink_Hereford", "pos": gate_xz + Vector2(-11.7, -27.9), "yaw": 1.11, "scale": Vector3.ONE, "radius": 1.05},
		{"mesh": "Cow_Alert_Black", "pos": gate_xz + Vector2(-15.5, -29.6), "yaw": 0.72, "scale": Vector3.ONE, "radius": 1.05},
		{"mesh": "Cow_Graze_Holstein", "pos": gate_xz + Vector2(-19.8, -35.4), "yaw": 0.96, "scale": Vector3.ONE, "radius": 1.05},
		{"mesh": "Cow_Rest_Jersey", "pos": gate_xz + Vector2(-14.6, -37.2), "yaw": 0.52, "scale": Vector3.ONE, "radius": 1.10},
		{"mesh": "Cow_Walk_Dun", "pos": gate_xz + Vector2(-21.6, -39.8), "yaw": 1.42, "scale": Vector3.ONE, "radius": 1.05},
	]


## Returns M1 ranch livestock infrastructure props (hay shed, water tank, troughs, hay bales) and collider descriptors.
static func get_ranch_farm_props(gate_xz: Vector2) -> Array[Dictionary]:
	var water_trough_xz := gate_xz + (M1_WATER_TROUGH_XZ - ZONE_RANCH_XZ)
	var water_tank_xz := gate_xz + (M1_WATER_TANK_XZ - ZONE_RANCH_XZ)
	var hay_shed_xz := gate_xz + (M1_HAY_SHED_XZ - ZONE_RANCH_XZ)
	return [
		{"mesh": "HayShed", "pos": hay_shed_xz, "yaw": 0.42, "kind": "obb", "hx": 2.55, "hz": 1.65, "obs_r": 2.8, "obs_h": 2.0},
		{"mesh": "WaterTank", "pos": water_tank_xz, "yaw": -0.45, "kind": "circle", "r": 1.35, "obs_r": 1.5, "obs_h": 2.2},
		{"mesh": "WaterTrough", "pos": water_trough_xz, "yaw": 1.25, "kind": "obb", "hx": 1.72, "hz": 0.64, "obs_r": 1.8, "obs_h": 0.8},
		{"mesh": "FeedTrough", "pos": gate_xz + Vector2(-17.8, -34.0), "yaw": 0.18, "kind": "obb", "hx": 1.60, "hz": 0.52, "obs_r": 1.6, "obs_h": 0.7},
		{"mesh": "FeedTrough", "pos": gate_xz + Vector2(-13.0, -47.5), "yaw": -0.22, "kind": "obb", "hx": 1.60, "hz": 0.52, "obs_r": 1.6, "obs_h": 0.7},
		{"mesh": "HayBale", "pos": gate_xz + Vector2(-21.6, -7.2), "yaw": 0.90, "kind": "circle", "r": 0.95, "obs_r": 1.0, "obs_h": 0.7},
		{"mesh": "HayBale", "pos": gate_xz + Vector2(-13.8, -32.2), "yaw": -0.70, "kind": "circle", "r": 0.95, "obs_r": 1.0, "obs_h": 0.7},
		{"mesh": "HayBale", "pos": gate_xz + Vector2(-8.2, -45.8), "yaw": 1.80, "kind": "circle", "r": 0.95, "obs_r": 1.0, "obs_h": 0.7},
	]


## Returns stratified rock walls, gorge pockets, and natural canyon arches for M4 canyon arena and corridors.
static func get_m4_canyon_structures(center_xz: Vector2, include_corridor: bool = true) -> Array[Dictionary]:
	var out: Array[Dictionary] = [
		{"mesh": "CanyonWallRidge", "pos": center_xz + Vector2(-27.0, -2.0), "yaw": 1.52, "scale": Vector3(1.0, 1.0, 1.0), "kind": "obb", "hx": 10.5, "hz": 4.5, "obs_r": 7.5},
		{"mesh": "CanyonWallLedge", "pos": center_xz + Vector2(-19.5, 17.5), "yaw": 0.78, "scale": Vector3(1.0, 1.0, 1.0), "kind": "obb", "hx": 5.5, "hz": 3.4, "obs_r": 4.8},
		{"mesh": "CanyonWallRidge", "pos": center_xz + Vector2(2.0, 25.0), "yaw": 3.08, "scale": Vector3(1.0, 1.0, 1.0), "kind": "obb", "hx": 10.5, "hz": 4.5, "obs_r": 7.5},
		{"mesh": "CanyonWallLedge", "pos": center_xz + Vector2(-14.5, -24.5), "yaw": 1.38, "scale": Vector3(1.0, 1.0, 1.0), "kind": "obb", "hx": 5.5, "hz": 3.4, "obs_r": 4.6},
		{"mesh": "CanyonWallLedge", "pos": center_xz + Vector2(13.5, -24.5), "yaw": -1.42, "scale": Vector3(1.0, 1.0, 1.0), "kind": "obb", "hx": 5.5, "hz": 3.4, "obs_r": 4.6},
		{"mesh": "CanyonWallRidge", "pos": center_xz + Vector2(-19.5, -34.0), "yaw": 1.50, "scale": Vector3(0.95, 1.0, 0.95), "kind": "obb", "hx": 9.8, "hz": 4.2, "obs_r": 7.0},
		{"mesh": "CanyonWallLedge", "pos": center_xz + Vector2(14.0, -42.0), "yaw": -1.55, "scale": Vector3(0.96, 1.0, 0.96), "kind": "obb", "hx": 5.2, "hz": 3.2, "obs_r": 4.5},
	]
	if include_corridor:
		out.append_array([
			{"mesh": "CanyonNaturalArch", "pos": center_xz + Vector2(82.0, 3.0), "yaw": PI * 0.5, "scale": Vector3(1.08, 1.08, 1.08), "kind": "arch", "pier_offset": 11.0, "pier_r": 2.8},
			{"mesh": "CanyonNaturalArch", "pos": center_xz + Vector2(-72.0, 35.0), "yaw": 1.94, "scale": Vector3(1.12, 1.12, 1.12), "kind": "arch", "pier_offset": 11.4, "pier_r": 3.0},
			{"mesh": "CanyonWallRidge", "pos": center_xz + Vector2(108.0, -16.0), "yaw": 0.05, "scale": Vector3(1.05, 1.05, 1.05), "kind": "obb", "hx": 11.0, "hz": 4.6, "obs_r": 7.8},
			{"mesh": "CanyonWallRidge", "pos": center_xz + Vector2(105.0, 24.0), "yaw": 3.10, "scale": Vector3(1.05, 1.05, 1.05), "kind": "obb", "hx": 11.0, "hz": 4.6, "obs_r": 7.8},
			{"mesh": "CanyonWallRidge", "pos": center_xz + Vector2(56.0, 20.0), "yaw": 3.05, "scale": Vector3(0.92, 0.95, 0.92), "kind": "obb", "hx": 9.6, "hz": 4.2, "obs_r": 6.8},
			{"mesh": "CanyonWallRidge", "pos": center_xz + Vector2(-56.0, 16.0), "yaw": 0.42, "scale": Vector3(1.0, 1.05, 1.0), "kind": "obb", "hx": 10.5, "hz": 4.5, "obs_r": 7.2},
			{"mesh": "CanyonWallRidge", "pos": center_xz + Vector2(-108.0, 68.0), "yaw": -2.75, "scale": Vector3(1.08, 1.10, 1.08), "kind": "obb", "hx": 11.2, "hz": 4.7, "obs_r": 8.0},
			{"mesh": "CanyonWallRidge", "pos": center_xz + Vector2(-148.0, 42.0), "yaw": 0.25, "scale": Vector3(1.05, 1.05, 1.05), "kind": "obb", "hx": 11.0, "hz": 4.6, "obs_r": 7.5},
		])
	return out


## Returns M2 cave flank cliff wings and dry rocky wash scree beds in cave-local space.
static func get_m2_cave_surrounds() -> Dictionary:
	return {
		"wings": [
			{"mesh": "MesaCliffWing", "local_pos": Vector3(-23.5, 0.0, 22.0), "yaw": 1.05, "scale": Vector3(1.04, 1.04, 1.04), "r": 7.6},
			{"mesh": "MesaCliffWing", "local_pos": Vector3(23.5, 0.0, 22.0), "yaw": -1.05, "scale": Vector3(1.04, 1.04, 1.04), "r": 7.6},
		],
		"scree": [
			{"mesh": "CanyonScreeBed", "local_pos": Vector3(-4.8, 0.0, 4.5), "yaw": -0.32, "scale": Vector3(1.0, 1.0, 1.0)},
			{"mesh": "CanyonScreeBed", "local_pos": Vector3(-1.4, 0.0, 16.5), "yaw": -0.14, "scale": Vector3(1.08, 1.0, 1.08)},
			{"mesh": "CanyonScreeBed", "local_pos": Vector3(0.4, 0.0, 29.0), "yaw": 0.08, "scale": Vector3(1.15, 1.0, 1.15)},
		],
	}


## Minimum 2D XZ distance in meters from any road centerline in get_road_network().
static func road_distance_xz(x: float, z: float, include_sand_shortcut: bool = true) -> float:
	var p := Vector2(x, z)
	var best := INF
	for road: Dictionary in get_road_network():
		if not include_sand_shortcut and String(road.get("kind", "")) == ROAD_KIND_SAND_SHORTCUT:
			continue
		var pts := road["points"] as Array
		var typed_pts: Array[Vector2] = []
		for pt_v in pts:
			typed_pts.append(pt_v as Vector2)
		best = minf(best, _min_polyline_dist(p, typed_pts))
		if bool(road.get("closed", false)) and typed_pts.size() >= 2:
			best = minf(best, _point_segment_dist(p, typed_pts[typed_pts.size() - 1], typed_pts[0]))
	return best


static func _billboard_yaw(pos_xz: Vector2, look_at_xz: Vector2) -> float:
	var delta := look_at_xz - pos_xz
	if delta.length_squared() < 1e-6:
		return 0.0
	return atan2(delta.x, delta.y)


## Deterministic roadside billboards along valley_ring and spurs, facing approaching traffic clear of signs and town.
static func get_roadside_billboards() -> Array[Dictionary]:
	return [
		{
			"mesh": "BillboardEarlsShop",
			"pos": Vector2(13.2, -138.0),
			"yaw": _billboard_yaw(Vector2(13.2, -138.0), Vector2(0.0, -116.0)),
			"hx": 1.95,
			"hz": 0.65,
		},
		{
			"mesh": "BillboardPssSafety",
			"pos": Vector2(-13.4, -335.0),
			"yaw": _billboard_yaw(Vector2(-13.4, -335.0), Vector2(0.0, -313.0)),
			"hx": 2.05,
			"hz": 0.65,
		},
		{
			"mesh": "BillboardPssSafety",
			"pos": Vector2(41.5, 194.0),
			"yaw": _billboard_yaw(Vector2(41.5, 194.0), Vector2(24.0, 174.0)),
			"hx": 2.05,
			"hz": 0.65,
		},
		{
			"mesh": "BillboardEarlsShop",
			"pos": Vector2(171.1, -40.4),
			"yaw": _billboard_yaw(Vector2(171.1, -40.4), Vector2(145.4, -44.6)),
			"hx": 1.95,
			"hz": 0.65,
		},
		{
			"mesh": "BillboardGeoTecOld",
			"pos": Vector2(752.1, -317.1),
			"yaw": _billboard_yaw(Vector2(752.1, -317.1), Vector2(737.3, -295.5)),
			"hx": 2.05,
			"hz": 0.65,
		},
		{
			"mesh": "BillboardGeoTecOld",
			"pos": Vector2(-490.3, -531.9),
			"yaw": _billboard_yaw(Vector2(-490.3, -531.9), Vector2(-466.9, -520.5)),
			"hx": 2.05,
			"hz": 0.65,
		},
		{
			"mesh": "BillboardPssSafety",
			"pos": Vector2(-255.1, 725.5),
			"yaw": _billboard_yaw(Vector2(-255.1, 725.5), Vector2(-230.6, 716.6)),
			"hx": 2.05,
			"hz": 0.65,
		},
		{
			"mesh": "BillboardEarlsShop",
			"pos": Vector2(-882.8, 387.8),
			"yaw": _billboard_yaw(Vector2(-882.8, 387.8), Vector2(-892.8, 412.0)),
			"hx": 1.95,
			"hz": 0.65,
		},
	]


## Returns curated zonal props: dry washes, bones, wrecks, broken poles, and trail markers.
static func get_zonal_desert_decor() -> Array[Dictionary]:
	return [
		{"mesh": "DesertDryWash", "pos": Vector2(145.0, -210.0), "yaw": 0.52, "scale": 1.15, "kind": "none", "r": 0.0, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertDryWash", "pos": Vector2(-210.0, 145.0), "yaw": -0.78, "scale": 1.25, "kind": "none", "r": 0.0, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertDryWash", "pos": Vector2(620.0, -145.0), "yaw": 1.10, "scale": 1.20, "kind": "none", "r": 0.0, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertDryWash", "pos": Vector2(-640.0, 480.0), "yaw": -0.35, "scale": 1.30, "kind": "none", "r": 0.0, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertDryWash", "pos": Vector2(490.0, 290.0), "yaw": 0.85, "scale": 1.10, "kind": "none", "r": 0.0, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertSkullBones", "pos": Vector2(-75.0, 585.0), "yaw": 0.45, "scale": 1.15, "kind": "none", "r": 0.0, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertSkullBones", "pos": Vector2(315.0, 795.0), "yaw": -1.20, "scale": 1.25, "kind": "none", "r": 0.0, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertSkullBones", "pos": Vector2(-165.0, -490.0), "yaw": 2.10, "scale": 1.10, "kind": "none", "r": 0.0, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertSkullBones", "pos": Vector2(660.0, -110.0), "yaw": -0.60, "scale": 1.20, "kind": "none", "r": 0.0, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertSkullBones", "pos": Vector2(-1060.0, 490.0), "yaw": 1.55, "scale": 1.15, "kind": "none", "r": 0.0, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertSkullBones", "pos": Vector2(-540.0, -140.0), "yaw": -2.40, "scale": 1.10, "kind": "none", "r": 0.0, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertAbandonedWreck", "pos": Vector2(248.0, 712.0), "yaw": 0.72, "scale": 1.05, "kind": "obb", "r": 2.2, "hx": 1.05, "hz": 1.90},
		{"mesh": "DesertAbandonedWreck", "pos": Vector2(685.0, -355.0), "yaw": -1.85, "scale": 1.00, "kind": "obb", "r": 2.1, "hx": 1.00, "hz": 1.85},
		{"mesh": "DesertAbandonedWreck", "pos": Vector2(-685.0, 225.0), "yaw": 2.45, "scale": 1.08, "kind": "obb", "r": 2.2, "hx": 1.08, "hz": 1.95},
		{"mesh": "DesertBrokenPole", "pos": Vector2(96.0, 560.0), "yaw": 0.60, "scale": 1.00, "kind": "circle", "r": 0.48, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertBrokenPole", "pos": Vector2(-495.0, -515.0), "yaw": -1.15, "scale": 1.00, "kind": "circle", "r": 0.48, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertBrokenPole", "pos": Vector2(-935.0, 295.0), "yaw": 2.15, "scale": 1.00, "kind": "circle", "r": 0.48, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertBrokenPole", "pos": Vector2(515.0, -235.0), "yaw": -0.45, "scale": 1.00, "kind": "circle", "r": 0.48, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertRoadMarker", "pos": Vector2(10.5, -104.0), "yaw": _billboard_yaw(Vector2(10.5, -104.0), Vector2(0.0, -82.0)), "scale": 1.0, "kind": "circle", "r": 0.36, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertRoadMarker", "pos": Vector2(28.5, 112.0), "yaw": _billboard_yaw(Vector2(28.5, 112.0), Vector2(10.0, 82.0)), "scale": 1.0, "kind": "circle", "r": 0.36, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertRoadMarker", "pos": Vector2(108.0, -44.0), "yaw": _billboard_yaw(Vector2(108.0, -44.0), Vector2(88.0, -18.0)), "scale": 1.0, "kind": "circle", "r": 0.36, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertRoadMarker", "pos": Vector2(-128.0, 42.0), "yaw": _billboard_yaw(Vector2(-128.0, 42.0), Vector2(-105.0, 24.0)), "scale": 1.0, "kind": "circle", "r": 0.36, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertRoadMarker", "pos": Vector2(-1155.0, -545.0), "yaw": _billboard_yaw(Vector2(-1155.0, -545.0), Vector2(-1175.0, -560.0)), "scale": 1.0, "kind": "circle", "r": 0.36, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertRoadMarker", "pos": Vector2(80.0, 420.0), "yaw": _billboard_yaw(Vector2(80.0, 420.0), Vector2(60.0, 420.0)), "scale": 1.0, "kind": "circle", "r": 0.36, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertRoadMarker", "pos": Vector2(882.0, -342.0), "yaw": _billboard_yaw(Vector2(882.0, -342.0), Vector2(895.0, -365.0)), "scale": 1.0, "kind": "circle", "r": 0.36, "hx": 0.0, "hz": 0.0},
		{"mesh": "DesertRoadMarker", "pos": Vector2(-770.0, 620.0), "yaw": _billboard_yaw(Vector2(-770.0, 620.0), Vector2(-750.0, 646.0)), "scale": 1.0, "kind": "circle", "r": 0.36, "hx": 0.0, "hz": 0.0},
	]


## Enforces strict biome exclusion for cacti: salt flats, roads, town, ranch, rocky cliffs, and tunnel.
static func is_cactus_excluded(x: float, z: float, clear_spots: Array[Dictionary] = []) -> bool:
	var p := Vector2(x, z)
	if is_in_quiet_tunnel(x, z) or p.length() < 92.0:
		return true
	if p.distance_to(ZONE_SALT_FLATS_XZ) < 285.0 or salt_flats_intensity(x, z) >= 0.02:
		return true
	if p.distance_to(ZONE_RANCH_XZ) < 88.0 or ranch_pasture_intensity(x, z) >= 0.05:
		return true
	if road_distance_xz(x, z, true) < 9.2 or terrain_zone_rockiness(x, z) >= 0.55:
		return true
	if absf(x) > WORLD_HALF_EXTENT - 75.0 or absf(z) > WORLD_HALF_EXTENT - 75.0:
		return true
	for spot: Dictionary in clear_spots:
		var sp := spot["pos"] as Vector2
		if p.distance_to(sp) < float(spot["radius"]) + 2.5:
			return true
	return false


## Deterministic cactus cluster seeds around Perfection outskirts and desert roadside corridors.
static func get_cactus_cluster_seeds() -> Array[Dictionary]:
	return [
		{"pos": Vector2(84.0, -125.0), "radius": 18.0, "count": 6, "tall_bias": 0.55},
		{"pos": Vector2(135.0, -195.0), "radius": 20.0, "count": 6, "tall_bias": 0.50},
		{"pos": Vector2(135.0, 65.0), "radius": 18.0, "count": 5, "tall_bias": 0.48},
		{"pos": Vector2(165.0, 165.0), "radius": 22.0, "count": 6, "tall_bias": 0.52},
		{"pos": Vector2(-88.0, 118.0), "radius": 18.0, "count": 5, "tall_bias": 0.52},
		{"pos": Vector2(-155.0, 155.0), "radius": 22.0, "count": 6, "tall_bias": 0.50},
		{"pos": Vector2(-145.0, -35.0), "radius": 18.0, "count": 6, "tall_bias": 0.55},
		{"pos": Vector2(-68.0, -175.0), "radius": 18.0, "count": 5, "tall_bias": 0.50},
		{"pos": Vector2(32.0, -260.0), "radius": 15.0, "count": 5, "tall_bias": 0.60},
		{"pos": Vector2(-28.0, -375.0), "radius": 14.0, "count": 4, "tall_bias": 0.55},
		{"pos": Vector2(92.0, 290.0), "radius": 16.0, "count": 5, "tall_bias": 0.58},
		{"pos": Vector2(-42.0, 215.0), "radius": 16.0, "count": 5, "tall_bias": 0.54},
		{"pos": Vector2(285.0, -82.0), "radius": 16.0, "count": 5, "tall_bias": 0.56},
		{"pos": Vector2(540.0, -245.0), "radius": 16.0, "count": 5, "tall_bias": 0.58},
		{"pos": Vector2(-215.0, -195.0), "radius": 16.0, "count": 5, "tall_bias": 0.52},
		{"pos": Vector2(-520.0, -445.0), "radius": 16.0, "count": 5, "tall_bias": 0.55},
		{"pos": Vector2(-560.0, 595.0), "radius": 16.0, "count": 5, "tall_bias": 0.52},
		{"pos": Vector2(-845.0, 290.0), "radius": 16.0, "count": 5, "tall_bias": 0.55},
	]


## Normalized [0..1] ambient layer gains driven by biome position, driving speed, surface, and time of day.
static func compute_desert_ambience(
	pos_xz: Vector2,
	speed_mps: float,
	on_track: bool,
	on_rock: bool,
	in_tunnel: bool,
	night_factor: float = 0.0
) -> Dictionary:
	var speed_abs := absf(speed_mps)
	var speed_t := clampf(speed_abs / 30.0, 0.0, 1.0)
	var nf := clampf(night_factor, 0.0, 1.0)

	var hub_prox := 1.0 - smoothstep(28.0, 118.0, pos_xz.distance_to(ZONE_TOWN_XZ))
	var ranch_prox := 1.0 - smoothstep(26.0, 96.0, pos_xz.distance_to(ZONE_RANCH_XZ))
	var mine_prox := 1.0 - smoothstep(22.0, 82.0, pos_xz.distance_to(ZONE_MINE_XZ))
	var salt_w := salt_flats_intensity(pos_xz.x, pos_xz.y)
	var rock_w := terrain_zone_rockiness(pos_xz.x, pos_xz.y)

	var wind_gain := (0.24 + 0.18 * salt_w + 0.10 * rock_w + 0.36 * speed_t) * (1.0 - 0.22 * hub_prox)
	if in_tunnel:
		wind_gain *= 0.45

	var move_t := smoothstep(1.0, 28.0, speed_abs)
	var surface_mult := 1.0
	if in_tunnel:
		surface_mult = 0.38
	elif on_rock:
		surface_mult = 0.84
	elif salt_w >= 0.45:
		surface_mult = 0.60
	elif on_track:
		surface_mult = 0.68
	var sand_gain := move_t * surface_mult

	var cicada_gain := 0.0
	if not in_tunnel:
		var quiet_t := 1.0 - 0.72 * smoothstep(8.0, 26.0, speed_abs)
		var scrub_w := clampf((1.0 - 0.90 * salt_w) * (1.0 - 0.35 * rock_w) + 0.20 * ranch_prox, 0.0, 1.0)
		var tod_mult := lerpf(1.0, 0.58, nf)
		cicada_gain = 0.42 * quiet_t * scrub_w * tod_mult

	var hub_gain := clampf(maxf(hub_prox * 0.70, maxf(ranch_prox * 0.48, mine_prox * 0.44)), 0.0, 0.70)
	return {
		"wind_gain": clampf(wind_gain, 0.0, 1.0),
		"sand_gain": clampf(sand_gain, 0.0, 1.0),
		"cicada_gain": clampf(cicada_gain, 0.0, 1.0),
		"hub_gain": hub_gain,
	}
