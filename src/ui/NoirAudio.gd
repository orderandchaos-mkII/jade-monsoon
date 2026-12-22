extends Node

## Procedural Noir Monsoon Jazz Ambience & Polyphonic Tactical Audio Engine.
## Synthesizes monsoon rain + smoky Dm9 upright-bass/Rhodes drone plus an 8-voice polyphonic
## SFX pool (industrial metallic foley, foil tears, hover tension hums, and rarity stingers).

var muted: bool = false
var _ambience_player: AudioStreamPlayer = null
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0
var _sfx_cache: Dictionary = {}
var _headless: bool = false

const POOL_SIZE := 8


func _ready() -> void:
	_headless = DisplayServer.get_name() == "headless"
	if _headless:
		return

	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.volume_db = -18.0
	add_child(_ambience_player)

	for _i in range(POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.volume_db = -9.0
		add_child(p)
		_sfx_pool.append(p)

	_build_sfx_cache()
	_start_noir_ambience()


func toggle_mute() -> bool:
	muted = not muted
	if _ambience_player != null:
		_ambience_player.stream_paused = muted
	return muted


func play_sfx(name_id: String, pitch_scale: float = 1.0, vol_offset_db: float = 0.0) -> void:
	if _headless or muted or _sfx_pool.is_empty():
		return
	if not _sfx_cache.has(name_id):
		return
	# Prefer an idle voice; fall back to round-robin voice stealing
	var chosen: AudioStreamPlayer = null
	for p in _sfx_pool:
		if not p.playing:
			chosen = p
			break
	if chosen == null:
		chosen = _sfx_pool[_sfx_cursor % _sfx_pool.size()]
		_sfx_cursor += 1
	chosen.stream = _sfx_cache[name_id]
	chosen.pitch_scale = clampf(pitch_scale, 0.5, 2.2)
	chosen.volume_db = -9.0 + vol_offset_db
	chosen.play()


func _build_sfx_cache() -> void:
	# Core tactical UI & battlefield cues
	_sfx_cache["click"] = _synth_tone(640.0, 0.045, "square", 0.24)
	_sfx_cache["deploy"] = _synth_chord([220.0, 277.18, 329.63], 0.18, 0.35)
	_sfx_cache["move"] = _synth_tone(180.0, 0.09, "triangle", 0.30)
	_sfx_cache["combat"] = _synth_noise_burst(0.22, 0.45)
	_sfx_cache["pack"] = _synth_chord([293.66, 349.23, 440.0, 523.25], 0.42, 0.35)
	_sfx_cache["error"] = _synth_tone(130.0, 0.14, "saw", 0.30)
	_sfx_cache["alert"] = _synth_chord([329.63, 415.30, 493.88], 0.24, 0.32)

	# Studio Pack Unboxing Foley & Rarity Stingers
	_sfx_cache["pack_thud"] = _synth_heavy_thud()
	_sfx_cache["pack_slice_tick"] = _synth_foil_slice_tick()
	_sfx_cache["pack_rip_burst"] = _synth_pack_rip_burst()
	_sfx_cache["card_deal"] = _synth_card_deal()
	_sfx_cache["hover_uncommon"] = _synth_hover_hum([293.66, 440.0], 0.20, 0.16)
	_sfx_cache["hover_rare"] = _synth_hover_hum([146.83, 220.0, 329.63], 0.30, 0.22)
	_sfx_cache["hover_epic"] = _synth_hover_hum([73.42, 146.83, 220.0, 329.63, 440.0], 0.38, 0.28)
	_sfx_cache["flip_common"] = _synth_card_snap(420.0, 0.11, 0.28)
	_sfx_cache["flip_uncommon"] = _synth_chime_reveal([587.33, 880.0], 0.24, 0.28)
	_sfx_cache["flip_rare"] = _synth_rare_stinger()
	_sfx_cache["flip_epic"] = _synth_epic_stinger()
	_sfx_cache["foil_crack"] = _synth_foil_overload_crack()
	_sfx_cache["scrap_tick"] = _synth_tone(1180.0, 0.04, "triangle", 0.22)


func _start_noir_ambience() -> void:
	# Seamless 8-second looping monsoon rain + smoky Dm9 upright-bass/Rhodes drone
	var rate := 22050
	var duration := 8.0
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9090
	var lp := 0.0

	for i in range(samples):
		var t := float(i) / float(rate)
		var white := rng.randf_range(-1.0, 1.0)
		lp = lp * 0.86 + white * 0.14
		var rain := lp * 0.18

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

	var wav := _wrap_wav(data, rate, true, samples)
	_ambience_player.stream = wav
	_ambience_player.play()


func _wrap_wav(data: PackedByteArray, rate: int = 22050, looping: bool = false, loop_end: int = 0) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	if looping:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = loop_end
	wav.data = data
	return wav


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
	return _wrap_wav(data, rate)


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
	return _wrap_wav(data, rate)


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
	return _wrap_wav(data, rate)


func _synth_heavy_thud() -> AudioStreamWAV:
	# Weighty metallic canister landing on tactical table
	var rate := 22050
	var duration := 0.28
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1101
	var lp := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		var sub_f := 105.0 * exp(-t * 9.0) + 36.0
		var sub := sin(TAU * sub_f * t) * exp(-t * 11.0) * 0.72
		var clunk := sin(TAU * 310.0 * t) * exp(-t * 34.0) * 0.26
		lp = lp * 0.65 + rng.randf_range(-1.0, 1.0) * 0.35
		var impact := lp * exp(-t * 28.0) * 0.28
		var v := clampf((sub + clunk + impact) * 0.62, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_foil_slice_tick() -> AudioStreamWAV:
	# Crisp metallic foil-wrapper tear friction micro-burst (triggered while dragging!)
	var rate := 22050
	var duration := 0.068
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var prev := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		var env := sin(PI * clampf(t / duration, 0.0, 1.0)) * exp(-t * 12.0)
		var w := rng.randf_range(-1.0, 1.0)
		# High-pass metallic crinkle + zipper resonance
		var hp := w - prev * 0.82
		prev = w
		var zing := sin(TAU * (1850.0 + t * 5500.0) * t) * 0.22
		var v := clampf((hp * 0.55 + zing) * env * 0.45, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_pack_rip_burst() -> AudioStreamWAV:
	# Final metallic shear + pneumatic decompression hiss + resonant warm chord swell
	var rate := 22050
	var duration := 0.62
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3307
	var prev := 0.0
	var lp := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		var w := rng.randf_range(-1.0, 1.0)
		var hp := w - prev * 0.78
		prev = w
		lp = lp * 0.78 + w * 0.22
		var rip := hp * exp(-t * 14.0) * 0.42
		var hiss := lp * exp(-t * 5.2) * 0.22
		var sub := sin(TAU * (92.0 - 44.0 * minf(1.0, t * 3.0)) * t) * exp(-t * 7.5) * 0.52
		var swell_env := minf(1.0, t * 14.0) * exp(-t * 3.8)
		var chord := (
			sin(TAU * 293.66 * t) * 0.24 +
			sin(TAU * 440.0 * t) * 0.20 +
			sin(TAU * 523.25 * t) * 0.18 +
			sin(TAU * 659.25 * t) * 0.14
		) * swell_env * 0.44
		var v := clampf((rip + hiss + sub + chord) * 0.65, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_card_deal() -> AudioStreamWAV:
	# Smooth pneumatic card swoosh ending with a crisp cardstock placement tap
	var rate := 22050
	var duration := 0.14
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4412
	var lp := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		var u := t / duration
		lp = lp * 0.62 + rng.randf_range(-1.0, 1.0) * 0.38
		var whoosh := lp * sin(PI * u) * 0.26
		var tap := 0.0
		if u > 0.70:
			var tu := (u - 0.70) / 0.30
			tap = sin(TAU * 260.0 * (t - duration * 0.70)) * exp(-tu * 9.0) * 0.34
		var v := clampf((whoosh + tap) * 0.68, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_hover_hum(freqs: Array, duration: float, gain: float) -> AudioStreamWAV:
	# Soft swelling tension hum for hovering high-rarity face-down cards
	var rate := 22050
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	for i in range(samples):
		var t := float(i) / float(rate)
		var u := t / duration
		var env := sin(PI * u) * (0.65 + 0.35 * sin(TAU * 12.0 * t))
		var sum := 0.0
		for f in freqs:
			sum += sin(TAU * float(f) * (1.0 + 0.03 * u) * t)
		var v := clampf((sum / float(maxi(1, freqs.size()))) * env * gain, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_card_snap(freq: float, duration: float, gain: float) -> AudioStreamWAV:
	# Crisp cardstock flip flick + clean melodic tick
	var rate := 22050
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	var prev := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		var w := rng.randf_range(-1.0, 1.0)
		var snap := (w - prev * 0.7) * exp(-t * 65.0) * 0.45
		prev = w
		var ping := sin(TAU * freq * t) * exp(-t * 22.0) * 0.55
		var v := clampf((snap + ping) * gain, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_chime_reveal(freqs: Array, duration: float, gain: float) -> AudioStreamWAV:
	var rate := 22050
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	for i in range(samples):
		var t := float(i) / float(rate)
		var env := minf(1.0, t * 90.0) * exp(-t * 9.5)
		var sum := 0.0
		for idx in range(freqs.size()):
			var f := float(freqs[idx])
			sum += (sin(TAU * f * t) + 0.25 * sin(TAU * f * 2.0 * t)) * (1.0 if t >= float(idx) * 0.035 else 0.0)
		var v := clampf((sum / float(maxi(1, freqs.size()))) * env * gain, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_rare_stinger() -> AudioStreamWAV:
	# Smoky warm noir minor-9th Rhodes/brass pulse + bass thump
	var rate := 22050
	var duration := 0.68
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var freqs := [146.83, 220.0, 261.63, 329.63, 440.0, 659.25] # Dm9
	for i in range(samples):
		var t := float(i) / float(rate)
		var sub := sin(TAU * (85.0 * exp(-t * 8.0) + 55.0) * t) * exp(-t * 9.0) * 0.42
		var env := minf(1.0, t * 40.0) * exp(-t * 4.0)
		var sum := 0.0
		for j in range(freqs.size()):
			var f := float(freqs[j])
			var onset := float(j) * 0.022
			if t >= onset:
				var lt := t - onset
				sum += (sin(TAU * f * lt) + 0.22 * sin(TAU * f * 2.0 * lt) * exp(-lt * 8.0))
		var v := clampf((sub + (sum / float(freqs.size())) * env * 0.52) * 0.65, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_epic_stinger() -> AudioStreamWAV:
	# Monumental Sunpillar Reveal: deep sub-bass drop + ascending metallic shimmer bells + brassy chord swell
	var rate := 22050
	var duration := 1.18
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var chord_f := [73.42, 146.83, 220.0, 293.66, 369.99, 440.0, 659.25] # Lush Dmaj9 triumph
	var bell_f := [880.0, 1174.66, 1318.51, 1760.0]
	for i in range(samples):
		var t := float(i) / float(rate)
		# Heavy cinematic sub-bass drop
		var sub_f := 110.0 * exp(-t * 6.5) + 48.0
		var sub := sin(TAU * sub_f * t) * exp(-t * 4.8) * 0.55
		# Warm brassy chord body (soft-clipped harmonics)
		var c_env := minf(1.0, t * 18.0) * exp(-t * 2.3)
		var c_sum := 0.0
		for f in chord_f:
			c_sum += sin(TAU * float(f) * t) + 0.28 * sin(TAU * float(f) * 2.0 * t) * exp(-t * 3.0)
		var brass := tanh((c_sum / float(chord_f.size())) * 1.6) * c_env * 0.45
		# Shimmering Sunpillar crystalline chime cascade
		var b_sum := 0.0
		for j in range(bell_f.size()):
			var onset := 0.04 + float(j) * 0.055
			if t >= onset:
				var lt := t - onset
				var bf := float(bell_f[j])
				b_sum += (sin(TAU * bf * lt) + 0.35 * sin(TAU * bf * 2.756 * lt)) * exp(-lt * 6.5)
		var v := clampf((sub + brass + b_sum * 0.16) * 0.72, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_foil_overload_crack() -> AudioStreamWAV:
	# High-voltage crystalline crack + upward plasma pitch surge for mid-flip Foil Overload proc!
	var rate := 22050
	var duration := 0.42
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7777
	var prev := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		var u := t / duration
		var w := rng.randf_range(-1.0, 1.0)
		var crack := (w - prev * 0.85) * exp(-t * 32.0) * 0.65
		prev = w
		var sweep_f := 240.0 + 1600.0 * (u * u)
		var surge := sin(TAU * sweep_f * t) * sin(PI * u) * 0.38
		var ring := sin(TAU * 2349.3 * t) * exp(-t * 11.0) * 0.25
		var v := clampf((crack + surge + ring) * 0.66, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)
