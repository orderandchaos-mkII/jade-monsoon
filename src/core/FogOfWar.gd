class_name FogOfWar
extends RefCounted

## Computes Fog of War visibility, Stealth detection, and sanitized per-player P2P state projections.


# Opt in during long, headless simulations. Terrain and smoke are the only
# tile attributes used by _project_sight. Each source also depends on its
# position, recon strength, flight and radar. Detection always uses live units.
class SightCache:
	var terrain := PackedByteArray()
	var by_source := {}

	func refresh(tiles: Dictionary) -> void:
		var snapshot := PackedByteArray()
		snapshot.resize(tiles.size())
		var i := 0
		for t: Dictionary in tiles.values():
			var kind: String = t.terrain
			var mask := 1 if kind == "canopy" else (2 if kind == "ridge" else 0)
			if not t.get("smoke", {}).is_empty():
				mask += 4
			snapshot[i] = mask
			i += 1
		if snapshot != terrain:
			terrain = snapshot
			by_source.clear()


static func compute_visibility(state: Dictionary, player_idx: int) -> Dictionary:
	# Returns { "visible": Dictionary[key -> max_recon], "detected_armies": Dictionary[army_id -> true] }
	var width: int = int(state["map"]["width"])
	var height: int = int(state["map"]["height"])
	var tiles: Dictionary = state["map"]["tiles"]
	var visible_recon: Dictionary = {}  # tile_key -> highest recon power seeing this tile
	if bool(state.get("reveal_all", false)):
		for k in tiles.keys():
			visible_recon[k] = 6
		var det_all: Dictionary = {}
		for aid in state.get("armies", {}).keys():
			det_all[aid] = true
		return {"visible": visible_recon, "detected_armies": det_all}

	var memo: SightCache = state.get("_sight_cache")
	if memo:
		memo.refresh(tiles)
	var weather := str(state.get("weather", ""))
	var is_squall := (weather == "monsoon_squall")
	var is_ion := (weather == "ion_storm")

	# 1. Gather all vision sources for player_idx (armies + facilities + HQs)
	for army in state["armies"].values():
		if int(army["owner"]) != player_idx:
			continue
		var pos := Vector2i(int(army["x"]), int(army["y"]))
		var best_recon := _army_recon(army, tiles.get(HexMath.key(pos), {}), not is_ion)
		if is_squall:
			best_recon = maxi(1, best_recon - 1)
		var sight_radius := clampi(best_recon, 1, 5)
		var is_fly := MatchEngine.is_flying_army(army)
		var has_rad := (not is_ion) and MatchEngine._army_has_ability_static(army, "radar_array")
		_project_sight(pos, sight_radius, best_recon, width, height, tiles, visible_recon, is_fly, has_rad, memo)

	for k in tiles.keys():
		var tile: Dictionary = tiles[k]
		var fac: Dictionary = tile.get("facility", {})
		if not fac.is_empty() and int(fac.get("owner", -1)) == player_idx:
			var pos := HexMath.parse_key(k)
			var recon := int(fac.get("recon", 2))
			var has_rad_f := facility_radar_active(fac, weather)
			if has_rad_f:
				recon += 2
			if str(tile.get("terrain", "")) == "ridge":
				recon += 1
			if is_squall:
				recon = maxi(1, recon - 1)
			var radius := clampi(recon, 1, 5)
			if has_rad_f and fac.get("scan_round", -1) == state.get("round", 0):
				radius += 1
			_project_sight(pos, radius, recon, width, height, tiles, visible_recon, false, has_rad_f, memo)

	# 2. Check stealth detection on enemy armies
	var detected_armies: Dictionary = {}
	for aid in state["armies"].keys():
		var army: Dictionary = state["armies"][aid]
		if int(army["owner"]) == player_idx:
			detected_armies[aid] = true
			continue
		var pos := Vector2i(int(army["x"]), int(army["y"]))
		var tk := HexMath.key(pos)
		if not visible_recon.has(tk):
			continue
		var tile: Dictionary = tiles.get(tk, {})
		var stealth := _army_stealth(army, tile)
		var detect_power := int(visible_recon[tk])
		# Check adjacent help only if its +2 bonus can change detection.
		if stealth <= 0 or detect_power >= stealth or (
			detect_power + 2 >= stealth and has_adjacent_force(state, player_idx, pos)
		):
			detected_armies[aid] = true

	return {
		"visible": visible_recon,
		"detected_armies": detected_armies,
	}


