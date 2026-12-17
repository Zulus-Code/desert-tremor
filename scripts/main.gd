extends Node3D
## Chaborz M-3 driving sandbox on a procedural desert rally track.

const MODEL_PATH := "res://assets/models/chaborz.glb"
const TRACK_BOUNDARY := DesertTrack.HALF_WORLD - 18.0
const MAX_SPEED_TRACK := 26.0
const MAX_SPEED_SAND := 20.0
const MAX_REVERSE := -10.0
const BOOST_COOLDOWN := 2.5
const BOOST_DURATION := 0.7
const BOOST_IMPULSE := 16.0
const BOOST_MIN_SPEED := 22.0
const BOOST_MAX_SPEED := 34.0

var track: DesertTrack
var rig: BuggyRig
var camera: Camera3D
var hud: GpuHud
var game_menu: GameMenu
var mission: Mission
var turret: Turret
var net_session: NetSession
var net_hunt: NetHunt
var desert_ambience: DesertAmbience
var input := InputController.new()
var campaign := CampaignRules.new()
var _active_mission_no := 1
var _boost_cd_mult := 1.0
var _cargo_speed_mult := 1.0
var _atmo_current: Dictionary = {}

var _sky_material: ProceduralSkyMaterial
var _env: Environment
var _sun: DirectionalLight3D

var _pos := Vector3.ZERO
var _yaw := 0.0
var _yaw_vel := 0.0
var _speed := 0.0
var _steer_deg := 0.0
var _collided_last := false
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
	_build_net()
	_build_menu()
	_build_audio()
	_atmo_current = WorldRules.get_scene_profile(1, true)
	_apply_atmosphere_dict(_atmo_current)
	_reset_buggy()
	if mission != null:
		mission.start_world_campaign(track, self, campaign, false)
		campaign.mode = CampaignRules.MODE_MENU
	if hud != null:
		hud.set_menu_mode(true)
	_apply_cmdline_net()


func _build_world() -> void:
	_sky_material = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = _sky_material

	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_energy = 0.55
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.fog_enabled = true
	var world_env := WorldEnvironment.new()
	world_env.environment = _env
	add_child(world_env)

	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = Vector3(-44.0, -32.0, 0.0)
	_sun.light_energy = 1.5
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun.directional_shadow_split_1 = 0.4
	_sun.directional_shadow_max_distance = 75.0
	add_child(_sun)

	track = DesertTrack.new()
	track.name = "DesertTrack"
	add_child(track)
	track.build()


func _apply_atmosphere_dict(profile: Dictionary) -> void:
	if profile.is_empty():
		return
	if _sky_material != null:
		_sky_material.sky_top_color = profile["sky_top"] as Color
		_sky_material.sky_horizon_color = profile["sky_horizon"] as Color
		_sky_material.ground_bottom_color = profile["ground_bottom"] as Color
	if _env != null:
		_env.fog_light_color = profile["fog_color"] as Color
		_env.fog_density = float(profile["fog_density"])
		_env.ambient_light_energy = float(profile["ambient_energy"])
	if track != null:
		var ambient := float(profile.get("ambient_energy", 0.55))
		var glow := clampf((0.52 - ambient) / 0.26, 0.0, 1.0)
		track._set_town_glow_energy(glow)
	if _sun != null:
		_sun.rotation_degrees = Vector3(float(profile["sun_pitch_deg"]), float(profile["sun_yaw_deg"]), 0.0)
		_sun.light_color = profile["sun_color"] as Color
		_sun.light_energy = float(profile["sun_energy"])


func _step_atmosphere(dt: float, in_menu: bool) -> void:
	var in_transit := campaign.mode == CampaignRules.MODE_TRANSIT
	var target := WorldRules.compute_target_atmosphere(
		campaign.target_mission_no,
		Vector2(_pos.x, _pos.z),
		in_transit,
		in_menu
	)
	if not in_menu and campaign.is_contract_mode():
		var c_rules := campaign.active_contract.get("rules", {}) as Dictionary
		var night_scale := float(c_rules.get("night_ambient_scale", 1.0))
		var vis_m := float(c_rules.get("visibility_m", 950.0))
		if night_scale < 0.99:
			target["ambient_energy"] = float(target["ambient_energy"]) * night_scale
			target["sun_energy"] = float(target["sun_energy"]) * night_scale
			target["sun_pitch_deg"] = lerpf(float(target["sun_pitch_deg"]), -8.0, 0.75)
			target["sky_top"] = (target["sky_top"] as Color).lerp(Color(0.03, 0.05, 0.12), 0.78)
			target["sky_horizon"] = (target["sky_horizon"] as Color).lerp(Color(0.14, 0.16, 0.24), 0.78)
			target["fog_color"] = (target["fog_color"] as Color).lerp(Color(0.10, 0.12, 0.18), 0.78)
		if vis_m < 500.0:
			target["fog_density"] = maxf(float(target["fog_density"]), 1.8 / maxf(vis_m, 60.0))
			if vis_m <= 200.0:
				target["fog_color"] = (target["fog_color"] as Color).lerp(Color(0.76, 0.60, 0.38), 0.55)
	_atmo_current = WorldRules.smooth_atmosphere(_atmo_current, target, dt)
	_apply_atmosphere_dict(_atmo_current)


