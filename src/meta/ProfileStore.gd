extends Node

## Manages local player collectible profile: Scrip, Scrap, owned cards, Wardecks, Packs, and Contracts.

signal profile_changed()

const DEFAULT_SAVE_PATH := "user://jade_monsoon_profile.json"
const PACK_PRICE_SCRIP := 100

const CRAFT_COST := {
	"common": 30,
	"uncommon": 60,
	"rare": 140,
	"epic": 280,
}

const SALVAGE_VALUE := {
	"common": 10,
	"uncommon": 20,
	"rare": 50,
	"epic": 120,
}

const FOIL_CRAFT_COST := {
	"common": 50,
	"uncommon": 100,
	"rare": 220,
	"epic": 420,
}

const FOIL_SALVAGE_VALUE := {
	"common": 25,
	"uncommon": 50,
	"rare": 125,
	"epic": 300,
}

const PACK_CATALOG := [
	{
		"id": "supply_drop",
		"name": "Monsoon Supply Drop",
		"subtitle": "5 Mixed Cards (Guaranteed Rare+)",
		"faction": "",
		"count": 5,
		"price": 100,
		"accent": "#E8A63A",
	},
	{
		"id": "faction_solari",
		"name": "House Solari Dossier",
		"subtitle": "4 Cards (Weighted: Solari)",
		"faction": "solari",
		"count": 4,
		"price": 100,
		"accent": "#E8A63A",
	},
	{
		"id": "faction_riverine",
		"name": "7th Riverine Crate",
		"subtitle": "4 Cards (Weighted: 7th Riverine)",
		"faction": "riverine",
		"count": 4,
		"price": 100,
		"accent": "#63C76E",
	},
	{
		"id": "faction_mycelial",
		"name": "Mycelial Spore Pod",
		"subtitle": "4 Cards (Weighted: Mycelial Choir)",
		"faction": "mycelial",
		"count": 4,
		"price": 100,
		"accent": "#36D6C8",
	},
	{
		"id": "faction_kuronoir",
		"name": "Blue Note Contraband",
		"subtitle": "4 Cards (Weighted: Kuro-Noir)",
		"faction": "kuronoir",
		"count": 4,
		"price": 100,
		"accent": "#D9466E",
	},
	{
		"id": "faction_rusted",
		"name": "Salvaged Telemetry Box",
		"subtitle": "4 Cards (Weighted: Rusted Chorus)",
		"faction": "rusted",
		"count": 4,
		"price": 100,
		"accent": "#D97B36",
	},
	{
		"id": "faction_neutral",
		"name": "Mercenary Contract Crate",
		"subtitle": "4 Cards (Mercenaries & Coalition Gold)",
		"faction": "neutral",
		"count": 4,
		"price": 100,
		"accent": "#8B9CA6",
	},
]

var save_path: String = DEFAULT_SAVE_PATH
var data: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _loaded := false


func _ready() -> void:
	_rng.randomize()
	ensure_loaded()


func ensure_loaded() -> void:
	if _loaded:
		return
	CardDB.ensure_loaded()
	if FileAccess.file_exists(save_path):
		var f := FileAccess.open(save_path, FileAccess.READ)
		if f != null:
			var parsed = JSON.parse_string(f.get_as_text())
			f.close()
			if parsed is Dictionary and parsed.has("owned_cards"):
				data = parsed
				if not data.has("owned_foils"):
					data["owned_foils"] = {"riv_hq": 1, "sol_hq": 1}
				if int(data.get("schema_version", 1)) < 3:
					_migrate_to_v3()
					save_profile()
				_loaded = true
				return
	_create_fresh_profile()
	save_profile()
	_loaded = true


func reset_for_testing(custom_path: String) -> void:
	save_path = custom_path
	_loaded = false
	CardDB.ensure_loaded()
	_create_fresh_profile()
	save_profile()
	_loaded = true


