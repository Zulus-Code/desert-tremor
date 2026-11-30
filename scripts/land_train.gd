class_name LandTrain
extends Node3D
## Five-car armored desert land-train moving along DesertTrack with destructible weak points.

const HULL_HALF := Vector3(1.65, 1.35, 5.4)
const ENEMY_TRACER_COUNT := 24
const ENEMY_BOLT_SPEED := 58.0

var rules := TrainRules.new()
var _car_nodes: Array[Node3D] = []
var _car_turrets: Array[Node3D] = []
var _car_cones: Array[MeshInstance3D] = []
var _car_search_pivots: Array[Node3D] = []
var _car_nodes_meta: Array[Dictionary] = []  # car_index -> {"coupling": MI, "searchlight": MI, "turret": MI, "engine_core": MI}
var _dead_mat: StandardMaterial3D
var _enemy_mm: MultiMeshInstance3D
var _bolts: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _elapsed := 0.0
var _last_visibility := 0.0
var _player_hit_damage := 0.0


func _init() -> void:
	_rng.seed = 7711


func build(track: DesertTrack) -> void:
	rules.reset(96.0, track.get_track_length())
	_build_materials()
	_build_cars()
	_build_enemy_tracers()
	_sync_car_transforms(track)


func reset_train(track: DesertTrack) -> void:
	rules.reset(96.0, track.get_track_length())
	for b in _bolts:
		b["active"] = false
	for i in rules.cars.size():
		_restore_car_visuals(i)
	_sync_car_transforms(track)


func step(delta: float, track: DesertTrack, player_pos: Vector3, player_speed: float, headlights_on: bool) -> void:
	_elapsed += delta
	_player_hit_damage = 0.0
	rules.step(delta, track.get_track_length())
	_sync_car_transforms(track)

	var car_boxes := get_car_boxes()
	var max_vis := 0.0

	for i in rules.cars.size():
		var c := rules.cars[i]
		var car_node := _car_nodes[i]
		var cone := _car_cones[i]
		cone.visible = (not c.detached) and c.searchlight_hp > 0.0 and not rules.is_train_destroyed()

		if _car_search_pivots[i] != null and cone.visible:
			_car_search_pivots[i].rotation.y = sin(_elapsed * 0.95 + float(i) * 1.4) * 1.05

		if c.detached or rules.is_train_destroyed():
			continue

		var car_origin := car_node.global_position + Vector3(0.0, 2.5, 0.0)
		var los := track.has_line_of_sight(car_origin, player_pos + Vector3(0.0, 1.1, 0.0), car_boxes, i)
		var car_fwd := -car_node.global_transform.basis.z
		var vis := TrainRules.compute_visibility(
			player_pos, player_speed, headlights_on, los,
			car_origin, car_fwd, c.searchlight_hp > 0.0
		)
		max_vis = maxf(max_vis, vis)

		if c.turret_hp > 0.0 and vis >= 0.36:
			var turret_node := _car_turrets[i]
			var to_p := (player_pos + Vector3(0.0, 0.9, 0.0)) - turret_node.global_position
			var local_dir := car_node.global_transform.basis.inverse() * to_p
			var target_yaw := atan2(-local_dir.x, -local_dir.z)
			turret_node.rotation.y = lerp_angle(turret_node.rotation.y, target_yaw, minf(1.0, 4.5 * delta))

			c.fire_cooldown -= delta
			if c.fire_cooldown <= 0.0:
				c.fire_cooldown = _rng.randf_range(1.15, 1.75)
				_spawn_enemy_bolt(turret_node.global_position + Vector3(0.0, 0.3, 0.0), player_pos + Vector3(0.0, 0.9, 0.0), vis, c.searchlight_hp > 0.0, player_speed)

	_last_visibility = max_vis
	_update_bolts(delta, player_pos)


func get_player_visibility() -> float:
	return _last_visibility


func consume_player_damage() -> float:
	var d := _player_hit_damage
	_player_hit_damage = 0.0
	return d


func get_car_boxes() -> Array[Dictionary]:
	var boxes: Array[Dictionary] = []
	for i in _car_nodes.size():
		var node := _car_nodes[i]
		boxes.append({
			"car_index": i,
			"xform": node.global_transform,
			"inv_xform": node.global_transform.affine_inverse(),
			"half_extents": HULL_HALF,
		})
	return boxes