func _build_buggy() -> void:
	rig = _make_rig()
	if rig == null:
		return
	rig.name = "BuggyRig"
	print("BuggyRig ready: ", rig.summary())


## Builds a Chaborz rig from the GLB; the caller owns its placement. Also used for teammates' buggies.
func _make_rig() -> BuggyRig:
	var packed: PackedScene = load(MODEL_PATH)
	if packed == null:
		push_error("main: cannot load %s" % MODEL_PATH)
		return null
	var instance := packed.instantiate() as Node3D
	var new_rig := BuggyRig.new()
	add_child(new_rig)
	new_rig.setup(instance)
	return new_rig


func _build_camera() -> void:
	camera = Camera3D.new()
	camera.fov = 60.0
	camera.far = 350.0
	add_child(camera)


func _build_hud() -> void:
	hud = GpuHud.new()
	hud.name = "GpuHud"
	hud.dialog_skip_requested.connect(_on_dialog_skip_requested)
	add_child(hud)


func _on_dialog_skip_requested() -> void:
	if mission != null:
		mission.advance_radio()
	input.suppress_combat_until_release()


func _build_combat_and_mission() -> void:
	turret = Turret.new()
	turret.name = "Turret"
	add_child(turret)

	mission = Mission.new()
	mission.name = "Mission"
	mission.active = false
	add_child(mission)


func _build_net() -> void:
	net_session = NetSession.new()
	net_session.name = "NetSession"
	add_child(net_session)
	net_session.session_started.connect(_on_net_session_started)
	net_session.session_ended.connect(_on_net_session_ended)

	net_hunt = NetHunt.new()
	net_hunt.name = "NetHunt"
	add_child(net_hunt)
	# NetHunt parents teammates' rigs itself, so the factory hands them over detached.
	net_hunt.setup(track, turret, net_session, _make_detached_rig)


func _make_detached_rig() -> BuggyRig:
	var new_rig := _make_rig()
	if new_rig != null:
		remove_child(new_rig)
	return new_rig


## `godot --path . -- --host [--relay=key@vps] [--name=Max]` or `-- --join=1.2.3.4[:port] [--name=Petya]`.
func _apply_cmdline_net() -> void:
	var player := ""
	var join_addr := ""
	var relay := ""
	var want_host := false
	for arg in OS.get_cmdline_user_args():
		if arg == "--host":
			want_host = true
		elif arg.begins_with("--join="):
			join_addr = arg.substr(7)
		elif arg.begins_with("--name="):
			player = arg.substr(7)
		elif arg.begins_with("--relay="):
			relay = arg.substr(8)
	if want_host:
		_net_host(player, relay)
	elif not join_addr.is_empty():
		_net_join(join_addr, player)


func _net_host(player: String, relay: String) -> void:
	_leave_single_player()
	var err := net_session.host(CoopRules.DEFAULT_PORT, player, relay)
	if not err.is_empty():
		print("NetSession not started: ", err)
		if game_menu != null:
			game_menu.leave_net(err, true)


func _net_join(address: String, player: String) -> void:
	_leave_single_player()
	var err := net_session.join(address, player)
	if game_menu != null:
		game_menu.set_status(err if not err.is_empty() else "Подключение к %s…" % address, not err.is_empty())


## Puts the shared valley into a quiet state: no mission logic, every landmark built.
func _leave_single_player() -> void:
	if mission != null:
		mission.start_world_campaign(track, self, campaign, false)
		campaign.mode = CampaignRules.MODE_MENU
		for zno in range(2, MenuRules.MISSION_COUNT + 1):
			mission.ensure_zone_built(zno, campaign)
		mission.set_radio_paused(false)
	if turret != null:
		turret.damage_mult = 1.0
		turret.reset()
	if rig != null:
		rig.set_armor_plates(false)
	_boost_cd_mult = 1.0
	if hud != null:
		hud.set_radar_upgrade(false)
		hud.set_world_map_open(false)


