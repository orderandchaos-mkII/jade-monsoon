class_name CardText
extends RefCounted

## The catalog, hand, pack reveal and dossier all describe the same rules.
const ABILITIES := {
	"airlift": "Fly past ground forces and beyond supply. Indirect artillery cannot target aircraft. Enemy aircraft and Anti-Air can block the route.",
	"anti_air": "Block overflight. Against Airlift, add one hit when attacking or one counter when able to return fire.",
	"artillery_barrage": "Gain one attack die and activate Surge. Barrage also pierces Heavy Armor.",
	"assassinate": "Target an enemy hero within two hexes. A successful roll deals 2 damage plus the margin of success.",
	"auto_foundry": "Your HQ produces an extra Alloy instead of a second Juice each round.",
	"breakthrough": "Direct one damage past defenders into a structure. When the front line falls, damage can spill into the back row.",
	"bribe_master": "Reduce the largest component of an enclave bribe by one. The total cost stays at least one.",
	"combined_arms": "Bring two different unit subtypes to one battle to gain one attack die and activate Surge.",
	"command_aura": "Two attacking units or a joint assault activate Surge. Your HQ produces a second Resin instead of a second Juice.",
	"defoliate": "Strip defensive cover from canopy and spore terrain. You can also clear a nearby hex during Operations.",
	"drop_pod": "Deploy on a visible hex within five hexes of HQ. An active airbase extends the range to seven from either site. Ion storms block drops.",
	"flanker": "Attack the same hex with at least two armies to gain two extra attack dice and activate Surge.",
	"hand_plus_1": "Raises your hand limit to nine cards. Multiple copies do not increase it further.",
	"harvest_bonus": "This collector generates one extra resource of the node’s type each round.",
	"heavy_armor": "Prevent one damage from two or more unblocked hits. Siege and Artillery Barrage pierce this protection.",
	"mobile_spawn": "Deploy troops directly into open cargo slots while supplied. This force can move up to three hexes beyond supply.",
	"orbital_drop_doctrine": "Tier I and II infantry can use Drop Pod deployment. Ion storms block orbital drops.",
	"pillage": "Gain one Resin after winning an assault as the attacker.",
	"radar_array": "Improve detection, see through smoke and counter ambushes under radar cover. Ion storms disable radar.",
	"regen": "Recover one lost HP per upkeep while supplied. Disabled structures cannot regenerate.",
	"river_mastery": "Cross rivers without the movement penalty. Gain an extra die when fighting on river terrain.",
	"sabotage": "Disable a visible enemy facility within two hexes for two rounds on success. HQs are immune.",
	"scientist": "Attach more than one Tech per round without a Lab.",
	"scrap_reclaim": "Recover one Alloy after a battle in which you lost at least one permanent piece.",
	"shadow_ledger": "Your first covert operation each round costs no Juice.",
	"siege": "Gain two hits when attacking a structure. Up to two damage bypasses its screen. Siege also pierces Heavy Armor.",
	"sniper": "Direct one damage at the enemy hero before the front line, or at the back row if no hero is present.",
	"spore_harvest": "Your HQ produces a second Resin instead of a second Juice each round.",
	"spore_nexus": "Supplied units and heroes on canopy or spore terrain recover one lost HP during upkeep.",
	"spore_reclaim": "Survive a victorious assault and advance into the captured hex to spread spores and gain one Resin.",
	"spy": "Tap an enemy HQ or facility within two hexes. A successful wiretap reveals the opposing hand and resources for three rounds.",
	"stealth_strike": "Attack from stealth for one extra attack die and Surge. Radar cover cancels this ambush bonus.",
	"suppress": "Activate Surge and remove one enemy die if the opposing force has a back row. At least one die remains.",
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
	"attack": "ATK", "defense": "DEF", "hp": "HP", "stealth": "STL", "transport_capacity": "CAP",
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
				return "Once per round, spend 1 Juice to bombard a spotted ground target %d–%d hexes away. Smoke blocks fire." % [MatchEngine.ARTILLERY_MIN_RANGE, MatchEngine.SILO_BOMBARD_RANGE]
			return "BOMBARD %d–%d · 1 JU" % [MatchEngine.ARTILLERY_MIN_RANGE, MatchEngine.SILO_BOMBARD_RANGE]
		"airbase":
			if detailed:
				return "Drop eligible units on visible hexes up to seven hexes from this airbase or HQ. Ion storms block drops."
			return "ORBITAL DROP RANGE 7"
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
	var capacity := int(card.get("transport_capacity", 0))
	if capacity > 0:
		parts.append("CARRIER CAP %d" % capacity)
	for ability in card.get("abilities", []):
		if ability != "tactic_supply" or card.get("facility_kind") != "college":
			parts.append(label(ability))
	return " · ".join(parts) if not parts.is_empty() else "RECON %d" % int(card.get("recon", 0))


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
