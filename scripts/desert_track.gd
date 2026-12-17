class_name DesertTrack
extends Node3D
## Procedural sandy rally loop, rolling desert dunes, instanced props, and wheel dust.

const WORLD_SIZE := 4096.0
const HALF_WORLD := WORLD_SIZE * 0.5
const HEIGHT_CACHE_RES := 1024
const GRID_RES := 512
const CHUNK_GRID := 8
const TRACK_HALF_WIDTH := 5.6
const CELL_SIZE := 16.0
const GRID_DIM := int(WORLD_SIZE / CELL_SIZE) + 1

const DESERT_PROPS_PATH := "res://assets/models/desert_props.glb"
const LANDMARKS_PATH := "res://assets/models/mission_landmarks.glb"
const LORE_PROPS_PATH := "res://assets/models/lore_props.glb"
const CANYON_PROPS_PATH := "res://assets/models/canyon_props.glb"
const GEOTEC_MINE_PATH := "res://assets/models/geotec_mine.glb"
const QUARRY_NEST_PATH := "res://assets/models/quarry_nest.glb"
const RANCH_CATTLE_PATH := "res://assets/models/ranch_cattle.glb"
const TOWN_PROPS_PATH := "res://assets/models/town_props.glb"
const DESERT_CACTUS_PATH := "res://assets/models/desert_cactus.glb"
const DESERT_DECOR_PATH := "res://assets/models/desert_decor.glb"

var _pts: PackedVector3Array = PackedVector3Array()
var _cum_lengths: PackedFloat32Array = PackedFloat32Array()
var _total_length := 0.0
var _seg_cells: Array = []
var _road_a: PackedVector2Array = PackedVector2Array()
var _road_b: PackedVector2Array = PackedVector2Array()
var _road_ya: PackedFloat32Array = PackedFloat32Array()
var _road_yb: PackedFloat32Array = PackedFloat32Array()
var _shortcut_a: PackedVector2Array = PackedVector2Array()
var _shortcut_b: PackedVector2Array = PackedVector2Array()
var _shortcut_cells: Array = []
var _near_road_cell: PackedByteArray = PackedByteArray()
var _track_dist_cache: PackedFloat32Array = PackedFloat32Array()
var _road_polylines: Array[Dictionary] = []
var _obstacles: Array[Dictionary] = []
var _driving_colliders: Array[Dictionary] = []
var _height_cache: PackedFloat32Array = PackedFloat32Array()
var _prop_meshes: Dictionary = {}
var _landmark_meshes: Dictionary = {}
var _lore_meshes: Dictionary = {}
var _canyon_meshes: Dictionary = {}
var _mine_meshes: Dictionary = {}
var _quarry_meshes: Dictionary = {}
var _cattle_meshes: Dictionary = {}
var _town_meshes: Dictionary = {}
var _cactus_meshes: Dictionary = {}
var _decor_meshes: Dictionary = {}
var _map_backdrop: Dictionary = {}
var _vcol_mat: StandardMaterial3D
var _town_glow_mat: ShaderMaterial
var _town_night_nodes: Array[Dictionary] = []
var _town_glow_energy := -1.0
var _dust_mm: MultiMeshInstance3D
var _dust_pos: PackedVector3Array = PackedVector3Array()
var _dust_vel: PackedVector3Array = PackedVector3Array()
var _dust_life: PackedFloat32Array = PackedFloat32Array()
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.seed = 4242


func build() -> void:
	_load_mesh_packs()
	_build_track_curve()
	_build_height_cache()
	_build_terrain_mesh()
	_build_quiet_tunnel()
	_build_roadside_poles()
	_build_desert_props()
	_build_billboards_and_zonal_decor()
	_build_horizon_mesas()
	_build_lore_landmarks()
	_build_town()
	_build_wheel_dust()


func get_prop_mesh(mesh_name: String) -> Mesh:
	return _prop_meshes.get(mesh_name, null) as Mesh


func get_landmark_mesh(mesh_name: String) -> Mesh:
	return _landmark_meshes.get(mesh_name, null) as Mesh


func get_lore_mesh(mesh_name: String) -> Mesh:
	return _lore_meshes.get(mesh_name, null) as Mesh


func get_cattle_mesh(mesh_name: String) -> Mesh:
	return _cattle_meshes.get(mesh_name, null) as Mesh


func get_world_pack_mesh(pack: String, mesh_name: String) -> Mesh:
	if pack == "canyon":
		return _canyon_meshes.get(mesh_name, null) as Mesh
	if pack == "mine":
		return _mine_meshes.get(mesh_name, null) as Mesh
	if pack == "quarry":
		return _quarry_meshes.get(mesh_name, null) as Mesh
	if pack == "town":
		return _town_meshes.get(mesh_name, null) as Mesh
	if pack == "cactus":
		return _cactus_meshes.get(mesh_name, null) as Mesh
	if pack == "decor":
		return _decor_meshes.get(mesh_name, null) as Mesh
	return null


func get_vcol_material() -> StandardMaterial3D:
	return _vcol_mat


func _set_town_glow_energy(value: float) -> void:
	var clamped := clampf(value, 0.0, 1.0)
	if absf(clamped - _town_glow_energy) < 0.002:
		return
	_town_glow_energy = clamped
	if _town_glow_mat != null:
		_town_glow_mat.set_shader_parameter("glow_energy", clamped)
	for entry in _town_night_nodes:
		var light := entry["node"] as OmniLight3D
		if light != null:
			light.light_energy = float(entry["energy"]) * clamped
			light.visible = clamped > 0.02


func get_driving_colliders() -> Array[Dictionary]:
	return _driving_colliders


func get_world_map_backdrop(tex_size: int = 384) -> Dictionary:
	if not _map_backdrop.is_empty() and int(_map_backdrop.get("tex_size", 0)) == tex_size:
		return _map_backdrop

	var road_pts := PackedVector2Array()
	for p in _pts:
		road_pts.append(Vector2(p.x, p.z))

	var sz := clampi(tex_size, 32, 512)
	var buf := PackedByteArray()
	buf.resize(sz * sz * 3)
	var ptr := 0
	var sand_col := Color(0.18, 0.16, 0.12)
	var salt_col := Color(0.29, 0.30, 0.27)
	var rock_col := Color(0.31, 0.20, 0.14)
	var road_col := Color(0.40, 0.33, 0.22)
	var px_m := WORLD_SIZE / float(sz)
	for py in sz:
		var v := (float(py) + 0.5) / float(sz)
		var wz := lerpf(-HALF_WORLD, HALF_WORLD, v)
		for px in sz:
			var u := (float(px) + 0.5) / float(sz)
			var wx := lerpf(-HALF_WORLD, HALF_WORLD, u)
			var rock := WorldRules.terrain_zone_rockiness(wx, wz)
			var h := sample_height(wx, wz)
			var shade := clampf(0.88 + h * 0.045, 0.68, 1.30)
			var contour := 0.042 if absf(fposmod(h + 24.0, 2.5) - 1.25) < 0.12 else 0.0
			var rock_patch := WorldRules.terrain_rock_strata_color(wx, wz, rock_col * 1.12, rock_col * 0.74, false, 0.34)
			var c := WorldRules.terrain_biome_tint(wx, wz, sand_col, salt_col, rock_patch, rock, false, 0.34) * shade
			var rd := _closest_track_raw(wx, wz).x
			if rd < px_m * 1.1:
				c = c.lerp(road_col, 1.0 - smoothstep(0.0, px_m * 1.1, rd))
			buf[ptr] = clampi(roundi((c.r + contour) * 255.0), 0, 255)
			buf[ptr + 1] = clampi(roundi((c.g + contour) * 255.0), 0, 255)
			buf[ptr + 2] = clampi(roundi((c.b + contour * 0.6) * 255.0), 0, 255)
			ptr += 3
	var img := Image.create_from_data(sz, sz, false, Image.FORMAT_RGB8, buf)
	var tex := ImageTexture.create_from_image(img)
	_map_backdrop = {
		"tex_size": sz,
		"terrain_tex": tex,
		"road_pts": road_pts,
		"roads": _road_polylines,
		"half_world": HALF_WORLD,
	}
	return _map_backdrop


func register_obstacle(center: Vector3, radius: float) -> void:
	_obstacles.append({"center": center, "radius": radius, "zone_id": 0})


func clear_mission_obstacles() -> void:
	var kept: Array[Dictionary] = []
	for obs in _obstacles:
		if not bool(obs.get("mission_prop", false)):
			kept.append(obs)
	_obstacles = kept

	var kept_col: Array[Dictionary] = []
	for col in _driving_colliders:
		if not bool(col.get("mission", false)):
			kept_col.append(col)
	_driving_colliders = kept_col


func clear_zone_obstacles(zone_id: int) -> void:
	var kept: Array[Dictionary] = []
	for obs in _obstacles:
		if int(obs.get("zone_id", 0)) != zone_id:
			kept.append(obs)
	_obstacles = kept
	_driving_colliders = CollisionRules.filter_out_zone(_driving_colliders, zone_id)


func register_mission_obstacle(center: Vector3, radius: float, zone_id: int = 0) -> void:
	_obstacles.append({"center": center, "radius": radius, "mission_prop": true, "zone_id": zone_id})


func register_mission_circle(cx: float, cz: float, radius: float, zone_id: int = 0) -> void:
	_driving_colliders.append(CollisionRules.make_circle(cx, cz, radius, true, zone_id))


func register_mission_obb(cx: float, cz: float, hx: float, hz: float, yaw_rad: float, zone_id: int = 0) -> void:
	_driving_colliders.append(CollisionRules.make_obb(cx, cz, hx, hz, yaw_rad, true, zone_id))


func sample_footprint_min_y(x: float, z: float, rx: float, rz: float = -1.0) -> float:
	var half_z := rx if rz < 0.0 else rz
	var min_y := sample_height(x, z)
	for ox: float in [-rx, rx]:
		for oz: float in [-half_z, half_z]:
			min_y = minf(min_y, sample_height(x + ox, z + oz))
	return min_y


func get_start_position() -> Vector3:
	return Vector3(0.0, sample_height(0.0, 0.0), 0.0)


func is_on_track(x: float, z: float) -> bool:
	return track_distance(x, z) <= TRACK_HALF_WIDTH


func track_distance(x: float, z: float) -> float:
	return float(_closest_track_info(x, z)["dist"])


func sample_height(x: float, z: float) -> float:
	if not _height_cache.is_empty():
		return _sample_cached_height(x, z)
	return _sample_analytic_height(x, z)


func _sample_analytic_height(x: float, z: float) -> float:
	var info := _closest_track_raw(x, z)
	return _blend_track_and_dune_height(x, z, info.x, info.y)


func _blend_track_and_dune_height(x: float, z: float, d: float, track_y: float) -> float:
	var dune_y := _desert_dune_height(x, z)
	if d >= TRACK_HALF_WIDTH + 10.0:
		return dune_y
	var flat_blend := smoothstep(TRACK_HALF_WIDTH - 0.8, TRACK_HALF_WIDTH + 9.5, d)
	var berm := exp(-pow((d - (TRACK_HALF_WIDTH + 1.0)) * 0.55, 2.0)) * 0.28
	return lerpf(track_y, dune_y, flat_blend) + berm


func _sample_cached_height(x: float, z: float) -> float:
	var step := WORLD_SIZE / float(HEIGHT_CACHE_RES)
	var gx := clampf((x + HALF_WORLD) / step, 0.0, float(HEIGHT_CACHE_RES) - 0.0001)
	var gz := clampf((z + HALF_WORLD) / step, 0.0, float(HEIGHT_CACHE_RES) - 0.0001)
	var ix := clampi(floori(gx), 0, HEIGHT_CACHE_RES - 1)
	var iz := clampi(floori(gz), 0, HEIGHT_CACHE_RES - 1)
	var u := gx - float(ix)
	var v := gz - float(iz)
	var row := HEIGHT_CACHE_RES + 1
	var idx_a := iz * row + ix
	var idx_b := idx_a + 1
	var idx_c := idx_a + row
	var idx_d := idx_c + 1
	var ha := _height_cache[idx_a]
	var hb := _height_cache[idx_b]
	var hc := _height_cache[idx_c]
	var hd := _height_cache[idx_d]
	if u + v <= 1.0:
		return ha * (1.0 - u - v) + hb * u + hc * v
	return hb * (1.0 - v) + hc * (1.0 - u) + hd * (u + v - 1.0)


