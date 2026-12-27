class_name DistilledNeuralAI
extends RefCounted

## Zero-dependency pure-GDScript Neural AI runtime for Desktop & WebAssembly.
## Loads compact quantized (int16-per-tensor or float32) weights exported by ml/distill_student.py
## (.jmnet binary format, ~210 KB for ~105K params) and evaluates JadeMonsoonStudent in ~5-15ms/turn!
##
## Binary .jmnet format (little-endian):
##   Magic: "JMNT" (4 bytes)
##   Header: [i32 version=1][i32 grid_c=42][i32 global_dim=64][i32 action_dim=68][i32 hidden_dim=128][i32 quant_mode (0=f32, 1=i16_scaled)]
##   16 tensors in exact order:
##     state_fc1.weight, state_fc1.bias, state_fc2.weight, state_fc2.bias,
##     act_fc1.weight,   act_fc1.bias,   ctx_fc.weight,    ctx_fc.bias,
##     head_fc1.weight,  head_fc1.bias,  head_fc2.weight,  head_fc2.bias,
##     val_fc1.weight,   val_fc1.bias,   val_fc2.weight,   val_fc2.bias
##   Each tensor: [i32 n_elems][f32 scale (1.0 if f32)][raw payload: n_elems * 4 bytes (f32) or n_elems * 2 bytes (i16)]

const ActionEnum = preload("res://src/ai/ActionEnumerator.gd")
const ObsBuilder = preload("res://src/ai/ObservationBuilder.gd")

const DEFAULT_WEIGHTS_PATH := "res://data/neural_student.jmnet"
const MAGIC := "JMNT"

static var _loaded: bool = false
static var _load_attempted: bool = false
static var _H: int = 128
static var _H2: int = 64
static var _state_in_dim: int = 148
static var _act_in_dim: int = 152
static var _weights_path := ""

# Weight matrices stored row-major [out_dim * in_dim]
static var _state_w1: PackedFloat32Array
static var _state_b1: PackedFloat32Array
static var _state_w2: PackedFloat32Array
static var _state_b2: PackedFloat32Array
static var _act_w1: PackedFloat32Array
static var _act_b1: PackedFloat32Array
static var _ctx_w: PackedFloat32Array
static var _ctx_b: PackedFloat32Array
static var _head_w1: PackedFloat32Array
static var _head_b1: PackedFloat32Array
static var _head_w2: PackedFloat32Array
static var _head_b2: PackedFloat32Array
static var _val_w1: PackedFloat32Array
static var _val_b1: PackedFloat32Array
static var _val_w2: PackedFloat32Array
static var _val_b2: PackedFloat32Array


static func is_available(path: String = DEFAULT_WEIGHTS_PATH) -> bool:
	if _load_attempted and _weights_path == path:
		return _loaded
	return load_weights(path)


static func reset_cache() -> void:
	_loaded = false
	_load_attempted = false


static func load_weights(path: String = DEFAULT_WEIGHTS_PATH) -> bool:
	_loaded = false
	_load_attempted = true
	_weights_path = path
	if not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var magic_bytes := f.get_buffer(4)
	if f.get_length() < 28 or magic_bytes.get_string_from_ascii() != MAGIC:
		f.close()
		push_error("DistilledNeuralAI: invalid magic in " + path)
		return false

	var ver := f.get_32()
	var gc := f.get_32()
	var gdim := f.get_32()
	var adim := f.get_32()
	var hdim := f.get_32()
	var qmode := f.get_32()
	if ver != 1 or gc != ObsBuilder.GRID_C or gdim != ObsBuilder.GLOBAL_DIM or adim != ActionEnum.ACTION_DIM \
			or hdim < 2 or hdim > f.get_length() or qmode not in [0, 1]:
		f.close()
		push_error("DistilledNeuralAI: schema mismatch in " + path)
		return false

	_H = hdim
	_H2 = hdim / 2
	_state_in_dim = gdim + gc * 2
	_act_in_dim = adim + gc * 2

	# Validate every tensor before accepting the model. An incomplete download
	# must fall back to SkirmishAI without indexing partial weight arrays.
	var sizes := [
		_H * _state_in_dim, _H, _H * _H, _H,
		_H * _act_in_dim, _H, _H * _H * 2, _H,
		_H2 * _H, _H2, _H2, 1, _H2 * _H, _H2, _H2, 1,
	]
	var tensors: Array[PackedFloat32Array] = []
	for expected in sizes:
		var values := _read_tensor(f, qmode, expected)
		if values.size() != expected:
			return false
		tensors.append(values)
	if f.get_position() != f.get_length():
		return false
	_state_w1 = tensors[0]
	_state_b1 = tensors[1]
	_state_w2 = tensors[2]
	_state_b2 = tensors[3]
	_act_w1 = tensors[4]
	_act_b1 = tensors[5]
	_ctx_w = tensors[6]
	_ctx_b = tensors[7]
	_head_w1 = tensors[8]
	_head_b1 = tensors[9]
	_head_w2 = tensors[10]
	_head_b2 = tensors[11]
	_val_w1 = tensors[12]
	_val_b1 = tensors[13]
	_val_w2 = tensors[14]
	_val_b2 = tensors[15]
	_loaded = true
	return true


