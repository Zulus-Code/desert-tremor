extends SceneTree

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)


func _init() -> void:
	_test_facing_yaw_math()
	_test_mission_profiles_distinct()
	_test_rocky_zones_and_wave_arc()
	_test_named_zones_and_roads()
	_test_zone_table_and_sun_arc()
	_test_atmosphere_smoothing_and_bearing()
	_test_zonal_terrain_and_biomes()
	_test_living_ranch_layout()
	_test_canyon_and_cave_structures()
	if _fails == 0:
		print("ALL WORLD RULE TESTS PASSED")
	quit(1 if _fails > 0 else 0)


func _test_facing_yaw_math() -> void:
	var yaw_north := WorldRules.facing_yaw(Vector2(0.0, 6.0), Vector2(0.0, -26.0))
	var fwd_north := Vector3(-sin(yaw_north), 0.0, -cos(yaw_north))
	_check(absf(fwd_north.z + 1.0) < 0.001, "yaw facing North produces -Z forward")

	var yaw_south := WorldRules.facing_yaw(Vector2(18.0, 28.0), Vector2(18.0, 92.0))
	var fwd_south := Vector3(-sin(yaw_south), 0.0, -cos(yaw_south))
	_check(absf(fwd_south.z - 1.0) < 0.001, "yaw facing South produces +Z forward")

	var yaw_ne := WorldRules.facing_yaw(Vector2(58.0, -12.0), Vector2(98.0, -52.0))
	var fwd_ne := Vector3(-sin(yaw_ne), 0.0, -cos(yaw_ne))
	_check(fwd_ne.x > 0.65 and fwd_ne.z < -0.65, "M2 spawn yaw faces Northeast canyon toward cave")


func _test_mission_profiles_distinct() -> void:
	var p1 := WorldRules.get_scene_profile(1, false)
	var p2 := WorldRules.get_scene_profile(2, false)
	var p3 := WorldRules.get_scene_profile(3, false)
	var pm := WorldRules.get_scene_profile(1, true)

	_check((p1["spawn_pos"] as Vector2).distance_to(p2["spawn_pos"] as Vector2) > 40.0, "M1 and M2 start in distinct valley areas")
	_check((p1["spawn_pos"] as Vector2).distance_to(p3["spawn_pos"] as Vector2) > 25.0, "M1 and M3 start in distinct areas")
	_check((p2["spawn_pos"] as Vector2).distance_to(p3["spawn_pos"] as Vector2) > 40.0, "M2 and M3 start in distinct areas")

	_check((p1["sky_top"] as Color) != (p2["sky_top"] as Color), "M1 morning vs M2 sunset skies differ")
	_check((p2["sky_top"] as Color) != (p3["sky_top"] as Color), "M2 sunset vs M3 dusk skies differ")
	_check(float(p3["sun_energy"]) < float(p1["sun_energy"]), "M3 dusk has lower sun energy than M1 daylight")
	_check(not pm.is_empty(), "menu profile returns valid settings")


func _test_rocky_zones_and_wave_arc() -> void:
	_check(WorldRules.terrain_zone_rockiness(WorldRules.ZONE_CANYON_EAST_XZ.x, WorldRules.ZONE_CANYON_EAST_XZ.y) > 0.75, "canyon cave area is rocky ground")
	_check(WorldRules.terrain_zone_rockiness(WorldRules.ZONE_RANCH_XZ.x, WorldRules.ZONE_RANCH_XZ.y) < 0.15, "ranch gate area is open sandy flat")
	_check(WorldRules.terrain_zone_rockiness(WorldRules.ZONE_SALT_FLATS_XZ.x, WorldRules.ZONE_SALT_FLATS_XZ.y) < 0.15, "salt flats station area is open flat")
	_check(WorldRules.salt_flats_intensity(WorldRules.ZONE_SALT_FLATS_XZ.x, WorldRules.ZONE_SALT_FLATS_XZ.y) > 0.9, "salt flats mask peaks at salt flats zone")
	_check(WorldRules.terrain_zone_rockiness(1900.0, 0.0) > 0.5, "outer 4km mesa rim is rocky")
	_check(WorldRules.terrain_zone_rockiness(400.0, 400.0) < 0.15, "open valley desert stays sandy beyond 165m")

	var north_arc := WorldRules.compute_front_arc(Vector2(0.0, -1.0))
	var mid := (north_arc.x + north_arc.y) * 0.5
	_check(sin(mid) < -0.95, "front arc for North-facing station centers at -Z")