func resolve_player_collision(pos: Vector3, radius: float) -> Dictionary:
	var out_pos := pos
	var collided := false
	for node in _car_nodes:
		var inv := node.global_transform.affine_inverse()
		var local := inv * out_pos
		var limit_x := HULL_HALF.x + radius
		var limit_z := HULL_HALF.z + radius
		if absf(local.x) < limit_x and absf(local.z) < limit_z:
			collided = true
			var push_x := limit_x - absf(local.x)
			var push_z := limit_z - absf(local.z)
			if push_x < push_z:
				local.x = signf(local.x if absf(local.x) > 0.01 else 1.0) * limit_x
			else:
				local.z = signf(local.z if absf(local.z) > 0.01 else 1.0) * limit_z
			var pushed := node.global_transform * local
			out_pos.x = pushed.x
			out_pos.z = pushed.z
	return {"pos": out_pos, "collided": collided}


func get_lock_candidates() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in rules.cars.size():
		var c := rules.cars[i]
		var meta := _car_nodes_meta[i]
		if c.is_locomotive:
			var core_mi: MeshInstance3D = meta["engine_core"]
			out.append({
				"id": "car0_engine_core",
				"car_index": 0,
				"kind": "engine_core",
				"label": "РЕАКТОР ЛОКОМОТИВА",
				"pos": core_mi.global_position,
				"hp": c.core_hp,
				"max_hp": 260.0,
				"alive": c.core_hp > 0.0,
				"priority": 0.45,
			})
		elif not c.detached:
			var coup_mi: MeshInstance3D = meta["coupling"]
			out.append({
				"id": "car%d_coupling" % i,
				"car_index": i,
				"kind": "coupling",
				"label": "СЦЕПКА №%d" % i,
				"pos": coup_mi.global_position,
				"hp": c.coupling_hp,
				"max_hp": 70.0,
				"alive": c.coupling_hp > 0.0,
				"priority": 0.35,
			})

		if not c.detached:
			var light_mi: MeshInstance3D = meta["searchlight"]
			out.append({
				"id": "car%d_searchlight" % i,
				"car_index": i,
				"kind": "searchlight",
				"label": "ПРОЖЕКТОР №%d" % i,
				"pos": light_mi.global_position,
				"hp": c.searchlight_hp,
				"max_hp": 45.0,
				"alive": c.searchlight_hp > 0.0,
				"priority": 0.15,
			})
			var tur_mi: MeshInstance3D = meta["turret"]
			out.append({
				"id": "car%d_turret" % i,
				"car_index": i,
				"kind": "turret",
				"label": "ТУРЕЛЬ №%d" % i,
				"pos": tur_mi.global_position,
				"hp": c.turret_hp,
				"max_hp": 85.0 if c.is_locomotive else 70.0,
				"alive": c.turret_hp > 0.0,
				"priority": 0.10,
			})
	return out


func apply_hit(target_id: String, dmg: float) -> Dictionary:
	var parsed := _parse_target_id(target_id)
	if parsed.is_empty():
		return {"hit": false}
	var car_idx: int = parsed["car_index"]
	var kind: String = parsed["kind"]
	var destroyed := rules.damage_node(car_idx, kind, dmg)
	var meta := _car_nodes_meta[car_idx]
	var node: Node3D = meta.get(kind)
	if destroyed and node is MeshInstance3D:
		(node as MeshInstance3D).material_override = _dead_mat
		if kind == "searchlight":
			_car_cones[car_idx].visible = false
	return {
		"hit": true,
		"destroyed": destroyed,
		"car_detached": destroyed and kind == "coupling",
		"loco_destroyed": destroyed and kind == "engine_core",
		"pos": node.global_position if node != null else Vector3.ZERO,
	}


func _parse_target_id(target_id: String) -> Dictionary:
	if not target_id.begins_with("car"):
		return {}
	var us := target_id.find("_")
	if us <= 3:
		return {}
	var idx_str := target_id.substr(3, us - 3)
	if not idx_str.is_valid_int():
		return {}
	return {"car_index": idx_str.to_int(), "kind": target_id.substr(us + 1)}


func _sync_car_transforms(track: DesertTrack) -> void:
	for i in rules.cars.size():
		var c := rules.cars[i]
		var pose := track.sample_track_pose(c.dist, c.derail_offset)
		if c.detached:
			var roll := (1.0 if (i % 2 == 0) else -1.0) * minf(absf(c.derail_offset) * 0.02, 0.13)
			pose.basis = pose.basis * Basis(Vector3.FORWARD, roll)
		_car_nodes[i].global_transform = pose


func _build_materials() -> void:
	_dead_mat = StandardMaterial3D.new()
	_dead_mat.albedo_color = Color(0.12, 0.11, 0.10)
	_dead_mat.roughness = 0.9


