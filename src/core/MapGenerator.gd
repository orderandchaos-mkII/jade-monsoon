class_name MapGenerator
extends RefCounted

## Generates fair, mirrored-balance procedural jungle hex maps for Vespera-IV.

const RIVER_LANDING_RADIUS := 3

const PRESETS := {
	"blitz": {
		"name": "Blitz Delta (30-45m)",
		"width": 11,
		"height": 7,
		"vp_target": 10,
		"max_rounds": 16,
		"groves": 5,
		"enclaves": 4,
	},
	"standard": {
		"name": "Monsoon Sector (45-90m)",
		"width": 13,
		"height": 9,
		"vp_target": 14,
		"max_rounds": 22,
		"groves": 5,
		"enclaves": 6,
	},
	"campaign": {
		"name": "Deep Canopy (75-110m)",
		"width": 15,
		"height": 11,
		"vp_target": 16,
		"max_rounds": 26,
		"groves": 5,
		"enclaves": 8,
	}
}

const NEUTRAL_ENCLAVES := [
	{
		"name": "Delta River Raiders",
		"bribe_cost": {"manpower": 1, "alloy": 1, "juice": 1, "resin": 0},
		"unit": {
			"id": "neutral_raiders",
			"card_id": "neutral_raiders",
			"name": "Delta River Raiders",
			"faction": "neutral",
			"card_type": "unit",
			"subtype": "infantry",
			"attack": 2, "defense": 2, "hp": 3, "max_hp": 3,
			"range": 1, "move": 2, "recon": 3, "stealth": 2,
			"abilities": ["combined_arms"],
		}
	},
	{
		"name": "Rogue Gunship Crew",
		"bribe_cost": {"manpower": 0, "alloy": 1, "juice": 2, "resin": 1},
		"unit": {
			"id": "neutral_skiff",
			"card_id": "neutral_skiff",
			"name": "Mercenary Patrol Skiff",
			"faction": "neutral",
			"card_type": "unit",
			"subtype": "air",
			"attack": 3, "defense": 2, "hp": 3, "max_hp": 3,
			"range": 2, "move": 3, "recon": 4, "stealth": 0,
			"supply_range": 1,
			"abilities": ["airlift"],
		}
	},
	{
		"name": "Spore-Touched Hermits",
		"bribe_cost": {"manpower": 1, "alloy": 0, "juice": 0, "resin": 2},
		"unit": {
			"id": "neutral_hermits",
			"card_id": "neutral_hermits",
			"name": "Spore-Touched Stalkers",
			"faction": "neutral",
			"card_type": "unit",
			"subtype": "recon",
			"attack": 2, "defense": 2, "hp": 3, "max_hp": 3,
			"range": 1, "move": 3, "recon": 4, "stealth": 4,
			"abilities": ["regen", "stealth_strike"],
		}
	},
	{
		"name": "Derelict Auto-Turret",
		"bribe_cost": {"manpower": 0, "alloy": 2, "juice": 2, "resin": 0},
		"unit": {
			"id": "neutral_walker",
			"card_id": "neutral_walker",
			"name": "Salvaged Siege Walker",
			"faction": "neutral",
			"card_type": "unit",
			"subtype": "armor",
			"attack": 3, "defense": 3, "hp": 4, "max_hp": 4,
			"range": 2, "move": 2, "recon": 2, "stealth": 0,
			"abilities": ["heavy_armor"],
		}
	}
]


