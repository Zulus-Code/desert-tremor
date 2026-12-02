class_name Mission
extends Node
## Mission 1 ("Пропавший скот"): ranch gate, field funnel, 3 worms, player HP, radio lines, and 8m report zone.

const PLAYER_MAX_HP := 100.0
const RADAR_MAX_RANGE := 60.0
const REPORT_RADIUS := 8.0
const RADIO_LINE_DURATION := 4.5
const RADIO_COMPLETE_DURATION := 5.0

const GATE_POS_XZ := Vector2(0.0, -26.0)
const FUNNEL_POS_XZ := Vector2(16.0, -86.0)
const WORM_SPAWNS_XZ: Array[Vector2] = [
	Vector2(10.0, -72.0),
	Vector2(24.0, -84.0),
	Vector2(14.0, -98.0),
]

const RADIO_INTRO_VAL := "Вэл: «Ребята из PSS, у ворот ранчо огромная воронка — за ночь пропал весь скот!»"
const RADIO_INTRO_RHONDA := "Ронда: «Вижу три отметки на сейсморадаре. Это грабоиды — бей турелью в окно после выныривания!»"
const RADIO_COMPLETE_RHONDA := "Ронда: «Чистая работа, Барсук. Сейсмика утихла — выезд закрыт, кредиты начислены.»"

var worms: Array[Dictionary] = []
var player_hp := PLAYER_MAX_HP
var failed := false
var completed := false
var active := true

var _track: DesertTrack
var _props_root: Node3D
var _visuals: Array[WormVisual] = []
var _report_ring: MeshInstance3D
var _radio_queue: Array[Dictionary] = []
var _radio_text := ""
var _radio_timer := 0.0
var _elapsed := 0.0


func setup(track: DesertTrack, world_parent: Node3D) -> void:
	_track = track
	_props_root = Node3D.new()
	_props_root.name = "MissionProps"
	world_parent.add_child(_props_root)

	_build_ranch_gate()
	_build_field_funnel()
	_build_report_ring()
	_build_worm_visuals()
	reset()


func reset() -> void:
	player_hp = PLAYER_MAX_HP
	failed = false
	completed = false
	_elapsed = 0.0
	_radio_queue.clear()
	_radio_text = ""
	_radio_timer = 0.0

	worms.clear()
	for i in WORM_SPAWNS_XZ.size():
		var sp := WORM_SPAWNS_XZ[i]
		var y := _track.sample_height(sp.x, sp.y) if _track != null else 0.0
		var w := {
			"id": "worm_%d" % i,
			"label": "Грабоид %d" % (i + 1),
			"pos": Vector3(sp.x, y, sp.y),
			"phase": WormRules.PHASE_DORMANT,
			"hp": WormRules.WORM_HP,
			"dead": false,
			"just_attacked": false,
		}
		worms.append(w)
		if i < _visuals.size():
			_visuals[i].reset()
			_visuals[i].update(w, 0.0)

	if _report_ring != null:
		_report_ring.visible = false

	_queue_radio(RADIO_INTRO_VAL, RADIO_LINE_DURATION)
	_queue_radio(RADIO_INTRO_RHONDA, RADIO_LINE_DURATION)


func update(
	delta: float,
	buggy_pos: Vector3,
	buggy_fwd: Vector3,
	speed: float,
	boosting: bool,
	input: InputController
) -> Dictionary:
	_elapsed += delta
	_step_radio(delta)

	var noise := WormRules.noise_radius(speed, boosting)
	var bump_positions: Dictionary = {}
	var just_hit := false

	if active and not failed:
		var player_state := {
			"pos": buggy_pos,
			"speed": speed,
			"boosting": boosting,
			"noise_radius": noise,
		}
		for i in worms.size():
			var next_w := WormRules.step_worm(worms[i], player_state, delta)
			if bool(next_w.get("just_attacked", false)):
				var atk: Dictionary = next_w.get("last_attack", {})
				if bool(atk.get("hit", false)):
					var dmg := float(atk.get("damage", WormRules.DAMAGE_PER_HIT))
					player_hp = maxf(0.0, player_hp - dmg)
					just_hit = true
					if input != null:
						input.rumble(0.65, 0.90, 0.28)
					if player_hp <= 0.0:
						failed = true
			worms[i] = next_w

	for i in worms.size():
		if i < _visuals.size():
			_visuals[i].update(worms[i], delta)
			bump_positions[String(worms[i]["id"])] = _visuals[i].get_bump_world_position()

	var alive_count := _count_alive_worms()
	var returning := active and alive_count == 0 and not failed and not completed
	if _report_ring != null:
		_report_ring.visible = returning
		if returning:
			var pulse := 0.96 + 0.04 * sin(_elapsed * 4.5)
			_report_ring.scale = Vector3(pulse, 0.25, pulse)

	if returning and _is_in_report_zone(buggy_pos):
		completed = true
		if _report_ring != null:
			_report_ring.visible = false
		_radio_queue.clear()
		_play_radio_now(RADIO_COMPLETE_RHONDA, RADIO_COMPLETE_DURATION)
		if input != null:
			input.rumble(0.25, 0.45, 0.22)

	var pings := WormRules.radar_pings(worms, buggy_pos, buggy_fwd, RADAR_MAX_RANGE)
	return {
		"worms": worms,
		"bump_positions": bump_positions,
		"pings": pings,
		"max_range": RADAR_MAX_RANGE,
		"noise_radius": noise,
		"player_hp": player_hp,
		"worms_alive": alive_count,
		"worms_total": worms.size(),
		"objective": _current_objective(alive_count),
		"notice": _radio_text,
		"completed": completed,
		"failed": failed,
		"just_hit": just_hit,
	}


