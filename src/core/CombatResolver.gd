class_name CombatResolver
extends RefCounted

## Front/Back Row tactical combat engine with Tactical Symbol Dice (Attack Die vs. Defense Die),
## literal 1-to-1 card dice stats (zero hidden scaling), Hero Fate rerolls, and a two-window LIFO Stack:
##   Attack Die:  1,2 = MISS (—)  |  3 = SURGE (◆)  |  4,5 = HIT (✕)     |  6 = CRIT / PIERCE (✦)
##   Defense Die: 1,2 = BLANK (—) |  3 = COUNTER (⚡) |  4,5 = SHIELD (⛨) |  6 = FORTIFY (⛨⚡)


static func roll_tactical_dice(dice_count: int, rng: RandomNumberGenerator, scripted_faces: Array = []) -> Dictionary:
	# Standard 4+ d6 pool used for Initiative Bidding & Covert Ops.
	var n := clampi(dice_count, 1, 12)
	var rolls: Array[int] = []
	var hits := 0
	for i in range(n):
		var face := clampi(int(scripted_faces[i]), 1, 6) if i < scripted_faces.size() else rng.randi_range(1, 6)
		rolls.append(face)
		if face >= 4:
			hits += 1
	return {"dice": n, "rolls": rolls, "hits": hits}


static func attack_face_kind(face: int) -> String:
	if face >= 6:
		return "crit"
	if face >= 4:
		return "hit"
	if face == 3:
		return "surge"
	return "miss"


static func defense_face_kind(face: int) -> String:
	if face >= 6:
		return "fortify"
	if face >= 4:
		return "shield"
	if face == 3:
		return "counter"
	return "blank"


static func summarize_attack_rolls(rolls: Array, surge_active: bool) -> Dictionary:
	var crits := 0
	var std_hits := 0
	var surges := 0
	var misses := 0
	for rv in rolls:
		match attack_face_kind(int(rv)):
			"crit":
				crits += 1
			"hit":
				std_hits += 1
			"surge":
				surges += 1
			_:
				misses += 1
	var surge_hits := surges if surge_active else 0
	var total_hits := crits + std_hits + surge_hits
	return {
		"dice": rolls.size(),
		"rolls": rolls,
		"crits": crits,
		"std_hits": std_hits,
		"surges": surges,
		"surge_hits": surge_hits,
		"misses": misses,
		"hits": total_hits,
	}


static func summarize_defense_rolls(rolls: Array) -> Dictionary:
	var fortifies := 0
	var shields := 0
	var counters := 0
	var blanks := 0
	for rv in rolls:
		match defense_face_kind(int(rv)):
			"fortify":
				fortifies += 1
			"shield":
				shields += 1
			"counter":
				counters += 1
			_:
				blanks += 1
	var total_blocks := fortifies + shields
	var total_counters := fortifies + counters
	return {
		"dice": rolls.size(),
		"rolls": rolls,
		"fortifies": fortifies,
		"shields": shields,
		"counters": counters,
		"blanks": blanks,
		"total_blocks": total_blocks,
		"total_counters": total_counters,
		"hits": total_blocks,
	}


static func roll_attack_dice(dice_count: int, surge_active: bool, rng: RandomNumberGenerator, scripted_faces: Array = []) -> Dictionary:
	var n := clampi(dice_count, 1, 12)
	var rolls: Array[int] = []
	for i in range(n):
		var face := clampi(int(scripted_faces[i]), 1, 6) if i < scripted_faces.size() else rng.randi_range(1, 6)
		rolls.append(face)
	return summarize_attack_rolls(rolls, surge_active)


static func roll_defense_dice(dice_count: int, rng: RandomNumberGenerator, scripted_faces: Array = []) -> Dictionary:
	var n := clampi(dice_count, 1, 12)
	var rolls: Array[int] = []
	for i in range(n):
		var face := clampi(int(scripted_faces[i]), 1, 6) if i < scripted_faces.size() else rng.randi_range(1, 6)
		rolls.append(face)
	return summarize_defense_rolls(rolls)


static func _format_attack_rolls(rolls: Array, surge_active: bool) -> String:
	var out: Array[String] = []
	for rv in rolls:
		match attack_face_kind(int(rv)):
			"crit": out.append("✦CRIT")
			"hit": out.append("✕HIT")
			"surge": out.append("◆SRG+" if surge_active else "◆SRG")
			_: out.append("—")
	return " ".join(out)


static func _format_defense_rolls(rolls: Array) -> String:
	var out: Array[String] = []
	for rv in rolls:
		match defense_face_kind(int(rv)):
			"fortify": out.append("FRT⚡")
			"shield": out.append("SHD")
			"counter": out.append("⚡CTR")
			_: out.append("—")
	return " ".join(out)


static func _pop_scripted_faces(state: Dictionary, key: String) -> Array:
	var sr: Dictionary = state.get("scripted_rolls", {})
	if sr.has(key) and sr[key] is Array and not (sr[key] as Array).is_empty():
		var q: Array = sr[key]
		var next_faces = q.pop_front()
		if next_faces is Array:
			return next_faces
	return []


static func build_formation(units: Array) -> Dictionary:
	# Enforces Front Row > Back Row (excluding Hero).
	var front: Array = []
	var back: Array = []
	var ranged_candidates: Array = []
	var frontline_candidates: Array = []

	for u in units:
		var rng_val := int(u.get("range", 1))
		var sub := str(u.get("subtype", ""))
		if rng_val >= 3 or sub == "artillery" or (rng_val == 2 and int(u.get("defense", 3)) <= 3):
			ranged_candidates.append(u)
		else:
			frontline_candidates.append(u)

	var max_back := maxi(0, (units.size() - 1) / 2)
	for u in ranged_candidates:
		if back.size() < max_back:
			back.append(u)
		else:
			front.append(u)
	for u in frontline_candidates:
		front.append(u)

	while back.size() >= front.size() and not back.is_empty():
		front.append(back.pop_back())

	return {"front": front, "back": back}


static func effective_command_rating(_owner_player: Dictionary, _hero: Dictionary, _has_base: bool) -> int:
	# Under 1-Unit-Per-Tile (1UPT), coordinating attacks from up to 6 adjacent hexes is tactical flanking, never overstacking.
	return 6


static func start_combat(
	state: Dictionary,
	attacker_idx: int,
	defender_idx: int,
	attacker_army_ids: Array,
	target_key: String,
	from_keys: Dictionary,
	_rng: RandomNumberGenerator
) -> Dictionary:
	var tile: Dictionary = state["map"]["tiles"][target_key]
	var terrain := str(tile.get("terrain", "clearing"))

	# Aggregate all converging attacking armies committed to this battle (preserving each unit's source hex for 1UPT)!
	var att_units: Array = []
	var att_hero: Dictionary = {}
	var any_stealthed := false
	var primary_att_id := ""
	var primary_from := target_key
	var valid_att_ids: Array[String] = []
	var tpos_c := HexMath.parse_key(target_key)
	var min_att_dist := 99
	var all_att_flying := true

	for raw_aid in attacker_army_ids:
		var aid := str(raw_aid)
		if not state["armies"].has(aid):
			continue
		var a: Dictionary = state["armies"][aid]
		if int(a["owner"]) != attacker_idx:
			continue
		valid_att_ids.append(aid)
		if not MatchEngine.is_flying_army(a):
			all_att_flying = false
		var fk_a := str(from_keys.get(aid, HexMath.key(Vector2i(int(a["x"]), int(a["y"])))))
		var dist_a := HexMath.distance(HexMath.parse_key(fk_a), tpos_c)
		min_att_dist = mini(min_att_dist, dist_a)
		if primary_att_id == "":
			primary_att_id = aid
			primary_from = fk_a
		for u in a.get("units", []):
			var uc: Dictionary = u.duplicate(true)
			uc["_src_army_id"] = aid
			uc["_attack_dist"] = dist_a
			att_units.append(uc)
		if att_hero.is_empty() and not a.get("hero", {}).is_empty():
			att_hero = a["hero"].duplicate(true)
			att_hero["_src_army_id"] = aid
			att_hero["_attack_dist"] = dist_a
		if bool(a.get("stealthed", false)):
			any_stealthed = true

	# Gather defender forces currently holding target_key (including any reinforcements!)
	var def_army_id := ""
	var def_units: Array = []
	var def_hero: Dictionary = {}
	var def_facility: Dictionary = {}
	var is_neutral := false

	for aid in state["armies"].keys():
		var a: Dictionary = state["armies"][aid]
		if int(a["owner"]) == defender_idx and HexMath.key(Vector2i(int(a["x"]), int(a["y"]))) == target_key:
			def_army_id = aid
			def_units = a["units"].duplicate(true)
			def_hero = a.get("hero", {}).duplicate(true)
			break

	if not tile.get("facility", {}).is_empty() and int(tile["facility"].get("owner", -1)) == defender_idx:
		def_facility = tile["facility"].duplicate(true)
		def_units.append(def_facility)

	if defender_idx == -1 and not tile.get("enclave", {}).is_empty():
		is_neutral = true
		def_units.append(tile["enclave"]["unit"].duplicate(true))

	var att_form := build_formation(att_units)
	var def_form := build_formation(def_units)

	var att_cr := effective_command_rating(state["players"][attacker_idx], att_hero, false)
	var def_cr := 6
	if not is_neutral:
		def_cr = effective_command_rating(state["players"][defender_idx], def_hero, not def_facility.is_empty())

	var att_overstack := 0
	var def_overstack := 0

	var att_fate := int(att_hero.get("fate", 0))
	var def_fate := int(def_hero.get("fate", 0))
	if not def_facility.is_empty():
		def_fate += int(def_facility.get("fate", 0))

	var def_direct_range := 0
	var def_indirect_range := 0
	for du in def_units:
		if MatchEngine.is_indirect_artillery_unit(du):
			def_indirect_range = maxi(def_indirect_range, int(du.get("range", 1)))
		else:
			def_direct_range = maxi(def_direct_range, int(du.get("range", 1)))
	if not def_hero.is_empty():
		if MatchEngine.is_indirect_artillery_unit(def_hero):
			def_indirect_range = maxi(def_indirect_range, int(def_hero.get("range", 1)))
		else:
			def_direct_range = maxi(def_direct_range, int(def_hero.get("range", 1)))
	var def_max_range := maxi(1, maxi(def_direct_range, def_indirect_range))
	if min_att_dist == 99:
		min_att_dist = 1
	var def_can_return_direct: bool = def_direct_range >= min_att_dist
	var def_can_return_indirect: bool = (not all_att_flying) and def_indirect_range >= min_att_dist and min_att_dist >= MatchEngine.ARTILLERY_MIN_RANGE
	var def_outranged: bool = not (def_can_return_direct or def_can_return_indirect)

	var combat := {
		"active": true,
		"stage": "pre_combat",  # "pre_combat" -> "post_roll" -> "resolved"
		"attacker_idx": attacker_idx,
		"defender_idx": defender_idx,
		"is_neutral": is_neutral,
		"min_att_dist": min_att_dist,
		"def_max_range": def_max_range,
		"def_outranged": def_outranged,
		"attacker_army_id": primary_att_id,
		"attacker_army_ids": valid_att_ids,
		"defender_army_id": def_army_id,
		"from_key": primary_from,
		"target_key": target_key,
		"terrain": terrain,
		"attacker_stealthed": any_stealthed,
		"att_front": att_form["front"],
		"att_back": att_form["back"],
		"att_hero": att_hero,
		"att_cr": att_cr,
		"att_overstack": att_overstack,
		"att_fate": att_fate,
		"def_front": def_form["front"],
		"def_back": def_form["back"],
		"def_hero": def_hero,
		"def_facility_id": str(def_facility.get("instance_id", "")),
		"def_cr": def_cr,
		"def_overstack": def_overstack,
		"def_fate": def_fate,
		"att_roll": {},
		"def_roll": {},
		"att_reroll_indices": [],
		"def_reroll_indices": [],
		"att_bonus_dice": 0,
		"def_bonus_dice": 0,
		"att_bonus_damage": 0,
		"def_bonus_damage": 0,
		"def_cancel_hits": 0,
		"att_cancel_hits": 0,
		"att_force_sniper": false,
		"def_force_sniper": false,
		"defoliated": false,
		"terraformed_terrain": "",
		"withdrawn_side": "",
		"bounty_side": "",
		"tactics_played": [],
		"stack": [],          # LIFO Combat Stack: top item is stack[stack.size() - 1]
		"resolved_stack": [], # Structured resolution & counter history for the current battle
		"stack_seq": 0,
		"phase_log": [
			"ENGAGEMENT at [%s] (%s): Review armies & dice pools, play Pre-Combat cards, or Roll Dice." % [target_key, terrain.to_upper()]
		],
		"awaiting_priority": "",  # "defender", "attacker", or ""
		"defender_passed": false,
		"attacker_passed": false,
		"tentative_att_damage": 0,
		"tentative_def_damage": 0,
		"dmg_breakdown": {},
		"att_lost_entities": [],
		"def_lost_entities": [],
		"last_event_summary": "",
		"last_event_side": "",
		"resolved": false,
		"attacker_won": false,
	}

	_recompute_preview_stats(state, combat)
	return combat