func sample_normal(x: float, z: float) -> Vector3:
	var eps := 0.45
	var h_l := sample_height(x - eps, z)
	var h_r := sample_height(x + eps, z)
	var h_d := sample_height(x, z - eps)
	var h_u := sample_height(x, z + eps)
	return Vector3(h_l - h_r, 2.0 * eps, h_d - h_u).normalized()


func get_track_length() -> float:
	return _total_length


func sample_track_pose(dist_m: float, lateral_offset: float = 0.0) -> Transform3D:
	if _pts.is_empty() or _total_length <= 0.1:
		return Transform3D.IDENTITY
	var d := fposmod(dist_m, _total_length)
	var lo := 0
	var hi := _pts.size() - 1
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if _cum_lengths[mid] <= d:
			lo = mid
		else:
			hi = mid - 1
	var seg_start := _cum_lengths[lo]
	var seg_end := _cum_lengths[lo + 1]
	var t := 0.0
	if seg_end > seg_start + 1e-5:
		t = (d - seg_start) / (seg_end - seg_start)

	var a := _pts[lo]
	var b := _pts[(lo + 1) % _pts.size()]
	var dir_xz := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
	var right_xz := Vector3(-dir_xz.z, 0.0, dir_xz.x)
	var center := a.lerp(b, t) + right_xz * lateral_offset

	var h_center := sample_height(center.x, center.z)
	var p_fwd := center + dir_xz * 4.2
	var p_back := center - dir_xz * 4.2
	var p_right := center + right_xz * 1.6
	var p_left := center - right_xz * 1.6

	var pitch := atan2(sample_height(p_fwd.x, p_fwd.z) - sample_height(p_back.x, p_back.z), 8.4)
	var roll := atan2(sample_height(p_right.x, p_right.z) - sample_height(p_left.x, p_left.z), 3.2)
	var yaw := atan2(-dir_xz.x, -dir_xz.z)
	var basis := Basis(Vector3.UP, yaw) * Basis.from_euler(Vector3(pitch, 0.0, roll))
	return Transform3D(basis, Vector3(center.x, h_center, center.z))


func has_line_of_sight(
	from_pos: Vector3,
	to_pos: Vector3,
	car_boxes: Array[Dictionary] = [],
	target_car_idx: int = -1
) -> bool:
	# 1. Check dune/terrain ridge occlusion (0.55m clearance ignores low sand ripples to ground targets)
	const STEPS := 10
	for i in range(1, STEPS):
		var t := float(i) / float(STEPS)
		var p := from_pos.lerp(to_pos, t)
		if p.y < sample_height(p.x, p.z) - 0.55:
			return false

	# 2. Check large rock/gate spherical obstacles
	for obs in _obstacles:
		if _segment_hits_sphere(from_pos, to_pos, obs["center"], obs["radius"]):
			return false

	# 3. Check train wagon hulls (shrink target's own hull slightly so surface nodes stay targetable)
	for box in car_boxes:
		var he: Vector3 = box["half_extents"]
		if int(box["car_index"]) == target_car_idx:
			he = (he - Vector3(0.45, 0.45, 0.45)).max(Vector3(0.4, 0.4, 0.4))
		if _segment_hits_obb(from_pos, to_pos, box["inv_xform"], he):
			return false

	return true


func _segment_hits_sphere(a: Vector3, b: Vector3, c: Vector3, r: float) -> bool:
	var ab := b - a
	var ab2 := ab.length_squared()
	if ab2 < 1e-6:
		return false
	var t := clampf((c - a).dot(ab) / ab2, 0.0, 1.0)
	var closest := a + ab * t
	return closest.distance_squared_to(c) <= r * r


func _segment_hits_obb(a: Vector3, b: Vector3, inv_xform: Transform3D, he: Vector3) -> bool:
	var la := inv_xform * a
	var lb := inv_xform * b
	var d := lb - la
	var t_min := 0.0
	var t_max := 1.0
	for axis in 3:
		if absf(d[axis]) < 1e-6:
			if la[axis] < -he[axis] or la[axis] > he[axis]:
				return false
		else:
			var inv_d := 1.0 / d[axis]
			var t1 := (-he[axis] - la[axis]) * inv_d
			var t2 := (he[axis] - la[axis]) * inv_d
			if t1 > t2:
				var tmp := t1
				t1 = t2
				t2 = tmp
			t_min = maxf(t_min, t1)
			t_max = minf(t_max, t2)
			if t_min > t_max:
				return false
	return true


func update_dust(delta: float, rig: BuggyRig, speed: float) -> void:
	if _dust_mm == null or rig == null or not rig.wheel_spin.has("rl") or not rig.wheel_spin.has("rr"):
		return
	var mm := _dust_mm.multimesh
	var abs_spd := absf(speed)
	var emit := abs_spd > 1.2
	var backward := rig.global_transform.basis.z.normalized()
	if speed < 0.0:
		backward = -backward

	var rear_l: Vector3 = (rig.wheel_spin["rl"] as Node3D).global_position
	var rear_r: Vector3 = (rig.wheel_spin["rr"] as Node3D).global_position

	for i in _dust_life.size():
		_dust_life[i] += delta * (1.1 + abs_spd * 0.12)
		if _dust_life[i] >= 1.0:
			if emit:
				_dust_life[i] = fmod(_dust_life[i], 1.0)
				var base := rear_l if (i % 2 == 0) else rear_r
				_dust_pos[i] = Vector3(
					base.x + _rng.randf_range(-0.22, 0.22),
					sample_height(base.x, base.z) + 0.14,
					base.z + _rng.randf_range(-0.22, 0.22)
				)
				_dust_vel[i] = backward * (1.2 + abs_spd * 0.16) + Vector3(
					_rng.randf_range(-0.55, 0.55),
					_rng.randf_range(0.25, 0.65),
					_rng.randf_range(-0.55, 0.55)
				)
			else:
				_dust_life[i] = 1.0
				mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -100, 0)))
				continue

		_dust_pos[i] += _dust_vel[i] * delta
		_dust_vel[i] *= maxf(0.0, 1.0 - 2.2 * delta)
		var life := _dust_life[i]
		var s := sin(life * PI) * (0.35 + minf(abs_spd, 20.0) * 0.03)
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * s), _dust_pos[i]))


func _build_track_curve() -> void:
	_seg_cells.resize(GRID_DIM * GRID_DIM)
	_seg_cells.fill(null)
	_shortcut_cells.resize(GRID_DIM * GRID_DIM)
	_shortcut_cells.fill(null)
	_road_a.clear()
	_road_b.clear()
	_road_ya.clear()
	_road_yb.clear()
	_shortcut_a.clear()
	_shortcut_b.clear()
	_road_polylines.clear()
	_near_road_cell.resize(GRID_DIM * GRID_DIM)
	_near_road_cell.fill(0)

	for road: Dictionary in WorldRules.get_road_network():
		var pts2: Array = road["points"]
		var closed := bool(road.get("closed", false))
		var on_track := bool(road.get("on_track", true))
		var kind := String(road.get("kind", WorldRules.ROAD_KIND_BRANCH))
		var bake_step := 8.0 if kind == WorldRules.ROAD_KIND_RING else 10.0
		var baked := _bake_road_polyline(pts2, closed, bake_step)
		if String(road.get("id", "")) == "valley_ring":
			_pts = baked
			_build_ring_lengths()

		var poly2 := PackedVector2Array()
		for p in baked:
			poly2.append(Vector2(p.x, p.z))
		_road_polylines.append({
			"id": String(road.get("id", "")),
			"kind": kind,
			"closed": closed,
			"on_track": on_track,
			"points": poly2,
		})

		if on_track:
			_append_road_segments(baked, closed, _road_a, _road_b, _road_ya, _road_yb, _seg_cells, 1)
		else:
			var dummy_ya := PackedFloat32Array()
			var dummy_yb := PackedFloat32Array()
			_append_road_segments(baked, closed, _shortcut_a, _shortcut_b, dummy_ya, dummy_yb, _shortcut_cells, 2)


func _bake_road_polyline(pts2: Array, closed: bool, bake_interval: float) -> PackedVector3Array:
	var curve := Curve3D.new()
	curve.closed = closed
	var count := pts2.size()
	for i in count:
		var cur2 := pts2[i] as Vector2
		var cur := Vector3(cur2.x, _road_waypoint_y(cur2), cur2.y)
		if count < 3 or (not closed and (i == 0 or i == count - 1)):
			curve.add_point(cur)
			continue
		var prev2 := pts2[(i - 1 + count) % count] as Vector2
		var nxt2 := pts2[(i + 1) % count] as Vector2
		var prev := Vector3(prev2.x, _road_waypoint_y(prev2), prev2.y)
		var nxt := Vector3(nxt2.x, _road_waypoint_y(nxt2), nxt2.y)
		var tangent := (nxt - prev).normalized()
		var span := minf(cur.distance_to(prev), cur.distance_to(nxt)) * 0.28
		curve.add_point(cur, -tangent * span, tangent * span)

	curve.bake_interval = bake_interval
	var baked := curve.get_baked_points()
	if closed and baked.size() > 1 and baked[0].distance_to(baked[baked.size() - 1]) < 0.1:
		baked.resize(baked.size() - 1)
	return baked


func _road_waypoint_y(p: Vector2) -> float:
	if p.length() < 90.0:
		return 0.0
	return clampf(_desert_dune_height(p.x, p.y) * 0.35, -0.6, 1.2)


func _build_ring_lengths() -> void:
	_cum_lengths.resize(_pts.size() + 1)
	_cum_lengths[0] = 0.0
	for i in _pts.size():
		var a := _pts[i]
		var b := _pts[(i + 1) % _pts.size()]
		var seg_len := Vector2(b.x - a.x, b.z - a.z).length()
		_cum_lengths[i + 1] = _cum_lengths[i] + seg_len
	_total_length = _cum_lengths[_pts.size()]


func _append_road_segments(
	baked: PackedVector3Array,
	closed: bool,
	seg_a: PackedVector2Array,
	seg_b: PackedVector2Array,
	seg_ya: PackedFloat32Array,
	seg_yb: PackedFloat32Array,
	cell_grid: Array,
	cell_bit: int
) -> void:
	var seg_count := baked.size() if closed else maxi(0, baked.size() - 1)
	for i in seg_count:
		var a3 := baked[i]
		var b3 := baked[(i + 1) % baked.size()]
		var idx := seg_a.size()
		seg_a.append(Vector2(a3.x, a3.z))
		seg_b.append(Vector2(b3.x, b3.z))
		seg_ya.append(a3.y)
		seg_yb.append(b3.y)
		var min_x := floori((minf(a3.x, b3.x) + HALF_WORLD) / CELL_SIZE)
		var max_x := floori((maxf(a3.x, b3.x) + HALF_WORLD) / CELL_SIZE)
		var min_z := floori((minf(a3.z, b3.z) + HALF_WORLD) / CELL_SIZE)
		var max_z := floori((maxf(a3.z, b3.z) + HALF_WORLD) / CELL_SIZE)
		for cz in range(maxi(0, min_z), mini(GRID_DIM - 1, max_z) + 1):
			for cx in range(maxi(0, min_x), mini(GRID_DIM - 1, max_x) + 1):
				var key := cz * GRID_DIM + cx
				var arr: PackedInt32Array = PackedInt32Array() if cell_grid[key] == null else cell_grid[key]
				arr.append(idx)
				cell_grid[key] = arr
		for cz in range(maxi(0, min_z - 1), mini(GRID_DIM - 1, max_z + 1) + 1):
			for cx in range(maxi(0, min_x - 1), mini(GRID_DIM - 1, max_x + 1) + 1):
				var mask_key := cz * GRID_DIM + cx
				_near_road_cell[mask_key] = _near_road_cell[mask_key] | cell_bit


