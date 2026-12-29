extends Node

## Local inventory, Wardecks, packs and missions. Scrip buys packs, shards
## make playable copies of the same rarity and Scrap upgrades their finish.

signal profile_changed()

const Missions := preload("res://src/meta/FieldMissions.gd")
const DEFAULT_SAVE_PATH := "user://jade_monsoon_profile.json"
const PROFILE_VERSION := 4
const PACK_PRICE_SCRIP := 100
const SHARDS_PER_CARD := 2
const MATCH_SCRIP := 15
const WIN_SCRIP := 10
const VP_SCRIP_LIMIT := 10

# Percentages per slot. The shop displays these same tables before opening.
const MIXED_ODDS := {"common": 50, "uncommon": 40, "rare": 6, "epic": 4}
const MIXED_FINAL_ODDS := {"common": 0, "uncommon": 0, "rare": 81, "epic": 19}
const FACTION_ODDS := {"common": 59, "uncommon": 29, "rare": 9, "epic": 3}
const FACTION_FINAL_ODDS := {"common": 0, "uncommon": 29, "rare": 60, "epic": 11}
const FACTION_BIAS_PERCENT := 78
const FOIL_ODDS := {"common": 12, "uncommon": 18, "rare": 42, "epic": 58}
const FINAL_FOIL_ODDS := {"common": 12, "uncommon": 18, "rare": 65, "epic": 72}

# Each burned copy also yields cosmetic Scrap. Foils give no extra shards.
const SALVAGE_VALUE := {
	"common": 5,
	"uncommon": 10,
	"rare": 25,
	"epic": 60,
}

const FOIL_CRAFT_COST := {
	"common": 50,
	"uncommon": 100,
	"rare": 220,
	"epic": 420,
}

const FOIL_SALVAGE_VALUE := {
	"common": 15,
	"uncommon": 25,
	"rare": 60,
	"epic": 150,
}

const PACK_CATALOG := [
	{
		"id": "supply_drop",
		"name": "Monsoon Supply Drop",
		"subtitle": "5 Mixed Cards (Guaranteed Rare+)",
		"faction": "",
		"count": 5,
		"price": PACK_PRICE_SCRIP,
		"accent": "#E8A63A",
	},
	{
		"id": "faction_solari",
		"name": "House Solari Dossier",
		"subtitle": "4 Cards (Weighted: Solari)",
		"faction": "solari",
		"count": 4,
		"price": PACK_PRICE_SCRIP,
		"accent": "#E8A63A",
	},
	{
		"id": "faction_riverine",
		"name": "7th Riverine Crate",
		"subtitle": "4 Cards (Weighted: 7th Riverine)",
		"faction": "riverine",
		"count": 4,
		"price": PACK_PRICE_SCRIP,
		"accent": "#63C76E",
	},
	{
		"id": "faction_mycelial",
		"name": "Mycelial Spore Pod",
		"subtitle": "4 Cards (Weighted: Mycelial Choir)",
		"faction": "mycelial",
		"count": 4,
		"price": PACK_PRICE_SCRIP,
		"accent": "#36D6C8",
	},
	{
		"id": "faction_kuronoir",
		"name": "Blue Note Contraband",
		"subtitle": "4 Cards (Weighted: Kuro-Noir)",
		"faction": "kuronoir",
		"count": 4,
		"price": PACK_PRICE_SCRIP,
		"accent": "#D9466E",
	},
	{
		"id": "faction_rusted",
		"name": "Salvaged Telemetry Box",
		"subtitle": "4 Cards (Weighted: Rusted Chorus)",
		"faction": "rusted",
		"count": 4,
		"price": PACK_PRICE_SCRIP,
		"accent": "#D97B36",
	},
	{
		"id": "faction_neutral",
		"name": "Mercenary Contract Crate",
		"subtitle": "4 Cards (Weighted: Mercs & Coalition Gold)",
		"faction": "neutral",
		"count": 4,
		"price": PACK_PRICE_SCRIP,
		"accent": "#8B9CA6",
	},
]

var clock: Callable = Time.get_unix_time_from_system
var save_path: String = DEFAULT_SAVE_PATH
var data: Dictionary = {}
var last_save_error := ""
var recovery_path := ""
var _rng := RandomNumberGenerator.new()
var _pack_pools: Dictionary = {}
var _loaded := false
var _save_blocked := false


func _ready() -> void:
	_rng.randomize()