func _create_fresh_profile() -> void:
	var owned: Dictionary = {}
	var starter_decks: Array = []

	# Unlock all 5 faction HQs (1 copy each) so players can brew any 1-3 faction coalition immediately
	for hq in CardDB.get_hq_cards():
		owned[str(hq["id"])] = 1

	# Grant the 2 starter decks + their card playsets
	for sd in CardDB.starter_decks:
		if bool(sd.get("starter_granted", false)):
			var deck_copy: Dictionary = sd.duplicate(true)
			starter_decks.append(deck_copy)
			for entry in deck_copy.get("cards", []):
				var cid := str(entry["id"])
				var cnt := int(entry["count"])
				owned[cid] = maxi(int(owned.get(cid, 0)), cnt)

	# Also grant starter Tier I commons + Neutral Forward Outpost & Exchange so multi-faction brewing works right away
	for bonus_id in ["myc_drones", "myc_moth", "myc_collector", "rus_chassis", "rus_seeker", "rus_collector", "merc_fob", "merc_exchange", "merc_raiders"]:
		owned[bonus_id] = maxi(int(owned.get(bonus_id, 0)), 2)

	# Grant starter Holographic Foil Rare HQs & Heroes so players experience Foil frames immediately!
	var owned_foils: Dictionary = {
		"riv_hq": 1,
		"sol_hq": 1,
		"riv_hero_colonel": 1,
		"sol_hero_kestrel": 1,
	}

	data = {
		"schema_version": 3,
		"commander_name": "Commander",
		"tutorial_completed": false,
		"tutorial_advanced_completed": false,
		"scrip": 250,
		"scrap": 120,
		"unopened_packs": ["supply_drop", "supply_drop", "supply_drop"],
		"owned_cards": owned,
		"owned_foils": owned_foils,
		"decks": starter_decks,
		"active_deck_id": starter_decks[0]["id"] if not starter_decks.is_empty() else "",
		"stats": {
			"matches_played": 0,
			"wins": 0,
			"losses": 0,
			"packs_opened": 0,
		},
		"contracts": _default_contracts(),
	}


func _migrate_to_v3() -> void:
	# Non-destructive migration for pre-Wave-2 profiles: unlocks Alternate HQs, Forward Outposts,
	# Neutral Mercenary starters, and upgrades untouched starter decks to the balanced Wave 2 rosters.
	for hq in CardDB.get_hq_cards():
		data["owned_cards"][str(hq["id"])] = maxi(int(data["owned_cards"].get(str(hq["id"]), 0)), 1)
	for bonus_id in ["merc_fob", "merc_exchange", "merc_raiders"]:
		data["owned_cards"][bonus_id] = maxi(int(data["owned_cards"].get(bonus_id, 0)), 2)

	var starter_by_id: Dictionary = {}
	for sd in CardDB.starter_decks:
		if bool(sd.get("starter_granted", false)):
			starter_by_id[str(sd["id"])] = sd
			for entry in sd.get("cards", []):
				var cid := str(entry["id"])
				var cnt := int(entry["count"])
				data["owned_cards"][cid] = maxi(int(data["owned_cards"].get(cid, 0)), cnt)

	for i in range(data.get("decks", []).size()):
		var d: Dictionary = data["decks"][i]
		var did := str(d.get("id", ""))
		if not bool(d.get("starter_granted", false)) or not starter_by_id.has(did):
			continue
		var has_outpost := false
		for entry in d.get("cards", []):
			var c: Dictionary = CardDB.get_card(str(entry.get("id", "")))
			if str(c.get("facility_kind", "")) == "outpost":
				has_outpost = true
				break
		if not has_outpost:
			var fresh_sd: Dictionary = starter_by_id[did]
			d["cards"] = fresh_sd["cards"].duplicate(true)
			data["decks"][i] = d

	data["schema_version"] = 3


func _default_contracts() -> Array:
	return [
		{"id": "c_play", "title": "Monsoon Deployment", "desc": "Complete any Skirmish or P2P match.", "reward": 80, "done": false},
		{"id": "c_coalition", "title": "Coalition Architect", "desc": "Win a match with a 2- or 3-faction Wardeck.", "reward": 140, "done": false},
		{"id": "c_wetwork", "title": "Jungle Broker", "desc": "Succeed at a Covert Op or Bribe an Enclave.", "reward": 100, "done": false},
	]


func save_profile() -> void:
	if save_path == "":
		return
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()


func get_owned_count(card_id: String) -> int:
	ensure_loaded()
	return int(data["owned_cards"].get(card_id, 0))


func get_foil_count(card_id: String) -> int:
	ensure_loaded()
	return int(data.get("owned_foils", {}).get(card_id, 0))