func _closest_track_info(x: float, z: float) -> Dictionary:
	var raw := _closest_track_raw(x, z)
	if raw.x >= 98.9:
		return {"dist": 99.0, "y": _desert_dune_height(x, z)}
	return {"dist": raw.x, "y": raw.y}


func _closest_track_raw(x: float, z: float) -> Vector2:
	return _closest_segment_in_cells(x, z, _seg_cells, _road_a, _road_b, _road_ya, _road_yb, 1)


func _closest_shortcut_dist(x: float, z: float) -> float:
	return _closest_segment_in_cells(x, z, _shortcut_cells, _shortcut_a, _shortcut_b, PackedFloat32Array(), PackedFloat32Array(), 2).x


func _closest_segment_in_cells(
	x: float,
	z: float,
	cell_grid: Array,
	seg_a: PackedVector2Array,
	seg_b: PackedVector2Array,
	seg_ya: PackedFloat32Array,
	seg_yb: PackedFloat32Array,
	cell_bit: int
) -> Vector2:
	var cx := clampi(floori((x + HALF_WORLD) / CELL_SIZE), 0, GRID_DIM - 1)
	var cz := clampi(floori((z + HALF_WORLD) / CELL_SIZE), 0, GRID_DIM - 1)
	if (_near_road_cell[cz * GRID_DIM + cx] & cell_bit) == 0:
		return Vector2(99.0, 0.0)
	var best_d2 := 1e12
	var best_y := 0.0
	var tested_any := false
	var has_y := not seg_ya.is_empty()
	var z0 := maxi(0, cz - 1)
	var z1 := mini(GRID_DIM - 1, cz + 1)
	var x0 := maxi(0, cx - 1)
	var x1 := mini(GRID_DIM - 1, cx + 1)

	for gz in range(z0, z1 + 1):
		var row_off := gz * GRID_DIM
		for gx in range(x0, x1 + 1):
			var cell_val: Variant = cell_grid[row_off + gx]
			if cell_val == null:
				continue
			var segs := cell_val as PackedInt32Array
			for idx in segs:
				tested_any = true
				var a := seg_a[idx]
				var b := seg_b[idx]
				var abx := b.x - a.x
				var abz := b.y - a.y
				var ab2 := abx * abx + abz * abz
				var t := 0.0
				if ab2 > 1e-6:
					t = clampf(((x - a.x) * abx + (z - a.y) * abz) / ab2, 0.0, 1.0)
				var px := a.x + abx * t
				var pz := a.y + abz * t
				var d2 := (x - px) * (x - px) + (z - pz) * (z - pz)
				if d2 < best_d2:
					best_d2 = d2
					if has_y:
						best_y = lerpf(seg_ya[idx], seg_yb[idx], t)

	if not tested_any:
		return Vector2(99.0, 0.0)
	return Vector2(sqrt(best_d2), best_y)


func _desert_dune_height(x: float, z: float) -> float:
	return WorldRules.terrain_height_at(x, z)


## Precomputes a 1024x1024 terrain height grid once at startup so runtime queries never re-eval noise.
func _build_height_cache() -> void:
	var row := HEIGHT_CACHE_RES + 1
	_height_cache.resize(row * row)
	_track_dist_cache.resize(row * row)
	var step := WORLD_SIZE / float(HEIGHT_CACHE_RES)
	var vi := 0
	for iz in row:
		var z := -HALF_WORLD + float(iz) * step
		var cz := clampi(floori((z + HALF_WORLD) / CELL_SIZE), 0, GRID_DIM - 1)
		var row_off := cz * GRID_DIM
		for ix in row:
			var x := -HALF_WORLD + float(ix) * step
			var cx := clampi(floori((x + HALF_WORLD) / CELL_SIZE), 0, GRID_DIM - 1)
			if (_near_road_cell[row_off + cx] & 1) != 0:
				var info := _closest_track_raw(x, z)
				_track_dist_cache[vi] = info.x
				_height_cache[vi] = _blend_track_and_dune_height(x, z, info.x, info.y)
			else:
				_track_dist_cache[vi] = 99.0
				_height_cache[vi] = _desert_dune_height(x, z)
			vi += 1


func _build_terrain_mesh() -> void:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _create_sand_texture()
	var uv_scale := 52.0 * (WORLD_SIZE / 380.0)
	mat.uv1_scale = Vector3(uv_scale, uv_scale, 1.0)
	mat.roughness = 0.96
	mat.metallic = 0.0

	var palette := PackedColorArray([
		Color.html("#9e7a4b").srgb_to_linear(),
		Color.html("#72522d").srgb_to_linear(),
		Color.html("#c4a26e").srgb_to_linear(),
		Color.html("#d6b883").srgb_to_linear(),
		Color.html("#e3dfd2").srgb_to_linear(),
		Color.html("#aa6f46").srgb_to_linear(),
		Color.html("#7d482b").srgb_to_linear(),
	])

	var chunk_quads := int(float(GRID_RES) / float(CHUNK_GRID))
	var chunk_row := chunk_quads + 1
	var indices := PackedInt32Array()
	indices.resize(chunk_quads * chunk_quads * 6)
	var ii := 0
	for cz_i in chunk_quads:
		for cx_i in chunk_quads:
			var a := cz_i * chunk_row + cx_i
			var b := a + 1
			var c := a + chunk_row
			var d := c + 1
			indices[ii] = a
			indices[ii + 1] = b
			indices[ii + 2] = c
			indices[ii + 3] = b
			indices[ii + 4] = d
			indices[ii + 5] = c
			ii += 6

	for chunk_z in CHUNK_GRID:
		for chunk_x in CHUNK_GRID:
			_build_terrain_chunk(chunk_x, chunk_z, chunk_quads, indices, mat, palette)
	_track_dist_cache.clear()


func _build_terrain_chunk(
	chunk_x: int,
	chunk_z: int,
	chunk_quads: int,
	indices: PackedInt32Array,
	mat: StandardMaterial3D,
	palette: PackedColorArray
) -> void:
	var step := WORLD_SIZE / float(GRID_RES)
	var cache_row := HEIGHT_CACHE_RES + 1
	var cache_stride := int(float(HEIGHT_CACHE_RES) / float(GRID_RES))
	var exact_stride := (HEIGHT_CACHE_RES % GRID_RES) == 0
	var two_cache_step := 2.0 * (WORLD_SIZE / float(HEIGHT_CACHE_RES))
	var chunk_row := chunk_quads + 1
	var chunk_vcount := chunk_row * chunk_row
	var ix_start := chunk_x * chunk_quads
	var iz_start := chunk_z * chunk_quads

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	verts.resize(chunk_vcount)
	norms.resize(chunk_vcount)
	cols.resize(chunk_vcount)
	uvs.resize(chunk_vcount)

	var vi := 0
	for lz in chunk_row:
		var iz := iz_start + lz
		var z := -HALF_WORLD + float(iz) * step
		var v_coord := float(iz) / float(GRID_RES)
		var cz := clampi(floori((z + HALF_WORLD) / CELL_SIZE), 0, GRID_DIM - 1)
		var row_off := cz * GRID_DIM
		for lx in chunk_row:
			var ix := ix_start + lx
			var x := -HALF_WORLD + float(ix) * step
			var y := 0.0
			var d := 99.0
			if exact_stride:
				var cix := ix * cache_stride
				var ciz := iz * cache_stride
				var c_idx := ciz * cache_row + cix
				y = _height_cache[c_idx]
				d = _track_dist_cache[c_idx]
				var hl := _height_cache[ciz * cache_row + maxi(cix - 1, 0)]
				var hr := _height_cache[ciz * cache_row + mini(cix + 1, HEIGHT_CACHE_RES)]
				var hd := _height_cache[maxi(ciz - 1, 0) * cache_row + cix]
				var hu := _height_cache[mini(ciz + 1, HEIGHT_CACHE_RES) * cache_row + cix]
				norms[vi] = Vector3(hl - hr, two_cache_step, hd - hu).normalized()
			else:
				y = _sample_cached_height(x, z)
				norms[vi] = sample_normal(x, z)
				var cxf := clampi(floori((x + HALF_WORLD) / CELL_SIZE), 0, GRID_DIM - 1)
				if (_near_road_cell[row_off + cxf] & 1) != 0:
					d = _closest_track_raw(x, z).x

			verts[vi] = Vector3(x, y, z)
			uvs[vi] = Vector2(float(ix) / float(GRID_RES), v_coord)
			var cx := clampi(floori((x + HALF_WORLD) / CELL_SIZE), 0, GRID_DIM - 1)
			var shortcut_d := _closest_shortcut_dist(x, z) if (_near_road_cell[row_off + cx] & 2) != 0 else 99.0
			cols[vi] = _terrain_vertex_color(x, z, d, shortcut_d, palette)
			vi += 1

	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)

	var terrain := MeshInstance3D.new()
	terrain.name = "DesertTerrain_%d_%d" % [chunk_x, chunk_z]
	terrain.mesh = mesh
	terrain.material_override = mat
	terrain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(terrain)


func _terrain_vertex_color(x: float, z: float, d: float, shortcut_d: float, palette: PackedColorArray) -> Color:
	var track_col := palette[0]
	var rut_col := palette[1]
	var berm_col := palette[2]
	var dune_col := palette[3]
	var salt_col := palette[4]
	var rock_light_col := palette[5]
	var rock_dark_col := palette[6]

	var rockiness := WorldRules.terrain_zone_rockiness(x, z)
	var rock_w := rockiness if d >= TRACK_HALF_WIDTH + 4.0 else rockiness * smoothstep(TRACK_HALF_WIDTH - 1.5, TRACK_HALF_WIDTH + 4.0, d)
	var rock_patch := WorldRules.terrain_rock_strata_color(x, z, rock_light_col, rock_dark_col, true)
	var ground_base := WorldRules.terrain_biome_tint(x, z, dune_col, salt_col, rock_patch, rock_w, true)
	if shortcut_d < 4.8:
		var trail_w := 1.0 - smoothstep(1.2, 4.8, shortcut_d)
		ground_base = ground_base.lerp(track_col, trail_w * 0.44)

	var c := ground_base
	if d < TRACK_HALF_WIDTH + 5.0:
		var rut := exp(-pow((d - 1.55) * 1.45, 2.0))
		var road := track_col.lerp(rock_patch, rockiness * 0.45).lerp(rut_col, rut * 0.85)
		var edge := smoothstep(TRACK_HALF_WIDTH - 1.0, TRACK_HALF_WIDTH + 0.8, d)
		var outer := smoothstep(TRACK_HALF_WIDTH + 0.8, TRACK_HALF_WIDTH + 4.8, d)
		c = road.lerp(berm_col.lerp(rock_patch, rockiness * 0.55), edge).lerp(ground_base, outer)

	var grain := (sin(x * 0.73 + z * 0.41) + cos(x * 0.37 - z * 0.83)) * 0.014
	return Color(
		clampf(c.r + grain, 0.0, 1.0),
		clampf(c.g + grain * 0.85, 0.0, 1.0),
		clampf(c.b + grain * 0.65, 0.0, 1.0)
	)


