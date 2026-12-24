class_name HexMath
extends RefCounted

## Pointy-top odd-r hex grid mathematics, terrain rules, and A* pathfinding.

const SQRT3 := 1.7320508075688772

# Neighbor offsets for odd-r horizontal layout (even rows vs odd rows)
const EVEN_ROW_DIRS := [
	Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, -1),
	Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1)
]
const ODD_ROW_DIRS := [
	Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1),
	Vector2i(-1, 0), Vector2i(0, 1), Vector2i(1, 1)
]

const TERRAIN_INFO := {
	"canopy": {
		"name": "Dense Canopy",
		"move_cost": 2,
		"defense_mod": 1,
		"stealth_mod": 2,
		"recon_mod": 0,
		"description": "Thick alien rainforest. +1 DEF, +2 Stealth, Move cost 2. 2+ Canopy hexes block low-ground direct fire."
	},
	"river": {
		"name": "Monsoon River",
		"move_cost": 2,
		"defense_mod": 0,
		"stealth_mod": 1,
		"recon_mod": 0,
		"description": "Flooded delta channel. +1 Stealth, Move cost 2 (Air/VTOL ignores)."
	},
	"spore": {
		"name": "Spore Bloom",
		"move_cost": 2,
		"defense_mod": 0,
		"stealth_mod": 1,
		"recon_mod": 0,
		"description": "Bioluminescent fungal mist. +1 Stealth, rich Amber-Resin veins."
	},
	"ridge": {
		"name": "Highland Ridge",
		"move_cost": 2,
		"defense_mod": 1,
		"stealth_mod": 0,
		"recon_mod": 1,
		"description": "Elevated basalt crest. +1 DEF, +1 Recon. Blocks low-ground LOS & vision behind crest; overlooks Canopy."
	},
	"clearing": {
		"name": "Scorched Clearing",
		"move_cost": 1,
		"defense_mod": 0,
		"stealth_mod": -1,
		"recon_mod": 0,
		"description": "Defoliated red clay. Fast movement (cost 1), -1 Stealth."
	},
	"ruins": {
		"name": "Sunken Relay Ruins",
		"move_cost": 1,
		"defense_mod": 2,
		"stealth_mod": 1,
		"recon_mod": 0,
		"description": "Overgrown colonial telemetry bunker. +2 DEF, +1 Stealth."
	}
}


static func key(pos: Vector2i) -> String:
	return "%d,%d" % [pos.x, pos.y]


static func parse_key(k: String) -> Vector2i:
	var parts := k.split(",")
	if parts.size() != 2:
		return Vector2i(-1, -1)
	return Vector2i(int(parts[0]), int(parts[1]))


static func offset_to_axial(pos: Vector2i) -> Vector2i:
	var q: int = pos.x - ((pos.y - (pos.y & 1)) >> 1)
	var r: int = pos.y
	return Vector2i(q, r)


static func axial_to_offset(ax: Vector2i) -> Vector2i:
	var col: int = ax.x + ((ax.y - (ax.y & 1)) >> 1)
	var row: int = ax.y
	return Vector2i(col, row)


static func distance(a: Vector2i, b: Vector2i) -> int:
	var aa := offset_to_axial(a)
	var bb := offset_to_axial(b)
	var dq := aa.x - bb.x
	var dr := aa.y - bb.y
	var ds := (-aa.x - aa.y) - (-bb.x - bb.y)
	return maxi(absi(dq), maxi(absi(dr), absi(ds)))


static func neighbors(pos: Vector2i, width: int, height: int) -> Array[Vector2i]:
	var dirs: Array = ODD_ROW_DIRS if (pos.y & 1) == 1 else EVEN_ROW_DIRS
	var out: Array[Vector2i] = []
	for d in dirs:
		var n: Vector2i = pos + d
		if n.x >= 0 and n.x < width and n.y >= 0 and n.y < height:
			out.append(n)
	return out


