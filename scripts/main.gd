extends Node3D
## Drivable Chaborz buggy on a procedural sandy rally track with chase/gunner/orbit camera.

const MODEL_PATH := "res://assets/models/chaborz.glb"
const TRACK_BOUNDARY := 172.0
const MAX_SPEED_TRACK := 24.0
const MAX_SPEED_SAND := 15.5
const MAX_REVERSE := -9.0
const MAX_STEER_DEG := 25.0
const CAM_MODE_NAMES: Array[String] = ["Погоня", "Турель", "Свободная"]

var track: DesertTrack
var rig: BuggyRig
var camera: Camera3D
var hud: GpuHud

var _pos := Vector3.ZERO
var _yaw := 0.0
var _speed := 0.0
var _steer_deg := 0.0
var _wheel_spin_angle := 0.0
var _turret_yaw_deg := 0.0
var _turret_pitch_deg := 6.0

var _smooth_y := 0.0
var _smooth_pitch := 0.0
var _smooth_roll := 0.0
var _susp_roll := 0.0
var _susp_pitch := 0.0
var _elapsed := 0.0

var _cam_mode := 0
var _cam_yaw_offset := 0.0
var _cam_pitch_deg := 18.0
var _cam_dist := 7.2
var _cam_world_yaw := 0.0
var _dragging := false
var _theme := "desert"
var _headlights := true


func _ready() -> void:
	_build_world()
	_build_buggy()
	_build_camera()
	_build_hud()
	_reset_to_start()


func _build_world() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.31, 0.51, 0.72)
	sky_material.sky_horizon_color = Color(0.82, 0.76, 0.64)
	sky_material.ground_bottom_color = Color(0.62, 0.53, 0.38)
	var sky := Sky.new()
	sky.sky_material = sky_material

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.fog_enabled = true
	env.fog_light_color = Color(0.85, 0.77, 0.62)
	env.fog_density = 0.0042
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
	sun.light_energy = 1.5
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_split_1 = 0.4
	sun.directional_shadow_max_distance = 35.0
	add_child(sun)

	track = DesertTrack.new()
	track.name = "DesertTrack"
	add_child(track)
	track.build()


func _build_buggy() -> void:
	var packed: PackedScene = load(MODEL_PATH)
	if packed == null:
		push_error("main: cannot load %s" % MODEL_PATH)
		return
	var instance := packed.instantiate() as Node3D
	rig = BuggyRig.new()
	rig.name = "BuggyRig"
	add_child(rig)
	rig.setup(instance)
	print("BuggyRig ready: ", rig.summary())


func _build_camera() -> void:
	camera = Camera3D.new()
	camera.fov = 58.0
	camera.far = 350.0
	add_child(camera)


func _build_hud() -> void:
	hud = GpuHud.new()
	hud.name = "GpuHud"
	add_child(hud)


