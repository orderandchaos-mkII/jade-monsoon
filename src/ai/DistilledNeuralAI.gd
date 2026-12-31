class_name DistilledNeuralAI
extends RefCounted

## Zero-dependency pure-GDScript Neural AI runtime for Desktop & WebAssembly.
## Loads compact weights exported by ml/student_weights.py and runs JadeMonsoonStudent.
##
## Binary .jmnet format (little-endian):
##   Magic: "JMNT" (4 bytes)
##   Header: [i32 observation version][i32 grid_c=42][i32 global_dim=64][i32 action_dim=68][i32 hidden_dim][i32 flags (bit 0=int16, bit 1=ranges, bit 2=responses)]
##   16 tensors in exact order:
##     state_fc1.weight, state_fc1.bias, state_fc2.weight, state_fc2.bias,
##     act_fc1.weight,   act_fc1.bias,   ctx_fc.weight,    ctx_fc.bias,
##     head_fc1.weight,  head_fc1.bias,  head_fc2.weight,  head_fc2.bias,
##     val_fc1.weight,   val_fc1.bias,   val_fc2.weight,   val_fc2.bias
##   If bit 1 is set, one more tensor holds eight trainable range weights.
##   Bit 2 extends that tensor to 16 and adds two 14-term attack forecasts.
##   Each tensor: [i32 n_elems][f32 scale (1.0 if f32)][raw payload: n_elems * 4 bytes (f32) or n_elems * 2 bytes (i16)]

const ActionEnum = preload("res://src/ai/ActionEnumerator.gd")
const ObsBuilder = preload("res://src/ai/ObservationBuilder.gd")

const DEFAULT_WEIGHTS_PATH := "res://data/neural_student.jmnet"
const MAGIC := "JMNT"

enum Personality { STRATEGIST, WARDEN, BLITZ, RANDOM }

var personality := Personality.STRATEGIST
var _loaded: bool = false
var _load_attempted: bool = false
var _hidden_dim: int
var _range_weights := PackedFloat32Array()
var _response_weights := PackedFloat32Array()
var _weights_path: String

var _state_1: Dense
var _state_2: Dense
var _action: Dense
var _context: Dense
var _head: Dense
var _head_out: PackedVector4Array
var _head_bias: float
var _value: Dense
var _value_out: PackedVector4Array
var _value_bias: float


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
		var full := values.size() / 4
		result.resize(full)
		for i in range(full):
			var j := 4 * i
			result[i] = Vector4(values[j], values[j + 1], values[j + 2], values[j + 3])
		if values.size() % 4:
			result.append(_chunk(values, full * 4, values.size() % 4))
		return result

	func apply(x: PackedVector4Array, relu := true, sparse := false) -> PackedVector4Array:
		var out := PackedVector4Array()
		out.resize(bias.size())
		# Action features (especially initiative bids) have many empty blocks.
		# Other layers are dense enough that scanning them twice costs more.
		var active := PackedInt32Array()
		if sparse:
			for i in range(x.size()):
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


func _init(weights_path: String = DEFAULT_WEIGHTS_PATH) -> void:
	_weights_path = weights_path


func configure_personality(choice: Personality, match_seed: int) -> void:
	personality = choice
	if choice == Personality.RANDOM:
		# Resolve once, without consuming map, draw or combat randomness.
		var rng := RandomNumberGenerator.new()
		rng.seed = match_seed ^ 0x4A414445
		personality = rng.randi_range(Personality.STRATEGIST, Personality.BLITZ) as Personality


func is_available() -> bool:
	# Separate instances let the arena compare two policies without switching
	# the loaded weights on each order. The solo opponent loads only once.
	if not _load_attempted:
		_load_attempted = true
		_loaded = _load_weights(_weights_path)
	return _loaded