static func _recompute_preview_stats(state: Dictionary, combat: Dictionary) -> void:
	var att_all: Array = combat["att_front"] + combat["att_back"]
	var def_all: Array = combat["def_front"] + combat["def_back"]
	combat["att_cr"] = effective_command_rating(state["players"][int(combat["attacker_idx"])], combat["att_hero"], false)
	if not bool(combat["is_neutral"]):
		combat["def_cr"] = effective_command_rating(state["players"][int(combat["defender_idx"])], combat["def_hero"], str(combat["def_facility_id"]) != "")
	combat["att_overstack"] = 0
	combat["def_overstack"] = 0
	var is_flank_assault: bool = combat.get("attacker_army_ids", []).size() >= 2
	var river_att: bool = str(combat["terrain"]) == "river" and _player_hq_has(state, int(combat["attacker_idx"]), "river_mastery")
	var river_def: bool = (not bool(combat["is_neutral"])) and str(combat["terrain"]) == "river" and _player_hq_has(state, int(combat["defender_idx"]), "river_mastery")
	var radar_jammed: bool = bool(combat["attacker_stealthed"]) and (not bool(combat["is_neutral"])) and _defender_has_radar_cover(state, int(combat["defender_idx"]), str(combat["target_key"]))
	var eff_stealthed: bool = bool(combat["attacker_stealthed"]) and not radar_jammed
	combat["att_stats"] = _compute_side_power(
		combat["att_front"], combat["att_back"], combat["att_hero"],
		0, str(combat["terrain"]), false,
		eff_stealthed, int(combat["att_bonus_dice"]) + (1 if river_att else 0),
		is_flank_assault
	)
	combat["att_stats"]["radar_jammed"] = radar_jammed
	if not bool(combat["att_stats"].get("surge_active", false)) and (is_flank_assault or att_all.size() >= 2) and _player_hq_has(state, int(combat["attacker_idx"]), "command_aura"):
		combat["att_stats"]["surge_active"] = true
		combat["att_stats"]["surge_reason"] = "SOLARI DISCIPLINE"
	combat["def_stats"] = _compute_side_power(
		combat["def_front"], combat["def_back"], combat["def_hero"],
		0, str(combat["terrain"]), true,
		false, int(combat["def_bonus_dice"]) + (1 if river_def else 0),
		false
	)
	# Cross-force keyword interactions: suppress reduces enemy dice if they field a back row; anti_air locks +1 hit vs airlift!
	if bool(combat["att_stats"].get("has_suppress", false)) and not combat["def_back"].is_empty():
		combat["def_stats"]["def_dice"] = maxi(1, int(combat["def_stats"]["def_dice"]) - 1)
	if bool(combat["def_stats"].get("has_suppress", false)) and not combat["att_back"].is_empty():
		combat["att_stats"]["atk_dice"] = maxi(1, int(combat["att_stats"]["atk_dice"]) - 1)
	combat["att_stats"]["aa_hits"] = 1 if (bool(combat["att_stats"].get("has_anti_air", false)) and bool(combat["def_stats"].get("has_airlift", false))) else 0
	combat["def_stats"]["aa_hits"] = 1 if (bool(combat["def_stats"].get("has_anti_air", false)) and bool(combat["att_stats"].get("has_airlift", false))) else 0
	combat["att_stats"]["siege_hits"] = 2 if (bool(combat["att_stats"].get("has_siege", false)) and str(combat.get("def_facility_id", "")) != "") else 0
	# True Anti-Armor RPS counter: Siege breachers & Artillery Barrage lock +2 piercing CRIT (and bypass Heavy Armor reduction!)
	var att_has_ap: bool = bool(combat["att_stats"].get("has_siege", false)) or int(combat["att_stats"].get("barrage_bonus", 0)) > 0
	var def_has_ap: bool = bool(combat["def_stats"].get("has_siege", false)) or int(combat["def_stats"].get("barrage_bonus", 0)) > 0
	combat["att_stats"]["ap_hits"] = 2 if (att_has_ap and bool(combat["def_stats"].get("has_heavy", false))) else 0
	combat["def_stats"]["ap_hits"] = 2 if (def_has_ap and bool(combat["att_stats"].get("has_heavy", false))) else 0
	if bool(combat.get("att_force_sniper", false)):
		combat["att_stats"]["has_sniper"] = true
	if bool(combat.get("def_force_sniper", false)):
		combat["def_stats"]["has_sniper"] = true


static func _defender_has_radar_cover(state: Dictionary, pidx: int, target_key: String) -> bool:
	if pidx < 0 or str(state.get("weather", "")) == "weather_ion":
		return false
	var tpos := HexMath.parse_key(target_key)
	for a in state.get("armies", {}).values():
		if int(a.get("owner", -1)) != pidx:
			continue
		if HexMath.distance(Vector2i(int(a["x"]), int(a["y"])), tpos) > 3:
			continue
		for u in a.get("units", []):
			if _has_ability(u, "radar_array"):
				return true
		var h: Dictionary = a.get("hero", {})
		if not h.is_empty() and _has_ability(h, "radar_array"):
			return true
	for k in state.get("map", {}).get("tiles", {}).keys():
		var fac: Dictionary = state["map"]["tiles"][k].get("facility", {})
		if fac.is_empty() or int(fac.get("owner", -1)) != pidx:
			continue
		if _has_ability(fac, "radar_array") and HexMath.distance(HexMath.parse_key(k), tpos) <= 3:
			return true
	return false


static func _player_hq_has(state: Dictionary, pidx: int, ab: String) -> bool:
	if pidx < 0 or pidx >= state["players"].size():
		return false
	var hq_k := str(state["players"][pidx].get("hq_key", ""))
	if not state["map"]["tiles"].has(hq_k):
		return false
	var fac: Dictionary = state["map"]["tiles"][hq_k].get("facility", {})
	return (not fac.is_empty()) and int(fac.get("owner", -1)) == pidx and _has_ability(fac, ab)


static func _has_combined_arms(units: Array) -> bool:
	var subtypes: Dictionary = {}
	for u in units:
		subtypes[str(u.get("subtype", ""))] = true
	return subtypes.size() >= 2


static func _short_source_name(full_name: String) -> String:
	var clean := full_name.to_upper().replace("'", "")
	var parts := clean.split(" ", false)
	if parts.is_empty():
		return "UNIT"
	if parts.size() == 1:
		return parts[0].substr(0, 10)
	var last := parts[parts.size() - 1]
	if last.length() >= 4 and last.length() <= 11:
		return last
	return parts[0].substr(0, 10)


static func _compute_side_power(
	front: Array,
	back: Array,
	hero: Dictionary,
	overstack: int,
	terrain: String,
	is_defender: bool,
	was_stealthed: bool,
	bonus_dice: int,
	is_flanking: bool = false
) -> Dictionary:
	# Literal 1-to-1 additive Tactical Symbol Dice pool — ZERO hidden multipliers or division!
	var all_units: Array = []
	all_units.append_array(front)
	all_units.append_array(back)

	var combined := _has_combined_arms(all_units)
	var atk_pool := 0
	var def_pool := 0
	var ambush_bonus := 0
	var barrage_bonus := 0
	var flank_dice := 0
	var has_defoliate := false
	var has_sniper := false
	var has_breakthrough := false
	var has_heavy := false
	var has_anti_air := false
	var has_airlift := false
	var has_siege := false
	var has_suppress := false
	var has_pillage := false
	var apex_hits := 0
	var surge_active := false
	var surge_reason := ""

	var atk_sources: Array = []
	var def_sources: Array = []
	var combined_bonus_added := false
	var ambush_bonus_added := false
	var barrage_bonus_added := false

	for u in front:
		var uname := str(u.get("name", "UNIT"))
		var a := maxi(1, int(u.get("attack", 1)) - overstack)
		var d := maxi(1, int(u.get("defense", 1)) - overstack)
		atk_pool += a
		def_pool += d
		atk_sources.append({"label": uname, "short": _short_source_name(uname), "dice": a, "kind": "unit"})
		def_sources.append({"label": uname, "short": _short_source_name(uname), "dice": d, "kind": "unit"})

		if int(u.get("tier", 1)) >= 3 and str(u.get("card_type", "")) == "unit":
			apex_hits += 1
		if combined and _has_ability(u, "combined_arms"):
			surge_active = true
			if surge_reason == "":
				surge_reason = "COMBINED ARMS"
			if not combined_bonus_added:
				combined_bonus_added = true
				atk_pool += 1
				atk_sources.append({"label": "Combined Arms", "short": "COMBINED", "dice": 1, "kind": "bonus"})
		if was_stealthed and _has_ability(u, "stealth_strike"):
			surge_active = true
			if surge_reason == "":
				surge_reason = "AMBUSH"
			if not ambush_bonus_added:
				ambush_bonus_added = true
				ambush_bonus = 1
				atk_pool += 1
				atk_sources.append({"label": "Ambush Strike", "short": "AMBUSH", "dice": 1, "kind": "bonus"})
		if _has_ability(u, "artillery_barrage"):
			surge_active = true
			if surge_reason == "":
				surge_reason = "BARRAGE"
			if not barrage_bonus_added:
				barrage_bonus_added = true
				barrage_bonus = 1
				atk_pool += 1
				atk_sources.append({"label": "Artillery Barrage", "short": "BARRAGE", "dice": 1, "kind": "bonus"})
		if _has_ability(u, "defoliate"):
			has_defoliate = true
		if _has_ability(u, "sniper"):
			has_sniper = true
		if _has_ability(u, "breakthrough"):
			has_breakthrough = true
		if _has_ability(u, "heavy_armor"):
			has_heavy = true
		if _has_ability(u, "anti_air"):
			has_anti_air = true
		if _has_ability(u, "airlift") and not (str(u.get("card_type", "")) in ["hq", "facility"]):
			has_airlift = true
		if _has_ability(u, "siege"):
			has_siege = true
		if _has_ability(u, "suppress"):
			has_suppress = true
			surge_active = true
			if surge_reason == "":
				surge_reason = "SUPPRESS"
		if _has_ability(u, "pillage"):
			has_pillage = true
		if is_flanking and _has_ability(u, "flanker"):
			flank_dice = 2
			surge_active = true
			if surge_reason == "":
				surge_reason = "FLANKER"

	for u in back:
		var uname2 := str(u.get("name", "UNIT"))
		var rng_stat := int(u.get("range", 1))
		if rng_stat >= 2:
			var a2 := maxi(1, int(u.get("attack", 1)) - overstack)
			atk_pool += a2
			atk_sources.append({"label": uname2 + " (Back)", "short": _short_source_name(uname2), "dice": a2, "kind": "back"})
		if int(u.get("tier", 1)) >= 3 and str(u.get("card_type", "")) == "unit":
			apex_hits += 1
		if combined and rng_stat >= 2 and _has_ability(u, "combined_arms"):
			surge_active = true
			if surge_reason == "":
				surge_reason = "COMBINED ARMS"
			if not combined_bonus_added:
				combined_bonus_added = true
				atk_pool += 1
				atk_sources.append({"label": "Combined Arms", "short": "COMBINED", "dice": 1, "kind": "bonus"})
		if _has_ability(u, "artillery_barrage"):
			surge_active = true
			if surge_reason == "":
				surge_reason = "BARRAGE"
			if not barrage_bonus_added:
				barrage_bonus_added = true
				barrage_bonus = 1
				atk_pool += 1
				atk_sources.append({"label": "Artillery Barrage", "short": "BARRAGE", "dice": 1, "kind": "bonus"})
		if _has_ability(u, "defoliate"):
			has_defoliate = true
		if _has_ability(u, "sniper"):
			has_sniper = true
		if _has_ability(u, "anti_air"):
			has_anti_air = true
		if _has_ability(u, "airlift") and not (str(u.get("card_type", "")) in ["hq", "facility"]):
			has_airlift = true
		if _has_ability(u, "siege"):
			has_siege = true
		if _has_ability(u, "suppress"):
			has_suppress = true
			surge_active = true
			if surge_reason == "":
				surge_reason = "SUPPRESS"
		if _has_ability(u, "pillage"):
			has_pillage = true

	if not hero.is_empty():
		var hname := str(hero.get("name", "HERO"))
		var ha := maxi(1, int(hero.get("attack", 1)))
		var hd := maxi(1, int(hero.get("defense", 1)))
		atk_pool += ha
		def_pool += hd
		atk_sources.append({"label": hname, "short": _short_source_name(hname), "dice": ha, "kind": "hero"})
		def_sources.append({"label": hname, "short": _short_source_name(hname), "dice": hd, "kind": "hero"})
		surge_active = true
		if surge_reason == "":
			surge_reason = "HERO COMMAND"
		if _has_ability(hero, "sniper"):
			has_sniper = true
		if _has_ability(hero, "breakthrough"):
			has_breakthrough = true
		if _has_ability(hero, "anti_air"):
			has_anti_air = true
		if _has_ability(hero, "airlift"):
			has_airlift = true
		if _has_ability(hero, "siege"):
			has_siege = true
		if _has_ability(hero, "suppress"):
			has_suppress = true
		if _has_ability(hero, "pillage"):
			has_pillage = true
		if is_flanking and _has_ability(hero, "flanker"):
			flank_dice = 2

	if flank_dice > 0:
		atk_pool += flank_dice
		atk_sources.append({"label": "Pincer Flank", "short": "FLANK", "dice": flank_dice, "kind": "bonus"})

	if is_defender:
		var cover_mod := HexMath.terrain_defense_mod(terrain)
		if cover_mod > 0:
			def_pool += cover_mod
			def_sources.append({"label": terrain.capitalize() + " Cover", "short": terrain.to_upper(), "dice": cover_mod, "kind": "cover"})
	elif terrain == "clearing":
		for u in front:
			if str(u.get("subtype", "")) == "armor":
				atk_pool += 1
				atk_sources.append({"label": "Open Ground Armor", "short": "CHARGE", "dice": 1, "kind": "bonus"})
				break

	if bonus_dice > 0:
		if is_defender:
			def_pool += bonus_dice
			def_sources.append({"label": "Tactic Bonus", "short": "TACTIC", "dice": bonus_dice, "kind": "bonus"})
		else:
			atk_pool += bonus_dice
			atk_sources.append({"label": "Tactic Bonus", "short": "TACTIC", "dice": bonus_dice, "kind": "bonus"})

	var final_atk := clampi(atk_pool, 1, 12)
	var final_def := clampi(def_pool, 1, 12)

	return {
		"atk_dice": final_atk,
		"def_dice": final_def,
		"atk_raw_sum": atk_pool,
		"def_raw_sum": def_pool,
		"atk_capped": atk_pool > 12,
		"def_capped": def_pool > 12,
		"atk_sources": atk_sources,
		"def_sources": def_sources,
		"surge_active": surge_active,
		"surge_reason": surge_reason,
		"ambush_bonus": ambush_bonus,
		"barrage_bonus": barrage_bonus,
		"flank_dice": flank_dice,
		"apex_hits": mini(apex_hits, 2),
		"aa_hits": 0,
		"siege_hits": 0,
		"has_defoliate": has_defoliate,
		"has_sniper": has_sniper,
		"has_breakthrough": has_breakthrough,
		"has_heavy": has_heavy,
		"has_anti_air": has_anti_air,
		"has_airlift": has_airlift,
		"has_siege": has_siege,
		"has_suppress": has_suppress,
		"has_pillage": has_pillage,
	}