func _reset_to_start() -> void:
	_pos = track.get_start_position()
	_yaw = 0.0
	_speed = 0.0
	_steer_deg = 0.0
	_smooth_y = _pos.y
	_smooth_pitch = 0.0
	_smooth_roll = 0.0
	_cam_yaw_offset = 0.0
	_cam_world_yaw = 0.0
	_sync_rig_transform(1.0)
	_update_camera(1.0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cam_dist = maxf(3.8, _cam_dist - 0.65)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cam_dist = minf(15.0, _cam_dist + 0.65)
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		if _cam_mode == 2:
			_cam_world_yaw -= mm.relative.x * 0.0055
		else:
			_cam_yaw_offset = wrapf(_cam_yaw_offset - mm.relative.x * 0.0055, -PI, PI)
		_cam_pitch_deg = clampf(_cam_pitch_deg + mm.relative.y * 0.25, 4.0, 58.0)
	elif event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo:
			match k.keycode:
				KEY_C:
					_cam_mode = (_cam_mode + 1) % CAM_MODE_NAMES.size()
					if _cam_mode == 2:
						_cam_world_yaw = _yaw + _cam_yaw_offset
				KEY_H:
					_headlights = not _headlights
					if rig != null and rig.materials != null:
						rig.materials.set_headlights(_headlights)
				KEY_T:
					_theme = "forest" if _theme == "desert" else "desert"
					if rig != null and rig.materials != null:
						rig.materials.apply_theme(_theme)
				KEY_BACKSPACE:
					_reset_to_start()


func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	_elapsed += dt
	if rig == null:
		return

	var on_track := track.is_on_track(_pos.x, _pos.z)
	_update_driving(dt, on_track)
	_update_turret(dt)
	_sync_rig_transform(dt)
	_update_rig_joints(dt)
	_update_camera(dt)
	track.update_dust(dt, rig, _speed)

	if hud != null:
		hud.set_drive_status(_speed, on_track, CAM_MODE_NAMES[_cam_mode])


func _update_driving(dt: float, on_track: bool) -> void:
	var throttle := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		throttle += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		throttle -= 1.0

	var steer_input := 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		steer_input += 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		steer_input -= 1.0

	var handbrake := Input.is_key_pressed(KEY_SPACE)

	# Reduce max steering slightly at high speed for stable handling.
	var speed_ratio := clampf(absf(_speed) / MAX_SPEED_TRACK, 0.0, 1.0)
	var max_steer := lerpf(MAX_STEER_DEG, 14.0, speed_ratio * 0.8)
	var target_steer := steer_input * max_steer
	var steer_rate := 135.0 if absf(steer_input) > 0.01 else 175.0
	_steer_deg = move_toward(_steer_deg, target_steer, steer_rate * dt)

	var max_fwd := MAX_SPEED_TRACK if on_track else MAX_SPEED_SAND
	var prev_speed := _speed
	if handbrake:
		_speed = move_toward(_speed, 0.0, 26.0 * dt)
	elif throttle > 0.0:
		if _speed < 0.0:
			_speed = move_toward(_speed, 0.0, 22.0 * dt)
		else:
			var accel := 12.5 if on_track else 8.8
			_speed = minf(_speed + accel * dt, max_fwd)
	elif throttle < 0.0:
		if _speed > 0.4:
			_speed = move_toward(_speed, 0.0, 22.0 * dt)
		else:
			_speed = maxf(_speed - 8.0 * dt, MAX_REVERSE)
	else:
		var drag := 3.6 if on_track else 7.2
		_speed = move_toward(_speed, 0.0, drag * dt)

	if not on_track and _speed > max_fwd:
		_speed = move_toward(_speed, max_fwd, 9.5 * dt)

	var steer_rad := deg_to_rad(_steer_deg)
	var grip := 1.0 if on_track else 0.82
	if handbrake and absf(_speed) > 2.0:
		grip = 1.25
	var yaw_rate := (_speed / maxf(rig.wheelbase, 0.5)) * tan(steer_rad) * grip
	_yaw = wrapf(_yaw + yaw_rate * dt, -PI, PI)

	var forward := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	_pos += forward * (_speed * dt)
	if absf(_pos.x) > TRACK_BOUNDARY or absf(_pos.z) > TRACK_BOUNDARY:
		_pos.x = clampf(_pos.x, -TRACK_BOUNDARY, TRACK_BOUNDARY)
		_pos.z = clampf(_pos.z, -TRACK_BOUNDARY, TRACK_BOUNDARY)
		_speed *= 0.4

	var accel_lon := (_speed - prev_speed) / maxf(dt, 0.001)
	var target_susp_pitch := clampf(-accel_lon * 0.0032, -0.045, 0.045)
	var target_susp_roll := clampf(-steer_rad * clampf(_speed / 12.0, -1.0, 1.0) * 0.14, -0.07, 0.07)
	var susp_k := 1.0 - exp(-10.0 * dt)
	_susp_pitch = lerpf(_susp_pitch, target_susp_pitch, susp_k)
	_susp_roll = lerpf(_susp_roll, target_susp_roll, susp_k)


func _update_turret(dt: float) -> void:
	if Input.is_key_pressed(KEY_Q):
		_turret_yaw_deg = wrapf(_turret_yaw_deg + 80.0 * dt, -180.0, 180.0)
	if Input.is_key_pressed(KEY_E):
		_turret_yaw_deg = wrapf(_turret_yaw_deg - 80.0 * dt, -180.0, 180.0)
	if Input.is_key_pressed(KEY_R):
		_turret_pitch_deg = clampf(_turret_pitch_deg + 32.0 * dt, -12.0, 26.0)
	if Input.is_key_pressed(KEY_F):
		_turret_pitch_deg = clampf(_turret_pitch_deg - 32.0 * dt, -12.0, 26.0)


func _sync_rig_transform(dt: float) -> void:
	var hx := rig.track_width * 0.5
	var hz := rig.wheelbase * 0.5
	var fwd := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	var right := Vector3(cos(_yaw), 0.0, -sin(_yaw))

	var fl_p := _pos - right * hx + fwd * hz
	var fr_p := _pos + right * hx + fwd * hz
	var rl_p := _pos - right * hx - fwd * hz
	var rr_p := _pos + right * hx - fwd * hz

	var h_fl := track.sample_height(fl_p.x, fl_p.z)
	var h_fr := track.sample_height(fr_p.x, fr_p.z)
	var h_rl := track.sample_height(rl_p.x, rl_p.z)
	var h_rr := track.sample_height(rr_p.x, rr_p.z)

	var target_y := (h_fl + h_fr + h_rl + h_rr) * 0.25
	var target_pitch := atan2((h_fl + h_fr - h_rl - h_rr) * 0.5, rig.wheelbase)
	var target_roll := atan2((h_fr + h_rr - h_fl - h_rl) * 0.5, rig.track_width)

	var k := 1.0 if dt >= 0.99 else (1.0 - exp(-15.0 * dt))
	_smooth_y = lerpf(_smooth_y, target_y, k)
	_smooth_pitch = lerpf(_smooth_pitch, target_pitch, k)
	_smooth_roll = lerpf(_smooth_roll, target_roll, k)

	var heave := clampf(absf(_speed) / 10.0, 0.0, 1.0) * sin(_elapsed * 9.5) * 0.012
	rig.global_position = Vector3(_pos.x, _smooth_y + heave, _pos.z)
	rig.global_transform.basis = Basis(Vector3.UP, _yaw) * Basis.from_euler(
		Vector3(_smooth_pitch, 0.0, _smooth_roll)
	)
	if rig.chassis_body != null:
		rig.chassis_body.rotation.x = _susp_pitch
		rig.chassis_body.rotation.z = _susp_roll


func _update_rig_joints(dt: float) -> void:
	var spin_vel := _speed / maxf(rig.wheel_radius, 0.1)
	_wheel_spin_angle = fmod(_wheel_spin_angle + spin_vel * dt, TAU * 100.0)
	for suffix in rig.wheel_spin:
		var wheel: Node3D = rig.wheel_spin[suffix]
		wheel.rotation.x = -_wheel_spin_angle

	var ack := _ackermann_angles(deg_to_rad(_steer_deg))
	if rig.wheel_steer.has("fl"):
		(rig.wheel_steer["fl"] as Node3D).rotation.y = ack.x
	if rig.wheel_steer.has("fr"):
		(rig.wheel_steer["fr"] as Node3D).rotation.y = ack.y

	if rig.turret_yaw != null:
		rig.turret_yaw.rotation.y = deg_to_rad(_turret_yaw_deg)
	if rig.turret_pitch != null:
		rig.turret_pitch.rotation.x = -deg_to_rad(_turret_pitch_deg)
	if rig.steering_wheel != null:
		rig.steering_wheel.rotation.z = -deg_to_rad(_steer_deg) * 2.4


func _ackermann_angles(center_rad: float) -> Vector2:
	if absf(center_rad) < 0.001:
		return Vector2.ZERO
	var l := rig.wheelbase
	var w := rig.track_width * 0.65
	var r := l / tan(absf(center_rad))
	var inner := atan(l / maxf(0.4, r - w * 0.5))
	var outer := atan(l / (r + w * 0.5))
	var max_rad := deg_to_rad(28.0)
	if center_rad > 0.0:
		return Vector2(minf(inner, max_rad), minf(outer, max_rad))
	return Vector2(-minf(outer, max_rad), -minf(inner, max_rad))


func _update_camera(dt: float) -> void:
	var k := 1.0 if dt >= 0.99 else (1.0 - exp(-8.5 * dt))
	if _cam_mode == 1:
		# Gunner view over turret
		var tyaw := _yaw + deg_to_rad(_turret_yaw_deg)
		var back := Vector3(sin(tyaw), 0.0, cos(tyaw))
		var anchor := rig.global_position + Vector3(0.0, 1.75, 0.0)
		var goal := anchor + back * 2.6 + Vector3(0.0, 0.65, 0.0)
		goal.y = maxf(goal.y, track.sample_height(goal.x, goal.z) + 0.7)
		camera.global_position = camera.global_position.lerp(goal, k) if dt < 0.99 else goal
		camera.look_at(anchor - back * 6.0)
		return

	var look_back := Input.is_key_pressed(KEY_V)
	if _cam_mode == 0 and not _dragging and not look_back and absf(_speed) > 0.8:
		_cam_yaw_offset = lerpf(_cam_yaw_offset, 0.0, 1.0 - exp(-2.4 * dt))

	var orbit_yaw := _cam_world_yaw if _cam_mode == 2 else (_yaw + _cam_yaw_offset + (PI if look_back else 0.0))
	var pitch_rad := deg_to_rad(_cam_pitch_deg)
	var horiz := cos(pitch_rad) * _cam_dist
	var vert := sin(pitch_rad) * _cam_dist
	var offset := Vector3(sin(orbit_yaw) * horiz, vert, cos(orbit_yaw) * horiz)

	var target := rig.global_position + Vector3(0.0, 1.25, 0.0)
	if _cam_mode == 0 and not look_back:
		target += Vector3(-sin(_yaw), 0.0, -cos(_yaw)) * clampf(_speed * 0.12, -1.0, 2.2)

	var desired_pos := target + offset
	desired_pos.y = maxf(desired_pos.y, track.sample_height(desired_pos.x, desired_pos.z) + 0.85)
	camera.global_position = camera.global_position.lerp(desired_pos, k) if dt < 0.99 else desired_pos
	camera.look_at(target)