func _build_cars() -> void:
	var hull_mat := StandardMaterial3D.new()
	hull_mat.albedo_color = Color(0.24, 0.22, 0.20)
	hull_mat.metallic = 0.55
	hull_mat.roughness = 0.55

	var trim_mat := StandardMaterial3D.new()
	trim_mat.albedo_color = Color(0.42, 0.34, 0.24)
	trim_mat.metallic = 0.25
	trim_mat.roughness = 0.72

	var wheel_mat := StandardMaterial3D.new()
	wheel_mat.albedo_color = Color(0.11, 0.11, 0.11)
	wheel_mat.roughness = 0.9

	var coupling_mat := StandardMaterial3D.new()
	coupling_mat.albedo_color = Color(0.95, 0.45, 0.10)
	coupling_mat.emission_enabled = true
	coupling_mat.emission = Color(1.0, 0.42, 0.08)
	coupling_mat.emission_energy_multiplier = 1.6

	var light_mat := StandardMaterial3D.new()
	light_mat.albedo_color = Color(1.0, 0.95, 0.78)
	light_mat.emission_enabled = true
	light_mat.emission = Color(1.0, 0.90, 0.62)
	light_mat.emission_energy_multiplier = 2.6

	var core_mat := StandardMaterial3D.new()
	core_mat.albedo_color = Color(0.98, 0.28, 0.08)
	core_mat.emission_enabled = true
	core_mat.emission = Color(1.0, 0.24, 0.04)
	core_mat.emission_energy_multiplier = 2.4

	var cone_mat := StandardMaterial3D.new()
	cone_mat.albedo_color = Color(1.0, 0.92, 0.68, 0.13)
	cone_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cone_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	cone_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cone_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var wheel_mesh := CylinderMesh.new()
	wheel_mesh.top_radius = 0.75
	wheel_mesh.bottom_radius = 0.75
	wheel_mesh.height = 0.6
	wheel_mesh.radial_segments = 10

	var cone_mesh := CylinderMesh.new()
	cone_mesh.top_radius = 0.25
	cone_mesh.bottom_radius = 5.4
	cone_mesh.height = 36.0
	cone_mesh.radial_segments = 12

	for i in rules.cars.size():
		var is_loco := (i == 0)
		var root := Node3D.new()
		root.name = "TrainCar_%d" % i
		add_child(root)
		_car_nodes.append(root)

		var meta := {"coupling_mat": coupling_mat, "light_mat": light_mat, "trim_mat": trim_mat, "core_mat": core_mat}

		# Main armored hull
		var hull := MeshInstance3D.new()
		var hbox := BoxMesh.new()
		hbox.size = Vector3(3.3, 2.3, 11.0 if is_loco else 10.4)
		hull.mesh = hbox
		hull.material_override = hull_mat
		hull.position = Vector3(0.0, 1.85, 0.0)
		root.add_child(hull)

		# Upper armored skirt / roof deck
		var deck := MeshInstance3D.new()
		var dbox := BoxMesh.new()
		dbox.size = Vector3(2.8, 0.75, 8.2 if is_loco else 7.6)
		deck.mesh = dbox
		deck.material_override = trim_mat
		deck.position = Vector3(0.0, 3.2, 0.4)
		root.add_child(deck)

		if is_loco:
			var plow := MeshInstance3D.new()
			var pbox := BoxMesh.new()
			pbox.size = Vector3(3.6, 1.5, 2.0)
			plow.mesh = pbox
			plow.material_override = trim_mat
			plow.position = Vector3(0.0, 1.35, -5.8)
			plow.rotation.x = 0.35
			root.add_child(plow)

			var core := MeshInstance3D.new()
			var cbox := BoxMesh.new()
			cbox.size = Vector3(3.55, 1.15, 2.6)
			core.mesh = cbox
			core.material_override = core_mat
			core.position = Vector3(0.0, 2.25, 2.4)
			root.add_child(core)
			meta["engine_core"] = core

		# 6 heavy wheels per car
		for side: float in [-1.0, 1.0]:
			for z_off in [-3.4, 0.0, 3.4]:
				var w := MeshInstance3D.new()
				w.mesh = wheel_mesh
				w.material_override = wheel_mat
				w.position = Vector3(side * 1.65, 0.75, z_off)
				w.rotation.z = PI * 0.5
				w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				root.add_child(w)

		# Coupling at front of wagons 1..4
		if not is_loco:
			var coup := MeshInstance3D.new()
			var cm := BoxMesh.new()
			cm.size = Vector3(1.15, 0.85, 3.2)
			coup.mesh = cm
			coup.material_override = coupling_mat
			coup.position = Vector3(0.0, 1.35, -6.7)
			root.add_child(coup)
			meta["coupling"] = coup

		# Searchlight + cone
		var spivot := Node3D.new()
		spivot.position = Vector3(0.0, 3.7, -2.5)
		root.add_child(spivot)
		_car_search_pivots.append(spivot)

		var sl := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.75, 0.65, 0.8)
		sl.mesh = sm
		sl.material_override = light_mat
		spivot.add_child(sl)
		meta["searchlight"] = sl

		var cone := MeshInstance3D.new()
		cone.mesh = cone_mesh
		cone.material_override = cone_mat
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cone.position = Vector3(0.0, -1.6, -18.0)
		cone.rotation.x = PI * 0.5 - 0.1
		spivot.add_child(cone)
		_car_cones.append(cone)

		# Roof turret
		var tur_pivot := Node3D.new()
		tur_pivot.position = Vector3(0.0, 3.85, 1.2)
		root.add_child(tur_pivot)
		_car_turrets.append(tur_pivot)

		var tur_head := MeshInstance3D.new()
		var tbox := BoxMesh.new()
		tbox.size = Vector3(1.15, 0.75, 1.3)
		tur_head.mesh = tbox
		tur_head.material_override = trim_mat
		tur_pivot.add_child(tur_head)
		meta["turret"] = tur_head

		var barrel := MeshInstance3D.new()
		var bbox := BoxMesh.new()
		bbox.size = Vector3(0.18, 0.18, 2.2)
		barrel.mesh = bbox
		barrel.material_override = hull_mat
		barrel.position = Vector3(0.0, 0.05, -1.3)
		tur_pivot.add_child(barrel)

		_car_nodes_meta.append(meta)