func _test_named_zones_and_roads() -> void:
	var named := WorldRules.get_named_zones()
	_check(named.size() == 6, "world defines all 6 named zones (town, ranch, canyon, mine, salt_flats, nests)")
	var ids := {}
	for z in named:
		var zid := String(z["id"])
		ids[zid] = z["center"] as Vector2
		var c := z["center"] as Vector2
		_check(absf(c.x) < WorldRules.WORLD_HALF_EXTENT and absf(c.y) < WorldRules.WORLD_HALF_EXTENT, "zone %s inside 4096 bounds" % zid)
	for req_id: String in ["town", "ranch", "canyon", "mine", "salt_flats", "nests"]:
		_check(ids.has(req_id), "named zones includes %s" % req_id)
	_check((ids["ranch"] as Vector2).distance_to(ids["canyon"] as Vector2) > 500.0, "zones span km-scale valley")
	_check((ids["mine"] as Vector2).distance_to(ids["salt_flats"] as Vector2) > 1000.0, "mine and salt flats span valley")

	var roads := WorldRules.get_road_network()
	var kinds := {}
	var shortcut_len := 0.0
	var detour_len := 0.0
	for r in roads:
		var k := String(r["kind"])
		kinds[k] = r
		var pts: Array = r["points"]
		var seg_sum := 0.0
		for i in range(pts.size() - 1):
			seg_sum += (pts[i] as Vector2).distance_to(pts[i + 1] as Vector2)
		if k == WorldRules.ROAD_KIND_SAND_SHORTCUT:
			shortcut_len = seg_sum
		elif k == WorldRules.ROAD_KIND_ROCK_DETOUR:
			detour_len = seg_sum
	_check(kinds.has(WorldRules.ROAD_KIND_RING) and bool((kinds[WorldRules.ROAD_KIND_RING] as Dictionary)["closed"]), "road network has closed valley ring")
	_check(kinds.has(WorldRules.ROAD_KIND_BRANCH), "road network has zone branches")
	_check(kinds.has(WorldRules.ROAD_KIND_SAND_SHORTCUT) and not bool((kinds[WorldRules.ROAD_KIND_SAND_SHORTCUT] as Dictionary)["on_track"]), "sand shortcut stays off-track sand")
	_check(kinds.has(WorldRules.ROAD_KIND_ROCK_DETOUR) and bool((kinds[WorldRules.ROAD_KIND_ROCK_DETOUR] as Dictionary)["on_track"]), "rock detour is drivable track")
	_check(kinds.has(WorldRules.ROAD_KIND_TUNNEL) and bool((kinds[WorldRules.ROAD_KIND_TUNNEL] as Dictionary)["on_track"]), "mine tunnel is drivable track")
	_check(shortcut_len > 0.0 and detour_len > shortcut_len, "sand shortcut is shorter than rock detour")

	# Mechanical properties of the 3 route archetypes:
	_check(not WorldRules.is_rock_blocked_for_worm(-560.0, 60.0), "sand shortcut crosses diggable sand")
	_check(WorldRules.is_rock_blocked_for_worm(-1480.0, -180.0) and WorldRules.is_buggy_on_rock(-1480.0, -180.0), "rock detour protects buggy from worm burrowing")
	var tun_mid := (WorldRules.MINE_TUNNEL_A_XZ + WorldRules.MINE_TUNNEL_B_XZ) * 0.5
	_check(WorldRules.is_in_quiet_tunnel(tun_mid.x, tun_mid.y) and WorldRules.tunnel_noise_multiplier(tun_mid.x, tun_mid.y) < 0.5, "mine tunnel reduces vehicle noise")
	_check(not WorldRules.is_in_quiet_tunnel(0.0, 0.0) and is_equal_approx(WorldRules.tunnel_noise_multiplier(0.0, 0.0), 1.0), "outside tunnel noise multiplier is 1.0")