static func roll_engagement_volleys(state: Dictionary, combat: Dictionary, rng: RandomNumberGenerator) -> void:
	_recompute_preview_stats(state, combat)
	var att_stats: Dictionary = combat["att_stats"]
	var def_stats: Dictionary = combat["def_stats"]

	if bool(att_stats["has_defoliate"]) and (combat["terrain"] == "canopy" or combat["terrain"] == "spore"):
		combat["defoliated"] = true
		combat["terrain"] = "clearing"
		_recompute_preview_stats(state, combat)
		att_stats = combat["att_stats"]
		def_stats = combat["def_stats"]
		combat["phase_log"].append("DEFOLIATE: Incendiary strike strips cover before engagement!")

	if bool(att_stats.get("radar_jammed", false)):
		combat["phase_log"].append("RADAR LOCK: Defender Radar Array jams enemy Ambush!")
	if int(att_stats["ambush_bonus"]) > 0:
		combat["phase_log"].append("AMBUSH: Stealthed strike adds +%d Attack Die!" % int(att_stats["ambush_bonus"]))
	if int(att_stats["barrage_bonus"]) > 0:
		combat["phase_log"].append("BARRAGE: Artillery support adds +%d Attack Die!" % int(att_stats["barrage_bonus"]))
	if int(att_stats.get("apex_hits", 0)) > 0:
		combat["phase_log"].append("APEX FIREPOWER: Attacker Tier III locks +%d ✦ CRIT!" % int(att_stats["apex_hits"]))
	if int(def_stats.get("apex_hits", 0)) > 0:
		combat["phase_log"].append("APEX FIREPOWER: Defender Tier III locks +%d ⚡ COUNTER!" % int(def_stats["apex_hits"]))
	if int(att_stats.get("aa_hits", 0)) > 0:
		combat["phase_log"].append("FLAK BARRAGE: Attacker Anti-Air locks +1 ✕ HIT vs Airlift!")
	if int(def_stats.get("aa_hits", 0)) > 0:
		combat["phase_log"].append("FLAK BARRAGE: Defender Anti-Air locks +1 ⚡ COUNTER vs Airlift!")
	if int(att_stats.get("siege_hits", 0)) > 0:
		combat["phase_log"].append("BUNKER-BUSTER: Siege locks +2 ✦ CRIT vs Fortification!")
	if int(att_stats.get("ap_hits", 0)) > 0:
		combat["phase_log"].append("ARMOR-PIERCING: Breacher/Barrage locks +%d ✦ CRIT vs Heavy Armor!" % int(att_stats["ap_hits"]))
	if int(def_stats.get("ap_hits", 0)) > 0:
		combat["phase_log"].append("ARMOR-PIERCING: Defender locks +%d ⚡ COUNTER vs Heavy Armor!" % int(def_stats["ap_hits"]))
	if int(att_stats.get("flank_dice", 0)) > 0:
		combat["phase_log"].append("PINCER FLANK: Converging armies add +%d Attack Dice!" % int(att_stats["flank_dice"]))

	var surge_on := bool(att_stats.get("surge_active", false))
	var att_script := _pop_scripted_faces(state, "combat_att")
	var def_script := _pop_scripted_faces(state, "combat_def")
	combat["att_roll"] = roll_attack_dice(int(att_stats["atk_dice"]), surge_on, rng, att_script)
	combat["def_roll"] = roll_defense_dice(int(def_stats["def_dice"]), rng, def_script)
	combat["att_reroll_indices"] = []
	combat["def_reroll_indices"] = []
	combat["stage"] = "post_roll"
	combat["defender_passed"] = false
	combat["attacker_passed"] = false

	_recalc_tentative_damage(combat)
	var att_r_str := _format_attack_rolls(combat["att_roll"].get("rolls", []), surge_on)
	var def_r_str := _format_defense_rolls(combat["def_roll"].get("rolls", []))
	combat["last_event_side"] = "system"
	combat["last_event_summary"] = "SYMBOL DICE ROLLED — DEF TAKES -%d DMG · ATT TAKES -%d DMG" % [
		int(combat["tentative_att_damage"]), int(combat["tentative_def_damage"])
	]
	combat["phase_log"].append(
		"DICE ROLLED: ATT [%s]  vs  DEF [%s]  →  DEF -%d DMG, ATT -%d DMG" % [
			att_r_str, def_r_str,
			int(combat["tentative_att_damage"]), int(combat["tentative_def_damage"])
		]
	)


static func _format_rolls_list(rolls: Array) -> String:
	var out: Array[String] = []
	for rv in rolls:
		out.append(str(int(rv)))
	return ",".join(out)


static func _recalc_tentative_damage(combat: Dictionary) -> void:
	if str(combat.get("stage", "")) == "pre_combat":
		combat["tentative_att_damage"] = 0
		combat["tentative_def_damage"] = 0
		combat["dmg_breakdown"] = {}
		return
	var att_stats: Dictionary = combat.get("att_stats", {})
	var def_stats: Dictionary = combat.get("def_stats", {})
	var att_roll: Dictionary = combat.get("att_roll", {})
	var def_roll: Dictionary = combat.get("def_roll", {})
	var surge_on := bool(att_stats.get("surge_active", false))

	# Re-summarize rolls live so any newly added or rerolled dice stay 100% synced!
	if att_roll.has("rolls"):
		att_roll = summarize_attack_rolls(att_roll["rolls"], surge_on)
		combat["att_roll"] = att_roll
	if def_roll.has("rolls"):
		def_roll = summarize_defense_rolls(def_roll["rolls"])
		combat["def_roll"] = def_roll

	var att_dice_crits := int(att_roll.get("crits", 0))
	var att_dice_std := int(att_roll.get("std_hits", 0))
	var att_dice_surge_hits := int(att_roll.get("surge_hits", 0))
	var att_apex_crits := int(att_stats.get("apex_hits", 0))
	var att_siege_crits := int(att_stats.get("siege_hits", 0))
	var att_ap_crits := int(att_stats.get("ap_hits", 0))
	var att_bonus_hits := int(combat.get("att_bonus_damage", 0)) + int(att_stats.get("aa_hits", 0))

	var total_crits := att_dice_crits + att_apex_crits + att_siege_crits + att_ap_crits
	var total_std_hits := att_dice_std + att_dice_surge_hits + att_bonus_hits

	var def_fortifies := int(def_roll.get("fortifies", 0))
	var def_shields := int(def_roll.get("shields", 0))
	var def_counters_dice := int(def_roll.get("total_counters", 0))
	var def_bonus_counters := int(combat.get("def_bonus_damage", 0)) + int(def_stats.get("apex_hits", 0)) + int(def_stats.get("aa_hits", 0)) + int(def_stats.get("ap_hits", 0))
	var total_counters := def_counters_dice + def_bonus_counters

	# 1. Damage to Defender: FORTIFY blocks Crits first (leftovers block Hits); SHIELDS block standard Hits only!
	var fort_on_crit := mini(def_fortifies, total_crits)
	var rem_crits := total_crits - fort_on_crit
	var fort_left := def_fortifies - fort_on_crit
	var shields_total := def_shields + fort_left
	var blocked_std := mini(shields_total, total_std_hits)
	var rem_std := total_std_hits - blocked_std

	# Heavy Armor absorbs 1 standard Hit from heavy volleys (>=2 unblocked hits, unless Barrage or Siege); CRITS pierce Heavy Armor!
	var def_heavy_red := 0
	if bool(def_stats.get("has_heavy", false)) and int(att_stats.get("barrage_bonus", 0)) == 0 and not bool(att_stats.get("has_siege", false)) and rem_std > 1:
		rem_std -= 1
		def_heavy_red = 1

	# Tactics Ward (cancel_hits) cancels remaining standard Hits first, then Crits!
	var def_cancel := int(combat.get("def_cancel_hits", 0))
	var ward_used_std := mini(def_cancel, rem_std)
	rem_std -= ward_used_std
	var ward_used_crit := mini(def_cancel - ward_used_std, rem_crits)
	rem_crits -= ward_used_crit
	var dmg_to_def := maxi(0, rem_std + rem_crits)

	# 2. Damage to Attacker: Defender ⚡ COUNTER-FIRE (0 return fire when Defender is OUTRANGED by standoff Snipers/Artillery!)
	var def_outranged := bool(combat.get("def_outranged", false))
	var rem_ctr := 0 if def_outranged else total_counters
	var suppress_red := 0
	if not def_outranged and bool(att_stats.get("has_suppress", false)) and rem_ctr > 0:
		rem_ctr -= 1
		suppress_red = 1
	var att_heavy_red := 0
	if not def_outranged and bool(att_stats.get("has_heavy", false)) and int(def_stats.get("barrage_bonus", 0)) == 0 and not bool(att_stats.get("has_siege", false)) and rem_ctr > 1:
		rem_ctr -= 1
		att_heavy_red = 1
	var att_cancel := int(combat.get("att_cancel_hits", 0))
	rem_ctr = maxi(0, rem_ctr - att_cancel)
	var dmg_to_att := rem_ctr

	combat["tentative_att_damage"] = dmg_to_def
	combat["tentative_def_damage"] = dmg_to_att
	combat["dmg_breakdown"] = {
		"att_crits": total_crits,
		"att_std_hits": total_std_hits,
		"att_surge_hits": att_dice_surge_hits,
		"att_bonus_hits": att_bonus_hits,
		"att_total_hits": total_crits + total_std_hits,
		"att_siege": att_siege_crits,
		"def_fortifies": def_fortifies,
		"def_shields": def_shields,
		"def_total_blocks": def_fortifies + def_shields,
		"def_counters": total_counters,
		"def_outranged": def_outranged,
		"min_att_dist": int(combat.get("min_att_dist", 1)),
		"def_max_range": int(combat.get("def_max_range", 1)),
		"def_cancel": def_cancel,
		"def_heavy_reduce": def_heavy_red,
		"unblocked_crits": rem_crits,
		"unblocked_std": rem_std,
		"dmg_to_def": dmg_to_def,
		"att_suppress_reduce": suppress_red,
		"att_cancel": att_cancel,
		"att_heavy_reduce": att_heavy_red,
		"dmg_to_att": dmg_to_att,
		"def_total_hits": def_fortifies + def_shields,
	}