func _restore_car_visuals(i: int) -> void:
	var meta := _car_nodes_meta[i]
	if meta.has("coupling"):
		(meta["coupling"] as MeshInstance3D).material_override = meta["coupling_mat"]
	if meta.has("searchlight"):
		(meta["searchlight"] as MeshInstance3D).material_override = meta["light_mat"]
	if meta.has("turret"):
		(meta["turret"] as MeshInstance3D).material_override = meta["trim_mat"]
	if meta.has("engine_core"):
		(meta["engine_core"] as MeshInstance3D).material_override = meta["core_mat"]


func _build_enemy_tracers() -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.14, 0.14, 1.9)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.25, 0.12)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.35, 0.08)
	mat.emission_energy_multiplier = 3.2
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = ENEMY_TRACER_COUNT

	_bolts.clear()
	for i in ENEMY_TRACER_COUNT:
		_bolts.append({"active": false, "pos": Vector3.ZERO, "vel": Vector3.ZERO, "life": 0.0})
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -100, 0)))

	_enemy_mm = MultiMeshInstance3D.new()
	_enemy_mm.name = "EnemyTracers"
	_enemy_mm.multimesh = mm
	_enemy_mm.material_override = mat
	_enemy_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_enemy_mm)


func _spawn_enemy_bolt(from_pos: Vector3, target_pos: Vector3, vis: float, has_light: bool, player_speed: float) -> void:
	var spread := 0.065 if has_light else 0.18
	spread += (1.0 - vis) * 0.12 + clampf(absf(player_speed) / 22.0, 0.0, 1.0) * 0.09
	var dir := (target_pos - from_pos).normalized()
	dir = (dir + Vector3(
		_rng.randf_range(-spread, spread),
		_rng.randf_range(-spread * 0.35, spread * 0.35),
		_rng.randf_range(-spread, spread)
	)).normalized()

	for b in _bolts:
		if not b["active"]:
			b["active"] = true
			b["pos"] = from_pos
			b["vel"] = dir * ENEMY_BOLT_SPEED
			b["life"] = 1.6
			return


func _update_bolts(delta: float, player_pos: Vector3) -> void:
	var mm := _enemy_mm.multimesh
	var hit_center := player_pos + Vector3(0.0, 0.9, 0.0)
	for i in _bolts.size():
		var b := _bolts[i]
		if not b["active"]:
			mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -100, 0)))
			continue
		b["life"] -= delta
		var pos: Vector3 = b["pos"]
		var vel: Vector3 = b["vel"]
		var next_pos := pos + vel * delta
		if _segment_near_point(pos, next_pos, hit_center, 1.45):
			_player_hit_damage += 8.0
			b["active"] = false
			mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -100, 0)))
			continue
		if b["life"] <= 0.0:
			b["active"] = false
			mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -100, 0)))
			continue
		b["pos"] = next_pos
		var dir_v := vel.normalized()
		var up_ref := Vector3.FORWARD if absf(dir_v.y) > 0.98 else Vector3.UP
		var basis := Basis.looking_at(dir_v, up_ref)
		mm.set_instance_transform(i, Transform3D(basis, next_pos))


func _segment_near_point(a: Vector3, b: Vector3, p: Vector3, radius: float) -> bool:
	var ab := b - a
	var ab2 := ab.length_squared()
	if ab2 < 1e-6:
		return a.distance_to(p) <= radius
	var t := clampf((p - a).dot(ab) / ab2, 0.0, 1.0)
	return (a + ab * t).distance_squared_to(p) <= radius * radius
