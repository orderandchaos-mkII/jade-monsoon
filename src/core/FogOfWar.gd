class_name FogOfWar
extends RefCounted

## Computes Fog of War visibility, Stealth detection, and sanitized per-player P2P state projections.


static func compute_visibility(state: Dictionary, player_idx: int) -> Dictionary:
	# Returns { "visible": Dictionary[key -> max_recon], "detected_enemies": Dictionary[army_id -> true] }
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
		var has_rad := (not is_ion) and _army_has_radar(army)
		_project_sight(pos, sight_radius, best_recon, width, height, tiles, visible_recon, is_fly, has_rad)

	for k in tiles.keys():
		var tile: Dictionary = tiles[k]
		var fac: Dictionary = tile.get("facility", {})
		if not fac.is_empty() and int(fac.get("owner", -1)) == player_idx:
			var pos := HexMath.parse_key(k)
			var recon := int(fac.get("recon", 2))
			var has_rad_f := (not is_ion) and _has_ability(fac, "radar_array")
			if has_rad_f:
				recon += 2
			if str(tile.get("terrain", "")) == "ridge":
				recon += 1
			if is_squall:
				recon = maxi(1, recon - 1)
			var radius := clampi(recon, 1, 5)
			_project_sight(pos, radius, recon, width, height, tiles, visible_recon, false, has_rad_f)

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
		# Adjacent friendly units always get +2 close-range detection bonus
		if _has_adjacent_friendly(state, player_idx, pos):
			detect_power += 2
		if stealth <= 0 or detect_power >= stealth:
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
	has_radar: bool = false
) -> void:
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


static func _army_has_radar(army: Dictionary) -> bool:
	for u in army.get("units", []):
		if _has_ability(u, "radar_array"):
			return true
	var h: Dictionary = army.get("hero", {})
	return not h.is_empty() and _has_ability(h, "radar_array")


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


static func _has_adjacent_friendly(state: Dictionary, player_idx: int, pos: Vector2i) -> bool:
	for army in state["armies"].values():
		if int(army["owner"]) == player_idx:
			var ap := Vector2i(int(army["x"]), int(army["y"]))
			if HexMath.distance(ap, pos) <= 1:
				return true
	for k in state["map"]["tiles"].keys():
		var fac: Dictionary = state["map"]["tiles"][k].get("facility", {})
		if not fac.is_empty() and int(fac.get("owner", -1)) == player_idx:
			if HexMath.distance(HexMath.parse_key(k), pos) <= 1:
				return true
	return false


static func _has_ability(entity: Dictionary, ability: String) -> bool:
	var ab: Array = entity.get("abilities", [])
	return ab.has(ability)


