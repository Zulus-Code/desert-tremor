extends Node3D
## First Godot slice: desert ground, light, orbiting camera and the Chaborz buggy
## rigged at runtime. No gameplay yet — this proves the glb, the rig and the loop.

const MODEL_PATH := "res://assets/models/chaborz.glb"

var rig: BuggyRig
var camera: Camera3D
var elapsed := 0.0
var speed := 6.5
var steer_deg := 0.0
var turret_yaw_deg := 0.0
var turret_pitch_deg := 6.0


func _ready() -> void:
	_build_world()
	_build_buggy()
	_build_camera()


func _build_world() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.33, 0.52, 0.72)
	sky_material.sky_horizon_color = Color(0.78, 0.74, 0.64)
	sky_material.ground_bottom_color = Color(0.62, 0.53, 0.38)
	var sky := Sky.new()
	sky.sky_material = sky_material

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
	sun.light_energy = 1.5
	sun.shadow_enabled = true
	add_child(sun)

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(240.0, 240.0)
	ground.mesh = plane
	var sand := StandardMaterial3D.new()
	sand.albedo_color = Color(0.76, 0.66, 0.47)
	sand.roughness = 1.0
	ground.material_override = sand
	add_child(ground)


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
	camera.fov = 55.0
	add_child(camera)
	_place_camera(0.0)


func _place_camera(angle: float) -> void:
	var radius := 7.5
	var height := 3.4
	var pos := Vector3(sin(angle) * radius, height, cos(angle) * radius)
	camera.look_at_from_position(pos, Vector3(0.0, 1.1, 0.0))


func _process(delta: float) -> void:
	elapsed += delta
	if rig == null:
		return

	speed = 6.5 + sin(elapsed * 0.35) * 2.5
	steer_deg = sin(elapsed * 0.5) * 22.0
	turret_yaw_deg = sin(elapsed * 0.45) * 120.0
	turret_pitch_deg = 6.0 + sin(elapsed * 0.8) * 14.0

	var spin_speed := speed / rig.wheel_radius
	for suffix in rig.wheel_spin:
		var wheel: Node3D = rig.wheel_spin[suffix]
		wheel.rotation.x -= spin_speed * delta
	for suffix in rig.wheel_steer:
		var steer: Node3D = rig.wheel_steer[suffix]
		steer.rotation.y = deg_to_rad(steer_deg)

	if rig.turret_yaw != null:
		rig.turret_yaw.rotation.y = deg_to_rad(turret_yaw_deg)
	if rig.turret_pitch != null:
		rig.turret_pitch.rotation.x = -deg_to_rad(turret_pitch_deg)
	if rig.steering_wheel != null:
		rig.steering_wheel.rotation.z = -deg_to_rad(steer_deg) * 3.0

	_place_camera(elapsed * 0.12)
