class_name WormVisual
extends Node3D
## Visual representation of one sandworm: underground sand bump, telegraph ring, crater, and emerging 4-jaw Shai-Hulud rig.

const WORM_MODEL_PATH := "res://assets/models/worm.glb"
const SPITTER_MODEL_PATH := "res://assets/models/worm_spitter.glb"
const BOSS_MODEL_PATH := "res://assets/models/blind_burrower.glb"
const MODEL_SCALE := 0.85
const BOSS_MODEL_SCALE := 1.18
const BURROW_DEPTH := -3.45
const BOSS_BURROW_DEPTH := -4.05
const EMERGED_Y_OFFSET := -0.18
const BOSS_BUMP_SCALE_MULT := 1.38

const BUMP_BASE_SCALE := Vector3(1.7, 0.6, 1.7)
const BUMP_HEIGHT_OFFSET := 0.05
const WOBBLE_AMPLITUDE := 0.08
const WOBBLE_SPEED := 12.0

const COLOR_SAND := Color(0.76, 0.63, 0.42)
const COLOR_TELEGRAPH := Color(0.86, 0.46, 0.24)
const COLOR_VULNERABLE := Color(0.80, 0.30, 0.22)
const COLOR_SPITTER_SAND := Color(0.68, 0.65, 0.40)
const COLOR_SPITTER_TELEGRAPH := Color(0.45, 0.78, 0.26)
const COLOR_SPITTER_VULNERABLE := Color(0.35, 0.88, 0.24)
const COLOR_BOSS_SAND := Color(0.44, 0.22, 0.20)
const COLOR_BOSS_TELEGRAPH := Color(0.95, 0.22, 0.16)
const COLOR_BOSS_VULNERABLE := Color(1.0, 0.40, 0.18)
const TELEGRAPH_COLOR_BITE := Color(1.0, 0.32, 0.14, 0.72)
const TELEGRAPH_EMISSION_BITE := Color(1.0, 0.28, 0.10)
const TELEGRAPH_COLOR_ACID := Color(0.32, 0.96, 0.22, 0.78)
const TELEGRAPH_EMISSION_ACID := Color(0.26, 0.95, 0.18)

const JAW_CLOSE_DEG := {
	"jaw_top": -50.0,
	"jaw_bottom": -48.0,
	"jaw_left": -38.0,
	"jaw_right": -38.0,
}
const JAW_ROAR_EXTRA_DEG := {
	"jaw_top": 6.0,
	"jaw_bottom": 5.0,
	"jaw_left": 5.0,
	"jaw_right": 5.0,
}

var _track: DesertTrack
var _bump: MeshInstance3D
var _bump_mat: StandardMaterial3D
var _particles: GPUParticles3D
var _telegraph_ring: MeshInstance3D
var _telegraph_mat: StandardMaterial3D
var _crater: MeshInstance3D
var _variant := WormRules.VARIANT_NORMAL

var _model_pivot: Node3D
var _model_scene: Node3D
var _sand_collar: Node3D
var _jaws: Dictionary = {}

var _wobble_t := 0.0
var _roar_t := 0.0
var _emerge := 0.0
var _jaw_open := 0.0
var _facing_yaw := 0.0
var _bump_world_pos := Vector3.ZERO


func _init() -> void:
	_build_bump()
	_build_particles()
	_build_telegraph_ring()
	_build_crater()
	_build_worm_model()


func set_terrain(track: DesertTrack) -> void:
	_track = track


func set_variant(variant: String) -> void:
	var normalized := WormRules.VARIANT_NORMAL
	if variant == WormRules.VARIANT_SPITTER or variant == WormRules.VARIANT_BOSS:
		normalized = variant
	if normalized == _variant:
		return
	_variant = normalized
	if _model_pivot != null:
		remove_child(_model_pivot)
		_model_pivot.free()
		_model_pivot = null
	if _sand_collar != null:
		remove_child(_sand_collar)
		_sand_collar.free()
		_sand_collar = null
	_jaws.clear()
	_build_worm_model()
	reset()