static func get_top_counter_target(combat: Dictionary, caster_side: String = "") -> Dictionary:
	# Returns the top-most uncountered, counterable card on the LIFO Stack.
	# When caster_side is specified, ignores own cards so players are never prompted to counter themselves!
	var stack: Array = combat.get("stack", [])
	for i in range(stack.size() - 1, -1, -1):
		var item: Dictionary = stack[i]
		if str(item.get("kind", "")) == "card" and not bool(item.get("countered", false)) and not bool(item.get("card", {}).get("uncounterable", false)):
			if caster_side != "" and str(item.get("side", "")) == caster_side:
				return {}
			return item
	return {}


static func is_card_playable_in_combat(card: Dictionary, combat: Dictionary, resources: Dictionary, caster_side: String = "") -> bool:
	var ct := str(card.get("card_type", ""))
	if ct != "tactic" and ct != "event":
		return false
	if not _can_afford(resources, card.get("cost", {})):
		return false
	var stage := str(combat.get("stage", "pre_combat"))
	var timing := str(card.get("timing", "post_roll" if ct == "tactic" else "any_stack"))
	match timing:
		"action_op":
			return false
		"counter":
			return not get_top_counter_target(combat, caster_side).is_empty()
		"pre_combat", "action_or_pre":
			return stage == "pre_combat"
		"post_roll":
			return stage == "post_roll"
		"any_stack":
			return stage == "pre_combat" or stage == "post_roll"
		_:
			return stage == "post_roll"


static func _has_uncountered_card_on_stack(combat: Dictionary) -> bool:
	return not get_top_counter_target(combat, "").is_empty()


static func side_can_respond(state: Dictionary, combat: Dictionary, side: String) -> bool:
	var pidx := int(combat["defender_idx"]) if side == "defender" else int(combat["attacker_idx"])
	if pidx < 0:
		return false
	var stage := str(combat.get("stage", "pre_combat"))
	if stage == "post_roll":
		var fate := int(combat["def_fate"]) if side == "defender" else int(combat["att_fate"])
		if fate > 0:
			return true
	var p: Dictionary = state["players"][pidx]
	for card in p["hand"]:
		if is_card_playable_in_combat(card, combat, p["resources"], side):
			return true
	return false


static func describe_card_effect(card: Dictionary) -> String:
	var eff: Dictionary = card.get("effect", {})
	var et := str(eff.get("type", ""))
	match et:
		"reinforce_squad":
			var tok: Dictionary = eff.get("token", {})
			return "REINFORCE: %s (%d/%d/%d)" % [str(tok.get("name", "Squad")), int(tok.get("attack", 3)), int(tok.get("defense", 3)), int(tok.get("hp", 2))]
		"supply_drop":
			var rparts: Array[String] = []
			var cparts: Array[String] = []
			var rdict: Dictionary = eff.get("resources", {})
			for rk in ["manpower", "alloy", "juice", "resin"]:
				if int(rdict.get(rk, 0)) > 0:
					rparts.append("+%d%s" % [int(rdict[rk]), str(ThemePalette.RESOURCE_SHORT.get(rk, rk.substr(0, 2).to_upper()))])
			if int(eff.get("draw", 0)) > 0:
				rparts.append("DRAW %d" % int(eff["draw"]))
			if int(eff.get("heal", 0)) > 0:
				cparts.append("+%d HP" % int(eff["heal"]))
			if int(eff.get("bonus_dice", 0)) > 0:
				cparts.append("+%d ATK DIE" % int(eff["bonus_dice"]))
			if int(eff.get("bonus_def_dice", 0)) > 0:
				cparts.append("+%d DEF DIE" % int(eff["bonus_def_dice"]))
			var base_sd := "0 AP BURST: " + " · ".join(rparts)
			if not cparts.is_empty():
				base_sd += " (COMBAT: " + " · ".join(cparts) + ")"
			return base_sd
		"counter_top":
			var extra := " · +1 FATE" if int(eff.get("fate", 0)) > 0 else ""
			return "COUNTER TOP STACK CARD" + extra
		"hijack_top":
			return "HIJACK TOP STACK CARD (STEAL CONTROL)"
		"withdraw_army":
			return "EXTRACT FORCE · AVOID ALL CASUALTIES"
		"silence_fate":
			var ex_s := ""
			if int(eff.get("cancel", 0)) > 0:
				ex_s = " · CANCEL %d" % int(eff["cancel"])
			elif int(eff.get("dice", 0)) > 0:
				ex_s = " · +%d DEF DICE" % int(eff["dice"])
			return "SILENCE ALL FATE" + ex_s
		"damage_both_front":
			return "THERMITE: +%d DMG BOTH SIDES" % int(eff.get("value", 2))
		"terraform_combat":
			return "OVERGROWTH: CANOPY · +%d DEF DICE" % int(eff.get("dice", 2))
		"bounty_on_win":
			return "IF VICTORY: +2RS · DRAW 1"
		"weather_squall":
			return "WEATHER: GROUND AIRLIFT · -1 RECON (1 RND)"
		"weather_ion":
			return "WEATHER: DISABLE RADAR & DROP-PODS (1 RND)"
		"weather_amber":
			return "WEATHER: +1 ALL COLLECTOR YIELDS (1 RND)"
		"salvage_unit":
			return "SALVAGE DESTROYED UNIT FROM DISCARD"
		"salvage_hero":
			return "MEDEVAC FALLEN HERO FROM DISCARD"
		"reanimate_husk":
			return "REANIMATE DEAD UNIT AS REGEN HUSK"
		"defoliate_barrage":
			return "DEFOLIATE COVER · +%d ATK DICE" % int(eff.get("value", 3))
		"cancel_and_fate":
			return "CANCEL %d HITS · +%d FATE" % [int(eff.get("cancel", 2)), int(eff.get("fate", 1))]
		"cancel_and_heal":
			return "CANCEL %d HITS · HEAL +%d HP" % [int(eff.get("cancel", 2)), int(eff.get("heal", 1))]
		"add_defense_and_cancel":
			return "+%d DEF DICE · CANCEL %d HIT" % [int(eff.get("dice", 2)), int(eff.get("cancel", 1))]
		"rebirth_reinforce":
			return "CANCEL %d · HEAL +%d · SPAWN HUSK" % [int(eff.get("cancel", 2)), int(eff.get("heal", 2))]
		"sniper_strike":
			return "SNIPER · +%d DMG · +%d ATK DICE" % [int(eff.get("impact", 2)), int(eff.get("dice", 2))]
		"add_attack_dice":
			return "+%d ATTACK DICE" % int(eff.get("value", 2))
		"add_defense_dice":
			return "+%d DEFENSE DICE" % int(eff.get("value", 2))
		"cancel_hits":
			return "CANCEL %d INCOMING HITS" % int(eff.get("value", 2))
		"bonus_fate":
			return "+%d HERO FATE" % int(eff.get("value", 2))
		"air_strike":
			return "ORBITAL / AIR STRIKE +%d DMG" % int(eff.get("value", 2))
		_:
			return et.replace("_", " ").to_upper()


static func apply_priority_action(
	state: Dictionary,
	combat: Dictionary,
	side: String,
	choice: String,
	card_index: int,
	_rng: RandomNumberGenerator
) -> Dictionary:
	var pidx := int(combat["defender_idx"]) if side == "defender" else int(combat["attacker_idx"])
	var stage := str(combat.get("stage", "pre_combat"))
	var pname := "NEUTRAL ENCLAVE" if (side == "defender" and bool(combat.get("is_neutral", false))) else str(state["players"][pidx].get("name", side.to_upper())).to_upper()
	var s_tag := "DEF" if side == "defender" else "ATT"

	if choice == "pass":
		if side == "defender":
			combat["defender_passed"] = true
		else:
			combat["attacker_passed"] = true
		combat["last_event_side"] = side
		combat["last_event_summary"] = "%s (%s) PASSED" % [pname, s_tag]
		combat["phase_log"].append("%s (%s) passed priority." % [pname, s_tag])
		return {"ok": true, "pushed_to_stack": false}

	if choice == "fate":
		if stage != "post_roll":
			return {"ok": false, "error": "Hero Fate is spent after engagement dice roll."}
		var fate_key := "def_fate" if side == "defender" else "att_fate"
		if int(combat[fate_key]) <= 0:
			return {"ok": false, "error": "No Fate Points remaining."}
		combat[fate_key] = int(combat[fate_key]) - 1
		combat["stack_seq"] = int(combat.get("stack_seq", 0)) + 1
		var item := {
			"uid": int(combat["stack_seq"]),
			"side": side,
			"player_idx": pidx,
			"kind": "fate",
			"card": {},
			"title": "HERO FATE REROLL",
			"summary": "Reroll up to 3 missed/blank dice",
			"countered": false,
		}
		combat["stack"].append(item)
		combat["defender_passed"] = false
		combat["attacker_passed"] = false
		combat["last_event_side"] = side
		combat["last_event_summary"] = "%s (%s) SPENT HERO FATE (REROLL UP TO 3 MISSES)" % [pname, s_tag]
		combat["phase_log"].append("STACK [+]: %s (%s) committed [HERO FATE]!" % [pname, s_tag])
		return {"ok": true, "pushed_to_stack": true}

	if choice == "tactic" or choice == "event" or choice == "card":
		var p: Dictionary = state["players"][pidx]
		if card_index < 0 or card_index >= p["hand"].size():
			return {"ok": false, "error": "Invalid card index."}
		var card: Dictionary = p["hand"][card_index]
		if not is_card_playable_in_combat(card, combat, p["resources"], side):
			return {"ok": false, "error": "[%s] cannot be played in this combat window or insufficient resources." % str(card.get("name", "Card"))}

		var target_uid := 0
		var target_title := ""
		if str(card.get("timing", "")) == "counter":
			var tgt := get_top_counter_target(combat, side)
			if not tgt.is_empty():
				target_uid = int(tgt.get("uid", 0))
				target_title = str(tgt.get("title", ""))

		var cost: Dictionary = card.get("cost", {})
		for rk in cost.keys():
			p["resources"][rk] = int(p["resources"].get(rk, 0)) - int(cost[rk])
		p["hand"].remove_at(card_index)
		p["discard"].append(card)
		combat["tactics_played"].append({"side": side, "card": str(card["name"])})

		combat["stack_seq"] = int(combat.get("stack_seq", 0)) + 1
		var item := {
			"uid": int(combat["stack_seq"]),
			"side": side,
			"player_idx": pidx,
			"kind": "card",
			"card": card.duplicate(true),
			"title": str(card["name"]).to_upper(),
			"summary": describe_card_effect(card),
			"countered": false,
			"countered_by": "",
			"target_uid": target_uid,
			"target_title": target_title,
		}
		combat["stack"].append(item)
		combat["defender_passed"] = false
		combat["attacker_passed"] = false
		var target_note := (" -> TARGETING [%s]" % target_title) if target_title != "" else ""
		combat["last_event_side"] = side
		combat["last_event_summary"] = "%s (%s) PLAYED [%s] — %s" % [pname, s_tag, str(card["name"]).to_upper(), item["summary"]]
		combat["phase_log"].append("STACK [+]: %s (%s) played [%s] (%s)%s!" % [pname, s_tag, str(card["name"]), item["summary"], target_note])
		return {"ok": true, "pushed_to_stack": true}

	return {"ok": false, "error": "Unknown combat response choice."}


