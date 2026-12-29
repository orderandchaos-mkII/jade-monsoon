class_name CardText
extends RefCounted

## The catalog, hand, pack reveal and dossier all describe the same rules.
const ABILITIES := {
	"ablative": "Once, stop up to two damage to your formation when every attacker is beyond return range. The plate breaks only if it stops damage. Shields do not stack.",
	"pavise": "Stop one damage per battle when every attacker is beyond your formation’s return range. A closer attacker can bypass this. Only the strongest shield applies.",
	"vanguard": "Also deploy two hexes from an active HQ or forward base. The hex must be supplied, visible, empty and clear of adjacent enemy forces or structures.",
	"infiltrate": "Also deploy on a visible empty hex in the enemy half, three or more hexes from their HQ. Radar blocks insertion. Arrive exposed with movement and covert orders spent. You can still attack.",
	"sortie": "Gain one movement point when starting on or beside an active friendly outpost or firebase.",
	"spore_step": "Gain one movement point when starting in Stealth on or beside spore terrain.",
	"camouflage": "When equipped, enter Stealth if legal. This uses the cloak and attack for the round. An already hidden force keeps its attack.",
	"decoy": "When defending against a force with Sniper, stop one damage once. The decoy breaks only when used. Shields do not stack.",
	"reactive": "Stop one unblocked critical hit when defending, then spend the plate. Shields do not stack.",
	"heliport": "Once per round, deploy paid tier I or II infantry or recon within two hexes. Use a visible empty landing clear of adjacent enemies. All airfields share this order. Ion storms ground flights.",
	"airbridge": "Once per round, fly paid tier I infantry to a visible empty hex within two, clear of adjacent enemies. All airfields share this order. Ion storms ground flights.",
	"river_landing": "Once per round, deploy paid tier I or II infantry or recon on a supplied, visible, empty river hex within three of HQ. Enemy adjacency blocks landing.",
	"assembly": "Once per round across all Hulks, deploy paid tier I or II infantry or recon beside a supplied Hulk. The landing must be supplied, visible, empty and clear of adjacent enemies.",
	"signing_bonus": "Get 1 Manpower back after your first successful enclave bribe if you paid at least two resources after discounts.",
	"resin_rebate": "Get 1 Resin back the first time you pay Resin to attach Tech. Pay the full cost first. Once per game.",
	"tech_cache": "On construction, draw the next Tech in deck order if available. Pay and attach it separately.",
	"tech_source": "If you hold no Tech when you build this lab, draw the next one in deck order if available. Pay and attach it separately.",
	"free_doctrine": "Your first Core waives the Resin cost of your next Develop Tactic order. You still need active doctrine and room in hand.",
	"pulse_scan": "On the round you build this relay, active radar projects sight one hex farther. Ridges still obstruct sight and smoke still blocks bombardment.",
	"spore_relay": "You may also build this on spore terrain occupied by your own army one hex beyond the supply line.",
	"airlift": "Fly past ground forces and beyond supply. Indirect artillery cannot target aircraft. Enemy aircraft and Anti-Air can block the route.",
	"anti_air": "Block overflight. Against Airlift, add one hit when attacking or one counter when able to return fire.",
	"artillery_barrage": "Gain one attack die and activate Surge. Ignore Heavy Armor and add two crits against it, or two counters when able to return fire. A facility gets no extra bombardment order.",
	"assassinate": "Target an enemy hero within two hexes. A successful roll deals 2 damage plus the margin of success.",
	"auto_foundry": "Your HQ produces an extra Alloy instead of a second Juice each round.",
	"breakthrough": "Direct one damage past defenders into a structure. When the front line falls, damage can spill into the back row.",
	"bribe_master": "Reduce the largest component of an enclave bribe by one. Pay at least one resource. This discount does not stack with another source such as a Kuronoir HQ.",
	"combined_arms": "Bring two different unit subtypes to one battle to gain one attack die and activate Surge.",
	"command_aura": "Two attacking units or a joint assault activate Surge. Your HQ produces a second Resin instead of a second Juice.",
	"defoliate": "Strip defensive cover from canopy and spore terrain. You can also clear a nearby hex during Operations.",
	"drop_pod": "Deploy on a visible hex within five hexes of HQ. An active airbase extends the range to seven from either site. Ion storms block drops.",
	"flanker": "Attack the same hex with at least two armies to gain two extra attack dice and activate Surge.",
	"hand_plus_1": "Raises the hand limit to nine. Rusted primary decks already have this limit. Extra copies do not stack.",
	"harvest_bonus": "This collector generates one extra resource of the node’s type each round.",
	"heavy_armor": "Prevent one of two or more ordinary hits. Enemy Siege and Barrage bypass this protection and gain two crits or two return counters against Heavy Armor.",
	"mobile_spawn": "Deploy troops into open cargo slots while supplied. No orbital drop. This force can move up to three hexes beyond supply.",
	"orbital_drop_doctrine": "Tier I and II infantry can use Drop Pod deployment. Ion storms block orbital drops.",
	"pillage": "Gain one Resin after winning an assault as the attacker.",
	"radar_array": "Improve detection, see through smoke and counter ambushes under radar cover. Ion storms disable radar.",
	"regen": "Recover one lost HP per upkeep while supplied. Disabled structures cannot regenerate.",
	"river_mastery": "Cross rivers without the movement penalty. Gain an extra die when fighting on river terrain.",
	"sabotage": "Disable a visible enemy facility within two hexes for two rounds on success. HQs are immune.",
	"scientist": "Attach more than one Tech per round without a Lab.",
	"scrap_reclaim": "Recover one Alloy after a battle in which you lost at least one permanent piece.",
	"shadow_ledger": "Your first covert operation each round costs no Juice.",
	"siege": "Gain two crits against structures and direct up to two damage past a screen. Also bypass Heavy Armor and gain two crits or two return counters against it.",
	"sniper": "Direct one damage at the enemy hero before the front line, or at the back row if no hero is present.",
	"spore_harvest": "Your HQ produces a second Resin instead of a second Juice each round.",
	"spore_nexus": "Supplied units and heroes on canopy or spore terrain recover one lost HP during upkeep.",
	"spore_reclaim": "Survive a victorious assault and advance into the captured hex to spread spores and gain one Resin.",
	"spy": "The operative needs at least one Stealth. Tap an enemy HQ or facility within two hexes to reveal their hand and resources for three rounds on success.",
	"stealth_strike": "Attack from stealth for one extra attack die and Surge. Radar cover cancels this ambush bonus.",
	"suppress": "Activate Surge and remove one enemy die if they have a back row, leaving at least one. When attacking, prevent one point of weapon return fire.",
	"tactic_supply": "Unlock Develop Tactic during Operations.",
	"tactician": "Unlock Develop Tactic without building a College.",
	"volatile": "When destroyed, deal one damage to the opposing force. Volatile losses deal up to two damage per side in each battle.",
}