func decorate_deck_with_foils(deck: Dictionary) -> Dictionary:
	ensure_loaded()
	var out := deck.duplicate(true)
	var hq_id := str(out.get("hq_id", ""))
	out["hq_foil"] = get_foil_count(hq_id) > 0
	for entry in out.get("cards", []):
		var cid := str(entry.get("id", ""))
		var cnt := int(entry.get("count", 0))
		entry["foil_count"] = mini(cnt, get_foil_count(cid))
	return out


func get_active_deck() -> Dictionary:
	ensure_loaded()
	var aid := str(data.get("active_deck_id", ""))
	for d in data.get("decks", []):
		if str(d.get("id", "")) == aid:
			return d.duplicate(true)
	if not data.get("decks", []).is_empty():
		return data["decks"][0].duplicate(true)
	return CardDB.starter_decks[0].duplicate(true)


func set_active_deck(deck_id: String) -> void:
	ensure_loaded()
	data["active_deck_id"] = deck_id
	save_profile()
	profile_changed.emit()


func save_deck(deck: Dictionary) -> void:
	ensure_loaded()
	var dcopy := deck.duplicate(true)
	var did := str(dcopy.get("id", ""))
	if did == "":
		did = "deck_%d" % Time.get_unix_time_from_system()
		dcopy["id"] = did
	var updated := false
	for i in range(data["decks"].size()):
		if str(data["decks"][i].get("id", "")) == did:
			data["decks"][i] = dcopy
			updated = true
			break
	if not updated:
		data["decks"].append(dcopy)
	data["active_deck_id"] = did
	save_profile()
	profile_changed.emit()


func delete_deck(deck_id: String) -> bool:
	ensure_loaded()
	if data["decks"].size() <= 1:
		return false
	for i in range(data["decks"].size()):
		if str(data["decks"][i].get("id", "")) == deck_id:
			data["decks"].remove_at(i)
			if str(data["active_deck_id"]) == deck_id:
				data["active_deck_id"] = str(data["decks"][0]["id"])
			save_profile()
			profile_changed.emit()
			return true
	return false


func get_pack_info(pack_id: String) -> Dictionary:
	for p in PACK_CATALOG:
		if str(p["id"]) == pack_id:
			return p
	return PACK_CATALOG[0]


func buy_and_open_pack(pack_id: String, use_unopened: bool = false) -> Dictionary:
	ensure_loaded()
	var info := get_pack_info(pack_id)
	if use_unopened:
		var idx: int = data["unopened_packs"].find(pack_id)
		if idx < 0:
			return {"ok": false, "error": "No unopened pack of that type."}
		data["unopened_packs"].remove_at(idx)
	else:
		var price := int(info.get("price", PACK_PRICE_SCRIP))
		if int(data["scrip"]) < price:
			return {"ok": false, "error": "Need %d Scrip (have %d)." % [price, int(data["scrip"])]}
		data["scrip"] = int(data["scrip"]) - price

	var count := int(info.get("count", 5))
	var target_faction := str(info.get("faction", ""))
	var pulled: Array = []

	for slot in range(count):
		var min_rarity := "common"
		var is_finale := (slot == count - 1)
		if is_finale:
			min_rarity = "rare" if target_faction == "" else "uncommon"
		var card := _roll_pack_card(target_faction, min_rarity)
		var cid := str(card["id"])
		var rarity := str(card.get("rarity", "common"))
		var max_copies := 1 if bool(card.get("unique", false)) else 3

		# Roll Holographic Foil chance (elevated for Rare/Epic and finale slot!)
		var foil_chance := 0.12
		if rarity == "epic":
			foil_chance = 0.72 if is_finale else 0.58
		elif rarity == "rare":
			foil_chance = 0.65 if is_finale else 0.42
		elif rarity == "uncommon":
			foil_chance = 0.18
		var is_foil := _rng.randf() < foil_chance

		var prev := int(data["owned_cards"].get(cid, 0))
		var prev_foil := int(data.get("owned_foils", {}).get(cid, 0))
		var salvaged := 0
		if is_foil:
			if prev_foil >= max_copies:
				salvaged = int(FOIL_SALVAGE_VALUE.get(rarity, 25))
				data["scrap"] = int(data["scrap"]) + salvaged
			else:
				data["owned_foils"][cid] = prev_foil + 1
				if prev < max_copies:
					data["owned_cards"][cid] = prev + 1
		else:
			if prev >= max_copies:
				salvaged = int(SALVAGE_VALUE.get(rarity, 10))
				data["scrap"] = int(data["scrap"]) + salvaged
			else:
				data["owned_cards"][cid] = prev + 1

		var card_pull := card.duplicate(true)
		card_pull["is_foil"] = is_foil
		pulled.append({
			"card": card_pull,
			"is_foil": is_foil,
			"is_new": (prev_foil == 0) if is_foil else (prev == 0),
			"salvaged_scrap": salvaged,
			"owned_now": int(data["owned_cards"].get(cid, 0)),
			"foils_now": int(data.get("owned_foils", {}).get(cid, 0)),
		})

	data["stats"]["packs_opened"] = int(data["stats"]["packs_opened"]) + 1
	save_profile()
	profile_changed.emit()
	return {"ok": true, "pack": info, "pulled": pulled}


