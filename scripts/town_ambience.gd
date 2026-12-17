class_name TownAmbience
extends Node3D
## Procedural Perfection town soundscape: soft broadband wind and faint intermittent radios.

const SAMPLE_RATE := 8000
const WIND_SECONDS := 6.0
const WIND_FADE_SECONDS := 1.5
const RADIO_SECONDS := 8.0
const RADIO_NOTE_SECONDS := 0.42
const RADIO_NOTES := [261.63, 329.63, 392.0, 329.63, 293.66, 246.94]


func _ready() -> void:
	var wind_stream := _build_wind_stream()
	var radio_stream := _build_radio_stream()
	if wind_stream == null or radio_stream == null:
		return
	_add_loop(wind_stream, Vector3(0.0, 3.0, -30.0), -19.0, 26.0, 210.0)
	_add_loop(radio_stream, Vector3(-12.0, 2.2, 8.0), -22.0, 5.0, 26.0)
	_add_loop(radio_stream, Vector3(7.0, 2.2, -24.0), -22.0, 5.0, 26.0)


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


func _build_wind_stream() -> AudioStreamWAV:
	var count := int(round(WIND_SECONDS * float(SAMPLE_RATE)))
	var fade := int(round(WIND_FADE_SECONDS * float(SAMPLE_RATE)))
	var total := count + fade
	var generated := PackedFloat32Array()
	generated.resize(total)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5EED39
	var air := 0.0
	var low := 0.0
	var air_alpha := 1.0 - exp(-TAU * 420.0 / float(SAMPLE_RATE))
	var low_alpha := 1.0 - exp(-TAU * 70.0 / float(SAMPLE_RATE))
	for i in total:
		var t := float(i) / float(SAMPLE_RATE)
		var white := rng.randf() * 2.0 - 1.0
		air += air_alpha * (white - air)
		low += low_alpha * (white - low)
		var gust := 0.58 + 0.24 * sin(TAU * t / WIND_SECONDS)
		gust += 0.18 * sin(TAU * 2.0 * t / WIND_SECONDS + 1.3)
		generated[i] = (air - low) * gust * 0.90
	var samples := PackedFloat32Array()
	samples.resize(count)
	for i in count:
		if i < fade:
			var blend := float(i) / float(fade)
			samples[i] = generated[i] * blend + generated[count + i] * (1.0 - blend)
		else:
			samples[i] = generated[i]
	return _make_wav(samples)


func _build_radio_stream() -> AudioStreamWAV:
	var count := int(round(RADIO_SECONDS * float(SAMPLE_RATE)))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var phrase_len := float(RADIO_NOTES.size()) * RADIO_NOTE_SECONDS
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		samples[i] = _radio_at(t, phrase_len)
	return _make_wav(samples)


func _radio_at(t: float, phrase_len: float) -> float:
	if t >= phrase_len:
		return 0.0
	var note_index := int(t / RADIO_NOTE_SECONDS)
	var local := t - float(note_index) * RADIO_NOTE_SECONDS
	var freq := float(RADIO_NOTES[note_index])
	var env := sin(PI * local / RADIO_NOTE_SECONDS)
	env *= env
	var phase := TAU * freq * local
	var v := 0.30 * sin(phase)
	v += 0.07 * sin(phase * 2.0)
	v += 0.03 * sin(phase * 3.0)
	return v * env * 0.55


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
