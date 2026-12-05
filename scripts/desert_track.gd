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

var _pts: PackedVector3Array = PackedVector3Array()
var _cum_lengths: PackedFloat32Array = PackedFloat32Array()
var _total_length := 0.0
var _seg_cells: Dictionary = {}
var _track_min_x := 0.0
var _track_max_x := 0.0
var _track_min_z := 0.0
var _track_max_z := 0.0
var _obstacles: Array[Dictionary] = []
var _driving_colliders: Array[Dictionary] = []
var _height_cache: PackedFloat32Array = PackedFloat32Array()
var _prop_meshes: Dictionary = {}
var _landmark_meshes: Dictionary = {}
var _lore_meshes: Dictionary = {}
var _canyon_meshes: Dictionary = {}
var _mine_meshes: Dictionary = {}
var _quarry_meshes: Dictionary = {}
var _map_backdrop: Dictionary = {}
var _vcol_mat: StandardMaterial3D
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
	_build_roadside_poles()
	_build_desert_props()
	_build_horizon_mesas()
	_build_lore_landmarks()
	_build_wheel_dust()


func get_prop_mesh(mesh_name: String) -> Mesh:
	return _prop_meshes.get(mesh_name, null) as Mesh


func get_landmark_mesh(mesh_name: String) -> Mesh:
	return _landmark_meshes.get(mesh_name, null) as Mesh


func get_lore_mesh(mesh_name: String) -> Mesh:
	return _lore_meshes.get(mesh_name, null) as Mesh


func get_world_pack_mesh(pack: String, mesh_name: String) -> Mesh:
	if pack == "canyon":
		return _canyon_meshes.get(mesh_name, null) as Mesh
	if pack == "mine":
		return _mine_meshes.get(mesh_name, null) as Mesh
	if pack == "quarry":
		return _quarry_meshes.get(mesh_name, null) as Mesh
	return null


func get_vcol_material() -> StandardMaterial3D:
	return _vcol_mat


func get_driving_colliders() -> Array[Dictionary]:
	return _driving_colliders