func _load_weights(path: String) -> bool:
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
	var flags := f.get_32()
	var qmode := flags & 1
	if ver != ObsBuilder.PROTOCOL_VERSION or gc != ObsBuilder.GRID_C or gdim != ObsBuilder.GLOBAL_DIM or adim != ActionEnum.ACTION_DIM \
			or hdim < 2 or hdim > sqrt(f.get_length()) or flags not in [0, 1, 2, 3, 6, 7]:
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
	if flags & 2:
		sizes.append(16 if flags & 4 else 8)
	if flags & 4:
		sizes.append(28)
	var tensors: Array[PackedFloat32Array] = []
	for expected in sizes:
		var values := _read_tensor(f, qmode, expected)
		if values.size() != expected:
			return false
		tensors.append(values)
	if f.get_position() != f.get_length():
		return false
	_hidden_dim = hdim
	if flags & 2:
		_range_weights = tensors[16]
	if flags & 4:
		_response_weights = tensors[17]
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


func choose_action(engine: MatchEngine, player_idx: int) -> Dictionary:
	if not is_available():
		return {}
	var view := engine.get_view_for_player(player_idx, false)
	var actions := ActionEnum.choices(engine, player_idx, view)
	if actions.is_empty():
		return {}
	if actions.size() == 1:
		return actions[0]

	var obs: Dictionary = ObsBuilder.build_observation(engine, player_idx, false, view)
	var en: Dictionary = ActionEnum.encode(player_idx, view, actions)
	var res := score_arrays(obs["grid"], obs["global_vec"], en["feats"], en["coords"], actions.size(), true)
	return _select_order(engine, player_idx, view, actions, res)


static func _is_smoke_shell(action: Dictionary) -> bool:
	return action.type == "SMOKE_HEX" and action.has("army_id")


# Shared with the training worker. Use exactly the acting player's view.
static func has_visible_shot(engine: MatchEngine, player_idx: int, view: Dictionary, army_id: String) -> bool:
	for target in engine.attack_targets(player_idx, army_id, view):
		if view.map.tiles[target].enclave.is_empty():
			return true
	return false


static func smoke_options(engine: MatchEngine, player_idx: int, view: Dictionary, actions: Array) -> PackedByteArray:
	# One status per legal order. A battery may offer many smoke destinations.
	var options := PackedByteArray()
	options.resize(actions.size())
	var by_army := {}
	for i in range(actions.size()):
		if _is_smoke_shell(actions[i]):
			var army_id: String = actions[i].army_id
			if not by_army.has(army_id):
				by_army[army_id] = 2 if has_visible_shot(engine, player_idx, view, army_id) else 1
			options[i] = by_army[army_id]
	return options


# Spending the battery on smoke costs its shot this round. Keep the model's
# ranking and prefer the next order outside that group if the top battery can
# already engage a visible enemy. Smoke cards and neutral camps are unaffected.
static func _select_order(
	engine: MatchEngine, player_idx: int, view: Dictionary, actions: Array, scores: Dictionary
) -> Dictionary:
	var best: int = scores.get("best_idx", -1)
	if best < 0 or best >= actions.size():
		return {}
	var pick: Dictionary = actions[best]
	if _is_smoke_shell(pick) and has_visible_shot(engine, player_idx, view, pick.army_id):
		var value := -INF
		for i in range(actions.size()):
			if not _is_smoke_shell(actions[i]) and scores.logits[i] > value:
				pick = actions[i]
				value = scores.logits[i]
	return pick