static func generate(preset_id: String, map_seed: int) -> Dictionary:
	var preset: Dictionary = PRESETS.get(preset_id, PRESETS["standard"])
	var width: int = int(preset["width"])
	var height: int = int(preset["height"])
	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed

	var tiles: Dictionary = {}
	var mid_x := width / 2
	var mid_y := height / 2

	# Reflect across the vertical line through the centre. Odd rows sit half a
	# hex to the right, so simply reversing columns changes movement distances.
	for y in range(height):
		for x in range(width):
			var pos := Vector2i(x, y)
			var other := _reflect(pos, mid_x, mid_y)
			var terrain: String
			if other.x < 0 or other.x >= width:
				# A rectangular odd-r board has one unmatched edge tile on alternate rows.
				terrain = "canopy"
			elif x > other.x:
				terrain = tiles[HexMath.key(other)]["terrain"]
			elif other.x - x <= 1:
				terrain = "river"
			else:
				terrain = _pick_terrain(x, width, rng)
			tiles[HexMath.key(pos)] = _make_tile(pos, terrain)

	var hq0 := Vector2i(1, mid_y)
	var hq1 := _reflect(hq0, mid_x, mid_y)
	for hq in [hq0, hq1]:
		tiles[HexMath.key(hq)]["terrain"] = "clearing"

	# Each HQ gets adjacent manpower and alloy, plus juice and resin two steps away.
	var inner_x := hq0.x + (mid_y & 1)
	var starters := {
		Vector2i(inner_x, mid_y - 1): "manpower",
		Vector2i(inner_x, mid_y + 1): "alloy",
		Vector2i(hq0.x, mid_y - 2): "juice",
		Vector2i(hq0.x, mid_y + 2): "resin",
	}
	for pos in starters:
		for p in [pos, _reflect(pos, mid_x, mid_y)]:
			tiles[HexMath.key(p)]["resource"] = {"type": starters[pos], "yield": 1}

	# Central groves offer different approaches from the north and south.
	#    - Center Hub (Spore Bloom: +0 DEF — exposed tug-of-war anchor)
	#    - North Flanks (Highland Ridge: +1 DEF, +1 Recon — air-cav & firepower lane)
	#    - South Flanks (Dense Canopy: +1 DEF, +2 Stealth — ambush & infiltration lane)
	var center_g := Vector2i(mid_x, mid_y)
	var grove_specs: Array = [[center_g, "spore"]]
	var grove_count: int = int(preset["groves"])
	if grove_count >= 5:
		var ny := maxi(1, mid_y - 2)
		var sy := mini(height - 2, mid_y + 2)
		grove_specs.append([Vector2i(mid_x - 1, ny), "ridge"])
		grove_specs.append([Vector2i(mid_x + 1, ny), "ridge"])
		grove_specs.append([Vector2i(mid_x - 1, sy), "canopy"])
		grove_specs.append([Vector2i(mid_x + 1, sy), "canopy"])
	elif grove_count >= 3:
		grove_specs.append([Vector2i(mid_x, 1), "ridge"])
		grove_specs.append([Vector2i(mid_x, height - 2), "canopy"])

	for gs in grove_specs:
		var gp: Vector2i = gs[0]
		var gter: String = str(gs[1])
		var gk := HexMath.key(gp)
		tiles[gk]["is_grove"] = true
		tiles[gk]["terrain"] = gter
		tiles[gk]["resource"] = {"type": "resin", "yield": 2}

	# Sample without replacement. Reserve the enclave pairs first, so the
	# preset count is guaranteed even when random caches cluster near an HQ.
	var candidates: Array[Vector2i] = []
	var enclave_sites: Array[Vector2i] = []
	for y in range(height):
		for x in range(2, mid_x + 1):
			var pos := Vector2i(x, y)
			var mirror := _reflect(pos, mid_x, mid_y)
			if x >= mirror.x or not tiles[HexMath.key(pos)]["resource"].is_empty():
				continue
			var dist := HexMath.distance(pos, hq0)
			if dist < 2:
				continue
			candidates.append(pos)
			if dist > 2:
				enclave_sites.append(pos)

	var res_types := ["manpower", "alloy", "juice", "resin"]
	var enclave_pairs := int(preset["enclaves"]) / 2
	for i in range(8):
		var with_enclave := i < enclave_pairs
		var pool := enclave_sites if with_enclave else candidates
		var pos: Vector2i = pool.pop_at(rng.randi_range(0, pool.size() - 1))
		var enclave: Dictionary = {}
		if with_enclave:
			candidates.erase(pos)
			enclave = NEUTRAL_ENCLAVES[rng.randi_range(0, NEUTRAL_ENCLAVES.size() - 1)]
		var kind: String = res_types[rng.randi_range(0, res_types.size() - 1)]
		var amount := rng.randi_range(2, 3)
		for p in [pos, _reflect(pos, mid_x, mid_y)]:
			var tile: Dictionary = tiles[HexMath.key(p)]
			tile["resource"] = {"type": kind, "yield": amount}
			tile["enclave"] = enclave.duplicate(true)

	_add_river_landings(tiles, hq0, width, height, rng)

	return {
		"preset": preset_id,
		"seed": map_seed,
		"width": width,
		"height": height,
		"vp_target": int(preset["vp_target"]),
		"max_rounds": int(preset["max_rounds"]),
		"hq_spawns": [hq0, hq1],
		"tiles": tiles,
	}


