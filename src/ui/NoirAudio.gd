extends Node

## Procedural Noir Monsoon Jazz Ambience & Tactical CRT Sound Effects.
## Synthesizes subtle monsoon rain + noir minor-9th Rhodes/bass pulse + tactile SFX cleanly in code.

var muted: bool = false
var _ambience_player: AudioStreamPlayer = null
var _sfx_player: AudioStreamPlayer = null
var _sfx_cache: Dictionary = {}
var _headless: bool = false


func _ready() -> void:
	_headless = DisplayServer.get_name() == "headless"
	if _headless:
		return

	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.volume_db = -18.0
	add_child(_ambience_player)

	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.volume_db = -10.0
	add_child(_sfx_player)

	_build_sfx_cache()
	_start_noir_ambience()


func toggle_mute() -> bool:
	muted = not muted
	if _ambience_player != null:
		_ambience_player.stream_paused = muted
	return muted


func play_sfx(name_id: String) -> void:
	if _headless or muted or _sfx_player == null:
		return
	if _sfx_cache.has(name_id):
		_sfx_player.stream = _sfx_cache[name_id]
		_sfx_player.play()


func _build_sfx_cache() -> void:
	_sfx_cache["click"] = _synth_tone(640.0, 0.045, "square", 0.25)
	_sfx_cache["deploy"] = _synth_chord([220.0, 277.18, 329.63], 0.18, 0.35)
	_sfx_cache["move"] = _synth_tone(180.0, 0.09, "triangle", 0.30)
	_sfx_cache["combat"] = _synth_noise_burst(0.22, 0.45)
	_sfx_cache["pack"] = _synth_chord([293.66, 349.23, 440.0, 523.25], 0.42, 0.35) # Dmin7 noir chime
	_sfx_cache["error"] = _synth_tone(130.0, 0.14, "saw", 0.30)
	_sfx_cache["alert"] = _synth_chord([329.63, 415.30, 493.88], 0.24, 0.32)


func _start_noir_ambience() -> void:
	# Generate a seamless 8-second looping monsoon rain + smoky Dm9 upright-bass/Rhodes drone
	var rate := 22050
	var duration := 8.0
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9090
	var lp := 0.0

	# Dm9 chord tones: D2 (73.42), A2 (110.0), F3 (174.61), C4 (261.63), E4 (329.63)
	for i in range(samples):
		var t := float(i) / float(rate)
		# Soft low-passed rain hiss
		var white := rng.randf_range(-1.0, 1.0)
		lp = lp * 0.86 + white * 0.14
		var rain := lp * 0.18

		# Warm pulsing bass & Rhodes minor-9th pad
		var bass_env := 0.5 + 0.5 * sin(TAU * t * 0.5)
		var bass := sin(TAU * 73.42 * t) * 0.22 * bass_env
		var pad_env := 0.55 + 0.45 * sin(TAU * t * 0.25)
		var pad := (
			sin(TAU * 174.61 * t) * 0.08 +
			sin(TAU * 261.63 * t) * 0.06 +
			sin(TAU * 329.63 * t) * 0.05
		) * pad_env

		var s := clampf(rain + bass + pad, -0.95, 0.95)
		var iv := int(s * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = samples
	wav.data = data
	_ambience_player.stream = wav
	_ambience_player.play()


func _synth_tone(freq: float, duration: float, wave: String, gain: float) -> AudioStreamWAV:
	var rate := 22050
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	for i in range(samples):
		var t := float(i) / float(rate)
		var env := exp(-t * 14.0 / maxf(duration, 0.05))
		var ph := fmod(t * freq, 1.0)
		var v := 0.0
		match wave:
			"square":
				v = 1.0 if ph < 0.5 else -1.0
			"saw":
				v = 2.0 * ph - 1.0
			"triangle":
				v = 4.0 * absf(ph - 0.5) - 1.0
			_:
				v = sin(TAU * freq * t)
		var iv := int(clampf(v * env * gain, -0.95, 0.95) * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	return wav


func _synth_chord(freqs: Array, duration: float, gain: float) -> AudioStreamWAV:
	var rate := 22050
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	for i in range(samples):
		var t := float(i) / float(rate)
		var env := exp(-t * 6.0 / maxf(duration, 0.1))
		var sum := 0.0
		for f in freqs:
			sum += sin(TAU * float(f) * t)
		var v := (sum / float(maxi(1, freqs.size()))) * env * gain
		var iv := int(clampf(v, -0.95, 0.95) * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	return wav


func _synth_noise_burst(duration: float, gain: float) -> AudioStreamWAV:
	var rate := 22050
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 404
	var lp := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		var env := exp(-t * 10.0 / maxf(duration, 0.1))
		lp = lp * 0.72 + rng.randf_range(-1.0, 1.0) * 0.28
		var thump := sin(TAU * (120.0 - 70.0 * (t / duration)) * t) * 0.6
		var v := (lp * 0.7 + thump) * env * gain
		var iv := int(clampf(v, -0.95, 0.95) * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	return wav