# Mirror ml/model.py's range_features. Use only the visible grid the student
# already gets. Line of sight and terrain can still prevent a shot.
class Ranges:
	const W := ObsBuilder.GRID_W
	const PLANE := W * ObsBuilder.GRID_H
	enum {
		HQ_REACH, ADVANCE, UNEXPOSED, GUARD, SHOT, HOLD_HOME, INTERCEPT, STANDOFF,
		EXCESS_DAMAGE, OVERLAP, PRESSURE, CONTEST, JOINT, FINISH, PROTECT, RISK
	}
	var home := Vector2i.ZERO
	var away := Vector2i.ZERO
	var foes: Array[Vector2i] = []
	var reach: Array[int] = []
	var threats: Array[Vector2i] = []
	var weights: PackedFloat32Array
	var hold_home: float
	var hq_reach: float
	var blitz: bool
	var board: PackedFloat32Array
	var forecast: PackedFloat32Array
	var progress: float
	var home_risk: float
	var allies: Array[Vector2i] = []
	var groves: Array[Vector2i] = []
	var support: Dictionary[Vector2i, float] = {}

	func _init(grid: PackedFloat32Array, learned: PackedFloat32Array, style := Personality.STRATEGIST,
			responses := PackedFloat32Array(), round_progress := 0.0) -> void:
		# Keep the learned tensor intact when a new match switches opponents.
		weights = learned
		board = grid
		forecast = responses
		progress = round_progress
		blitz = style == Personality.BLITZ
		hold_home = weights[HOLD_HOME] * (2.0 if style == Personality.WARDEN else 1.0)
		hq_reach = weights[HQ_REACH] * (1.5 if blitz else 1.0)
		for i in range(PLANE):
			if grid[18 * PLANE + i] > 0.5:
				home = Vector2i(i % W, i / W)
			if grid[19 * PLANE + i] > 0.5:
				away = Vector2i(i % W, i / W)
			if grid[28 * PLANE + i] > 0.5:
				foes.append(Vector2i(i % W, i / W))
				reach.append(maxi(0, roundi(grid[32 * PLANE + i] * 3)))
			if not forecast.is_empty():
				if grid[27 * PLANE + i] > 0.5:
					allies.append(Vector2i(i % W, i / W))
				if grid[13 * PLANE + i] > 0.5 and grid[14 * PLANE + i] < 0.5:
					groves.append(Vector2i(i % W, i / W))
		# Include nearby attackers before they step into HQ range.
		for i in range(foes.size()):
			if HexMath.distance(foes[i], home) <= maxi(3, reach[i]):
				threats.append(foes[i])

		if forecast.is_empty():
			return
		for foe in foes:
			var power := 0.0
			for ally in allies:
				if HexMath.distance(ally, foe) <= _reach(ally):
					power += _at(29, ally)
			support[foe] = power
		home_risk = _predict(0, home, Vector2i(-1, -1), _reach(home), _at(29, home), _at(31, home))

	func _at(channel: int, tile: Vector2i) -> float:
		return board[PLANE * channel + tile.y * W + tile.x]

	func _reach(tile: Vector2i) -> int:
		return roundi(_at(32, tile) * 3)

	# Probability of a visible force attacking a position. Slot 0 predicts
	# attacks on our HQ, slot 14 on field units. Exclude the moving unit.
	func _predict(k: int, tile: Vector2i, src: Vector2i, radius: int, attack: float, hp: float) -> float:
		var active := 0
		var close := 0
		var nearby := 0
		var far := 0
		var ranged := 0
		var power := 0.0
		var counter := false
		for i in range(foes.size()):
			var d := HexMath.distance(tile, foes[i])
			var gap := d - reach[i]
			if gap <= 0:
				active += 1
				power += _at(29, foes[i])
				ranged += int(reach[i] >= 2)
			close += int(gap <= 1)
			nearby += int(gap <= 2)
			far += int(gap <= 3)
			counter = counter or d <= radius
		var helpers := 0
		for ally in allies:
			if ally != src and ally != tile and HexMath.distance(tile, ally) <= 2:
				helpers += 1
		var z := forecast[k] + forecast[k + 1] * mini(active, 2) + forecast[k + 2] * mini(close, 2)
		z += forecast[k + 3] * mini(nearby, 2) + forecast[k + 4] * mini(far, 2)
		z += forecast[k + 5] * minf(power, 2) + forecast[k + 6] * mini(ranged, 2) + forecast[k + 7] * mini(helpers, 3)
		z += forecast[k + 8] * _at(13, tile) + forecast[k + 9] * _at(18, tile)
		z += forecast[k + 10] * attack + forecast[k + 11] * progress + forecast[k + 12] * hp + forecast[k + 13] * int(counter)
		return 1.0 / (1.0 + exp(-z))

	func _position(tile: Vector2i, radius: int, smoke: float, src: Vector2i, attack: float, hp: float) -> float:
		if smoke != 0:
			radius = 1 if smoke > 0 else 0
		var exposed := false
		var shot := false
		var defend := false
		var damage := 0.0
		var overlap := 0.0
		var pressure := false
		for i in range(foes.size()):
			var d := HexMath.distance(tile, foes[i])
			exposed = exposed or d <= reach[i]
			if not forecast.is_empty() and d <= reach[i]:
				damage += _at(29, foes[i])
			if d <= radius:
				shot = true
				defend = defend or foes[i] in threats
				if not forecast.is_empty():
					var other: float = support[foes[i]]
					if src.x >= 0 and HexMath.distance(src, foes[i]) <= _reach(src):
						other -= _at(29, src)
					overlap = maxf(overlap, other)
					pressure = pressure or _at(15, foes[i]) > 0.5
		var score := hq_reach if HexMath.distance(tile, away) <= radius else 0.0
		if shot:
			score += weights[SHOT]
			if not exposed:
				score += weights[UNEXPOSED]
		if defend:
			score += weights[GUARD]
		if tile == home and not threats.is_empty():
			score += hold_home
		if not forecast.is_empty():
			var proximity := 0
			for grove in groves:
				proximity = maxi(proximity, radius + 2 - HexMath.distance(tile, grove))
			score += weights[EXCESS_DAMAGE] * clampf(damage - hp, 0.0, 1.0)
			score += weights[OVERLAP] * minf(1.0, overlap) + weights[PRESSURE] * int(pressure)
			score += weights[CONTEST] * mini(2, proximity) + weights[PROTECT] * home_risk * int(tile == home)
			score += weights[RISK] * _predict(14, tile, src, radius, attack, hp)
		return score

	func _valid_tile(tile: Vector2i) -> bool:
		return tile.x >= 0 and tile.x < W and tile.y >= 0 and tile.y < ObsBuilder.GRID_H

	func score(feats: PackedFloat32Array, coords: PackedInt32Array, index: int) -> float:
		var off := index * ActionEnum.ACTION_DIM
		var dst := Vector2i(coords[index * 4 + 2], coords[index * 4 + 3])
		if not _valid_tile(dst):
			return 0.0
		if feats[off + ActionEnum.VERB_STAGE_ATTACK] + feats[off + ActionEnum.VERB_SILO_BOMBARD] > 0.5:
			# Only a declared shot has a rules-engine check for return fire.
			var shot := (weights[INTERCEPT] if dst in threats else 0.0) + (weights[STANDOFF] if feats[off + 67] > 0.5 else 0.0)
			if support.has(dst):
				var fire: float = support[dst]
				shot += weights[JOINT] * clampf(fire - feats[off + 34], 0.0, 1.0)
				shot += weights[FINISH] * clampf(fire * 0.65 - _at(31, dst) - _at(30, dst) * 0.35, -1.0, 1.0)
			return shot
		var moving := feats[off + ActionEnum.VERB_MOVE_ARMY] > 0.5
		var deploy := feats[off + ActionEnum.VERB_DEPLOY_UNIT] + feats[off + ActionEnum.VERB_DEPLOY_HERO] + feats[off + ActionEnum.VERB_UNLOAD_CARGO] > 0.5
		if not (moving or deploy) or feats[off + 34] <= 0:
			return 0.0
		var radius := maxi(1, roundi(feats[off + 37] * 3))
		var src := Vector2i(coords[index * 4], coords[index * 4 + 1]) if moving else Vector2i(-1, -1)
		if moving and not _valid_tile(src):
			return 0.0
		var value := _position(dst, radius, feats[off + 50], src, feats[off + 34], feats[off + 36])
		if moving:
			var start := HexMath.distance(src, away)
			# Blitz pushes even light units forward. The other commanders
			# reserve long approaches for siege or high-attack armies.
			if blitz or start <= radius + 3 or feats[off + 44] > 0 or feats[off + 34] >= 0.65:
				var advance := 2.25 if blitz else weights[ADVANCE]
				value += advance * clampi(start - HexMath.distance(dst, away), -3, 3)
			value -= _position(src, radius, feats[off + 51], src, feats[off + 34], feats[off + 36])
		elif blitz:
			# Favour getting armed units into play, especially forward drops.
			var gain := HexMath.distance(home, away) - HexMath.distance(dst, away)
			value += 1.5 + clampi(gain, 0, 3)
		return value