const TIMINGS := {
	"counter": "COUNTER",
	"pre_combat": "BEFORE DICE",
	"action_op": "OPERATIONS",
	"action_or_pre": "OPERATIONS OR BEFORE DICE",
	"post_roll": "AFTER DICE",
	"any_stack": "EITHER COMBAT WINDOW",
}

const BONUS_LABELS := {
	"attack": "ATK", "defense": "DEF", "hp": "HP", "stealth": "STL", "recon": "RECON", "transport_capacity": "CAP",
}


static func title(card: Dictionary, foil: bool) -> String:
	var prefix := ""
	if foil:
		prefix = "✦ " if card.get("rarity") == "epic" else "★ "
	return prefix + str(card.get("name", "Unknown")).to_upper()


static func faction_tag(card: Dictionary) -> String:
	var factions: Array = card.get("coalition_factions", [])
	if factions.size() >= 2:
		return "%s·%s" % [factions[0].left(3).to_upper(), factions[1].left(3).to_upper()]
	var faction := str(card.get("faction", "neutral"))
	return "MERC" if faction == "neutral" else faction.left(3).to_upper()


static func subheader(card: Dictionary) -> String:
	var subtype := str(card.get("subtype", card.get("card_type", "unit")))
	return "%s.T%d · %s" % [faction_tag(card), int(card.get("tier", 1)), label(subtype)]


static func label(keyword: String) -> String:
	return "HAND +1" if keyword == "hand_plus_1" else keyword.replace("_", " ").to_upper()


static func equipment(entity: Dictionary) -> String:
	var counts := {}
	for item in entity.get("attached_tech", []):
		counts[item] = int(counts.get(item, 0)) + 1
	var names: PackedStringArray = []
	for item in counts:
		names.append("%s ×%d" % [item, counts[item]] if counts[item] > 1 else str(item))
	return " · ".join(names)