func _on_net_session_started(is_host: bool, slot: int) -> void:
	net_hunt.start()
	_place_at_net_spawn(slot)
	if game_menu != null:
		game_menu.save_net_fields()
		game_menu.enter_net()
	if hud != null:
		hud.set_menu_mode(false)
	input.suppress_combat_until_release()
	print("NetSession started: host=%s slot=%d peer=%d" % [is_host, slot, net_session.local_peer_id()])


func _on_net_session_ended(reason: String) -> void:
	_end_net_view(reason, true)


func _end_net_view(reason: String, is_error: bool) -> void:
	net_hunt.stop()
	print("NetSession ended: ", reason)
	if game_menu != null:
		game_menu.leave_net(reason, is_error)
	if hud != null:
		hud.set_menu_mode(true)
	_reset_buggy()


func _place_at_net_spawn(slot: int) -> void:
	var sp := CoopRules.spawn_point_for_slot(slot)
	_place_buggy_at(sp["xz"] as Vector2, float(sp["yaw"]))
	if turret != null:
		turret.reset()


func _is_net_on() -> bool:
	return net_hunt != null and net_hunt.active


func _build_menu() -> void:
	game_menu = GameMenu.new()
	game_menu.name = "GameMenu"
	game_menu.action_triggered.connect(_on_menu_action)
	add_child(game_menu)


func _build_audio() -> void:
	desert_ambience = DesertAmbience.new()
	desert_ambience.name = "DesertAmbience"
	add_child(desert_ambience)


func _step_ambience(dt: float, on_track: bool, menu_open: bool) -> void:
	if desert_ambience == null:
		return
	var p2 := Vector2(_pos.x, _pos.z)
	var on_rock := WorldRules.is_buggy_on_rock(_pos.x, _pos.z) or BossRules.is_point_on_quarry_cover(_pos.x, _pos.z)
	var in_tunnel := WorldRules.is_in_quiet_tunnel(_pos.x, _pos.z)
	var pitch_deg := float(_atmo_current.get("sun_pitch_deg", -35.0))
	var night_factor := clampf(smoothstep(-18.0, -4.0, pitch_deg), 0.0, 1.0)
	var menu_att := 0.45 if menu_open else 1.0
	desert_ambience.update_ambience(dt, p2, _speed, on_track, on_rock, in_tunnel, night_factor, menu_att)


func _on_menu_action(action: Dictionary) -> void:
	var kind := String(action.get("action", "none"))
	match kind:
		"resume":
			if hud != null:
				hud.set_menu_mode(false)
			if mission != null:
				mission.set_radio_paused(false)
			input.suppress_combat_until_release()
		"reroll_contracts":
			campaign.reroll_contract_board()
			if game_menu != null:
				game_menu.sync_contract_state(campaign)
		"buy_upgrade":
			var up_id := String(action.get("upgrade_id", ""))
			var b_res := campaign.buy_earl_upgrade(up_id)
			if game_menu != null:
				game_menu.sync_contract_state(campaign)
				if bool(b_res.get("bought", false)):
					game_menu.set_status("Установлено: %s · Остаток: %d кр." % [_shop_upgrade_title(up_id), int(b_res.get("credits", 0))], false)
				else:
					game_menu.set_status("Недостаточно кредитов или уже установлено", true)
		"start_contract":
			_start_contract(action.get("contract", {}) as Dictionary)
		"explore_freeroam":
			_place_buggy_at(WorldRules.GARAGE_REPAIR_XZ, -0.35)
			if turret != null:
				turret.reset()
			if game_menu != null:
				game_menu.sync_contract_state(campaign)
			if hud != null:
				hud.set_menu_mode(false)
			if mission != null:
				mission.set_radio_paused(false)
			input.suppress_combat_until_release()
		"restart_checkpoint":
			_restart_from_checkpoint(_is_net_on())
			if hud != null:
				hud.set_world_map_open(false)
				hud.set_menu_mode(false)
			if mission != null:
				mission.set_radio_paused(false)
			input.suppress_combat_until_release()
		"main_menu":
			_return_to_main_menu()
		"quit":
			if mission != null:
				mission.cleanup()
			get_tree().quit()
		"net_host":
			_net_host(game_menu.get_player_name(), game_menu.get_relay_spec())
		"net_join":
			_net_join(game_menu.get_join_address(), game_menu.get_player_name())
		"net_leave":
			net_session.leave("")
			_end_net_view("Вы покинули сетевую охоту", false)
		"start_mission":
			_start_mission(
				int(action.get("mission_no", 1)),
				bool(action.get("reset_upgrades", true)),
				String(action.get("mode", "debug"))
			)


