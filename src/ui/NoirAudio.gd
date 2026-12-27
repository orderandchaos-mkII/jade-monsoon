extends Node

## Grimdark Jungle-Platoon Cinematic Audio Engine (8-Voice Polyphonic + Monsoon Ambience).
## Streams mastered 44.1kHz cinematic field recordings & foley from res://assets/audio/sfx/
## (with 4-way round-robin foil tear grains and safe procedural fallback if an asset is absent).

var muted: bool = false
var _ambience_player: AudioStreamPlayer = null
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0
var _sfx_cache: Dictionary = {}
var _slice_grains: Array[AudioStream] = []
var _slice_cursor: int = 0
var _headless: bool = false

const POOL_SIZE := 8
const SFX_DIR := "res://assets/audio/sfx/"

const SFX_IDS := [
	"click",
	"deploy",
	"move",
	"combat",
	"error",
	"alert",
	"pack_thud",
	"pack_rip_burst",
	"card_deal",
	"hover_uncommon",
	"hover_rare",
	"hover_epic",
	"flip_common",
	"flip_uncommon",
	"flip_rare",
	"flip_epic",
	"foil_crack",
	"scrap_tick",
]

# Per-cue trim calibration in dB so ambience, hovers, flips, and hero warhorns sit in a tight theater mix
const CUE_GAIN_DB := {
	"click": -3.5,
	"scrap_tick": -2.0,
	"card_deal": -1.0,
	"hover_uncommon": -2.0,
	"hover_rare": -1.5,
	"hover_epic": -0.5,
	"flip_common": -0.5,
	"flip_uncommon": 0.0,
	"flip_rare": 1.0,
	"flip_epic": 2.2,
	"foil_crack": 1.2,
	"pack_thud": 1.5,
	"pack_slice_tick": -1.0,
	"pack_rip_burst": 1.5,
	"deploy": 0.5,
	"move": -1.5,
	"combat": 1.0,
	"alert": -0.5,
	"error": -1.0,
}


func _ready() -> void:
	_headless = DisplayServer.get_name() == "headless"
	if _headless:
		return

	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.volume_db = -10.5
	add_child(_ambience_player)

	for _i in range(POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.volume_db = -4.5
		add_child(p)
		_sfx_pool.append(p)

	_load_sfx_bank()
	_start_monsoon_ambience()


func stop_playback() -> void:
	# Paused streams report playing=false but still own a mixer playback.
	var players := _sfx_pool.duplicate()
	if _ambience_player != null:
		players.append(_ambience_player)
	var pending: Array[WeakRef] = []
	for player in players:
		if player.has_stream_playback():
			pending.append(weakref(player.get_stream_playback()))
		player.stop()
	# Mixer time is independent of the game clock in fixed-FPS captures.
	var timeout := Time.get_ticks_msec() + 1000
	while pending.any(func(ref): return ref.get_ref() != null) and Time.get_ticks_msec() < timeout:
		await get_tree().process_frame


func toggle_mute() -> bool:
	muted = not muted
	if _ambience_player != null:
		_ambience_player.stream_paused = muted
	return muted


func play_sfx(name_id: String, pitch_scale: float = 1.0, vol_offset_db: float = 0.0) -> void:
	if _headless or muted or _sfx_pool.is_empty():
		return

	var stream: AudioStream = null
	if name_id == "pack_slice_tick" and not _slice_grains.is_empty():
		stream = _slice_grains[_slice_cursor % _slice_grains.size()]
		_slice_cursor += 1
	elif _sfx_cache.has(name_id):
		stream = _sfx_cache[name_id]

	if stream == null:
		return

	var chosen: AudioStreamPlayer = null
	for p in _sfx_pool:
		if not p.playing:
			chosen = p
			break
	if chosen == null:
		chosen = _sfx_pool[_sfx_cursor % _sfx_pool.size()]
		_sfx_cursor += 1

	chosen.stream = stream
	chosen.pitch_scale = clampf(pitch_scale, 0.72, 1.45)
	var cue_db: float = float(CUE_GAIN_DB.get(name_id, 0.0))
	chosen.volume_db = -4.5 + cue_db + vol_offset_db
	chosen.play()


func _load_sfx_bank() -> void:
	for sid_raw in SFX_IDS:
		var sid: String = str(sid_raw)
		var path: String = SFX_DIR + sid + ".wav"
		if ResourceLoader.exists(path):
			var st: AudioStream = load(path)
			if st != null:
				_sfx_cache[sid] = st
				continue
		_sfx_cache[sid] = _synth_fallback_click()

	_slice_grains.clear()
	for gi in range(4):
		var gpath := SFX_DIR + "pack_slice_tick_%d.wav" % gi
		if ResourceLoader.exists(gpath):
			var gst: AudioStream = load(gpath)
			if gst != null:
				_slice_grains.append(gst)
	if not _slice_grains.is_empty():
		_sfx_cache["pack_slice_tick"] = _slice_grains[0]
	else:
		_sfx_cache["pack_slice_tick"] = _synth_fallback_click()

	if _sfx_cache.has("pack_rip_burst"):
		_sfx_cache["pack"] = _sfx_cache["pack_rip_burst"]


func _start_monsoon_ambience() -> void:
	var amb_path := SFX_DIR + "ambience_monsoon.wav"
	if ResourceLoader.exists(amb_path):
		var st: AudioStream = load(amb_path)
		if st is AudioStreamWAV:
			var wav := st as AudioStreamWAV
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			var ch := 2 if wav.stereo else 1
			var bps := 2 if wav.format == AudioStreamWAV.FORMAT_16_BITS else 1
			if wav.loop_end <= 0 and wav.format != AudioStreamWAV.FORMAT_QOA and wav.data.size() > 0:
				wav.loop_end = wav.data.size() / (ch * bps)
		if st != null:
			_ambience_player.stream = st
			_ambience_player.play()
			return
	_ambience_player.stream = _synth_fallback_rain()
	_ambience_player.play()


func _synth_fallback_click() -> AudioStreamWAV:
	var rate := 22050
	var samples := int(rate * 0.04)
	var data := PackedByteArray()
	data.resize(samples * 2)
	for i in range(samples):
		var t := float(i) / float(rate)
		var v := sin(TAU * 190.0 * t) * exp(-t * 85.0) * 0.35
		var iv := int(clampf(v, -0.95, 0.95) * 32767.0)
		data[i * 2] = iv & 0xFF
		data[i * 2 + 1] = (iv >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav


func _synth_fallback_rain() -> AudioStreamWAV:
	var rate := 22050
	var samples := rate * 4
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9090
	var lp := 0.0
	for i in range(samples):
		lp = lp * 0.88 + rng.randf_range(-1.0, 1.0) * 0.12
		var iv := int(clampf(lp * 0.22, -0.95, 0.95) * 32767.0)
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
	return wav
