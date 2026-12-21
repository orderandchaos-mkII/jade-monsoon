class_name CombatResolver
extends RefCounted

## Front/Back Row tactical combat engine with 50/50 tactical dice pools, Command Rating penalties,
## Ambush / Artillery / Engagement phases, and a true two-window LIFO Combat Stack & Priority system:
##   Window 1 ("pre_combat"): Review armies & terrain, cast Supply Drops, Flash Reinforcements,
##            Pre-Combat Events, or Counter-ECM onto the LIFO Stack BEFORE engagement dice roll.
##   Window 2 ("post_roll"):  Engagement dice roll & preview tentative damage on the stack; spend
##            Hero Fate or cast Combat Tactics, Wards, Extractions, or Counter-ECM before casualties apply.


static func roll_tactical_dice(dice_count: int, rng: RandomNumberGenerator) -> Dictionary:
	var n := clampi(dice_count, 1, 12)
	var rolls: Array[int] = []
	var hits := 0
	for _i in range(n):
		var face := rng.randi_range(1, 6)
		rolls.append(face)
		if face >= 4: # 50/50 symbol vs blank
			hits += 1
	return {"dice": n, "rolls": rolls, "hits": hits}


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


static func effective_command_rating(owner_player: Dictionary, hero: Dictionary, has_base: bool) -> int:
	var base_cr := 3 if str(owner_player.get("primary_faction", "")) == "solari" else 2
	if not hero.is_empty():
		base_cr = maxi(base_cr, int(hero.get("command_rating", base_cr)))
	if has_base:
		base_cr += 1
	return base_cr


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

	# Aggregate all converging attacking armies committed to this battle!
	var att_units: Array = []
	var att_hero: Dictionary = {}
	var any_stealthed := false
	var primary_att_id := ""
	var primary_from := target_key
	var valid_att_ids: Array[String] = []

	for raw_aid in attacker_army_ids:
		var aid := str(raw_aid)
		if not state["armies"].has(aid):
			continue
		var a: Dictionary = state["armies"][aid]
		if int(a["owner"]) != attacker_idx:
			continue
		valid_att_ids.append(aid)
		if primary_att_id == "":
			primary_att_id = aid
			primary_from = str(from_keys.get(aid, HexMath.key(Vector2i(int(a["x"]), int(a["y"])))))
		for u in a.get("units", []):
			att_units.append(u.duplicate(true))
		if att_hero.is_empty() and not a.get("hero", {}).is_empty():
			att_hero = a["hero"].duplicate(true)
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
	var def_cr := 3
	if not is_neutral:
		def_cr = effective_command_rating(state["players"][defender_idx], def_hero, not def_facility.is_empty())

	var att_overstack := maxi(0, att_units.size() - att_cr)
	var def_overstack := maxi(0, def_units.size() - def_cr)

	var att_fate := int(att_hero.get("fate", 0))
	var def_fate := int(def_hero.get("fate", 0))
	if not def_facility.is_empty():
		def_fate += int(def_facility.get("fate", 0))

	var combat := {
		"active": true,
		"stage": "pre_combat",  # "pre_combat" -> "post_roll" -> "resolved"
		"attacker_idx": attacker_idx,
		"defender_idx": defender_idx,
		"is_neutral": is_neutral,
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
			"PRE-COMBAT DECLARATION at [%s] (%s): Review forces & cast Supply Drops, Reinforcements, or Instants." % [target_key, terrain.to_upper()]
		],
		"awaiting_priority": "",  # "defender", "attacker", or ""
		"defender_passed": false,
		"attacker_passed": false,
		"tentative_att_damage": 0,
		"tentative_def_damage": 0,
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
	combat["att_overstack"] = maxi(0, att_all.size() - int(combat["att_cr"]))
	combat["def_overstack"] = maxi(0, def_all.size() - int(combat["def_cr"]))
	var is_flank_assault: bool = combat.get("attacker_army_ids", []).size() >= 2
	var river_att: bool = str(combat["terrain"]) == "river" and _player_hq_has(state, int(combat["attacker_idx"]), "river_mastery")
	var river_def: bool = (not bool(combat["is_neutral"])) and str(combat["terrain"]) == "river" and _player_hq_has(state, int(combat["defender_idx"]), "river_mastery")
	combat["att_stats"] = _compute_side_power(
		combat["att_front"], combat["att_back"], combat["att_hero"],
		int(combat["att_overstack"]), str(combat["terrain"]), false,
		bool(combat["attacker_stealthed"]), int(combat["att_bonus_dice"]) + (1 if river_att else 0),
		is_flank_assault
	)
	combat["def_stats"] = _compute_side_power(
		combat["def_front"], combat["def_back"], combat["def_hero"],
		int(combat["def_overstack"]), str(combat["terrain"]), true,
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
	if bool(combat.get("att_force_sniper", false)):
		combat["att_stats"]["has_sniper"] = true
	if bool(combat.get("def_force_sniper", false)):
		combat["def_stats"]["has_sniper"] = true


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

	for u in front:
		var a := int(u.get("attack", 1))
		var d := int(u.get("defense", 1))
		if int(u.get("tier", 1)) >= 3 and str(u.get("card_type", "")) == "unit":
			apex_hits += 1
		if combined and _has_ability(u, "combined_arms"):
			a += 2
		if was_stealthed and _has_ability(u, "stealth_strike"):
			ambush_bonus += 2
		if _has_ability(u, "artillery_barrage"):
			barrage_bonus += 1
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
		if _has_ability(u, "pillage"):
			has_pillage = true
		if is_flanking and _has_ability(u, "flanker"):
			flank_dice = 2
		atk_pool += maxi(1, a - overstack)
		def_pool += maxi(1, d - overstack)

	for u in back:
		var rng_stat := int(u.get("range", 1))
		var a := int(u.get("attack", 1)) if rng_stat >= 2 else 0
		if int(u.get("tier", 1)) >= 3 and str(u.get("card_type", "")) == "unit":
			apex_hits += 1
		if combined and rng_stat >= 2 and _has_ability(u, "combined_arms"):
			a += 1
		if _has_ability(u, "artillery_barrage"):
			barrage_bonus += 2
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
		if _has_ability(u, "pillage"):
			has_pillage = true
		atk_pool += maxi(0, a - overstack)
		def_pool += maxi(0, int(u.get("defense", 1)) / 2)

	if not hero.is_empty():
		atk_pool += int(hero.get("attack", 2)) / 2
		def_pool += int(hero.get("defense", 2)) / 2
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

	if is_defender:
		def_pool += HexMath.terrain_defense_mod(terrain) * 2
	if terrain == "clearing" and not is_defender:
		for u in front:
			if str(u.get("subtype", "")) == "armor":
				atk_pool += 1

	var scaled_atk := clampi(int(roundf(float(atk_pool + ambush_bonus + barrage_bonus) * 0.55)) + bonus_dice + flank_dice, 1, 12)
	var scaled_def := clampi(int(roundf(float(def_pool) * 0.55)) + (bonus_dice if is_defender else 0), 1, 12)

	return {
		"atk_dice": scaled_atk,
		"def_dice": scaled_def,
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

	if int(att_stats["ambush_bonus"]) > 0:
		combat["phase_log"].append("AMBUSH PHASE: Stealthed strike adds +%d ambush power!" % int(att_stats["ambush_bonus"]))
	if int(att_stats["barrage_bonus"]) > 0 or int(def_stats["barrage_bonus"]) > 0:
		combat["phase_log"].append("BARRAGE PHASE: Long-range artillery & air support opens fire.")
	if int(att_stats.get("apex_hits", 0)) > 0:
		combat["phase_log"].append("APEX FIREPOWER: Attacker Tier III war-machine locks +%d auto-hit!" % int(att_stats["apex_hits"]))
	if int(def_stats.get("apex_hits", 0)) > 0:
		combat["phase_log"].append("APEX FIREPOWER: Defender Tier III war-machine locks +%d auto-hit!" % int(def_stats["apex_hits"]))
	if int(att_stats.get("aa_hits", 0)) > 0:
		combat["phase_log"].append("FLAK BARRAGE: Attacker Anti-Air locks +1 hit vs Airlift!")
	if int(def_stats.get("aa_hits", 0)) > 0:
		combat["phase_log"].append("FLAK BARRAGE: Defender Anti-Air locks +1 hit vs Airlift!")
	if int(att_stats.get("siege_hits", 0)) > 0:
		combat["phase_log"].append("BUNKER-BUSTER: Siege force inflicts +2 bonus impact vs Fortifications!")
	if int(att_stats.get("flank_dice", 0)) > 0:
		combat["phase_log"].append("PINCER FLANK: Converging armies unlock +2 Flanker dice!")

	combat["att_roll"] = roll_tactical_dice(int(att_stats["atk_dice"]), rng)
	combat["def_roll"] = roll_tactical_dice(int(def_stats["def_dice"]), rng)
	combat["stage"] = "post_roll"
	combat["defender_passed"] = false
	combat["attacker_passed"] = false

	_recalc_tentative_damage(combat)
	combat["phase_log"].append(
		"ENGAGEMENT ROLL: Attacker %d/%d hits vs Defender %d/%d saves (Damage on Stack -> Def: %d, Att: %d)." % [
			int(combat["att_roll"]["hits"]), int(combat["att_roll"]["dice"]),
			int(combat["def_roll"]["hits"]), int(combat["def_roll"]["dice"]),
			int(combat["tentative_att_damage"]), int(combat["tentative_def_damage"])
		]
	)


static func _recalc_tentative_damage(combat: Dictionary) -> void:
	if str(combat.get("stage", "")) == "pre_combat":
		combat["tentative_att_damage"] = 0
		combat["tentative_def_damage"] = 0
		return
	var att_apex := int(combat.get("att_stats", {}).get("apex_hits", 0)) + int(combat.get("att_stats", {}).get("aa_hits", 0))
	var def_apex := int(combat.get("def_stats", {}).get("apex_hits", 0)) + int(combat.get("def_stats", {}).get("aa_hits", 0))
	var att_siege := int(combat.get("att_stats", {}).get("siege_hits", 0))
	var att_hits := int(combat["att_roll"].get("hits", 0)) + int(combat["att_bonus_damage"]) + att_apex
	var def_hits := int(combat["def_roll"].get("hits", 0)) + int(combat.get("def_bonus_damage", 0)) + def_apex
	var def_cancel := int(combat.get("def_cancel_hits", 0))
	var att_cancel := int(combat.get("att_cancel_hits", 0))

	var dmg_to_def := maxi(0, att_hits - def_hits + 1 + att_siege - def_cancel)
	if att_hits <= 0 and att_siege <= 0:
		dmg_to_def = 0
	var dmg_to_att := maxi(0, def_hits - att_hits + 1 - att_cancel)
	if def_hits <= 0:
		dmg_to_att = 0

	if bool(combat.get("def_stats", {}).get("has_heavy", false)) and int(combat.get("att_stats", {}).get("barrage_bonus", 0)) == 0 and dmg_to_def > 1:
		dmg_to_def -= 1
	if bool(combat.get("att_stats", {}).get("has_heavy", false)) and int(combat.get("def_stats", {}).get("barrage_bonus", 0)) == 0 and dmg_to_att > 1:
		dmg_to_att -= 1

	combat["tentative_att_damage"] = dmg_to_def
	combat["tentative_def_damage"] = dmg_to_att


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
			var parts: Array[String] = []
			var rdict: Dictionary = eff.get("resources", {})
			for rk in ["manpower", "alloy", "juice", "resin"]:
				if int(rdict.get(rk, 0)) > 0:
					parts.append("+%d%s" % [int(rdict[rk]), str(ThemePalette.RESOURCE_SHORT.get(rk, rk.substr(0, 2).to_upper()))])
			if int(eff.get("heal", 0)) > 0:
				parts.append("+%d HP" % int(eff["heal"]))
			if int(eff.get("draw", 0)) > 0:
				parts.append("DRAW %d" % int(eff["draw"]))
			if int(eff.get("bonus_dice", 0)) > 0:
				parts.append("+%d ATK DIE" % int(eff["bonus_dice"]))
			if int(eff.get("bonus_def_dice", 0)) > 0:
				parts.append("+%d DEF DIE" % int(eff["bonus_def_dice"]))
			return "SUPPLY DROP: " + " · ".join(parts)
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

	if choice == "pass":
		if side == "defender":
			combat["defender_passed"] = true
			combat["phase_log"].append("PRIORITY: Defender passes.")
		else:
			combat["attacker_passed"] = true
			combat["phase_log"].append("PRIORITY: Attacker passes.")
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
			"summary": "Re-roll up to 3 blank tactical dice",
			"countered": false,
		}
		combat["stack"].append(item)
		combat["defender_passed"] = false
		combat["attacker_passed"] = false
		combat["phase_log"].append("STACK [+]: %s commits [HERO FATE] to the Stack!" % side.to_upper())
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
		combat["phase_log"].append("STACK [+]: %s casts [%s] (%s)%s!" % [side.to_upper(), str(card["name"]), item["summary"], target_note])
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
		var roll_key := "def_roll" if side == "defender" else "att_roll"
		var r: Dictionary = combat[roll_key]
		var rerolled := 0
		var gained := 0
		var new_rolls: Array = r.get("rolls", []).duplicate()
		for i in range(new_rolls.size()):
			if int(new_rolls[i]) < 4 and rerolled < 3:
				var nf := rng.randi_range(1, 6)
				new_rolls[i] = nf
				rerolled += 1
				if nf >= 4:
					gained += 1
		r["rolls"] = new_rolls
		r["hits"] = int(r.get("hits", 0)) + gained
		combat[roll_key] = r
		_recalc_tentative_damage(combat)
		combat["resolved_stack"].append({
			"title": "HERO FATE REROLL",
			"side": side,
			"card_id": "",
			"summary": "Re-rolled %d blanks -> +%d hits" % [rerolled, gained],
			"status": "resolved",
			"stage": stage,
		})
		combat["phase_log"].append("RESOLVES [HERO FATE] (%s): Re-rolled %d blanks -> +%d successes! (DMG Def:%d / Att:%d)" % [
			side.to_upper(), rerolled, gained, int(combat["tentative_att_damage"]), int(combat["tentative_def_damage"])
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
			combat["phase_log"].append("RESOLVES [%s]: %s pops smoke & extracts cleanly without casualties!" % [cname, side.to_upper()])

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
					var ex_sf := roll_tactical_dice(sdv, rng)
					var rksf := "def_roll" if side == "defender" else "att_roll"
					combat[rksf]["hits"] = int(combat[rksf]["hits"]) + int(ex_sf["hits"])
					combat[rksf]["dice"] = int(combat[rksf]["dice"]) + sdv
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
				var extra := roll_tactical_dice(val, rng)
				var rk2 := "att_roll" if side == "attacker" else "def_roll"
				combat[rk2]["hits"] = int(combat[rk2]["hits"]) + int(extra["hits"])
				combat[rk2]["dice"] = int(combat[rk2]["dice"]) + val
				combat["phase_log"].append("RESOLVES [%s]: +%d dice -> +%d hits!" % [cname, val, int(extra["hits"])])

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
				var extra2 := roll_tactical_dice(val, rng)
				var rk3 := "def_roll" if side == "defender" else "att_roll"
				combat[rk3]["hits"] = int(combat[rk3]["hits"]) + int(extra2["hits"])
				combat[rk3]["dice"] = int(combat[rk3]["dice"]) + val
				combat["phase_log"].append("RESOLVES [%s]: +%d defense dice -> +%d saves!" % [cname, val, int(extra2["hits"])])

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
				var ex := roll_tactical_dice(dv, rng)
				var rkey := "def_roll" if side == "defender" else "att_roll"
				combat[rkey]["hits"] = int(combat[rkey]["hits"]) + int(ex["hits"])
				combat[rkey]["dice"] = int(combat[rkey]["dice"]) + dv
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
				if stage == "post_roll":
					combat["def_roll"]["hits"] = int(combat["def_roll"]["hits"]) + val
				else:
					combat["def_bonus_dice"] = int(combat["def_bonus_dice"]) + val
					_recompute_preview_stats(state, combat)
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
					var ex := roll_tactical_dice(dv, rng)
					combat["att_roll"]["hits"] = int(combat["att_roll"]["hits"]) + int(ex["hits"])
					combat["att_roll"]["dice"] = int(combat["att_roll"]["dice"]) + dv
			else:
				combat["def_force_sniper"] = true
				if stage == "pre_combat":
					combat["def_bonus_dice"] = int(combat["def_bonus_dice"]) + dv + imp
					_recompute_preview_stats(state, combat)
				else:
					var ex2 := roll_tactical_dice(dv, rng)
					combat["def_roll"]["hits"] = int(combat["def_roll"]["hits"]) + int(ex2["hits"]) + imp
					combat["def_roll"]["dice"] = int(combat["def_roll"]["dice"]) + dv
			combat["phase_log"].append("RESOLVES [%s]: Precision sniper contract (+%d impact, +%d dice)!" % [cname, imp, dv])

		_:
			combat["att_bonus_damage"] = int(combat["att_bonus_damage"]) + 1
			combat["phase_log"].append("RESOLVES [%s]: Tactical edge (+1 impact)." % cname)

	combat["resolved_stack"].append({
		"title": cname.to_upper(),
		"side": side,
		"card_id": str(card.get("id", "")),
		"summary": res_summary,
		"status": res_status,
		"stage": stage,
	})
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
				state["armies"].erase(def_army_id)
			else:
				state["armies"][def_army_id]["units"] = remaining_def_units
				state["armies"][def_army_id]["hero"] = combat["def_hero"]
		elif not remaining_def_units.is_empty() or not combat["def_hero"].is_empty():
			# Defender reinforced a facility-only hex via Flash Drop! Create real garrison army!
			var tpos_d := HexMath.parse_key(target_key)
			var new_def_id := "army_reinf_%d" % (state["armies"].size() + 700)
			state["armies"][new_def_id] = {
				"id": new_def_id,
				"owner": int(combat["defender_idx"]),
				"x": tpos_d.x,
				"y": tpos_d.y,
				"units": remaining_def_units,
				"hero": combat["def_hero"],
				"stealthed": false,
				"moved_this_round": true,
				"committed_to": "",
			}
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

	# Update Attacker army(ies) in MatchState (merge secondary converging flanks into primary attacker)
	var att_army_id := str(combat["attacker_army_id"])
	for extra_aid in combat.get("attacker_army_ids", []):
		var eaid := str(extra_aid)
		if eaid != att_army_id and state["armies"].has(eaid):
			state["armies"].erase(eaid)

	var attacker_wiped: bool = remaining_att_units.is_empty() and combat["att_hero"].is_empty()
	if attacker_wiped:
		if state["armies"].has(att_army_id):
			state["armies"].erase(att_army_id)
		combat["phase_log"].append("ATTACKER ELIMINATED in the jungle assault.")
	elif state["armies"].has(att_army_id):
		state["armies"][att_army_id]["units"] = remaining_att_units
		state["armies"][att_army_id]["hero"] = combat["att_hero"]
		state["armies"][att_army_id]["stealthed"] = false
		state["armies"][att_army_id]["committed_to"] = ""
		var has_reclaim := false
		for u in remaining_att_units:
			if _has_ability(u, "spore_reclaim"):
				has_reclaim = true
				break
		if defender_wiped:
			var tpos := HexMath.parse_key(target_key)
			state["armies"][att_army_id]["x"] = tpos.x
			state["armies"][att_army_id]["y"] = tpos.y
			if tile["is_grove"]:
				tile["owner"] = int(combat["attacker_idx"])
			if has_reclaim:
				tile["terrain"] = "spore"
				state["players"][int(combat["attacker_idx"])]["resources"]["resin"] = int(state["players"][int(combat["attacker_idx"])]["resources"]["resin"]) + 1
				combat["phase_log"].append("SPORE RECLAIM: Hex blooms into Spore Field (+1 Resin).")
			combat["attacker_won"] = true
			combat["phase_log"].append("VICTORY: Attacker secures hex %s!" % target_key)
		else:
			combat["phase_log"].append("DEFENSE HOLDS: Attacker falls back to %s." % str(combat["from_key"]))

	combat["stage"] = "resolved"
	combat["resolved"] = true
	combat["active"] = false
	combat["awaiting_priority"] = ""
	combat["def_losses"] = def_res["losses"]
	combat["att_losses"] = att_res["losses"]

	var att_pidx: int = int(combat["attacker_idx"])
	var def_pidx: int = int(combat["defender_idx"])
	if att_pidx >= 0 and att_pidx < state["players"].size():
		for dead_ent in att_res["lost_entities"]:
			if not str(dead_ent.get("instance_id", "")).begins_with("reinf_"):
				var de_copy: Dictionary = dead_ent.duplicate(true)
				if not de_copy.has("id") and de_copy.has("card_id"):
					de_copy["id"] = str(de_copy["card_id"])
				state["players"][att_pidx]["discard"].append(de_copy)
		if not att_res["lost_entities"].is_empty() and _player_hq_has(state, att_pidx, "scrap_reclaim"):
			var rec_al: int = att_res["lost_entities"].size()
			state["players"][att_pidx]["resources"]["alloy"] = int(state["players"][att_pidx]["resources"]["alloy"]) + rec_al
			combat["phase_log"].append("SCRAP RECLAIM: Kiln HQ salvages +%d Alloy from fallen frames." % rec_al)
	if not bool(combat["is_neutral"]) and def_pidx >= 0 and def_pidx < state["players"].size():
		for dead_ent in def_res["lost_entities"]:
			if not str(dead_ent.get("instance_id", "")).begins_with("reinf_"):
				var de_copy2: Dictionary = dead_ent.duplicate(true)
				if not de_copy2.has("id") and de_copy2.has("card_id"):
					de_copy2["id"] = str(de_copy2["card_id"])
				state["players"][def_pidx]["discard"].append(de_copy2)
		if not def_res["lost_entities"].is_empty() and _player_hq_has(state, def_pidx, "scrap_reclaim"):
			var rec_al2: int = def_res["lost_entities"].size()
			state["players"][def_pidx]["resources"]["alloy"] = int(state["players"][def_pidx]["resources"]["alloy"]) + rec_al2
			combat["phase_log"].append("SCRAP RECLAIM: Kiln HQ salvages +%d Alloy from fallen frames." % rec_al2)

	# Pillage & Bounty victory triggers
	var att_won := bool(combat.get("attacker_won", false))
	if att_won and att_pidx >= 0 and bool(combat.get("att_stats", {}).get("has_pillage", false)):
		state["players"][att_pidx]["resources"]["resin"] = int(state["players"][att_pidx]["resources"]["resin"]) + 1
		state["players"][att_pidx]["resources"]["alloy"] = int(state["players"][att_pidx]["resources"]["alloy"]) + 1
		combat["phase_log"].append("PILLAGE: Victorious raiders loot +1 Alloy & +1 Resin!")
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


static func _has_ability(entity: Dictionary, ab: String) -> bool:
	return entity.get("abilities", []).has(ab)


static func _can_afford(res: Dictionary, cost: Dictionary) -> bool:
	for k in cost.keys():
		if int(res.get(k, 0)) < int(cost[k]):
			return false
	return true