func _return_to_main_menu() -> void:
	campaign.start_campaign()
	if turret != null:
		turret.damage_mult = 1.0
		turret.reset()
	_boost_cd_mult = 1.0
	_cargo_speed_mult = 1.0
	if rig != null:
		rig.set_armor_plates(false)
	if hud != null:
		hud.set_radar_upgrade(false)
		hud.set_world_map_open(false)
		hud.set_menu_mode(true)
	_active_mission_no = 1
	_atmo_current = WorldRules.get_scene_profile(1, true)
	_apply_atmosphere_dict(_atmo_current)
	_reset_buggy()
	if mission != null:
		mission.start_world_campaign(track, self, campaign, false)
		mission.set_radio_paused(false)
	campaign.mode = CampaignRules.MODE_MENU


func _start_mission(mission_no: int, reset_upgrades: bool, launch_mode: String = "debug") -> void:
	var target_no := MenuRules.clamp_mission_no(mission_no)
	if turret != null:
		if reset_upgrades:
			turret.damage_mult = 1.0
		turret.reset()
	if reset_upgrades:
		_boost_cd_mult = 1.0
		_cargo_speed_mult = 1.0
	if rig != null and reset_upgrades:
		rig.set_armor_plates(false)
	if hud != null:
		if reset_upgrades:
			hud.set_radar_upgrade(false)
		hud.set_world_map_open(false)
		hud.set_menu_mode(false)

	if launch_mode == "campaign":
		var start_cfg := campaign.start_campaign()
		_active_mission_no = 1
		_place_buggy_at(start_cfg["spawn_pos"] as Vector2, float(start_cfg["spawn_yaw"]))
		_atmo_current = WorldRules.get_scene_profile(1, false)
		_apply_atmosphere_dict(_atmo_current)
		if mission != null:
			mission.start_world_campaign(track, self, campaign)
	else:
		var dbg_cfg := campaign.start_debug_mission(target_no)
		_active_mission_no = target_no
		_place_buggy_at(dbg_cfg["spawn_pos"] as Vector2, float(dbg_cfg["spawn_yaw"]))
		_atmo_current = WorldRules.get_scene_profile(target_no, false)
		_apply_atmosphere_dict(_atmo_current)
		if mission != null:
			mission.start_debug_mission(track, self, campaign, target_no)

	if game_menu != null:
		game_menu.mark_mission_started(_active_mission_no, reset_upgrades)
		game_menu.sync_contract_state(campaign)
	input.suppress_combat_until_release()


func _start_contract(contract: Dictionary) -> void:
	var cfg := campaign.start_contract(contract)
	_place_buggy_at(cfg["spawn_pos"] as Vector2, float(cfg["spawn_yaw"]))
	if turret != null:
		turret.reset()
	if hud != null:
		hud.set_world_map_open(false)
		hud.set_menu_mode(false)
	if mission != null:
		mission.start_contract_transit(track, self, campaign, contract)
		mission.set_radio_paused(false)
	if game_menu != null:
		game_menu.sync_contract_state(campaign)
		game_menu.close_menu()
	input.suppress_combat_until_release()


func _menu_status_text() -> String:
	if mission == null or game_menu == null or not game_menu.rules.has_active_mission:
		return ""
	var info := MenuRules.get_mission_info(campaign.target_mission_no)
	var title := String(info.get("title", ""))
	var st_raw: Variant = mission.get(&"_story_step_info")
	var ep_raw: Variant = mission.get(&"_epilogue_step_info")
	var story_info: Dictionary = st_raw as Dictionary if st_raw is Dictionary else {}
	var epilogue_info: Dictionary = ep_raw as Dictionary if ep_raw is Dictionary else {}
	var contract_title := String(campaign.active_contract.get("title", ""))
	return StoryRules.format_pause_summary(campaign.mode, campaign.target_mission_no, title, {
		"story_info": story_info,
		"epilogue_info": epilogue_info,
		"cleanup_remaining": campaign.cleanup_remaining,
		"cleanup_total": CampaignRules.CLEANUP_TOTAL,
		"failed": mission.failed,
		"contract_title": contract_title,
	})