func _test_zone_table_and_sun_arc() -> void:
	var zones := WorldRules.get_all_zones()
	_check(zones.size() == WorldRules.TOTAL_ZONE_COUNT, "world defines all 6 campaign zones")
	_check(bool(zones[0]["implemented"]) and bool(zones[3]["implemented"]) and bool(zones[4]["implemented"]) and bool(zones[5]["implemented"]), "all 6 valley zones are implemented")
	_check(WorldRules.is_point_on_rock_shelf(WorldRules.ZONE_CANYON_XZ.x + 2.0, WorldRules.ZONE_CANYON_XZ.y + 4.0) and WorldRules.is_rock_blocked_for_worm(WorldRules.ZONE_CANYON_XZ.x + 2.0, WorldRules.ZONE_CANYON_XZ.y + 4.0), "M4 rock shelf blocks worm burrowing")
	_check(not WorldRules.is_rock_blocked_for_worm(WorldRules.M4_BOMB_A_XZ.x, WorldRules.M4_BOMB_A_XZ.y), "M4 bomb pocket stays burrowed sand")

	# Single sun arc progresses monotonically Westward without huge azimuth jumps.
	var p1 := WorldRules.get_scene_profile(1, false)
	var p2 := WorldRules.get_scene_profile(2, false)
	var p3 := WorldRules.get_scene_profile(3, false)
	var y1 := float(p1["sun_yaw_deg"])
	var y2 := float(p2["sun_yaw_deg"])
	var y3 := float(p3["sun_yaw_deg"])
	_check(y1 > y2 and y2 > y3, "single sun azimuth moves monotonically across the day")
	_check(absf(y2 - y1) < 60.0 and absf(y3 - y2) < 60.0, "sun azimuth delta between consecutive zones stays physical")
	_check(float(p1["sun_pitch_deg"]) < float(p2["sun_pitch_deg"]) and float(p2["sun_pitch_deg"]) < float(p3["sun_pitch_deg"]), "sun elevation lowers from morning to dusk")

	_check(WorldRules.is_in_zone_trigger(1, WorldRules.ZONE_RANCH_XZ + Vector2(0.0, 2.0)), "ranch gate triggers zone 1")
	_check(not WorldRules.is_in_zone_trigger(1, Vector2(0.0, 6.0)), "PSS garage start is outside zone 1 combat trigger")
	_check(WorldRules.is_in_zone_trigger(2, WorldRules.M2_APPROACH_XZ), "canyon approach triggers zone 2")
	_check(WorldRules.is_in_zone_trigger(3, WorldRules.M3_APPROACH_XZ), "station approach triggers zone 3")
	_check(WorldRules.is_in_garage_pad(WorldRules.GARAGE_REPAIR_XZ), "garage repair pad detects parked buggy")
	_check(WorldRules.PSS_HQ_POS_XZ.distance_to(WorldRules.GARAGE_POS_XZ) > 20.0, "PSS HQ and Earl's Garage sit as separate hub buildings")
	_check(WorldRules.PSS_HQ_POS_XZ.distance_to(WorldRules.GARAGE_REPAIR_XZ) > 16.0, "PSS HQ stays clear of garage repair pad")
	var has_hq_clear := false
	for spot: Dictionary in WorldRules.get_zone_clear_spots():
		if (spot["pos"] as Vector2).is_equal_approx(WorldRules.PSS_HQ_POS_XZ):
			has_hq_clear = true
	_check(has_hq_clear, "PSS HQ compound footprint is reserved in clear spots")