func ensure_loaded() -> void:
	if _loaded:
		return
	CardDB.ensure_loaded()
	_loaded = true
	var file := FileAccess.open(save_path, FileAccess.READ)
	if file == null:
		var error := FileAccess.get_open_error()
		_create_fresh_profile()
		if error == ERR_FILE_NOT_FOUND:
			save_profile()
		else:
			_save_failed("Cannot read profile. Saving disabled. " + error_string(error), true)
		return

	var size := file.get_length()
	var raw := file.get_buffer(size)
	var complete := raw.size() == size and file.get_error() == OK
	file.close()
	if not complete:
		_create_fresh_profile()
		_save_failed("Incomplete profile read. Saving disabled.", true)
		return

	var json := JSON.new()
	var damaged := json.parse(raw.get_string_from_utf8()) != OK or not json.data is Dictionary
	var migrate := false
	if damaged:
		_create_fresh_profile()
	else:
		data = json.data
		var version = data.get("schema_version", 1)
		if _is_count(version) and version > PROFILE_VERSION:
			_create_fresh_profile()
			_save_failed("Profile needs a newer game version. Saving disabled.", true)
			return
		migrate = _is_count(version) and version < PROFILE_VERSION
		var grant_outposts: bool = migrate and version < 3 and data.get("owned_cards") is Dictionary
		var grant_foils: bool = grant_outposts and not data.has("owned_foils")
		damaged = _repair_profile()
		if grant_outposts:
			_migrate_to_v3()
		if grant_foils:
			data["owned_foils"] = {"riv_hq": 1, "sol_hq": 1}
		# Pre-v4 profiles keep their Scrap. No duplicate burns can be inferred.
		data["schema_version"] = PROFILE_VERSION

	if damaged:
		# Preserve the original bytes before replacing any damaged fields.
		var backup := save_path + ".corrupt"
		var suffix := 0
		while FileAccess.file_exists(backup):
			suffix += 1
			backup = "%s.corrupt.%d" % [save_path, suffix]
		if _write_bytes(backup, raw) != OK:
			_save_failed("Cannot preserve damaged profile. Saving disabled.", true)
			return
		recovery_path = backup
		push_warning("Damaged profile preserved at " + recovery_path)
	var refreshed := Missions.refresh(data.missions, mission_day())
	if damaged or migrate or refreshed:
		save_profile()


