class_name NeuralAIClient
extends RefCounted

## Desktop localhost binary TCP client for ml/inference_server.py.
## Falls back cleanly (returns {}) whenever the local inference server is not running or on WebAssembly.

const ActionEnum = preload("res://src/ai/ActionEnumerator.gd")
const ObsBuilder = preload("res://src/ai/ObservationBuilder.gd")
const SoloAI = preload("res://src/ai/DistilledNeuralAI.gd")

const DEFAULT_HOST := "127.0.0.1"
const DEFAULT_PORT := 5577

static var _peer: StreamPeerTCP = null
static var _last_value: float = 0.0
static var _last_failed_msec: int = -100000


static func get_last_value() -> float:
	return _last_value


static func is_available(host: String = DEFAULT_HOST, port: int = DEFAULT_PORT) -> bool:
	if OS.has_feature("web"):
		return false
	return _ensure_connected(host, port)


static func disconnect_client() -> void:
	if _peer != null:
		_peer.disconnect_from_host()
		_peer = null


static func choose_action(engine: MatchEngine, player_idx: int, host: String = DEFAULT_HOST, port: int = DEFAULT_PORT) -> Dictionary:
	if OS.has_feature("web"):
		return {}
	if not _ensure_connected(host, port):
		return {}

	var obs: Dictionary = ObsBuilder.build_observation(engine, player_idx, false)
	var en: Dictionary = ActionEnum.enumerate(engine, player_idx, obs["view"])
	var actions: Array[Dictionary] = en["actions"]
	if actions.is_empty():
		return {}
	if actions.size() == 1:
		return actions[0]

	var body := StreamPeerBuffer.new()
	body.put_32(ObsBuilder.PROTOCOL_VERSION)
	body.put_32(actions.size())
	body.put_data((obs["grid"] as PackedFloat32Array).to_byte_array())
	body.put_data((obs["global_vec"] as PackedFloat32Array).to_byte_array())
	body.put_data((en["feats"] as PackedFloat32Array).to_byte_array())
	body.put_data((en["coords"] as PackedInt32Array).to_byte_array())
	var smoke := SoloAI.smoke_options(engine, player_idx, obs.view, actions)
	if smoke.has(2):
		body.put_data(smoke)

	var payload: PackedByteArray = body.data_array
	var hdr := StreamPeerBuffer.new()
	hdr.put_u32(payload.size())

	if _peer.put_data(hdr.data_array) != OK or _peer.put_data(payload) != OK:
		disconnect_client()
		return {}

	var resp_hdr := _read_exact(_peer, 4, 2500)
	if resp_hdr.size() != 4:
		disconnect_client()
		return {}
	var hb := StreamPeerBuffer.new()
	hb.data_array = resp_hdr
	var rlen := int(hb.get_u32())
	if rlen != 8:
		disconnect_client()
		return {}

	var resp_body := _read_exact(_peer, 8, 2500)
	if resp_body.size() != 8:
		disconnect_client()
		return {}
	var rb := StreamPeerBuffer.new()
	rb.data_array = resp_body
	var best_idx := rb.get_32()
	var value := rb.get_float()
	if best_idx < 0 or best_idx >= actions.size() or not is_finite(value) or absf(value) > 1.0:
		disconnect_client()
		return {}
	_last_value = value
	return actions[best_idx]


static func _ensure_connected(host: String, port: int) -> bool:
	if _peer != null:
		_peer.poll()
		if _peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			return true
		disconnect_client()

	# Throttle reconnect probes to once every 4 seconds when server isn't running
	var now := Time.get_ticks_msec()
	if now - _last_failed_msec < 4000:
		return false

	var p := StreamPeerTCP.new()
	if p.connect_to_host(host, port) != OK:
		_last_failed_msec = now
		return false

	var deadline := now + 150
	while Time.get_ticks_msec() < deadline:
		p.poll()
		var st := p.get_status()
		if st == StreamPeerTCP.STATUS_CONNECTED:
			p.set_no_delay(true)
			_peer = p
			return true
		if st == StreamPeerTCP.STATUS_ERROR or st == StreamPeerTCP.STATUS_NONE:
			break
		OS.delay_msec(2)

	p.disconnect_from_host()
	_last_failed_msec = Time.get_ticks_msec()
	return false


static func _read_exact(peer: StreamPeerTCP, n: int, timeout_ms: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(n)
	var got := 0
	var deadline := Time.get_ticks_msec() + timeout_ms
	while got < n and Time.get_ticks_msec() < deadline:
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			return PackedByteArray()
		var avail := peer.get_available_bytes()
		if avail <= 0:
			OS.delay_usec(200)
			continue
		var want := mini(avail, n - got)
		var res := peer.get_data(want)
		if res[0] != OK:
			return PackedByteArray()
		var chunk: PackedByteArray = res[1]
		for i in range(chunk.size()):
			out[got + i] = chunk[i]
		got += chunk.size()
	return out if got == n else PackedByteArray()