func _test_atmosphere_smoothing_and_bearing() -> void:
	var m1 := WorldRules.get_scene_profile(1, false)
	var m2 := WorldRules.get_scene_profile(2, false)
	var step := WorldRules.smooth_atmosphere(m1, m2, 0.25)
	_check(absf(float(step["sun_yaw_deg"]) - float(m1["sun_yaw_deg"])) <= WorldRules.MAX_SUN_YAW_STEP_DEG * 0.25 + 0.01, "sun yaw smoothing enforces rate cap")
	_check(absf(float(step["sun_pitch_deg"]) - float(m1["sun_pitch_deg"])) <= WorldRules.MAX_SUN_PITCH_STEP_DEG * 0.25 + 0.01, "sun pitch smoothing enforces rate cap")
	_check((step["sky_top"] as Color) != (m1["sky_top"] as Color) and (step["sky_top"] as Color) != (m2["sky_top"] as Color), "sky smoothly interpolates toward target")

	var transit_mid := WorldRules.compute_target_atmosphere(2, Vector2(50.0, -39.0), true, false)
	_check(float(transit_mid["sun_pitch_deg"]) < float(m2["sun_pitch_deg"]) and float(transit_mid["sun_pitch_deg"]) > float(m1["sun_pitch_deg"]), "transit atmosphere blends along route")

	var ahead := WorldRules.bearing_and_distance(Vector2.ZERO, Vector2(0.0, -1.0), Vector2(0.0, -40.0))
	_check(is_equal_approx(float(ahead["angle_deg"]), 0.0) and is_equal_approx(float(ahead["distance"]), 40.0), "bearing straight ahead is 0 deg")
	var east := WorldRules.bearing_and_distance(Vector2.ZERO, Vector2(0.0, -1.0), Vector2(25.0, 0.0))
	_check(is_equal_approx(float(east["angle_deg"]), 90.0), "bearing right is +90 deg")

	_check(WorldRules.rings_overlap_xz(Vector2.ZERO, 6.0, Vector2(10.0, 0.0), 4.5), "rings_overlap_xz detects overlapping circles")
	_check(not WorldRules.rings_overlap_xz(WorldRules.ZONE_RANCH_XZ, 8.0, WorldRules.M1_VAL_INSPECT_XZ, 4.4), "M1 Val inspect ring stays clear of ranch report ring")
	_check(not WorldRules.rings_overlap_xz(WorldRules.M4_BOMB_A_XZ, 6.0, WorldRules.M4_RECON_XZ, WorldRules.INSPECT_DEFAULT_RADIUS), "M4 recon inspect ring stays clear of bomb A ring")
	_check(not WorldRules.rings_overlap_xz(WorldRules.M4_BOMB_B_XZ, 6.0, WorldRules.M4_RECON_XZ, WorldRules.INSPECT_DEFAULT_RADIUS), "M4 recon inspect ring stays clear of bomb B ring")
	_check(not WorldRules.rings_overlap_xz(WorldRules.ZONE_MINE_XZ, 4.0, WorldRules.M5_ARCHIVE_XZ, 4.4), "M5 archive inspect ring stays clear of central generator")
	_check(not WorldRules.rings_overlap_xz(WorldRules.ZONE_NESTS_XZ, 6.0, WorldRules.M6_LAB_XZ, 4.6), "M6 mobile lab inspect ring stays clear of thermobaric bomb ring")
	_check(not WorldRules.is_point_on_rock_shelf(WorldRules.M4_RECON_XZ.x, WorldRules.M4_RECON_XZ.y, 0.5), "M4 recon station stays clear of rock shelf driving lane")