func _roll_pack_card(target_faction: String, min_rarity: String) -> Dictionary:
	var r := _rng.randf()
	var rarity := "common"
	if min_rarity == "rare":
		rarity = "epic" if r < 0.25 else "rare"
	elif min_rarity == "uncommon":
		if r < 0.14:
			rarity = "epic"
		elif r < 0.48:
			rarity = "rare"
		else:
			rarity = "uncommon"
	else:
		if r < 0.05:
			rarity = "epic"
		elif r < 0.20:
			rarity = "rare"
		elif r < 0.55:
			rarity = "uncommon"
		else:
			rarity = "common"

	var use_faction := target_faction != "" and _rng.randf() < 0.78
	var pool: Array[Dictionary] = []
	for c in CardDB.card_list:
		if str(c.get("card_type", "")) == "hq":
			continue
		if str(c.get("rarity", "common")) != rarity:
			continue
		if use_faction:
			var cf := str(c.get("faction", ""))
			var gfs: Array = c.get("coalition_factions", [])
			if target_faction == "neutral":
				if cf != "neutral" and gfs.size() < 2:
					continue
			elif cf != target_faction and not gfs.has(target_faction):
				continue
		pool.append(c)

	if pool.is_empty():
		for c in CardDB.card_list:
			if str(c.get("card_type", "")) == "hq":
				continue
			var cf2 := str(c.get("faction", ""))
			var gfs2: Array = c.get("coalition_factions", [])
			var ok_f := (not use_faction) or (cf2 == target_faction) or gfs2.has(target_faction) or (target_faction == "neutral" and (cf2 == "neutral" or gfs2.size() >= 2))
			if ok_f:
				pool.append(c)

	return pool[_rng.randi() % pool.size()]


func craft_card(card_id: String) -> Dictionary:
	ensure_loaded()
	var card := CardDB.get_card(card_id)
	if card.is_empty():
		return {"ok": false, "error": "Unknown card."}
	var max_copies := 1 if bool(card.get("unique", false)) else 3
	var cur := get_owned_count(card_id)
	if cur >= max_copies:
		return {"ok": false, "error": "Already own max playset (%d/%d)." % [cur, max_copies]}
	var cost := int(CRAFT_COST.get(str(card.get("rarity", "common")), 60))
	if int(data["scrap"]) < cost:
		return {"ok": false, "error": "Need %d Scrap (have %d)." % [cost, int(data["scrap"])]}
	data["scrap"] = int(data["scrap"]) - cost
	data["owned_cards"][card_id] = cur + 1
	save_profile()
	profile_changed.emit()
	return {"ok": true, "cost": cost, "owned_now": cur + 1}


func craft_foil_card(card_id: String) -> Dictionary:
	ensure_loaded()
	var card := CardDB.get_card(card_id)
	if card.is_empty():
		return {"ok": false, "error": "Unknown card."}
	var max_copies := 1 if bool(card.get("unique", false)) else 3
	var cur_foil := get_foil_count(card_id)
	if cur_foil >= max_copies:
		return {"ok": false, "error": "Already own max Holographic Foil playset (%d/%d)." % [cur_foil, max_copies]}
	var cost := int(FOIL_CRAFT_COST.get(str(card.get("rarity", "common")), 100))
	if int(data["scrap"]) < cost:
		return {"ok": false, "error": "Need %d Scrap for Foil upgrade (have %d)." % [cost, int(data["scrap"])]}
	data["scrap"] = int(data["scrap"]) - cost
	data["owned_foils"][card_id] = cur_foil + 1
	data["owned_cards"][card_id] = maxi(get_owned_count(card_id), cur_foil + 1)
	save_profile()
	profile_changed.emit()
	return {"ok": true, "cost": cost, "foils_now": cur_foil + 1}


