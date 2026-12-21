class_name WardeckValidator
extends RefCounted

## Validates 1-3 faction Wardecks against budget, card count, tier coalition rules, and optional ownership.

const DEFAULT_BUDGET := 200
const MIN_CARDS := 30
const MAX_CARDS := 45
const MAX_COPIES_STANDARD := 3
const MAX_COPIES_UNIQUE := 1
const DECK_CODE_PREFIX := "JM1:"


static func validate(
	deck: Dictionary,
	card_db: Node,
	budget: int = DEFAULT_BUDGET,
	owned_collection: Dictionary = {},
	enforce_collection: bool = false
) -> Dictionary:
	card_db.ensure_loaded()
	var errors: Array[String] = []
	var factions_raw: Array = deck.get("factions", [])
	var factions: Array[String] = []
	for f in factions_raw:
		var fid := str(f)
		if not factions.has(fid):
			factions.append(fid)

	var primary_faction := str(deck.get("primary_faction", ""))
	if primary_faction == "" and not factions.is_empty():
		primary_faction = factions[0]

	if factions.size() < 1 or factions.size() > 3:
		errors.append("Coalition must include between 1 and 3 factions (found %d)." % factions.size())

	for fid in factions:
		if card_db.get_faction(fid).is_empty():
			errors.append("Unknown faction: %s" % fid)

	if not factions.has(primary_faction):
		errors.append("Primary faction '%s' must be part of the selected coalition." % primary_faction)

	# HQ validation
	var hq_id := str(deck.get("hq_id", ""))
	var hq_card: Dictionary = card_db.get_card(hq_id)
	if hq_card.is_empty():
		errors.append("Missing or unknown Command Firebase (HQ) card.")
	else:
		if str(hq_card.get("card_type", "")) != "hq":
			errors.append("HQ slot must be an HQ card (%s is %s)." % [hq_id, str(hq_card.get("card_type", ""))])
		if str(hq_card.get("faction", "")) != primary_faction:
			errors.append("HQ '%s' must belong to Primary Faction '%s'." % [str(hq_card.get("name", hq_id)), primary_faction])
		if enforce_collection and int(owned_collection.get(hq_id, 0)) < 1:
			errors.append("You do not own HQ card: %s" % str(hq_card.get("name", hq_id)))

	var coalition_size := factions.size()
	var total_cards := 0
	var total_points := 0
	var seen_counts: Dictionary = {}
	var tier_counts := {1: 0, 2: 0, 3: 0}
	var type_counts: Dictionary = {}

	for entry in deck.get("cards", []):
		var cid := str(entry.get("id", ""))
		var cnt := int(entry.get("count", 0))
		if cnt <= 0:
			continue
		var card: Dictionary = card_db.get_card(cid)
		if card.is_empty():
			errors.append("Unknown card ID in deck: %s" % cid)
			continue
		if str(card.get("card_type", "")) == "hq":
			errors.append("HQ card '%s' cannot be placed in main deck." % str(card.get("name", cid)))
			continue

		seen_counts[cid] = int(seen_counts.get(cid, 0)) + cnt
		var cfaction := str(card.get("faction", ""))
		var ctier := int(card.get("tier", 1))
		var is_unique := bool(card.get("unique", false))
		var max_allowed := MAX_COPIES_UNIQUE if is_unique else MAX_COPIES_STANDARD
		var gold_facs: Array = card.get("coalition_factions", [])

		if cfaction == "neutral":
			# Neutral Mercenary & Sector cards fit any 1-3 faction coalition (capped at Tier I-II!)
			if ctier > 2:
				errors.append("Neutral card '%s' exceeds Tier II limit." % str(card.get("name", cid)))
		elif gold_facs.size() >= 2:
			# Dual-Faction Coalition Gold card: deck must include BOTH factions (Tier I-II)
			for gf in gold_facs:
				if not factions.has(str(gf)):
					errors.append("Coalition Gold card '%s' requires both %s in your coalition." % [str(card.get("name", cid)), "/".join(gold_facs)])
					break
			if ctier > 2:
				errors.append("Coalition Gold card '%s' exceeds Tier II limit." % str(card.get("name", cid)))
		else:
			if not factions.has(cfaction):
				errors.append("Card '%s' belongs to '%s', outside your coalition." % [str(card.get("name", cid)), cfaction])
			# Coalition tier rules:
			# Mono (1): Tiers 1-3
			# Dual (2): Primary Tiers 1-3, Secondary Tiers 1-2
			# Tri (3): Tiers 1-2 only across all 3 factions
			if coalition_size == 2 and cfaction != primary_faction and ctier > 2:
				errors.append("Dual-faction secondary card '%s' exceeds Tier II limit." % str(card.get("name", cid)))
			elif coalition_size == 3 and ctier > 2:
				errors.append("Tri-faction coalition forbids Tier III card '%s'." % str(card.get("name", cid)))

		if int(seen_counts[cid]) > max_allowed:
			errors.append("Too many copies of '%s' (%d/%d)." % [str(card.get("name", cid)), int(seen_counts[cid]), max_allowed])

		if enforce_collection:
			var owned := int(owned_collection.get(cid, 0))
			if int(seen_counts[cid]) > owned:
				errors.append("Insufficient owned copies of '%s' (need %d, own %d)." % [str(card.get("name", cid)), int(seen_counts[cid]), owned])

		total_cards += cnt
		total_points += int(card.get("deck_points", 0)) * cnt
		tier_counts[ctier] = int(tier_counts.get(ctier, 0)) + cnt
		var ctype := str(card.get("card_type", "unit"))
		type_counts[ctype] = int(type_counts.get(ctype, 0)) + cnt

	if total_cards < MIN_CARDS:
		errors.append("Wardeck needs at least %d cards (currently %d)." % [MIN_CARDS, total_cards])
	if total_cards > MAX_CARDS:
		errors.append("Wardeck cannot exceed %d cards (currently %d)." % [MAX_CARDS, total_cards])
	if total_points > budget:
		errors.append("Wardeck exceeds %d point budget (currently %d pts)." % [budget, total_points])

	return {
		"valid": errors.is_empty(),
		"errors": errors,
		"stats": {
			"card_count": total_cards,
			"points": total_points,
			"budget": budget,
			"coalition_size": coalition_size,
			"base_initiative_dice": 4 if coalition_size == 1 else 3,
			"tier_counts": tier_counts,
			"type_counts": type_counts,
		}
	}


