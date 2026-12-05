extends SceneTree
## Two-process co-op smoke test. Start a host, then a client, on one machine:
##   godot --headless --path . --script res://tools/net_smoke.gd -- --host --seconds=25
##   godot --headless --path . --script res://tools/net_smoke.gd -- --join=127.0.0.1 --seconds=20
## Each copy drives its buggy in loud circles with the turret firing, then prints a summary.
## Exits 1 when the peer's buggy or the host's worms never showed up.

const STEER_FLIP_SEC := 3.0
const LOCK_TAP_SEC := 1.5

var _main: Node
var _t := 0.0
var _seconds := 20.0
var _max_remotes := 0
var _max_worms := 0
var _max_hunting := 0
var _min_hp := 100.0
var _steer_left := true
var _flip_t := 0.0
var _lock_t := 0.0
var _done := false


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seconds="):
			_seconds = maxf(3.0, arg.substr(10).to_float())
	var packed := load("res://scenes/main.tscn") as PackedScene
	_main = packed.instantiate()
	root.add_child(_main)


func _process(delta: float) -> bool:
	if _done:
		return false
	_t += delta
	var hunt := _main.get("net_hunt") as NetHunt
	if hunt == null or not hunt.active:
		if _t > _seconds:
			_finish(hunt)
		return false

	_drive(delta)
	var st := hunt.stats()
	_max_remotes = maxi(_max_remotes, int(st["remotes"]))
	_max_worms = maxi(_max_worms, int(st["worms"]))
	_max_hunting = maxi(_max_hunting, int(st["hunting"]))
	_min_hp = minf(_min_hp, float(st["hp"]))
	if _t > _seconds:
		_finish(hunt)
	return false


func _drive(delta: float) -> void:
	_set_key(KEY_W, true)
	_set_key(KEY_SPACE, true)
	_flip_t += delta
	if _flip_t > STEER_FLIP_SEC:
		_flip_t = 0.0
		_steer_left = not _steer_left
	_set_key(KEY_A, _steer_left)
	_set_key(KEY_D, not _steer_left)
	_lock_t += delta
	_set_key(KEY_F, _lock_t > LOCK_TAP_SEC)
	if _lock_t > LOCK_TAP_SEC + 0.1:
		_lock_t = 0.0


func _set_key(key: Key, pressed: bool) -> void:
	if Input.is_key_pressed(key) == pressed:
		return
	var ev := InputEventKey.new()
	ev.keycode = key
	ev.physical_keycode = key
	ev.pressed = pressed
	Input.parse_input_event(ev)


func _finish(hunt: NetHunt) -> void:
	_done = true
	var board: Dictionary = (hunt.stats()["scoreboard"] as Dictionary) if hunt != null else {}
	print("NET_SMOKE remotes=%d worms=%d hunting=%d min_hp=%.0f board=%s" % [
		_max_remotes, _max_worms, _max_hunting, _min_hp, str(board)
	])
	var ok := _max_remotes >= 1 and _max_worms >= 1
	print("NET_SMOKE %s" % ("PASSED" if ok else "FAILED"))
	quit(0 if ok else 1)
