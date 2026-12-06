class_name HudRules
extends RefCounted
## Pure telemetry, acoustic noise tier, cooldown, and PSS seismic radar normalization rules.

const RADAR_DEFAULT_RANGE_M := 60.0
const NOISE_QUIET_MAX_M := 16.0
const NOISE_CAUTION_MAX_M := 36.0

const TIER_OK := "ok"
const TIER_WARN := "warn"
const TIER_CRITICAL := "critical"

const NOISE_QUIET := "quiet"
const NOISE_CAUTION := "caution"
const NOISE_LOUD := "loud"


static func armor_ratio(hp: float, max_hp: float) -> float:
	return clampf(hp / maxf(max_hp, 1.0), 0.0, 1.0)


static func armor_tier(ratio: float) -> String:
	var r := clampf(ratio, 0.0, 1.0)
	if r < 0.30:
		return TIER_CRITICAL
	if r < 0.60:
		return TIER_WARN
	return TIER_OK


static func armor_color(ratio: float) -> Color:
	var tier := armor_tier(ratio)
	if tier == TIER_CRITICAL:
		return Color(1.0, 0.28, 0.22)
	if tier == TIER_WARN:
		return Color(1.0, 0.78, 0.24)
	return Color(0.36, 0.90, 0.56)


static func noise_ratio(noise_m: float, reference_range_m: float = RADAR_DEFAULT_RANGE_M) -> float:
	return clampf(noise_m / maxf(reference_range_m, 1.0), 0.0, 1.0)


static func noise_tier(noise_m: float, on_rock: bool = false) -> String:
	if on_rock or noise_m <= NOISE_QUIET_MAX_M:
		return NOISE_QUIET
	if noise_m <= NOISE_CAUTION_MAX_M:
		return NOISE_CAUTION
	return NOISE_LOUD


static func noise_tier_label(tier: String, on_rock: bool = false, in_tunnel: bool = false) -> String:
	if in_tunnel:
		return "ТУННЕЛЬ · ×0.35"
	if on_rock:
		return "СКАЛА"
	if tier == NOISE_LOUD:
		return "ГРОМКО"
	if tier == NOISE_CAUTION:
		return "СРЕДНЕ"
	return "ТИХО"


static func noise_color(tier: String) -> Color:
	if tier == NOISE_LOUD:
		return Color(1.0, 0.30, 0.20)
	if tier == NOISE_CAUTION:
		return Color(1.0, 0.80, 0.26)
	return Color(0.34, 0.92, 0.58)


static func surface_tag(on_track: bool, on_rock: bool, in_tunnel: bool = false) -> String:
	if in_tunnel:
		return "ТУННЕЛЬ · ТИХО"
	if on_rock:
		return "СКАЛА"
	if on_track:
		return "ТРАССА"
	return "ПЕСОК"


static func surface_color(tag: String) -> Color:
	if tag == "ТУННЕЛЬ · ТИХО":
		return Color(0.32, 0.94, 0.90)
	if tag == "СКАЛА":
		return Color(0.38, 0.92, 0.74)
	if tag == "ТРАССА":
		return Color(0.62, 0.82, 0.96)
	return Color(0.96, 0.78, 0.40)


static func module_slot_state(active: bool, cooldown: float, max_cooldown: float) -> Dictionary:
	var cd := maxf(cooldown, 0.0)
	var ready := not active and cd <= 0.05
	var max_cd := maxf(max_cooldown, 0.1)
	var fill := 1.0 if (ready or active) else clampf(1.0 - cd / max_cd, 0.0, 1.0)
	return {
		"ready": ready,
		"active": active,
		"cooldown": cd,
		"fill_ratio": fill,
	}


static func radar_noise_radius_norm(noise_m: float, max_range_m: float, on_rock: bool = false) -> float:
	if on_rock or noise_m <= 0.05 or max_range_m <= 0.0:
		return 0.0
	return clampf(noise_m / max_range_m, 0.0, 1.0)


static func relative_radar_pings(
	items: Array,
	origin: Vector3,
	forward: Vector3,
	max_range: float
) -> Array[Dictionary]:
	var pings: Array[Dictionary] = []
	if max_range <= 0.0:
		return pings

	var fwd := Vector3(forward.x, 0.0, forward.z)
	if fwd.length_squared() <= 0.000001:
		fwd = Vector3.FORWARD
	else:
		fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP).normalized()

	for item in items:
		if not (item is Dictionary):
			continue
		var d := item as Dictionary
		if bool(d.get("destroyed", false)) or float(d.get("flight_t", 0.0)) > 0.0:
			continue
		var pos_val: Variant = d.get("pos", Vector3.ZERO)
		if not (pos_val is Vector3):
			continue
		var p := pos_val as Vector3
		var delta := Vector3(p.x - origin.x, 0.0, p.z - origin.z)
		var dist := delta.length()
		var clamped_dist := minf(dist, max_range)
		var angle_deg := 0.0
		if dist > 0.0001:
			var dir := delta / dist
			angle_deg = rad_to_deg(atan2(dir.dot(right), dir.dot(fwd)))
		pings.append({
			"id": String(d.get("id", "")),
			"angle_deg": angle_deg,
			"distance": clamped_dist,
			"in_range": dist <= max_range,
		})
	return pings