func _create_sand_texture() -> ImageTexture:
	var size := 128
	var buf := PackedByteArray()
	buf.resize(size * size * 3)
	var ptr := 0
	for y in size:
		var vy := float(y) / float(size) * TAU
		for x in size:
			var vx := float(x) / float(size) * TAU
			var ripple := sin(vy * 6.0 + sin(vx * 2.0 + vy * 1.0) * 0.9) * 0.045
			var speckle := (_rng.randf() - 0.5) * 0.08
			var val := clampi(roundi((0.94 + ripple + speckle) * 255.0), 180, 255)
			buf[ptr] = val
			buf[ptr + 1] = clampi(val - 4, 175, 255)
			buf[ptr + 2] = clampi(val - 10, 165, 255)
			ptr += 3
	var img := Image.create_from_data(size, size, false, Image.FORMAT_RGB8, buf)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _load_mesh_packs() -> void:
	_vcol_mat = StandardMaterial3D.new()
	_vcol_mat.vertex_color_use_as_albedo = true
	_vcol_mat.roughness = 0.92
	_vcol_mat.metallic = 0.02
	_vcol_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var glow_shader := load("res://shaders/town_glow.gdshader") as Shader
	if glow_shader != null:
		_town_glow_mat = ShaderMaterial.new()
		_town_glow_mat.shader = glow_shader
		_town_glow_mat.set_shader_parameter("glow_energy", 0.0)

	_prop_meshes = _extract_glb_meshes(DESERT_PROPS_PATH)
	_landmark_meshes = _extract_glb_meshes(LANDMARKS_PATH)
	_lore_meshes = _extract_glb_meshes(LORE_PROPS_PATH)
	_canyon_meshes = _extract_glb_meshes(CANYON_PROPS_PATH)
	_mine_meshes = _extract_glb_meshes(GEOTEC_MINE_PATH)
	_quarry_meshes = _extract_glb_meshes(QUARRY_NEST_PATH)
	_cattle_meshes = _extract_glb_meshes(RANCH_CATTLE_PATH)
	_town_meshes = _extract_glb_meshes(TOWN_PROPS_PATH)
	_cactus_meshes = _extract_glb_meshes(DESERT_CACTUS_PATH)
	_decor_meshes = _extract_glb_meshes(DESERT_DECOR_PATH)


func _extract_glb_meshes(path: String) -> Dictionary:
	var out: Dictionary = {}
	var packed := load(path) as PackedScene
	if packed == null:
		push_warning("DesertTrack: missing model pack %s" % path)
		return out
	var root_node := packed.instantiate()
	for node in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi != null and mi.mesh != null:
			out[String(mi.name)] = mi.mesh
	root_node.free()
	return out


func _build_quiet_tunnel() -> void:
	var a2 := WorldRules.MINE_TUNNEL_A_XZ
	var b2 := WorldRules.MINE_TUNNEL_B_XZ
	var delta := b2 - a2
	var length := delta.length()
	if length < 10.0:
		return
	var dir2 := delta / length
	var yaw := atan2(-dir2.x, -dir2.y)
	var half_w := WorldRules.MINE_TUNNEL_HALF_WIDTH
	var wall_offset := half_w + 0.9
	var perp2 := Vector2(-dir2.y, dir2.x)
	var basis_y := Basis(Vector3.UP, yaw)

	var trim_mat := StandardMaterial3D.new()
	trim_mat.albedo_color = Color(0.95, 0.72, 0.28)
	trim_mat.emission_enabled = true
	trim_mat.emission = Color(1.0, 0.68, 0.22)
	trim_mat.emission_energy_multiplier = 1.8

	var beacon_mesh := BoxMesh.new()
	beacon_mesh.size = Vector3(0.22, 0.28, 0.56)
	var beacon_xforms: Array[Transform3D] = []

	var step_len := 14.0
	var count := maxi(1, roundi(length / step_len))
	var bay_mesh := get_world_pack_mesh("mine", "TunnelGalleryBay")
	var portal_mesh := get_world_pack_mesh("mine", "TunnelPortal")
	var sign_mesh := get_world_pack_mesh("mine", "TunnelWarningSign")
	var cart_mesh := get_world_pack_mesh("mine", "TunnelMineCart")
	var bumper_mesh := get_world_pack_mesh("mine", "TunnelBumper")

	if bay_mesh != null:
		var bay_xforms: Array[Transform3D] = []
		for i in count:
			var t := (float(i) + 0.5) / float(count)
			var p2 := a2.lerp(b2, t)
			var y := sample_height(p2.x, p2.y)
			bay_xforms.append(Transform3D(basis_y, Vector3(p2.x, y - 0.04, p2.y)))
			if i % 2 == 0:
				var bl := p2 - perp2 * (half_w + 0.08)
				var br := p2 + perp2 * (half_w + 0.08)
				beacon_xforms.append(Transform3D(basis_y, Vector3(bl.x, y + 3.85, bl.y)))
				beacon_xforms.append(Transform3D(basis_y, Vector3(br.x, y + 3.85, br.y)))
		_add_multimesh("MineTunnelGallery", bay_mesh, _vcol_mat, bay_xforms, true)
		_add_multimesh("MineTunnelLights", beacon_mesh, trim_mat, beacon_xforms, false)
	else:
		var stone_mat := StandardMaterial3D.new()
		stone_mat.albedo_color = Color(0.28, 0.23, 0.20)
		stone_mat.roughness = 0.96
		var wall_mesh := BoxMesh.new()
		wall_mesh.size = Vector3(1.8, 7.0, 14.2)
		var roof_mesh := BoxMesh.new()
		roof_mesh.size = Vector3(wall_offset * 2.0 + 1.8, 1.4, 14.2)
		var wall_xforms: Array[Transform3D] = []
		var roof_xforms: Array[Transform3D] = []
		for i in count:
			var t := (float(i) + 0.5) / float(count)
			var p2 := a2.lerp(b2, t)
			var y := sample_height(p2.x, p2.y)
			var lp := p2 - perp2 * wall_offset
			var rp := p2 + perp2 * wall_offset
			wall_xforms.append(Transform3D(basis_y, Vector3(lp.x, y + 3.2, lp.y)))
			wall_xforms.append(Transform3D(basis_y, Vector3(rp.x, y + 3.2, rp.y)))
			roof_xforms.append(Transform3D(basis_y, Vector3(p2.x, y + 7.1, p2.y)))
			if i % 3 == 0:
				var bl := p2 - perp2 * (half_w + 0.05)
				var br := p2 + perp2 * (half_w + 0.05)
				beacon_xforms.append(Transform3D(basis_y, Vector3(bl.x, y + 3.8, bl.y)))
				beacon_xforms.append(Transform3D(basis_y, Vector3(br.x, y + 3.8, br.y)))
		_add_multimesh("MineTunnelWalls", wall_mesh, stone_mat, wall_xforms, true)
		_add_multimesh("MineTunnelRoof", roof_mesh, stone_mat, roof_xforms, true)
		_add_multimesh("MineTunnelLights", beacon_mesh, trim_mat, beacon_xforms, false)

	for mouth_cfg: Array in [
		[a2, yaw, -1.0, "East"],
		[b2, yaw + PI, 1.0, "West"],
	]:
		var mp := mouth_cfg[0] as Vector2
		var myaw := float(mouth_cfg[1])
		var out_sign := float(mouth_cfg[2])
		var tag := String(mouth_cfg[3])
		var out_dir := dir2 * out_sign
		var side_vec := perp2 * out_sign
		var my := sample_height(mp.x, mp.y)
		if portal_mesh != null:
			_spawn_tunnel_prop("TunnelPortal" + tag, portal_mesh, Vector3(mp.x, my - 0.04, mp.y), myaw)
			_add_hub_light(self, "TunnelPortalGlow" + tag, Vector3(mp.x + out_dir.x * 3.5, my + 5.8, mp.y + out_dir.y * 3.5), Color(1.0, 0.72, 0.28), 24.0, 1.75)
			var cheek_fwd := mp - out_dir * 1.4
			for s_side: float in [-1.0, 1.0]:
				var pier := cheek_fwd + perp2 * (s_side * 7.85)
				_driving_colliders.append(CollisionRules.make_circle(pier.x, pier.y, 1.35, false, 0))
		if sign_mesh != null:
			var sp := mp + out_dir * 13.5 - side_vec * 7.6
			_spawn_tunnel_prop("TunnelSign" + tag, sign_mesh, Vector3(sp.x, sample_footprint_min_y(sp.x, sp.y, 0.6) - 0.04, sp.y), myaw)
			_driving_colliders.append(CollisionRules.make_circle(sp.x, sp.y, 0.85, false, 0))
		if bumper_mesh != null:
			for s_side: float in [-1.0, 1.0]:
				var bp := mp + out_dir * 5.2 + perp2 * (s_side * 7.4)
				_spawn_tunnel_prop("TunnelBumper" + tag, bumper_mesh, Vector3(bp.x, sample_height(bp.x, bp.y) - 0.04, bp.y), myaw)
				_driving_colliders.append(CollisionRules.make_circle(bp.x, bp.y, 1.15, false, 0))

	if cart_mesh != null:
		var inner_cart_p := a2.lerp(b2, 0.25) + perp2 * 5.35
		_spawn_tunnel_prop("TunnelMineCartInner", cart_mesh, Vector3(inner_cart_p.x, sample_height(inner_cart_p.x, inner_cart_p.y) - 0.02, inner_cart_p.y), yaw + 0.14)
		_driving_colliders.append(CollisionRules.make_circle(inner_cart_p.x, inner_cart_p.y, 0.90, false, 0))
		var outer_cart_p := b2 - perp2 * 10.0 + dir2 * 4.0
		_spawn_tunnel_prop("TunnelMineCartOuter", cart_mesh, Vector3(outer_cart_p.x, sample_height(outer_cart_p.x, outer_cart_p.y) - 0.02, outer_cart_p.y), yaw - 0.42)
		_driving_colliders.append(CollisionRules.make_circle(outer_cart_p.x, outer_cart_p.y, 1.05, false, 0))

	var mid := (a2 + b2) * 0.5
	var left_mid := mid - perp2 * wall_offset
	var right_mid := mid + perp2 * wall_offset
	_driving_colliders.append(CollisionRules.make_obb(left_mid.x, left_mid.y, 0.95, length * 0.5, yaw, false, 0))
	_driving_colliders.append(CollisionRules.make_obb(right_mid.x, right_mid.y, 0.95, length * 0.5, yaw, false, 0))


func _spawn_tunnel_prop(prop_name: String, prop_mesh: Mesh, pos: Vector3, yaw: float) -> void:
	var mi := MeshInstance3D.new()
	mi.name = prop_name
	mi.mesh = prop_mesh
	mi.material_override = _vcol_mat
	mi.position = pos
	mi.rotation.y = yaw
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mi)


func _build_roadside_poles() -> void:
	var pole_mesh := get_prop_mesh("PowerPole")
	if pole_mesh == null:
		return

	var pole_xforms: Array[Transform3D] = []
	var clear_spots := WorldRules.get_zone_clear_spots()
	var avoid_pts := _billboard_and_sign_spots()
	var accum_dist := 0.0
	var next_mark := 26.0
	var step_dist := 85.0

	for i in _pts.size():
		var a := _pts[i]
		var b := _pts[(i + 1) % _pts.size()]
		accum_dist += a.distance_to(b)
		if accum_dist < next_mark:
			continue
		next_mark += step_dist
		var dir := (b - a).normalized()
		var right := Vector3(-dir.z, 0.0, dir.x).normalized()
		var p := a + right * (TRACK_HALF_WIDTH + 3.8)
		var p2 := Vector2(p.x, p.z)
		if absf(p.x) < 16.0 and p.z > -32.0 and p.z < 24.0:
			continue
		if _near_any(p2, clear_spots, 6.0) or _near_any(p2, avoid_pts, 4.0) or WorldRules.is_in_quiet_tunnel(p.x, p.z):
			continue
		p.y = sample_footprint_min_y(p.x, p.z, 0.35) - 0.05
		var lean := Basis.from_euler(Vector3(_rng.randf_range(-0.04, 0.04), atan2(dir.x, dir.z), _rng.randf_range(-0.05, 0.05)))
		pole_xforms.append(Transform3D(lean, p))
		_obstacles.append({"center": p + Vector3(0.0, 1.5, 0.0), "radius": 0.35})
		_driving_colliders.append(CollisionRules.make_circle(p.x, p.z, 0.38))

	_add_multimesh("DesertPowerPoles", pole_mesh, _vcol_mat, pole_xforms, true, 540.0)


