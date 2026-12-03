class_name CollisionRules
extends RefCounted
## Pure 2D XZ solid prop colliders (circles + oriented boxes) and buggy bump/slide resolution.

const BUGGY_RADIUS := 1.15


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
	buggy_radius: float = BUGGY_RADIUS
) -> Dictionary:
	var px := pos.x
	var pz := pos.z
	var hit := false
	var max_into_speed := 0.0
	var vel_xz := fwd_xz.normalized() * speed if fwd_xz.length_squared() > 1e-6 else Vector2.ZERO
	var cur_speed := speed

	for _pass in 2:
		var any_pass := false
		for col in colliders:
			var push := _push_out_xz(px, pz, buggy_radius, col)
			if not bool(push["hit"]):
				continue
			hit = true
			any_pass = true
			px += float(push["px"])
			pz += float(push["pz"])
			var n := Vector2(float(push["nx"]), float(push["nz"]))
			var into := -vel_xz.dot(n)
			if into > 0.0:
				max_into_speed = maxf(max_into_speed, into)
				# Remove velocity component pushing into wall, preserve tangential speed for smooth wall slide.
				vel_xz += n * into
				var fwd_dot := vel_xz.dot(fwd_xz)
				# Damp residual speed smoothly on hard head-on impact, keep momentum on grazing slide.
				var head_on := clampf(into / maxf(absf(cur_speed), 0.1), 0.0, 1.0)
				cur_speed = fwd_dot * lerpf(0.95, 0.25, head_on)
				vel_xz = fwd_xz * cur_speed
		if not any_pass:
			break

	return {
		"pos": Vector3(px, pos.y, pz),
		"speed": cur_speed,
		"hit": hit,
		"impact": max_into_speed,
	}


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