static func resolve_top_of_stack(state: Dictionary, combat: Dictionary, rng: RandomNumberGenerator) -> bool:
	# Resolves the single top-most item (LIFO!) off combat["stack"]. Returns true if an item resolved.
	var stack: Array = combat.get("stack", [])
	if stack.is_empty():
		return false
	var item: Dictionary = stack.pop_back()
	combat["stack"] = stack

	if not combat.has("resolved_stack"):
		combat["resolved_stack"] = []

	if bool(item.get("countered", false)):
		var cby := str(item.get("countered_by", ""))
		combat["resolved_stack"].append({
			"title": str(item.get("title", "CARD")),
			"side": str(item.get("side", "")),
			"card_id": str(item.get("card", {}).get("id", "")),
			"summary": ("COUNTERED BY %s — CANCELLED" % cby.to_upper()) if cby != "" else "COUNTERED — EFFECT CANCELLED",
			"status": "countered",
			"stage": str(combat.get("stage", "pre_combat")),
		})
		combat["phase_log"].append("STACK [X]: [%s] was COUNTERED and fizzles!" % str(item["title"]))
		return true

	var side := str(item["side"])
	var pidx := int(item["player_idx"])
	var stage := str(combat.get("stage", "pre_combat"))

	if str(item["kind"]) == "fate":
		var is_def := (side == "defender")
		var roll_key := "def_roll" if is_def else "att_roll"
		var reroll_key := "def_reroll_indices" if is_def else "att_reroll_indices"
		var surge_on := bool(combat.get("att_stats", {}).get("surge_active", false))
		var r: Dictionary = combat[roll_key]
		var prev_hits := int(r.get("hits", 0))
		var rerolled := 0
		var rerolled_idxs: Array[int] = []
		var fate_script := _pop_scripted_faces(state, "fate_reroll")
		var new_rolls: Array = r.get("rolls", []).duplicate()
		# Pass 1: reroll pure MISS / BLANK faces (1, 2) first; Pass 2: inactive SURGE (3) on attacker if needed
		for i in range(new_rolls.size()):
			var fk := defense_face_kind(int(new_rolls[i])) if is_def else attack_face_kind(int(new_rolls[i]))
			if (fk == "miss" or fk == "blank") and rerolled < 3:
				var nf := clampi(int(fate_script[rerolled]), 1, 6) if rerolled < fate_script.size() else rng.randi_range(1, 6)
				new_rolls[i] = nf
				rerolled_idxs.append(i)
				rerolled += 1
		if not is_def and not surge_on and rerolled < 3:
			for i in range(new_rolls.size()):
				if attack_face_kind(int(new_rolls[i])) == "surge" and not rerolled_idxs.has(i) and rerolled < 3:
					var nf2 := clampi(int(fate_script[rerolled]), 1, 6) if rerolled < fate_script.size() else rng.randi_range(1, 6)
					new_rolls[i] = nf2
					rerolled_idxs.append(i)
					rerolled += 1
		combat[roll_key] = summarize_defense_rolls(new_rolls) if is_def else summarize_attack_rolls(new_rolls, surge_on)
		combat[reroll_key] = rerolled_idxs
		_recalc_tentative_damage(combat)
		var gained := maxi(0, int(combat[roll_key].get("hits", 0)) - prev_hits)
		var fmt_str := _format_defense_rolls(new_rolls) if is_def else _format_attack_rolls(new_rolls, surge_on)
		combat["resolved_stack"].append({
			"title": "HERO FATE REROLL",
			"side": side,
			"card_id": "",
			"summary": "Rerolled %d blanks → [%s]" % [rerolled, fmt_str],
			"status": "resolved",
			"stage": stage,
		})
		combat["last_event_side"] = side
		combat["last_event_summary"] = "HERO FATE (%s): Rerolled %d blanks (+%d) — DEF -%d · ATT -%d" % [
			side.to_upper(), rerolled, gained, int(combat["tentative_att_damage"]), int(combat["tentative_def_damage"])
		]
		combat["phase_log"].append("RESOLVES [HERO FATE] (%s): Rerolled %d blanks → [%s] (DMG Def:-%d / Att:-%d)" % [
			side.to_upper(), rerolled, fmt_str, int(combat["tentative_att_damage"]), int(combat["tentative_def_damage"])
		])
		return true

	var card: Dictionary = item["card"]
	var eff: Dictionary = card.get("effect", {})
	var etype := str(eff.get("type", ""))
	var cname := str(card.get("name", "EVENT"))
	var p: Dictionary = state["players"][pidx]
	var res_status := "resolved"
	var res_summary := str(item.get("summary", describe_card_effect(card)))

	match etype:
		"counter_top":
			var found := false
			for i in range(stack.size() - 1, -1, -1):
				if str(stack[i].get("kind", "")) == "card" and not bool(stack[i].get("countered", false)) and not bool(stack[i].get("card", {}).get("uncounterable", false)):
					stack[i]["countered"] = true
					stack[i]["countered_by"] = cname
					res_status = "counter_hit"
					res_summary = "CANCELLED → %s" % str(stack[i]["title"])
					combat["phase_log"].append("RESOLVES [%s]: COUNTERS [%s] on the Stack!" % [cname, str(stack[i]["title"])])
					found = true
					break
			if not found:
				res_summary = "No counterable card below"
				combat["phase_log"].append("RESOLVES [%s]: No counterable card below." % cname)
			if int(eff.get("fate", 0)) > 0:
				var fk := "def_fate" if side == "defender" else "att_fate"
				combat[fk] = int(combat[fk]) + int(eff["fate"])
				res_summary += " · +%d FATE" % int(eff["fate"])
				combat["phase_log"].append("  -> +%d Hero Fate gained." % int(eff["fate"]))
			combat["stack"] = stack

		"hijack_top":
			var hfound := false
			for i in range(stack.size() - 1, -1, -1):
				if str(stack[i].get("kind", "")) == "card" and not bool(stack[i].get("countered", false)) and not bool(stack[i].get("card", {}).get("uncounterable", false)):
					stack[i]["side"] = side
					stack[i]["player_idx"] = pidx
					res_status = "hijacked"
					res_summary = "STOLE CONTROL → %s" % str(stack[i]["title"])
					combat["phase_log"].append("RESOLVES [%s]: HIJACKS [%s] — control switched to %s!" % [cname, str(stack[i]["title"]), side.to_upper()])
					hfound = true
					break
			if not hfound:
				res_summary = "No hijackable card below"
				combat["phase_log"].append("RESOLVES [%s]: No hijackable card on Stack." % cname)
			combat["stack"] = stack

		"withdraw_army":
			combat["withdrawn_side"] = side
			var w_tk := str(combat.get("target_key", ""))
			if state["map"]["tiles"].has(w_tk):
				var w_owner: int = int(combat["defender_idx"]) if side == "defender" else int(combat["attacker_idx"])
				if w_owner >= 0:
					state["map"]["tiles"][w_tk]["smoke"] = {"owner": w_owner, "opp_acted": false}
			combat["phase_log"].append("RESOLVES [%s]: %s pops smoke (screens hex) & extracts cleanly without casualties!" % [cname, side.to_upper()])

		"silence_fate":
			combat["att_fate"] = 0
			combat["def_fate"] = 0
			var scv := int(eff.get("cancel", 0))
			var sdv := int(eff.get("dice", 0))
			if scv > 0:
				if side == "defender":
					combat["def_cancel_hits"] = int(combat["def_cancel_hits"]) + scv
				else:
					combat["att_cancel_hits"] = int(combat["att_cancel_hits"]) + scv
			if sdv > 0:
				if stage == "pre_combat":
					if side == "defender":
						combat["def_bonus_dice"] = int(combat["def_bonus_dice"]) + sdv
					else:
						combat["att_bonus_dice"] = int(combat["att_bonus_dice"]) + sdv
					_recompute_preview_stats(state, combat)
				else:
					var rksf := "def_roll" if side == "defender" else "att_roll"
					var ex_sf := roll_defense_dice(sdv, rng) if side == "defender" else roll_attack_dice(sdv, bool(combat.get("att_stats", {}).get("surge_active", false)), rng)
					var ersf: Array = combat[rksf].get("rolls", []).duplicate()
					ersf.append_array(ex_sf["rolls"])
					combat[rksf] = summarize_defense_rolls(ersf) if side == "defender" else summarize_attack_rolls(ersf, bool(combat.get("att_stats", {}).get("surge_active", false)))
			combat["phase_log"].append("RESOLVES [%s]: EMP kills all remaining Hero Fate for this battle!" % cname)

		"damage_both_front":
			var bdv := int(eff.get("value", 2))
			combat["att_bonus_damage"] = int(combat["att_bonus_damage"]) + bdv
			combat["def_bonus_damage"] = int(combat.get("def_bonus_damage", 0)) + bdv
			combat["phase_log"].append("RESOLVES [%s]: Thermite blast deals +%d impact to BOTH front lines!" % [cname, bdv])

		"terraform_combat":
			var new_ter := str(eff.get("terrain", "canopy"))
			var tdv := int(eff.get("dice", 2))
			combat["terrain"] = new_ter
			combat["terraformed_terrain"] = new_ter
			if side == "defender":
				combat["def_bonus_dice"] = int(combat["def_bonus_dice"]) + tdv
			else:
				combat["att_bonus_dice"] = int(combat["att_bonus_dice"]) + tdv
			_recompute_preview_stats(state, combat)
			combat["phase_log"].append("RESOLVES [%s]: Hex mutates into %s (+%d dice)!" % [cname, new_ter.to_upper(), tdv])

		"bounty_on_win":
			combat["bounty_side"] = side
			if stage == "pre_combat":
				if side == "attacker":
					combat["att_bonus_dice"] = int(combat["att_bonus_dice"]) + 1
				else:
					combat["def_bonus_dice"] = int(combat["def_bonus_dice"]) + 1
				_recompute_preview_stats(state, combat)
			combat["phase_log"].append("RESOLVES [%s]: Contract active — +2RS & Draw 1 on victory!" % cname)

		"reinforce_squad":
			var tok_tpl: Dictionary = eff.get("token", {}).duplicate(true)
			tok_tpl["instance_id"] = "reinf_%d" % rng.randi_range(10000, 999999)
			tok_tpl["owner"] = pidx
			tok_tpl["attached_tech"] = []
			_add_reinforcement_to_side(state, combat, side, tok_tpl)
			combat["phase_log"].append("RESOLVES [%s]: [%s] drops into %s Front Row!" % [cname, str(tok_tpl.get("name", "Squad")), side.to_upper()])

		"supply_drop":
			var rdict: Dictionary = eff.get("resources", {})
			for rk in rdict.keys():
				p["resources"][rk] = int(p["resources"].get(rk, 0)) + int(rdict[rk])
			if int(eff.get("heal", 0)) > 0:
				_heal_combat_side(combat, side, int(eff["heal"]))
			if int(eff.get("draw", 0)) > 0:
				for _d in range(int(eff["draw"])):
					if not p["deck"].is_empty() and p["hand"].size() < int(p.get("hand_limit", 8)):
						p["hand"].append(p["deck"].pop_back())
			if int(eff.get("bonus_dice", 0)) > 0:
				if side == "attacker":
					combat["att_bonus_dice"] = int(combat["att_bonus_dice"]) + int(eff["bonus_dice"])
				else:
					combat["def_bonus_dice"] = int(combat["def_bonus_dice"]) + int(eff["bonus_dice"])
			if int(eff.get("bonus_def_dice", 0)) > 0:
				if side == "defender":
					combat["def_bonus_dice"] = int(combat["def_bonus_dice"]) + int(eff["bonus_def_dice"])
				else:
					combat["att_bonus_dice"] = int(combat["att_bonus_dice"]) + int(eff["bonus_def_dice"])
			_recompute_preview_stats(state, combat)
			combat["phase_log"].append("RESOLVES [%s]: Emergency Supply Drop delivered (%s)!" % [cname, describe_card_effect(card)])

		"defoliate_barrage":
			var val := int(eff.get("value", 3))
			combat["defoliated"] = true
			combat["terrain"] = "clearing"
			if side == "attacker":
				combat["att_bonus_dice"] = int(combat["att_bonus_dice"]) + val
			else:
				combat["def_bonus_dice"] = int(combat["def_bonus_dice"]) + val
			_recompute_preview_stats(state, combat)
			combat["phase_log"].append("RESOLVES [%s]: Canopy burned to Scorched Clearing (+%d dice)!" % [cname, val])

		"add_attack_dice":
			var val := int(eff.get("value", 2))
			if stage == "pre_combat":
				if side == "attacker":
					combat["att_bonus_dice"] = int(combat["att_bonus_dice"]) + val
				else:
					combat["def_bonus_dice"] = int(combat["def_bonus_dice"]) + val
				_recompute_preview_stats(state, combat)
				combat["phase_log"].append("RESOLVES [%s]: +%d tactical dice added to engagement pool!" % [cname, val])
			else:
				var rk2 := "att_roll" if side == "attacker" else "def_roll"
				var s_on := bool(combat.get("att_stats", {}).get("surge_active", false))
				var extra := roll_attack_dice(val, s_on, rng) if side == "attacker" else roll_defense_dice(val, rng)
				var er2: Array = combat[rk2].get("rolls", []).duplicate()
				er2.append_array(extra["rolls"])
				combat[rk2] = summarize_attack_rolls(er2, s_on) if side == "attacker" else summarize_defense_rolls(er2)
				var fmt2 := _format_attack_rolls(extra["rolls"], s_on) if side == "attacker" else _format_defense_rolls(extra["rolls"])
				combat["phase_log"].append("RESOLVES [%s]: +%d dice [%s]!" % [cname, val, fmt2])

		"add_defense_dice":
			var val := int(eff.get("value", 2))
			if stage == "pre_combat":
				if side == "defender":
					combat["def_bonus_dice"] = int(combat["def_bonus_dice"]) + val
				else:
					combat["att_bonus_dice"] = int(combat["att_bonus_dice"]) + val
				_recompute_preview_stats(state, combat)
				combat["phase_log"].append("RESOLVES [%s]: +%d defense dice added!" % [cname, val])
			else:
				var rk3 := "def_roll" if side == "defender" else "att_roll"
				var s_on3 := bool(combat.get("att_stats", {}).get("surge_active", false))
				var extra2 := roll_defense_dice(val, rng) if side == "defender" else roll_attack_dice(val, s_on3, rng)
				var er3: Array = combat[rk3].get("rolls", []).duplicate()
				er3.append_array(extra2["rolls"])
				combat[rk3] = summarize_defense_rolls(er3) if side == "defender" else summarize_attack_rolls(er3, s_on3)
				var fmt3 := _format_defense_rolls(extra2["rolls"]) if side == "defender" else _format_attack_rolls(extra2["rolls"], s_on3)
				combat["phase_log"].append("RESOLVES [%s]: +%d defense dice [%s]!" % [cname, val, fmt3])

		"add_defense_and_cancel":
			var dv := int(eff.get("dice", 3))
			var cv := int(eff.get("cancel", 1))
			if stage == "pre_combat":
				if side == "defender":
					combat["def_bonus_dice"] = int(combat["def_bonus_dice"]) + dv
					combat["def_cancel_hits"] = int(combat["def_cancel_hits"]) + cv
				else:
					combat["att_bonus_dice"] = int(combat["att_bonus_dice"]) + dv
					combat["att_cancel_hits"] = int(combat["att_cancel_hits"]) + cv
				_recompute_preview_stats(state, combat)
			else:
				var rkey := "def_roll" if side == "defender" else "att_roll"
				var s_on4 := bool(combat.get("att_stats", {}).get("surge_active", false))
				var ex := roll_defense_dice(dv, rng) if side == "defender" else roll_attack_dice(dv, s_on4, rng)
				var er4: Array = combat[rkey].get("rolls", []).duplicate()
				er4.append_array(ex["rolls"])
				combat[rkey] = summarize_defense_rolls(er4) if side == "defender" else summarize_attack_rolls(er4, s_on4)
				if side == "defender":
					combat["def_cancel_hits"] = int(combat["def_cancel_hits"]) + cv
				else:
					combat["att_cancel_hits"] = int(combat["att_cancel_hits"]) + cv
			combat["phase_log"].append("RESOLVES [%s]: +%d defense dice & cancels %d hit!" % [cname, dv, cv])

		"cancel_hits":
			var val := int(eff.get("value", 2))
			if side == "defender":
				combat["def_cancel_hits"] = int(combat["def_cancel_hits"]) + val
			else:
				combat["att_cancel_hits"] = int(combat["att_cancel_hits"]) + val
			combat["phase_log"].append("RESOLVES [%s]: Mitigates %d incoming hits!" % [cname, val])

		"cancel_and_fate":
			var cv := int(eff.get("cancel", 3))
			var fv := int(eff.get("fate", 1))
			if side == "defender":
				combat["def_cancel_hits"] = int(combat["def_cancel_hits"]) + cv
				combat["def_fate"] = int(combat["def_fate"]) + fv
			else:
				combat["att_cancel_hits"] = int(combat["att_cancel_hits"]) + cv
				combat["att_fate"] = int(combat["att_fate"]) + fv
			combat["phase_log"].append("RESOLVES [%s]: Cancels %d hits & grants +%d Fate!" % [cname, cv, fv])

		"cancel_and_heal":
			var cv := int(eff.get("cancel", 3))
			var hv := int(eff.get("heal", 2))
			if side == "defender":
				combat["def_cancel_hits"] = int(combat["def_cancel_hits"]) + cv
			else:
				combat["att_cancel_hits"] = int(combat["att_cancel_hits"]) + cv
			_heal_combat_side(combat, side, hv)
			combat["phase_log"].append("RESOLVES [%s]: Cancels %d hits & heals force +%d HP!" % [cname, cv, hv])

		"rebirth_reinforce":
			var cv := int(eff.get("cancel", 2))
			var hv := int(eff.get("heal", 2))
			if side == "defender":
				combat["def_cancel_hits"] = int(combat["def_cancel_hits"]) + cv
			else:
				combat["att_cancel_hits"] = int(combat["att_cancel_hits"]) + cv
			_heal_combat_side(combat, side, hv)
			var tok_tpl: Dictionary = eff.get("token", {}).duplicate(true)
			tok_tpl["instance_id"] = "reinf_%d" % rng.randi_range(10000, 999999)
			tok_tpl["owner"] = pidx
			tok_tpl["attached_tech"] = []
			_add_reinforcement_to_side(state, combat, side, tok_tpl)
			combat["phase_log"].append("RESOLVES [%s]: Cancels %d hits, heals +%d HP & spawns [%s]!" % [cname, cv, hv, str(tok_tpl.get("name", "Husk"))])

		"bonus_fate":
			var val := int(eff.get("value", 2))
			var fk := "def_fate" if side == "defender" else "att_fate"
			combat[fk] = int(combat[fk]) + val
			combat["phase_log"].append("RESOLVES [%s]: Grants +%d Hero Fate!" % [cname, val])

		"air_strike":
			var val := int(eff.get("value", 2))
			if side == "attacker":
				combat["att_bonus_damage"] = int(combat["att_bonus_damage"]) + val
			else:
				combat["def_bonus_damage"] = int(combat.get("def_bonus_damage", 0)) + val
			combat["phase_log"].append("RESOLVES [%s]: Orbital/Air strike inflicts +%d impact!" % [cname, val])

		"sniper_strike":
			var imp := int(eff.get("impact", 2))
			var dv := int(eff.get("dice", 2))
			if side == "attacker":
				combat["att_force_sniper"] = true
				combat["att_bonus_damage"] = int(combat["att_bonus_damage"]) + imp
				if stage == "pre_combat":
					combat["att_bonus_dice"] = int(combat["att_bonus_dice"]) + dv
					_recompute_preview_stats(state, combat)
				else:
					var s_on5 := bool(combat.get("att_stats", {}).get("surge_active", false))
					var ex := roll_attack_dice(dv, s_on5, rng)
					var er5: Array = combat["att_roll"].get("rolls", []).duplicate()
					er5.append_array(ex["rolls"])
					combat["att_roll"] = summarize_attack_rolls(er5, s_on5)
			else:
				combat["def_force_sniper"] = true
				combat["def_bonus_damage"] = int(combat.get("def_bonus_damage", 0)) + imp
				if stage == "pre_combat":
					combat["def_bonus_dice"] = int(combat["def_bonus_dice"]) + dv
					_recompute_preview_stats(state, combat)
				else:
					var ex2 := roll_defense_dice(dv, rng)
					var er6: Array = combat["def_roll"].get("rolls", []).duplicate()
					er6.append_array(ex2["rolls"])
					combat["def_roll"] = summarize_defense_rolls(er6)
			combat["phase_log"].append("RESOLVES [%s]: Precision sniper contract (+%d impact, +%d dice)!" % [cname, imp, dv])

		_:
			combat["att_bonus_damage"] = int(combat["att_bonus_damage"]) + 1
			combat["phase_log"].append("RESOLVES [%s]: Tactical edge (+1 impact)." % cname)

	combat["resolved_stack"].append({
		"title": cname.to_upper(),
		"side": side,
		"card_id": str(card.get("id", "")),
		"card": card.duplicate(true),
		"summary": res_summary,
		"status": res_status,
		"stage": stage,
	})
	combat["last_event_side"] = side
	combat["last_event_summary"] = "RESOLVED [%s] (%s): %s" % [cname.to_upper(), side.to_upper(), res_summary]
	_recalc_tentative_damage(combat)
	return true


