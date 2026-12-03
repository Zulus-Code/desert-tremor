class_name BuggyRig
extends Node3D
## Runtime rig for the Chaborz glb: wheel spin/steer pivots and a two-axis turret.
## Mesh names are the contract (AGENTS.md, Hard Contracts). Pivots are placed from mesh bounds,
## so nothing here depends on transforms authored in Blender.

const SUFFIXES: Array[String] = ["fl", "fr", "rl", "rr"]
const WHEEL_PARTS: Array[String] = ["tire_", "rim_", "hub_", "brake_"]
const TURRET_BASE_PARTS: Array[String] = [
	"turret_inner_ring", "turret_ring_grab_l", "turret_ring_grab_r", "turret_ring_grab_top",
	"turret_swivel_base", "turret_pintle_arm_0", "turret_pintle_arm_1", "turret_pintle_pin",
]
const STEERING_PARTS: Array[String] = ["steering", "steering_wheel", "wheel_hub"]
const NO_SHADOW_MATERIALS: Array[String] = ["Glass", "Lamp"]
const TINY_NO_SHADOW_PREFIXES: Array[String] = [
	"roof_bolt_",
	"taillight_gh_",
	"taillight_gv_",
	"taillight_lens_",
	"fender_gill_",
	"fender_led_",
	"headlight_led_",
	"roof_spot_led_",
	"gauge_",
	"console_switch_",
	"turn_signal_",
	"shackle_pin_",
	"winch_cable_",
	"seat_slot_",
	"pax_pouch_buckle_",
	"pax_flag_",
	"mg_brake_rib_",
	"mg_sight_",
	"front_marker_",
	"rear_marker_",
]

var model: Node3D
var chassis_body: Node3D
var materials: CamoMaterials
var wheel_spin: Dictionary = {}
var wheel_steer: Dictionary = {}
var turret_yaw: Node3D
var turret_pitch: Node3D
var steering_wheel: Node3D
var _armor_node: MeshInstance3D
var wheel_radius := 0.425
var wheelbase := 2.6
var track_width := 1.52
var mesh_count := 0
var merged_count := 0


func setup(instance: Node3D) -> void:
	model = instance
	add_child(model)
	materials = CamoMaterials.new()

	var all_meshes := _meshes(model)
	var by_name := {}
	for node in all_meshes:
		by_name[String(node.name)] = node
		node.cast_shadow = (
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if _should_cast_shadow(node)
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)
		materials.register_mesh(node)
	mesh_count = by_name.size()

	var claimed := {}
	_setup_wheels(by_name, claimed)
	_setup_turret(by_name, claimed)
	_setup_steering_wheel(by_name, claimed)
	_measure()

	chassis_body = Node3D.new()
	chassis_body.name = "ChassisBody"
	add_child(chassis_body)
	for mi in all_meshes:
		if not claimed.has(mi):
			mi.reparent(chassis_body, true)

	remove_child(instance)
	instance.free()
	model = chassis_body

	_merge_direct_meshes(chassis_body, "Chassis")
	_merge_direct_meshes(turret_yaw, "TurretYaw")
	_merge_direct_meshes(turret_pitch, "TurretPitch")
	_merge_direct_meshes(steering_wheel, "SteeringWheel")
	for spin in wheel_spin.values():
		_merge_direct_meshes(spin as Node3D, (spin as Node3D).name)

	var rig_inv := global_transform.affine_inverse()
	var final_meshes := _meshes(self)
	for mi in final_meshes:
		_bake_camo_pos(mi, rig_inv)
	merged_count = final_meshes.size()


func summary() -> String:
	return "meshes=%d merged=%d wheels=%d steers=%d yaw=%s pitch=%s sw=%s r=%.3f base=%.2f track=%.2f" % [
		mesh_count, merged_count, wheel_spin.size(), wheel_steer.size(),
		turret_yaw != null, turret_pitch != null, steering_wheel != null,
		wheel_radius, wheelbase, track_width,
	]


func set_armor_plates(enabled: bool, armor_mesh: Mesh = null, armor_mat: Material = null) -> void:
	if chassis_body == null:
		return
	if not enabled:
		if _armor_node != null:
			_armor_node.visible = false
		return
	if _armor_node == null and armor_mesh != null:
		_armor_node = MeshInstance3D.new()
		_armor_node.name = "BuggyArmorPlates"
		_armor_node.mesh = armor_mesh
		if armor_mat != null:
			_armor_node.material_override = armor_mat
		_armor_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		chassis_body.add_child(_armor_node)
	if _armor_node != null:
		_armor_node.visible = true


