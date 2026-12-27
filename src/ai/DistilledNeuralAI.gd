class_name DistilledNeuralAI
extends RefCounted

## Zero-dependency pure-GDScript Neural AI runtime for Desktop & WebAssembly.
## Loads compact weights exported by ml/student_weights.py and runs JadeMonsoonStudent.
##
## Binary .jmnet format (little-endian):
##   Magic: "JMNT" (4 bytes)
##   Header: [i32 observation version][i32 grid_c=42][i32 global_dim=64][i32 action_dim=68][i32 hidden_dim][i32 quant_mode (0=f32, 1=i16_scaled)]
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
static var _hidden_dim: int
static var _weights_path := ""

static var _state_1: Dense
static var _state_2: Dense
static var _action: Dense
static var _context: Dense
static var _head: Dense
static var _head_out: PackedVector4Array
static var _head_bias: float
static var _value: Dense
static var _value_out: PackedVector4Array
static var _value_bias: float


# Projection stores four columns. Multiplying a row vector on its left
# evaluates four dot products in native engine code on desktop and WASM.
class Dense:
	var blocks: Array[Projection] = []
	var bias: PackedVector4Array
	var stride: int

	func _init(weights: PackedFloat32Array, biases: PackedFloat32Array) -> void:
		var width := weights.size() / biases.size()
		stride = (width + 3) / 4
		bias = pack(biases)
		for row in range(0, biases.size(), 4):
			for col in range(0, width, 4):
				var block := Projection(Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO)
				for r in range(mini(4, biases.size() - row)):
					block[r] = _chunk(weights, (row + r) * width + col, width - col)
				blocks.append(block)

	static func _chunk(values: PackedFloat32Array, offset: int, remaining: int) -> Vector4:
		return Vector4(values[offset],
			values[offset + 1] if remaining >= 2 else 0.0,
			values[offset + 2] if remaining >= 3 else 0.0,
			values[offset + 3] if remaining >= 4 else 0.0)

	static func pack(values: PackedFloat32Array) -> PackedVector4Array:
		var result := PackedVector4Array()
		for i in range(0, values.size(), 4):
			result.append(_chunk(values, i, values.size() - i))
		return result

	func apply(x: PackedVector4Array, relu := true, sparse := false) -> PackedVector4Array:
		var out := PackedVector4Array()
		out.resize(bias.size())
		# Action features (especially initiative bids) have many empty blocks.
		# Other layers are dense enough that scanning them twice costs more.
		var active := PackedInt32Array()
		if sparse:
			for i in range(stride):
				if x[i] != Vector4.ZERO:
					active.append(i)
		var k := 0
		for o in range(bias.size()):
			var acc := bias[o]
			if sparse:
				for i in active:
					acc += x[i] * blocks[k + i]
			else:
				for i in range(stride):
					acc += x[i] * blocks[k + i]
			k += stride
			out[o] = acc.max(Vector4.ZERO) if relu else acc
		return out


static func _readout(x: PackedVector4Array, weights: PackedVector4Array, bias: float) -> float:
	for i in range(x.size()):
		bias += x[i].dot(weights[i])
	return bias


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
	if ver != ObsBuilder.PROTOCOL_VERSION or gc != ObsBuilder.GRID_C or gdim != ObsBuilder.GLOBAL_DIM or adim != ActionEnum.ACTION_DIM \
			or hdim < 2 or hdim > sqrt(f.get_length()) or qmode not in [0, 1]:
		f.close()
		push_error("DistilledNeuralAI: schema mismatch in " + path)
		return false

	var half_width := hdim / 2
	# Validate every tensor before accepting the model. An incomplete download
	# must fall back to SkirmishAI without indexing partial weight arrays.
	var sizes := [
		hdim * (gdim + gc * 2), hdim, hdim * hdim, hdim,
		hdim * (adim + gc * 2), hdim, hdim * hdim * 2, hdim,
		half_width * hdim, half_width, half_width, 1,
		half_width * hdim, half_width, half_width, 1,
	]
	var tensors: Array[PackedFloat32Array] = []
	for expected in sizes:
		var values := _read_tensor(f, qmode, expected)
		if values.size() != expected:
			return false
		tensors.append(values)
	if f.get_position() != f.get_length():
		return false
	_hidden_dim = hdim
	_state_1 = Dense.new(tensors[0], tensors[1])
	_state_2 = Dense.new(tensors[2], tensors[3])
	_action = Dense.new(tensors[4], tensors[5])
	_context = Dense.new(tensors[6], tensors[7])
	_head = Dense.new(tensors[8], tensors[9])
	_head_out = Dense.pack(tensors[10])
	_head_bias = tensors[11][0]
	_value = Dense.new(tensors[12], tensors[13])
	_value_out = Dense.pack(tensors[14])
	_value_bias = tensors[15][0]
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
	var hidden := _hidden_dim

	# 1. Masked mean + max pool over valid in-bounds hexes (channel 0 > 0.5)
	var valid_cells: PackedInt32Array = PackedInt32Array()
	for cell in range(plane):
		if grid[cell] > 0.5:
			valid_cells.append(cell)
	var n_valid: int = maxi(1, valid_cells.size())
	var inv_valid: float = 1.0 / float(n_valid)

	var state_in := PackedFloat32Array()
	state_in.resize(gdim + gc * 2)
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

	# State encoding and value estimate.
	var s := _state_2.apply(_state_1.apply(Dense.pack(state_in)))
	var v_obs := tanh(_readout(_value.apply(s), _value_out, _value_bias))

	# Pool the candidate encodings across all legal actions.
	var h_all: Array[PackedVector4Array] = []
	var h_sum := PackedVector4Array()
	h_sum.resize(s.size())
	var h_max := h_sum.duplicate()
	var act_in := PackedFloat32Array()
	act_in.resize(adim + gc * 2)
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

		var h := _action.apply(Dense.pack(act_in), false, true)
		for i in range(s.size()):
			var v := (h[i] + s[i]).max(Vector4.ZERO)
			h[i] = v
			h_sum[i] += v
			h_max[i] = h_max[i].max(v)
		h_all.append(h)

	# Concatenate the mean and max over the unpadded hidden width.
	var context_in := PackedFloat32Array()
	context_in.resize(hidden * 2)
	var inv_a := 1.0 / float(maxi(1, n_actions))
	for i in range(hidden):
		context_in[i] = h_sum[i / 4][i % 4] * inv_a
		context_in[hidden + i] = h_max[i / 4][i % 4]
	var ctx := _context.apply(Dense.pack(context_in), false)

	var logits := PackedFloat32Array()
	logits.resize(n_actions)
	var best_idx := 0
	var best_logit := -INF
	var combined := PackedVector4Array()
	combined.resize(s.size())
	for a in range(n_actions):
		var h := h_all[a]
		for i in range(s.size()):
			combined[i] = (h[i] + ctx[i]).max(Vector4.ZERO)
		var score := _readout(_head.apply(combined), _head_out, _head_bias)
		logits[a] = score
		if score > best_logit:
			best_logit = score
			best_idx = a

	return {"best_idx": best_idx, "logits": logits, "v_obs": v_obs}
