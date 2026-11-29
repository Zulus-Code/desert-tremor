class_name BuggyRig
extends Node3D
## Runtime rig for the Chaborz glb: wheel spin/steer pivots and a two-axis turret.
## Mesh names are the contract (docs/PLAN.md §8). Pivots are placed from mesh bounds,
## so nothing here depends on transforms authored in Blender.

const SUFFIXES: Array[String] = ["fl", "fr", "rl", "rr"]
const WHEEL_PARTS: Array[String] = ["tire_", "rim_", "hub_", "brake_"]
const TURRET_BASE_PARTS: Array[String] = [
	"turret_inner_ring", "turret_ring_grab_l", "turret_ring_grab_r", "turret_ring_grab_top",
	"turret_swivel_base", "turret_pintle_arm_0", "turret_pintle_arm_1", "turret_pintle_pin",
]
const STEERING_PARTS: Array[String] = ["steering", "steering_wheel", "wheel_hub"]

var model: Node3D
var wheel_spin: Dictionary = {}
var wheel_steer: Dictionary = {}
var turret_yaw: Node3D
var turret_pitch: Node3D
var steering_wheel: Node3D
var wheel_radius := 0.425
var wheelbase := 2.6
var track_width := 1.52
var mesh_count := 0


func setup(instance: Node3D) -> void:
	model = instance
	add_child(model)

	var by_name := {}
	for node in _meshes(model):
		by_name[String(node.name)] = node
	mesh_count = by_name.size()

	_setup_wheels(by_name)
	_setup_turret(by_name)
	_setup_steering_wheel(by_name)
	_measure()


func summary() -> String:
	return "meshes=%d wheels=%d steers=%d yaw=%s pitch=%s sw=%s r=%.3f base=%.2f track=%.2f" % [
		mesh_count, wheel_spin.size(), wheel_steer.size(),
		turret_yaw != null, turret_pitch != null, steering_wheel != null,
		wheel_radius, wheelbase, track_width,
	]


func _setup_wheels(by_name: Dictionary) -> void:
	for suffix in SUFFIXES:
		var tire: MeshInstance3D = by_name.get("tire_" + suffix)
		if tire == null:
			push_error("BuggyRig: missing tire_%s" % suffix)
			continue
		var center := _world_center(tire)

		var steer: Node3D = null
		if suffix.begins_with("f"):
			steer = _pivot("WheelSteer_" + suffix.to_upper(), center)
			wheel_steer[suffix] = steer
		var spin := _pivot("WheelSpin_" + suffix.to_upper(), center, steer)

		for part in WHEEL_PARTS:
			var mi: MeshInstance3D = by_name.get(part + suffix)
			if mi != null:
				mi.reparent(spin, true)
		wheel_spin[suffix] = spin
		if suffix == "fl":
			# Mesh-local AABB: the wheel lies flat (axle along local Y), so radius is the largest extent.
			var size := tire.get_aabb().size
			wheel_radius = maxf(size.x, maxf(size.y, size.z)) * 0.5


func _setup_turret(by_name: Dictionary) -> void:
	var ring: MeshInstance3D = by_name.get("turret_ring")
	if ring == null:
		push_error("BuggyRig: missing turret_ring")
		return
	turret_yaw = _pivot("TurretYaw", _world_center(ring))
	for part in TURRET_BASE_PARTS:
		var mi: MeshInstance3D = by_name.get(part)
		if mi != null:
			mi.reparent(turret_yaw, true)

	var pin: MeshInstance3D = by_name.get("turret_pintle_pin")
	var pitch_pos := _world_center(pin) if pin != null else turret_yaw.global_position
	turret_pitch = _pivot("TurretPitch", pitch_pos, turret_yaw)

	for key in by_name.keys():
		if String(key).begins_with("mg_"):
			(by_name[key] as MeshInstance3D).reparent(turret_pitch, true)


func _setup_steering_wheel(by_name: Dictionary) -> void:
	var sw: MeshInstance3D = null
	for candidate in STEERING_PARTS:
		sw = by_name.get(candidate)
		if sw != null:
			break
	if sw == null:
		return
	steering_wheel = _pivot("SteeringWheel", _world_center(sw))
	for part in STEERING_PARTS:
		var mi: MeshInstance3D = by_name.get(part)
		if mi != null:
			mi.reparent(steering_wheel, true)


func _measure() -> void:
	if wheel_spin.has("fl") and wheel_spin.has("rl"):
		wheelbase = absf(wheel_spin["fl"].global_position.z - wheel_spin["rl"].global_position.z)
	if wheel_spin.has("fl") and wheel_spin.has("fr"):
		track_width = absf(wheel_spin["fl"].global_position.x - wheel_spin["fr"].global_position.x)


func _pivot(node_name: String, world_position: Vector3, parent: Node3D = null) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = node_name
	if parent == null:
		add_child(pivot)
	else:
		parent.add_child(pivot)
	pivot.global_position = world_position
	return pivot


func _meshes(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for child in root.find_children("*", "MeshInstance3D", true, false):
		out.append(child as MeshInstance3D)
	return out


func _world_center(mi: MeshInstance3D) -> Vector3:
	return mi.global_transform * mi.get_aabb().get_center()