static func facility_rule(card: Dictionary, detailed := false) -> String:
	match card.get("facility_kind"):
		"collector":
			if detailed:
				return "Build on a supplied resource node to collect its yield each round. Amber Surge adds one more."
			return "HARVEST RESOURCE NODE"
		"firebase", "outpost":
			if detailed:
				return "Build on an open hex beside a friendly unit at least two hexes from HQ. Deploy here or on adjacent supplied hexes."
			return "BUILD BESIDE ADVANCED UNIT · SUPPLY %d" % int(card.get("supply_range", 2))
		"market":
			if detailed:
				return "Once per round, trade two of one resource for one of another."
			return "TRADE 2 FOR 1 · ONCE PER ROUND"
		"silo":
			if detailed:
				return "Once per round, spend 1 Juice to deal 1 damage to a spotted ground target %d–%d hexes away. Smoke blocks fire. Barrage only applies in combat." % [MatchEngine.ARTILLERY_MIN_RANGE, MatchEngine.SILO_BOMBARD_RANGE]
			return "BOMBARD %d–%d · 1 DMG · 1 JU" % [MatchEngine.ARTILLERY_MIN_RANGE, MatchEngine.SILO_BOMBARD_RANGE]
		"airbase":
			if detailed:
				return "Drop Pod troops and infantry with Drop Doctrine can land on visible hexes up to seven hexes from this airbase or HQ. Ion storms block drops."
			return "EXTEND ORBITAL DROPS TO 7"
		"wormhole":
			if detailed:
				return "Produce one extra Resin each round."
			return "+1 RESIN PER ROUND"
		"lab":
			if detailed:
				return "Attach more than one Tech per round. Each attachment takes one order."
			return "UNLIMITED TECH ORDERS"
		"intel":
			if detailed:
				return "Spot nearby enemy forces with %d Recon." % int(card.get("recon", 0))
			return "RECON %d" % int(card.get("recon", 0))
		"college":
			if detailed:
				return "Once per round, spend 1 Resin to draw the next Tactic or Event from your deck."
			return "UNLOCK DEVELOP TACTIC"
	return ""


static func effect_rule(card: Dictionary) -> String:
	var effect: Dictionary = card.get("effect", {})
	match effect.get("type"):
		"salvage_hero", "salvage_unit", "reanimate_husk":
			var source := "both discards" if effect.type == "reanimate_husk" else "your discard"
			return "Automatically recover the eligible card in %s with the highest total Attack, Defense and remaining HP. Pay again to deploy. If recovery fails, gain 2 Alloy, 1 Resin and draw one if possible." % source
		"weather_squall":
			return "Aircraft use ground movement and lose one Recon like other forces. They remain aircraft for Anti-Air and indirect targeting."
		"counter_top":
			var info := "Cancel one eligible opposing card on the stack. No ongoing protection."
			if effect.get("intercept", false):
				info += " A successful counter privately lists the combat cards left in the enemy hand in this battle’s log."
			return info
		"cancel_and_heal":
			return "Heals each wounded participant on your side without extracting them." + (" When defending, remove one disabled round from the participating structure." if effect.has("repair") else "")
		"bonus_fate":
			return "Grants rerolls for misses. No smoke or extraction. Unspent Fate expires after combat."
		"silence_fate":
			return "Both sides lose unspent Fate. A reroll already on the stack still resolves."
		"air_strike", "damage_both_front", "sniper_strike":
			return "Fixed card hits work at any distance, even with zero return fire. Blocks, armor and wards still apply. This does not grant Barrage."
		"add_attack_dice", "add_defense_dice", "add_defense_and_cancel", "bounty_on_win":
			return "Roll attack dice when attacking or defense dice when defending. Outranged defenders still roll for blocks. No extra weapon keywords."
		"defoliate_barrage", "terraform_combat":
			return "The terrain change persists and affects the defender’s cover. The caster gains dice for their own side."
	return ""


static func body(card: Dictionary, detailed := false) -> String:
	var parts: Array[String] = []
	var kind := str(card.get("card_type", "unit"))
	if kind == "tech":
		var bonuses: Dictionary = card.get("bonuses", {})
		for key in BONUS_LABELS:
			if int(bonuses.get(key, 0)) > 0:
				parts.append("+%d %s" % [int(bonuses[key]), BONUS_LABELS[key]])
		for ability in bonuses.get("abilities", []):
			parts.append(label(ability))
		return ("ATTACH TO ARMY · " if detailed else "") + " · ".join(parts)
	if kind in ["tactic", "event"]:
		if MatchEngine.is_smoke_cover_card(card):
			if detailed:
				return "OPERATIONS · Place smoke on an explored hex to block long-range fire. AFTER DICE · Extract your force and prevent casualties on both sides."
			return "PLACE SMOKE OR EXTRACT FORCE"
		if detailed:
			var timing := str(card.get("timing", "post_roll" if kind == "tactic" else "any_stack"))
			parts.append(TIMINGS.get(timing, label(timing)))
		if card.get("uncounterable", false):
			parts.append("UNCOUNTERABLE")
		parts.append(CombatResolver.describe_card_effect(card))
		return " · ".join(parts)
	if kind == "facility":
		parts.append(facility_rule(card))
	elif kind == "hq" or int(card.get("supply_range", 0)) > 0:
		parts.append("SUPPLY %d" % int(card.get("supply_range", 0)))
	var capacity := int(card.get("transport_capacity", 0))
	if capacity > 0:
		parts.append("CARRIER CAP %d" % capacity)
	for ability in card.get("abilities", []):
		if ability != "tactic_supply" or card.get("facility_kind") != "college":
			parts.append(label(ability))
	return " · ".join(parts) if not parts.is_empty() else "RECON %d" % int(card.get("recon", 0))