func score_arrays(
	grid: PackedFloat32Array,
	global_vec: PackedFloat32Array,
	action_feats: PackedFloat32Array,
	action_coords: PackedInt32Array,
	n_actions: int,
	skip_value := false
) -> Dictionary:
	# The parity tools can call the scorer directly before any solo turn.
	# Reject incomplete decisions before slicing tensors or indexing a layer.
	if (n_actions <= 0 or grid.size() != ObsBuilder.GRID_SIZE or global_vec.size() != ObsBuilder.GLOBAL_DIM
			or action_feats.size() != n_actions * ActionEnum.ACTION_DIM
			or action_coords.size() != n_actions * ActionEnum.COORD_DIM or not is_available()):
		return {}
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

	var state_in := global_vec.duplicate()
	state_in.resize(gdim + gc * 2)

	for c in range(gc):
		var base: int = c * plane
		var s_sum: float = 0.0
		var s_max: float = -10000.0
		for cell in valid_cells:
			var v: float = grid[base + cell]
			s_sum += v
			if v > s_max:
				s_max = v
		state_in[gdim + c] = s_sum * inv_valid
		state_in[gdim + gc + c] = s_max

	# State encoding and value estimate.
	var s := _state_2.apply(_state_1.apply(Dense.pack(state_in)))
	var v_obs := 0.0 if skip_value else tanh(_readout(_value.apply(s), _value_out, _value_bias))

	# Pool the candidate encodings across all legal actions.
	var h_all: Array[PackedVector4Array] = []
	var h_sum := PackedVector4Array()
	h_sum.resize(s.size())
	var h_max := h_sum.duplicate()
	for a in range(n_actions):
		var aoff: int = a * adim
		var input := action_feats.slice(aoff, aoff + adim)
		var coff: int = a * 4
		var sx: int = action_coords[coff]
		var sy: int = action_coords[coff + 1]
		var tx: int = action_coords[coff + 2]
		var ty: int = action_coords[coff + 3]
		var has_src := sx >= 0 and sy >= 0 and sx < gw and sy < gh
		var has_tgt := tx >= 0 and ty >= 0 and tx < gw and ty < gh
		# Pack only the nonempty prefix. Sparse multiplication still advances
		# by the full weight stride. A missing source or target contributes zero.
		if has_src or has_tgt:
			input.resize(adim + gc * (2 if has_tgt else 1))
			if has_src:
				var scell: int = sy * gw + sx
				for c in range(gc):
					input[adim + c] = grid[c * plane + scell]
			if has_tgt:
				var tcell: int = ty * gw + tx
				for c in range(gc):
					input[adim + gc + c] = grid[c * plane + tcell]
		var h := _action.apply(Dense.pack(input), false, true)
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

	var ranges: Ranges
	if not _range_weights.is_empty() and global_vec[1] > 0.5:
		ranges = Ranges.new(grid, _range_weights, personality, _response_weights, global_vec[4])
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
		if ranges != null:
			score += ranges.score(action_feats, action_coords, a)
		logits[a] = score
		if score > best_logit:
			best_logit = score
			best_idx = a

	return {"best_idx": best_idx, "logits": logits, "v_obs": v_obs}
