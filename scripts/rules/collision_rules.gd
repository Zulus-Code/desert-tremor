class_name CollisionRules
extends RefCounted
## Pure 2D XZ solid prop colliders (circles + oriented boxes) and buggy bump/slide resolution.

const BUGGY_RADIUS := 1.15
const CLEARANCE_EPS := 0.025
const MAX_YAW_DEFLECT_RAD := 0.14


static func make_circle(cx: float, cz: float, radius: float, is_mission: bool = false, zone_id: int = 0) -> Dictionary:
	return {
		"kind": "circle",
		"cx": cx,
		"cz": cz,
		"radius": maxf(radius, 0.1),
		"mission": is_mission,
		"zone_id": zone_id,
	}


static func make_obb(
	cx: float,
	cz: float,
	hx: float,
	hz: float,
	yaw_rad: float,
	is_mission: bool = false,
	zone_id: int = 0
) -> Dictionary:
	return {
		"kind": "obb",
		"cx": cx,
		"cz": cz,
		"hx": maxf(hx, 0.1),
		"hz": maxf(hz, 0.1),
		"cos_y": cos(yaw_rad),
		"sin_y": sin(yaw_rad),
		"mission": is_mission,
		"zone_id": zone_id,
	}


static func filter_out_zone(colliders: Array[Dictionary], zone_id: int) -> Array[Dictionary]:
	var kept: Array[Dictionary] = []
	for col in colliders:
		if int(col.get("zone_id", 0)) != zone_id:
			kept.append(col)
	return kept


static func resolve_buggy_collisions(
	pos: Vector3,
	speed: float,
	fwd_xz: Vector2,
	colliders: Array[Dictionary],
	buggy_radius: float = BUGGY_RADIUS,
	steer_input: float = 0.0
) -> Dictionary:
	var px := pos.x
	var pz := pos.z
	var hit := false
	var max_into_speed := 0.0
	var norm_fwd := fwd_xz.normalized() if fwd_xz.length_squared() > 1e-6 else Vector2(0.0, -1.0)
	var vel_xz := norm_fwd * speed
	var cur_speed := speed
	var total_yaw_deflect := 0.0
	var last_normal := Vector2.ZERO

	for _pass in 2:
		var any_pass := false
		for col in colliders:
			var push := _push_out_xz(px, pz, buggy_radius, col)
			if not bool(push["hit"]):
				continue
			hit = true
			any_pass = true
			var n := Vector2(float(push["nx"]), float(push["nz"]))
			last_normal = n
			px += float(push["px"]) + n.x * CLEARANCE_EPS
			pz += float(push["pz"]) + n.y * CLEARANCE_EPS

			var into := -vel_xz.dot(n)
			if into > 0.0:
				max_into_speed = maxf(max_into_speed, into)
				var tangent := vel_xz + n * into
				var head_on := clampf(into / maxf(absf(cur_speed), 0.1), 0.0, 1.0)

				# Glancing hits preserve speed and gently deflect nose along the obstacle tangent so the buggy glides free.
				var t_dir := _pick_tangent_dir(tangent, n, norm_fwd, steer_input)
				if t_dir.length_squared() > 1e-6:
					var fwd_angle := atan2(-norm_fwd.x, -norm_fwd.y)
					var tang_angle := atan2(-t_dir.x, -t_dir.y)
					var angle_diff := wrapf(tang_angle - fwd_angle, -PI, PI)
					if absf(angle_diff) < PI * 0.46 or absf(steer_input) > 0.05:
						var align_strength := (1.0 - head_on * 0.55) * 0.32 if absf(angle_diff) < PI * 0.46 else 0.16
						var step_deflect := clampf(angle_diff * align_strength, -MAX_YAW_DEFLECT_RAD, MAX_YAW_DEFLECT_RAD)
						total_yaw_deflect += step_deflect

					# Add mild tangential slide step when grazing or steering off an obstacle.
					var slide_dist := clampf(tangent.length() * 0.012, 0.0, 0.18)
					if head_on > 0.75 and absf(steer_input) > 0.05:
						slide_dist = maxf(slide_dist, 0.06)
					px += t_dir.x * slide_dist
					pz += t_dir.y * slide_dist

				var tang_speed := tangent.length()
				if head_on >= 0.94:
					cur_speed = tangent.dot(norm_fwd) * 0.16
				else:
					var wall_keep := lerpf(0.98, 0.72, head_on)
					var spd_sign := -1.0 if cur_speed < 0.0 else 1.0
					cur_speed = spd_sign * tang_speed * wall_keep
				vel_xz = norm_fwd * cur_speed
		if not any_pass:
			break

	return {
		"pos": Vector3(px, pos.y, pz),
		"speed": cur_speed,
		"hit": hit,
		"impact": max_into_speed,
		"yaw_deflect": clampf(total_yaw_deflect, -MAX_YAW_DEFLECT_RAD, MAX_YAW_DEFLECT_RAD),
		"normal": last_normal,
	}


