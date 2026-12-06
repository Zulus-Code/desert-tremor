class_name DirectorRules
extends RefCounted
## Pure zone heat & escalation director: builds heat from noise and kills, cools in silence,
## triggers swarm -> elite -> loudest-buggy hunter escalations, and scales with contract & co-op size.

const HEAT_MAX := 100.0
const TIER_CALM := 0
const TIER_WARM := 1
const TIER_HOT := 2
const TIER_HUNTED := 3

const THRESHOLD_SWARM := 25.0
const THRESHOLD_ELITE := 55.0
const THRESHOLD_HUNTER := 80.0
const COOLDOWN_RESET_HEAT := 10.0

const NOISE_HEAT_THRESHOLD := 18.0
const NOISE_HEAT_RATE := 0.14
const SILENT_COOL_RATE := 6.5
const KILL_HEAT_GAIN := 14.0
const ESCALATION_SPAWN_COOLDOWN := 6.0

const SPAWN_NONE := "none"
const SPAWN_SWARM := "swarm"
const SPAWN_ELITE := "elite"
const SPAWN_HUNTER := "hunter"


static func tier_for_heat(heat: float) -> int:
	if heat >= THRESHOLD_HUNTER:
		return TIER_HUNTED
	if heat >= THRESHOLD_ELITE:
		return TIER_HOT
	if heat >= THRESHOLD_SWARM:
		return TIER_WARM
	return TIER_CALM


static func tier_label(tier: int) -> String:
	match tier:
		TIER_HUNTED:
			return "ОХОТНИК!"
		TIER_HOT:
			return "ЭЛИТА"
		TIER_WARM:
			return "ТРЕВОГА"
	return "НОРМА"


static func tier_color(tier: int) -> Color:
	match tier:
		TIER_HUNTED:
			return Color(1.0, 0.24, 0.20)
		TIER_HOT:
			return Color(1.0, 0.56, 0.18)
		TIER_WARM:
			return Color(1.0, 0.84, 0.28)
	return Color(0.38, 0.90, 0.62)


static func heat_ratio(heat: float) -> float:
	return clampf(heat / HEAT_MAX, 0.0, 1.0)


static func worm_speed_mult(tier: int) -> float:
	match tier:
		TIER_HUNTED:
			return 1.22
		TIER_HOT:
			return 1.14
		TIER_WARM:
			return 1.06
	return 1.0


static func difficulty_scale(contract_rules: Dictionary = {}, player_count: int = 1) -> Dictionary:
	var pc := maxi(1, player_count)
	var extra_players := float(pc - 1)
	var gain := maxf(0.4, float(contract_rules.get("heat_gain_mult", 1.0))) * (1.0 + 0.25 * extra_players)
	var cool := maxf(0.4, float(contract_rules.get("heat_cool_mult", 1.0)))
	var extra_cap := maxi(1, int(contract_rules.get("director_max_extra", 2)) + maxi(0, pc - 1))
	return {
		"player_count": pc,
		"gain_mult": gain,
		"cool_mult": cool,
		"extra_cap": extra_cap,
	}


static func make_state(
	contract_rules: Dictionary = {},
	player_count: int = 1,
	base_worms: int = 3,
	max_reinforcements: int = -1,
	allow_revive_from_zero: bool = true
) -> Dictionary:
	return {
		"heat": 0.0,
		"tier": TIER_CALM,
		"peak_heat": 0.0,
		"contract_rules": contract_rules.duplicate(true),
		"player_count": maxi(1, player_count),
		"base_worms": maxi(1, base_worms),
		"max_reinforcements": max_reinforcements,
		"allow_revive_from_zero": allow_revive_from_zero,
		"spawn_cd": 0.0,
		"triggered": {TIER_WARM: false, TIER_HOT: false, TIER_HUNTED: false},
		"reinforcements_spawned": 0,
		"hunter_active": false,
	}


static func reset_for_contract(
	contract_rules: Dictionary = {},
	player_count: int = 1,
	base_worms: int = 3,
	max_reinforcements: int = -1,
	allow_revive_from_zero: bool = true
) -> Dictionary:
	return make_state(contract_rules, player_count, base_worms, max_reinforcements, allow_revive_from_zero)


