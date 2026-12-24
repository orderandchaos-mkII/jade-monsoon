class_name MapGenerator
extends RefCounted

## Generates fair, mirrored-balance procedural jungle hex maps for Vespera-IV.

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

	# 1. Symmetrically assign jungle terrain across left half and mirror to right half
	for y in range(height):
		for x in range(mid_x + 1):
			var terrain := _pick_terrain(x, y, width, height, rng)
			var left_pos := Vector2i(x, y)
			var right_pos := Vector2i(width - 1 - x, height - 1 - y)
			tiles[HexMath.key(left_pos)] = _make_tile(left_pos, terrain)
			if right_pos != left_pos:
				tiles[HexMath.key(right_pos)] = _make_tile(right_pos, terrain)

	# Carve a winding Monsoon River cutting roughly north-south through the center
	var river_x := mid_x
	for y in range(height):
		var rx := clampi(river_x + rng.randi_range(-1, 1), 3, width - 4)
		var rk := HexMath.key(Vector2i(rx, y))
		if tiles.has(rk):
			tiles[rk]["terrain"] = "river"
		river_x = rx

	# 2. Define HQ spawn hexes
	var hq0 := Vector2i(1, mid_y)
	var hq1 := Vector2i(width - 2, mid_y)
	tiles[HexMath.key(hq0)]["terrain"] = "clearing"
	tiles[HexMath.key(hq1)]["terrain"] = "clearing"

	# 3. Guarantee fair starter resource rings around both HQs (modest yield-1 backyard nodes; contested mid-map stays yield 2-3!)
	var starter_offsets := [
		[Vector2i(1, -1), "manpower", 1],
		[Vector2i(1, 1), "alloy", 1],
		[Vector2i(0, -2), "juice", 1],
		[Vector2i(0, 2), "resin", 1],
	]
	for item in starter_offsets:
		var off: Vector2i = item[0]
		var rtype: String = item[1]
		var ryield: int = item[2]
		var p0 := Vector2i(clampi(hq0.x + off.x, 0, width - 1), clampi(hq0.y + off.y, 0, height - 1))
		var p1 := Vector2i(clampi(hq1.x - off.x, 0, width - 1), clampi(hq1.y - off.y, 0, height - 1))
		tiles[HexMath.key(p0)]["resource"] = {"type": rtype, "yield": ryield}
		tiles[HexMath.key(p1)]["resource"] = {"type": rtype, "yield": ryield}

	# 4. Place 5 Contested Resin Groves in an exact 180-degree odd-r Central Quincunx:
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

	# 5. Sprinkle mirrored mid-map resource caches
	var res_types := ["manpower", "alloy", "juice", "resin"]
	var extra_nodes := 8
	var placed := 0
	var attempts := 0
	while placed < extra_nodes and attempts < 80:
		attempts += 1
		var rx := rng.randi_range(2, mid_x)
		var ry := rng.randi_range(0, height - 1)
		var p0 := Vector2i(rx, ry)
		var p1 := Vector2i(width - 1 - rx, height - 1 - ry)
		var k0 := HexMath.key(p0)
		var k1 := HexMath.key(p1)
		if p0 == hq0 or p1 == hq1 or tiles[k0]["is_grove"] or not tiles[k0]["resource"].is_empty():
			continue
		var rt: String = res_types[rng.randi() % res_types.size()]
		var yd := rng.randi_range(2, 3)
		tiles[k0]["resource"] = {"type": rt, "yield": yd}
		if k1 != k0 and tiles[k1]["resource"].is_empty():
			tiles[k1]["resource"] = {"type": rt, "yield": yd}
		placed += 1

	# 6. Place Neutral Jungle Enclaves symmetrically on juicy mid-map resource hexes
	var enclave_pairs: int = int(preset["enclaves"]) / 2
	var enclaves_placed := 0
	for k in tiles.keys():
		if enclaves_placed >= enclave_pairs:
			break
		var pos := HexMath.parse_key(k)
		if pos.x < 3 or pos.x >= mid_x:
			continue
		var tile: Dictionary = tiles[k]
		if tile["is_grove"] or tile["resource"].is_empty() or not tile["enclave"].is_empty():
			continue
		if HexMath.distance(pos, hq0) <= 2:
			continue
		var mirror_pos := Vector2i(width - 1 - pos.x, height - 1 - pos.y)
		var mk := HexMath.key(mirror_pos)
		var tpl: Dictionary = NEUTRAL_ENCLAVES[rng.randi() % NEUTRAL_ENCLAVES.size()]
		tiles[k]["enclave"] = tpl.duplicate(true)
		if mk != k and tiles[mk]["enclave"].is_empty():
			tiles[mk]["enclave"] = tpl.duplicate(true)
		enclaves_placed += 1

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


static func _pick_terrain(x: int, y: int, width: int, height: int, rng: RandomNumberGenerator) -> String:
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