static func _pick_tangent_dir(
	tangent_vel: Vector2,
	normal: Vector2,
	fwd_xz: Vector2,
	steer_input: float
) -> Vector2:
	if tangent_vel.length_squared() > 0.25:
		return tangent_vel.normalized()
	var tang_a := Vector2(-normal.y, normal.x)
	var tang_b := -tang_a
	if absf(steer_input) > 0.05:
		var left_xz := Vector2(-fwd_xz.y, fwd_xz.x) * -1.0
		var desired := left_xz * signf(steer_input)
		return tang_a if tang_a.dot(desired) >= tang_b.dot(desired) else tang_b
	return tang_a if tang_a.dot(fwd_xz) >= tang_b.dot(fwd_xz) else tang_b


static func _push_out_xz(px: float, pz: float, r: float, col: Dictionary) -> Dictionary:
	var kind := String(col.get("kind", "circle"))
	if kind == "obb":
		return _push_out_obb(px, pz, r, col)
	var cx := float(col.get("cx", 0.0))
	var cz := float(col.get("cz", 0.0))
	var cr := float(col.get("radius", 0.5))
	var min_dist := r + cr
	var dx := px - cx
	var dz := pz - cz
	var d2 := dx * dx + dz * dz
	if d2 >= min_dist * min_dist:
		return {"hit": false}
	var d := sqrt(d2)
	var nx := 0.0
	var nz := 1.0
	if d > 1e-5:
		nx = dx / d
		nz = dz / d
	var pen := min_dist - d
	return {"hit": true, "px": nx * pen, "pz": nz * pen, "nx": nx, "nz": nz}


static func _push_out_obb(px: float, pz: float, r: float, col: Dictionary) -> Dictionary:
	var cx := float(col.get("cx", 0.0))
	var cz := float(col.get("cz", 0.0))
	var hx := float(col.get("hx", 1.0))
	var hz := float(col.get("hz", 1.0))
	var c := float(col.get("cos_y", 1.0))
	var s := float(col.get("sin_y", 0.0))

	var dx := px - cx
	var dz := pz - cz
	# World -> OBB local XZ (inverse of Godot Basis(Vector3.UP, yaw))
	var lx := dx * c - dz * s
	var lz := dx * s + dz * c

	var qx := clampf(lx, -hx, hx)
	var qz := clampf(lz, -hz, hz)
	var vx := lx - qx
	var vz := lz - qz
	var d2 := vx * vx + vz * vz

	if d2 >= r * r:
		return {"hit": false}

	var lnx := 0.0
	var lnz := 0.0
	var pen := 0.0
	if d2 > 1e-6:
		var d := sqrt(d2)
		lnx = vx / d
		lnz = vz / d
		pen = r - d
	else:
		# Center inside box: push out along shallowest axis
		var pen_x := (hx - absf(lx)) + r
		var pen_z := (hz - absf(lz)) + r
		if pen_x < pen_z:
			lnx = 1.0 if lx >= 0.0 else -1.0
			pen = pen_x
		else:
			lnz = 1.0 if lz >= 0.0 else -1.0
			pen = pen_z

	# Local -> World XZ
	var wnx := lnx * c + lnz * s
	var wnz := -lnx * s + lnz * c
	return {"hit": true, "px": wnx * pen, "pz": wnz * pen, "nx": wnx, "nz": wnz}