func _reset_buggy() -> void:
	var idle_menu := game_menu == null or not game_menu.rules.has_active_mission
	var profile := WorldRules.get_scene_profile(_active_mission_no, idle_menu)
	_place_buggy_at(profile["spawn_pos"] as Vector2, float(profile["spawn_yaw"]))


func _place_buggy_at(sp: Vector2, yaw: float) -> void:
	_pos = Vector3(sp.x, track.sample_height(sp.x, sp.y), sp.y)
	_yaw = yaw
	_yaw_vel = 0.0
	_speed = 0.0
	_steer_deg = 0.0
	_collided_last = false
	_boost_cd = 0.0
	_boost_active = 0.0
	_cam_shake = 0.0
	_smooth_y = _pos.y
	_smooth_pitch = 0.0
	_smooth_roll = 0.0
	_cam_yaw_offset = 0.0
	_sync_rig_transform(1.0)
	_update_camera(1.0)


func _input(event: InputEvent) -> void:
	input.handle_event(event)


func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	_elapsed += dt
	if rig == null:
		return

	input.poll(dt)
	var net_on := _is_net_on()
	if game_menu != null and input.menu_pressed:
		if not game_menu.is_open() and hud != null and hud.is_world_map_open():
			hud.set_world_map_open(false)
			input.suppress_combat_until_release()
			return
		game_menu.sync_contract_state(campaign)
		var now_open := game_menu.toggle_menu(_menu_status_text())
		if hud != null:
			hud.set_menu_mode(now_open)
		if mission != null:
			mission.set_radio_paused(now_open)
		if not now_open:
			input.suppress_combat_until_release()
		return

	if game_menu != null and game_menu.is_open():
		_step_open_menu(dt, net_on)
		return

	if hud != null and hud.is_dialog_pointer_blocked() and input.fire_held:
		input.suppress_combat_until_release()

	if input.map_toggle_pressed and hud != null and campaign.mode != CampaignRules.MODE_MENU:
		hud.toggle_world_map()

	if input.skip_dialog_pressed and mission != null:
		mission.advance_radio()

	if input.next_mission_pressed and mission != null:
		if mission.is_outro_active():
			mission.skip_outro()
		else:
			mission.ping_next_goal_radio(campaign, rig.global_position, -rig.global_transform.basis.z)

	if input.restart_pressed:
		_restart_from_checkpoint(net_on)
		return

	if (
		not net_on
		and input.use_pressed
		and game_menu != null
		and not campaign.is_contract_mode()
		and (campaign.mode == CampaignRules.MODE_FREEROAM or campaign.mode == CampaignRules.MODE_TRANSIT or campaign.mode == CampaignRules.MODE_CLEANUP or campaign.mode == CampaignRules.MODE_EPILOGUE)
		and WorldRules.is_in_garage_pad(Vector2(_pos.x, _pos.z))
	):
		if hud != null:
			hud.set_world_map_open(false)
			hud.set_menu_mode(true)
		if mission != null:
			mission.set_radio_paused(true)
		game_menu.open_contract_board(campaign, true)
		input.suppress_combat_until_release()
		return

	_cam_dist = clampf(_cam_dist + input.zoom_delta, 4.5, 14.0)
	_cam_yaw_offset = wrapf(_cam_yaw_offset - input.mouse_orbit_delta.x * 0.0055 - input.camera_stick.x * 2.0 * dt, -PI, PI)
	_cam_pitch_deg = clampf(_cam_pitch_deg + input.mouse_orbit_delta.y * 0.25 + input.camera_stick.y * 50.0 * dt, 6.0, 52.0)

	if not net_on:
		_cargo_speed_mult = CargoRules.speed_multiplier(
			float(campaign.cargo_hold.get("weight_kg", 0.0)),
			float(campaign.cargo_hold.get("capacity_kg", CargoRules.CAPACITY_KG))
		)
	var mission_failed := net_hunt.is_local_dead() if net_on else (mission != null and mission.is_failed())
	var outro_active := not net_on and mission != null and mission.is_outro_active()
	_update_boost(dt, mission_failed or outro_active)

	var on_track := track.is_on_track(_pos.x, _pos.z) or WorldRules.is_point_on_rock_shelf(_pos.x, _pos.z) or BossRules.is_point_on_quarry_cover(_pos.x, _pos.z)
	if mission_failed or outro_active:
		_speed = move_toward(_speed, 0.0, 24.0 * dt)
		_pos += Vector3(-sin(_yaw), 0.0, -cos(_yaw)) * (_speed * dt)
	else:
		_update_driving(dt, on_track)

	var fwd_xz := Vector2(-sin(_yaw), -cos(_yaw))
	var col_res := CollisionRules.resolve_buggy_collisions(
		_pos,
		_speed,
		fwd_xz,
		track.get_driving_colliders(),
		CollisionRules.BUGGY_RADIUS,
		input.steer
	)
	_pos = col_res["pos"] as Vector3
	_speed = float(col_res["speed"])
	_collided_last = bool(col_res["hit"])
	if _collided_last:
		_yaw = wrapf(_yaw + float(col_res.get("yaw_deflect", 0.0)), -PI, PI)
		if absf(input.steer) > 0.05 and absf(_speed) < 3.0:
			_yaw_vel = lerpf(_yaw_vel, input.steer * 0.9, 0.30)
		var imp := float(col_res["impact"])
		if imp > 2.4:
			_cam_shake = maxf(_cam_shake, clampf(imp * 0.025, 0.08, 0.28))
			input.rumble(clampf(imp * 0.04, 0.14, 0.45), clampf(imp * 0.06, 0.20, 0.65), 0.14)

	_sync_rig_transform(dt)
	_update_rig_joints(dt)
	_cam_shake = maxf(0.0, _cam_shake - dt * 1.4)
	_update_camera(dt)
	track.update_dust(dt, rig, _speed)

	_step_atmosphere(dt, false)
	_step_ambience(dt, on_track, false)

	var boosting := _boost_active > 0.0
	var buggy_fwd := -rig.global_transform.basis.z
	var worms: Array[Dictionary] = []
	var turret_targets: Array[Dictionary] = []
	var bump_positions: Dictionary = {}
	var mission_info: Dictionary = {}
	if net_on:
		mission_info = _step_net(dt)
		_cargo_speed_mult = float(mission_info.get("cargo_speed_mult", 1.0))
		turret_targets = net_hunt.worms
		bump_positions = net_hunt.bump_positions()
		if mission_failed:
			input.suppress_combat_until_release()
			turret_targets = []
		if bool(mission_info.get("just_hit", false)):
			_cam_shake = 0.35
			input.rumble(0.65, 0.90, 0.28)
	elif mission != null and campaign.mode != CampaignRules.MODE_MENU:
		mission_info = mission.update(dt, rig.global_position, buggy_fwd, _speed, boosting, input, campaign)
		_active_mission_no = campaign.target_mission_no
		if game_menu != null:
			game_menu.rules.active_mission_no = _active_mission_no
		worms = mission_info["worms"]
		turret_targets = mission_info.get("turret_targets", worms)
		bump_positions = mission_info["bump_positions"]
		_cargo_speed_mult = float(mission_info.get("cargo_speed_mult", 1.0))
		_boost_cd_mult = minf(_boost_cd_mult, float(mission_info.get("boost_cooldown_mult", 1.0)))
		outro_active = bool(mission_info.get("outro_active", false))
		if outro_active:
			_apply_outro_camera(mission_info.get("outro_camera", {}) as Dictionary, dt)
		if game_menu != null and mission.consume_victory_prompt():
			mission.set_radio_paused(true)
			if hud != null:
				hud.set_world_map_open(false)
				hud.set_menu_mode(true)
			game_menu.open_victory("🏆 ДОЛИНА ПЕРФЕКШН ЗАЧИЩЕНА НА 100%!\nМатка и кладка уничтожены, беглые особи добиты (3/3).\nДосье «ГеоТек» переданы в штаб PSS — долина свободна!")
			return
		if bool(mission_info.get("reported_contract", false)) and game_menu != null:
			game_menu.sync_contract_state(campaign)
		if bool(mission_info.get("just_exploded", false)):
			_cam_shake = 0.55
		elif bool(mission_info.get("just_hit", false)):
			_cam_shake = 0.35

	var weapon_info: Dictionary = {}
	if turret != null:
		var reward_mult := float(mission_info.get("damage_mult_reward", 1.0))
		if reward_mult > turret.damage_mult:
			turret.damage_mult = reward_mult
		if net_on or (not mission_failed and not outro_active):
			weapon_info = turret.step(dt, rig, track, input, turret_targets, bump_positions)

	if hud != null:
		var on_road := track.is_on_track(_pos.x, _pos.z)
		var on_rock := WorldRules.is_buggy_on_rock(_pos.x, _pos.z) or BossRules.is_point_on_quarry_cover(_pos.x, _pos.z) or bool(mission_info.get("buggy_on_rock", false))
		var in_tunnel := WorldRules.is_in_quiet_tunnel(_pos.x, _pos.z)
		hud.set_drive_status(
			_speed,
			on_road,
			input.active_device,
			_boost_cd,
			boosting,
			BOOST_COOLDOWN * _boost_cd_mult,
			on_rock,
			in_tunnel
		)
		if net_on and not mission_info.is_empty():
			_push_net_hud(mission_info, on_rock)
		elif not mission_info.is_empty():
			if bool(mission_info.get("radar_upgrade", false)):
				hud.set_radar_upgrade(true)
			if rig != null and track != null:
				var has_armor := bool(mission_info.get("armor_upgrade", false))
				rig.set_armor_plates(has_armor, track.get_world_pack_mesh("canyon", "BuggyArmorPlates"), track.get_vcol_material())
			hud.set_radar(
				mission_info["pings"],
				float(mission_info["max_range"]),
				mission_info.get("waypoint", {}) as Dictionary,
				float(mission_info.get("radar_jam", 0.0)),
				float(mission_info.get("noise_radius", 0.0)),
				on_rock,
				mission_info.get("decoy_pings", []) as Array
			)
			hud.set_compass_and_map(
				mission_info.get("nav_markers", []) as Array,
				float(mission_info.get("player_heading_deg", 0.0)),
				mission_info.get("map_state", {}) as Dictionary,
				track.get_world_map_backdrop() if track != null else {}
			)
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


