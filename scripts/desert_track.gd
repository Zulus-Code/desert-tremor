class_name DesertTrack
extends Node3D
## Procedural sandy rally loop, rolling desert dunes, instanced props, and wheel dust.

const WORLD_SIZE := 380.0
const HALF_WORLD := WORLD_SIZE * 0.5
const GRID_RES := 150
const TRACK_HALF_WIDTH := 5.6
const CELL_SIZE := 16.0
const GRID_DIM := 24  # ceil(380 / 16)

var _pts: PackedVector3Array = PackedVector3Array()
var _cum_lengths: PackedFloat32Array = PackedFloat32Array()
var _total_length := 0.0
var _seg_cells: Dictionary = {}
var _obstacles: Array[Dictionary] = []
var _dust_mm: MultiMeshInstance3D
var _dust_pos: PackedVector3Array = PackedVector3Array()
var _dust_vel: PackedVector3Array = PackedVector3Array()
var _dust_life: PackedFloat32Array = PackedFloat32Array()
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.seed = 4242


func build() -> void:
	_build_track_curve()
	_build_terrain_mesh()
	_build_start_gate()
	_build_track_markers()
	_build_rocks_and_bushes()
	_build_wheel_dust()


func get_start_position() -> Vector3:
	return Vector3(0.0, sample_height(0.0, 0.0), 0.0)


func is_on_track(x: float, z: float) -> bool:
	return track_distance(x, z) <= TRACK_HALF_WIDTH


func track_distance(x: float, z: float) -> float:
	return float(_closest_track_info(x, z)["dist"])


func sample_height(x: float, z: float) -> float:
	var info := _closest_track_info(x, z)
	var d: float = info["dist"]
	var track_y: float = info["y"]
	var dune_y := _desert_dune_height(x, z)

	var flat_blend := smoothstep(TRACK_HALF_WIDTH - 0.8, TRACK_HALF_WIDTH + 9.5, d)
	var berm := exp(-pow((d - (TRACK_HALF_WIDTH + 1.0)) * 0.55, 2.0)) * 0.28
	return lerpf(track_y, dune_y, flat_blend) + berm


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
	# 1. Check dune/terrain ridge occlusion
	const STEPS := 10
	for i in range(1, STEPS):
		var t := float(i) / float(STEPS)
		var p := from_pos.lerp(to_pos, t)
		if p.y < sample_height(p.x, p.z) - 0.12:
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
		return {"dist": 99.0, "y": _desert_dune_height(x, z)}
	return {"dist": sqrt(best_d2), "y": best_y}


func _desert_dune_height(x: float, z: float) -> float:
	var dune1 := sin(x * 0.055 + z * 0.032) * 1.45
	var dune2 := cos(z * 0.048 - x * 0.025) * 1.1
	var ripple := sin(x * 0.19 - z * 0.14) * 0.18
	var r := sqrt(x * x + z * z)
	var rim := smoothstep(130.0, 185.0, r) * 5.5
	return dune1 + dune2 + ripple + rim