static func _add_reinforcement_to_side(state: Dictionary, combat: Dictionary, side: String, token: Dictionary) -> void:
	if side == "attacker":
		var all_u: Array = combat["att_front"] + combat["att_back"]
		all_u.append(token)
		var form := build_formation(all_u)
		combat["att_front"] = form["front"]
		combat["att_back"] = form["back"]
	else:
		var all_u: Array = combat["def_front"] + combat["def_back"]
		all_u.append(token)
		var form := build_formation(all_u)
		combat["def_front"] = form["front"]
		combat["def_back"] = form["back"]
	_recompute_preview_stats(state, combat)


static func _heal_combat_side(combat: Dictionary, side: String, amount: int) -> void:
	var fk := "att_front" if side == "attacker" else "def_front"
	var bk := "att_back" if side == "attacker" else "def_back"
	var hk := "att_hero" if side == "attacker" else "def_hero"
	for u in combat[fk]:
		u["hp"] = mini(int(u.get("max_hp", 3)), int(u.get("hp", 1)) + amount)
	for u in combat[bk]:
		u["hp"] = mini(int(u.get("max_hp", 3)), int(u.get("hp", 1)) + amount)
	if not combat[hk].is_empty():
		combat[hk]["hp"] = mini(int(combat[hk].get("max_hp", 4)), int(combat[hk].get("hp", 1)) + amount)