## The central river starts 4–6 steps from HQ. Add one mirrored pair of
## shallow channels outside normal HQ deployment. Pick after resources so
## each seed keeps its existing caches, groves and enclaves.
static func _add_river_landings(tiles: Dictionary, hq: Vector2i, width: int, height: int, rng: RandomNumberGenerator) -> void:
	var visible := {}
	FogOfWar._project_sight(hq, RIVER_LANDING_RADIUS, RIVER_LANDING_RADIUS, width, height, tiles, visible)
	var sites: Array[Vector2i] = []
	var best := -1
	for pos in HexMath.hexes_in_radius(hq, RIVER_LANDING_RADIUS, width, height):
		var distance := HexMath.distance(hq, pos)
		var key := HexMath.key(pos)
		var tile: Dictionary = tiles[key]
		if distance < 2 or not visible.has(key) or not tile.resource.is_empty():
			continue
		var other := _reflect(pos, width / 2, height / 2)
		if other.x >= width or pos.x >= other.x:
			continue
		# Prefer a forward channel at full reach on already slow ground.
		var rank := 4 * int(pos.x > hq.x) + 2 * int(distance == RIVER_LANDING_RADIUS) + int(tile.terrain in ["canopy", "spore"])
		if rank > best:
			sites.clear()
			best = rank
		if rank == best:
			sites.append(pos)
	var site := hq + Vector2i(2, 0)
	if not sites.is_empty():
		site = sites[rng.randi_range(0, sites.size() - 1)]
	else:
		# A ring of ridges can hide every candidate. Open a short channel
		# straight ahead, inside the two-step enclave exclusion zone.
		var near := hq + Vector2i.RIGHT
		tiles[HexMath.key(near)].terrain = "river"
		tiles[HexMath.key(_reflect(near, width / 2, height / 2))].terrain = "river"
	var opposite := _reflect(site, width / 2, height / 2)
	tiles[HexMath.key(site)].terrain = "river"
	tiles[HexMath.key(opposite)].terrain = "river"


static func build_custom_map(spec: Dictionary) -> Dictionary:
	var width: int = int(spec.get("width", 7))
	var height: int = int(spec.get("height", 5))
	var def_ter: String = str(spec.get("default_terrain", "canopy"))
	var tiles: Dictionary = {}
	for y in range(height):
		for x in range(width):
			var pos := Vector2i(x, y)
			tiles[HexMath.key(pos)] = _make_tile(pos, def_ter)

	var overrides: Dictionary = spec.get("tiles", {})
	for k in overrides.keys():
		if not tiles.has(k):
			continue
		var ov: Dictionary = overrides[k]
		if ov.has("terrain"):
			tiles[k]["terrain"] = str(ov["terrain"])
		if ov.has("resource"):
			tiles[k]["resource"] = ov["resource"].duplicate(true)
		if ov.has("is_grove"):
			tiles[k]["is_grove"] = bool(ov["is_grove"])
		if ov.has("enclave") and ov["enclave"] is Dictionary:
			tiles[k]["enclave"] = ov["enclave"].duplicate(true)

	var raw_hqs: Array = spec.get("hq_spawns", ["1,2", "5,2"])
	var hq0 := HexMath.parse_key(str(raw_hqs[0]))
	var hq1 := HexMath.parse_key(str(raw_hqs[1]))
	return {
		"preset": str(spec.get("preset", "tutorial")),
		"seed": int(spec.get("seed", 2026)),
		"width": width,
		"height": height,
		"vp_target": int(spec.get("vp_target", 6)),
		"max_rounds": int(spec.get("max_rounds", 10)),
		"hq_spawns": [hq0, hq1],
		"tiles": tiles,
	}


static func _make_tile(pos: Vector2i, terrain: String) -> Dictionary:
	return {
		"x": pos.x,
		"y": pos.y,
		"terrain": terrain,
		"resource": {},        # { "type": String, "yield": int }
		"is_grove": false,
		"owner": -1,           # -1 neutral, 0 or 1 player index (for groves/control)
		"facility": {},        # deployed facility instance dict
		"enclave": {},         # neutral enclave dict if still active
	}


static func _reflect(pos: Vector2i, mid_x: int, mid_y: int) -> Vector2i:
	return Vector2i(2 * mid_x - pos.x + (mid_y & 1) - (pos.y & 1), pos.y)


static func _pick_terrain(x: int, width: int, rng: RandomNumberGenerator) -> String:
	var roll := rng.randf()
	# Center leans more Spore/Canopy; edges lean Ridge/Clearing/Canopy
	var dist_center := absf(float(x) - float(width) * 0.5) / (float(width) * 0.5)
	if dist_center < 0.35:
		if roll < 0.38:
			return "canopy"
		elif roll < 0.65:
			return "spore"
		elif roll < 0.80:
			return "ruins"
		elif roll < 0.92:
			return "ridge"
		return "clearing"
	else:
		if roll < 0.42:
			return "canopy"
		elif roll < 0.62:
			return "clearing"
		elif roll < 0.78:
			return "ridge"
		elif roll < 0.90:
			return "spore"
		return "ruins"