func get_world_map_backdrop(tex_size: int = 128) -> Dictionary:
	if not _map_backdrop.is_empty() and int(_map_backdrop.get("tex_size", 0)) == tex_size:
		return _map_backdrop

	var road_pts := PackedVector2Array()
	for p in _pts:
		road_pts.append(Vector2(p.x, p.z))

	var sz := clampi(tex_size, 32, 256)
	var buf := PackedByteArray()
	buf.resize(sz * sz * 3)
	var ptr := 0
	var sand_col := Color(0.14, 0.13, 0.10)
	var rock_col := Color(0.28, 0.18, 0.13)
	for py in sz:
		var v := (float(py) + 0.5) / float(sz)
		var wz := lerpf(-HALF_WORLD, HALF_WORLD, v)
		for px in sz:
			var u := (float(px) + 0.5) / float(sz)
			var wx := lerpf(-HALF_WORLD, HALF_WORLD, u)
			var rock := WorldRules.terrain_zone_rockiness(wx, wz)
			var h := sample_height(wx, wz)
			var shade := clampf(0.88 + h * 0.045, 0.65, 1.32)
			var contour := 0.06 if absf(fposmod(h + 24.0, 2.2) - 1.1) < 0.11 else 0.0
			var c := sand_col.lerp(rock_col, rock) * shade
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
	# Closed rally circuit starting at (0, 0, 0) heading -Z.
	var waypoints := PackedVector3Array([
		Vector3(0.0, 0.0, 18.0),
		Vector3(0.0, 0.0, -24.0),
		Vector3(6.0, 0.25, -62.0),
		Vector3(38.0, 0.9, -92.0),
		Vector3(82.0, 1.4, -84.0),
		Vector3(106.0, 0.8, -46.0),
		Vector3(92.0, 0.2, -4.0),
		Vector3(114.0, 1.1, 38.0),
		Vector3(98.0, 1.5, 84.0),
		Vector3(48.0, 0.9, 102.0),
		Vector3(-12.0, 0.4, 92.0),
		Vector3(-42.0, 0.6, 62.0),
		Vector3(-18.0, 0.2, 38.0),
	])

	var curve := Curve3D.new()
	curve.closed = true
	for i in waypoints.size():
		var prev := waypoints[(i - 1 + waypoints.size()) % waypoints.size()]
		var cur := waypoints[i]
		var nxt := waypoints[(i + 1) % waypoints.size()]
		var tangent := (nxt - prev).normalized()
		var span := minf(cur.distance_to(prev), cur.distance_to(nxt)) * 0.36
		curve.add_point(cur, -tangent * span, tangent * span)

	curve.bake_interval = 2.4
	_pts = curve.get_baked_points()
	if _pts.size() > 1 and _pts[0].distance_to(_pts[_pts.size() - 1]) < 0.1:
		_pts.resize(_pts.size() - 1)

	_cum_lengths.resize(_pts.size() + 1)
	_cum_lengths[0] = 0.0
	for i in _pts.size():
		var a := _pts[i]
		var b := _pts[(i + 1) % _pts.size()]
		var seg_len := Vector2(b.x - a.x, b.z - a.z).length()
		_cum_lengths[i + 1] = _cum_lengths[i] + seg_len
	_total_length = _cum_lengths[_pts.size()]

	# Index segments into a coarse 2D spatial grid for O(1) terrain queries.
	var pad := TRACK_HALF_WIDTH + CELL_SIZE + 2.0
	_track_min_x = INF
	_track_max_x = -INF
	_track_min_z = INF
	_track_max_z = -INF
	for p in _pts:
		_track_min_x = minf(_track_min_x, p.x - pad)
		_track_max_x = maxf(_track_max_x, p.x + pad)
		_track_min_z = minf(_track_min_z, p.z - pad)
		_track_max_z = maxf(_track_max_z, p.z + pad)

	for i in _pts.size():
		var a := _pts[i]
		var b := _pts[(i + 1) % _pts.size()]
		var min_x := floori((minf(a.x, b.x) + HALF_WORLD) / CELL_SIZE) - 1
		var max_x := floori((maxf(a.x, b.x) + HALF_WORLD) / CELL_SIZE) + 1
		var min_z := floori((minf(a.z, b.z) + HALF_WORLD) / CELL_SIZE) - 1
		var max_z := floori((maxf(a.z, b.z) + HALF_WORLD) / CELL_SIZE) + 1
		for cz in range(maxi(0, min_z), mini(GRID_DIM - 1, max_z) + 1):
			for cx in range(maxi(0, min_x), mini(GRID_DIM - 1, max_x) + 1):
				var key := cz * GRID_DIM + cx
				if not _seg_cells.has(key):
					_seg_cells[key] = PackedInt32Array()
				var arr: PackedInt32Array = _seg_cells[key]
				arr.append(i)
				_seg_cells[key] = arr


func _closest_track_info(x: float, z: float) -> Dictionary:
	var raw := _closest_track_raw(x, z)
	if raw.x >= 98.9:
		return {"dist": 99.0, "y": _desert_dune_height(x, z)}
	return {"dist": raw.x, "y": raw.y}


func _closest_track_raw(x: float, z: float) -> Vector2:
	if x < _track_min_x or x > _track_max_x or z < _track_min_z or z > _track_max_z:
		return Vector2(99.0, 0.0)
	var cx := clampi(floori((x + HALF_WORLD) / CELL_SIZE), 0, GRID_DIM - 1)
	var cz := clampi(floori((z + HALF_WORLD) / CELL_SIZE), 0, GRID_DIM - 1)
	var best_d2 := 1e12
	var best_y := 0.0
	var tested_any := false

	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var gx := cx + dx
			var gz := cz + dz
			if gx < 0 or gx >= GRID_DIM or gz < 0 or gz >= GRID_DIM:
				continue
			var key := gz * GRID_DIM + gx
			if not _seg_cells.has(key):
				continue
			var segs: PackedInt32Array = _seg_cells[key]
			for idx in segs:
				tested_any = true
				var a := _pts[idx]
				var b := _pts[(idx + 1) % _pts.size()]
				var abx := b.x - a.x
				var abz := b.z - a.z
				var ab2 := abx * abx + abz * abz
				var t := 0.0
				if ab2 > 1e-6:
					t = clampf(((x - a.x) * abx + (z - a.z) * abz) / ab2, 0.0, 1.0)
				var px := a.x + abx * t
				var pz := a.z + abz * t
				var d2 := (x - px) * (x - px) + (z - pz) * (z - pz)
				if d2 < best_d2:
					best_d2 = d2
					best_y = lerpf(a.y, b.y, t)

	if not tested_any:
		return Vector2(99.0, 0.0)
	return Vector2(sqrt(best_d2), best_y)