static func step_heat(
	state: Dictionary,
	max_noise_m: float,
	dt: float,
	kills_since_step: int = 0,
	alive_worms: int = 0,
	player_count_override: int = 0
) -> Dictionary:
	var next := state.duplicate(true)
	var step_dt := maxf(dt, 0.0)
	var c_rules := next.get("contract_rules", {}) as Dictionary
	var pc := maxi(1, player_count_override if player_count_override > 0 else int(next.get("player_count", 1)))
	next["player_count"] = pc
	var scale := difficulty_scale(c_rules, pc)
	var gain_mult := float(scale["gain_mult"])
	var cool_mult := float(scale["cool_mult"])

	var heat := float(next.get("heat", 0.0))
	heat += float(maxi(0, kills_since_step)) * KILL_HEAT_GAIN * gain_mult
	if max_noise_m > NOISE_HEAT_THRESHOLD:
		heat += (max_noise_m - NOISE_HEAT_THRESHOLD) * NOISE_HEAT_RATE * gain_mult * step_dt
	elif kills_since_step <= 0:
		heat -= SILENT_COOL_RATE * cool_mult * step_dt
	heat = clampf(heat, 0.0, HEAT_MAX)

	var prev_tier := int(next.get("tier", TIER_CALM))
	var new_tier := tier_for_heat(heat)
	var trig := (next.get("triggered", {}) as Dictionary).duplicate()
	if heat < COOLDOWN_RESET_HEAT:
		trig[TIER_WARM] = false
		trig[TIER_HOT] = false
		trig[TIER_HUNTED] = false

	var spawn_cd := maxf(0.0, float(next.get("spawn_cd", 0.0)) - step_dt)
	var spawn_req := SPAWN_NONE
	var cap := int(next.get("base_worms", 3)) + int(scale["extra_cap"])
	var max_reinf := int(next.get("max_reinforcements", -1))
	var spawned := int(next.get("reinforcements_spawned", 0))
	var allow_zero := bool(next.get("allow_revive_from_zero", true))
	var under_budget := max_reinf < 0 or spawned < max_reinf
	var alive_ok := allow_zero or alive_worms > 0
	if under_budget and alive_ok and spawn_cd <= 0.0 and new_tier >= TIER_WARM:
		spawn_req = _pick_spawn_request(new_tier, trig, alive_worms, cap, max_reinf < 0)
		if spawn_req != SPAWN_NONE:
			spawn_cd = ESCALATION_SPAWN_COOLDOWN
			next["reinforcements_spawned"] = spawned + 1
			if spawn_req == SPAWN_SWARM:
				trig[TIER_WARM] = true
			elif spawn_req == SPAWN_ELITE:
				trig[TIER_HOT] = true
			elif spawn_req == SPAWN_HUNTER:
				trig[TIER_HUNTED] = true
				next["hunter_active"] = true

	next["heat"] = heat
	next["tier"] = new_tier
	next["peak_heat"] = maxf(float(next.get("peak_heat", 0.0)), heat)
	next["triggered"] = trig
	next["spawn_cd"] = spawn_cd
	return {
		"state": next,
		"heat": heat,
		"tier": new_tier,
		"prev_tier": prev_tier,
		"tier_changed": new_tier != prev_tier,
		"spawn_request": spawn_req,
		"worm_speed_mult": worm_speed_mult(new_tier),
		"hunter_active": bool(next.get("hunter_active", false)),
	}


static func loudest_hunter_peer(hunters: Array) -> int:
	var best_peer := 0
	var best_noise := -1.0
	for h_raw in hunters:
		if not (h_raw is Dictionary):
			continue
		var h := h_raw as Dictionary
		if not bool(h.get("alive", true)):
			continue
		var n := float(h.get("noise_radius", 0.0))
		if n > best_noise:
			best_noise = n
			best_peer = int(h.get("peer", 0))
	return best_peer


static func apply_director_to_worm(worm: Dictionary, kind: String, target_peer: int = 0) -> Dictionary:
	var out := worm.duplicate()
	if kind == SPAWN_HUNTER:
		out["label"] = "Охотник сектора"
		out["hunter"] = true
		out["elite"] = true
		var base_hp := maxf(float(out.get("hp", WormRules.WORM_HP)), WormRules.WORM_HP)
		out["hp"] = base_hp * 1.65
		out["max_hp"] = base_hp * 1.65
		out["speed_scale"] = 1.24
		out["phase"] = WormRules.PHASE_APPROACH
		if target_peer > 0:
			out["target_peer"] = target_peer
	elif kind == SPAWN_ELITE:
		out["label"] = "Элитный грабоид"
		out["elite"] = true
		var e_hp := maxf(float(out.get("hp", WormRules.WORM_HP)), WormRules.WORM_HP) * 1.35
		out["hp"] = e_hp
		out["max_hp"] = e_hp
		out["speed_scale"] = 1.12
		out["phase"] = WormRules.PHASE_APPROACH
	elif kind == SPAWN_SWARM:
		out["speed_scale"] = 1.08
		out["phase"] = WormRules.PHASE_APPROACH
	return out


static func hud_summary(heat: float, tier: int, hunter_active: bool = false) -> Dictionary:
	var h := clampf(heat, 0.0, HEAT_MAX)
	return {
		"heat": h,
		"ratio": heat_ratio(h),
		"tier": tier,
		"label": tier_label(tier),
		"color": tier_color(tier),
		"hunter_active": hunter_active,
		"text": "%d%% · %s" % [roundi(h), tier_label(tier)],
	}


static func _pick_spawn_request(
	tier: int,
	triggered: Dictionary,
	alive_worms: int,
	cap: int,
	allow_repeat: bool = true
) -> String:
	if tier >= TIER_HUNTED and not bool(triggered.get(TIER_HUNTED, false)):
		return SPAWN_HUNTER
	if tier >= TIER_HOT and not bool(triggered.get(TIER_HOT, false)):
		return SPAWN_ELITE
	if tier >= TIER_WARM and not bool(triggered.get(TIER_WARM, false)):
		return SPAWN_SWARM
	if allow_repeat and tier >= TIER_HOT and alive_worms < cap:
		return SPAWN_SWARM
	return SPAWN_NONE