func _test_zonal_terrain_and_biomes() -> void:
	# M1 Ranch pasture flat and open
	_check(WorldRules.ranch_pasture_intensity(6.0, -514.0) > 0.9, "M1 pasture mask peaks in corral basin")
	_check(absf(WorldRules.terrain_height_at(6.0, -514.0)) < 0.35, "M1 ranch pasture terrain stays flat")
	_check(WorldRules.terrain_zone_rockiness(6.0, -514.0) < 0.1, "M1 ranch pasture stays soft earth")

	# M2 Red Mesa & recessed approach amphitheater
	var into := (WorldRules.ZONE_CANYON_EAST_XZ - WorldRules.M2_APPROACH_XZ).normalized()
	var mesa_back := WorldRules.ZONE_CANYON_EAST_XZ + into * 32.0
	_check(WorldRules.east_mesa_rock_mask(mesa_back.x, mesa_back.y) > 0.85, "M2 back mesa masks rock cliff behind cave")
	_check(WorldRules.terrain_height_at(mesa_back.x, mesa_back.y) > 12.0, "M2 Red Mesa rises behind cave vault")
	_check(WorldRules.terrain_height_at(WorldRules.M2_APPROACH_XZ.x, WorldRules.M2_APPROACH_XZ.y) < 0.5, "M2 canyon approach stays drivable low level")

	# M3 Flat Alkali Salt Flats
	_check(absf(WorldRules.terrain_height_at(WorldRules.ZONE_SALT_FLATS_XZ.x, WorldRules.ZONE_SALT_FLATS_XZ.y) + 0.35) < 0.15, "M3 Salt Flats lakebed stays level near -0.35m")

	# M4 SW Canyon extended gorge, diggable floor, rocky rims, clear northern road pass
	_check(WorldRules.terrain_height_at(WorldRules.M4_BOMB_A_XZ.x, WorldRules.M4_BOMB_A_XZ.y) < -1.8, "M4 bomb A sits on sunken canyon gorge floor")
	_check(WorldRules.terrain_height_at(-1035.0, 696.0) < -2.0, "M4 canyon gorge extends southwest past arena")
	_check(not WorldRules.is_rock_blocked_for_worm(WorldRules.M4_BOMB_B_XZ.x, WorldRules.M4_BOMB_B_XZ.y), "M4 canyon gorge floor stays diggable around bomb B")
	_check(WorldRules.terrain_height_at(-760.0, 610.0) > 10.0 and WorldRules.is_rock_blocked_for_worm(-760.0, 610.0), "M4 east corridor north canyon wall towers above road")
	_check(WorldRules.terrain_height_at(-955.0, 710.0) > 10.0 and WorldRules.is_rock_blocked_for_worm(-955.0, 710.0), "M4 southwest gorge rim rises into rocky canyon cliff")
	_check(WorldRules.sw_canyon_wall_rock_mask(-865.0, 595.0) < 0.15 and absf(WorldRules.terrain_height_at(-865.0, 595.0)) < 3.0, "M4 north pass stays clear of canyon walls for valley_ring and sand_shortcut")
	_check(WorldRules.sw_canyon_wall_rock_mask(-955.0, 580.0) < 0.05 and absf(WorldRules.terrain_height_at(-955.0, 580.0)) < 3.0, "rock_detour north bypass stays outside canyon rim walls and elevation")

	# M5 GeoTec Mine plateau, north cliff wall, & mountain flanks on quiet tunnel
	_check(WorldRules.terrain_height_at(WorldRules.ZONE_MINE_XZ.x, WorldRules.ZONE_MINE_XZ.y) < 1.0, "M5 mine courtyard remains level pad")
	_check(WorldRules.terrain_height_at(-760.0, -812.0) > 8.0 and WorldRules.is_rock_blocked_for_worm(-760.0, -812.0), "M5 rocky cliff rises directly behind mine portal")
	var tun_mid := (WorldRules.MINE_TUNNEL_A_XZ + WorldRules.MINE_TUNNEL_B_XZ) * 0.5
	_check(absf(WorldRules.terrain_height_at(tun_mid.x, tun_mid.y)) < 3.0, "quiet tunnel center stays flat low roadway")
	_check(WorldRules.terrain_height_at(tun_mid.x, tun_mid.y + 26.0) > 10.0 and WorldRules.terrain_height_at(tun_mid.x, tun_mid.y - 26.0) > 10.0, "mountain flanks frame quiet tunnel on both sides")

	# M6 Terraced Western Quarry & East Ramp
	_check(WorldRules.terrain_height_at(WorldRules.ZONE_NESTS_XZ.x, WorldRules.ZONE_NESTS_XZ.y) < -3.8, "M6 quarry bowl is recessed below surrounding desert")
	_check(not WorldRules.is_buggy_on_rock(WorldRules.ZONE_NESTS_XZ.x, WorldRules.ZONE_NESTS_XZ.y), "M6 quarry dirt floor lets cover slabs/rim walls stand out as true rock cover")
	var quarry_west := WorldRules.ZONE_NESTS_XZ + Vector2(-56.0, 0.0)
	_check(WorldRules.terrain_height_at(quarry_west.x, quarry_west.y) > 1.5 and WorldRules.is_rock_blocked_for_worm(quarry_west.x, quarry_west.y), "M6 west quarry rim rises above bowl")
	var quarry_east := WorldRules.ZONE_NESTS_XZ + Vector2(60.0, 0.0)
	_check(WorldRules.terrain_height_at(quarry_east.x, quarry_east.y) > -2.5 and not WorldRules.is_rock_blocked_for_worm(quarry_east.x, quarry_east.y), "M6 east entry ramp stays clear for shortcut approach")
	var ramp_low := WorldRules.terrain_height_at(WorldRules.ZONE_NESTS_XZ.x + 14.0, WorldRules.ZONE_NESTS_XZ.y + 1.0)
	var ramp_mid := WorldRules.terrain_height_at(WorldRules.ZONE_NESTS_XZ.x + 26.0, WorldRules.ZONE_NESTS_XZ.y + 1.5)
	var ramp_top := WorldRules.terrain_height_at(BossRules.NEST_ESCAPE_XZ.x, BossRules.NEST_ESCAPE_XZ.y)
	_check(ramp_low < ramp_mid and ramp_mid < ramp_top and ramp_top > -1.2, "M6 east escape ramp climbs monotonically to rim crest at NEST_ESCAPE_XZ")
	_check(not WorldRules.is_rock_blocked_for_worm(BossRules.NEST_ESCAPE_XZ.x, BossRules.NEST_ESCAPE_XZ.y), "M6 escape crest stays clear of steep rock blocks")

	# Distinct biome surface tints
	var base_sand := Color(0.84, 0.72, 0.51)
	var salt_col := Color(0.89, 0.87, 0.82)
	var r_lo := Color(0.67, 0.44, 0.27)
	var r_hi := Color(0.49, 0.28, 0.17)
	var desert_c := WorldRules.terrain_biome_tint(400.0, 400.0, base_sand, salt_col, r_lo, 0.0, false)
	var ranch_c := WorldRules.terrain_biome_tint(6.0, -514.0, base_sand, salt_col, r_lo, 0.0, false)
	var mesa_rock := WorldRules.terrain_rock_strata_color(WorldRules.ZONE_CANYON_EAST_XZ.x, WorldRules.ZONE_CANYON_EAST_XZ.y, r_lo, r_hi, false)
	var slate_rock := WorldRules.terrain_rock_strata_color(WorldRules.ZONE_MINE_XZ.x, WorldRules.ZONE_MINE_XZ.y, r_lo, r_hi, false)
	_check(absf(desert_c.r - ranch_c.r) + absf(desert_c.g - ranch_c.g) > 0.20, "ranch pasture tints visibly greener/darker than open sand")
	_check(mesa_rock.r > slate_rock.r + 0.15, "east canyon sandstone is distinctly redder than NW mine slate")