static func _project_sight(
	origin: Vector2i,
	radius: int,
	recon_power: int,
	width: int,
	height: int,
	tiles: Dictionary,
	out_visible: Dictionary,
	is_flying: bool = false,
	has_radar: bool = false,
	memo: SightCache = null
) -> void:
	if memo:
		var flags := (radius << 2) + int(is_flying) + 2 * int(has_radar)
		var code := Vector4i(origin.x, origin.y, recon_power, flags)
		if not memo.by_source.has(code):
			var projection := {}
			_project_sight(origin, radius, recon_power, width, height, tiles, projection, is_flying, has_radar)
			memo.by_source[code] = projection
		var source: Dictionary = memo.by_source[code]
		for key in source:
			if source[key] > out_visible.get(key, -99):
				out_visible[key] = source[key]
		return

	var orig_tile: Dictionary = tiles.get(HexMath.key(origin), {})
	var orig_ridge: bool = str(orig_tile.get("terrain", "")) == "ridge"
	for pos in HexMath.hexes_in_radius(origin, radius, width, height):
		var dist := HexMath.distance(origin, pos)
		var tk := HexMath.key(pos)
		var tile: Dictionary = tiles.get(tk, {})
		# Ground vision is shadowed behind intervening Highland Ridges and Smoke curtains.
		# Active Radar Arrays penetrate Smoke curtains, while only Flying recon looks over Highland Ridges!
		if dist >= 2 and not is_flying:
			var tgt_ridge: bool = str(tile.get("terrain", "")) == "ridge"
			var lines := HexMath.interior_hex_lines(origin, pos)
			var any_clear := false
			for line in lines:
				var blocked := false
				for hp in line:
					var ht: Dictionary = tiles.get(HexMath.key(hp), {})
					if not has_radar and not ht.get("smoke", {}).is_empty():
						blocked = true
						break
					if str(ht.get("terrain", "")) == "ridge" and not (orig_ridge and tgt_ridge):
						blocked = true
						break
				if not blocked:
					any_clear = true
					break
			if not any_clear:
				continue
		# Dense Canopy and Tactical Smoke dampen long-range spotting beyond range 2
		var effective_recon := recon_power - maxi(0, dist - 2)
		if dist > 1 and (str(tile.get("terrain", "")) == "canopy" or not tile.get("smoke", {}).is_empty()):
			effective_recon -= 1
		if dist == 0:
			effective_recon = maxi(effective_recon, recon_power + 1)
		if dist <= 1 or effective_recon >= 1:
			var prev := int(out_visible.get(tk, -99))
			if effective_recon > prev:
				out_visible[tk] = maxi(1, effective_recon)


static func _army_recon(army: Dictionary, tile: Dictionary, radar_active: bool = true) -> int:
	var best := 1
	for u in army.get("units", []):
		var r := int(u.get("recon", 1))
		if radar_active and _has_ability(u, "radar_array"):
			r += 1
		if r > best:
			best = r
	var hero: Dictionary = army.get("hero", {})
	if not hero.is_empty():
		var hr := int(hero.get("recon", 1))
		if radar_active and _has_ability(hero, "radar_array"):
			hr += 1
		if hr > best:
			best = hr
	if str(tile.get("terrain", "")) == "ridge":
		best += 1
	return best


static func _army_stealth(army: Dictionary, tile: Dictionary) -> int:
	# An army is only as stealthy as its least stealthy member (so tanks don't hide behind 1 scout!)
	if not bool(army.get("stealthed", false)):
		return 0
	var min_s := 99
	for u in army.get("units", []):
		min_s = mini(min_s, int(u.get("stealth", 0)))
	var hero: Dictionary = army.get("hero", {})
	if not hero.is_empty():
		min_s = mini(min_s, int(hero.get("stealth", 0)))
	if min_s == 99 or min_s <= 0:
		return 0
	var terrain_mod := HexMath.terrain_stealth_mod(str(tile.get("terrain", "clearing")))
	var smoke_mod := 2 if not tile.get("smoke", {}).is_empty() else 0
	return maxi(0, min_s + terrain_mod + smoke_mod)