func _build_desert_props() -> void:
	var rock_a := get_prop_mesh("RockBoulderA")
	var rock_b := get_prop_mesh("RockBoulderB")
	var joshua := get_prop_mesh("JoshuaTree")
	var shrub := get_prop_mesh("DesertShrub")

	var clear_spots := WorldRules.get_zone_clear_spots()
	var cactus_avoid := _billboard_and_sign_spots()
	for d: Dictionary in WorldRules.get_zonal_desert_decor():
		cactus_avoid.append({"pos": d["pos"] as Vector2, "radius": 6.5})
	var prop_clear := clear_spots.duplicate()
	prop_clear.append_array(cactus_avoid)

	var rock_a_xf := _scatter_desert(320, 9.5, 0.65, 1.75, prop_clear, 0.0, 1.15, true, false, 1840.0)
	rock_a_xf.append_array(_scatter_desert(40, 8.8, 0.65, 1.65, prop_clear, 0.0, 1.15, true, false, 180.0))
	var rock_b_xf := _scatter_desert(220, 10.2, 0.70, 1.85, prop_clear, 0.0, 1.25, true, true, 1840.0)
	rock_b_xf.append_array(_scatter_desert(28, 9.6, 0.70, 1.75, prop_clear, 0.0, 1.25, true, true, 180.0))
	_append_zonal_rock_accents(rock_a_xf, rock_b_xf, clear_spots)
	var joshua_xf := _scatter_desert(200, 9.2, 0.85, 1.40, prop_clear, 1.5, 0.36, false, false, 1840.0)
	joshua_xf.append_array(_scatter_desert(26, 9.2, 0.85, 1.35, prop_clear, 1.5, 0.36, false, false, 180.0))
	var shrub_xf := _scatter_desert(520, 7.2, 0.75, 1.60, prop_clear, -3.5, 0.0, false, false, 1840.0)
	shrub_xf.append_array(_scatter_desert(75, 7.2, 0.75, 1.55, prop_clear, -3.5, 0.0, false, false, 180.0))

	var cactus_tall := get_world_pack_mesh("cactus", "CactusSaguaroTall")
	var cactus_arm := get_world_pack_mesh("cactus", "CactusSaguaroArm")
	var cactus_barrel := get_world_pack_mesh("cactus", "CactusBarrel")

	if rock_a != null:
		_add_multimesh("DesertRocksA", rock_a, _vcol_mat, rock_a_xf, true, 620.0)
	if rock_b != null:
		_add_multimesh("DesertRocksB", rock_b, _vcol_mat, rock_b_xf, true, 620.0)
	if joshua != null:
		_add_multimesh("DesertJoshuaTrees", joshua, _vcol_mat, joshua_xf, true, 560.0)
	if shrub != null:
		_add_multimesh("DesertShrubs", shrub, _vcol_mat, shrub_xf, false, 340.0)

	var tall_xf := _scatter_cacti(55, 0.85, 1.25, false, true, cactus_avoid)
	var arm_xf := _scatter_cacti(45, 0.90, 1.30, false, true, cactus_avoid)
	var barrel_xf := _scatter_cacti(70, 0.75, 1.15, true, false, cactus_avoid)
	_append_cactus_clusters(tall_xf, arm_xf, barrel_xf, clear_spots, cactus_avoid)
	if cactus_tall != null:
		_add_multimesh("DesertCactiSaguaroTall", cactus_tall, _vcol_mat, tall_xf, true, 520.0)
	if cactus_arm != null:
		_add_multimesh("DesertCactiSaguaroArm", cactus_arm, _vcol_mat, arm_xf, true, 520.0)
	if cactus_barrel != null:
		_add_multimesh("DesertCactiBarrel", cactus_barrel, _vcol_mat, barrel_xf, false, 290.0)
	_build_ranch_flora()


func _build_ranch_flora() -> void:
	var tuft := get_prop_mesh("PastureTuft")
	var sage := get_prop_mesh("SageBrush")
	if tuft == null and sage == null:
		return

	var gate := WorldRules.ZONE_RANCH_XZ
	var keep_clear: Array[Dictionary] = [
		{"pos": gate, "radius": 7.5},
		{"pos": gate + Vector2(-19.5, -16.0), "radius": 7.8},
		{"pos": gate + Vector2(-10.8, -22.5), "radius": 3.0},
		{"pos": WorldRules.M1_HAY_SHED_XZ, "radius": 4.2},
		{"pos": WorldRules.M1_WATER_TANK_XZ, "radius": 2.4},
		{"pos": WorldRules.M1_WATER_TROUGH_XZ, "radius": 2.8},
		{"pos": gate + Vector2(-17.8, -34.0), "radius": 2.4},
		{"pos": gate + Vector2(-13.0, -47.5), "radius": 2.4},
		{"pos": WorldRules.M1_VAL_PICKUP_XZ, "radius": 3.4},
		{"pos": WorldRules.M1_VAL_INSPECT_XZ, "radius": 4.8},
		{"pos": gate + Vector2(-11.4, -10.8), "radius": 2.4},
		{"pos": WorldRules.M1_FUNNEL_XZ, "radius": 6.5},
	]
	for cow: Dictionary in WorldRules.get_ranch_cattle_layout(gate):
		keep_clear.append({"pos": cow["pos"] as Vector2, "radius": 1.8})
	if tuft != null:
		var tuft_xf := _scatter_ranch_flora(170, 42.0, 38.0, 0.80, 1.35, 0.35, false, keep_clear)
		tuft_xf.append_array(_scatter_ranch_flora(210, 96.0, 76.0, 0.95, 1.65, 0.14, false, keep_clear))
		_add_multimesh("RanchPastureTufts", tuft, _vcol_mat, tuft_xf, false, 260.0)
	if sage != null:
		var sage_xf := _scatter_ranch_flora(125, 114.0, 96.0, 0.78, 1.48, 0.05, true, keep_clear)
		_add_multimesh("RanchSageBrush", sage, _vcol_mat, sage_xf, false, 310.0)


func _scatter_ranch_flora(
	count: int,
	half_w: float,
	half_d: float,
	s_min: float,
	s_max: float,
	min_pasture: float,
	prefer_outer: bool,
	keep_clear: Array[Dictionary]
) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var center := WorldRules.ZONE_RANCH_XZ + Vector2(6.0, -34.0)
	var tries := 0
	while out.size() < count and tries < count * 16:
		tries += 1
		var x := center.x + _rng.randf_range(-half_w, half_w)
		var z := center.y + _rng.randf_range(-half_d, half_d)
		var pasture := WorldRules.ranch_pasture_intensity(x, z)
		if pasture < min_pasture:
			continue
		if prefer_outer and pasture > 0.82 and _rng.randf() > 0.25:
			continue
		if track_distance(x, z) < 7.2 or _near_any(Vector2(x, z), keep_clear, 0.0):
			continue
		var s := _rng.randf_range(s_min, s_max)
		var y := sample_height(x, z)
		var norm := sample_normal(x, z)
		var up_dir := Vector3.UP.lerp(norm, 0.28).normalized()
		var yaw := _rng.randf_range(0.0, TAU)
		var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
		var right := up_dir.cross(fwd).normalized()
		if right.length_squared() < 0.001:
			right = Vector3.RIGHT
		var aligned_fwd := right.cross(up_dir).normalized()
		var flora_basis := Basis(right, up_dir, -aligned_fwd).scaled(
			Vector3(s * _rng.randf_range(0.9, 1.15), s * _rng.randf_range(0.85, 1.25), s * _rng.randf_range(0.9, 1.15))
		)
		out.append(Transform3D(flora_basis, Vector3(x, y - 0.03, z)))
	return out


func _build_horizon_mesas() -> void:
	var mesa_mesh := get_prop_mesh("MesaButte")
	if mesa_mesh == null:
		return

	var mesa_xf: Array[Transform3D] = []
	var clear_spots := WorldRules.get_zone_clear_spots()
	var rim_count := 28
	for i in rim_count:
		var ang := (float(i) / float(rim_count)) * TAU + _rng.randf_range(-0.08, 0.08)
		var r := _rng.randf_range(1720.0, 1920.0)
		var x := cos(ang) * r
		var z := sin(ang) * r
		var sx := _rng.randf_range(3.2, 5.4)
		var sy := _rng.randf_range(2.6, 4.8)
		var sz := _rng.randf_range(3.0, 5.2)
		var y := sample_footprint_min_y(x, z, sx * 3.8, sz * 3.0) - 0.15
		var rot := Basis(Vector3.UP, _rng.randf_range(0.0, TAU)).scaled(Vector3(sx, sy, sz))
		mesa_xf.append(Transform3D(rot, Vector3(x, y, z)))
		_driving_colliders.append(CollisionRules.make_circle(x, z, maxf(sx, sz) * 4.4))

	# Scenic valley landmark buttes safely off road and outside mission fight corridors
	var landmark_buttes: Array[Array] = [
		[Vector2(-150.0, -170.0), Vector3(2.1, 2.2, 1.9), 0.7],
		[Vector2(170.0, -160.0), Vector3(2.2, 2.3, 1.9), -0.9],
		[Vector2(-165.0, 155.0), Vector3(1.9, 1.8, 2.0), 2.1],
		[Vector2(180.0, 165.0), Vector3(2.0, 2.1, 1.8), 1.4],
		[WorldRules.ZONE_CANYON_EAST_XZ + Vector2(85.0, -65.0), Vector3(2.6, 2.8, 2.3), 0.5],
		[WorldRules.ZONE_MINE_XZ + Vector2(-95.0, -75.0), Vector3(2.5, 2.7, 2.4), 1.8],
		[WorldRules.ZONE_NESTS_XZ + Vector2(-115.0, -75.0), Vector3(2.8, 3.0, 2.5), -0.4],
		[WorldRules.ZONE_CANYON_XZ + Vector2(-95.0, 75.0), Vector3(2.5, 2.6, 2.2), 2.4],
	]
	for entry in landmark_buttes:
		var pos2: Vector2 = entry[0]
		if track_distance(pos2.x, pos2.y) < 26.0 or _near_any(pos2, clear_spots, 18.0):
			continue
		var sc: Vector3 = entry[1]
		var yaw: float = float(entry[2])
		var my := sample_footprint_min_y(pos2.x, pos2.y, sc.x * 3.8, sc.z * 3.0) - 0.15
		var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(sc), Vector3(pos2.x, my, pos2.y))
		mesa_xf.append(xf)
		var col_r := maxf(sc.x, sc.z) * 4.2
		_obstacles.append({"center": Vector3(pos2.x, my + sc.y * 3.0, pos2.y), "radius": col_r})
		_driving_colliders.append(CollisionRules.make_circle(pos2.x, pos2.y, col_r))

	_add_multimesh("HorizonMesas", mesa_mesh, _vcol_mat, mesa_xf, false)


func _scatter_desert(
	count: int,
	min_track_dist: float,
	s_min: float,
	s_max: float,
	clear_spots: Array[Dictionary],
	radius_pad: float,
	solid_radius_mult: float,
	is_rock: bool,
	prefer_rock_zone: bool,
	extent: float = 1840.0
) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var tries := 0
	while out.size() < count and tries < count * 12:
		tries += 1
		var x := _rng.randf_range(-extent, extent)
		var z := _rng.randf_range(-extent, extent)
		if track_distance(x, z) < min_track_dist:
			continue
		if _near_any(Vector2(x, z), clear_spots, radius_pad) or WorldRules.is_in_quiet_tunnel(x, z):
			continue
		var rock_zone := WorldRules.terrain_zone_rockiness(x, z)
		if prefer_rock_zone and rock_zone < 0.20 and _rng.randf() > 0.25:
			continue
		var zone_boost := 1.0 + rock_zone * 0.45 if is_rock else 1.0
		var s := _rng.randf_range(s_min, s_max) * zone_boost
		var fp := s * (1.2 if is_rock else 0.55)
		var y := sample_footprint_min_y(x, z, fp)
		var norm := sample_normal(x, z)
		var up_dir := Vector3.UP.lerp(norm, 0.55 if is_rock or solid_radius_mult <= 0.0 else 0.15).normalized()
		var yaw := _rng.randf_range(0.0, TAU)
		var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
		var right := up_dir.cross(fwd).normalized()
		if right.length_squared() < 0.001:
			right = Vector3.RIGHT
		var aligned_fwd := right.cross(up_dir).normalized()
		var xform_basis := Basis(right, up_dir, -aligned_fwd)
		var sy := s * _rng.randf_range(0.85, 1.18)
		xform_basis = xform_basis.scaled(Vector3(s * _rng.randf_range(0.92, 1.16), sy, s * _rng.randf_range(0.92, 1.16)))
		var sink := 0.08 if solid_radius_mult > 0.0 or not is_rock else 0.14
		var pos := Vector3(x, y - sink, z)
		out.append(Transform3D(xform_basis, pos))
		if is_rock and s >= 1.25:
			_obstacles.append({"center": pos + Vector3(0.0, sy * 0.45, 0.0), "radius": sy * 0.72})
		if solid_radius_mult > 0.0:
			_driving_colliders.append(CollisionRules.make_circle(x, z, s * solid_radius_mult))
	return out