static func max_tier_for_faction(faction_id: String, coalition: Array, primary_faction: String) -> int:
	if faction_id == "neutral":
		return 2
	if not coalition.has(faction_id):
		return 0
	if coalition.size() == 1:
		return 3
	if coalition.size() == 2:
		return 3 if faction_id == primary_faction else 2
	return 2


static func is_card_legal_for_coalition(card: Dictionary, coalition: Array, primary_faction: String) -> bool:
	var cf := str(card.get("faction", ""))
	var ctier := int(card.get("tier", 1))
	var gold_facs: Array = card.get("coalition_factions", [])
	if cf == "neutral":
		return ctier <= 2
	if gold_facs.size() >= 2:
		for gf in gold_facs:
			if not coalition.has(str(gf)):
				return false
		return ctier <= 2
	return coalition.has(cf) and ctier <= max_tier_for_faction(cf, coalition, primary_faction)


static func encode_deck_code(deck: Dictionary) -> String:
	var compact := {
		"n": str(deck.get("name", "Custom Wardeck")),
		"p": str(deck.get("primary_faction", "")),
		"f": deck.get("factions", []),
		"h": str(deck.get("hq_id", "")),
		"c": deck.get("cards", []),
	}
	var json_str := JSON.stringify(compact)
	return DECK_CODE_PREFIX + Marshalls.utf8_to_base64(json_str)


static func decode_deck_code(code: String) -> Dictionary:
	var trimmed := code.strip_edges()
	if not trimmed.begins_with(DECK_CODE_PREFIX):
		return {}
	var b64 := trimmed.substr(DECK_CODE_PREFIX.length())
	var json_str := Marshalls.base64_to_utf8(b64)
	var parsed = JSON.parse_string(json_str)
	if not (parsed is Dictionary):
		return {}
	return {
		"id": "imported_%d" % Time.get_unix_time_from_system(),
		"name": str(parsed.get("n", "Imported Wardeck")),
		"primary_faction": str(parsed.get("p", "")),
		"factions": parsed.get("f", []),
		"hq_id": str(parsed.get("h", "")),
		"cards": parsed.get("c", []),
	}