func _test_living_ranch_layout() -> void:
	var gate := WorldRules.ZONE_RANCH_XZ
	var segs := WorldRules.get_ranch_corral_segments(gate)
	_check(segs.size() >= 25, "ranch corral expands into northern pasture perimeter")

	var broken_count := 0
	var segs_clear := true
	for seg: Dictionary in segs:
		var sp := seg["pos"] as Vector2
		if bool(seg["broken"]):
			broken_count += 1
		if sp.distance_to(gate) < 18.0 or sp.distance_to(WorldRules.M1_FUNNEL_XZ) < 10.0:
			segs_clear = false
		if sp.distance_to(WorldRules.M1_VAL_PICKUP_XZ) < 6.0 or sp.distance_to(WorldRules.M1_VAL_INSPECT_XZ) < 6.0:
			segs_clear = false
	_check(broken_count >= 2, "northern corral shows worm-breached sections facing crater")
	_check(segs_clear, "corral perimeter keeps ranch gate road, Val pickup, and crater clear")

	var props := WorldRules.get_ranch_farm_props(gate)
	var mesh_names: Array[String] = []
	var props_clear := true
	for p: Dictionary in props:
		mesh_names.append(String(p["mesh"]))
		var pp := p["pos"] as Vector2
		if WorldRules.ranch_pasture_intensity(pp.x, pp.y) < 0.70:
			props_clear = false
		if pp.distance_to(gate) < 8.0 or pp.distance_to(WorldRules.M1_FUNNEL_XZ) < 12.0:
			props_clear = false
		if pp.distance_to(WorldRules.M1_VAL_INSPECT_XZ) < 5.0:
			props_clear = false
	for req: String in ["HayShed", "WaterTank", "WaterTrough", "FeedTrough", "HayBale"]:
		_check(mesh_names.has(req), "ranch livestock infrastructure includes %s" % req)
	_check(props_clear, "ranch livestock props stay inside pasture and clear of road and inspect rings")

	var base_sand := Color(0.84, 0.72, 0.51)
	var salt_col := Color(0.89, 0.87, 0.82)
	var r_lo := Color(0.67, 0.44, 0.27)
	var mud_c := WorldRules.terrain_biome_tint(WorldRules.M1_WATER_TROUGH_XZ.x, WorldRules.M1_WATER_TROUGH_XZ.y, base_sand, salt_col, r_lo, 0.0, false)
	var meadow_c := WorldRules.terrain_biome_tint(gate.x - 16.0, gate.y - 36.0, base_sand, salt_col, r_lo, 0.0, false)
	_check(mud_c.r < meadow_c.r - 0.12, "water trough base shows damp trampled mud patch darker than pasture")