func _billboard_and_sign_spots() -> Array[Dictionary]:
	var spots: Array[Dictionary] = [
		{"pos": Vector2(7.2, -16.0), "radius": 8.0},
		{"pos": Vector2(27.0, 22.0), "radius": 8.0},
		{"pos": WorldRules.ZONE_RANCH_XZ + Vector2(12.0, 22.0), "radius": 8.0},
	]
	for bb: Dictionary in WorldRules.get_roadside_billboards():
		spots.append({"pos": bb["pos"] as Vector2, "radius": 7.5})
	return spots


func _build_billboards_and_zonal_decor() -> void:
	var bb_groups: Dictionary = {}
	for bb: Dictionary in WorldRules.get_roadside_billboards():
		var mname := String(bb["mesh"])
		var p2 := bb["pos"] as Vector2
		var byaw := float(bb["yaw"])
		var y := sample_footprint_min_y(p2.x, p2.y, 1.4, 0.7) - 0.05
		var xform := Transform3D(Basis(Vector3.UP, byaw), Vector3(p2.x, y, p2.y))
		if not bb_groups.has(mname):
			var init_arr: Array[Transform3D] = []
			bb_groups[mname] = init_arr
		(bb_groups[mname] as Array[Transform3D]).append(xform)
		_driving_colliders.append(CollisionRules.make_obb(p2.x, p2.y, float(bb["hx"]), float(bb["hz"]), byaw))
		_obstacles.append({"center": Vector3(p2.x, y + 2.4, p2.y), "radius": 2.0})

	for mname: String in bb_groups:
		var bb_mesh := get_world_pack_mesh("decor", mname)
		if bb_mesh != null:
			_add_multimesh("DesertBillboards_%s" % mname, bb_mesh, _vcol_mat, bb_groups[mname] as Array[Transform3D], true, 680.0)

	var decor_groups: Dictionary = {}
	for d: Dictionary in WorldRules.get_zonal_desert_decor():
		var mname := String(d["mesh"])
		var p2 := d["pos"] as Vector2
		var dyaw := float(d["yaw"])
		var sc := float(d["scale"])
		var kind := String(d["kind"])
		var is_dry_wash := (mname == "DesertDryWash")
		var is_skulls := (mname == "DesertSkullBones")
		var fp := 1.4 * sc if kind == "obb" else 0.55
		var y := (sample_height(p2.x, p2.y) - 0.02) if is_dry_wash else ((sample_height(p2.x, p2.y) + 0.01) if is_skulls else (sample_footprint_min_y(p2.x, p2.y, fp) - 0.06))
		var norm := sample_normal(p2.x, p2.y)
		var align_w := 0.78 if mname == "DesertDryWash" else (0.55 if mname == "DesertSkullBones" else 0.22)
		var up_dir := Vector3.UP.lerp(norm, align_w).normalized()
		var fwd := Vector3(-sin(dyaw), 0.0, -cos(dyaw))
		var right := up_dir.cross(fwd).normalized()
		if right.length_squared() < 0.001:
			right = Vector3.RIGHT
		var aligned_fwd := right.cross(up_dir).normalized()
		var b := Basis(right, up_dir, -aligned_fwd).scaled(Vector3.ONE * sc)
		if not decor_groups.has(mname):
			var init_d: Array[Transform3D] = []
			decor_groups[mname] = init_d
		(decor_groups[mname] as Array[Transform3D]).append(Transform3D(b, Vector3(p2.x, y, p2.y)))

		if kind == "circle":
			var cr := float(d["r"]) * sc
			_driving_colliders.append(CollisionRules.make_circle(p2.x, p2.y, cr))
			_obstacles.append({"center": Vector3(p2.x, y + 1.0, p2.y), "radius": maxf(cr, 0.45)})
		elif kind == "obb":
			var hx := float(d["hx"]) * sc
			var hz := float(d["hz"]) * sc
			_driving_colliders.append(CollisionRules.make_obb(p2.x, p2.y, hx, hz, dyaw))
			_obstacles.append({"center": Vector3(p2.x, y + 1.1, p2.y), "radius": maxf(hx, hz)})

	for mname: String in decor_groups:
		var d_mesh := get_world_pack_mesh("decor", mname)
		if d_mesh == null:
			continue
		var is_large := (mname == "DesertAbandonedWreck" or mname == "DesertBrokenPole")
		var d_vis := 580.0 if is_large else 420.0
		_add_multimesh("DesertDecor_%s" % mname, d_mesh, _vcol_mat, decor_groups[mname] as Array[Transform3D], is_large, d_vis)


func _append_zonal_rock_accents(
	rock_a_xf: Array[Transform3D],
	rock_b_xf: Array[Transform3D],
	clear_spots: Array[Dictionary]
) -> void:
	var centers: Array[Dictionary] = [
		{"pos": WorldRules.ZONE_SALT_FLATS_XZ, "r_min": 210.0, "r_max": 360.0, "count": 46, "salt_rim": true},
		{"pos": WorldRules.ZONE_CANYON_XZ, "r_min": 46.0, "r_max": 185.0, "count": 42, "salt_rim": false},
		{"pos": WorldRules.ZONE_CANYON_EAST_XZ, "r_min": 44.0, "r_max": 165.0, "count": 36, "salt_rim": false},
	]
	for zone_cfg: Dictionary in centers:
		var c2 := zone_cfg["pos"] as Vector2
		var r_min := float(zone_cfg["r_min"])
		var r_max := float(zone_cfg["r_max"])
		var target := int(zone_cfg["count"])
		var salt_rim := bool(zone_cfg["salt_rim"])
		var placed := 0
		var tries := 0
		while placed < target and tries < target * 18:
			tries += 1
			var ang := _rng.randf_range(0.0, TAU)
			var dist := _rng.randf_range(r_min, r_max)
			var p2 := c2 + Vector2(cos(ang), sin(ang)) * dist
			if track_distance(p2.x, p2.y) < 12.0 or WorldRules.road_distance_xz(p2.x, p2.y, true) < 11.0:
				continue
			if _near_any(p2, clear_spots, 2.0) or WorldRules.is_in_quiet_tunnel(p2.x, p2.y):
				continue
			if salt_rim:
				var sw := WorldRules.salt_flats_intensity(p2.x, p2.y)
				if sw < 0.05 or sw > 0.36:
					continue
			else:
				if WorldRules.terrain_zone_rockiness(p2.x, p2.y) < 0.40:
					continue
			var norm := sample_normal(p2.x, p2.y)
			if norm.y < 0.72:
				continue
			var s := _rng.randf_range(0.75, 1.85)
			var xform := _prop_ground_transform(p2.x, p2.y, s, 0.52, 0.12)
			if placed % 2 == 0:
				rock_a_xf.append(xform)
			else:
				rock_b_xf.append(xform)
			_obstacles.append({"center": xform.origin + Vector3(0.0, s * 0.45, 0.0), "radius": s * 0.72})
			_driving_colliders.append(CollisionRules.make_circle(p2.x, p2.y, s * 1.15))
			placed += 1


func _prop_ground_transform(x: float, z: float, s: float, norm_blend: float, sink: float) -> Transform3D:
	var y := sample_footprint_min_y(x, z, 0.55 * s)
	var norm := sample_normal(x, z)
	var up_dir := Vector3.UP.lerp(norm, norm_blend).normalized()
	var yaw := _rng.randf_range(0.0, TAU)
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := up_dir.cross(fwd).normalized()
	if right.length_squared() < 0.001:
		right = Vector3.RIGHT
	var aligned_fwd := right.cross(up_dir).normalized()
	var rot_basis := Basis(right, up_dir, -aligned_fwd)
	rot_basis = rot_basis.scaled(Vector3(s, s * _rng.randf_range(0.90, 1.12), s))
	return Transform3D(rot_basis, Vector3(x, y - sink, z))


func _register_cactus_sample(
	x: float,
	z: float,
	s: float,
	is_saguaro: bool,
	target_arr: Array[Transform3D]
) -> void:
	var xform := _prop_ground_transform(x, z, s, 0.18, 0.10)
	target_arr.append(xform)
	if is_saguaro:
		_driving_colliders.append(CollisionRules.make_circle(x, z, maxf(0.44, 0.44 * s)))
		_obstacles.append({"center": xform.origin + Vector3(0.0, 1.8 * s, 0.0), "radius": 0.54 * s})


func _scatter_cacti(
	count: int,
	s_min: float,
	s_max: float,
	prefer_rock: bool,
	is_saguaro: bool,
	avoid_pts: Array[Dictionary]
) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var clear_spots := WorldRules.get_zone_clear_spots()
	var tries := 0
	while out.size() < count and tries < count * 18:
		tries += 1
		var x := _rng.randf_range(-1700.0, 1700.0)
		var z := _rng.randf_range(-1700.0, 1700.0)
		if track_distance(x, z) < 9.5:
			continue
		if WorldRules.is_cactus_excluded(x, z, clear_spots) or _near_any(Vector2(x, z), avoid_pts, 0.0):
			continue
		var rock := WorldRules.terrain_zone_rockiness(x, z)
		if prefer_rock and rock < 0.18 and _rng.randf() > 0.25:
			continue
		var norm := sample_normal(x, z)
		if norm.y < 0.84:
			continue
		var s := _rng.randf_range(s_min, s_max)
		_register_cactus_sample(x, z, s, is_saguaro, out)
	return out


func _append_cactus_clusters(
	tall_xf: Array[Transform3D],
	arm_xf: Array[Transform3D],
	barrel_xf: Array[Transform3D],
	clear_spots: Array[Dictionary],
	avoid_pts: Array[Dictionary]
) -> void:
	var placed_pts: Array[Vector2] = []
	for seed_cfg: Dictionary in WorldRules.get_cactus_cluster_seeds():
		var c2 := seed_cfg["pos"] as Vector2
		var rad := float(seed_cfg["radius"])
		var goal := int(seed_cfg["count"])
		var tall_bias := float(seed_cfg["tall_bias"])
		var spawned := 0
		var tries := 0
		while spawned < goal and tries < goal * 16:
			tries += 1
			var ang := _rng.randf_range(0.0, TAU)
			var dist := _rng.randf_range(1.5, rad)
			var p2 := c2 + Vector2(cos(ang), sin(ang)) * dist
			if track_distance(p2.x, p2.y) < 10.0:
				continue
			if WorldRules.is_cactus_excluded(p2.x, p2.y, clear_spots) or _near_any(p2, avoid_pts, 0.0):
				continue
			if sample_normal(p2.x, p2.y).y < 0.84:
				continue
			var too_close := false
			for prev: Vector2 in placed_pts:
				if p2.distance_to(prev) < 3.2:
					too_close = true
					break
			if too_close:
				continue
			placed_pts.append(p2)
			var roll := _rng.randf()
			if roll < tall_bias * 0.55:
				_register_cactus_sample(p2.x, p2.y, _rng.randf_range(0.92, 1.32), true, tall_xf)
			elif roll < tall_bias:
				_register_cactus_sample(p2.x, p2.y, _rng.randf_range(0.95, 1.36), true, arm_xf)
			else:
				_register_cactus_sample(p2.x, p2.y, _rng.randf_range(0.78, 1.18), false, barrel_xf)
			spawned += 1


func _near_any(p: Vector2, spots: Array[Dictionary], radius_pad: float) -> bool:
	for spot in spots:
		var sp := spot["pos"] as Vector2
		var r := maxf(float(spot.get("radius", 10.0)) + radius_pad, 2.0)
		if p.distance_squared_to(sp) < r * r:
			return true
	return false


