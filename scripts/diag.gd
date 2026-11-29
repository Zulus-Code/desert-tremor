extends SceneTree
## Diagnostics: dump node types, names and AABB sizes for wheel/turret parts.

func _init() -> void:
	var packed := load("res://assets/models/chaborz.glb") as PackedScene
	var inst := packed.instantiate()
	var all := inst.find_children("*", "", true, false)
	print("total nodes: ", all.size())
	for node in all:
		var n := String(node.name)
		if n.contains("wheel") or n.contains("turret") or n.contains("tire") or n.contains("rim_") or n.contains("steer"):
			var line := "%s | %s" % [n, node.get_class()]
			if node is MeshInstance3D:
				var size: Vector3 = (node as MeshInstance3D).get_aabb().size
				line += " | aabb=%.3f,%.3f,%.3f | gpos=%s" % [size.x, size.y, size.z, node.global_position]
			print(line)
	quit()
