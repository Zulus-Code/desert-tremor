extends Node3D
## Chaborz M-3 driving sandbox on a procedural desert rally track.

const MODEL_PATH := "res://assets/models/chaborz.glb"
const MISSION_NO := 3
const TRACK_BOUNDARY := 172.0
const MAX_SPEED_TRACK := 26.0
const MAX_SPEED_SAND := 20.0
const MAX_REVERSE := -10.0
const MAX_STEER_DEG := 25.0
const BOOST_COOLDOWN := 2.5
const BOOST_DURATION := 0.7
const BOOST_IMPULSE := 16.0
const BOOST_MIN_SPEED := 22.0
const BOOST_MAX_SPEED := 34.0

var track: DesertTrack
var rig: BuggyRig
var camera: Camera3D
var hud: GpuHud
var mission: Mission
var turret: Turret
var input := InputController.new()

var _pos := Vector3.ZERO
var _yaw := 0.0
var _speed := 0.0
var _steer_deg := 0.0
var _wheel_spin_angle := 0.0
var _boost_cd := 0.0
var _boost_active := 0.0
var _cam_shake := 0.0

var _smooth_y := 0.0
var _smooth_pitch := 0.0
var _smooth_roll := 0.0
var _susp_roll := 0.0
var _susp_pitch := 0.0
var _elapsed := 0.0

var _cam_yaw_offset := 0.0
var _cam_pitch_deg := 20.0
var _cam_dist := 8.2


func _ready() -> void:
	_build_world()
	_build_buggy()
	_build_camera()
	_build_hud()
	_build_combat_and_mission()
	_reset_buggy()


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
	camera.fov = 60.0
	camera.far = 350.0
	add_child(camera)


func _build_hud() -> void:
	hud = GpuHud.new()
	hud.name = "GpuHud"
	add_child(hud)


func _build_combat_and_mission() -> void:
	turret = Turret.new()
	turret.name = "Turret"
	add_child(turret)

	mission = Mission.new()
	mission.name = "Mission"
	add_child(mission)
	mission.setup(track, self, MISSION_NO)


func _reset_buggy() -> void:
	_pos = track.get_start_position()
	_yaw = 0.0
	_speed = 0.0
	_steer_deg = 0.0
	_boost_cd = 0.0
	_boost_active = 0.0
	_cam_shake = 0.0
	_smooth_y = _pos.y
	_smooth_pitch = 0.0
	_smooth_roll = 0.0
	_cam_yaw_offset = 0.0
	_sync_rig_transform(1.0)
	_update_camera(1.0)


func _unhandled_input(event: InputEvent) -> void:
	input.handle_event(event)


func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	_elapsed += dt
	if rig == null:
		return

	input.poll()
	if input.restart_pressed:
		_reset_buggy()
		if turret != null:
			turret.reset()
		if mission != null:
			mission.reset()
		return

	_cam_dist = clampf(_cam_dist + input.zoom_delta, 4.5, 14.0)
	_cam_yaw_offset = wrapf(_cam_yaw_offset - input.mouse_orbit_delta.x * 0.0055 - input.camera_stick.x * 2.0 * dt, -PI, PI)
	_cam_pitch_deg = clampf(_cam_pitch_deg + input.mouse_orbit_delta.y * 0.25 + input.camera_stick.y * 50.0 * dt, 6.0, 52.0)

	var mission_failed := mission != null and mission.is_failed()
	_update_boost(dt, mission_failed)

	var on_track := track.is_on_track(_pos.x, _pos.z)
	if mission_failed:
		_speed = move_toward(_speed, 0.0, 24.0 * dt)
		_pos += Vector3(-sin(_yaw), 0.0, -cos(_yaw)) * (_speed * dt)
	else:
		_update_driving(dt, on_track)

	_sync_rig_transform(dt)
	_update_rig_joints(dt)
	_cam_shake = maxf(0.0, _cam_shake - dt * 1.4)
	_update_camera(dt)
	track.update_dust(dt, rig, _speed)

	var boosting := _boost_active > 0.0
	var buggy_fwd := -rig.global_transform.basis.z
	var worms: Array[Dictionary] = []
	var bump_positions: Dictionary = {}
	var mission_info: Dictionary = {}
	if mission != null and mission.active:
		mission_info = mission.update(dt, rig.global_position, buggy_fwd, _speed, boosting, input)
		worms = mission_info["worms"]
		bump_positions = mission_info["bump_positions"]
		if bool(mission_info.get("just_exploded", false)):
			_cam_shake = 0.55
		elif bool(mission_info.get("just_hit", false)):
			_cam_shake = 0.35

	var weapon_info: Dictionary = {}
	if turret != null:
		var reward_mult := float(mission_info.get("damage_mult_reward", 1.0))
		if reward_mult > turret.damage_mult:
			turret.damage_mult = reward_mult
		if not mission_failed:
			weapon_info = turret.step(dt, rig, track, input, worms, bump_positions)

	if hud != null:
		hud.set_drive_status(_speed, on_track, input.active_device, _boost_cd, boosting)
		if not mission_info.is_empty():
			if bool(mission_info.get("radar_upgrade", false)):
				hud.set_radar_upgrade(true)
			hud.set_radar(mission_info["pings"], float(mission_info["max_range"]))
			hud.set_combat_status(
				int(mission_info["worms_alive"]),
				int(mission_info["worms_total"]),
				float(mission_info["player_hp"]),
				float(mission_info["noise_radius"]),
				String(mission_info["objective"]),
				String(mission_info["notice"]),
				bool(mission_info["completed"]),
				bool(mission_info["failed"]),
				input.active_device,
				mission_info
			)
		else:
			hud.set_radar_visible(false)
		hud.update_reticle(camera, weapon_info, input.active_device)