func _test_canyon_and_cave_structures() -> void:
	var m4_list := WorldRules.get_m4_canyon_structures(WorldRules.ZONE_CANYON_XZ, true)
	var arch_count := 0
	var ridge_count := 0
	var ledge_count := 0
	var clear_targets: Array[Vector2] = [
		WorldRules.M4_BOMB_A_XZ,
		WorldRules.M4_BOMB_B_XZ,
		WorldRules.M4_RECON_XZ,
		WorldRules.M4_ESCAPE_XZ,
		WorldRules.M4_BREACH_XZ,
	]
	var structures_safe := true
	for cfg: Dictionary in m4_list:
		var mesh_name := String(cfg["mesh"])
		var sp := cfg["pos"] as Vector2
		var skind := String(cfg["kind"])
		if mesh_name == "CanyonNaturalArch":
			arch_count += 1
			var gd := WorldRules.sw_canyon_gorge_dist(sp.x, sp.y)
			if gd > 5.0 or float(cfg["pier_offset"]) - float(cfg["pier_r"]) < 7.0:
				structures_safe = false
		elif mesh_name == "CanyonWallRidge":
			ridge_count += 1
		elif mesh_name == "CanyonWallLedge":
			ledge_count += 1
		if skind == "obb":
			for pt: Vector2 in clear_targets:
				if sp.distance_to(pt) < float(cfg["hz"]) + 5.0:
					structures_safe = false
			for shelf: Dictionary in WorldRules.get_m4_rock_shelves():
				if sp.distance_to(shelf["center"] as Vector2) < float(cfg["hz"]) + 3.5:
					structures_safe = false
	_check(arch_count >= 2 and ridge_count >= 6 and ledge_count >= 4, "M4 canyon populates stratified walls, pockets, and natural arches")
	_check(structures_safe, "M4 canyon structures keep bombs, recon station, rock shelves, and arch pass lanes open")

	var m4_contract := WorldRules.get_m4_canyon_structures(Vector2(200.0, 200.0), false)
	_check(m4_contract.size() >= 6 and m4_contract.size() < m4_list.size(), "contract Canyon mode keeps tight perimeter without long corridor sprawl")

	var surrounds := WorldRules.get_m2_cave_surrounds()
	var wings := surrounds["wings"] as Array
	var scree := surrounds["scree"] as Array
	_check(wings.size() == 2 and scree.size() >= 3, "M2 cave builds flanked mesa wings and dry wash scree trail")
	var wings_clear := true
	for w_entry: Dictionary in wings:
		var lp := w_entry["local_pos"] as Vector3
		if absf(lp.x) < 16.0:
			wings_clear = false
	_check(wings_clear, "M2 mesa cliff wings frame cave entrance without narrowing cavern mouth")

	var has_mine_branch := false
	for road: Dictionary in WorldRules.get_road_network():
		if String(road.get("id", "")) == "mine_tunnel_to_mine":
			var pts := road.get("points", []) as Array
			if pts.size() >= 2 and (pts[0] as Vector2).distance_to(WorldRules.MINE_TUNNEL_B_XZ) < 1.0 and (pts[pts.size() - 1] as Vector2).distance_to(WorldRules.ZONE_MINE_XZ) < 55.0:
				has_mine_branch = true
	_check(has_mine_branch, "west tunnel mouth connects directly to M5 mine courtyard")