static func finalize_combat(state: Dictionary, combat: Dictionary) -> Dictionary:
	var dmg_to_def := int(combat["tentative_att_damage"])
	var dmg_to_att := int(combat["tentative_def_damage"])
	var withdrawn := str(combat.get("withdrawn_side", ""))
	if withdrawn == "attacker":
		dmg_to_att = 0
		dmg_to_def = 0
	elif withdrawn == "defender":
		dmg_to_def = 0
		dmg_to_att = 0
	var att_sniper := bool(combat.get("att_stats", {}).get("has_sniper", false))
	var def_sniper := bool(combat.get("def_stats", {}).get("has_sniper", false))
	var att_break := bool(combat.get("att_stats", {}).get("has_breakthrough", false))
	var att_siege := bool(combat.get("att_stats", {}).get("has_siege", false))

	var def_res := _apply_damage_to_side(combat["def_front"], combat["def_back"], combat["def_hero"], dmg_to_def, att_sniper, att_break, att_siege)
	var att_res := _apply_damage_to_side(combat["att_front"], combat["att_back"], combat["att_hero"], dmg_to_att, def_sniper, false, false)

	# Volatile backlash: units with 'volatile' explode on death for 1 backlash damage each (max 2)!
	var def_vol := 0
	for le in def_res["lost_entities"]:
		if _has_ability(le, "volatile"):
			def_vol += 1
	var att_vol := 0
	for le in att_res["lost_entities"]:
		if _has_ability(le, "volatile"):
			att_vol += 1
	if def_vol > 0:
		var back_att := _apply_damage_to_side(att_res["front"], att_res["back"], att_res["hero"], mini(2, def_vol), false, false)
		att_res["front"] = back_att["front"]
		att_res["back"] = back_att["back"]
		att_res["hero"] = back_att["hero"]
		att_res["losses"].append_array(back_att["losses"])
		att_res["lost_entities"].append_array(back_att["lost_entities"])
		combat["phase_log"].append("VOLATILE BLAST: Defender's dying units inflict +%d backlash DMG!" % mini(2, def_vol))
	if att_vol > 0:
		var back_def := _apply_damage_to_side(def_res["front"], def_res["back"], def_res["hero"], mini(2, att_vol), false, false)
		def_res["front"] = back_def["front"]
		def_res["back"] = back_def["back"]
		def_res["hero"] = back_def["hero"]
		def_res["losses"].append_array(back_def["losses"])
		def_res["lost_entities"].append_array(back_def["lost_entities"])
		combat["phase_log"].append("VOLATILE BLAST: Attacker's dying units inflict +%d backlash DMG!" % mini(2, att_vol))

	combat["def_front"] = def_res["front"]
	combat["def_back"] = def_res["back"]
	combat["def_hero"] = def_res["hero"]
	combat["att_front"] = att_res["front"]
	combat["att_back"] = att_res["back"]
	combat["att_hero"] = att_res["hero"]

	var remaining_def_units: Array = []
	var surviving_facility: Dictionary = {}
	for u in def_res["front"] + def_res["back"]:
		if str(u.get("card_type", "")) in ["facility", "hq"]:
			surviving_facility = u
		else:
			remaining_def_units.append(u)

	var remaining_att_units: Array = att_res["front"] + att_res["back"]
	var target_key := str(combat["target_key"])
	var tile: Dictionary = state["map"]["tiles"][target_key]

	if bool(combat["defoliated"]):
		tile["terrain"] = "clearing"
	elif str(combat.get("terraformed_terrain", "")) != "":
		tile["terrain"] = str(combat["terraformed_terrain"])

	# Update Defender entities in MatchState (including newly reinforced squads!)
	var def_army_id := str(combat["defender_army_id"])
	var defender_wiped: bool = remaining_def_units.is_empty() and surviving_facility.is_empty() and combat["def_hero"].is_empty()
	if bool(combat["is_neutral"]):
		if defender_wiped:
			tile["enclave"] = {}
			combat["phase_log"].append("NEUTRAL ENCLAVE CLEARED at %s!" % target_key)
		else:
			tile["enclave"]["unit"] = remaining_def_units[0]
	else:
		if def_army_id != "" and state["armies"].has(def_army_id):
			if remaining_def_units.is_empty() and combat["def_hero"].is_empty():
				_bail_out_destroyed_cargo(state, state["armies"][def_army_id], combat)
				state["armies"].erase(def_army_id)
			else:
				# Strict 1UPT invariant: keep lead unit on target_key; spread any extra surviving Flash Drop units onto open adjacent hexes!
				var keep_def: Array = [remaining_def_units[0]] if not remaining_def_units.is_empty() else []
				state["armies"][def_army_id]["units"] = keep_def
				state["armies"][def_army_id]["hero"] = combat["def_hero"]
				_bail_out_excess_cargo(state, state["armies"][def_army_id], combat)
				if remaining_def_units.size() > 1:
					_place_overflow_units_1upt(state, remaining_def_units.slice(1), int(combat["defender_idx"]), target_key, combat)
		elif not remaining_def_units.is_empty() or not combat["def_hero"].is_empty():
			# Defender reinforced a facility-only hex via Flash Drop! Create real 1UPT garrison army!
			var tpos_d := HexMath.parse_key(target_key)
			var new_def_id := _alloc_combat_army_id(state, "army_reinf")
			var keep_def_new: Array = [remaining_def_units[0]] if not remaining_def_units.is_empty() else []
			state["armies"][new_def_id] = {
				"id": new_def_id,
				"owner": int(combat["defender_idx"]),
				"x": tpos_d.x,
				"y": tpos_d.y,
				"units": keep_def_new,
				"hero": combat["def_hero"],
				"cargo": [],
				"stealthed": false,
				"moved_this_round": true,
				"unloaded_this_round": false,
				"committed_to": "",
			}
			if remaining_def_units.size() > 1:
				_place_overflow_units_1upt(state, remaining_def_units.slice(1), int(combat["defender_idx"]), target_key, combat)
		if str(combat["def_facility_id"]) != "":
			if surviving_facility.is_empty():
				var was_hq := str(tile["facility"].get("card_type", "")) == "hq"
				var lost_owner := int(tile["facility"].get("owner", -1))
				tile["facility"] = {}
				if was_hq and lost_owner >= 0:
					state["players"][lost_owner]["hq_alive"] = false
					combat["phase_log"].append("CRITICAL: COMMAND FIREBASE (HQ) DESTROYED!")
			else:
				tile["facility"] = surviving_facility

	# Update Attacker army(ies) in MatchState while PRESERVING 1-Unit-Per-Tile across converging attackers!
	var units_by_aid: Dictionary = {}
	var hero_by_aid: Dictionary = {}
	var orphan_reinf: Array = []
	for u in remaining_att_units:
		var said := str(u.get("_src_army_id", ""))
		var u_clean: Dictionary = u.duplicate(true)
		u_clean.erase("_src_army_id")
		u_clean.erase("_attack_dist")
		if said != "" and state["armies"].has(said):
			if not units_by_aid.has(said):
				units_by_aid[said] = []
			units_by_aid[said].append(u_clean)
		else:
			orphan_reinf.append(u_clean)
	if not combat["att_hero"].is_empty():
		var h_said := str(combat["att_hero"].get("_src_army_id", str(combat["attacker_army_id"])))
		var h_clean: Dictionary = combat["att_hero"].duplicate(true)
		h_clean.erase("_src_army_id")
		h_clean.erase("_attack_dist")
		if state["armies"].has(h_said):
			hero_by_aid[h_said] = h_clean

	var surviving_aids: Array[String] = []
	var has_reclaim := false
	for raw_aid in combat.get("attacker_army_ids", []):
		var aid := str(raw_aid)
		if not state["armies"].has(aid):
			continue
		var su: Array = units_by_aid.get(aid, [])
		var sh: Dictionary = hero_by_aid.get(aid, {})
		if su.is_empty() and sh.is_empty():
			_bail_out_destroyed_cargo(state, state["armies"][aid], combat)
			state["armies"].erase(aid)
		else:
			state["armies"][aid]["units"] = su
			state["armies"][aid]["hero"] = sh
			state["armies"][aid]["stealthed"] = false
			state["armies"][aid]["committed_to"] = ""
			_bail_out_excess_cargo(state, state["armies"][aid], combat)
			surviving_aids.append(aid)
			for u_s in su:
				if _has_ability(u_s, "spore_reclaim"):
					has_reclaim = true

	var attacker_wiped: bool = surviving_aids.is_empty() and orphan_reinf.is_empty()
	if attacker_wiped:
		combat["phase_log"].append("ATTACKER ELIMINATED in the assault.")
	elif defender_wiped:
		combat["attacker_won"] = true
		var tpos := HexMath.parse_key(target_key)
		# Pick ONLY ONE surviving adjacent (distance == 1) melee attacker to advance onto the captured hex (ranged units stay back!)
		var target_occupied := false
		for chk_a in state["armies"].values():
			if HexMath.key(Vector2i(int(chk_a["x"]), int(chk_a["y"]))) == target_key:
				target_occupied = true
				break
		var adv_aid := ""
		if not target_occupied:
			for aid_c in surviving_aids:
				var ar_c: Dictionary = state["armies"][aid_c]
				if HexMath.distance(Vector2i(int(ar_c["x"]), int(ar_c["y"])), tpos) == 1:
					var is_arty: bool = (not ar_c["units"].is_empty()) and str(ar_c["units"][0].get("subtype", "")) == "artillery"
					if not is_arty:
						adv_aid = aid_c
						break
		if adv_aid != "":
			state["armies"][adv_aid]["x"] = tpos.x
			state["armies"][adv_aid]["y"] = tpos.y
			if tile["is_grove"]:
				tile["owner"] = int(combat["attacker_idx"])
			if has_reclaim:
				tile["terrain"] = "spore"
				state["players"][int(combat["attacker_idx"])]["resources"]["resin"] = int(state["players"][int(combat["attacker_idx"])]["resources"]["resin"]) + 1
				combat["phase_log"].append("SPORE RECLAIM: Hex blooms into Spore Field (+1 Resin).")
			combat["phase_log"].append("VICTORY: [%s] advances and secures hex [%s]!" % [str(state["armies"][adv_aid]["units"][0]["name"]) if not state["armies"][adv_aid]["units"].is_empty() else str(state["armies"][adv_aid]["hero"].get("name", "Force")), target_key])
			if not orphan_reinf.is_empty():
				_place_overflow_units_1upt(state, orphan_reinf, int(combat["attacker_idx"]), target_key, combat)
		elif not target_occupied and not orphan_reinf.is_empty():
			var new_aid_r := _alloc_combat_army_id(state, "army_adv")
			state["armies"][new_aid_r] = {
				"id": new_aid_r, "owner": int(combat["attacker_idx"]),
				"x": tpos.x, "y": tpos.y, "units": [orphan_reinf[0]], "hero": {}, "cargo": [],
				"stealthed": false, "moved_this_round": true, "unloaded_this_round": false, "committed_to": "",
			}
			if tile["is_grove"]:
				tile["owner"] = int(combat["attacker_idx"])
			combat["phase_log"].append("VICTORY: Flash drop secures hex [%s]!" % target_key)
			if orphan_reinf.size() > 1:
				_place_overflow_units_1upt(state, orphan_reinf.slice(1), int(combat["attacker_idx"]), target_key, combat)
		else:
			if tile["is_grove"] and tile.get("facility", {}).is_empty():
				tile["owner"] = -1
			combat["phase_log"].append("VICTORY: Defender wiped out at [%s] (ranged attackers hold position)!" % target_key)
	else:
		combat["phase_log"].append("DEFENSE HOLDS: Attackers remain on their staging hexes.")
		if not orphan_reinf.is_empty():
			_place_overflow_units_1upt(state, orphan_reinf, int(combat["attacker_idx"]), str(combat.get("from_key", target_key)), combat)

	combat["stage"] = "resolved"
	combat["resolved"] = true
	combat["active"] = false
	combat["awaiting_priority"] = ""
	combat["def_losses"] = def_res["losses"]
	combat["att_losses"] = att_res["losses"]
	combat["def_lost_entities"] = def_res["lost_entities"].duplicate(true)
	combat["att_lost_entities"] = att_res["lost_entities"].duplicate(true)

	var att_pidx: int = int(combat["attacker_idx"])
	var def_pidx: int = int(combat["defender_idx"])
	if att_pidx >= 0 and att_pidx < state["players"].size():
		var att_real_losses := 0
		for dead_ent in att_res["lost_entities"]:
			if not str(dead_ent.get("instance_id", "")).begins_with("reinf_"):
				att_real_losses += 1
				var de_copy: Dictionary = dead_ent.duplicate(true)
				if not de_copy.has("id") and de_copy.has("card_id"):
					de_copy["id"] = str(de_copy["card_id"])
				state["players"][att_pidx]["discard"].append(de_copy)
		if att_real_losses > 0 and _player_hq_has(state, att_pidx, "scrap_reclaim"):
			state["players"][att_pidx]["resources"]["alloy"] = int(state["players"][att_pidx]["resources"]["alloy"]) + 1
			combat["phase_log"].append("SCRAP RECLAIM: Kiln HQ salvages +1 Alloy from fallen frame.")
	if not bool(combat["is_neutral"]) and def_pidx >= 0 and def_pidx < state["players"].size():
		var def_real_losses := 0
		for dead_ent in def_res["lost_entities"]:
			if not str(dead_ent.get("instance_id", "")).begins_with("reinf_"):
				def_real_losses += 1
				var de_copy2: Dictionary = dead_ent.duplicate(true)
				if not de_copy2.has("id") and de_copy2.has("card_id"):
					de_copy2["id"] = str(de_copy2["card_id"])
				state["players"][def_pidx]["discard"].append(de_copy2)
		if def_real_losses > 0 and _player_hq_has(state, def_pidx, "scrap_reclaim"):
			state["players"][def_pidx]["resources"]["alloy"] = int(state["players"][def_pidx]["resources"]["alloy"]) + 1
			combat["phase_log"].append("SCRAP RECLAIM: Kiln HQ salvages +1 Alloy from fallen frame.")

	# Pillage & Bounty victory triggers
	var att_won := bool(combat.get("attacker_won", false))
	if att_won and att_pidx >= 0 and bool(combat.get("att_stats", {}).get("has_pillage", false)):
		state["players"][att_pidx]["resources"]["resin"] = int(state["players"][att_pidx]["resources"]["resin"]) + 1
		combat["phase_log"].append("PILLAGE: Victorious raiders loot +1 Resin!")
	var bside := str(combat.get("bounty_side", ""))
	if (bside == "attacker" and att_won and att_pidx >= 0) or (bside == "defender" and not att_won and not bool(combat["is_neutral"]) and def_pidx >= 0):
		var bp_idx := att_pidx if bside == "attacker" else def_pidx
		var bp: Dictionary = state["players"][bp_idx]
		bp["resources"]["resin"] = int(bp["resources"]["resin"]) + 2
		if not bp["deck"].is_empty() and bp["hand"].size() < int(bp.get("hand_limit", 8)):
			bp["hand"].append(bp["deck"].pop_back())
		combat["phase_log"].append("CONTRACT PAYOUT: %s claims +2 Resin & draws 1 card!" % bside.to_upper())
	return combat