func get_bump_positions() -> Dictionary:
	var out: Dictionary = {}
	for i in worms.size():
		if i < _visuals.size():
			out[String(worms[i]["id"])] = _visuals[i].get_bump_world_position()
	return out


func is_failed() -> bool:
	return failed


func _count_alive_worms() -> int:
	var count := 0
	for w in worms:
		if not bool(w.get("dead", false)) and float(w.get("hp", WormRules.WORM_HP)) > 0.0:
			count += 1
	return count


func _is_in_report_zone(buggy_pos: Vector3) -> bool:
	var dx := buggy_pos.x - GATE_POS_XZ.x
	var dz := buggy_pos.z - GATE_POS_XZ.y
	return sqrt(dx * dx + dz * dz) <= REPORT_RADIUS


func _current_objective(alive_count: int) -> String:
	if failed:
		return "Багги уничтожен"
	if completed:
		return "Миссия выполнена"
	if alive_count == 0:
		return "Вернись к воротам"
	return "Уничтожь грабоидов у воронки"


func _queue_radio(text: String, duration: float) -> void:
	if _radio_timer <= 0.0 and _radio_text.is_empty():
		_play_radio_now(text, duration)
	else:
		_radio_queue.append({"text": text, "duration": duration})


func _play_radio_now(text: String, duration: float) -> void:
	_radio_text = text
	_radio_timer = duration


func _step_radio(delta: float) -> void:
	if _radio_timer <= 0.0:
		return
	_radio_timer -= delta
	if _radio_timer <= 0.0:
		if _radio_queue.is_empty():
			_radio_text = ""
			_radio_timer = 0.0
		else:
			var nxt: Dictionary = _radio_queue.pop_front()
			_play_radio_now(String(nxt["text"]), float(nxt["duration"]))


func _build_worm_visuals() -> void:
	for i in WORM_SPAWNS_XZ.size():
		var vis := WormVisual.new()
		vis.name = "WormVisual_%d" % i
		vis.set_terrain(_track)
		_props_root.add_child(vis)
		_visuals.append(vis)