func _is_count(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value == int(value)


func _profile_defaults() -> Dictionary:
	# Only a new profile or an explicit migration receives starter items.
	return {
		"schema_version": PROFILE_VERSION, "commander_name": "Commander",
		"tutorial_completed": false, "tutorial_advanced_completed": false,
		"scrip": 0, "scrap": 0, "unopened_packs": [],
		"shards": {"common": 0, "uncommon": 0, "rare": 0, "epic": 0},
		"owned_cards": {}, "owned_foils": {}, "decks": [], "active_deck_id": "",
		"stats": {"matches_played": 0, "wins": 0, "losses": 0, "packs_opened": 0},
		"missions": Missions.fresh(mission_day()),
	}


func _repair_profile() -> bool:
	var defaults := _profile_defaults()
	var damaged := not data.has("owned_cards")
	for key in defaults:
		if not data.has(key):
			data[key] = defaults[key]
			continue
		# JSON represents whole numbers as floats.
		var valid := _is_count(data[key]) if defaults[key] is int else typeof(data[key]) == typeof(defaults[key])
		if not valid:
			data[key] = defaults[key]
			damaged = true
	for field in ["stats", "shards"]:
		for key in defaults[field]:
			if not data[field].has(key):
				data[field][key] = 0
			elif not _is_count(data[field][key]):
				data[field][key] = 0
				damaged = true
	for key in ["owned_cards", "owned_foils"]:
		for card_id in data[key].keys():
			if not _is_count(data[key][card_id]):
				data[key].erase(card_id)
				damaged = true
				continue
			# Leave unknown cards intact for other editions of the catalog.
			var card := CardDB.get_card(card_id)
			if not card.is_empty() and data[key][card_id] > _copy_limit(card):
				data[key][card_id] = _copy_limit(card)
				damaged = true
	# A foil is a finish on a playable copy. Preserve known foils in a partial save.
	for cid in data.owned_foils:
		if data.owned_foils[cid] > data.owned_cards.get(cid, 0) and not CardDB.get_card(cid).is_empty():
			data.owned_cards[cid] = data.owned_foils[cid]
			damaged = true
	# The old contracts had no partial progress. Completed rewards are
	# already in the wallet. Retire that board without paying it twice.
	data.erase("contracts")
	if not Missions.valid(data.missions):
		data.missions = Missions.fresh(mission_day())
		damaged = true
	for key in ["unopened_packs", "decks"]:
		for i in range(data[key].size() - 1, -1, -1):
			var item = data[key][i]
			var valid := item is String and not get_pack_info(item).is_empty()
			if key == "decks":
				# Older decks used their first faction as an implicit primary.
				if (item is Dictionary and item.get("primary_faction", "") == ""
					and item.get("factions") is Array and not item["factions"].is_empty()
					and item["factions"][0] is String):
					item["primary_faction"] = item["factions"][0]
				valid = (item is Dictionary and item.get("id") is String
					and item.get("name") is String and WardeckValidator.format_error(item) == "")
			if not valid:
				data[key].remove_at(i)
				damaged = true
	return damaged


## Scenes and simulated matches use an in-memory profile. Only persistence
## checks supply an explicit filename.
func reset_for_testing(custom_path: String = "") -> void:
	save_path = custom_path
	_save_blocked = false
	last_save_error = ""
	recovery_path = ""
	CardDB.ensure_loaded()
	_create_fresh_profile()
	save_profile()
	_loaded = true


func _create_fresh_profile() -> void:
	var owned: Dictionary = {}
	var starter_decks: Array = []

	# Unlock one copy of every HQ so new players can build any coalition.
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

	data = _profile_defaults()
	data.merge({
		"scrip": 250,
		"scrap": 120,
		"unopened_packs": ["supply_drop", "supply_drop", "supply_drop"],
		"owned_cards": owned,
		"owned_foils": owned_foils,
		"decks": starter_decks,
		"active_deck_id": starter_decks[0]["id"] if not starter_decks.is_empty() else "",
	}, true)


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


func mission_day() -> int:
	return Missions.day_at(float(clock.call()))


func refresh_missions() -> void:
	ensure_loaded()
	if Missions.refresh(data.missions, mission_day()):
		save_profile()
		profile_changed.emit()


func _save_failed(message: String, block: bool = false) -> bool:
	_save_blocked = block
	last_save_error = message
	push_warning(message)
	return false


func _write_bytes(path: String, bytes: PackedByteArray) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var wrote := file.store_buffer(bytes)
	file.flush()
	var complete := wrote and file.get_error() == OK and file.get_length() == bytes.size()
	file.close()
	if not complete:
		DirAccess.remove_absolute(path)
		return ERR_FILE_CANT_WRITE
	return OK


func save_profile() -> bool:
	if _save_blocked:
		return false
	if save_path.is_empty():
		return true
	# Write alongside the live profile so replacement stays on one filesystem.
	var temp := save_path + ".tmp"
	var error := _write_bytes(temp, JSON.stringify(data, "\t").to_utf8_buffer())
	if error != OK:
		return _save_failed("Cannot write profile. " + error_string(error))
	error = DirAccess.rename_absolute(temp, save_path)
	if error != OK:
		DirAccess.remove_absolute(temp)
		return _save_failed("Cannot replace profile. " + error_string(error))
	last_save_error = ""
	return true


func get_owned_count(card_id: String) -> int:
	ensure_loaded()
	return int(data["owned_cards"].get(card_id, 0))


func _copy_limit(card: Dictionary) -> int:
	return WardeckValidator.MAX_COPIES_UNIQUE if card.get("unique", false) else WardeckValidator.MAX_COPIES_STANDARD


func get_foil_count(card_id: String) -> int:
	ensure_loaded()
	return int(data.get("owned_foils", {}).get(card_id, 0))


func validate_player_deck(deck: Dictionary, budget: int, all_access: bool = false) -> Dictionary:
	ensure_loaded()
	return WardeckValidator.validate(deck, CardDB, budget, data["owned_cards"], not all_access)


func decorate_deck_with_foils(deck: Dictionary) -> Dictionary:
	ensure_loaded()
	var out := deck.duplicate(true)
	if WardeckValidator.format_error(out) != "":
		return out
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
	# Drafts may be under budget, unfinished, or depend on cards still to be crafted.
	# They must be editable. Playability is checked against the chosen table at launch.
	if WardeckValidator.format_error(deck) != "":
		return
	var dcopy := deck.duplicate(true)
	var did := str(dcopy.get("id", ""))
	if did == "":
		did = "deck_%d" % int(Time.get_unix_time_from_system() * 1000000)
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
	return {}


func buy_and_open_pack(pack_id: String, use_unopened: bool = false) -> Dictionary:
	ensure_loaded()
	var info := get_pack_info(pack_id)
	if info.is_empty():
		return {"ok": false, "error": "Unknown pack."}
	var previous := _collection_snapshot()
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
		var is_finale := (slot == count - 1)
		var card := _roll_pack_card(target_faction, is_finale)
		var foil_odds := FINAL_FOIL_ODDS if is_finale else FOIL_ODDS
		var is_foil := _rng.randi_range(1, 100) <= int(foil_odds[card.rarity])

		pulled.append(_collect_pull(card, is_foil))

	data["stats"]["packs_opened"] = int(data["stats"]["packs_opened"]) + 1
	return _save_collection(previous, {"ok": true, "pack": info, "pulled": pulled})


func _collection_snapshot() -> Dictionary:
	# Test and simulation profiles stay in memory and never have to roll back.
	return data.duplicate(true) if not save_path.is_empty() else {}


func _save_collection(previous: Dictionary, result: Dictionary) -> Dictionary:
	if not save_profile():
		data = previous
		return {"ok": false, "error": last_save_error}
	profile_changed.emit()
	return result


func _collect_pull(card: Dictionary, is_foil: bool) -> Dictionary:
	var cid := str(card.id)
	var rarity := str(card.rarity)
	var limit := _copy_limit(card)
	var owned := get_owned_count(cid)
	var foils := get_foil_count(cid)
	var excess := owned >= limit
	# Keep the better finish. A foil at the cap displaces a regular copy
	# unless all owned copies are already foil.
	var burn_foil := is_foil and foils >= limit
	var scrap := 0
	if excess:
		scrap = _credit_burn(rarity, burn_foil)
	else:
		data.owned_cards[cid] = owned + 1
	if is_foil and not burn_foil:
		data.owned_foils[cid] = foils + 1

	var card_pull := card.duplicate(true)
	card_pull["is_foil"] = is_foil
	return {
		"card": card_pull, "is_foil": is_foil,
		"is_new": owned == 0,
		"salvaged_scrap": scrap, "shards": int(excess),
		"owned_now": get_owned_count(cid), "foils_now": get_foil_count(cid),
	}


func pack_odds(target_faction: String, finale: bool) -> Dictionary:
	if target_faction.is_empty():
		return MIXED_FINAL_ODDS if finale else MIXED_ODDS
	return FACTION_FINAL_ODDS if finale else FACTION_ODDS


func _rarity_at(odds: Dictionary, roll: int) -> String:
	for rarity: String in odds:
		roll -= int(odds[rarity])
		if roll <= 0:
			return rarity
	assert(false, "Pack weights must cover 1–100")
	return "rare"


func _roll_pack_card(target_faction: String, finale: bool) -> Dictionary:
	var rarity := _rarity_at(pack_odds(target_faction, finale), _rng.randi_range(1, 100))
	var use_faction := target_faction != "" and _rng.randi_range(1, 100) <= FACTION_BIAS_PERCENT
	var pool := _pack_pool(rarity, target_faction if use_faction else "")
	# A faction can lack an eligible card. Keep the rolled rarity in that case.
	if pool.is_empty():
		pool = _pack_pool(rarity, "")
	return pool[_rng.randi_range(0, pool.size() - 1)]


func _pack_pool(rarity: String, target_faction: String) -> Array[Dictionary]:
	# CardDB is fixed for a session. The shop and the draw use the same ordered pools.
	var key := rarity + "/" + target_faction
	if _pack_pools.has(key):
		return _pack_pools[key]
	CardDB.ensure_loaded()
	var pool: Array[Dictionary] = []
	for c in CardDB.card_list:
		if c.card_type == "hq" or c.rarity != rarity:
			continue
		var allies: Array = c.get("coalition_factions", [])
		if target_faction.is_empty() or target_faction == c.faction or target_faction in allies \
				or (target_faction == "neutral" and allies.size() >= 2):
			pool.append(c)
	pool.make_read_only()
	_pack_pools[key] = pool
	return pool


## Probability of at least one copy, including foils and duplicate pulls.
func card_pack_chance(card_id: String, pack: Dictionary) -> float:
	var card := CardDB.get_card(card_id)
	if card.is_empty() or card.card_type == "hq" or pack.is_empty():
		return 0.0
	return _pack_chance(pack, [card.rarity], func(c): return c.id == card_id)


## Probability of at least one new name, independent of finish. Compute the
## union within each slot before combining slots so repeated pulls count once.
func first_copy_chance(pack: Dictionary) -> float:
	ensure_loaded()
	if pack.is_empty():
		return 0.0
	return _pack_chance(pack, MIXED_ODDS.keys(), func(c): return not data.owned_cards.get(c.id, 0))


func _pack_chance(pack: Dictionary, grades: Array, wanted: Callable) -> float:
	var target := str(pack.faction)
	var regular := pack_odds(target, false)
	var final := pack_odds(target, true)
	var hit := 0.0
	var hit_final := 0.0
	for grade: String in grades:
		var all_cards := _pack_pool(grade, "")
		if all_cards.is_empty():
			continue
		var share := float(all_cards.filter(wanted).size()) / all_cards.size()
		if not target.is_empty():
			var eligible := _pack_pool(grade, target)
			if not eligible.is_empty():
				var focus := float(eligible.filter(wanted).size()) / eligible.size()
				share = lerpf(share, focus, FACTION_BIAS_PERCENT / 100.0)
		hit += share * int(regular[grade]) / 100.0
		hit_final += share * int(final[grade]) / 100.0
	return clampf(1.0 - pow(1.0 - hit, int(pack.count) - 1) * (1.0 - hit_final), 0.0, 1.0)


func get_shard_count(rarity: String) -> int:
	ensure_loaded()
	return int(data.shards.get(rarity, 0))


func _scrap_return(rarity: String, foil: bool) -> int:
	return int(FOIL_SALVAGE_VALUE[rarity] if foil else SALVAGE_VALUE[rarity])


func _credit_burn(rarity: String, foil: bool) -> int:
	var scrap := _scrap_return(rarity, foil)
	data.shards[rarity] = get_shard_count(rarity) + 1
	data.scrap = int(data.scrap) + scrap
	return scrap


## Preview and confirm the same copy. Prefer an ordinary duplicate to a foil.
func burn_quote(card_id: String) -> Dictionary:
	ensure_loaded()
	var card := CardDB.get_card(card_id)
	var owned := get_owned_count(card_id)
	if card.is_empty() or _copy_limit(card) <= 1 or owned < 2:
		return {}
	var foil := get_foil_count(card_id) == owned
	var affected := 0
	for deck in data.decks:
		var required := 0
		for entry in deck.cards:
			if entry.id == card_id:
				required += int(entry.count)
		if required >= owned:
			affected += 1
	return {
		"id": card_id, "rarity": card.rarity, "foil": foil, "owned": owned,
		"scrap": _scrap_return(card.rarity, foil), "affected": affected,
	}


func burn_duplicate(quote: Dictionary) -> Dictionary:
	var cid := str(quote.get("id", ""))
	if quote.is_empty() or quote != burn_quote(cid):
		return {"ok": false, "error": "No spare copy or collection changed. Check this card again."}
	var previous := _collection_snapshot()
	data.owned_cards[cid] = int(quote.owned) - 1
	if quote.foil:
		data.owned_foils[cid] = int(quote.owned) - 1
	var scrap := _credit_burn(quote.rarity, quote.foil)
	return _save_collection(previous, {
		"ok": true, "owned_now": get_owned_count(cid), "salvaged_scrap": scrap,
		"rarity": quote.rarity, "shards": 1,
	})


func craft_card(card_id: String) -> Dictionary:
	ensure_loaded()
	var card := CardDB.get_card(card_id)
	if card.is_empty():
		return {"ok": false, "error": "Unknown card."}
	var max_copies := _copy_limit(card)
	var cur := get_owned_count(card_id)
	if cur >= max_copies:
		return {"ok": false, "error": "Already own max playset (%d/%d)." % [cur, max_copies]}
	var rarity := str(card.rarity)
	var have := get_shard_count(rarity)
	if have < SHARDS_PER_CARD:
		return {"ok": false, "error": "Need %d %s shards (have %d)." % [SHARDS_PER_CARD, rarity.capitalize(), have]}
	var previous := _collection_snapshot()
	data.shards[rarity] = have - SHARDS_PER_CARD
	data.owned_cards[card_id] = cur + 1
	return _save_collection(previous, {"ok": true, "cost": SHARDS_PER_CARD, "rarity": rarity, "owned_now": cur + 1})


func craft_foil_card(card_id: String) -> Dictionary:
	ensure_loaded()
	var card := CardDB.get_card(card_id)
	if card.is_empty():
		return {"ok": false, "error": "Unknown card."}
	var cur_foil := get_foil_count(card_id)
	if cur_foil >= get_owned_count(card_id):
		return {"ok": false, "error": "Own a regular copy before upgrading its finish."}
	var cost := int(FOIL_CRAFT_COST[card.rarity])
	if int(data.scrap) < cost:
		return {"ok": false, "error": "Need %d Scrap for Foil upgrade (have %d)." % [cost, int(data.scrap)]}
	var previous := _collection_snapshot()
	data.scrap = int(data.scrap) - cost
	data.owned_foils[card_id] = cur_foil + 1
	return _save_collection(previous, {"ok": true, "cost": cost, "foils_now": cur_foil + 1})


func record_match_result(summary: Dictionary) -> Dictionary:
	ensure_loaded()
	var won := bool(summary.get("won", false))
	var vp := int(summary.get("vp", 0))

	data["stats"]["matches_played"] = int(data["stats"]["matches_played"]) + 1
	if won:
		data["stats"]["wins"] = int(data["stats"]["wins"]) + 1
	else:
		data["stats"]["losses"] = int(data["stats"]["losses"]) + 1
		if str(summary.get("win_type", "")) == "forfeit":
			# A concession still counts as a loss, without Scrip or mission progress.
			save_profile()
			profile_changed.emit()
			return {}

	Missions.refresh(data.missions, mission_day())
	var completed: Array[Dictionary] = []
	var progress: Array[Dictionary] = []
	var mission_bonus := 0
	for task in Missions.advance(data.missions, summary):
		if task.reward > 0:
			mission_bonus += int(task.reward)
			completed.append(task)
		else:
			progress.append(task)
	var win_bonus := WIN_SCRIP if won else 0
	var vp_bonus := clampi(vp, 0, VP_SCRIP_LIMIT)
	var total_scrip := MATCH_SCRIP + win_bonus + vp_bonus + mission_bonus
	data["scrip"] = int(data["scrip"]) + total_scrip
	save_profile()
	profile_changed.emit()

	return {
		"total_scrip": total_scrip,
		"base_scrip": MATCH_SCRIP,
		"win_bonus": win_bonus,
		"vp_bonus": vp_bonus,
		"mission_bonus": mission_bonus,
		"completed_missions": completed,
		"mission_progress": progress,
	}


func claim_tutorial_reward(mission_id: String = "boot_camp_01") -> Dictionary:
	ensure_loaded()
	var is_adv := (mission_id == "advanced_ops_02")
	var flag_key := "tutorial_advanced_completed" if is_adv else "tutorial_completed"
	if bool(data.get(flag_key, false)):
		return {"first_time": false, "total_scrip": 0, "bonus_pack": false}
	data[flag_key] = true
	data["scrip"] = int(data.get("scrip", 0)) + 150
	var packs: Array = data.get("unopened_packs", [])
	packs.append("supply_drop")
	data["unopened_packs"] = packs
	save_profile()
	profile_changed.emit()
	return {"first_time": true, "total_scrip": 150, "bonus_pack": true}


func get_collection_progress() -> Dictionary:
	ensure_loaded()
	var unique_owned := 0
	var by_rarity := {}
	for card in CardDB.card_list:
		if not by_rarity.has(card.rarity):
			by_rarity[card.rarity] = {"owned": 0, "total": 0}
		var grade: Dictionary = by_rarity[card.rarity]
		grade.total += 1
		if get_owned_count(card.id) > 0:
			unique_owned += 1
			grade.owned += 1
	# Count how many different missing cards the wallet can cover at once.
	# Extra shards from a completed rarity cannot fill gaps in another.
	var craftable_new := 0
	for rarity: String in by_rarity:
		var grade: Dictionary = by_rarity[rarity]
		var crafts := get_shard_count(rarity) / SHARDS_PER_CARD
		grade.craftable_new = mini(grade.total - grade.owned, crafts)
		craftable_new += int(grade.craftable_new)
	return {
		"owned": unique_owned, "total": CardDB.card_list.size(),
		"by_rarity": by_rarity, "craftable_new": craftable_new,
	}