func _step_open_menu(dt: float, net_on: bool) -> void:
	game_menu.set_device_hint(input.active_device)
	if net_on:
		# The shared hunt never pauses: keep streaming and simulating behind the menu.
		_speed = move_toward(_speed, 0.0, 24.0 * dt)
		_step_net(dt)
	if game_menu.is_text_editing():
		_update_menu_backdrop(dt)
		return
	if input.menu_back_pressed:
		if game_menu.handle_back():
			return
		if game_menu.rules.has_active_mission:
			game_menu.close_menu()
			if hud != null:
				hud.set_menu_mode(false)
			if mission != null:
				mission.set_radio_paused(false)
			input.suppress_combat_until_release()
			return
	if input.menu_move_y != 0:
		game_menu.move_selection(input.menu_move_y)
	if input.menu_confirm_pressed:
		game_menu.activate_selected()
	_update_menu_backdrop(dt)


## Backspace: back to the garage in co-op, otherwise restart the zone or campaign checkpoint.
func _restart_from_checkpoint(net_on: bool) -> void:
	if net_on:
		_place_at_net_spawn(net_session.local_slot)
		return
	if campaign.mode == CampaignRules.MODE_FREEROAM:
		_place_buggy_at(WorldRules.GARAGE_REPAIR_XZ, PI * 0.25)
		if turret != null:
			turret.reset()
		if mission != null:
			mission.restart_active_zone(campaign)
		return
	var cp := campaign.restart_checkpoint()
	_active_mission_no = int(cp["mission_no"])
	_place_buggy_at(cp["spawn_pos"] as Vector2, float(cp["spawn_yaw"]))
	if turret != null:
		turret.reset()
	if mission != null:
		mission.restart_active_zone(campaign)
	if game_menu != null:
		game_menu.rules.active_mission_no = campaign.target_mission_no