static func _apply_damage_to_side(
	front_in: Array,
	back_in: Array,
	hero_in: Dictionary,
	total_damage: int,
	is_sniper: bool,
	is_breakthrough: bool,
	is_siege: bool = false
) -> Dictionary:
	var front := front_in.duplicate(true)
	var back := back_in.duplicate(true)
	var hero := hero_in.duplicate(true)
	var dmg := total_damage
	var losses: Array[String] = []
	var lost_entities: Array = []

	# Siege / Breakthrough Breach: direct structural damage punches past screeners into enemy Facilities & HQs!
	var breach_budget := (2 if is_siege else 0) + (1 if is_breakthrough else 0)
	if breach_budget > 0 and dmg > 0:
		for fi in range(front.size() - 1, -1, -1):
			var ct := str(front[fi].get("card_type", ""))
			if ct == "hq" or ct == "facility":
				var hit_f := mini(dmg, breach_budget)
				front[fi]["hp"] = int(front[fi].get("hp", 3)) - hit_f
				dmg -= hit_f
				if int(front[fi]["hp"]) <= 0:
					losses.append(str(front[fi].get("name", "Facility")))
					lost_entities.append(front[fi])
					front.remove_at(fi)
				break

	if is_sniper and dmg > 0:
		if not hero.is_empty():
			hero["hp"] = int(hero.get("hp", 3)) - 1
			dmg -= 1
			if int(hero["hp"]) <= 0:
				losses.append(str(hero.get("name", "Hero")))
				lost_entities.append(hero)
				hero = {}
		elif not back.is_empty():
			back[0]["hp"] = int(back[0].get("hp", 2)) - 1
			dmg -= 1
			if int(back[0]["hp"]) <= 0:
				losses.append(str(back[0].get("name", "Unit")))
				lost_entities.append(back[0])
				back.remove_at(0)

	while dmg > 0 and not front.is_empty():
		front[0]["hp"] = int(front[0].get("hp", 2)) - 1
		dmg -= 1
		if int(front[0]["hp"]) <= 0:
			losses.append(str(front[0].get("name", "Unit")))
			lost_entities.append(front[0])
			front.remove_at(0)
			if is_breakthrough and dmg > 0 and not back.is_empty():
				back[0]["hp"] = int(back[0].get("hp", 2)) - 1
				dmg -= 1
				if int(back[0]["hp"]) <= 0:
					losses.append(str(back[0].get("name", "Unit")))
					lost_entities.append(back[0])
					back.remove_at(0)

	while dmg > 0 and not back.is_empty():
		back[0]["hp"] = int(back[0].get("hp", 2)) - 1
		dmg -= 1
		if int(back[0]["hp"]) <= 0:
			losses.append(str(back[0].get("name", "Unit")))
			lost_entities.append(back[0])
			back.remove_at(0)

	if dmg > 0 and not hero.is_empty():
		hero["hp"] = int(hero.get("hp", 3)) - dmg
		if int(hero["hp"]) <= 0:
			losses.append(str(hero.get("name", "Hero")))
			lost_entities.append(hero)
			hero = {}

	return {"front": front, "back": back, "hero": hero, "losses": losses, "lost_entities": lost_entities}


static func _alloc_combat_army_id(state: Dictionary, prefix: String) -> String:
	var seq := int(state.get("_combat_army_seq", 1000)) + 1
	state["_combat_army_seq"] = seq
	var aid := "%s_%d" % [prefix, seq]
	while state["armies"].has(aid):
		seq += 1
		state["_combat_army_seq"] = seq
		aid = "%s_%d" % [prefix, seq]
	return aid


static func _place_overflow_units_1upt(state: Dictionary, extra_units: Array, owner_idx: int, anchor_key: String, combat: Dictionary) -> void:
	# Preserves strict 1-Unit-Per-Tile after combat when Flash Drop reinforcements survive alongside another unit.
	if extra_units.is_empty() or owner_idx < 0:
		return
	var enemy_idx := 1 - owner_idx
	var width := int(state["map"]["width"])
	var height := int(state["map"]["height"])
	var apos := HexMath.parse_key(anchor_key)
	var occupied: Dictionary = {}
	for a in state["armies"].values():
		occupied[HexMath.key(Vector2i(int(a["x"]), int(a["y"])))] = true

	var free_nbs: Array[Vector2i] = []
	for nb in HexMath.neighbors(apos, width, height):
		var nk := HexMath.key(nb)
		var t: Dictionary = state["map"]["tiles"][nk]
		if occupied.has(nk) or not t.get("enclave", {}).is_empty():
			continue
		if not t.get("facility", {}).is_empty() and int(t["facility"].get("owner", -1)) == enemy_idx:
			continue
		free_nbs.append(nb)

	for u_raw in extra_units:
		var u: Dictionary = u_raw.duplicate(true)
		u.erase("_src_army_id")
		u.erase("_attack_dist")
		if free_nbs.is_empty():
			combat["phase_log"].append("FLASH DROP EXFIL: [%s] extracts after combat (no adjacent tile)." % str(u.get("name", "Squad")))
			continue
		var dp: Vector2i = free_nbs.pop_front()
		var dk := HexMath.key(dp)
		occupied[dk] = true
		var nid := _alloc_combat_army_id(state, "army_drop")
		state["armies"][nid] = {
			"id": nid, "owner": owner_idx, "x": dp.x, "y": dp.y,
			"units": [u], "hero": {}, "cargo": [],
			"stealthed": false, "moved_this_round": true, "unloaded_this_round": false, "committed_to": "",
		}
		var dtile: Dictionary = state["map"]["tiles"][dk]
		if bool(dtile.get("is_grove", false)):
			dtile["owner"] = owner_idx
		combat["phase_log"].append("FLASH DROP SPREAD: [%s] deploys onto adjacent hex [%s] (1UPT)!" % [str(u.get("name", "Squad")), dk])


static func _bail_out_excess_cargo(state: Dictionary, army: Dictionary, combat: Dictionary) -> void:
	# If a carrier vehicle died in combat while an attached Hero survived (or mobile_spawn Hero died),
	# bail out any embarked troops exceeding the surviving army's transport capacity!
	var cargo: Array = army.get("cargo", [])
	var cap := MatchEngine.get_transport_capacity(army)
	if cargo.size() <= cap:
		return
	var excess: Array = cargo.slice(cap)
	army["cargo"] = cargo.slice(0, cap)
	var carrier_proxy := {
		"id": str(army.get("id", "")),
		"owner": int(army.get("owner", 0)),
		"x": int(army.get("x", 0)),
		"y": int(army.get("y", 0)),
		"cargo": excess,
	}
	_bail_out_destroyed_cargo(state, carrier_proxy, combat)


static func _bail_out_destroyed_cargo(state: Dictionary, dead_carrier: Dictionary, combat: Dictionary) -> void:
	# If a destroyed APC/Carrier held troops, they attempt emergency bailout onto free adjacent hexes (-1 HP)!
	var cargo: Array = dead_carrier.get("cargo", [])
	if cargo.is_empty():
		return
	var owner_idx := int(dead_carrier.get("owner", 0))
	var enemy_idx := 1 - owner_idx
	var cpos := Vector2i(int(dead_carrier["x"]), int(dead_carrier["y"]))
	var width := int(state["map"]["width"])
	var height := int(state["map"]["height"])
	var occupied: Dictionary = {}
	for a in state["armies"].values():
		if str(a.get("id", "")) != str(dead_carrier.get("id", "")):
			occupied[HexMath.key(Vector2i(int(a["x"]), int(a["y"])))] = true
	var free_nbs: Array[Vector2i] = []
	for nb in HexMath.neighbors(cpos, width, height):
		var nk := HexMath.key(nb)
		var t: Dictionary = state["map"]["tiles"][nk]
		if occupied.has(nk) or not t.get("enclave", {}).is_empty():
			continue
		if not t.get("facility", {}).is_empty() and int(t["facility"].get("owner", -1)) == enemy_idx:
			continue
		free_nbs.append(nb)

	for ent_raw in cargo:
		var ent: Dictionary = ent_raw.duplicate(true)
		if free_nbs.is_empty():
			state["players"][owner_idx]["discard"].append(ent)
			combat["phase_log"].append("CARGO LOST: [%s] went down with the carrier!" % str(ent.get("name", "Troops")))
			continue
		var drop_pos: Vector2i = free_nbs.pop_front()
		var rem_hp := maxi(1, int(ent.get("hp", 2)) - 1)
		ent["hp"] = rem_hp
		var is_h := str(ent.get("card_type", "")) == "hero"
		var bid := _alloc_combat_army_id(state, "army_bail")
		state["armies"][bid] = {
			"id": bid, "owner": owner_idx, "x": drop_pos.x, "y": drop_pos.y,
			"units": [] if is_h else [ent], "hero": ent if is_h else {}, "cargo": [],
			"stealthed": false, "moved_this_round": true, "unloaded_this_round": true, "committed_to": "",
		}
		combat["phase_log"].append("EMERGENCY BAILOUT: [%s] escapes wrecked carrier onto [%s] (%d HP)!" % [str(ent.get("name", "Troops")), HexMath.key(drop_pos), rem_hp])


static func _has_ability(entity: Dictionary, ab: String) -> bool:
	return entity.get("abilities", []).has(ab)


static func _can_afford(res: Dictionary, cost: Dictionary) -> bool:
	for k in cost.keys():
		if int(res.get(k, 0)) < int(cost[k]):
			return false
	return true


static func preview_casualties(combat: Dictionary) -> Dictionary:
	# Pure read-only casualty projection for Post-Roll UI preview (zero state mutation!).
	var dmg_to_def := int(combat.get("tentative_att_damage", 0))
	var dmg_to_att := int(combat.get("tentative_def_damage", 0))
	var withdrawn := str(combat.get("withdrawn_side", ""))
	if withdrawn != "":
		dmg_to_def = 0
		dmg_to_att = 0
	var att_sniper := bool(combat.get("att_stats", {}).get("has_sniper", false))
	var def_sniper := bool(combat.get("def_stats", {}).get("has_sniper", false))
	var att_break := bool(combat.get("att_stats", {}).get("has_breakthrough", false))
	var att_siege := bool(combat.get("att_stats", {}).get("has_siege", false))
	var def_res := _apply_damage_to_side(combat.get("def_front", []), combat.get("def_back", []), combat.get("def_hero", {}), dmg_to_def, att_sniper, att_break, att_siege)
	var att_res := _apply_damage_to_side(combat.get("att_front", []), combat.get("att_back", []), combat.get("att_hero", {}), dmg_to_att, def_sniper, false, false)

	var att_hp_after: Dictionary = {}
	var def_hp_after: Dictionary = {}
	for u in att_res["front"] + att_res["back"]:
		att_hp_after[str(u.get("instance_id", u.get("id", "")))] = int(u.get("hp", 0))
	if not att_res["hero"].is_empty():
		att_hp_after[str(att_res["hero"].get("instance_id", att_res["hero"].get("id", "hero")))] = int(att_res["hero"].get("hp", 0))
	for le in att_res["lost_entities"]:
		att_hp_after[str(le.get("instance_id", le.get("id", "")))] = 0

	for u2 in def_res["front"] + def_res["back"]:
		def_hp_after[str(u2.get("instance_id", u2.get("id", "")))] = int(u2.get("hp", 0))
	if not def_res["hero"].is_empty():
		def_hp_after[str(def_res["hero"].get("instance_id", def_res["hero"].get("id", "hero")))] = int(def_res["hero"].get("hp", 0))
	for le2 in def_res["lost_entities"]:
		def_hp_after[str(le2.get("instance_id", le2.get("id", "")))] = 0

	return {"att_hp_after": att_hp_after, "def_hp_after": def_hp_after}