func _add_hub_light(
	parent_node: Node3D,
	light_name: String,
	pos: Vector3,
	col: Color,
	omni_range: float,
	energy: float
) -> void:
	var light := OmniLight3D.new()
	light.name = light_name
	light.light_color = col
	light.omni_range = omni_range
	light.light_energy = energy
	light.shadow_enabled = false
	light.position = pos
	parent_node.add_child(light)


func _build_lore_landmarks() -> void:
	# Permanent Perfection Valley landmarks: Earl's Garage, PSS Dispatch HQ, road signs, and GeoTec trail clues.
	var garage_mesh := get_lore_mesh("PssGarage")
	if garage_mesh != null:
		var gp := WorldRules.GARAGE_POS_XZ
		var gy := sample_height(gp.x, gp.y) - 0.02
		var g_yaw := PI * 0.5
		var g_mi := MeshInstance3D.new()
		g_mi.name = "PssGarage"
		g_mi.mesh = garage_mesh
		g_mi.material_override = _vcol_mat
		g_mi.position = Vector3(gp.x, gy, gp.y)
		g_mi.rotation.y = g_yaw
		g_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(g_mi)
		_add_hub_light(g_mi, "GarageBayLight", Vector3(0.0, 3.25, 2.2), Color(1.0, 0.80, 0.46), 16.0, 2.1)
		_driving_colliders.append(CollisionRules.make_obb(gp.x - 0.9, gp.y, 2.75, 4.8, 0.0, false, 0))
		_driving_colliders.append(CollisionRules.make_circle(gp.x + 3.72, gp.y - 4.15, 0.48, false, 0))
		_driving_colliders.append(CollisionRules.make_circle(gp.x + 3.72, gp.y + 4.15, 0.36, false, 0))
		register_obstacle(Vector3(gp.x - 0.9, gy + 2.2, gp.y), 4.2)

	var hq_mesh := get_lore_mesh("PssHq")
	if hq_mesh != null:
		var hp := WorldRules.PSS_HQ_POS_XZ
		var hy := sample_height(hp.x, hp.y) - 0.02
		var to_yard := Vector2(0.0, 4.0) - hp
		var hq_yaw := atan2(to_yard.x, to_yard.y)
		var hq_mi := MeshInstance3D.new()
		hq_mi.name = "PssHq"
		hq_mi.mesh = hq_mesh
		hq_mi.material_override = _vcol_mat
		hq_mi.position = Vector3(hp.x, hy, hp.y)
		hq_mi.rotation.y = hq_yaw
		hq_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(hq_mi)
		_add_hub_light(hq_mi, "HqPorchLight", Vector3(0.0, 2.7, 3.85), Color(1.0, 0.82, 0.50), 16.0, 1.9)
		_add_hub_light(hq_mi, "HqDispatchGlow", Vector3(0.0, 5.1, 3.65), Color(0.32, 0.84, 0.98), 11.0, 1.2)
		var beacon_mesh := SphereMesh.new()
		beacon_mesh.radius = 0.18
		beacon_mesh.height = 0.36
		var beacon_mat := StandardMaterial3D.new()
		beacon_mat.albedo_color = Color(1.0, 0.24, 0.16)
		beacon_mat.emission_enabled = true
		beacon_mat.emission = Color(1.0, 0.20, 0.12)
		beacon_mat.emission_energy_multiplier = 2.6
		var hq_beacon := MeshInstance3D.new()
		hq_beacon.name = "HqTowerBeacon"
		hq_beacon.mesh = beacon_mesh
		hq_beacon.material_override = beacon_mat
		hq_beacon.position = Vector3(2.1, 12.18, 0.4)
		hq_mi.add_child(hq_beacon)
		_driving_colliders.append(CollisionRules.make_obb(hp.x, hp.y, 5.9, 4.2, hq_yaw, false, 0))
		register_obstacle(Vector3(hp.x, hy + 3.0, hp.y), 5.8)

	var sign_mesh := get_lore_mesh("PssRoadSign")
	if sign_mesh != null:
		for sign_cfg: Array in [
			[Vector2(7.2, -16.0), -0.55],
			[Vector2(27.0, 22.0), 0.35],
			[WorldRules.ZONE_RANCH_XZ + Vector2(12.0, 22.0), -0.35],
		]:
			var sp := sign_cfg[0] as Vector2
			var sy := sample_footprint_min_y(sp.x, sp.y, 0.4) - 0.04
			var s_mi := MeshInstance3D.new()
			s_mi.name = "PssRoadSign"
			s_mi.mesh = sign_mesh
			s_mi.material_override = _vcol_mat
			s_mi.position = Vector3(sp.x, sy, sp.y)
			s_mi.rotation.y = float(sign_cfg[1])
			s_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(s_mi)
			_driving_colliders.append(CollisionRules.make_circle(sp.x, sp.y, 0.42, false, 0))

	# M1->M2 trail lore: toppled power pole + GeoTec seismic probes along East Canyon and Salt Flats spurs.
	var pole_mesh := get_prop_mesh("PowerPole")
	if pole_mesh != null:
		var pp := WorldRules.M2_APPROACH_XZ + Vector2(-42.0, 26.0)
		var py := sample_footprint_min_y(pp.x, pp.y, 0.8) + 0.14
		var p_mi := MeshInstance3D.new()
		p_mi.name = "ToppledTrailPole"
		p_mi.mesh = pole_mesh
		p_mi.material_override = _vcol_mat
		p_mi.position = Vector3(pp.x, py, pp.y)
		p_mi.rotation = Vector3(1.22, -0.55, 0.18)
		p_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(p_mi)
		_driving_colliders.append(CollisionRules.make_circle(pp.x, pp.y, 0.85, false, 0))

	var probe_mesh := get_lore_mesh("GeoTecProbe")
	if probe_mesh != null:
		for probe_cfg: Array in [
			[WorldRules.M2_APPROACH_XZ + Vector2(-38.0, 23.5), 0.4, 0.08],
			[WorldRules.M3_APPROACH_XZ + Vector2(36.0, -44.0), -1.1, -0.06],
		]:
			var prp := probe_cfg[0] as Vector2
			var pry := sample_footprint_min_y(prp.x, prp.y, 0.6) - 0.04
			var pr_mi := MeshInstance3D.new()
			pr_mi.name = "TrailGeoTecProbe"
			pr_mi.mesh = probe_mesh
			if probe_mesh.get_surface_count() > 1:
				pr_mi.set_surface_override_material(0, _vcol_mat)
			else:
				pr_mi.material_override = _vcol_mat
			pr_mi.position = Vector3(prp.x, pry, prp.y)
			pr_mi.rotation = Vector3(float(probe_cfg[2]), float(probe_cfg[1]), 0.0)
			pr_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(pr_mi)
			_driving_colliders.append(CollisionRules.make_circle(prp.x, prp.y, 0.65, false, 0))



func _town_surface_begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


func _town_surface_add_rect(
	st: SurfaceTool,
	x0: float,
	z0: float,
	x1: float,
	z1: float,
	y: float,
	col: Color
) -> void:
	if x1 - x0 < 0.001 or z1 - z0 < 0.001:
		return
	var n := Vector3.UP
	st.set_normal(n)
	st.set_color(col)
	st.add_vertex(Vector3(x0, y, z0))
	st.add_vertex(Vector3(x0, y, z1))
	st.add_vertex(Vector3(x1, y, z1))
	st.add_vertex(Vector3(x0, y, z0))
	st.add_vertex(Vector3(x1, y, z1))
	st.add_vertex(Vector3(x1, y, z0))


func _town_surface_add_dashes(
	st: SurfaceTool,
	x_fixed: bool,
	fixed: float,
	from_c: float,
	to_c: float,
	y: float,
	col: Color,
	dash: float = 1.5,
	gap: float = 1.8,
	half_w: float = 0.08
) -> void:
	var lo := minf(from_c, to_c)
	var hi := maxf(from_c, to_c)
	var cursor := lo
	while cursor + dash <= hi + 0.001:
		if x_fixed:
			_town_surface_add_rect(st, cursor, fixed - half_w, cursor + dash, fixed + half_w, y, col)
		else:
			_town_surface_add_rect(st, fixed - half_w, cursor, fixed + half_w, cursor + dash, y, col)
		cursor += dash + gap


func _build_town_ground() -> void:
	var asphalt := _town_surface_begin()
	var sidewalk := _town_surface_begin()
	var marking := _town_surface_begin()
	var pads := _town_surface_begin()
	var col_asphalt := Color(0.255, 0.25, 0.24)
	var col_sidewalk := Color(0.43, 0.40, 0.35)
	var col_curb := Color(0.60, 0.57, 0.51)
	var col_marking := Color(0.86, 0.80, 0.62)
	var col_pad := Color(0.50, 0.47, 0.42)
	var y_asphalt := 0.05
	var y_sidewalk := 0.085
	var y_marking := 0.062
	var y_pad := 0.058

	# Carriageways tiled without coplanar overlaps at junctions.
	_town_surface_add_rect(asphalt, -3.2, -62.8, 3.2, 2.0, y_asphalt, col_asphalt)
	_town_surface_add_rect(asphalt, -45.0, -10.8, -3.2, -5.2, y_asphalt, col_asphalt)
	_town_surface_add_rect(asphalt, -44.0, -38.8, -3.2, -33.2, y_asphalt, col_asphalt)
	_town_surface_add_rect(asphalt, 3.2, -38.8, 15.0, -33.2, y_asphalt, col_asphalt)
	_town_surface_add_rect(asphalt, -45.0, -62.8, -3.2, -57.2, y_asphalt, col_asphalt)
	_town_surface_add_rect(asphalt, 3.2, -62.8, 11.0, -57.2, y_asphalt, col_asphalt)

	# Main street sidewalks and forecourt edge.
	_town_surface_add_rect(sidewalk, -4.8, -57.2, -3.2, 2.0, y_sidewalk, col_sidewalk)
	_town_surface_add_rect(sidewalk, 3.2, -57.2, 4.8, 2.0, y_sidewalk, col_sidewalk)
	_town_surface_add_rect(sidewalk, -4.8, 2.0, 4.8, 3.2, y_sidewalk, col_sidewalk)
	_town_surface_add_rect(sidewalk, -4.8, 2.0, -3.2, 3.2, y_sidewalk, col_curb)

	# Cross-south sidewalks (T-junction from the west).
	_town_surface_add_rect(sidewalk, -46.6, -5.2, -4.8, -3.6, y_sidewalk, col_sidewalk)
	_town_surface_add_rect(sidewalk, -46.6, -12.4, -4.8, -10.8, y_sidewalk, col_sidewalk)
	_town_surface_add_rect(sidewalk, -46.6, -10.8, -45.0, -5.2, y_sidewalk, col_sidewalk)

	# Cross-mid sidewalks.
	_town_surface_add_rect(sidewalk, -45.6, -33.2, -4.8, -31.6, y_sidewalk, col_sidewalk)
	_town_surface_add_rect(sidewalk, -45.6, -40.4, -4.8, -38.8, y_sidewalk, col_sidewalk)
	_town_surface_add_rect(sidewalk, -45.6, -38.8, -44.0, -33.2, y_sidewalk, col_sidewalk)
	_town_surface_add_rect(sidewalk, 4.8, -33.2, 16.6, -31.6, y_sidewalk, col_sidewalk)
	_town_surface_add_rect(sidewalk, 4.8, -40.4, 16.6, -38.8, y_sidewalk, col_sidewalk)
	_town_surface_add_rect(sidewalk, 15.0, -38.8, 16.6, -33.2, y_sidewalk, col_sidewalk)

	# Cross-north sidewalks.
	_town_surface_add_rect(sidewalk, -46.6, -57.2, -4.8, -55.6, y_sidewalk, col_sidewalk)
	_town_surface_add_rect(sidewalk, 4.8, -57.2, 12.6, -55.6, y_sidewalk, col_sidewalk)
	_town_surface_add_rect(sidewalk, -46.6, -64.4, 12.6, -62.8, y_sidewalk, col_sidewalk)
	_town_surface_add_rect(sidewalk, -46.6, -62.8, -45.0, -57.2, y_sidewalk, col_sidewalk)
	_town_surface_add_rect(sidewalk, 11.0, -62.8, 12.6, -57.2, y_sidewalk, col_sidewalk)

	# Centerline dashes, interrupted at junctions.
	_town_surface_add_dashes(marking, false, 0.0, -3.2, 0.8, y_marking, col_marking)
	_town_surface_add_dashes(marking, false, 0.0, -31.2, -12.8, y_marking, col_marking)
	_town_surface_add_dashes(marking, false, 0.0, -55.2, -40.8, y_marking, col_marking)
	_town_surface_add_dashes(marking, true, -36.0, -43.0, -5.2, y_marking, col_marking)
	_town_surface_add_dashes(marking, true, -36.0, 5.2, 14.0, y_marking, col_marking)
	_town_surface_add_dashes(marking, true, -60.0, -44.0, -5.2, y_marking, col_marking)
	_town_surface_add_dashes(marking, true, -60.0, 5.2, 10.0, y_marking, col_marking)

	# Utility pad under the water tower and a small lighter apron on the main street.
	_town_surface_add_rect(pads, 15.2, -52.0, 23.8, -43.0, y_pad, col_pad)
	_town_surface_add_rect(pads, -5.0, -77.0, 5.0, -64.4, y_pad, col_pad)

	var mesh := ArrayMesh.new()
	asphalt.commit(mesh)
	sidewalk.commit(mesh)
	marking.commit(mesh)
	pads.commit(mesh)
	var mi := MeshInstance3D.new()
	mi.name = "TownStreets"
	mi.mesh = mesh
	mi.material_override = _vcol_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _town_material() -> Material:
	if _town_glow_mat != null:
		return _town_glow_mat
	return _vcol_mat


