extends Node

## Grimdark Jungle-Platoon Noir Ambience & 8-Voice Polyphonic Hardware Audio Engine.
## Synthesizes monsoon rain + dark Dm9 bass/Rhodes pad alongside heavy analog military foley:
## steel crate slams, serrated foil/canvas tears, pressurized airlock hiss, muted dossier slaps,
## analog radar/Geiger hover drones, dark D-minor low-brass warhorns, and rolling jungle thunder.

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
	_ambience_player.volume_db = -17.5
	add_child(_ambience_player)

	for _i in range(POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.volume_db = -8.5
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
	var chosen: AudioStreamPlayer = null
	for p in _sfx_pool:
		if not p.playing:
			chosen = p
			break
	if chosen == null:
		chosen = _sfx_pool[_sfx_cursor % _sfx_pool.size()]
		_sfx_cursor += 1
	chosen.stream = _sfx_cache[name_id]
	chosen.pitch_scale = clampf(pitch_scale, 0.55, 1.8)
	chosen.volume_db = -8.5 + vol_offset_db
	chosen.play()


func _build_sfx_cache() -> void:
	# Core tactical UI & battlefield cues (gritty muted analog hardware)
	_sfx_cache["click"] = _synth_mechanical_click(210.0, 0.038, 0.30)
	_sfx_cache["deploy"] = _synth_low_brass_hit([110.0, 146.83, 174.61], 0.24, 0.36)
	_sfx_cache["move"] = _synth_tone(135.0, 0.09, "triangle", 0.30)
	_sfx_cache["combat"] = _synth_noise_burst(0.24, 0.48)
	_sfx_cache["pack"] = _synth_pack_rip_burst()
	_sfx_cache["error"] = _synth_tone(98.0, 0.16, "saw", 0.30)
	_sfx_cache["alert"] = _synth_radio_squelch(260.0, 185.0, 0.16, 0.30)

	# Grimdark Field-Requisition Unboxing Foley & Low-Brass Stingers (ZERO bright plings!)
	_sfx_cache["pack_thud"] = _synth_heavy_crate_slam()
	_sfx_cache["pack_slice_tick"] = _synth_serrated_foil_rip()
	_sfx_cache["pack_rip_burst"] = _synth_pack_rip_burst()
	_sfx_cache["card_deal"] = _synth_dossier_slap()
	_sfx_cache["hover_uncommon"] = _synth_geiger_scan(1, 0.16, 0.20)
	_sfx_cache["hover_rare"] = _synth_radar_drone([73.42, 110.0], 0.32, 0.24)
	_sfx_cache["hover_epic"] = _synth_radar_drone([48.99, 73.42, 103.83], 0.42, 0.32)
	_sfx_cache["flip_common"] = _synth_dossier_flip()
	_sfx_cache["flip_uncommon"] = _synth_radio_confirm()
	_sfx_cache["flip_rare"] = _synth_rare_horn_lock()
	_sfx_cache["flip_epic"] = _synth_grimdark_warhorn_thunder()
	_sfx_cache["foil_crack"] = _synth_breaker_arc_crack()
	_sfx_cache["scrap_tick"] = _synth_mechanical_click(185.0, 0.032, 0.28)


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
		lp = lp * 0.88 + white * 0.12
		var rain := lp * 0.20

		var bass_env := 0.5 + 0.5 * sin(TAU * t * 0.5)
		var bass := sin(TAU * 73.42 * t) * 0.22 * bass_env
		var pad_env := 0.55 + 0.45 * sin(TAU * t * 0.25)
		var pad := (
			sin(TAU * 174.61 * t) * 0.07 +
			sin(TAU * 220.0 * t) * 0.06 +
			sin(TAU * 261.63 * t) * 0.04
		) * pad_env

		var s := clampf(rain + bass + pad, -0.95, 0.95)
		var iv := int(s * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF

	_ambience_player.stream = _wrap_wav(data, rate, true, samples)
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
	var lp := 0.0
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
		lp = lp * 0.65 + v * 0.35
		var iv := int(clampf(lp * env * gain, -0.95, 0.95) * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_mechanical_click(body_freq: float, duration: float, gain: float) -> AudioStreamWAV:
	# Dry tactical steel relay / bolt-switch click (zero treble ring!)
	var rate := 22050
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(body_freq * 13.0)
	var lp := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		lp = lp * 0.55 + rng.randf_range(-1.0, 1.0) * 0.45
		var tick := lp * exp(-t * 130.0) * 0.55
		var body := sin(TAU * body_freq * t) * exp(-t * 75.0) * 0.45
		var iv := int(clampf((tick + body) * gain, -0.95, 0.95) * 32767.0)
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
		var env := exp(-t * 9.5 / maxf(duration, 0.1))
		lp = lp * 0.78 + rng.randf_range(-1.0, 1.0) * 0.22
		var thump := sin(TAU * (98.0 - 58.0 * (t / duration)) * t) * 0.65
		var iv := int(clampf((lp * 0.68 + thump) * env * gain, -0.95, 0.95) * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_heavy_crate_slam() -> AudioStreamWAV:
	# 15-lb steel-foil ordnance pouch slamming onto wet steel field deck
	var rate := 22050
	var duration := 0.36
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1109
	var lp := 0.0
	var lp2 := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		var sub_f := 72.0 * exp(-t * 10.0) + 27.0
		var sub := sin(TAU * sub_f * t) * exp(-t * 8.5) * 0.78
		# Dull steel table resonance (low clang + secondary rattle at t=0.055s)
		var clang := (sin(TAU * 168.0 * t) * 0.22 + sin(TAU * 241.0 * t) * 0.12) * exp(-t * 24.0)
		var w := rng.randf_range(-1.0, 1.0)
		lp = lp * 0.74 + w * 0.26
		lp2 = lp2 * 0.90 + lp * 0.10
		var mud_thud := lp2 * exp(-t * 16.0) * 0.55
		var rattle := 0.0
		if t > 0.055:
			var rt := t - 0.055
			rattle = (lp * 0.20 + sin(TAU * 192.0 * rt) * 0.14) * exp(-rt * 42.0)
		var v := clampf(tanh((sub + clang + mud_thud + rattle) * 1.15) * 0.68, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_serrated_foil_rip() -> AudioStreamWAV:
	# Coarse heavy aluminum-canvas tear + dull mechanical ratchet teeth (mid-low grit!)
	var rate := 22050
	var duration := 0.072
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2029
	var lp := 0.0
	var prev := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		var env := sin(PI * clampf(t / duration, 0.0, 1.0)) * exp(-t * 10.0)
		var w := rng.randf_range(-1.0, 1.0)
		# Band-pass grit (rejects piercing high-end whistle, keeps husky canvas/metal rip!)
		lp = lp * 0.62 + w * 0.38
		var bp := lp - prev * 0.52
		prev = lp
		var tooth := sin(TAU * 340.0 * t) * exp(-t * 55.0) * 0.24
		var v := clampf((bp * 0.78 + tooth) * env * 0.52, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_pack_rip_burst() -> AudioStreamWAV:
	# Heavy steel latch breaking + pressurized canister steam hiss + deep dark D1/D2 sub-horn
	var rate := 22050
	var duration := 0.74
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3313
	var lp := 0.0
	var lp_steam := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		var w := rng.randf_range(-1.0, 1.0)
		lp = lp * 0.68 + w * 0.32
		lp_steam = lp_steam * 0.84 + w * 0.16
		# Hard metallic clasp shear at t=0
		var shear := (lp * 0.55 + sin(TAU * 220.0 * t) * 0.28) * exp(-t * 28.0)
		# Pressurized steam venting out of torn waterproof pouch
		var steam := lp_steam * minf(1.0, t * 25.0) * exp(-t * 4.2) * 0.42
		# Deep ominous sub drop + low D-minor brass Fifth
		var sub := sin(TAU * (68.0 * exp(-t * 5.0) + 36.71) * t) * exp(-t * 4.5) * 0.58
		var horn_env := minf(1.0, t * 10.0) * exp(-t * 3.0)
		var horn := tanh((sin(TAU * 73.42 * t) + 0.6 * sin(TAU * 110.0 * t) + 0.3 * sin(TAU * 146.83 * t)) * 1.4) * horn_env * 0.28
		var v := clampf((shear + steam + sub + horn) * 0.66, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_dossier_slap() -> AudioStreamWAV:
	# Thick waxed cardstock dossier slapping flat onto wet steel map table
	var rate := 22050
	var duration := 0.13
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4419
	var lp := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		var u := t / duration
		lp = lp * 0.72 + rng.randf_range(-1.0, 1.0) * 0.28
		var glide := lp * sin(PI * u) * 0.20
		var slap := 0.0
		if u > 0.58:
			var st := t - duration * 0.58
			slap = (sin(TAU * 138.0 * st) * 0.46 + lp * 0.38) * exp(-st * 48.0)
		var v := clampf((glide + slap) * 0.68, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_geiger_scan(clicks: int, duration: float, gain: float) -> AudioStreamWAV:
	# Short dry analog recon-scanner / Geiger pulse
	var rate := 22050
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5051
	var lp := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		lp = lp * 0.58 + rng.randf_range(-1.0, 1.0) * 0.42
		var pulse := 0.0
		for k in range(clicks):
			var ct := t - float(k) * 0.045
			if ct >= 0.0:
				pulse += (lp * 0.55 + sin(TAU * 245.0 * ct) * 0.35) * exp(-ct * 95.0)
		var iv := int(clampf(pulse * gain, -0.95, 0.95) * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_radar_drone(freqs: Array, duration: float, gain: float) -> AudioStreamWAV:
	# Menacing low analog field-radar lock hum + subtle Geiger crackle
	var rate := 22050
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5903
	var lp := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		var u := t / duration
		var env := sin(PI * u) * (0.72 + 0.28 * sin(TAU * 14.0 * t))
		var sum := 0.0
		for f in freqs:
			sum += sin(TAU * float(f) * t) + 0.30 * sin(TAU * float(f) * 2.0 * t)
		lp = lp * 0.72 + rng.randf_range(-1.0, 1.0) * 0.28
		var static_grit := lp * 0.14 * env
		var drone := tanh((sum / float(maxi(1, freqs.size()))) * 1.4) * env
		var v := clampf((drone * 0.78 + static_grit) * gain, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_dossier_flip() -> AudioStreamWAV:
	# Pure dry mechanical dossier flip + muted gunmetal stamp thud (ZERO bright sine ping!)
	var rate := 22050
	var duration := 0.11
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 6101
	var lp := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		lp = lp * 0.64 + rng.randf_range(-1.0, 1.0) * 0.36
		var flick := lp * exp(-t * 58.0) * 0.55
		var thud := sin(TAU * (165.0 * exp(-t * 14.0) + 78.0) * t) * exp(-t * 36.0) * 0.52
		var v := clampf((flick + thud) * 0.55, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_radio_squelch(f0: float, f1: float, duration: float, gain: float) -> AudioStreamWAV:
	var rate := 22050
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 6421
	var lp := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		var u := t / duration
		lp = lp * 0.70 + rng.randf_range(-1.0, 1.0) * 0.30
		var f := lerpf(f0, f1, u)
		var env := minf(1.0, u * 18.0) * exp(-t * 12.0)
		var v := clampf((sin(TAU * f * t) * 0.52 + lp * 0.36) * env * gain, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_radio_confirm() -> AudioStreamWAV:
	# Heavy dossier slap + muted descending tactical field-radio confirm chirp
	var rate := 22050
	var duration := 0.19
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 6883
	var lp := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		lp = lp * 0.66 + rng.randf_range(-1.0, 1.0) * 0.34
		var slap := (lp * 0.45 + sin(TAU * 145.0 * t) * 0.42) * exp(-t * 42.0)
		var chirp := 0.0
		if t > 0.025:
			var ct := t - 0.025
			var f := lerpf(295.0, 220.0, minf(1.0, ct * 9.0))
			chirp = (sin(TAU * f * ct) * 0.36 + lp * 0.14) * exp(-ct * 18.0)
		var v := clampf((slap + chirp) * 0.56, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_low_brass_hit(freqs: Array, duration: float, gain: float) -> AudioStreamWAV:
	var rate := 22050
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var lp := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		var env := minf(1.0, t * 28.0) * exp(-t * 6.5 / maxf(duration, 0.15))
		var sum := 0.0
		for f in freqs:
			sum += sin(TAU * float(f) * t) + 0.35 * sin(TAU * float(f) * 2.0 * t)
		var raw := tanh((sum / float(maxi(1, freqs.size()))) * 1.55)
		lp = lp * 0.72 + raw * 0.28
		var iv := int(clampf(lp * env * gain, -0.95, 0.95) * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_rare_horn_lock() -> AudioStreamWAV:
	# Heavy breech-lock bolt clack + dark muted D-minor low-brass fifth (warm, heavy, ZERO sparkle!)
	var rate := 22050
	var duration := 0.76
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7103
	var freqs := [73.42, 110.0, 146.83, 174.61] # D2, A2, D3, F3 (dark D-minor)
	var lp_n := 0.0
	var lp_b := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		lp_n = lp_n * 0.65 + rng.randf_range(-1.0, 1.0) * 0.35
		# Heavy metallic bolt-action clack
		var bolt := (lp_n * 0.42 + sin(TAU * 195.0 * t) * 0.35) * exp(-t * 48.0)
		# Sub weight
		var sub := sin(TAU * (82.0 * exp(-t * 9.0) + 55.0) * t) * exp(-t * 7.5) * 0.44
		# Dark muted brass swell (low-passed warm grit)
		var env := minf(1.0, t * 18.0) * exp(-t * 3.4)
		var sum := 0.0
		for f in freqs:
			sum += sin(TAU * float(f) * t) + 0.38 * sin(TAU * float(f) * 2.0 * t) * exp(-t * 2.8)
		var br := tanh((sum / float(freqs.size())) * 1.75)
		lp_b = lp_b * 0.78 + br * 0.22
		var v := clampf((bolt + sub + lp_b * env * 0.52) * 0.68, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_grimdark_warhorn_thunder() -> AudioStreamWAV:
	# GRIMDARK MONSOON WARHORN + DISTANT JUNGLE THUNDERCLAP + HEAVY BULKHEAD SLAM!
	# Zero high fairy bells, zero major-key plings — pure dark military dread & awe.
	var rate := 22050
	var duration := 1.45
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 8089
	# Dark D-Phrygian / minor industrial warhorn stack: D1, D2, A2, Eb3/F3 subtle dissonance
	var horn_f := [36.71, 73.42, 110.0, 146.83, 174.61, 220.0]
	var lp_th1 := 0.0
	var lp_th2 := 0.0
	var lp_br := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		# 1. Massive hydraulic bulkhead drop (sub-bass chest hit)
		var sub_f := 96.0 * exp(-t * 7.5) + 36.71
		var sub := sin(TAU * sub_f * t) * exp(-t * 3.8) * 0.62

		# 2. Rolling low-passed monsoon thunder crack & rumble
		var w := rng.randf_range(-1.0, 1.0)
		lp_th1 = lp_th1 * 0.86 + w * 0.14
		lp_th2 = lp_th2 * 0.94 + lp_th1 * 0.06
		var crack := lp_th1 * exp(-t * 14.0) * 0.45
		var rumble_mod := 0.68 + 0.32 * sin(TAU * 4.2 * t + 0.8)
		var thunder := lp_th2 * minf(1.0, t * 22.0) * exp(-t * 1.85) * rumble_mod * 0.85

		# 3. Dark overdriven brass foghorn / platoon warhorn (strictly low-passed warm register!)
		var h_env := minf(1.0, t * 8.5) * exp(-t * 1.75)
		var h_sum := 0.0
		for j in range(horn_f.size()):
			var f := float(horn_f[j])
			var detune := 1.0 + (0.004 if j % 2 == 0 else -0.003)
			h_sum += sin(TAU * f * detune * t) + 0.45 * sin(TAU * f * 2.0 * detune * t) * exp(-t * 1.4) + 0.18 * sin(TAU * f * 3.0 * t) * exp(-t * 2.5)
		var br_raw := tanh((h_sum / float(horn_f.size())) * 2.05)
		lp_br = lp_br * 0.80 + br_raw * 0.20

		var v := clampf(tanh((sub + crack + thunder + lp_br * h_env * 0.62) * 1.08) * 0.74, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)


func _synth_breaker_arc_crack() -> AudioStreamWAV:
	# Harsh industrial circuit-breaker slam + sputtering tungsten arc + sub punch (Foil Overload!)
	var rate := 22050
	var duration := 0.44
	var samples := int(rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7781
	var lp := 0.0
	for i in range(samples):
		var t := float(i) / float(rate)
		var u := t / duration
		var w := rng.randf_range(-1.0, 1.0)
		lp = lp * 0.58 + w * 0.42
		# Heavy breaker snap at t=0 + 60Hz/180Hz sputtering electric arc
		var slam := (sin(TAU * 155.0 * t) * 0.48 + lp * 0.55) * exp(-t * 36.0)
		var stutter := 1.0 if sin(TAU * 42.0 * t) > -0.2 else 0.15
		var arc := tanh((sin(TAU * 120.0 * t) + 0.5 * sin(TAU * 360.0 * t) + lp * 0.9) * 1.8) * stutter * sin(PI * u) * 0.34
		var drop := sin(TAU * (92.0 - 48.0 * u) * t) * exp(-t * 7.0) * 0.42
		var v := clampf((slam + arc + drop) * 0.68, -0.95, 0.95)
		var iv := int(v * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	return _wrap_wav(data, rate)