func _build_terrain_mesh() -> void:
	var step := WORLD_SIZE / float(GRID_RES)
	var vcount := (GRID_RES + 1) * (GRID_RES + 1)
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	verts.resize(vcount)
	cols.resize(vcount)
	uvs.resize(vcount)

	var track_col := Color.html("#9c7849").srgb_to_linear()
	var rut_col := Color.html("#73532d").srgb_to_linear()
	var berm_col := Color.html("#c4a370").srgb_to_linear()
	var dune_col := Color.html("#d4b681").srgb_to_linear()

	var vi := 0
	for iz in GRID_RES + 1:
		var z := -HALF_WORLD + float(iz) * step
		var v_coord := float(iz) / float(GRID_RES)
		for ix in GRID_RES + 1:
			var x := -HALF_WORLD + float(ix) * step
			var info := _closest_track_info(x, z)
			var d: float = info["dist"]
			var track_y: float = info["y"]
			var dune_y := _desert_dune_height(x, z)
			var flat_blend := smoothstep(TRACK_HALF_WIDTH - 0.8, TRACK_HALF_WIDTH + 9.5, d)
			var berm := exp(-pow((d - (TRACK_HALF_WIDTH + 1.0)) * 0.55, 2.0)) * 0.28
			var y := lerpf(track_y, dune_y, flat_blend) + berm
			verts[vi] = Vector3(x, y, z)
			uvs[vi] = Vector2(float(ix) / float(GRID_RES), v_coord)

			# Surface coloring: sandy roadbed + dual wheel ruts + golden outer desert
			var c := dune_col
			if d < TRACK_HALF_WIDTH + 5.0:
				var rut := exp(-pow((d - 1.55) * 1.45, 2.0))
				var road := track_col.lerp(rut_col, rut * 0.85)
				var edge := smoothstep(TRACK_HALF_WIDTH - 1.0, TRACK_HALF_WIDTH + 0.8, d)
				var outer := smoothstep(TRACK_HALF_WIDTH + 0.8, TRACK_HALF_WIDTH + 4.8, d)
				c = road.lerp(berm_col, edge).lerp(dune_col, outer)

			var grain := (sin(x * 0.73 + z * 0.41) + cos(x * 0.37 - z * 0.83)) * 0.012
			cols[vi] = Color(
				clampf(c.r + grain, 0.0, 1.0),
				clampf(c.g + grain * 0.85, 0.0, 1.0),
				clampf(c.b + grain * 0.65, 0.0, 1.0)
			)
			vi += 1

	var indices := PackedInt32Array()
	indices.resize(GRID_RES * GRID_RES * 6)
	var ii := 0
	var row := GRID_RES + 1
	for iz in GRID_RES:
		for ix in GRID_RES:
			var a := iz * row + ix
			var b := a + 1
			var c := a + row
			var d := c + 1
			indices[ii] = a
			indices[ii + 1] = b
			indices[ii + 2] = c
			indices[ii + 3] = b
			indices[ii + 4] = d
			indices[ii + 5] = c
			ii += 6

	var norms := PackedVector3Array()
	norms.resize(vcount)
	norms.fill(Vector3.ZERO)
	for tri in range(0, indices.size(), 3):
		var i0 := indices[tri]
		var i1 := indices[tri + 1]
		var i2 := indices[tri + 2]
		var n := (verts[i2] - verts[i0]).cross(verts[i1] - verts[i0])
		norms[i0] += n
		norms[i1] += n
		norms[i2] += n
	for i in vcount:
		norms[i] = norms[i].normalized()

	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _create_sand_texture()
	mat.uv1_scale = Vector3(52.0, 52.0, 1.0)
	mat.roughness = 0.96
	mat.metallic = 0.0

	var terrain := MeshInstance3D.new()
	terrain.name = "DesertTerrain"
	terrain.mesh = mesh
	terrain.material_override = mat
	terrain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(terrain)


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


func _build_start_gate() -> void:
	var pillar_mat := StandardMaterial3D.new()
	pillar_mat.albedo_color = Color(0.24, 0.22, 0.19)
	pillar_mat.roughness = 0.7

	var banner_mat := StandardMaterial3D.new()
	banner_mat.albedo_color = Color(0.84, 0.34, 0.14)
	banner_mat.roughness = 0.6

	var gate_z := -10.0
	var base_y := sample_height(0.0, gate_z)
	for side: float in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.32, 3.8, 0.32)
		post.mesh = box
		post.material_override = pillar_mat
		post.position = Vector3(side * (TRACK_HALF_WIDTH + 0.5), base_y + 1.9, gate_z)
		add_child(post)
		_obstacles.append({"center": post.position, "radius": 0.45})

	var top := MeshInstance3D.new()
	var top_box := BoxMesh.new()
	top_box.size = Vector3((TRACK_HALF_WIDTH + 0.7) * 2.0, 0.55, 0.24)
	top.mesh = top_box
	top.material_override = banner_mat
	top.position = Vector3(0.0, base_y + 3.65, gate_z)
	add_child(top)