func salvage_card(card_id: String) -> Dictionary:
	ensure_loaded()
	var card := CardDB.get_card(card_id)
	if card.is_empty() or str(card.get("card_type", "")) == "hq":
		return {"ok": false, "error": "Cannot salvage HQ cards."}
	var cur := get_owned_count(card_id)
	if cur <= 0:
		return {"ok": false, "error": "You don't own any copies of this card."}
	var val := int(SALVAGE_VALUE.get(str(card.get("rarity", "common")), 10))
	data["owned_cards"][card_id] = cur - 1
	data["scrap"] = int(data["scrap"]) + val
	save_profile()
	profile_changed.emit()
	return {"ok": true, "gained": val, "owned_now": cur - 1}


func record_match_result(summary: Dictionary) -> Dictionary:
	ensure_loaded()
	var won := bool(summary.get("won", false))
	var vp := int(summary.get("vp", 0))
	var coalition_size := int(summary.get("coalition_size", 1))
	var st: Dictionary = summary.get("stats", {})

	data["stats"]["matches_played"] = int(data["stats"]["matches_played"]) + 1
	if won:
		data["stats"]["wins"] = int(data["stats"]["wins"]) + 1
	else:
		data["stats"]["losses"] = int(data["stats"]["losses"]) + 1

	var base_scrip := 60
	var win_bonus := 60 if won else 0
	var vp_bonus := vp * 5
	var contract_bonus := 0
	var completed_names: Array[String] = []

	for c in data["contracts"]:
		if bool(c.get("done", false)):
			continue
		var cid := str(c["id"])
		var hit := false
		if cid == "c_play":
			hit = true
		elif cid == "c_coalition" and won and coalition_size >= 2:
			hit = true
		elif cid == "c_wetwork" and (int(st.get("covert_ops_succeeded", 0)) > 0 or int(st.get("enclaves_bribed", 0)) > 0):
			hit = true
		if hit:
			c["done"] = true
			contract_bonus += int(c["reward"])
			completed_names.append(str(c["title"]))

	# Reset contracts once all 3 are completed so progression stays lively
	var all_done := true
	for c in data["contracts"]:
		if not bool(c.get("done", false)):
			all_done = false
			break
	if all_done:
		data["contracts"] = _default_contracts()

	var total_scrip := base_scrip + win_bonus + vp_bonus + contract_bonus
	data["scrip"] = int(data["scrip"]) + total_scrip
	save_profile()
	profile_changed.emit()

	return {
		"total_scrip": total_scrip,
		"base_scrip": base_scrip,
		"win_bonus": win_bonus,
		"vp_bonus": vp_bonus,
		"contract_bonus": contract_bonus,
		"completed_contracts": completed_names,
	}


func claim_tutorial_reward(mission_id: String = "boot_camp_01") -> Dictionary:
	ensure_loaded()
	var is_adv := (mission_id == "advanced_ops_02")
	var flag_key := "tutorial_advanced_completed" if is_adv else "tutorial_completed"
	if bool(data.get(flag_key, false)):
		return {"first_time": false, "total_scrip": 0, "bonus_pack": false, "base_scrip": 0, "win_bonus": 0, "vp_bonus": 0, "contract_bonus": 0, "completed_contracts": []}
	data[flag_key] = true
	data["scrip"] = int(data.get("scrip", 0)) + 150
	var packs: Array = data.get("unopened_packs", [])
	packs.append("supply_drop")
	data["unopened_packs"] = packs
	save_profile()
	profile_changed.emit()
	var label := "Advanced Ops (+1 Free Supply Drop)" if is_adv else "Field Bootcamp (+1 Free Supply Drop)"
	return {
		"first_time": true,
		"total_scrip": 150,
		"bonus_pack": true,
		"base_scrip": 150,
		"win_bonus": 0,
		"vp_bonus": 0,
		"contract_bonus": 0,
		"completed_contracts": [label],
	}


func get_collection_progress() -> Dictionary:
	ensure_loaded()
	var unique_owned := 0
	var total_unique := CardDB.card_list.size()
	for c in CardDB.card_list:
		if get_owned_count(str(c["id"])) > 0:
			unique_owned += 1
	return {"owned": unique_owned, "total": total_unique}