func reset() -> void:
	_wobble_t = 0.0
	_roar_t = 0.0
	_emerge = 0.0
	_jaw_open = 0.0
	_facing_yaw = 0.0
	_bump.visible = true
	_bump.scale = _base_bump_scale()
	_bump_mat.albedo_color = _sand_color()
	_particles.emitting = false
	_particles.restart()
	_telegraph_ring.visible = false
	_crater.visible = false
	if _model_pivot != null:
		_model_pivot.visible = false
	if _sand_collar != null:
		_sand_collar.visible = false
	_apply_jaw_pose()


func get_bump_world_position() -> Vector3:
	return _bump_world_pos


func update(worm: Dictionary, delta: float, face_dir: Vector3 = Vector3.ZERO) -> void:
	var desired_variant := String(worm.get("variant", WormRules.VARIANT_NORMAL))
	if desired_variant != _variant:
		set_variant(desired_variant)
	var raw_pos: Vector3 = worm.get("pos", Vector3.ZERO)
	var ground_y := _sample_y(raw_pos.x, raw_pos.z)
	var phase := String(worm.get("phase", WormRules.PHASE_DORMANT))
	var timer := float(worm.get("phase_timer", WormRules.TELEGRAPH_SEC))
	var is_dead := bool(worm.get("dead", false)) or float(worm.get("hp", WormRules.WORM_HP)) <= 0.0

	if bool(worm.get("just_attacked", false)):
		_place_crater(raw_pos.x, raw_pos.z, ground_y)

	if is_dead:
		_bump.visible = false
		_particles.emitting = false
		_telegraph_ring.visible = false
		_emerge = 0.0
		_jaw_open = 0.0
		if _model_pivot != null:
			_model_pivot.visible = false
		if _sand_collar != null:
			_sand_collar.visible = false
		_bump_world_pos = Vector3(raw_pos.x, ground_y + 0.3, raw_pos.z)
		return

	var moving := phase == WormRules.PHASE_APPROACH or phase == WormRules.PHASE_RETREAT
	var telegraphing := phase == WormRules.PHASE_ATTACK
	var vulnerable := phase == WormRules.PHASE_VULNERABLE

	var extra_y := 0.0
	var is_hunter := bool(worm.get("hunter", false))
	var is_elite := bool(worm.get("elite", false))
	var bump_mult := BOSS_BUMP_SCALE_MULT if _variant == WormRules.VARIANT_BOSS else (1.24 if is_hunter else (1.14 if is_elite else 1.0))
	var target_scale := _base_bump_scale() * bump_mult
	var target_color := _sand_color()
	if is_hunter:
		target_color = target_color.lerp(Color(0.92, 0.24, 0.16), 0.55)
	elif is_elite:
		target_color = target_color.lerp(Color(0.92, 0.48, 0.18), 0.35)
	var wobble_x := 0.0
	var wobble_z := 0.0

	if moving:
		_wobble_t += delta * WOBBLE_SPEED
		extra_y = sin(_wobble_t) * WOBBLE_AMPLITUDE
	elif telegraphing:
		_wobble_t += delta * 26.0
		extra_y = 0.08 + sin(_wobble_t) * 0.10
		wobble_x = cos(_wobble_t * 1.3) * 0.14
		wobble_z = sin(_wobble_t * 1.1) * 0.14
		target_scale = Vector3(1.9, 0.85, 1.9) * bump_mult
		target_color = _telegraph_color()
	elif vulnerable:
		target_color = _vulnerable_color()

	_update_worm_rig(raw_pos, ground_y, phase, timer, delta, face_dir)

	_bump.visible = _emerge < 0.65
	var bump_y := ground_y + BUMP_HEIGHT_OFFSET + extra_y
	_bump.global_position = Vector3(raw_pos.x + wobble_x, bump_y, raw_pos.z + wobble_z)
	_bump.scale = _bump.scale.lerp(target_scale, clampf(delta * 10.0, 0.0, 1.0))
	_bump_mat.albedo_color = _bump_mat.albedo_color.lerp(target_color, clampf(delta * 12.0, 0.0, 1.0))

	var fwd_xz := Vector3(-sin(_facing_yaw), 0.0, -cos(_facing_yaw))
	var aim_scale := 1.28 if _variant == WormRules.VARIANT_BOSS else 1.0
	var aim_h := lerpf(0.35, 1.65 * aim_scale, _emerge)
	_bump_world_pos = Vector3(raw_pos.x, ground_y + aim_h, raw_pos.z) + fwd_xz * (0.45 * _emerge)

	_particles.emitting = moving or (telegraphing and _emerge > 0.05)

	_telegraph_ring.visible = telegraphing
	if telegraphing:
		var is_acid := String(worm.get("attack_kind", "bite")) == "acid_spit"
		if _telegraph_mat != null:
			_telegraph_mat.albedo_color = TELEGRAPH_COLOR_ACID if is_acid else TELEGRAPH_COLOR_BITE
			_telegraph_mat.emission = TELEGRAPH_EMISSION_ACID if is_acid else TELEGRAPH_EMISSION_BITE
		var pulse := (0.88 + 0.12 * sin(timer * 18.0)) * bump_mult
		if is_acid:
			var tgt: Vector3 = worm.get("spit_target", raw_pos)
			var tgt_y := _sample_y(tgt.x, tgt.z)
			var r_scale := (WormRules.ACID_SPLASH_RADIUS / WormRules.ATTACK_RADIUS) * pulse
			_telegraph_ring.global_position = Vector3(tgt.x, tgt_y + 0.10, tgt.z)
			_telegraph_ring.scale = Vector3(r_scale, 1.0, r_scale)
		else:
			_telegraph_ring.global_position = Vector3(raw_pos.x, ground_y + 0.08, raw_pos.z)
			_telegraph_ring.scale = Vector3(pulse, 1.0, pulse)