func _build_track_markers() -> void:
	var post_xforms: Array[Transform3D] = []
	var accum_dist := 0.0
	var next_mark := 8.0
	var step_dist := 14.0

	for i in _pts.size():
		var a := _pts[i]
		var b := _pts[(i + 1) % _pts.size()]
		var seg_len := a.distance_to(b)
		accum_dist += seg_len
		if accum_dist >= next_mark:
			next_mark += step_dist
			var dir := (b - a).normalized()
			var right := Vector3(-dir.z, 0.0, dir.x).normalized()
			for side: float in [-1.0, 1.0]:
				var p := a + right * (side * (TRACK_HALF_WIDTH + 0.65))
				p.y = sample_height(p.x, p.z) + 0.45
				var basis := Basis(Vector3.UP, atan2(dir.x, dir.z))
				post_xforms.append(Transform3D(basis, p))

	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(0.16, 0.95, 0.16)
	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color(0.86, 0.36, 0.16)
	post_mat.roughness = 0.65

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = post_mesh
	mm.instance_count = post_xforms.size()
	for i in post_xforms.size():
		mm.set_instance_transform(i, post_xforms[i])

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "TrackMarkers"
	mmi.multimesh = mm
	mmi.material_override = post_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _build_rocks_and_bushes() -> void:
	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 1.0
	rock_mesh.height = 1.15
	rock_mesh.radial_segments = 7
	rock_mesh.rings = 3
	var rock_mat := StandardMaterial3D.new()
	rock_mat.albedo_color = Color(0.64, 0.48, 0.31)
	rock_mat.roughness = 0.95

	var bush_mesh := SphereMesh.new()
	bush_mesh.radius = 0.5
	bush_mesh.height = 0.65
	bush_mesh.radial_segments = 7
	bush_mesh.rings = 3
	var bush_mat := StandardMaterial3D.new()
	bush_mat.albedo_color = Color(0.51, 0.46, 0.30)
	bush_mat.roughness = 0.98

	var rock_xforms := _scatter_outside_track(95, 9.0, 0.45, 1.4, true)
	var bush_xforms := _scatter_outside_track(120, 8.2, 0.55, 1.35, false)

	_add_multimesh("DesertRocks", rock_mesh, rock_mat, rock_xforms)
	_add_multimesh("DesertBushes", bush_mesh, bush_mat, bush_xforms)


func _scatter_outside_track(count: int, min_track_dist: float, s_min: float, s_max: float, flatten: bool) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var tries := 0
	while out.size() < count and tries < count * 8:
		tries += 1
		var x := _rng.randf_range(-145.0, 145.0)
		var z := _rng.randf_range(-145.0, 145.0)
		if track_distance(x, z) < min_track_dist:
			continue
		var y := sample_height(x, z)
		var s := _rng.randf_range(s_min, s_max)
		var basis := Basis.from_euler(Vector3(
			_rng.randf_range(-0.15, 0.15),
			_rng.randf_range(0.0, TAU),
			_rng.randf_range(-0.15, 0.15)
		))
		var sy := s * (_rng.randf_range(0.45, 0.75) if flatten else _rng.randf_range(0.65, 1.0))
		basis = basis.scaled(Vector3(s * _rng.randf_range(0.9, 1.4), sy, s * _rng.randf_range(0.9, 1.4)))
		var pos := Vector3(x, y + sy * 0.2, z)
		out.append(Transform3D(basis, pos))
		if flatten and s >= 0.85:
			_obstacles.append({"center": pos, "radius": s * 0.85})
	return out


func _add_multimesh(node_name: String, mesh: Mesh, mat: Material, xforms: Array[Transform3D]) -> void:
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
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
