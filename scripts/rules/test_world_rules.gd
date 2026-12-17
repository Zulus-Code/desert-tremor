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
	_test_perfection_town_layout()
	_test_perfection_town_life()
	_test_canyon_and_cave_structures()
	_test_billboards_decor_cacti_and_ambience()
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

	var cattle := WorldRules.get_ranch_cattle_layout(gate)
	_check(cattle.size() >= 3 and cattle.size() <= 5, "ranch cattle pen holds 3 to 5 distinct static cows")
	var cow_meshes: Array[String] = []
	var cattle_valid := true
	for i in cattle.size():
		var cow := cattle[i]
		var cm := String(cow["mesh"])
		var cp := cow["pos"] as Vector2
		if cow_meshes.has(cm):
			cattle_valid = false
		cow_meshes.append(cm)
		if cp.x < gate.x - 25.5 or cp.x > gate.x - 10.5 or cp.y < gate.y - 42.5 or cp.y > gate.y - 27.5:
			cattle_valid = false
		if WorldRules.ranch_pasture_intensity(cp.x, cp.y) < 0.75:
			cattle_valid = false
		if cp.distance_to(gate) < 12.0 or cp.distance_to(WorldRules.M1_FUNNEL_XZ) < 12.0:
			cattle_valid = false
		if cp.distance_to(WorldRules.M1_VAL_INSPECT_XZ) < 8.0 or cp.distance_to(WorldRules.M1_WATER_TROUGH_XZ) < 2.1:
			cattle_valid = false
		for j in range(i + 1, cattle.size()):
			var other := cattle[j]["pos"] as Vector2
			if cp.distance_to(other) < 2.8:
				cattle_valid = false
	_check(cattle_valid, "ranch cattle have distinct coats, stay inside open pen, and clear props and each other")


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


func _town_bake_world_roads() -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for road: Dictionary in WorldRules.get_road_network():
		var pts2: Array = road["points"]
		var closed := bool(road.get("closed", false))
		var curve := Curve3D.new()
		curve.closed = closed
		var count := pts2.size()
		for i in count:
			var cur2 := pts2[i] as Vector2
			var cur := Vector3(cur2.x, 0.0, cur2.y)
			if count < 3 or (not closed and (i == 0 or i == count - 1)):
				curve.add_point(cur)
				continue
			var prev2 := pts2[(i - 1 + count) % count] as Vector2
			var nxt2 := pts2[(i + 1) % count] as Vector2
			var prev := Vector3(prev2.x, 0.0, prev2.y)
			var nxt := Vector3(nxt2.x, 0.0, nxt2.y)
			var tangent := (nxt - prev).normalized()
			var span := minf(cur.distance_to(prev), cur.distance_to(nxt)) * 0.28
			curve.add_point(cur, -tangent * span, tangent * span)
		curve.bake_interval = 4.0
		var baked := curve.get_baked_points()
		if closed and baked.size() > 1 and baked[0].distance_to(baked[baked.size() - 1]) < 0.1:
			baked.resize(baked.size() - 1)
		var poly := PackedVector2Array()
		for p in baked:
			poly.append(Vector2(p.x, p.z))
		out.append(poly)
	return out


func _town_xform_xz(local_xz: Vector2, pos: Vector2, yaw: float) -> Vector2:
	var c := cos(yaw)
	var s := sin(yaw)
	return Vector2(pos.x + local_xz.x * c + local_xz.y * s, pos.y - local_xz.x * s + local_xz.y * c)


func _town_obb_perimeter(pos: Vector2, yaw: float, hx: float, hz: float, step: float = 0.5) -> PackedVector2Array:
	var corners: Array[Vector2] = [
		_town_xform_xz(Vector2(-hx, -hz), pos, yaw),
		_town_xform_xz(Vector2(hx, -hz), pos, yaw),
		_town_xform_xz(Vector2(hx, hz), pos, yaw),
		_town_xform_xz(Vector2(-hx, hz), pos, yaw),
	]
	var out := PackedVector2Array()
	for i in corners.size():
		var a := corners[i]
		var b := corners[(i + 1) % corners.size()]
		var n := maxi(1, ceili(a.distance_to(b) / step))
		for j in n:
			out.append(a.lerp(b, float(j) / float(n)))
	return out


func _town_circle_perimeter(pos: Vector2, radius: float, segments: int = 32) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in segments:
		var ang := TAU * float(i) / float(segments)
		out.append(pos + Vector2(cos(ang), sin(ang)) * radius)
	return out


func _town_building_perimeter(entry: Dictionary) -> PackedVector2Array:
	var pos := entry["pos"] as Vector2
	var yaw := float(entry["yaw"])
	if String(entry["kind"]) == "circle":
		return _town_circle_perimeter(pos, float(entry["r"]))
	return _town_obb_perimeter(pos, yaw, float(entry["hx"]), float(entry["hz"]))