func _build_town_structures() -> void:
	var buildings := WorldRules.get_town_buildings()
	for i in buildings.size():
		var b: Dictionary = buildings[i]
		var mesh_name := String(b["mesh"])
		var b_mesh := _town_meshes.get(mesh_name, null) as Mesh
		if b_mesh == null:
			continue
		var pos := b["pos"] as Vector2
		var yaw := float(b["yaw"])
		var kind := String(b["kind"])
		var foot_r := float(b["hx"]) if kind == "obb" else float(b["r"])
		if kind == "obb":
			foot_r = maxf(float(b["hx"]), float(b["hz"]))
		var base_y := sample_footprint_min_y(pos.x, pos.y, foot_r) - 0.03
		var b_mi := MeshInstance3D.new()
		b_mi.name = "Town_%s_%d" % [mesh_name, i]
		b_mi.mesh = b_mesh
		b_mi.material_override = _town_material()
		b_mi.position = Vector3(pos.x, base_y, pos.y)
		b_mi.rotation.y = yaw
		b_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(b_mi)
		if mesh_name.begins_with("TownOffice") or mesh_name == "TownShop":
			_add_hub_light(b_mi, "TownPorchLight", Vector3(0.0, 2.8, 3.4), Color(1.0, 0.80, 0.48), 12.0, 1.4)
		if kind == "circle":
			_driving_colliders.append(CollisionRules.make_circle(pos.x, pos.y, float(b["r"]), false, 0))
		else:
			_driving_colliders.append(
				CollisionRules.make_obb(pos.x, pos.y, float(b["hx"]), float(b["hz"]), yaw, false, 0)
			)
		register_obstacle(Vector3(pos.x, base_y + float(b["obs_y"]), pos.y), float(b["obs_r"]))

	var lamp_mesh := _town_meshes.get("TownStreetLamp", null) as Mesh
	if lamp_mesh != null:
		var lamp_xf: Array[Transform3D] = []
		for lamp: Dictionary in WorldRules.get_town_lamps():
			var lp := lamp["pos"] as Vector2
			var ly := sample_footprint_min_y(lp.x, lp.y, 0.3) - 0.03
			lamp_xf.append(Transform3D(Basis(Vector3.UP, float(lamp["yaw"])), Vector3(lp.x, ly, lp.y)))
			_driving_colliders.append(
				CollisionRules.make_circle(lp.x, lp.y, float(lamp["collider_r"]), false, 0)
			)
		_add_multimesh("TownStreetLamps", lamp_mesh, _town_material(), lamp_xf, true)

	var arch := WorldRules.get_town_entrance_arch()
	var arch_mesh := _town_meshes.get(String(arch["mesh"]), null) as Mesh
	if arch_mesh != null:
		var ap := arch["pos"] as Vector2
		var ay := float(arch["yaw"])
		var arch_y := sample_footprint_min_y(ap.x, ap.y, 4.6) - 0.03
		var arch_mi := MeshInstance3D.new()
		arch_mi.name = "TownEntranceArch"
		arch_mi.mesh = arch_mesh
		arch_mi.material_override = _town_material()
		arch_mi.position = Vector3(ap.x, arch_y, ap.y)
		arch_mi.rotation.y = ay
		arch_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(arch_mi)
		var pillar_x := float(arch["pillar_x"])
		var pillar_r := float(arch["pillar_r"])
		for side: float in [-1.0, 1.0]:
			var lx := side * pillar_x
			var px := ap.x + lx * cos(ay)
			var pz := ap.y - lx * sin(ay)
			_driving_colliders.append(CollisionRules.make_circle(px, pz, pillar_r, false, 0))
			register_obstacle(Vector3(px, arch_y + 2.6, pz), 0.65)


func _build_town() -> void:
	_build_town_ground()
	_build_town_structures()
	_build_town_life()


func _build_town_life() -> void:
	for npc: Dictionary in WorldRules.get_town_npcs():
		var npc_mesh := _town_meshes.get(String(npc["mesh"]), null) as Mesh
		if npc_mesh == null:
			continue
		var np := npc["pos"] as Vector2
		var ny := sample_footprint_min_y(np.x, np.y, 0.36) - 0.03
		var npc_mi := MeshInstance3D.new()
		npc_mi.name = "TownNPC_%s" % String(npc["mesh"])
		npc_mi.mesh = npc_mesh
		npc_mi.material_override = _vcol_mat
		npc_mi.position = Vector3(np.x, ny, np.y)
		npc_mi.rotation.y = float(npc["yaw"])
		npc_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(npc_mi)
		_driving_colliders.append(
			CollisionRules.make_circle(np.x, np.y, float(npc["collider_r"]), false, 0)
		)

	var groups: Dictionary = {}
	for item: Dictionary in WorldRules.get_town_decor():
		var mesh_name := String(item["mesh"])
		if not _town_meshes.has(mesh_name):
			continue
		var pos := item["pos"] as Vector2
		var yaw := float(item["yaw"])
		var kind := String(item.get("kind", "circle"))
		var foot_r := float(item.get("r", 0.0))
		if kind == "obb":
			foot_r = maxf(float(item["hx"]), float(item["hz"]))
		var base_y := sample_footprint_min_y(pos.x, pos.y, foot_r) - 0.03
		if not groups.has(mesh_name):
			groups[mesh_name] = [] as Array[Transform3D]
		var xform_list := groups[mesh_name] as Array[Transform3D]
		xform_list.append(Transform3D(Basis(Vector3.UP, yaw), Vector3(pos.x, base_y, pos.y)))
		var collider := String(item.get("collider", kind))
		if collider == "obb":
			_driving_colliders.append(
				CollisionRules.make_obb(pos.x, pos.y, float(item["hx"]), float(item["hz"]), yaw, false, 0)
			)
		elif collider == "circle":
			_driving_colliders.append(CollisionRules.make_circle(pos.x, pos.y, float(item["r"]), false, 0))
		elif item.has("pole_x"):
			var pole_x := float(item["pole_x"])
			var pole_r := float(item.get("pole_r", 0.18))
			for side: float in [-1.0, 1.0]:
				var pole := Vector2(pos.x + side * pole_x * cos(yaw), pos.y - side * pole_x * sin(yaw))
				_driving_colliders.append(CollisionRules.make_circle(pole.x, pole.y, pole_r, false, 0))
	for mesh_name: String in groups:
		var mesh := _town_meshes.get(mesh_name, null) as Mesh
		if mesh == null:
			continue
		var xforms := groups[mesh_name] as Array[Transform3D]
		_add_multimesh("TownDecor_%s" % mesh_name, mesh, _vcol_mat, xforms, true)

	for i in WorldRules.get_town_night_lights().size():
		var light_cfg: Dictionary = WorldRules.get_town_night_lights()[i]
		var lp := light_cfg["pos"] as Vector2
		var light := OmniLight3D.new()
		light.name = "TownNightLight_%d" % i
		light.light_color = light_cfg["color"] as Color
		light.omni_range = float(light_cfg["range"])
		light.light_energy = 0.0
		light.shadow_enabled = false
		light.visible = false
		light.position = Vector3(lp.x, sample_height(lp.x, lp.y) + 5.4, lp.y)
		add_child(light)
		_town_night_nodes.append({"node": light, "energy": float(light_cfg["energy"])})

	var ambience: TownAmbience = TownAmbience.new()
	ambience.name = "TownAmbience"
	add_child(ambience)

func _add_multimesh(
	node_name: String,
	mesh: Mesh,
	mat: Material,
	xforms: Array[Transform3D],
	cast_shadows: bool = false,
	vis_end: float = 0.0
) -> void:
	if xforms.is_empty() or vis_end <= 0.0:
		_spawn_multimesh_leaf(node_name, mesh, mat, xforms, Vector3.ZERO, cast_shadows, 0.0, self)
		return

	const CHUNK_M := 320.0
	var buckets: Dictionary = {}
	for xf in xforms:
		var cell := Vector2i(floori(xf.origin.x / CHUNK_M), floori(xf.origin.z / CHUNK_M))
		if not buckets.has(cell):
			var empty_arr: Array[Transform3D] = []
			buckets[cell] = empty_arr
		(buckets[cell] as Array[Transform3D]).append(xf)

	var group := Node3D.new()
	group.name = node_name
	add_child(group)
	var eff_vis_end := vis_end + 180.0
	for cell: Vector2i in buckets:
		var chunk_xfs := buckets[cell] as Array[Transform3D]
		var centroid := Vector3.ZERO
		for xf in chunk_xfs:
			centroid += xf.origin
		centroid /= float(chunk_xfs.size())
		var rel_xfs: Array[Transform3D] = []
		rel_xfs.resize(chunk_xfs.size())
		for i in chunk_xfs.size():
			var xf := chunk_xfs[i]
			xf.origin -= centroid
			rel_xfs[i] = xf
		var leaf_name := "%s_%d_%d" % [node_name, cell.x, cell.y]
		_spawn_multimesh_leaf(leaf_name, mesh, mat, rel_xfs, centroid, cast_shadows, eff_vis_end, group)


func _spawn_multimesh_leaf(
	node_name: String,
	mesh: Mesh,
	mat: Material,
	xforms: Array[Transform3D],
	origin_pos: Vector3,
	cast_shadows: bool,
	vis_end: float,
	parent_node: Node
) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.position = origin_pos
	if vis_end > 0.0:
		mmi.visibility_range_end = vis_end
		mmi.visibility_range_end_margin = vis_end * 0.12
	mmi.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if cast_shadows
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	parent_node.add_child(mmi)


func _build_wheel_dust() -> void:
	var puff_count := 36
	var puff_mesh := SphereMesh.new()
	puff_mesh.radius = 0.28
	puff_mesh.height = 0.56
	puff_mesh.radial_segments = 6
	puff_mesh.rings = 3

	var puff_mat := StandardMaterial3D.new()
	puff_mat.albedo_color = Color(0.84, 0.72, 0.52, 0.20)
	puff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	puff_mat.roughness = 1.0

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = puff_mesh
	mm.instance_count = puff_count

	_dust_pos.resize(puff_count)
	_dust_vel.resize(puff_count)
	_dust_life.resize(puff_count)
	for i in puff_count:
		_dust_life[i] = float(i) / float(puff_count)
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -100, 0)))

	_dust_mm = MultiMeshInstance3D.new()
	_dust_mm.name = "WheelDust"
	_dust_mm.multimesh = mm
	_dust_mm.material_override = puff_mat
	_dust_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_dust_mm)