static func project_for_player(state: Dictionary, player_idx: int) -> Dictionary:
	# Builds a strictly sanitized PlayerViewState for network transmission (no hidden info leakage!)
	var width: int = int(state["map"]["width"])
	var height: int = int(state["map"]["height"])
	var vis_info := compute_visibility(state, player_idx)
	var visible: Dictionary = vis_info["visible"]
	var detected: Dictionary = vis_info["detected_armies"]
	var explored: Dictionary = state["players"][player_idx]["explored"]

	var enemy_idx := 1 - player_idx
	var spy_active: bool = int(state["players"][player_idx].get("spy_intel_rounds", 0)) > 0
	var sup0 := MatchEngine.compute_supplied_hexes_for_state(state, 0)
	var sup1 := MatchEngine.compute_supplied_hexes_for_state(state, 1)
	var inc0 := MatchEngine.compute_player_income_breakdown(state, 0, sup0, sup1)
	var inc1 := MatchEngine.compute_player_income_breakdown(state, 1, sup0, sup1)
	var incomes := [inc0, inc1]

	# Sanitize tiles
	var view_tiles: Dictionary = {}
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
				var fac_stealth := int(raw_fac.get("stealth", 0))
				var see_fac := (fac_owner == player_idx) or (is_vis and (fac_stealth <= 0 or int(visible.get(k, 0)) >= fac_stealth))
				if see_fac or (fac_owner != player_idx and str(raw_fac.get("card_type", "")) == "hq" and is_exp):
					fac_copy = raw_fac.duplicate(true)
			var enclave_copy: Dictionary = {}
			if is_vis and not t.get("enclave", {}).is_empty():
				enclave_copy = t["enclave"].duplicate(true)
			var g_score_own: int = MatchEngine.compute_grove_scoring_owner(state, k, sup0, sup1) if bool(t["is_grove"]) else -1
			var g_contested: bool = MatchEngine.is_grove_contested(state, k) if bool(t["is_grove"]) else false
			view_tiles[k] = {
				"x": t["x"],
				"y": t["y"],
				"fog": "visible" if is_vis else "explored",
				"terrain": t["terrain"],
				"resource": t["resource"].duplicate(true),
				"is_grove": t["is_grove"],
				"owner": g_score_own if bool(t["is_grove"]) else (t["owner"] if is_vis else -1),
				"grove_scoring_owner": g_score_own,
				"grove_contested": g_contested,
				"facility": fac_copy,
				"enclave": enclave_copy,
				"smoke": t.get("smoke", {}).duplicate(true),
			}

	# Sanitize armies
	var view_armies: Dictionary = {}
	for aid in state["armies"].keys():
		if detected.has(aid):
			view_armies[aid] = state["armies"][aid].duplicate(true)

	# Sanitize players
	var view_players: Array = []
	for i in range(state["players"].size()):
		var p: Dictionary = state["players"][i]
		if i == player_idx:
			var self_copy := p.duplicate(true)
			self_copy["deck_count"] = p["deck"].size()
			self_copy["income"] = incomes[i]
			self_copy["vp_per_round"] = int(incomes[i]["vp_per_round"])
			self_copy["groves_held"] = int(incomes[i]["groves_held"])
			self_copy.erase("deck") # Don't even leak future draw order to client
			view_players.append(self_copy)
		else:
			var opp := {
				"index": i,
				"name": p["name"],
				"primary_faction": p["primary_faction"],
				"factions": p["factions"].duplicate(),
				"vp": p["vp"],
				"vp_per_round": int(incomes[i]["vp_per_round"]),
				"groves_held": int(incomes[i]["groves_held"]),
				"ap": p["ap"],
				"max_ap": p["max_ap"],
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
	if state["phase"] == "initiative_bid":
		var safe_bids: Dictionary = {}
		if init_copy.get("bids", {}).has(player_idx):
			safe_bids[player_idx] = init_copy["bids"][player_idx]
		init_copy["bids"] = safe_bids

	# Project Contested Battles visible to player_idx (always visible if player is involved OR hex is visible!)
	var view_contested: Array = []
	for bat in state.get("contested_battles", []):
		var tk: String = str(bat.get("target_key", ""))
		var involved: bool = int(bat.get("attacker_idx", -1)) == player_idx or int(bat.get("defender_idx", -1)) == player_idx
		if involved or visible.has(tk):
			view_contested.append(bat.duplicate(true))
			# Reveal committed attackers participating in a battle defending player owns so they can counter-plan!
			if involved:
				for raw_aid in bat.get("attacker_army_ids", []):
					var aid := str(raw_aid)
					if state["armies"].has(aid) and not view_armies.has(aid):
						view_armies[aid] = state["armies"][aid].duplicate(true)

	# Project Fog-filtered recent board events for smooth visible AI & P2P playback animations!
	var view_events: Array = []
	for ev in state.get("recent_events", []):
		var actor: int = int(ev.get("actor", -1))
		var fk: String = str(ev.get("from_key", ""))
		var tk2: String = str(ev.get("to_key", ""))
		var ev_vis: bool = (actor == player_idx) or visible.has(tk2) or (fk != "" and visible.has(fk)) or str(ev.get("type", "")) == "stage_assault"
		if ev_vis:
			view_events.append(ev.duplicate(true))
		elif actor != player_idx and str(ev.get("type", "")) in ["move", "deploy", "construct"]:
			# Subtle dark-fog radar blip indicator without leaking hidden coordinates!
			view_events.append({
				"seq": int(ev.get("seq", 0)),
				"type": "fog_activity",
				"actor": actor,
				"from_key": "",
				"to_key": "",
				"card_id": "",
				"label": "SENSOR PING: Unseen enemy movement in Fog of War",
			})

	return {
		"viewer": player_idx,
		"round": state["round"],
		"max_rounds": state["map"]["max_rounds"],
		"vp_target": state["map"]["vp_target"],
		"phase": state["phase"],
		"active_player": state["active_player"],
		"turn_order": state["turn_order"].duplicate(),
		"turn_order_pos": state["turn_order_pos"],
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
		"combat": state["combat"].duplicate(true),
		"recent_events": view_events,
		"log": state["log"].slice(maxi(0, state["log"].size() - 60)),
		"weather": str(state.get("weather", "")),
		"weather_rounds": int(state.get("weather_rounds", 0)),
		"visible_keys": visible,
		"spy_intel_rounds": int(state["players"][player_idx].get("spy_intel_rounds", 0)),
		"enemy_idx": enemy_idx,
	}