func _build_ranch_gate() -> void:
	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.42, 0.29, 0.17)
	wood_mat.roughness = 0.88

	var rail_mat := StandardMaterial3D.new()
	rail_mat.albedo_color = Color(0.50, 0.36, 0.22)
	rail_mat.roughness = 0.90

	var gx := GATE_POS_XZ.x
	var gz := GATE_POS_XZ.y
	var half_span := 6.2
	var post_h := 5.0

	var post_mesh := CylinderMesh.new()
	post_mesh.top_radius = 0.22
	post_mesh.bottom_radius = 0.25
	post_mesh.height = post_h
	post_mesh.radial_segments = 8

	var left_y := _sample_y(gx - half_span, gz)
	var right_y := _sample_y(gx + half_span, gz)
	var top_y := maxf(left_y, right_y) + post_h - 0.18

	for side: float in [-1.0, 1.0]:
		var px := gx + side * half_span
		var py := _sample_y(px, gz)
		var post := MeshInstance3D.new()
		post.name = "RanchGatePost_%s" % ("L" if side < 0.0 else "R")
		post.mesh = post_mesh
		post.material_override = wood_mat
		post.position = Vector3(px, py + post_h * 0.5, gz)
		_props_root.add_child(post)

	var crossbar_mesh := BoxMesh.new()
	crossbar_mesh.size = Vector3(half_span * 2.0 + 1.0, 0.34, 0.34)
	var crossbar := MeshInstance3D.new()
	crossbar.name = "RanchGateCrossbar"
	crossbar.mesh = crossbar_mesh
	crossbar.material_override = wood_mat
	crossbar.position = Vector3(gx, top_y, gz)
	_props_root.add_child(crossbar)

	# 6 fence sections: 3 extending left, 3 extending right.
	var fence_post_mesh := CylinderMesh.new()
	fence_post_mesh.top_radius = 0.12
	fence_post_mesh.bottom_radius = 0.14
	fence_post_mesh.height = 1.5
	fence_post_mesh.radial_segments = 6

	var section_len := 4.0
	for side: float in [-1.0, 1.0]:
		for s in 3:
			var x0 := gx + side * (half_span + float(s) * section_len)
			var x1 := gx + side * (half_span + float(s + 1) * section_len)
			var y0 := _sample_y(x0, gz)
			var y1 := _sample_y(x1, gz)

			var fpost := MeshInstance3D.new()
			fpost.name = "FencePost_%s_%d" % ["L" if side < 0.0 else "R", s]
			fpost.mesh = fence_post_mesh
			fpost.material_override = wood_mat
			fpost.position = Vector3(x1, y1 + 0.72, gz)
			_props_root.add_child(fpost)

			var ax := minf(x0, x1)
			var bx := maxf(x0, x1)
			var ay := y0 if x0 <= x1 else y1
			var by := y1 if x0 <= x1 else y0
			var dx := bx - ax
			var dy := by - ay
			var span_len := sqrt(dx * dx + dy * dy)
			var angle := atan2(dy, dx)
			var mid_x := (ax + bx) * 0.5
			var mid_y := (ay + by) * 0.5
			for rail_h: float in [0.55, 1.12]:
				var rail_mesh := BoxMesh.new()
				rail_mesh.size = Vector3(span_len, 0.12, 0.10)
				var rail := MeshInstance3D.new()
				rail.name = "FenceRail_%s_%d" % ["L" if side < 0.0 else "R", s]
				rail.mesh = rail_mesh
				rail.material_override = rail_mat
				rail.position = Vector3(mid_x, mid_y + rail_h, gz)
				rail.rotation.z = angle
				_props_root.add_child(rail)


func _build_field_funnel() -> void:
	var fx := FUNNEL_POS_XZ.x
	var fz := FUNNEL_POS_XZ.y
	var fy := _sample_y(fx, fz)

	var rim := TorusMesh.new()
	rim.inner_radius = 2.1
	rim.outer_radius = 4.6
	rim.rings = 18
	rim.ring_segments = 6

	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color(0.54, 0.41, 0.26)
	rim_mat.roughness = 0.98

	var funnel := MeshInstance3D.new()
	funnel.name = "FieldFunnelRim"
	funnel.mesh = rim
	funnel.material_override = rim_mat
	funnel.position = Vector3(fx, fy + 0.05, fz)
	funnel.scale = Vector3(1.0, 0.25, 1.0)
	funnel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_props_root.add_child(funnel)

	var pit_mesh := CylinderMesh.new()
	pit_mesh.top_radius = 2.3
	pit_mesh.bottom_radius = 1.6
	pit_mesh.height = 0.10
	pit_mesh.radial_segments = 14

	var pit_mat := StandardMaterial3D.new()
	pit_mat.albedo_color = Color(0.24, 0.18, 0.12)
	pit_mat.roughness = 1.0

	var pit := MeshInstance3D.new()
	pit.name = "FieldFunnelPit"
	pit.mesh = pit_mesh
	pit.material_override = pit_mat
	pit.position = Vector3(fx, fy + 0.03, fz)
	pit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_props_root.add_child(pit)


func _build_report_ring() -> void:
	var ring := TorusMesh.new()
	ring.inner_radius = REPORT_RADIUS - 0.35
	ring.outer_radius = REPORT_RADIUS
	ring.rings = 28
	ring.ring_segments = 6

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.32, 0.95, 0.45, 0.72)
	mat.emission_enabled = true
	mat.emission = Color(0.25, 0.90, 0.40)
	mat.emission_energy_multiplier = 1.6
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var gy := _sample_y(GATE_POS_XZ.x, GATE_POS_XZ.y)
	_report_ring = MeshInstance3D.new()
	_report_ring.name = "ReportZoneRing"
	_report_ring.mesh = ring
	_report_ring.material_override = mat
	_report_ring.position = Vector3(GATE_POS_XZ.x, gy + 0.10, GATE_POS_XZ.y)
	_report_ring.scale = Vector3(1.0, 0.25, 1.0)
	_report_ring.visible = false
	_report_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_props_root.add_child(_report_ring)


func _sample_y(x: float, z: float) -> float:
	if _track != null:
		return _track.sample_height(x, z)
	return 0.0
