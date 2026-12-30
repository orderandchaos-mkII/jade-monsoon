extends Node

## Replay the native decisions from test_student_parity.gd in the web engine.
## Only tests/build_parity_pack.py includes this scene and its input data.

const Student = preload("res://src/ai/DistilledNeuralAI.gd")
const Obs = preload("res://src/ai/ObservationBuilder.gd")
const Actions = preload("res://src/ai/ActionEnumerator.gd")


func _ready() -> void:
	JavaScriptBridge.get_interface("window").jadeStudentParity = JSON.stringify(_check())


func _check() -> Dictionary:
	var student := Student.new()
	var dump := FileAccess.open("res://decisions.bin", FileAccess.READ)
	if dump == null or not student.is_available():
		return {"error": "Missing decisions or embedded weights"}
	var decisions := 0
	var actions := 0
	var max_error := 0.0
	var specialists := [Student.Personality.WARDEN, Student.Personality.BLITZ]
	while dump.get_position() < dump.get_length():
		var count := dump.get_32()
		var value := dump.get_float()
		var expected := dump.get_buffer(count * 4).to_float32_array()
		var grid := dump.get_buffer(Obs.GRID_SIZE * 4).to_float32_array()
		var globals := dump.get_buffer(Obs.GLOBAL_DIM * 4).to_float32_array()
		var feats := dump.get_buffer(count * Actions.ACTION_DIM * 4).to_float32_array()
		var coords := dump.get_buffer(count * Actions.COORD_DIM * 4).to_int32_array()
		if count < 2 or coords.size() != count * Actions.COORD_DIM:
			return {"error": "Incomplete decision %d" % decisions}
		var scores := student.score_arrays(grid, globals, feats, coords, count)
		var best := 0
		for i in count:
			if expected[i] > expected[best]:
				best = i
			var delta := absf(expected[i] - scores.logits[i])
			if not is_finite(delta) or delta > 1e-5 * (1.0 + absf(expected[i])):
				return {"error": "Score mismatch at decision %d, action %d" % [decisions, i]}
			max_error = maxf(max_error, delta)
		if best != scores.best_idx or not is_finite(scores.v_obs) or absf(scores.v_obs - value) > 1e-5:
			return {"error": "Move or value mismatch at decision %d" % decisions}
		# The mechanics dump includes a threatened HQ and a forward push.
		# Require each specialist to change at least one real order in WASM.
		if globals[1] > 0.5 and not specialists.is_empty():
			for style in specialists.duplicate():
				student.configure_personality(style, 0)
				var other := student.score_arrays(grid, globals, feats, coords, count)
				if other.best_idx != best:
					specialists.erase(style)
			student.configure_personality(Student.Personality.STRATEGIST, 0)
		decisions += 1
		actions += count
	if not specialists.is_empty():
		return {"error": "No distinct order for " + str(Student.Personality.find_key(specialists[0]))}
	return {"decisions": decisions, "actions": actions, "max_error": max_error}