func _desert_dune_height(x: float, z: float) -> float:
	var dune1 := sin(x * 0.055 + z * 0.032) * 1.45
	var dune2 := cos(z * 0.048 - x * 0.025) * 1.1
	var ripple := sin(x * 0.19 - z * 0.14) * 0.18
	var r := sqrt(x * x + z * z)
	var rim := smoothstep(HALF_WORLD - 60.0, HALF_WORLD - 5.0, r) * 5.5
	return dune1 + dune2 + ripple + rim


## Precomputes a 1024x1024 terrain height grid once at startup so runtime queries never re-eval noise.
func _build_height_cache() -> void:
	var row := HEIGHT_CACHE_RES + 1
	_height_cache.resize(row * row)
	var step := WORLD_SIZE / float(HEIGHT_CACHE_RES)
	var vi := 0
	for iz in row:
		var z := -HALF_WORLD + float(iz) * step
		var in_z_band := z >= _track_min_z and z <= _track_max_z
		for ix in row:
			var x := -HALF_WORLD + float(ix) * step
			if in_z_band and x >= _track_min_x and x <= _track_max_x:
				_height_cache[vi] = _sample_analytic_height(x, z)
			else:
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

	var palette := {
		"track": Color.html("#9e7a4b").srgb_to_linear(),
		"rut": Color.html("#72522d").srgb_to_linear(),
		"berm": Color.html("#c4a26e").srgb_to_linear(),
		"dune": Color.html("#d6b883").srgb_to_linear(),
		"rock_light": Color.html("#aa6f46").srgb_to_linear(),
		"rock_dark": Color.html("#7d482b").srgb_to_linear(),
	}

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