## Runs one co-op frame (also behind the menu) and handles respawn teleports.
func _step_net(dt: float) -> Dictionary:
	var local := {
		"xform": rig.global_transform,
		"pos": rig.global_position,
		"fwd": -rig.global_transform.basis.z,
		"speed": _speed,
		"steer_deg": _steer_deg,
		"boosting": _boost_active > 0.0,
		"turret_rot": Vector2(
			rig.turret_yaw.rotation.y if rig.turret_yaw != null else 0.0,
			rig.turret_pitch.rotation.x if rig.turret_pitch != null else 0.0
		),
	}
	var info := net_hunt.step(dt, local)
	if net_hunt.consume_respawn():
		_place_at_net_spawn(net_session.local_slot)
	return info


func _push_net_hud(info: Dictionary, on_rock: bool = false) -> void:
	hud.set_radar(info["pings"] as Array, float(info["max_range"]), {}, 0.0, float(info.get("noise_radius", 0.0)), on_rock, [])
	hud.set_compass_and_map(
		info["nav_markers"] as Array,
		float(info["player_heading_deg"]),
		{},
		{}
	)
	hud.set_combat_status(
		int(info["worms_alive"]),
		int(info["worms_total"]),
		float(info["player_hp"]),
		float(info["noise_radius"]),
		String(info["objective"]),
		String(info["notice"]),
		false,
		false,
		input.active_device,
		info
	)