func _town_dist_to_polyline(p: Vector2, poly: PackedVector2Array) -> float:
	var best := 1e9
	for i in range(poly.size() - 1):
		var a := poly[i]
		var b := poly[i + 1]
		var ab := b - a
		var ab2 := ab.length_squared()
		var t := 0.0
		if ab2 > 1e-6:
			t = clampf((p - a).dot(ab) / ab2, 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best


func _town_point_in_obb(p: Vector2, pos: Vector2, yaw: float, hx: float, hz: float, margin: float = 0.0) -> bool:
	var dx := p.x - pos.x
	var dz := p.y - pos.y
	var c := cos(yaw)
	var s := sin(yaw)
	var lx := dx * c - dz * s
	var lz := dx * s + dz * c
	return absf(lx) <= hx + margin and absf(lz) <= hz + margin


func _town_obb_overlap(
	a_pos: Vector2,
	a_yaw: float,
	a_hx: float,
	a_hz: float,
	b_pos: Vector2,
	b_yaw: float,
	b_hx: float,
	b_hz: float
) -> bool:
	var axes: Array[Vector2] = [
		Vector2(cos(a_yaw), -sin(a_yaw)),
		Vector2(sin(a_yaw), cos(a_yaw)),
		Vector2(cos(b_yaw), -sin(b_yaw)),
		Vector2(sin(b_yaw), cos(b_yaw)),
	]
	var ax_x := Vector2(cos(a_yaw), -sin(a_yaw))
	var ax_z := Vector2(sin(a_yaw), cos(a_yaw))
	var bx_x := Vector2(cos(b_yaw), -sin(b_yaw))
	var bx_z := Vector2(sin(b_yaw), cos(b_yaw))
	var delta := b_pos - a_pos
	for axis in axes:
		var ra := a_hx * absf(ax_x.dot(axis)) + a_hz * absf(ax_z.dot(axis))
		var rb := b_hx * absf(bx_x.dot(axis)) + b_hz * absf(bx_z.dot(axis))
		if absf(delta.dot(axis)) > ra + rb:
			return false
	return true


func _town_circle_obb_gap(center: Vector2, radius: float, pos: Vector2, yaw: float, hx: float, hz: float) -> float:
	var dx := center.x - pos.x
	var dz := center.y - pos.y
	var c := cos(yaw)
	var s := sin(yaw)
	var lx := dx * c - dz * s
	var lz := dx * s + dz * c
	var qx := clampf(lx, -hx, hx)
	var qz := clampf(lz, -hz, hz)
	return Vector2(lx - qx, lz - qz).length() - radius


func _town_street_rect(street: Dictionary, extra: float = 0.0) -> Rect2:
	var pts := street["points"] as Array
	var a := pts[0] as Vector2
	var b := pts[pts.size() - 1] as Vector2
	var half := float(street["width"]) * 0.5 + extra
	var pad := Vector2(half, 0.0) if absf(a.x - b.x) < 0.01 else Vector2(0.0, half)
	return Rect2(Vector2(minf(a.x, b.x), minf(a.y, b.y)) - pad, Vector2(absf(b.x - a.x), absf(b.y - a.y)) + pad * 2.0)


func _town_rect_point_dist(p: Vector2, rect: Rect2) -> float:
	var q := Vector2(
		clampf(p.x, rect.position.x, rect.position.x + rect.size.x),
		clampf(p.y, rect.position.y, rect.position.y + rect.size.y)
	)
	return p.distance_to(q)


func _town_point_on_sidewalk(p: Vector2, street: Dictionary) -> bool:
	var pts := street["points"] as Array
	var a := pts[0] as Vector2
	var b := pts[pts.size() - 1] as Vector2
	var total := a.distance_to(b)
	var dir := (b - a) / total
	var rel := p - a
	var along := rel.dot(dir)
	var lateral := absf(rel.x * dir.y - rel.y * dir.x)
	var half := float(street["width"]) * 0.5
	var sw := float(street["sidewalk"])
	return along >= 0.0 and along <= total and lateral >= half + 0.1 and lateral <= half + sw - 0.05


func _town_life_shape(entry: Dictionary) -> Dictionary:
	var kind := String(entry.get("kind", "circle"))
	return {
		"pos": entry["pos"] as Vector2,
		"yaw": float(entry.get("yaw", 0.0)),
		"kind": kind,
		"r": float(entry.get("r", entry.get("collider_r", 0.0))),
		"hx": float(entry.get("hx", 0.0)),
		"hz": float(entry.get("hz", 0.0)),
	}


func _town_life_perimeter(shape: Dictionary) -> PackedVector2Array:
	var pos := shape["pos"] as Vector2
	if String(shape["kind"]) == "circle":
		return _town_circle_perimeter(pos, float(shape["r"]), 16)
	return _town_obb_perimeter(pos, float(shape["yaw"]), float(shape["hx"]), float(shape["hz"]), 0.35)


func _town_life_overlap(a: Dictionary, b: Dictionary, margin: float = 0.0) -> bool:
	var ak := String(a["kind"])
	var bk := String(b["kind"])
	var ap := a["pos"] as Vector2
	var bp := b["pos"] as Vector2
	if ak == "circle" and bk == "circle":
		return ap.distance_to(bp) < float(a["r"]) + float(b["r"]) + margin
	if ak == "circle":
		var gap := _town_circle_obb_gap(ap, float(a["r"]), bp, float(b["yaw"]), float(b["hx"]), float(b["hz"]))
		return gap < margin
	if bk == "circle":
		var gap := _town_circle_obb_gap(bp, float(b["r"]), ap, float(a["yaw"]), float(a["hx"]), float(a["hz"]))
		return gap < margin
	return _town_obb_overlap(
		ap,
		float(a["yaw"]),
		float(a["hx"]) + margin * 0.5,
		float(a["hz"]) + margin * 0.5,
		bp,
		float(b["yaw"]),
		float(b["hx"]) + margin * 0.5,
		float(b["hz"]) + margin * 0.5
	)


func _test_perfection_town_life() -> void:
	var npcs := WorldRules.get_town_npcs()
	var decor := WorldRules.get_town_decor()
	var night_lights := WorldRules.get_town_night_lights()
	_check(npcs.size() >= 4, "Perfection town places Earl, Rhonda, and townsfolk NPCs")
	_check(decor.size() >= 30, "Perfection town has dense street decor")
	_check(night_lights.size() >= 6, "Perfection town defines local lights for the night layer")

	var npc_names := {}
	for npc: Dictionary in npcs:
		npc_names[String(npc["mesh"])] = true
		_check(float(npc["collider_r"]) >= 0.25, "town NPC %s has a solid collider radius" % String(npc["mesh"]))
	for req_npc: String in ["TownEarl", "TownRhonda", "TownVillagerA", "TownVillagerB"]:
		_check(npc_names.has(req_npc), "town NPC kit uses %s" % req_npc)

	var decor_names := {}
	for item: Dictionary in decor:
		decor_names[String(item["mesh"])] = true
		_check(String(item["kind"]) == "circle" or String(item["kind"]) == "obb", "town decor %s has a supported footprint" % String(item["mesh"]))
	for req_decor: String in [
		"TownBench",
		"TownBin",
		"TownCrate",
		"TownBarrel",
		"TownBollard",
		"TownNoticeBoard",
		"TownAFrameSign",
		"TownPicketFence",
		"TownFlagLine",
	]:
		_check(decor_names.has(req_decor), "town decor kit uses %s" % req_decor)

	var buildings := WorldRules.get_town_buildings()
	var streets := WorldRules.get_town_streets()
	var lamps := WorldRules.get_town_lamps()
	var arch := WorldRules.get_town_entrance_arch()
	var world_roads := _town_bake_world_roads()
	var hq_yaw := atan2(-WorldRules.PSS_HQ_POS_XZ.x, 4.0 - WorldRules.PSS_HQ_POS_XZ.y)
	var garage_pos := WorldRules.GARAGE_POS_XZ + Vector2(-0.9, 0.0)
	var street_rects: Array[Rect2] = []
	for street: Dictionary in streets:
		street_rects.append(_town_street_rect(street))
	var arch_pos := arch["pos"] as Vector2
	var arch_yaw := float(arch["yaw"])
	var arch_pillars: Array[Vector2] = [
		_town_xform_xz(Vector2(-float(arch["pillar_x"]), 0.0), arch_pos, arch_yaw),
		_town_xform_xz(Vector2(float(arch["pillar_x"]), 0.0), arch_pos, arch_yaw),
	]

	var all_entries: Array[Dictionary] = []
	var shapes: Array[Dictionary] = []
	for npc: Dictionary in npcs:
		var shape := _town_life_shape(npc)
		shapes.append(shape)
		all_entries.append({"name": String(npc["mesh"]), "shape": shape})
	for item: Dictionary in decor:
		var shape := _town_life_shape(item)
		shapes.append(shape)
		all_entries.append({"name": String(item["mesh"]), "shape": shape})

	var ground_safe := true
	var road_safe := true
	var road_note := ""
	var street_safe := true
	var street_note := ""
	var building_safe := true
	var hub_safe := true
	for entry: Dictionary in all_entries:
		var shape := entry["shape"] as Dictionary
		var perim := _town_life_perimeter(shape)
		for pt in perim:
			if pt.length() > 84.0 or absf(WorldRules.terrain_height_at(pt.x, pt.y)) > 0.05:
				ground_safe = false
			for road_poly in world_roads:
				var rd := _town_dist_to_polyline(pt, road_poly)
				if rd < 6.0:
					road_safe = false
					if road_note.is_empty():
						road_note = "%s %.2f @ %s" % [String(entry["name"]), rd, str(pt)]
			for rect in street_rects:
				if rect.has_point(pt):
					street_safe = false
					if street_note.is_empty():
						street_note = "%s @ %s" % [String(entry["name"]), str(pt)]
			if (
				pt.distance_to(WorldRules.GARAGE_REPAIR_XZ) < WorldRules.GARAGE_REPAIR_RADIUS + 0.2
				or pt.distance_to(WorldRules.EPILOGUE_REPORT_XZ) < WorldRules.EPILOGUE_REPORT_RADIUS + 0.2
				or pt.distance_to(Vector2(0.0, 6.0)) < 2.5
				or pt.distance_to(Vector2(7.2, -16.0)) < 0.42 + 0.2
				or pt.distance_to(Vector2(27.0, 22.0)) < 0.42 + 0.2
			):
				hub_safe = false
		for b: Dictionary in buildings:
			var b_shape := _town_life_shape(b)
			if _town_life_overlap(shape, b_shape, 0.12):
				building_safe = false
		if (
			_town_life_overlap(shape, {"pos": garage_pos, "yaw": 0.0, "kind": "obb", "hx": 2.75, "hz": 4.8, "r": 0.0}, 0.12)
			or _town_life_overlap(shape, {"pos": WorldRules.PSS_HQ_POS_XZ, "yaw": hq_yaw, "kind": "obb", "hx": 5.9, "hz": 4.2, "r": 0.0}, 0.12)
		):
			building_safe = false
		for lamp: Dictionary in lamps:
			var lp := lamp["pos"] as Vector2
			var lr := float(lamp["collider_r"])
			if _town_life_overlap(shape, {"pos": lp, "yaw": 0.0, "kind": "circle", "r": lr, "hx": 0.0, "hz": 0.0}, 0.12):
				building_safe = false
		for pillar in arch_pillars:
			if _town_life_overlap(shape, {"pos": pillar, "yaw": 0.0, "kind": "circle", "r": float(arch["pillar_r"]), "hx": 0.0, "hz": 0.0}, 0.12):
				building_safe = false
	_check(ground_safe, "town NPCs and decor sit on the leveled hub basin")
	_check(road_safe, "town NPCs and decor keep clear of the valley road network %s" % road_note)
	_check(street_safe, "town NPCs and decor never block street carriageways %s" % street_note)
	_check(building_safe, "town NPCs and decor keep clear of buildings, lamps, arch, garage, HQ, spawn, and signs")
	_check(hub_safe, "town NPCs and decor keep clear of repair pad, epilogue report, spawn, and road signs")

	var pair_safe := true
	var pair_note := ""
	for i in all_entries.size():
		var a := all_entries[i]["shape"] as Dictionary
		for j in range(i + 1, all_entries.size()):
			var b := all_entries[j]["shape"] as Dictionary
			if _town_life_overlap(a, b, 0.12):
				pair_safe = false
				if pair_note.is_empty():
					pair_note = "%s/%s" % [String(all_entries[i]["name"]), String(all_entries[j]["name"])]
	_check(pair_safe, "town NPCs and decor props keep clear of each other %s" % pair_note)

	var lights_safe := true
	for light: Dictionary in night_lights:
		var lp := light["pos"] as Vector2
		if lp.length() > 84.0 or absf(WorldRules.terrain_height_at(lp.x, lp.y)) > 0.05:
			lights_safe = false
		if float(light["range"]) < 6.0 or float(light["energy"]) <= 0.0:
			lights_safe = false
		var near_lamp := false
		for lamp: Dictionary in lamps:
			if lp.distance_to(lamp["pos"] as Vector2) <= 2.2:
				near_lamp = true
				break
		if not near_lamp:
			lights_safe = false
	_check(lights_safe, "town night lights match street lamp heads on the flat hub basin")


func _test_perfection_town_layout() -> void:
	var buildings := WorldRules.get_town_buildings()
	var streets := WorldRules.get_town_streets()
	var lamps := WorldRules.get_town_lamps()
	var arch := WorldRules.get_town_entrance_arch()
	_check(buildings.size() >= 15, "Perfection town populates a dense small-town cluster")
	_check(streets.size() >= 4, "Perfection town defines main street plus cross streets")

	var mesh_names := {}
	for b: Dictionary in buildings:
		mesh_names[String(b["mesh"])] = true
	for req_mesh: String in ["TownHouseA", "TownHouseB", "TownHouseC", "TownShop", "TownOfficeA", "TownOfficeB", "TownWaterTower"]:
		_check(mesh_names.has(req_mesh), "town building kit uses %s" % req_mesh)
	_check(String(arch.get("mesh", "")) == "TownEntranceArch", "town has a dedicated entrance arch mesh")

	var world_roads := _town_bake_world_roads()
	var hq_yaw := atan2(-WorldRules.PSS_HQ_POS_XZ.x, 4.0 - WorldRules.PSS_HQ_POS_XZ.y)
	var garage_pos := WorldRules.GARAGE_POS_XZ + Vector2(-0.9, 0.0)
	var clear_spots := WorldRules.get_zone_clear_spots()

	var road_safe := true
	var existing_safe := true
	var flat_safe := true
	var clear_safe := true
	var building_perims: Array[PackedVector2Array] = []
	for i in buildings.size():
		var b: Dictionary = buildings[i]
		var pos := b["pos"] as Vector2
		var kind := String(b["kind"])
		_check(kind == "obb" or kind == "circle", "town building %d has a supported collider kind" % i)
		if kind == "obb":
			_check(float(b["hx"]) > 0.5 and float(b["hz"]) > 0.5, "town building %d has a valid OBB footprint" % i)
		else:
			_check(float(b["r"]) > 0.5, "town building %d has a valid circle footprint" % i)
		var perim := _town_building_perimeter(b)
		building_perims.append(perim)
		var mesh_name := String(b["mesh"])
		var hit_road := false
		for pt in perim:
			for road_poly in world_roads:
				if _town_dist_to_polyline(pt, road_poly) < 8.0:
					hit_road = true
					break
			if hit_road:
				break
			if (
				_town_point_in_obb(pt, garage_pos, 0.0, 2.75, 4.8, 0.4)
				or _town_point_in_obb(pt, WorldRules.PSS_HQ_POS_XZ, hq_yaw, 5.9, 4.2, 0.4)
				or pt.distance_to(WorldRules.GARAGE_REPAIR_XZ) < WorldRules.GARAGE_REPAIR_RADIUS + 0.8
				or pt.distance_to(WorldRules.EPILOGUE_REPORT_XZ) < WorldRules.EPILOGUE_REPORT_RADIUS + 0.4
				or pt.distance_to(Vector2(0.0, 6.0)) < 3.5
				or pt.distance_to(Vector2(7.2, -16.0)) < 1.4
				or pt.distance_to(Vector2(27.0, 22.0)) < 1.4
				or pt.distance_to(Vector2(WorldRules.GARAGE_POS_XZ.x + 3.72, WorldRules.GARAGE_POS_XZ.y - 4.15)) < 0.48 + 0.4
				or pt.distance_to(Vector2(WorldRules.GARAGE_POS_XZ.x + 3.72, WorldRules.GARAGE_POS_XZ.y + 4.15)) < 0.36 + 0.4
			):
				existing_safe = false
			if pt.length() > 84.0 or absf(WorldRules.terrain_height_at(pt.x, pt.y)) > 0.05:
				flat_safe = false
		if hit_road:
			road_safe = false
		if absf(WorldRules.terrain_height_at(pos.x, pos.y)) > 0.05:
			flat_safe = false
		var in_clear := false
		for spot: Dictionary in clear_spots:
			var spot_pos := spot["pos"] as Vector2
			if pos.distance_to(spot_pos) <= float(spot["radius"]):
				in_clear = true
				break
		if not in_clear:
			clear_safe = false
		_check(not hit_road, "town %s #%d keeps clear of the valley road network" % [mesh_name, i])

	_check(existing_safe, "town buildings keep clear of garage, repair pad, HQ, epilogue, spawn, and road signs")
	_check(road_safe, "no town building footprint encroaches on main valley roads")
	_check(flat_safe, "all town building footprints sit on the leveled hub basin")
	_check(clear_safe, "town building sites are reserved in zone clear spots")

	var pair_safe := true
	var pair_note := ""
	for i in buildings.size():
		var a: Dictionary = buildings[i]
		var a_pos := a["pos"] as Vector2
		var a_yaw := float(a["yaw"])
		for j in range(i + 1, buildings.size()):
			var b: Dictionary = buildings[j]
			var b_pos := b["pos"] as Vector2
			var b_yaw := float(b["yaw"])
			var separated := true
			if String(a["kind"]) == "circle" and String(b["kind"]) == "circle":
				separated = a_pos.distance_to(b_pos) >= float(a["r"]) + float(b["r"]) + 0.8
			elif String(a["kind"]) == "circle":
				separated = _town_circle_obb_gap(a_pos, float(a["r"]), b_pos, b_yaw, float(b["hx"]), float(b["hz"])) >= 0.8
			elif String(b["kind"]) == "circle":
				separated = _town_circle_obb_gap(b_pos, float(b["r"]), a_pos, a_yaw, float(a["hx"]), float(a["hz"])) >= 0.8
			else:
				separated = not _town_obb_overlap(
					a_pos,
					a_yaw,
					float(a["hx"]) + 0.4,
					float(a["hz"]) + 0.4,
					b_pos,
					b_yaw,
					float(b["hx"]) + 0.4,
					float(b["hz"]) + 0.4
				)
			if not separated:
				pair_safe = false
				if pair_note.is_empty():
					pair_note = "%d/%d" % [i, j]
	_check(pair_safe, "town building footprints stay separated by yards %s" % pair_note)

	var street_rects: Array[Rect2] = []
	var streets_flat := true
	var streets_clear := true
	var streets_axis := true
	for street: Dictionary in streets:
		var pts := street["points"] as Array
		var a := pts[0] as Vector2
		var b := pts[pts.size() - 1] as Vector2
		if absf(a.x - b.x) > 0.01 and absf(a.y - b.y) > 0.01:
			streets_axis = false
		_check(float(street["width"]) >= 5.0 and float(street["sidewalk"]) >= 1.4, "town street %s has a carriageway and sidewalks" % String(street["id"]))
		var rect := _town_street_rect(street)
		street_rects.append(rect)
		var outer := _town_street_rect(street, float(street["sidewalk"]))
		var outer_corners: Array[Vector2] = [
			outer.position,
			outer.position + Vector2(outer.size.x, 0.0),
			outer.position + outer.size,
			outer.position + Vector2(0.0, outer.size.y),
		]
		for corner in outer_corners:
			if corner.length() > 84.0 or absf(WorldRules.terrain_height_at(corner.x, corner.y)) > 0.05:
				streets_flat = false
		for pt in _town_obb_perimeter(rect.get_center(), 0.0, rect.size.x * 0.5, rect.size.y * 0.5, 1.0):
			for road_poly in world_roads:
				if _town_dist_to_polyline(pt, road_poly) < 6.5:
					streets_clear = false
		if _town_rect_point_dist(WorldRules.GARAGE_REPAIR_XZ, rect) < WorldRules.GARAGE_REPAIR_RADIUS + 0.2:
			streets_clear = false
		if _town_rect_point_dist(WorldRules.EPILOGUE_REPORT_XZ, rect) < WorldRules.EPILOGUE_REPORT_RADIUS + 0.2:
			streets_clear = false
		if _town_rect_point_dist(Vector2(0.0, 6.0), rect) < 3.0:
			streets_clear = false
	_check(streets_axis, "town streets stay on the orthogonal grid")
	_check(streets_flat, "town streets and sidewalks sit on the leveled hub basin")
	_check(streets_clear, "town streets keep clear of valley roads, repair pad, spawn, and epilogue report")

	var building_street_safe := true
	for i in buildings.size():
		var perim := building_perims[i]
		for pt in perim:
			for rect in street_rects:
				if rect.grow(0.1).has_point(pt):
					building_street_safe = false
	_check(building_street_safe, "town buildings do not encroach onto street asphalt")

	_check(lamps.size() >= 12, "town provides street lamps along main and cross streets")
	var lamps_safe := true
	var lamps_lit_sidewalk := true
	for lamp: Dictionary in lamps:
		var lp := lamp["pos"] as Vector2
		var lr := float(lamp["collider_r"])
		var on_sidewalk := false
		for street: Dictionary in streets:
			if _town_point_on_sidewalk(lp, street):
				on_sidewalk = true
				break
		if not on_sidewalk:
			lamps_lit_sidewalk = false
		for road_poly in world_roads:
			if _town_dist_to_polyline(lp, road_poly) < 6.5:
				lamps_safe = false
		for i in buildings.size():
			var b: Dictionary = buildings[i]
			var b_pos := b["pos"] as Vector2
			var b_yaw := float(b["yaw"])
			if String(b["kind"]) == "circle":
				if lp.distance_to(b_pos) < float(b["r"]) + lr + 0.2:
					lamps_safe = false
			elif _town_point_in_obb(lp, b_pos, b_yaw, float(b["hx"]), float(b["hz"]), lr + 0.2):
				lamps_safe = false
		if (
			_town_point_in_obb(lp, garage_pos, 0.0, 2.75, 4.8, lr + 0.2)
			or _town_point_in_obb(lp, WorldRules.PSS_HQ_POS_XZ, hq_yaw, 5.9, 4.2, lr + 0.2)
			or lp.distance_to(WorldRules.GARAGE_REPAIR_XZ) < WorldRules.GARAGE_REPAIR_RADIUS + lr + 0.2
			or lp.distance_to(WorldRules.EPILOGUE_REPORT_XZ) < WorldRules.EPILOGUE_REPORT_RADIUS + lr + 0.2
			or lp.distance_to(Vector2(0.0, 6.0)) < 2.0 + lr
			or lp.distance_to(Vector2(7.2, -16.0)) < 0.42 + lr
			or lp.distance_to(Vector2(27.0, 22.0)) < 0.42 + lr
		):
			lamps_safe = false
	_check(lamps_lit_sidewalk, "town lamps stand within street sidewalk bands")
	_check(lamps_safe, "town lamps stay clear of buildings, road lanes, and hub landmarks")

	var arch_pos := arch["pos"] as Vector2
	var arch_yaw := float(arch["yaw"])
	var pillar_x := float(arch["pillar_x"])
	var pillar_r := float(arch["pillar_r"])
	_check(pillar_x - pillar_r >= 3.2 + 0.1, "town entrance arch leaves the full main lane open")
	var arch_safe := true
	for side: float in [-1.0, 1.0]:
		var pillar := _town_xform_xz(Vector2(side * pillar_x, 0.0), arch_pos, arch_yaw)
		var on_sidewalk := false
		for street: Dictionary in streets:
			if _town_point_on_sidewalk(pillar, street):
				on_sidewalk = true
				break
		if not on_sidewalk or pillar.distance_to(Vector2(0.0, 6.0)) < 2.5 + pillar_r:
			arch_safe = false
		for i in buildings.size():
			var b: Dictionary = buildings[i]
			var b_pos := b["pos"] as Vector2
			var b_yaw := float(b["yaw"])
			if String(b["kind"]) == "circle":
				if pillar.distance_to(b_pos) < float(b["r"]) + pillar_r + 0.2:
					arch_safe = false
			elif _town_point_in_obb(pillar, b_pos, b_yaw, float(b["hx"]), float(b["hz"]), pillar_r + 0.2):
				arch_safe = false
		if _town_point_in_obb(pillar, garage_pos, 0.0, 2.75, 4.8, pillar_r) or _town_point_in_obb(pillar, WorldRules.PSS_HQ_POS_XZ, hq_yaw, 5.9, 4.2, pillar_r):
			arch_safe = false
		if pillar.distance_to(WorldRules.GARAGE_REPAIR_XZ) < WorldRules.GARAGE_REPAIR_RADIUS + pillar_r:
			arch_safe = false
	_check(arch_safe, "town entrance arch pillars sit on sidewalks clear of buildings and spawn")

	var pads := WorldRules.get_town_pads()
	var pads_flat := true
	for pad: Dictionary in pads:
		var pad_pos := pad["pos"] as Vector2
		var pad_size := pad["size"] as Vector2
		for corner: Vector2 in [
			pad_pos + Vector2(-pad_size.x * 0.5, -pad_size.y * 0.5),
			pad_pos + Vector2(pad_size.x * 0.5, -pad_size.y * 0.5),
			pad_pos + Vector2(pad_size.x * 0.5, pad_size.y * 0.5),
			pad_pos + Vector2(-pad_size.x * 0.5, pad_size.y * 0.5),
		]:
			if corner.length() > 84.0 or absf(WorldRules.terrain_height_at(corner.x, corner.y)) > 0.05:
				pads_flat = false
	_check(pads_flat, "town utility pads sit flush on the leveled hub basin")


func _test_billboards_decor_cacti_and_ambience() -> void:
	var clear_spots := WorldRules.get_zone_clear_spots()
	var signs: Array[Vector2] = [
		Vector2(7.2, -16.0),
		Vector2(27.0, 22.0),
		WorldRules.ZONE_RANCH_XZ + Vector2(12.0, 22.0),
	]
	var billboards := WorldRules.get_roadside_billboards()
	_check(billboards.size() >= 6, "desert highway places at least 6 roadside billboards")

	var seen_bb := {}
	var bb_positions: Array[Vector2] = []
	for i in billboards.size():
		var bb: Dictionary = billboards[i]
		var mesh_name := String(bb["mesh"])
		var bp := bb["pos"] as Vector2
		var byaw := float(bb["yaw"])
		seen_bb[mesh_name] = true
		bb_positions.append(bp)

		var rd := WorldRules.road_distance_xz(bp.x, bp.y, true)
		_check(rd >= 10.0 and rd <= 22.0, "%s #%d sits safely beside a highway (%0.1f m)" % [mesh_name, i, rd])
		_check(bp.length() >= 95.0, "%s #%d stays outside Perfection town plaza" % [mesh_name, i])
		_check(bp.distance_to(WorldRules.ZONE_RANCH_XZ) >= 95.0, "%s #%d stays outside Ranch corral" % [mesh_name, i])
		_check(not WorldRules.is_in_quiet_tunnel(bp.x, bp.y), "%s #%d stays outside mine tunnel" % [mesh_name, i])
		_check(WorldRules.salt_flats_intensity(bp.x, bp.y) < 0.05, "%s #%d stays off interior salt flats" % [mesh_name, i])
		for sp: Dictionary in clear_spots:
			_check(bp.distance_to(sp["pos"] as Vector2) >= float(sp["radius"]), "%s #%d clears zone clear spots" % [mesh_name, i])
		for sg: Vector2 in signs:
			_check(bp.distance_to(sg) >= 12.0, "%s #%d clears PssRoadSign" % [mesh_name, i])
		for j in i:
			_check(bp.distance_to(bb_positions[j]) >= 60.0, "billboards #%d and #%d stay spaced apart" % [j, i])

		# Local +Z front points toward the road rather than facing away into empty desert.
		var fwd := Vector2(sin(byaw), cos(byaw))
		var rd_ahead := WorldRules.road_distance_xz(bp.x + fwd.x * 4.0, bp.y + fwd.y * 4.0, true)
		_check(rd_ahead < rd - 1.5, "%s #%d front face turns toward the road" % [mesh_name, i])

	_check(seen_bb.has("BillboardPssSafety") and seen_bb.has("BillboardEarlsShop") and seen_bb.has("BillboardGeoTecOld"), "all three roadside billboard models are represented")

	var decor := WorldRules.get_zonal_desert_decor()
	var seen_decor := {}
	for i in decor.size():
		var d: Dictionary = decor[i]
		var mname := String(d["mesh"])
		var dp := d["pos"] as Vector2
		var kind := String(d["kind"])
		seen_decor[mname] = true
		var min_rd := 7.8 if kind == "circle" else (11.0 if kind == "obb" else 12.0)
		var drd := WorldRules.road_distance_xz(dp.x, dp.y, true)
		_check(drd >= min_rd, "zonal decor %s #%d clears road beds (%0.1f m)" % [mname, i, drd])
		for sp: Dictionary in clear_spots:
			_check(dp.distance_to(sp["pos"] as Vector2) >= float(sp["radius"]), "zonal decor %s #%d clears zone spots" % [mname, i])
		for sg: Vector2 in signs:
			_check(dp.distance_to(sg) >= 8.0, "zonal decor %s #%d clears PssRoadSign" % [mname, i])
		for bp in bb_positions:
			_check(dp.distance_to(bp) >= 10.0, "zonal decor %s #%d clears billboards" % [mname, i])

	for req_mesh: String in ["DesertDryWash", "DesertSkullBones", "DesertAbandonedWreck", "DesertBrokenPole", "DesertRoadMarker"]:
		_check(seen_decor.has(req_mesh), "zonal decor includes %s" % req_mesh)

	_check(WorldRules.is_cactus_excluded(WorldRules.ZONE_SALT_FLATS_XZ.x, WorldRules.ZONE_SALT_FLATS_XZ.y, clear_spots), "salt flats excludes cacti")
	_check(WorldRules.is_cactus_excluded(120.0, 700.0, clear_spots), "outer salt pan excludes cacti")
	_check(WorldRules.is_cactus_excluded(0.0, -250.0, clear_spots), "north highway road excludes cacti")
	_check(WorldRules.is_cactus_excluded(WorldRules.ZONE_TOWN_XZ.x, WorldRules.ZONE_TOWN_XZ.y, clear_spots), "Perfection town excludes cacti")
	_check(WorldRules.is_cactus_excluded(WorldRules.ZONE_RANCH_XZ.x, WorldRules.ZONE_RANCH_XZ.y, clear_spots), "Val's ranch excludes cacti")
	var tun_mid := WorldRules.MINE_TUNNEL_A_XZ.lerp(WorldRules.MINE_TUNNEL_B_XZ, 0.5)
	_check(WorldRules.is_cactus_excluded(tun_mid.x, tun_mid.y, clear_spots), "mine tunnel excludes cacti")

	var seeds := WorldRules.get_cactus_cluster_seeds()
	_check(seeds.size() >= 12, "provides desert outskirts and roadside cactus clusters")
	for seed_d: Dictionary in seeds:
		var sp_c := seed_d["pos"] as Vector2
		_check(not WorldRules.is_cactus_excluded(sp_c.x, sp_c.y, clear_spots), "cactus cluster seed (%0.0f,%0.0f) lies in valid arid zone" % [sp_c.x, sp_c.y])

	var idle_town := WorldRules.compute_desert_ambience(WorldRules.ZONE_TOWN_XZ, 0.0, true, false, false, 0.0)
	var fast_sand := WorldRules.compute_desert_ambience(Vector2(500.0, 300.0), 26.0, false, false, false, 0.0)
	var quiet_sand := WorldRules.compute_desert_ambience(Vector2(500.0, 300.0), 0.0, false, false, false, 0.0)
	var in_salt := WorldRules.compute_desert_ambience(WorldRules.ZONE_SALT_FLATS_XZ, 0.0, false, false, false, 0.0)
	var in_tun := WorldRules.compute_desert_ambience(tun_mid, 12.0, true, true, true, 0.0)
	_check(float(idle_town["hub_gain"]) >= 0.50 and float(fast_sand["hub_gain"]) < 0.01, "hub presence sounds only near settlements")
	_check(float(quiet_sand["sand_gain"]) < 0.01 and float(fast_sand["sand_gain"]) >= 0.70, "sand hiss tracks driving speed")
	_check(float(fast_sand["wind_gain"]) > float(quiet_sand["wind_gain"]), "wind rush rises with speed")
	_check(float(quiet_sand["cicada_gain"]) > float(fast_sand["cicada_gain"]), "cicadas fade down at high speed")
	_check(float(quiet_sand["cicada_gain"]) > float(in_salt["cicada_gain"]) * 2.5, "cicadas drop off on barren salt flats")
	_check(float(in_tun["cicada_gain"]) == 0.0 and float(in_tun["wind_gain"]) < float(quiet_sand["wind_gain"]), "mine tunnel silences cicadas and dampens wind")