func _build_terrain_chunk(
	chunk_x: int,
	chunk_z: int,
	chunk_quads: int,
	indices: PackedInt32Array,
	mat: StandardMaterial3D,
	palette: Dictionary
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
		var in_z_band := z >= _track_min_z and z <= _track_max_z
		for lx in chunk_row:
			var ix := ix_start + lx
			var x := -HALF_WORLD + float(ix) * step
			var y := 0.0
			if exact_stride:
				var cix := ix * cache_stride
				var ciz := iz * cache_stride
				y = _height_cache[ciz * cache_row + cix]
				var hl := _height_cache[ciz * cache_row + maxi(cix - 1, 0)]
				var hr := _height_cache[ciz * cache_row + mini(cix + 1, HEIGHT_CACHE_RES)]
				var hd := _height_cache[maxi(ciz - 1, 0) * cache_row + cix]
				var hu := _height_cache[mini(ciz + 1, HEIGHT_CACHE_RES) * cache_row + cix]
				norms[vi] = Vector3(hl - hr, two_cache_step, hd - hu).normalized()
			else:
				y = _sample_cached_height(x, z)
				norms[vi] = sample_normal(x, z)

			verts[vi] = Vector3(x, y, z)
			uvs[vi] = Vector2(float(ix) / float(GRID_RES), v_coord)
			var d := _closest_track_raw(x, z).x if (in_z_band and x >= _track_min_x and x <= _track_max_x) else 99.0
			cols[vi] = _terrain_vertex_color(x, z, d, palette)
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


func _terrain_vertex_color(x: float, z: float, d: float, palette: Dictionary) -> Color:
	var track_col: Color = palette["track"]
	var rut_col: Color = palette["rut"]
	var berm_col: Color = palette["berm"]
	var dune_col: Color = palette["dune"]
	var rock_light_col: Color = palette["rock_light"]
	var rock_dark_col: Color = palette["rock_dark"]

	var rockiness := WorldRules.terrain_zone_rockiness(x, z)
	var rock_mottle := 0.5 + 0.5 * sin(x * 0.17 + cos(z * 0.13) * 1.4)
	var rock_patch := rock_light_col.lerp(rock_dark_col, rock_mottle * 0.72)
	var ground_base := dune_col.lerp(rock_patch, rockiness * smoothstep(TRACK_HALF_WIDTH - 1.5, TRACK_HALF_WIDTH + 4.0, d))

	var c := ground_base
	if d < TRACK_HALF_WIDTH + 5.0:
		var rut := exp(-pow((d - 1.55) * 1.45, 2.0))
		var road := track_col.lerp(rock_patch, rockiness * 0.35).lerp(rut_col, rut * 0.85)
		var edge := smoothstep(TRACK_HALF_WIDTH - 1.0, TRACK_HALF_WIDTH + 0.8, d)
		var outer := smoothstep(TRACK_HALF_WIDTH + 0.8, TRACK_HALF_WIDTH + 4.8, d)
		c = road.lerp(berm_col.lerp(rock_patch, rockiness * 0.5), edge).lerp(ground_base, outer)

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

	_prop_meshes = _extract_glb_meshes(DESERT_PROPS_PATH)
	_landmark_meshes = _extract_glb_meshes(LANDMARKS_PATH)
	_lore_meshes = _extract_glb_meshes(LORE_PROPS_PATH)
	_canyon_meshes = _extract_glb_meshes(CANYON_PROPS_PATH)
	_mine_meshes = _extract_glb_meshes(GEOTEC_MINE_PATH)
	_quarry_meshes = _extract_glb_meshes(QUARRY_NEST_PATH)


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


func _build_roadside_poles() -> void:
	var pole_mesh := get_prop_mesh("PowerPole")
	if pole_mesh == null:
		return

	var pole_xforms: Array[Transform3D] = []
	var accum_dist := 0.0
	var next_mark := 18.0
	var step_dist := 34.0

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
		# Keep spawn Ranch Arch corridor and M2 Cave Canyon mouth free of roadside poles
		if absf(p.x) < 12.0 and p.z > -32.0 and p.z < 12.0:
			continue
		if Vector2(p.x, p.z).distance_to(Vector2(98.0, -52.0)) < 24.0:
			continue
		p.y = sample_footprint_min_y(p.x, p.z, 0.35) - 0.05
		var lean := Basis.from_euler(Vector3(_rng.randf_range(-0.04, 0.04), atan2(dir.x, dir.z), _rng.randf_range(-0.05, 0.05)))
		pole_xforms.append(Transform3D(lean, p))
		_obstacles.append({"center": p + Vector3(0.0, 1.5, 0.0), "radius": 0.35})
		_driving_colliders.append(CollisionRules.make_circle(p.x, p.z, 0.38))

	_add_multimesh("DesertPowerPoles", pole_mesh, _vcol_mat, pole_xforms, true)


func _build_desert_props() -> void:
	var rock_a := get_prop_mesh("RockBoulderA")
	var rock_b := get_prop_mesh("RockBoulderB")
	var joshua := get_prop_mesh("JoshuaTree")
	var shrub := get_prop_mesh("DesertShrub")

	var clear_spots := WorldRules.get_zone_clear_spots()

	var rock_a_xf := _scatter_desert(78, 8.8, 0.65, 1.65, clear_spots, 0.0, 1.15, true, false)
	var rock_b_xf := _scatter_desert(52, 9.6, 0.70, 1.75, clear_spots, 0.0, 1.25, true, true)
	var joshua_xf := _scatter_desert(48, 9.2, 0.85, 1.35, clear_spots, 1.5, 0.36, false, false)
	var shrub_xf := _scatter_desert(155, 7.2, 0.75, 1.55, clear_spots, -3.5, 0.0, false, false)

	if rock_a != null:
		_add_multimesh("DesertRocksA", rock_a, _vcol_mat, rock_a_xf, true)
	if rock_b != null:
		_add_multimesh("DesertRocksB", rock_b, _vcol_mat, rock_b_xf, true)
	if joshua != null:
		_add_multimesh("DesertJoshuaTrees", joshua, _vcol_mat, joshua_xf, true)
	if shrub != null:
		_add_multimesh("DesertShrubs", shrub, _vcol_mat, shrub_xf, false)


func _build_horizon_mesas() -> void:
	var mesa_mesh := get_prop_mesh("MesaButte")
	if mesa_mesh == null:
		return

	var mesa_xf: Array[Transform3D] = []
	var rim_count := 22
	for i in rim_count:
		var ang := (float(i) / float(rim_count)) * TAU + _rng.randf_range(-0.08, 0.08)
		var r := _rng.randf_range(140.0, 168.0)
		var x := cos(ang) * r
		var z := sin(ang) * r
		var sx := _rng.randf_range(2.2, 3.6)
		var sy := _rng.randf_range(1.9, 3.4)
		var sz := _rng.randf_range(2.0, 3.5)
		var y := sample_footprint_min_y(x, z, sx * 3.8, sz * 3.0) - 0.15
		var rot := Basis(Vector3.UP, _rng.randf_range(0.0, TAU)).scaled(Vector3(sx, sy, sz))
		mesa_xf.append(Transform3D(rot, Vector3(x, y, z)))
		_driving_colliders.append(CollisionRules.make_circle(x, z, maxf(sx, sz) * 4.4))

	# Inland landmark buttes safely off road and outside mission fight corridors
	var landmark_buttes: Array[Array] = [
		[Vector2(-68.0, -58.0), Vector3(1.9, 2.0, 1.7), 0.7],
		[Vector2(-74.0, 42.0), Vector3(1.7, 1.6, 1.9), 2.1],
		[Vector2(132.0, 18.0), Vector3(2.2, 2.3, 1.8), -0.9],
		[Vector2(-42.0, -118.0), Vector3(2.3, 2.4, 2.1), 1.4],
	]
	for entry in landmark_buttes:
		var pos2: Vector2 = entry[0]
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
	prefer_rock_zone: bool
) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var tries := 0
	while out.size() < count and tries < count * 10:
		tries += 1
		var x := _rng.randf_range(-148.0, 148.0)
		var z := _rng.randf_range(-148.0, 148.0)
		if track_distance(x, z) < min_track_dist:
			continue
		if _near_any(Vector2(x, z), clear_spots, radius_pad):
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