static func hexes_in_radius(center: Vector2i, radius: int, width: int, height: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in range(maxi(0, center.y - radius), mini(height, center.y + radius + 1)):
		for x in range(maxi(0, center.x - radius - 1), mini(width, center.x + radius + 2)):
			var p := Vector2i(x, y)
			if distance(center, p) <= radius:
				out.append(p)
	return out


static func _cube_round_to_offset(qf: float, rf: float, sf: float) -> Vector2i:
	var rq := roundf(qf)
	var rr := roundf(rf)
	var rs := roundf(sf)
	var dq := absf(rq - qf)
	var dr := absf(rr - rf)
	var ds := absf(rs - sf)
	if dq > dr and dq > ds:
		rq = -rr - rs
	elif dr > ds:
		rr = -rq - rs
	return axial_to_offset(Vector2i(int(rq), int(rr)))


static func interior_hex_lines(a: Vector2i, b: Vector2i) -> Array:
	## Returns 1 or 2 candidate arrays of strictly interior hexes along the line from a to b.
	## Dual opposite epsilon nudges make edge-skimming rays symmetric and 180-degree invariant:
	## a shot has clear LOS if EITHER candidate line is unobstructed.
	var dist := distance(a, b)
	if dist <= 1:
		return [[]]
	var aa := offset_to_axial(a)
	var bb := offset_to_axial(b)
	var a_s := -aa.x - aa.y
	var b_s := -bb.x - bb.y

	var line_pos: Array[Vector2i] = []
	var line_neg: Array[Vector2i] = []
	for i in range(1, dist):
		var t := float(i) / float(dist)
		var q := lerpf(float(aa.x), float(bb.x), t)
		var r := lerpf(float(aa.y), float(bb.y), t)
		var s := lerpf(float(a_s), float(b_s), t)
		var hp := _cube_round_to_offset(q + 1e-6, r + 2e-6, s - 3e-6)
		var hn := _cube_round_to_offset(q - 1e-6, r - 2e-6, s + 3e-6)
		if hp != a and hp != b and not line_pos.has(hp):
			line_pos.append(hp)
		if hn != a and hn != b and not line_neg.has(hn):
			line_neg.append(hn)

	if line_pos == line_neg:
		return [line_pos]
	return [line_pos, line_neg]


static func terrain_move_cost(terrain: String, is_airlift: bool) -> int:
	if is_airlift:
		return 1
	var info: Dictionary = TERRAIN_INFO.get(terrain, {})
	return int(info.get("move_cost", 1))


static func terrain_defense_mod(terrain: String) -> int:
	var info: Dictionary = TERRAIN_INFO.get(terrain, {})
	return int(info.get("defense_mod", 0))


static func terrain_stealth_mod(terrain: String) -> int:
	var info: Dictionary = TERRAIN_INFO.get(terrain, {})
	return int(info.get("stealth_mod", 0))


static func hex_to_pixel(pos: Vector2i, radius: float) -> Vector2:
	var w := SQRT3 * radius
	var x := w * (float(pos.x) + (0.5 if (pos.y & 1) == 1 else 0.0))
	var y := radius * 1.5 * float(pos.y)
	return Vector2(x, y)


static func pixel_to_hex(px: Vector2, radius: float) -> Vector2i:
	# Convert pixel to fractional axial, cube-round, then back to odd-r offset.
	var qf := (SQRT3 / 3.0 * px.x - 1.0 / 3.0 * px.y) / radius
	var rf := (2.0 / 3.0 * px.y) / radius
	var sf := -qf - rf

	var rq := roundf(qf)
	var rr := roundf(rf)
	var rs := roundf(sf)

	var dq := absf(rq - qf)
	var dr := absf(rr - rf)
	var ds := absf(rs - sf)

	if dq > dr and dq > ds:
		rq = -rr - rs
	elif dr > ds:
		rr = -rq - rs
	return axial_to_offset(Vector2i(int(rq), int(rr)))


static func hex_polygon(center: Vector2, radius: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(6)
	for i in range(6):
		var angle := deg_to_rad(60.0 * float(i) - 30.0)
		pts[i] = center + Vector2(cos(angle) * radius, sin(angle) * radius)
	return pts


static func compute_reachable(
	start: Vector2i,
	move_budget: int,
	is_airlift: bool,
	tiles: Dictionary,
	width: int,
	height: int,
	blocked_keys: Dictionary,
	no_pass_keys: Dictionary,
	river_free: bool = false,
	no_stop_keys: Dictionary = {}
) -> Dictionary:
	# Dijkstra flood fill returning key -> { "cost": int, "path": Array[Vector2i] }.
	# - blocked_keys: cannot enter at all.
	# - no_pass_keys: cannot move THROUGH (for ground: all enemy hexes; for air: only enemy air/AA hexes).
	# - no_stop_keys: can pass THROUGH (e.g. friendly hexes, or ground enemies for flying units) but cannot END on.
	var best_cost: Dictionary = {key(start): 0}
	var parent: Dictionary = {}
	var frontier: Array[Vector2i] = [start]

	while not frontier.is_empty():
		var best_idx := 0
		var best_c: int = int(best_cost[key(frontier[0])])
		for i in range(1, frontier.size()):
			var c: int = int(best_cost[key(frontier[i])])
			if c < best_c:
				best_c = c
				best_idx = i
		var cur: Vector2i = frontier[best_idx]
		frontier.remove_at(best_idx)
		var cur_k := key(cur)

		# Cannot expand past no_pass_keys (ground blocked by all enemies; flyers blocked by enemy Air/AA)
		if cur != start and no_pass_keys.has(cur_k):
			continue

		for nb in neighbors(cur, width, height):
			var nk := key(nb)
			if blocked_keys.has(nk):
				continue
			# Never enter a hex that is BOTH un-passable AND un-stoppable (saves pointless frontier work)
			if no_pass_keys.has(nk) and no_stop_keys.has(nk):
				continue
			var tile: Dictionary = tiles.get(nk, {})
			var t_name := str(tile.get("terrain", "clearing"))
			var step_cost := 1 if (river_free and t_name == "river") else terrain_move_cost(t_name, is_airlift)
			if cur == start and move_budget >= 1 and step_cost > move_budget:
				step_cost = move_budget
			var next_cost := best_c + step_cost
			if next_cost <= move_budget:
				if not best_cost.has(nk) or next_cost < int(best_cost[nk]):
					best_cost[nk] = next_cost
					parent[nk] = cur
					frontier.append(nb)

	var result: Dictionary = {}
	for k in best_cost.keys():
		if k == key(start) or no_stop_keys.has(k):
			continue
		var path: Array[Vector2i] = []
		var walk := parse_key(k)
		while walk != start:
			path.append(walk)
			walk = parent[key(walk)]
		path.reverse()
		result[k] = {"cost": best_cost[k], "path": path}
	return result