static func _read_tensor(f: FileAccess, qmode: int, expected: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if f.get_length() - f.get_position() < 8:
		return out
	var n := f.get_32()
	var scale := f.get_float()
	var byte_count := n * (4 if qmode == 0 else 2)
	if n != expected or f.get_length() - f.get_position() < byte_count or not is_finite(scale) or scale <= 0:
		return out
	if qmode == 0:
		out = f.get_buffer(byte_count).to_float32_array()
		for value in out:
			if not is_finite(value):
				return PackedFloat32Array()
		return out
	out.resize(n)
	# qmode == 1: signed int16 little-endian scaled by `scale`
	var raw16 := f.get_buffer(byte_count)
	for i in range(n):
		out[i] = float(raw16.decode_s16(i * 2)) * scale
		if not is_finite(out[i]):
			return PackedFloat32Array()
	return out


static func choose_action(engine: MatchEngine, player_idx: int, weights_path: String = DEFAULT_WEIGHTS_PATH) -> Dictionary:
	if not is_available(weights_path):
		return {}
	var obs: Dictionary = ObsBuilder.build_observation(engine, player_idx, false)
	var en: Dictionary = ActionEnum.enumerate(engine, player_idx, obs["view"])
	var actions: Array[Dictionary] = en["actions"]
	if actions.is_empty():
		return {}
	if actions.size() == 1:
		return actions[0]

	var res := score_arrays(obs["grid"], obs["global_vec"], en["feats"], en["coords"], actions.size())
	var best_idx: int = int(res["best_idx"])
	if best_idx < 0 or best_idx >= actions.size():
		return {}
	return actions[best_idx]


static func score_arrays(
	grid: PackedFloat32Array,
	global_vec: PackedFloat32Array,
	action_feats: PackedFloat32Array,
	action_coords: PackedInt32Array,
	n_actions: int
) -> Dictionary:
	var gc: int = ObsBuilder.GRID_C
	var gh: int = ObsBuilder.GRID_H
	var gw: int = ObsBuilder.GRID_W
	var plane: int = gh * gw
	var gdim: int = ObsBuilder.GLOBAL_DIM
	var adim: int = ActionEnum.ACTION_DIM
	var H: int = _H
	var H2: int = _H2

	# 1. Masked mean + max pool over valid in-bounds hexes (channel 0 > 0.5)
	var valid_cells: PackedInt32Array = PackedInt32Array()
	for cell in range(plane):
		if grid[cell] > 0.5:
			valid_cells.append(cell)
	var n_valid: int = maxi(1, valid_cells.size())
	var inv_valid: float = 1.0 / float(n_valid)

	var state_in := PackedFloat32Array()
	state_in.resize(_state_in_dim)
	for i in range(gdim):
		state_in[i] = global_vec[i]

	for c in range(gc):
		var base: int = c * plane
		var s_sum: float = 0.0
		var s_max: float = -10000.0
		for vi in range(valid_cells.size()):
			var v: float = grid[base + valid_cells[vi]]
			s_sum += v
			if v > s_max:
				s_max = v
		state_in[gdim + c] = s_sum * inv_valid
		state_in[gdim + gc + c] = s_max

	# 2. State MLP: state_in[148] -> s1[H] -> s[H]
	var s1 := _linear(state_in, _state_w1, _state_b1, _state_in_dim, H)
	var s := _linear(s1, _state_w2, _state_b2, H, H)

	# 3. Value head: s[H] -> v1[H2] -> tanh(v)
	var v1 := _linear(s, _val_w1, _val_b1, H, H2)
	var v_raw: float = _val_b2[0]
	for j in range(H2):
		v_raw += _val_w2[j] * v1[j]
	var v_obs: float = tanh(v_raw)

	# 4. Per-candidate action encoding + O(A) DeepSets mean/max pooling
	var h_all := PackedFloat32Array()
	h_all.resize(n_actions * H)
	var h_mean := PackedFloat32Array()
	h_mean.resize(H)
	h_mean.fill(0.0)
	var h_max := PackedFloat32Array()
	h_max.resize(H)
	h_max.fill(-10000.0)

	var act_in := PackedFloat32Array()
	act_in.resize(_act_in_dim)
	var act_in_dim: int = _act_in_dim
	var act_w1 := _act_w1
	var act_b1 := _act_b1

	for a in range(n_actions):
		var aoff: int = a * adim
		for k in range(adim):
			act_in[k] = action_feats[aoff + k]

		var coff: int = a * 4
		var sx: int = action_coords[coff]
		var sy: int = action_coords[coff + 1]
		if sx >= 0 and sy >= 0 and sx < gw and sy < gh:
			var scell: int = sy * gw + sx
			for c in range(gc):
				act_in[adim + c] = grid[c * plane + scell]
		else:
			for c in range(gc):
				act_in[adim + c] = 0.0

		var tx: int = action_coords[coff + 2]
		var ty: int = action_coords[coff + 3]
		if tx >= 0 and ty >= 0 and tx < gw and ty < gh:
			var tcell: int = ty * gw + tx
			for c in range(gc):
				act_in[adim + gc + c] = grid[c * plane + tcell]
		else:
			for c in range(gc):
				act_in[adim + gc + c] = 0.0

		var nz_k := PackedInt32Array()
		var nz_v := PackedFloat32Array()
		for k in range(act_in_dim):
			var xv: float = act_in[k]
			if xv != 0.0:
				nz_k.append(k)
				nz_v.append(xv)
		var nz_len: int = nz_k.size()

		var hoff: int = a * H
		for o in range(H):
			var woff: int = o * act_in_dim
			var acc: float = act_b1[o] + s[o]
			for ni in range(nz_len):
				acc += act_w1[woff + nz_k[ni]] * nz_v[ni]
			if acc < 0.0:
				acc = 0.0
			h_all[hoff + o] = acc
			h_mean[o] += acc
			if acc > h_max[o]:
				h_max[o] = acc

	var inv_a: float = 1.0 / float(maxi(1, n_actions))
	var ctx_in := PackedFloat32Array()
	ctx_in.resize(H * 2)
	for o in range(H):
		ctx_in[o] = h_mean[o] * inv_a
		ctx_in[H + o] = h_max[o]

	# 5. DeepSets context projection (computed ONCE per decision!)
	var ctx := _linear(ctx_in, _ctx_w, _ctx_b, H * 2, H, false)

	# 6. Final per-candidate scoring head
	var logits := PackedFloat32Array()
	logits.resize(n_actions)
	var best_idx: int = 0
	var best_logit: float = -1e30
	var hw1 := _head_w1
	var hb1 := _head_b1
	var hw2 := _head_w2
	var hb2_0: float = _head_b2[0]
	var h2_vec := PackedFloat32Array()
	h2_vec.resize(H)

	for a in range(n_actions):
		var hoff: int = a * H
		for o in range(H):
			var v2: float = h_all[hoff + o] + ctx[o]
			h2_vec[o] = v2 if v2 > 0.0 else 0.0

		var score: float = hb2_0
		for j in range(H2):
			var woff2: int = j * H
			var acc2: float = hb1[j]
			for o in range(H):
				var hv: float = h2_vec[o]
				if hv != 0.0:
					acc2 += hw1[woff2 + o] * hv
			if acc2 > 0.0:
				score += hw2[j] * acc2

		logits[a] = score
		if score > best_logit:
			best_logit = score
			best_idx = a

	return {"best_idx": best_idx, "logits": logits, "v_obs": v_obs}


static func _linear(x: PackedFloat32Array, w: PackedFloat32Array, b: PackedFloat32Array, in_dim: int, out_dim: int, relu := true) -> PackedFloat32Array:
	var y := PackedFloat32Array()
	y.resize(out_dim)
	for o in range(out_dim):
		var woff: int = o * in_dim
		var acc: float = b[o]
		for k in range(in_dim):
			var xv: float = x[k]
			if xv != 0.0:
				acc += w[woff + k] * xv
		y[o] = maxf(acc, 0.0) if relu else acc
	return y