func _setup_wheels(by_name: Dictionary, claimed: Dictionary) -> void:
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
				claimed[mi] = true
		wheel_spin[suffix] = spin
		if suffix == "fl":
			# Mesh-local AABB: the wheel lies flat (axle along local Y), so radius is the largest extent.
			var size := tire.get_aabb().size
			wheel_radius = maxf(size.x, maxf(size.y, size.z)) * 0.5


func _setup_turret(by_name: Dictionary, claimed: Dictionary) -> void:
	var ring: MeshInstance3D = by_name.get("turret_ring")
	if ring == null:
		push_error("BuggyRig: missing turret_ring")
		return
	turret_yaw = _pivot("TurretYaw", _world_center(ring))
	for part in TURRET_BASE_PARTS:
		var mi: MeshInstance3D = by_name.get(part)
		if mi != null:
			mi.reparent(turret_yaw, true)
			claimed[mi] = true

	var pin: MeshInstance3D = by_name.get("turret_pintle_pin")
	var pitch_pos := _world_center(pin) if pin != null else turret_yaw.global_position
	turret_pitch = _pivot("TurretPitch", pitch_pos, turret_yaw)

	for key in by_name.keys():
		if String(key).begins_with("mg_"):
			var mi: MeshInstance3D = by_name[key]
			mi.reparent(turret_pitch, true)
			claimed[mi] = true


func _setup_steering_wheel(by_name: Dictionary, claimed: Dictionary) -> void:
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
			claimed[mi] = true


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


func _should_cast_shadow(mi: MeshInstance3D) -> bool:
	var mat := mi.get_active_material(0)
	if mat != null and NO_SHADOW_MATERIALS.has(mat.resource_name):
		return false
	var mesh_name := String(mi.name)
	for prefix in TINY_NO_SHADOW_PREFIXES:
		if mesh_name.begins_with(prefix):
			return false
	return true


func _merge_direct_meshes(group: Node3D, label: String) -> void:
	if group == null:
		return
	var direct_meshes: Array[MeshInstance3D] = []
	for child in group.get_children():
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			if mi.mesh != null and mi.mesh.get_surface_count() == 1:
				direct_meshes.append(mi)
	if direct_meshes.size() <= 1:
		return

	var buckets := {}
	for mi in direct_meshes:
		var mat := mi.get_active_material(0)
		var mat_id := mat.get_instance_id() if mat != null else 0
		var key := "%d_%d" % [mat_id, int(mi.cast_shadow)]
		if not buckets.has(key):
			buckets[key] = {
				"material": mat,
				"cast_shadow": mi.cast_shadow,
				"meshes": [] as Array[MeshInstance3D],
			}
		(buckets[key]["meshes"] as Array[MeshInstance3D]).append(mi)

	var group_inv := group.global_transform.affine_inverse()
	var part_idx := 0
	for bucket in buckets.values():
		var list: Array[MeshInstance3D] = bucket["meshes"]
		if list.size() <= 1:
			continue

		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for mi in list:
			st.append_from(mi.mesh, 0, group_inv * mi.global_transform)
		var merged_mesh := st.commit()
		if merged_mesh == null or merged_mesh.get_surface_count() == 0:
			continue

		var mat: Material = bucket["material"]
		if mat != null:
			merged_mesh.surface_set_material(0, mat)

		var merged_mi := MeshInstance3D.new()
		merged_mi.name = "%s_merged_%d" % [label, part_idx]
		part_idx += 1
		merged_mi.mesh = merged_mesh
		merged_mi.cast_shadow = bucket["cast_shadow"]
		group.add_child(merged_mi)

		for old_mi in list:
			group.remove_child(old_mi)
			old_mi.free()


func _bake_camo_pos(mi: MeshInstance3D, rig_inv: Transform3D) -> void:
	if mi.mesh == null or mi.mesh.get_surface_count() == 0:
		return
	var mat := mi.get_active_material(0)
	if not materials.is_camo_material(mat):
		return
	var arrs := mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX]
	var rig_verts: PackedVector3Array = (rig_inv * mi.global_transform) * verts
	arrs[Mesh.ARRAY_CUSTOM0] = rig_verts.to_byte_array().to_float32_array()
	var custom_flags := Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	var baked := ArrayMesh.new()
	baked.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrs, [], {}, custom_flags)
	baked.surface_set_material(0, mat)
	mi.set_surface_override_material(0, null)
	mi.mesh = baked