func _update_worm_rig(
	raw_pos: Vector3,
	ground_y: float,
	phase: String,
	timer: float,
	delta: float,
	face_dir: Vector3
) -> void:
	if _model_pivot == null:
		return

	var horiz_dir := Vector3(face_dir.x, 0.0, face_dir.z)
	if horiz_dir.length_squared() > 0.0004:
		var target_yaw := atan2(-horiz_dir.x, -horiz_dir.z)
		if _emerge <= 0.05:
			_facing_yaw = target_yaw
		else:
			var dy := wrapf(target_yaw - _facing_yaw, -PI, PI)
			_facing_yaw = wrapf(_facing_yaw + clampf(dy, -1.6 * delta, 1.6 * delta), -PI, PI)

	var target_emerge := 0.0
	var target_jaw := 0.0
	if phase == WormRules.PHASE_ATTACK:
		var p := clampf((0.90 - timer) / 0.90, 0.0, 1.0)
		target_emerge = smoothstep(0.0, 1.0, p)
		var jaw_p := clampf((p - 0.45) / 0.55, 0.0, 1.0)
		target_jaw = smoothstep(0.0, 1.0, jaw_p)
	elif phase == WormRules.PHASE_VULNERABLE:
		target_emerge = 1.0
		var vuln_total := BossRules.BOSS_VULNERABLE_SEC if _variant == WormRules.VARIANT_BOSS else WormRules.VULNERABLE_SEC
		if timer > vuln_total - 0.30:
			var bite_t := (vuln_total - timer) / 0.30
			# Snap tightly shut at bite peak (t ~ 0.45), then flare open into roar
			target_jaw = absf(bite_t * 2.0 - 1.0)
		elif timer < 0.50:
			target_jaw = smoothstep(0.0, 1.0, clampf(timer / 0.50, 0.0, 1.0))
		else:
			target_jaw = 1.0
	elif phase == WormRules.PHASE_RETREAT:
		target_jaw = 0.0
		var dive_t := clampf((timer - (WormRules.RETREAT_SEC - 0.70)) / 0.70, 0.0, 1.0)
		target_emerge = smoothstep(0.0, 1.0, dive_t)

	_emerge = move_toward(_emerge, target_emerge, delta * 10.0)
	_jaw_open = move_toward(_jaw_open, target_jaw, delta * 14.0)

	_roar_t += delta
	var sway := sin(_roar_t * 3.8) * 0.045 * _emerge
	var model_scale := _model_scale()
	var burrow_depth := _burrow_depth()

	_model_pivot.visible = _emerge > 0.01
	var y_pos := ground_y + lerpf(burrow_depth, EMERGED_Y_OFFSET, _emerge)
	_model_pivot.global_position = Vector3(raw_pos.x, y_pos, raw_pos.z)
	_model_pivot.rotation = Vector3(sway * 0.6, _facing_yaw + sway, 0.0)

	if _sand_collar != null:
		_sand_collar.visible = _emerge > 0.08
		var back_xz := Vector3(sin(_facing_yaw), 0.0, cos(_facing_yaw))
		_sand_collar.global_position = Vector3(raw_pos.x, ground_y - 0.24, raw_pos.z) + back_xz * 0.45
		_sand_collar.rotation.y = _facing_yaw + PI
		var mound_xz := model_scale * 0.64
		var mound_h := clampf(_emerge * 1.25, 0.25, 0.90) * model_scale
		_sand_collar.scale = Vector3(mound_xz, mound_h, mound_xz)

	_apply_jaw_pose()


