class_name InputController
extends RefCounted
## Unified input adapter supporting Keyboard+Mouse and Logitech F710 (XInput) simultaneously.

const STICK_DEADZONE := 0.14
const TRIGGER_DEADZONE := 0.06

var active_device := "kbm"
var throttle := 0.0
var steer := 0.0
var handbrake := false
var fire_held := false
var look_back := false

var lock_pressed := false
var cycle_target_dir := 0
var camera_cycle_pressed := false
var headlights_pressed := false
var theme_pressed := false
var reset_pressed := false

var camera_stick := Vector2.ZERO
var mouse_orbit_delta := Vector2.ZERO
var zoom_delta := 0.0

var _prev_buttons: Dictionary = {}
var _prev_keys: Dictionary = {}
var _mouse_dragging := false
var _pending_mouse_delta := Vector2.ZERO
var _pending_zoom := 0.0
var _pad_id := 0


func handle_event(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		active_device = "kbm"
		if mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_mouse_dragging = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_pending_zoom -= 0.65
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_pending_zoom += 0.65
	elif event is InputEventMouseMotion:
		active_device = "kbm"
		if _mouse_dragging:
			_pending_mouse_delta += (event as InputEventMouseMotion).relative
	elif event is InputEventKey:
		if (event as InputEventKey).pressed:
			active_device = "kbm"
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if event is InputEventJoypadButton and (event as InputEventJoypadButton).pressed:
			active_device = "gamepad"
			_pad_id = event.device
		elif event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.25:
			active_device = "gamepad"
			_pad_id = event.device


func poll() -> void:
	mouse_orbit_delta = _pending_mouse_delta
	zoom_delta = _pending_zoom
	_pending_mouse_delta = Vector2.ZERO
	_pending_zoom = 0.0

	var pads := Input.get_connected_joypads()
	var has_pad := not pads.is_empty()
	if has_pad and not pads.has(_pad_id):
		_pad_id = pads[0]

	# Keyboard driving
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

	# Gamepad driving (Logitech F710 XInput)
	var pad_throttle := 0.0
	var pad_steer := 0.0
	var pad_cam := Vector2.ZERO
	if has_pad:
		var rt := _shape_trigger(Input.get_joy_axis(_pad_id, JOY_AXIS_TRIGGER_RIGHT))
		var lt := _shape_trigger(Input.get_joy_axis(_pad_id, JOY_AXIS_TRIGGER_LEFT))
		pad_throttle = rt - lt
		pad_steer = -_shape_axis(Input.get_joy_axis(_pad_id, JOY_AXIS_LEFT_X))
		pad_cam = Vector2(
			_shape_axis(Input.get_joy_axis(_pad_id, JOY_AXIS_RIGHT_X)),
			_shape_axis(Input.get_joy_axis(_pad_id, JOY_AXIS_RIGHT_Y))
		)

	throttle = clampf(kb_throttle + pad_throttle, -1.0, 1.0)
	steer = clampf(kb_steer + pad_steer, -1.0, 1.0)
	camera_stick = pad_cam

	handbrake = Input.is_key_pressed(KEY_SPACE) or (has_pad and Input.is_joy_button_pressed(_pad_id, JOY_BUTTON_LEFT_SHOULDER))
	fire_held = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or (has_pad and Input.is_joy_button_pressed(_pad_id, JOY_BUTTON_RIGHT_SHOULDER))
	look_back = Input.is_key_pressed(KEY_V) or (has_pad and Input.is_joy_button_pressed(_pad_id, JOY_BUTTON_B))

	lock_pressed = _key_just(KEY_F) or _key_just(KEY_TAB) or (has_pad and _joy_just(_pad_id, JOY_BUTTON_A))
	camera_cycle_pressed = _key_just(KEY_C) or (has_pad and _joy_just(_pad_id, JOY_BUTTON_Y))
	headlights_pressed = _key_just(KEY_H) or (has_pad and _joy_just(_pad_id, JOY_BUTTON_X))
	theme_pressed = _key_just(KEY_T) or (has_pad and _joy_just(_pad_id, JOY_BUTTON_DPAD_UP))
	reset_pressed = _key_just(KEY_BACKSPACE) or (has_pad and _joy_just(_pad_id, JOY_BUTTON_BACK))

	cycle_target_dir = 0
	if _key_just(KEY_Q) or (has_pad and _joy_just(_pad_id, JOY_BUTTON_DPAD_LEFT)):
		cycle_target_dir -= 1
	if _key_just(KEY_E) or (has_pad and _joy_just(_pad_id, JOY_BUTTON_DPAD_RIGHT)):
		cycle_target_dir += 1


func rumble(weak: float, strong: float, duration: float) -> void:
	if active_device != "gamepad":
		return
	var pads := Input.get_connected_joypads()
	if pads.has(_pad_id):
		Input.start_joy_vibration(_pad_id, weak, strong, duration)


func has_gamepad() -> bool:
	return not Input.get_connected_joypads().is_empty()


func _shape_axis(raw: float) -> float:
	var mag := absf(raw)
	if mag < STICK_DEADZONE:
		return 0.0
	var norm := (mag - STICK_DEADZONE) / (1.0 - STICK_DEADZONE)
	return signf(raw) * pow(norm, 1.35)


func _shape_trigger(raw: float) -> float:
	var clamped := clampf(raw, 0.0, 1.0)
	if clamped < TRIGGER_DEADZONE:
		return 0.0
	return (clamped - TRIGGER_DEADZONE) / (1.0 - TRIGGER_DEADZONE)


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
