class_name InputController
extends RefCounted
## Simplified unified input: 4 core controls on Logitech F710 (LS, RT/LT, A, RB) and Keyboard+Mouse.

# Device selection and gamepad calibration live in InputRules.

var active_device := "kbm"
var throttle := 0.0
var steer := 0.0
var fire_held := false
var boost_held := false
var use_held := false

var lock_pressed := false
var restart_pressed := false
var confirm_pressed := false
var use_pressed := false
var skip_dialog_pressed := false

var menu_pressed := false
var menu_back_pressed := false
var menu_confirm_pressed := false
var menu_move_y := 0
var next_mission_pressed := false
var map_toggle_pressed := false
var decoy_pressed := false

var camera_stick := Vector2.ZERO
var mouse_orbit_delta := Vector2.ZERO
var zoom_delta := 0.0

var _prev_buttons: Dictionary = {}
var _prev_keys: Dictionary = {}
var _prev_rmb := false
var _prev_menu_stick_dir := 0
var _combat_release_guard := false
var _mmb_dragging := false
var _pending_mouse_delta := Vector2.ZERO
var _pending_zoom := 0.0
var _pad_id := 0
var _pad_states: Dictionary = {}


func handle_event(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			active_device = "kbm"
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			_mmb_dragging = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_pending_zoom -= 0.65
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_pending_zoom += 0.65
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _mmb_dragging or mm.relative.length_squared() > 36.0:
			active_device = "kbm"
		if _mmb_dragging:
			_pending_mouse_delta += mm.relative
	elif event is InputEventKey:
		if (event as InputEventKey).pressed:
			active_device = "kbm"
	elif event is InputEventJoypadButton:
		var jb := event as InputEventJoypadButton
		if jb.pressed:
			active_device = "gamepad"
			_pad_id = jb.device
	elif event is InputEventJoypadMotion:
		var jm := event as InputEventJoypadMotion
		var pad_state := _pad_state(jm.device)
		if InputRules.should_activate_on_motion(pad_state, jm.axis, jm.axis_value, active_device):
			active_device = "gamepad"
			_pad_id = jm.device


func poll(dt: float = 1.0 / 60.0) -> void:
	mouse_orbit_delta = _pending_mouse_delta
	zoom_delta = _pending_zoom
	_pending_mouse_delta = Vector2.ZERO
	_pending_zoom = 0.0

	var pads := Input.get_connected_joypads()
	var has_pad := not pads.is_empty()
	if has_pad and not pads.has(_pad_id):
		_pad_id = pads[0]
	if not has_pad and active_device == "gamepad":
		active_device = "kbm"

	var kb_throttle := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		kb_throttle += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		kb_throttle -= 1.0

	var kb_steer := 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		kb_steer += 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		kb_steer -= 1.0

	var use_pad := has_pad and active_device == "gamepad"
	var pad_throttle := 0.0
	var pad_steer := 0.0
	var pad_cam := Vector2.ZERO
	var pad_ly := 0.0
	if has_pad:
		var st := _pad_state(_pad_id)
		var rt := InputRules.step_trigger(st, JOY_AXIS_TRIGGER_RIGHT, Input.get_joy_axis(_pad_id, JOY_AXIS_TRIGGER_RIGHT), active_device, dt)
		var lt := InputRules.step_trigger(st, JOY_AXIS_TRIGGER_LEFT, Input.get_joy_axis(_pad_id, JOY_AXIS_TRIGGER_LEFT), active_device, dt)
		var lx := InputRules.step_stick(st, JOY_AXIS_LEFT_X, Input.get_joy_axis(_pad_id, JOY_AXIS_LEFT_X), active_device, dt)
		pad_ly = InputRules.step_stick(st, JOY_AXIS_LEFT_Y, Input.get_joy_axis(_pad_id, JOY_AXIS_LEFT_Y), active_device, dt)
		var rx := InputRules.step_stick(st, JOY_AXIS_RIGHT_X, Input.get_joy_axis(_pad_id, JOY_AXIS_RIGHT_X), active_device, dt)
		var ry := InputRules.step_stick(st, JOY_AXIS_RIGHT_Y, Input.get_joy_axis(_pad_id, JOY_AXIS_RIGHT_Y), active_device, dt)
		if use_pad:
			pad_throttle = rt - lt
			pad_steer = -lx
			pad_cam = Vector2(rx, ry)

	throttle = clampf(kb_throttle + pad_throttle, -1.0, 1.0)
	steer = clampf(kb_steer + pad_steer, -1.0, 1.0)
	camera_stick = pad_cam

	var k_esc := _key_just(KEY_ESCAPE)
	var k_enter := _key_just(KEY_ENTER)
	var k_space := _key_just(KEY_SPACE)
	var k_w := _key_just(KEY_W)
	var k_up := _key_just(KEY_UP)
	var k_s := _key_just(KEY_S)
	var k_down := _key_just(KEY_DOWN)
	var k_f := _key_just(KEY_F)
	var k_back := _key_just(KEY_BACKSPACE)
	var k_e := _key_just(KEY_E)
	var k_q := _key_just(KEY_Q)
	var k_tab := _key_just(KEY_TAB)
	var k_m := _key_just(KEY_M)
	var k_g := _key_just(KEY_G)

	var j_start := use_pad and _joy_just(_pad_id, JOY_BUTTON_START)
	var j_a := use_pad and _joy_just(_pad_id, JOY_BUTTON_A)
	var j_b := use_pad and _joy_just(_pad_id, JOY_BUTTON_B)
	var j_up := use_pad and _joy_just(_pad_id, JOY_BUTTON_DPAD_UP)
	var j_down := use_pad and _joy_just(_pad_id, JOY_BUTTON_DPAD_DOWN)
	var j_back := use_pad and _joy_just(_pad_id, JOY_BUTTON_BACK)
	var j_x := use_pad and _joy_just(_pad_id, JOY_BUTTON_X)
	var j_lb := use_pad and _joy_just(_pad_id, JOY_BUTTON_LEFT_SHOULDER)

	menu_pressed = k_esc or j_start
	menu_back_pressed = k_esc or j_b
	menu_confirm_pressed = k_enter or k_space or j_a or j_start
	next_mission_pressed = k_enter
	skip_dialog_pressed = k_q or k_tab or j_b
	map_toggle_pressed = k_m or j_lb

	var stick_dir := 0
	if use_pad:
		if pad_ly < -0.55:
			stick_dir = -1
		elif pad_ly > 0.55:
			stick_dir = 1
	var stick_up := stick_dir == -1 and _prev_menu_stick_dir != -1
	var stick_down := stick_dir == 1 and _prev_menu_stick_dir != 1
	_prev_menu_stick_dir = stick_dir

	menu_move_y = 0
	if k_w or k_up or j_up or stick_up:
		menu_move_y -= 1
	if k_s or k_down or j_down or stick_down:
		menu_move_y += 1

	var raw_fire := (
		Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		or Input.is_key_pressed(KEY_SPACE)
		or (use_pad and Input.is_joy_button_pressed(_pad_id, JOY_BUTTON_Y))
	)
	var raw_use_held := (
		Input.is_key_pressed(KEY_E)
		or (use_pad and Input.is_joy_button_pressed(_pad_id, JOY_BUTTON_X))
	)
	var rmb_just := _rmb_just()
	var raw_lock_held := (
		Input.is_key_pressed(KEY_F)
		or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		or (use_pad and Input.is_joy_button_pressed(_pad_id, JOY_BUTTON_A))
	)

	if _combat_release_guard:
		if not raw_fire and not raw_use_held and not raw_lock_held and not Input.is_key_pressed(KEY_ENTER):
			_combat_release_guard = false

	if _combat_release_guard:
		fire_held = false
		use_held = false
		lock_pressed = false
		confirm_pressed = false
		use_pressed = false
		decoy_pressed = false
	else:
		fire_held = raw_fire
		use_held = raw_use_held
		lock_pressed = k_f or rmb_just or j_a
		confirm_pressed = lock_pressed or k_enter or k_space or j_start
		use_pressed = k_e or j_x
		decoy_pressed = k_g or j_down

	boost_held = (
		Input.is_key_pressed(KEY_SHIFT)
		or (use_pad and Input.is_joy_button_pressed(_pad_id, JOY_BUTTON_RIGHT_SHOULDER))
	)
	restart_pressed = k_back or j_back
	if not use_pad:
		_prev_buttons.clear()
		_prev_menu_stick_dir = 0


func suppress_combat_until_release() -> void:
	_combat_release_guard = true
	fire_held = false
	use_held = false
	lock_pressed = false
	confirm_pressed = false
	use_pressed = false
	decoy_pressed = false


func rumble(weak: float, strong: float, duration: float) -> void:
	if active_device != "gamepad":
		return
	var pads := Input.get_connected_joypads()
	if pads.has(_pad_id):
		Input.start_joy_vibration(_pad_id, weak, strong, duration)


func has_gamepad() -> bool:
	return not Input.get_connected_joypads().is_empty()


func _pad_state(pad_id: int) -> Dictionary:
	if not _pad_states.has(pad_id):
		_pad_states[pad_id] = InputRules.make_pad_state()
	return _pad_states[pad_id]


func _key_just(keycode: Key) -> bool:
	var down := Input.is_key_pressed(keycode)
	var prev: bool = _prev_keys.get(keycode, false)
	_prev_keys[keycode] = down
	return down and not prev


func _joy_just(pad: int, btn: JoyButton) -> bool:
	var down := Input.is_joy_button_pressed(pad, btn)
	var prev: bool = _prev_buttons.get(btn, false)
	_prev_buttons[btn] = down
	return down and not prev


func _rmb_just() -> bool:
	var down := Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	var prev := _prev_rmb
	_prev_rmb = down
	return down and not prev