static func has_adjacent_force(state: Dictionary, player_idx: int, pos: Vector2i) -> bool:
	for army in state["armies"].values():
		if int(army["owner"]) == player_idx:
			var ap := Vector2i(int(army["x"]), int(army["y"]))
			if HexMath.distance(ap, pos) <= 1:
				return true
	var board: Dictionary = state["map"]
	for near in HexMath.hexes_in_radius(pos, 1, board.width, board.height):
		var fac: Dictionary = board.tiles[HexMath.key(near)].get("facility", {})
		if fac.get("owner", -1) == player_idx:
			return true
	return false


static func _has_ability(entity: Dictionary, ability: String) -> bool:
	var ab: Array = entity.get("abilities", [])
	return ab.has(ability)


static func facility_radar_active(fac: Dictionary, weather: String) -> bool:
	return weather != "ion_storm" and int(fac.get("disabled_rounds", 0)) <= 0 and _has_ability(fac, "radar_array")


## An active emitter denies ambushes and infiltration out to three hexes.
## A projected board only contains contacts known to the viewer.
static func radar_sources(st: Dictionary, owner: int) -> Array[Vector2i]:
	var sources: Array[Vector2i] = []
	var weather := str(st.get("weather", ""))
	if owner < 0 or weather == "ion_storm":
		return sources
	for army in st.armies.values():
		if army.owner == owner and MatchEngine._army_has_ability_static(army, "radar_array"):
			sources.append(Vector2i(army.x, army.y))
	for key in st.map.tiles:
		var fac: Dictionary = st.map.tiles[key].get("facility", {})
		if fac.get("owner", -1) == owner and facility_radar_active(fac, weather):
			sources.append(HexMath.parse_key(key))
	return sources


static func under_radar(pos: Vector2i, sources: Array[Vector2i]) -> bool:
	for origin in sources:
		if HexMath.distance(origin, pos) <= 3:
			return true
	return false


static func facility_spotted(fac: Dictionary, key: String, visible: Dictionary) -> bool:
	return not fac.is_empty() and visible.has(key) and int(visible[key]) >= int(fac.get("stealth", 0))


static func estimated_enemy_hq(view: Dictionary, player_idx: int) -> Vector2i:
	# Only use a discovered HQ or the nominal starting hex on a public map.
	var board: Dictionary = view["map"]
	for key in board["tiles"]:
		var fac: Dictionary = board["tiles"][key].get("facility", {})
		if fac.get("card_type") == "hq" and int(fac["owner"]) == 1 - player_idx:
			return HexMath.parse_key(key)
	return Vector2i(int(board["width"]) - 2 if player_idx == 0 else 1, int(board["height"]) / 2)


# An uninvolved player must not have to choose the order of the opponent's
# private enclave battles. The engine and the projected list use this order.
static func involved_battles(state: Dictionary, player_idx: int) -> Array:
	var battles := []
	for bat in state.get("contested_battles", []):
		if state.get("reveal_all", false) or player_idx in [bat["attacker_idx"], bat["defender_idx"]]:
			battles.append(bat)
	return battles


static func _project_combat(state: Dictionary, player_idx: int, armies: Dictionary) -> Dictionary:
	var battle: Dictionary = state["combat"]
	if battle.is_empty() or (battle["is_neutral"] and battle["attacker_idx"] != player_idx and not state["reveal_all"]):
		return {}
	var combat := battle.duplicate(true)
	if combat.has("private_reports"):
		combat["phase_log"].append_array(combat["private_reports"][player_idx])
		combat.erase("private_reports")
	if combat["attacker_idx"] != player_idx and not state["reveal_all"]:
		# The defender sees the engaged force, but does not acquire a hidden
		# origin, a map contact, or a link to an undetected army.
		var lead: Dictionary = armies.get(combat["attacker_army_id"], {})
		if lead.is_empty() or HexMath.key(Vector2i(lead["x"], lead["y"])) != combat["from_key"]:
			combat["from_key"] = ""
			combat["attacker_army_id"] = ""
		combat["attacker_army_ids"] = combat["attacker_army_ids"].filter(func(aid): return armies.has(aid))
		for unit in combat["att_front"] + combat["att_back"] + [combat["att_hero"]] + combat["att_lost_entities"]:
			unit.erase("_src_army_id")
			unit.erase("_attack_dist")
	return combat