func _update_boost(dt: float, disabled: bool) -> void:
	_boost_cd = maxf(0.0, _boost_cd - dt)
	_boost_active = maxf(0.0, _boost_active - dt)
	if not disabled and input.boost_held and _boost_cd <= 0.0:
		_boost_cd = BOOST_COOLDOWN
		_boost_active = BOOST_DURATION
		_speed = clampf(maxf(_speed, 0.0) + BOOST_IMPULSE, BOOST_MIN_SPEED, BOOST_MAX_SPEED)
		input.rumble(0.32, 0.55, 0.16)


func _update_driving(dt: float, on_track: bool) -> void:
	var throttle := input.throttle
	var steer_input := input.steer

	var speed_ratio := clampf(absf(_speed) / MAX_SPEED_TRACK, 0.0, 1.0)
	var max_steer := lerpf(MAX_STEER_DEG, 15.0, speed_ratio * 0.72)
	var target_steer := steer_input * max_steer
	var steer_rate := 140.0 if absf(steer_input) > 0.01 else 185.0
	_steer_deg = move_toward(_steer_deg, target_steer, steer_rate * dt)

	var max_fwd := MAX_SPEED_TRACK if on_track else MAX_SPEED_SAND
	var boosting := _boost_active > 0.0
	var prev_speed := _speed
	if throttle > 0.02:
		if _speed < 0.0:
			_speed = move_toward(_speed, 0.0, 24.0 * dt)
		else:
			var accel := (14.0 if on_track else 10.5) * throttle
			var target_cap := max_fwd * throttle + 4.0 * (1.0 - throttle)
			if _speed <= target_cap:
				_speed = minf(_speed + accel * dt, target_cap)
			elif not boosting:
				_speed = move_toward(_speed, target_cap, 8.0 * dt)
	elif throttle < -0.02:
		var rev := -throttle
		if _speed > 0.4:
			_speed = move_toward(_speed, 0.0, 26.0 * rev * dt)
		else:
			_speed = maxf(_speed - 9.0 * rev * dt, MAX_REVERSE * rev)
	else:
		var drag := (3.2 if on_track else 5.5) * (0.3 if boosting else 1.0)
		_speed = move_toward(_speed, 0.0, drag * dt)

	if not boosting and not on_track and _speed > max_fwd:
		_speed = move_toward(_speed, max_fwd, 8.0 * dt)

	var steer_rad := deg_to_rad(_steer_deg)
	var grip := 1.0 if on_track else 0.88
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
	var basis := Basis(Vector3.UP, _yaw) * Basis.from_euler(Vector3(_smooth_pitch, 0.0, _smooth_roll))
	rig.global_transform = Transform3D(basis, Vector3(_pos.x, _smooth_y + heave, _pos.z))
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
	var k := 1.0 if dt >= 0.99 else (1.0 - exp(-8.0 * dt))
	var looking_manually := input.camera_stick.length() > 0.05 or input.mouse_orbit_delta.length_squared() > 0.1
	if not looking_manually and absf(_speed) > 0.8:
		_cam_yaw_offset = lerpf(_cam_yaw_offset, 0.0, 1.0 - exp(-2.5 * dt))

	var orbit_yaw := _yaw + _cam_yaw_offset
	var pitch_rad := deg_to_rad(_cam_pitch_deg)
	var horiz := cos(pitch_rad) * _cam_dist
	var vert := sin(pitch_rad) * _cam_dist
	var offset := Vector3(sin(orbit_yaw) * horiz, vert, cos(orbit_yaw) * horiz)

	var target := rig.global_position + Vector3(0.0, 1.4, 0.0)
	target += Vector3(-sin(_yaw), 0.0, -cos(_yaw)) * clampf(_speed * 0.1, -0.8, 2.0)

	var desired_pos := target + offset
	if _cam_shake > 0.01:
		desired_pos += Vector3(
			sin(_elapsed * 52.0) * _cam_shake * 0.35,
			cos(_elapsed * 43.0) * _cam_shake * 0.25,
			sin(_elapsed * 37.0) * _cam_shake * 0.35
		)
	desired_pos.y = maxf(desired_pos.y, track.sample_height(desired_pos.x, desired_pos.z) + 0.85)
	camera.global_position = camera.global_position.lerp(desired_pos, k) if dt < 0.99 else desired_pos
	camera.look_at(target)
