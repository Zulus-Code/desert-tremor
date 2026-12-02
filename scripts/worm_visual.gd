class_name WormVisual
extends Node3D
## Visual representation of one underground worm: sand bump, dust particles, attack telegraph ring, and persistent crater.

const BUMP_BASE_SCALE := Vector3(1.7, 0.6, 1.7)
const BUMP_HEIGHT_OFFSET := 0.05
const VULNERABLE_LIFT := 0.35
const VULNERABLE_SCALE := Vector3(1.85, 1.35, 1.85)
const WOBBLE_AMPLITUDE := 0.08
const WOBBLE_SPEED := 12.0

const COLOR_SAND := Color(0.76, 0.63, 0.42)
const COLOR_TELEGRAPH := Color(0.86, 0.46, 0.24)
const COLOR_VULNERABLE := Color(0.80, 0.30, 0.22)

var _track: DesertTrack
var _bump: MeshInstance3D
var _bump_mat: StandardMaterial3D
var _particles: GPUParticles3D
var _telegraph_ring: MeshInstance3D
var _crater: MeshInstance3D
var _wobble_t := 0.0
var _bump_world_pos := Vector3.ZERO


func _init() -> void:
	_build_bump()
	_build_particles()
	_build_telegraph_ring()
	_build_crater()


func set_terrain(track: DesertTrack) -> void:
	_track = track


func reset() -> void:
	_wobble_t = 0.0
	_bump.visible = true
	_bump.scale = BUMP_BASE_SCALE
	_bump_mat.albedo_color = COLOR_SAND
	_particles.emitting = false
	_particles.restart()
	_telegraph_ring.visible = false
	_crater.visible = false


func get_bump_world_position() -> Vector3:
	return _bump_world_pos


func update(worm: Dictionary, delta: float) -> void:
	var raw_pos: Vector3 = worm.get("pos", Vector3.ZERO)
	var ground_y := _sample_y(raw_pos.x, raw_pos.z)
	var phase := String(worm.get("phase", WormRules.PHASE_DORMANT))
	var is_dead := bool(worm.get("dead", false)) or float(worm.get("hp", WormRules.WORM_HP)) <= 0.0

	if bool(worm.get("just_attacked", false)):
		_place_crater(raw_pos.x, raw_pos.z, ground_y)

	if is_dead:
		_bump.visible = false
		_particles.emitting = false
		_telegraph_ring.visible = false
		_bump_world_pos = Vector3(raw_pos.x, ground_y + 0.3, raw_pos.z)
		return

	_bump.visible = true
	var moving := phase == WormRules.PHASE_APPROACH or phase == WormRules.PHASE_RETREAT
	var telegraphing := phase == WormRules.PHASE_ATTACK
	var vulnerable := phase == WormRules.PHASE_VULNERABLE

	var extra_y := 0.0
	var target_scale := BUMP_BASE_SCALE
	var target_color := COLOR_SAND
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
		target_scale = Vector3(1.9, 0.85, 1.9)
		target_color = COLOR_TELEGRAPH
	elif vulnerable:
		extra_y = VULNERABLE_LIFT
		target_scale = VULNERABLE_SCALE
		target_color = COLOR_VULNERABLE

	var bump_y := ground_y + BUMP_HEIGHT_OFFSET + extra_y
	_bump.global_position = Vector3(raw_pos.x + wobble_x, bump_y, raw_pos.z + wobble_z)
	_bump.scale = _bump.scale.lerp(target_scale, clampf(delta * 10.0, 0.0, 1.0))
	_bump_mat.albedo_color = _bump_mat.albedo_color.lerp(target_color, clampf(delta * 12.0, 0.0, 1.0))

	var target_lift := 0.40 if vulnerable else 0.30
	_bump_world_pos = _bump.global_position + Vector3(0.0, target_lift, 0.0)

	_particles.emitting = moving

	_telegraph_ring.visible = telegraphing
	if telegraphing:
		_telegraph_ring.global_position = Vector3(raw_pos.x, ground_y + 0.08, raw_pos.z)
		var timer := float(worm.get("phase_timer", WormRules.TELEGRAPH_SEC))
		var pulse := 0.88 + 0.12 * sin(timer * 18.0)
		_telegraph_ring.scale = Vector3(pulse, 1.0, pulse)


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

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.32, 0.14, 0.72)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.28, 0.10)
	mat.emission_energy_multiplier = 1.6
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_telegraph_ring = MeshInstance3D.new()
	_telegraph_ring.name = "AttackRing"
	_telegraph_ring.mesh = ring
	_telegraph_ring.material_override = mat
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