func _near_any(p: Vector2, spots: Array[Dictionary], radius_pad: float) -> bool:
	for spot in spots:
		var sp := spot["pos"] as Vector2
		var r := maxf(float(spot.get("radius", 10.0)) + radius_pad, 2.0)
		if p.distance_squared_to(sp) < r * r:
			return true
	return false


func _build_lore_landmarks() -> void:
	# Permanent Perfection Valley landmarks: PSS Garage hub, directional road signs, and GeoTec trail clues.
	var garage_mesh := get_lore_mesh("PssGarage")
	if garage_mesh != null:
		var gp := WorldRules.GARAGE_POS_XZ
		var gy := sample_footprint_min_y(gp.x, gp.y, 3.0, 4.0) - 0.04
		var g_yaw := PI * 0.5
		var g_mi := MeshInstance3D.new()
		g_mi.name = "PssGarage"
		g_mi.mesh = garage_mesh
		g_mi.material_override = _vcol_mat
		g_mi.position = Vector3(gp.x, gy, gp.y)
		g_mi.rotation.y = g_yaw
		g_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(g_mi)
		_driving_colliders.append(CollisionRules.make_obb(gp.x, gp.y, 4.1, 2.9, g_yaw, false, 0))
		register_obstacle(Vector3(gp.x, gy + 2.0, gp.y), 4.0)

	var sign_mesh := get_lore_mesh("PssRoadSign")
	if sign_mesh != null:
		for sign_cfg: Array in [
			[Vector2(7.2, -16.0), -0.55],
			[Vector2(27.0, 22.0), 0.35],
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

	# M1->M2 trail lore: toppled power pole + GeoTec seismic probe along the East canyon cut.
	var pole_mesh := get_prop_mesh("PowerPole")
	if pole_mesh != null:
		var pp := Vector2(31.5, -34.5)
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
			[Vector2(35.0, -37.0), 0.4, 0.08],
			[Vector2(54.0, 32.0), -1.1, -0.06],
		]:
			var prp := probe_cfg[0] as Vector2
			var pry := sample_footprint_min_y(prp.x, prp.y, 0.6) - 0.04
			var pr_mi := MeshInstance3D.new()
			pr_mi.name = "TrailGeoTecProbe"
			pr_mi.mesh = probe_mesh
			pr_mi.material_override = _vcol_mat
			pr_mi.position = Vector3(prp.x, pry, prp.y)
			pr_mi.rotation = Vector3(float(probe_cfg[2]), float(probe_cfg[1]), 0.0)
			pr_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(pr_mi)
			_driving_colliders.append(CollisionRules.make_circle(prp.x, prp.y, 0.65, false, 0))


func _add_multimesh(
	node_name: String,
	mesh: Mesh,
	mat: Material,
	xforms: Array[Transform3D],
	cast_shadows: bool = false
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
	mmi.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if cast_shadows
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	add_child(mmi)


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
