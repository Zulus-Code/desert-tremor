class_name DesertAmbience
extends Node
## Soft procedural desert soundscape driven by biome, speed, surface, and time of day.

const SAMPLE_RATE := 11025
const BASE_CAP_WIND := 0.16
const BASE_CAP_SAND := 0.20
const BASE_CAP_CICADA := 0.07
const BASE_CAP_HUB := 0.05

var _wind_player: AudioStreamPlayer
var _sand_player: AudioStreamPlayer
var _cicada_player: AudioStreamPlayer
var _hub_player: AudioStreamPlayer

var _wind_g := 0.0
var _sand_g := 0.0
var _cicada_g := 0.0
var _hub_g := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 41041
	_wind_player = _spawn_player("WindLayer", _make_wind_stream())
	_sand_player = _spawn_player("SandLayer", _make_sand_stream())
	_cicada_player = _spawn_player("CicadaLayer", _make_cicada_stream())
	_hub_player = _spawn_player("HubPresenceLayer", _make_hub_stream())


## Smoothly updates ambient layer gains and speed-tracked sand pitch each frame.
func update_ambience(
	dt: float,
	pos_xz: Vector2,
	speed_mps: float,
	on_track: bool,
	on_rock: bool,
	in_tunnel: bool,
	night_factor: float,
	menu_attenuation: float = 1.0
) -> void:
	var targets := WorldRules.compute_desert_ambience(
		pos_xz, speed_mps, on_track, on_rock, in_tunnel, night_factor
	)
	var k_fast := 1.0 - exp(-5.5 * maxf(dt, 0.0))
	var k_slow := 1.0 - exp(-2.8 * maxf(dt, 0.0))
	var att := clampf(menu_attenuation, 0.0, 1.0)

	_wind_g = lerpf(_wind_g, float(targets["wind_gain"]) * att, k_fast)
	_sand_g = lerpf(_sand_g, float(targets["sand_gain"]) * att, k_fast)
	_cicada_g = lerpf(_cicada_g, float(targets["cicada_gain"]) * att, k_slow)
	_hub_g = lerpf(_hub_g, float(targets["hub_gain"]) * att, k_slow)

	_apply_gain(_wind_player, _wind_g * BASE_CAP_WIND)
	_apply_gain(_sand_player, _sand_g * BASE_CAP_SAND)
	if _sand_player != null:
		var spd_t := clampf(absf(speed_mps) / 30.0, 0.0, 1.0)
		_sand_player.pitch_scale = lerpf(0.86, 1.24, spd_t)
	_apply_gain(_cicada_player, _cicada_g * BASE_CAP_CICADA)
	_apply_gain(_hub_player, _hub_g * BASE_CAP_HUB)


func _spawn_player(node_name: String, stream: AudioStreamWAV) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = node_name
	p.stream = stream
	p.volume_db = -80.0
	add_child(p)
	p.play()
	return p


func _apply_gain(player: AudioStreamPlayer, linear_gain: float) -> void:
	if player == null:
		return
	if linear_gain <= 0.0005:
		player.volume_db = -80.0
	else:
		player.volume_db = clampf(linear_to_db(linear_gain), -72.0, 0.0)


func _make_wind_stream() -> AudioStreamWAV:
	var secs := 6.0
	var count := int(secs * float(SAMPLE_RATE))
	var xfade := int(0.30 * float(SAMPLE_RATE))
	var buf := PackedFloat32Array()
	buf.resize(count + xfade)
	var lp1 := 0.0
	var lp2 := 0.0
	for i in buf.size():
		var t := float(i) / float(SAMPLE_RATE)
		var white := _rng.randf_range(-1.0, 1.0)
		lp1 = lerpf(lp1, white, 0.045)
		lp2 = lerpf(lp2, lp1, 0.022)
		var swell := 0.72 + 0.28 * sin(TAU * t * (1.0 / 3.0))
		buf[i] = lp2 * 2.8 * swell
	return _encode_loop_wav(buf, count, xfade)


func _make_sand_stream() -> AudioStreamWAV:
	var secs := 3.5
	var count := int(secs * float(SAMPLE_RATE))
	var xfade := int(0.20 * float(SAMPLE_RATE))
	var buf := PackedFloat32Array()
	buf.resize(count + xfade)
	var prev_w := 0.0
	var lp := 0.0
	for i in buf.size():
		var t := float(i) / float(SAMPLE_RATE)
		var white := _rng.randf_range(-1.0, 1.0)
		# Crisp mid-high sand/gravel band without sub rumble
		var hp := white - prev_w * 0.72
		prev_w = white
		lp = lerpf(lp, hp, 0.36)
		var grit := 0.88 + 0.12 * sin(TAU * t * 7.0)
		buf[i] = clampf(lp * 0.95 * grit, -0.95, 0.95)
	return _encode_loop_wav(buf, count, xfade)


func _make_cicada_stream() -> AudioStreamWAV:
	var secs := 5.0
	var count := int(secs * float(SAMPLE_RATE))
	var xfade := int(0.25 * float(SAMPLE_RATE))
	var buf := PackedFloat32Array()
	buf.resize(count + xfade)
	var lp := 0.0
	for i in buf.size():
		var t := float(i) / float(SAMPLE_RATE)
		var white := _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.32)
		var hiss := white - lp
		var pulse_a := maxf(0.0, sin(TAU * t * 0.40))
		var pulse_b := 0.55 + 0.45 * sin(TAU * t * 14.0)
		var carrier := 0.55 * hiss + 0.45 * sin(TAU * t * 3920.0) * (0.4 + 0.6 * pulse_b)
		var env := 0.25 + 0.75 * pulse_a * pulse_a
		buf[i] = clampf(carrier * env * 0.65, -0.95, 0.95)
	return _encode_loop_wav(buf, count, xfade)


func _make_hub_stream() -> AudioStreamWAV:
	var secs := 4.0
	var count := int(secs * float(SAMPLE_RATE))
	var xfade := int(0.25 * float(SAMPLE_RATE))
	var buf := PackedFloat32Array()
	buf.resize(count + xfade)
	var lp1 := 0.0
	var lp2 := 0.0
	for i in buf.size():
		var white := _rng.randf_range(-1.0, 1.0)
		lp1 = lerpf(lp1, white, 0.12)
		lp2 = lerpf(lp2, lp1, 0.04)
		var band := lp1 - lp2
		buf[i] = clampf(band * 1.45, -0.95, 0.95)
	return _encode_loop_wav(buf, count, xfade)


func _encode_loop_wav(buf: PackedFloat32Array, count: int, xfade: int) -> AudioStreamWAV:
	var pcm := PackedByteArray()
	pcm.resize(count * 2)
	for i in count:
		var sample := buf[i]
		if i < xfade:
			var w := float(i) / float(xfade)
			sample = lerpf(buf[count + i], buf[i], w)
		var s16 := clampi(roundi(clampf(sample, -1.0, 1.0) * 32000.0), -32767, 32767)
		pcm.encode_s16(i * 2, s16)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = count
	return wav