func _apply_jaw_pose() -> void:
	var breath := sin(_roar_t * 6.0) * _jaw_open
	for jname: String in _jaws.keys():
		var entry: Dictionary = _jaws[jname]
		var jnode := entry["node"] as Node3D
		var open_basis := entry["open_basis"] as Basis
		var close_deg := float(JAW_CLOSE_DEG[jname])
		var extra_deg := float(JAW_ROAR_EXTRA_DEG[jname])
		var angle_deg := lerpf(close_deg, extra_deg * breath, _jaw_open)
		jnode.transform.basis = open_basis * Basis(Vector3.RIGHT, deg_to_rad(angle_deg))


func _sample_y(x: float, z: float) -> float:
	if _track != null:
		return _track.sample_height(x, z)
	return 0.0


func _place_crater(x: float, z: float, ground_y: float) -> void:
	_crater.visible = true
	_crater.global_position = Vector3(x, ground_y + 0.04, z)
	if _track != null:
		var n := _track.sample_normal(x, z)
		var fwd := Vector3.FORWARD
		if absf(n.dot(fwd)) > 0.95:
			fwd = Vector3.RIGHT
		var x_axis := n.cross(fwd).normalized()
		var z_axis := x_axis.cross(n).normalized()
		_crater.global_transform = Transform3D(Basis(x_axis, n, z_axis), Vector3(x, ground_y + 0.04, z))


func _model_path() -> String:
	if _variant == WormRules.VARIANT_BOSS:
		return BOSS_MODEL_PATH
	if _variant == WormRules.VARIANT_SPITTER:
		return SPITTER_MODEL_PATH
	return WORM_MODEL_PATH


func _model_scale() -> float:
	return BOSS_MODEL_SCALE if _variant == WormRules.VARIANT_BOSS else MODEL_SCALE


func _burrow_depth() -> float:
	return BOSS_BURROW_DEPTH if _variant == WormRules.VARIANT_BOSS else BURROW_DEPTH


func _base_bump_scale() -> Vector3:
	return BUMP_BASE_SCALE * (BOSS_BUMP_SCALE_MULT if _variant == WormRules.VARIANT_BOSS else 1.0)


func _sand_color() -> Color:
	if _variant == WormRules.VARIANT_BOSS:
		return COLOR_BOSS_SAND
	if _variant == WormRules.VARIANT_SPITTER:
		return COLOR_SPITTER_SAND
	return COLOR_SAND


func _telegraph_color() -> Color:
	if _variant == WormRules.VARIANT_BOSS:
		return COLOR_BOSS_TELEGRAPH
	if _variant == WormRules.VARIANT_SPITTER:
		return COLOR_SPITTER_TELEGRAPH
	return COLOR_TELEGRAPH


func _vulnerable_color() -> Color:
	if _variant == WormRules.VARIANT_BOSS:
		return COLOR_BOSS_VULNERABLE
	if _variant == WormRules.VARIANT_SPITTER:
		return COLOR_SPITTER_VULNERABLE
	return COLOR_VULNERABLE