func _update_boost(dt: float, disabled: bool) -> void:
	_boost_cd = maxf(0.0, _boost_cd - dt)
	_boost_active = maxf(0.0, _boost_active - dt)
	if not disabled and input.boost_held and _boost_cd <= 0.0:
		_boost_cd = BOOST_COOLDOWN * _boost_cd_mult
		_boost_active = BOOST_DURATION
		_speed = clampf(maxf(_speed, 0.0) + BOOST_IMPULSE, BOOST_MIN_SPEED, BOOST_MAX_SPEED)
		input.rumble(0.32, 0.55, 0.16)


func _update_driving(dt: float, on_track: bool) -> void:
	var throttle := input.throttle
	var steer_input := input.steer

	_steer_deg = DrivingRules.step_steer_angle(_steer_deg, steer_input, _speed, dt)

	var max_fwd := (MAX_SPEED_TRACK if on_track else MAX_SPEED_SAND) * _cargo_speed_mult
	if not _is_net_on() and campaign.is_contract_mode():
		var c_rules := campaign.active_contract.get("rules", {}) as Dictionary
		max_fwd *= float(c_rules.get("storm_drag_mult", 1.0))
	var boosting := _boost_active > 0.0
	var prev_speed := _speed
	if throttle > 0.02:
		if _speed < 0.0:
			_speed = move_toward(_speed, 0.0, 24.0 * dt)
		else:
			var accel := (14.0 if on_track else 10.5) * throttle * lerpf(1.0, _cargo_speed_mult, 0.55)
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
			_speed = maxf(_speed - 13.5 * rev * dt, MAX_REVERSE * rev)
	else:
		var drag := (3.2 if on_track else 5.5) * (0.3 if boosting else 1.0)
		_speed = move_toward(_speed, 0.0, drag * dt)

	if not boosting and not on_track and _speed > max_fwd:
		_speed = move_toward(_speed, max_fwd, 8.0 * dt)

	var steer_rad := deg_to_rad(_steer_deg)
	_yaw_vel = DrivingRules.step_yaw_rate(
		_yaw_vel,
		_speed,
		_steer_deg,
		throttle,
		steer_input,
		rig.wheelbase,
		on_track,
		dt,
		_collided_last
	)
	_yaw = wrapf(_yaw + _yaw_vel * dt, -PI, PI)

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

	var h_fl := _sample_drive_height(fl_p.x, fl_p.z)
	var h_fr := _sample_drive_height(fr_p.x, fr_p.z)
	var h_rl := _sample_drive_height(rl_p.x, rl_p.z)
	var h_rr := _sample_drive_height(rr_p.x, rr_p.z)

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


func _sample_drive_height(x: float, z: float) -> float:
	var h := track.sample_height(x, z)
	if BossRules.is_point_on_quarry_cover(x, z):
		return h + 0.25
	return h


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


func _update_menu_backdrop(dt: float) -> void:
	_cam_shake = 0.0
	var idle_menu := game_menu != null and not game_menu.rules.has_active_mission
	if idle_menu:
		_speed = 0.0
		_cam_dist = 8.2
		_cam_pitch_deg = 20.0
		_cam_yaw_offset = wrapf(_cam_yaw_offset + dt * 0.14, -PI, PI)
	_step_atmosphere(dt, idle_menu)
	_step_ambience(dt, true, true)
	_sync_rig_transform(dt)
	_update_camera(dt)
	if track != null:
		track.update_dust(dt, rig, 0.0)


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


func _apply_outro_camera(cam_info: Dictionary, dt: float) -> void:
	if camera == null or cam_info.is_empty():
		return
	var pos := cam_info.get("pos", camera.global_position) as Vector3
	var tgt := cam_info.get("look_at", Vector3.ZERO) as Vector3
	if track != null:
		pos.y = maxf(pos.y, track.sample_height(pos.x, pos.z) + 4.5)
	var k := 1.0 if dt >= 0.99 else (1.0 - exp(-4.5 * dt))
	camera.global_position = camera.global_position.lerp(pos, k)
	camera.look_at(tgt)


func _shop_upgrade_title(upgrade_id: String) -> String:
	for item in CargoRules.get_shop_catalog():
		if String(item.get("id", "")) == upgrade_id:
			return String(item.get("title", upgrade_id))
	return upgrade_id
