class_name HexMath
extends RefCounted

## Pointy-top odd-r hex geometry, terrain rules and shortest movement paths.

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


# Terrain and player information are dynamic. Only reuse immutable geometry.
static var _names: Dictionary[Vector2i, String] = {}
static var _positions: Dictionary[String, Vector2i] = {}
static var _adjacent: Dictionary = {}
static var _radii: Dictionary = {}
static var _coverage: Dictionary = {}
static var _rays: Dictionary = {}


static func key(pos: Vector2i) -> String:
	if _names.has(pos):
		return _names[pos]
	var name := "%d,%d" % [pos.x, pos.y]
	if _names.size() < 1024:
		_names[pos] = name
		_positions[name] = pos
	return name


static func parse_key(k: String) -> Vector2i:
	if _positions.has(k):
		return _positions[k]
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
	# Offset to axial, then use the third cube coordinate s = -q - r.
	var dq := (a.x - (a.y >> 1)) - (b.x - (b.y >> 1))
	var dr := a.y - b.y
	return maxi(absi(dq), maxi(absi(dr), absi(dq + dr)))


static func neighbors(pos: Vector2i, width: int, height: int) -> Array[Vector2i]:
	var id := Vector4i(pos.x, pos.y, width, height)
	if _adjacent.has(id):
		return _adjacent[id]
	var dirs: Array = ODD_ROW_DIRS if (pos.y & 1) == 1 else EVEN_ROW_DIRS
	var out: Array[Vector2i] = []
	for d in dirs:
		var n: Vector2i = pos + d
		if n.x >= 0 and n.x < width and n.y >= 0 and n.y < height:
			out.append(n)
	out.make_read_only()
	if _adjacent.size() < 1024:
		_adjacent[id] = out
	return out


static func hexes_in_radius(center: Vector2i, radius: int, width: int, height: int) -> Array[Vector2i]:
	var id := Vector4i(center.x, center.y, width, height)
	var sizes: Dictionary = _radii.get(id, {})
	if sizes.has(radius):
		return sizes[radius]
	var out: Array[Vector2i] = []
	for y in range(maxi(0, center.y - radius), mini(height, center.y + radius + 1)):
		for x in range(maxi(0, center.x - radius - 1), mini(width, center.x + radius + 2)):
			var p := Vector2i(x, y)
			if distance(center, p) <= radius:
				out.append(p)
	out.make_read_only()
	if _radii.size() < 1024 and radius >= 0 and radius <= 8:
		sizes[radius] = out
		_radii[id] = sizes
	return out


# Supply is the union of these disks. Keep the same row-major order used
# by hexes_in_radius so tie-breaking in the AI stays deterministic.
static func radius_keys(center: Vector2i, radius: int, width: int, height: int) -> Dictionary:
	var id := Vector4i(center.x, center.y, width, height)
	var sizes: Dictionary = _coverage.get(id, {})
	if sizes.has(radius):
		return sizes[radius]
	var keys := {}
	for p in hexes_in_radius(center, radius, width, height):
		keys[key(p)] = true
	keys.make_read_only()
	if _coverage.size() < 1024 and radius >= 0 and radius <= 8:
		sizes[radius] = keys
		_coverage[id] = sizes
	return keys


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
	var id := Vector4i(a.x, a.y, b.x, b.y)
	if _rays.has(id):
		return _rays[id]
	var lines := _trace_lines(a, b)
	for line in lines:
		line.make_read_only()
	lines.make_read_only()
	if _rays.size() < 16384 and distance(a, b) <= 8:
		_rays[id] = lines
	return lines


static func _trace_lines(a: Vector2i, b: Vector2i) -> Array:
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
	no_stop_keys: Dictionary = {},
	include_paths := true
) -> Dictionary:
	# Dijkstra flood fill. Each reachable tile has a cost and, if requested, a path.
	# - blocked_keys: cannot enter at all.
	# - no_pass_keys: cannot move THROUGH (for ground: all enemy hexes; for air: only enemy air/AA hexes).
	# - no_stop_keys: can pass THROUGH (e.g. friendly hexes, or ground enemies for flying units) but cannot END on.
	var best_cost: Dictionary = {key(start): 0}
	var parent: Dictionary = {}
	# Terrain costs at least one point. Visit equal-cost tiles in discovery
	# order, keeping the same shortest paths without rescanning the frontier.
	var layers: Dictionary = {0: [start]}
	for best_c in range(move_budget):
		if layers.is_empty():
			break
		var layer: Array = layers.get(best_c, [])
		layers.erase(best_c)
		for cur: Vector2i in layer:
			var cur_k := key(cur)

			# Cannot expand past no_pass_keys (ground blocked by all enemies; flyers blocked by enemy Air/AA)
			if cur != start and no_pass_keys.has(cur_k):
				continue

			for nb in neighbors(cur, width, height):
				var nk := key(nb)
				if blocked_keys.has(nk):
					continue
				# This hex can neither end a path nor connect to another tile.
				if no_pass_keys.has(nk) and no_stop_keys.has(nk):
					continue
				var tile: Dictionary = tiles.get(nk, {})
				var t_name := str(tile.get("terrain", "clearing"))
				var step_cost := 1 if (river_free and t_name == "river") else terrain_move_cost(t_name, is_airlift)
				if cur == start and move_budget >= 1 and step_cost > move_budget:
					step_cost = move_budget
				var next_cost := best_c + step_cost
				if next_cost > move_budget or next_cost >= best_cost.get(nk, move_budget + 1):
					continue
				best_cost[nk] = next_cost
				if include_paths:
					parent[nk] = cur
				if next_cost < move_budget:
					if not layers.has(next_cost):
						layers[next_cost] = []
					layers[next_cost].append(nb)

	var result: Dictionary = {}
	for k in best_cost.keys():
		if k == key(start) or no_stop_keys.has(k):
			continue
		if not include_paths:
			result[k] = {"cost": best_cost[k]}
			continue
		var path: Array[Vector2i] = []
		var walk := parse_key(k)
		while walk != start:
			path.append(walk)
			walk = parent[key(walk)]
		path.reverse()
		result[k] = {"cost": best_cost[k], "path": path}
	return result