func _build_worm_model() -> void:
	var model_path := _model_path()
	var packed := load(model_path) as PackedScene
	if packed == null:
		push_error("WormVisual: cannot load %s" % model_path)
		return

	_model_pivot = Node3D.new()
	_model_pivot.name = "WormModelPivot"
	_model_pivot.visible = false
	add_child(_model_pivot)

	_model_scene = packed.instantiate() as Node3D
	_model_scene.name = "ShaiHulud"
	_model_scene.rotation.y = PI
	_model_scene.scale = Vector3.ONE * _model_scale()
	_model_pivot.add_child(_model_scene)

	for node in _model_scene.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var is_mound := String(mi.name) == "sand_mound"
		mi.cast_shadow = (
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if is_mound
			else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		)
		if mi.mesh != null:
			for s in mi.mesh.get_surface_count():
				var mat := mi.get_active_material(s)
				if mat is BaseMaterial3D:
					(mat as BaseMaterial3D).vertex_color_use_as_albedo = true

	var mound := _model_scene.find_child("sand_mound", true, false) as Node3D
	if mound != null:
		mound.get_parent().remove_child(mound)
		mound.owner = null
		add_child(mound)
		_sand_collar = mound
		_sand_collar.visible = false

	for jname: String in JAW_CLOSE_DEG.keys():
		var jnode := _model_scene.find_child(jname, true, false) as Node3D
		if jnode != null:
			_jaws[jname] = {
				"node": jnode,
				"open_basis": jnode.transform.basis,
			}
	_apply_jaw_pose()


func _build_bump() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 0.8
	sphere.height = 1.6
	sphere.radial_segments = 8
	sphere.rings = 4

	_bump_mat = StandardMaterial3D.new()
	_bump_mat.albedo_color = COLOR_SAND
	_bump_mat.roughness = 0.94

	_bump = MeshInstance3D.new()
	_bump.name = "WormBump"
	_bump.mesh = sphere
	_bump.material_override = _bump_mat
	_bump.scale = BUMP_BASE_SCALE
	_bump.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_bump)


func _build_particles() -> void:
	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pmat.emission_sphere_radius = 0.65
	pmat.direction = Vector3(0.0, 1.0, 0.0)
	pmat.spread = 48.0
	pmat.initial_velocity_min = 1.4
	pmat.initial_velocity_max = 3.2
	pmat.gravity = Vector3(0.0, -5.5, 0.0)
	pmat.scale_min = 0.45
	pmat.scale_max = 1.05

	var puff_mesh := SphereMesh.new()
	puff_mesh.radius = 0.24
	puff_mesh.height = 0.48
	puff_mesh.radial_segments = 6
	puff_mesh.rings = 3

	var puff_mat := StandardMaterial3D.new()
	puff_mat.albedo_color = Color(0.84, 0.72, 0.52, 0.48)
	puff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	puff_mat.roughness = 1.0
	puff_mesh.material = puff_mat

	_particles = GPUParticles3D.new()
	_particles.name = "WormDust"
	_particles.amount = 24
	_particles.lifetime = 0.65
	_particles.emitting = false
	_particles.process_material = pmat
	_particles.draw_pass_1 = puff_mesh
	_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bump.add_child(_particles)


func _build_telegraph_ring() -> void:
	var ring := TorusMesh.new()
	ring.inner_radius = WormRules.ATTACK_RADIUS - 0.35
	ring.outer_radius = WormRules.ATTACK_RADIUS
	ring.rings = 24
	ring.ring_segments = 6

	_telegraph_mat = StandardMaterial3D.new()
	_telegraph_mat.albedo_color = TELEGRAPH_COLOR_BITE
	_telegraph_mat.emission_enabled = true
	_telegraph_mat.emission = TELEGRAPH_EMISSION_BITE
	_telegraph_mat.emission_energy_multiplier = 1.6
	_telegraph_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_telegraph_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_telegraph_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_telegraph_ring = MeshInstance3D.new()
	_telegraph_ring.name = "AttackRing"
	_telegraph_ring.mesh = ring
	_telegraph_ring.material_override = _telegraph_mat
	_telegraph_ring.scale = Vector3(1.0, 0.18, 1.0)
	_telegraph_ring.visible = false
	_telegraph_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_telegraph_ring)


func _build_crater() -> void:
	var rim := TorusMesh.new()
	rim.inner_radius = 1.35
	rim.outer_radius = 2.75
	rim.rings = 16
	rim.ring_segments = 6

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.56, 0.43, 0.28)
	mat.roughness = 0.98

	_crater = MeshInstance3D.new()
	_crater.name = "AttackCrater"
	_crater.mesh = rim
	_crater.material_override = mat
	_crater.scale = Vector3(1.0, 0.28, 1.0)
	_crater.visible = false
	_crater.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_crater)