static func project_for_player(
	state: Dictionary, player_idx: int, include_history := true, orders_only := false
) -> Dictionary:
	# Builds a strictly sanitized PlayerViewState for network transmission (no hidden info leakage!)
	var width: int = int(state["map"]["width"])
	var height: int = int(state["map"]["height"])
	var vis_info := compute_visibility(state, player_idx)
	var visible: Dictionary = vis_info["visible"]
	var detected: Dictionary = vis_info["detected_armies"]
	var explored: Dictionary = state["players"][player_idx]["explored"]

	var enemy_idx := 1 - player_idx
	var spy_active: bool = int(state["players"][player_idx].get("spy_intel_rounds", 0)) > 0
	var supply := MatchEngine.supply_by_player(state)
	var sup0 := supply[0]
	var sup1 := supply[1]
	# The player's public scoring breakdown already counts both sides' groves.
	var income := {} if orders_only else MatchEngine.compute_player_income_breakdown(state, player_idx, sup0, sup1)

	# Project armies before objectives to keep contacts hidden by stealth
	# out of the Grove overlays as well as the units layer.
	var view_armies := {}
	for aid in detected:
		var army: Dictionary = state["armies"][aid].duplicate(true)
		if army["owner"] != player_idx and not visible.has(army.get("committed_to", "")):
			army["committed_to"] = ""
		view_armies[aid] = army

	var view_contested := []
	for bat in involved_battles(state, player_idx):
		var copy: Dictionary = bat.duplicate(true)
		copy["attacker_army_ids"] = []
		copy["from_keys"] = {}
		for aid in bat["attacker_army_ids"]:
			if detected.has(aid):
				copy["attacker_army_ids"].append(aid)
				copy["from_keys"][aid] = bat["from_keys"][aid]
		view_contested.append(copy)

	# Sanitize tiles
	var view_tiles: Dictionary = {}
	var known := {"armies": view_armies, "contested_battles": view_contested, "map": {"tiles": view_tiles}}
	for k in state["map"]["tiles"].keys():
		var t: Dictionary = state["map"]["tiles"][k]
		var is_vis := visible.has(k)
		var is_exp := explored.has(k) or is_vis
		if not is_exp:
			view_tiles[k] = {
				"x": t["x"],
				"y": t["y"],
				"fog": "unexplored",
				"terrain": "unknown",
				"resource": {},
				"is_grove": t["is_grove"], # Orbital scans show Resonance Groves!
				"owner": -1,
				"grove_scoring_owner": -1,
				"grove_contested": false,
				"facility": {},
				"enclave": {},
				"smoke": {},
			}
		else:
			var fac_copy: Dictionary = {}
			var raw_fac: Dictionary = t.get("facility", {})
			if not raw_fac.is_empty():
				var fac_owner := int(raw_fac.get("owner", -1))
				var see_fac := fac_owner == player_idx or facility_spotted(raw_fac, k, visible)
				if see_fac or (fac_owner != player_idx and str(raw_fac.get("card_type", "")) == "hq" and is_exp):
					fac_copy = raw_fac.duplicate(true)
			var enclave_copy: Dictionary = {}
			if is_vis and not t.get("enclave", {}).is_empty():
				enclave_copy = t["enclave"].duplicate(true)
			view_tiles[k] = {
				"x": t["x"],
				"y": t["y"],
				"fog": "visible" if is_vis else "explored",
				"terrain": t["terrain"] if is_vis else explored[k],
				"resource": t["resource"].duplicate(true),
				"is_grove": t["is_grove"],
				"owner": t["owner"] if is_vis else -1,
				"grove_scoring_owner": -1,
				"grove_contested": false,
				"facility": fac_copy,
				"enclave": enclave_copy,
				"smoke": t.get("smoke", {}).duplicate(true) if is_vis else {},
			}
			if is_vis and t["is_grove"]:
				var owner := MatchEngine.compute_grove_scoring_owner(known, k, sup0, sup1)
				view_tiles[k]["owner"] = owner
				view_tiles[k]["grove_scoring_owner"] = owner
				view_tiles[k]["grove_contested"] = MatchEngine.is_grove_contested(known, k)

	# Sanitize players
	var view_players: Array = []
	for i in range(state["players"].size()):
		var p: Dictionary = state["players"][i]
		if orders_only:
			# Skirmish scoring reads the same projected board. It needs neither
			# an income breakdown nor a second copy of the player's cards.
			var side := {"primary_faction": p.primary_faction, "vp": p.vp}
			if i == player_idx:
				side.hq_key = p.hq_key
				side.resources = p.resources.duplicate()
				side.hand_limit = MatchEngine.effective_hand_limit(state, player_idx)
			view_players.append(side)
		elif i == player_idx:
			# Exclude the hidden deck before copying the player's nested card data.
			var self_copy := p.duplicate()
			self_copy.erase("deck")
			self_copy = self_copy.duplicate(true)
			self_copy["hand_limit"] = MatchEngine.effective_hand_limit(state, player_idx)
			self_copy["deck_count"] = p["deck"].size()
			self_copy["income"] = income
			self_copy["vp_per_round"] = income.vp_per_round
			self_copy["groves_held"] = income.groves_held
			view_players.append(self_copy)
		else:
			var opp := {
				"index": i,
				"name": p["name"],
				"primary_faction": p["primary_faction"],
				"factions": p["factions"].duplicate(),
				"vp": p["vp"],
				"vp_per_round": maxi(0, income.opp_groves_held - income.groves_held),
				"groves_held": income.opp_groves_held,
				"hand_limit": p["hand_limit"],
				"hand_count": p["hand"].size(),
				"deck_count": p["deck"].size(),
				"hq_alive": p["hq_alive"],
				"clock_seconds": p["clock_seconds"],
				"bid_submitted": p["bid_submitted"],
				"resources": p["resources"].duplicate(true) if spy_active else {},
				"hand": p["hand"].duplicate(true) if spy_active else [],
				"intel_revealed": spy_active,
			}
			view_players.append(opp)

	# Sanitize initiative info
	var init_copy: Dictionary = state["initiative"].duplicate(true)
	# Publish dice rolls, never the opponent's private resource breakdown,
	# including when a forfeit or timeout ends the match mid-bid.
	init_copy["bids"].erase(enemy_idx)

	var view := {
		"viewer": player_idx,
		"round": state["round"],
		"max_rounds": state["map"]["max_rounds"],
		"vp_target": state["map"]["vp_target"],
		"phase": state["phase"],
		"order_phase": state.get("order_phase", ""),
		"order_id": state.get("order_id", 0),
		"last_passer": state.get("last_passer", -1),
		"active_player": state["active_player"],
		"winner": state["winner"],
		"win_type": str(state.get("win_type", "")),
		"win_reason": state["win_reason"],
		"map": {
			"preset": state["map"]["preset"],
			"width": width,
			"height": height,
			"vp_target": state["map"]["vp_target"],
			"max_rounds": state["map"]["max_rounds"],
			"tiles": view_tiles,
		},
		"armies": view_armies,
		"players": view_players,
		"initiative": init_copy,
		"contested_battles": view_contested,
		"combat": _project_combat(state, player_idx, view_armies),
		"recent_events": state["events_by_player"][player_idx].duplicate(true) if include_history else [],
		"log": state["logs_by_player"][player_idx].duplicate() if include_history else [],
		"weather": str(state.get("weather", "")),
		"weather_rounds": int(state.get("weather_rounds", 0)),
		"visible_keys": visible,
		"spy_intel_rounds": int(state["players"][player_idx].get("spy_intel_rounds", 0)),
		"enemy_idx": enemy_idx,
	}
	# Supply is already computed for scoring. Reuse the acting side's result
	# for this decision without adding any data to the network payload.
	if not include_history:
		view["supplied_keys"] = sup0 if player_idx == 0 else sup1
	return view