static func combat_badge(card: Dictionary, side: String, battle: Dictionary) -> String:
	var effect: Dictionary = card.get("effect", {})
	match effect.get("type"):
		"cancel_hits", "cancel_and_fate", "cancel_and_heal":
			return "−" + CombatResolver.hit_count_text(CombatResolver.ward_strength(effect, side, battle))
		"damage_both_front":
			return "%d TO BOTH" % int(effect.value)
		"air_strike":
			return "+" + CombatResolver.hit_count_text(int(effect.value))
		"sniper_strike":
			return "+%d SNIPER" % int(effect.impact)
		"bonus_fate":
			if CombatResolver.fate_reroll_indices(battle, side).is_empty():
				return "NO MISSES"
		"add_attack_dice", "add_defense_dice", "add_defense_and_cancel", "terraform_combat", "defoliate_barrage":
			return "+%d %s" % [int(effect.get("dice", effect.get("value", 0))), "DEF" if side == "defender" else "ATK"]
	return "▶ PLAY"


static func combat_hint(card: Dictionary, side: String, battle: Dictionary) -> String:
	var lines := [CombatResolver.describe_card_effect(card, side, battle)]
	var effect: Dictionary = card.get("effect", {})
	match effect.get("type"):
		"damage_both_front", "air_strike", "sniper_strike":
			if side == "defender" and battle.get("def_outranged", false):
				lines.append("Card hits still apply. Your weapons cannot fire back.")
			if effect.type == "damage_both_front":
				lines.append("Your own force also takes hits. Blocks and wards still apply.")
		"silence_fate":
			lines.append("Rerolls already on the stack can still resolve.")
		"bonus_fate":
			var eligible := CombatResolver.fate_reroll_indices(battle, side).size()
			lines.append("Next reroll can change %d dice." % eligible if eligible else "No misses to reroll unless new dice are added.")
		"defoliate_barrage", "terraform_combat":
			lines.append("The terrain change affects the defender’s cover and persists after combat.")
		"counter_top", "hijack_top":
			var target := CombatResolver.get_top_counter_target(battle, side)
			if not target.is_empty():
				lines.append("Target · " + str(target.get("title", target.get("card", {}).get("name", "enemy card"))))
	return "\n".join(lines)


static func action_label(card: Dictionary) -> String:
	match str(card.get("card_type", "")):
		"hq":
			return "BASE"
		"event", "tactic":
			if MatchEngine.is_smoke_cover_card(card):
				return "OPS / POST"
			var timing := str(card.get("timing", "post_roll" if card.card_type == "tactic" else "any_stack"))
			if timing == "action_or_pre":
				return "OPS / PRE"
			if timing == "any_stack":
				return "COMBAT"
			return TIMINGS.get(timing, "COMBAT")
	return "OPERATIONS"


## Split a phone-sized card title once at a word boundary. Automatic wrapping
## may trim the second line at fractional canvas scales.
static func fit_hand_title(line: Label, font: Font) -> void:
	var best := line.text
	var width := font.get_string_size(best, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	if width > line.size.x:
		for i in line.text.length():
			if line.text[i] != " ":
				continue
			var title := line.text.left(i) + "\n" + line.text.substr(i + 1)
			var longest := font.get_multiline_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
			if longest < width:
				best = title
				width = longest
	line.text = best
	line.add_theme_constant_override("line_spacing", -3)
	fit_line(line, font, 18, 14)


## Reduce the size for long names and condense only the remaining overflow.
static func fit_line(line: Label, font: Font, preferred: int, minimum: int) -> void:
	var width := line.size.x
	var font_size := preferred
	var measured := font.get_multiline_string_size(line.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	while measured > width and font_size > minimum:
		font_size -= 1
		measured = font.get_multiline_string_size(line.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	line.add_theme_font_override("font", font)
	line.add_theme_font_size_override("font_size", font_size)
	if measured > width:
		line.size.x = ceilf(measured) + 1.0
		line.scale.x = width / line.size.x
