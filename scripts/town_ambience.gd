class_name TownAmbience
extends Node3D
## Procedural Perfection town soundscape: wind, low town hum, and faint garage/shop radio.

const SAMPLE_RATE := 8000
const WIND_SECONDS := 4.0
const HUM_SECONDS := 2.0
const RADIO_SECONDS := 4.0


func _ready() -> void:
	var wind_stream := _build_stream(WIND_SECONDS, "wind")
	var hum_stream := _build_stream(HUM_SECONDS, "hum")
	var radio_stream := _build_stream(RADIO_SECONDS, "radio")
	if wind_stream == null or hum_stream == null or radio_stream == null:
		return
	_add_loop(wind_stream, Vector3(0.0, 3.0, -30.0), -13.0, 34.0, 320.0)
	_add_loop(hum_stream, Vector3(5.0, 1.8, -26.0), -15.0, 15.0, 95.0)
	_add_loop(radio_stream, Vector3(-12.0, 2.2, 8.0), -16.0, 10.0, 58.0)
	_add_loop(radio_stream, Vector3(7.0, 2.2, -24.0), -16.0, 10.0, 58.0)


func _add_loop(
	stream: AudioStreamWAV,
	pos: Vector3,
	volume_db: float,
	unit_size: float,
	max_distance: float
) -> void:
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.position = pos
	player.volume_db = volume_db
	player.unit_size = unit_size
	player.max_distance = max_distance
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	player.autoplay = true
	add_child(player)


func _build_stream(seconds: float, kind: String) -> AudioStreamWAV:
	return _make_wav(_synthesize(seconds, kind))


func _synthesize(seconds: float, kind: String) -> PackedFloat32Array:
	var count := int(round(seconds * float(SAMPLE_RATE)))
	var samples := PackedFloat32Array()
	samples.resize(count)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var v := 0.0
		if kind == "wind":
			v = _wind_at(t)
		elif kind == "hum":
			v = _hum_at(t)
		else:
			v = _radio_at(t)
		samples[i] = clampf(v, -0.85, 0.85)
	return samples


func _wind_at(t: float) -> float:
	var gust := 0.62 + 0.38 * sin(TAU * 0.25 * t)
	var v := 0.20 * sin(TAU * 68.0 * t) * gust
	v += 0.14 * sin(TAU * 102.0 * t + 0.7 * sin(TAU * 0.25 * t))
	v += 0.09 * sin(TAU * 153.0 * t + 1.1) * (0.5 + 0.5 * sin(TAU * 0.5 * t))
	v += 0.06 * sin(TAU * 221.0 * t)
	v += 0.04 * sin(TAU * 317.0 * t + 0.4 * sin(TAU * 0.75 * t))
	return v * 0.72


func _hum_at(t: float) -> float:
	var v := 0.11 * sin(TAU * 60.0 * t) + 0.075 * sin(TAU * 59.5 * t)
	v += 0.05 * sin(TAU * 120.0 * t) + 0.025 * sin(TAU * 180.0 * t)
	return v * (0.78 + 0.22 * sin(TAU * 0.5 * t))


func _radio_at(t: float) -> float:
	var gate := maxf(0.0, 0.55 + 0.35 * sin(TAU * 0.5 * t) + 0.15 * sin(TAU * 1.25 * t))
	var warble := 0.55 * sin(TAU * 2.0 * t)
	var v := 0.11 * sin(TAU * 440.0 * t + warble) + 0.06 * sin(TAU * 587.25 * t)
	v += 0.05 * sin(TAU * 659.25 * t + 0.3 * sin(TAU * 1.5 * t))
	var crackle := pow(maxf(0.0, sin(TAU * 0.75 * t)), 8.0) * 0.06 * sin(TAU * 1200.0 * t)
	return (v * (0.25 + 0.75 * gate) + crackle) * 0.8


func _make_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		var s := int(round(clampf(samples[i], -1.0, 1.0) * 32767.0))
		data.encode_s16(i * 2, s)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = samples.size()
	return wav
